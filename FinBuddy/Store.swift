import Foundation
import Security
import CryptoKit
import Observation
import UIKit
import os

enum Workspace: String { case welcome, sample, device, cloud }
enum Route: Hashable {
    case collection(Kind), vision, overview, settings, help, privateOptions
}
enum Sheet: Identifiable {
    case record(Record, Bool), payment(Occurrence), month, profile
    var id: String {
        switch self {
        case let .record(r,_): r.kind.rawValue + r.id
        case let .payment(o): o.id
        case .month: "month"
        case .profile: "profile"
        }
    }
}

enum Keychain {
    static var query: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:Bundle.main.bundleIdentifier ?? "app.myfinbuddy.ios",
         kSecAttrAccount as String:"finbuddy.api.v1"]
    }
    static func ledgerKey(create: Bool) throws -> SymmetricKey {
        var attributes = query
        attributes[kSecAttrAccount as String] = "finbuddy.device.key.v1"
        var search = attributes
        search[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary,&item)
        if status == errSecSuccess, let data = item as? Data, data.count == 32 {
            return SymmetricKey(data:data)
        }
        guard create && status == errSecItemNotFound else {
            throw Feedback("Unlock your iPhone to access local data.")
        }
        let key = SymmetricKey(size:.bits256)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        attributes[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        guard SecItemAdd(attributes as CFDictionary,nil) == errSecSuccess else {
            throw Feedback("Couldn’t protect the device ledger. Unlock the phone and retry.")
        }
        return key
    }
    static func discardLegacyCredential() {
        // Build 4 used a separate developer credential. Never delete the local ledger key.
        SecItemDelete(query as CFDictionary)
    }

}

actor LocalFile {
    let root: URL
    init(root: URL) { self.root = root }
    private var url: URL { root.appendingPathComponent("ledger-v1.sealed") }
    func read() throws -> Ledger {
        guard FileManager.default.fileExists(atPath:url.path) else { return Ledger() }
        do {
            let box = try AES.GCM.SealedBox(combined:Data(contentsOf:url))
            let data = try AES.GCM.open(box,using:Keychain.ledgerKey(create:false))
            return try JSONDecoder().decode(Ledger.self,from:data)
        }
        catch { throw Feedback("Your iPhone ledger couldn’t be opened. Unlock your phone and retry. Your file was left untouched.") }
    }
    func write(_ book: Ledger) throws {
        var folder = root
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let key = try Keychain.ledgerKey(create:!FileManager.default.fileExists(atPath:url.path))
        let box = try AES.GCM.seal(JSONEncoder().encode(book),using:key)
        guard let data = box.combined else { throw Feedback("Couldn’t protect the ledger.") }
        try data.write(to:url,options:[.atomic,.completeFileProtection])
    }
}

@Observable @MainActor final class Store {
    private(set) var book = Ledger()
    private(set) var mode = Workspace.welcome
    private(set) var account: Account?
    private(set) var directory = ProfileDirectory()
    private(set) var directoryProblem: String?
    private(set) var checkingProfiles = false
    private(set) var loadingAccount = false
    private(set) var refreshing = false
    private(set) var changingProfile = false
    private(set) var identity: GoogleIdentity?
    private(set) var portrait: UIImage?
    @ObservationIgnored private var photoTask: Task<Void, Never>?
    @ObservationIgnored private var directoryRequest = UUID()
    var givenName: String {
        if mode == .sample { return GoogleIdentity(displayName:book.profileName).givenName }
        return mode == .cloud ? identity?.givenName ?? "" : ""
    }
    var profileTitle: String {
        mode == .cloud && account?.profileID != nil ? book.profileName : activeTitle
    }
    var refreshAfterEdit = false
    private(set) var busy = false
    private(set) var loading = true
    private(set) var stale: String?
    var issue: String?
    private var connecting = false
    var sheet: Sheet? {
        didSet {
            if let sheet, sheet.screen != oldValue?.screen { Monitoring.open(sheet.screen) }
            if sheet == nil, refreshAfterEdit, !busy, mode == .cloud {
                refreshAfterEdit = false
                Task { await refresh() }
            }
        }
    }
    var screen: Screen {
        if mode == .welcome { return connecting ? .connect : .welcome }
        return sheet?.screen ?? path.last?.screen ?? .tab(tab)
    }
    var month = Day.month
    var tab = 0
    var path: [Route] = [] {
        didSet {
            if path.count > oldValue.count, let route = path.last { Monitoring.open(route.screen) }
            if path.count < oldValue.count && !busy && mode != .welcome { Monitoring.tap("Navigate back") }
        }
    }
    var hidden: Bool {
        didSet {
            defaults.set(hidden, forKey: "hideTotals")
            if hidden != oldValue { Monitoring.tap(hidden ? "Hide amounts" : "Show amounts") }
        }
    }
    private let defaults: UserDefaults
    private let disk: LocalFile
    private let testing: Bool
    var summary: Monthly { book.summary(month) }
    var privateMode: Bool { mode == .device }
    var readOnly: Bool { book.role == "viewer" }
    var canAttach: Bool { !readOnly }
    var activeTitle: String {
        switch mode {
        case .cloud: account?.profileID != nil ? "Shared profile" : "Personal"
        case .device: "Private Mode"
        case .sample: "Sample household"
        case .welcome: "FinBuddy"
        }
    }
    var remembered: Workspace { Workspace(rawValue:defaults.string(forKey:"mode") ?? "") ?? .welcome }
    init() {
        var folder = "Finance"
        var prefs = UserDefaults.standard
        var isolated = false
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            isolated = true
            folder = "UITestLedger"
            prefs = UserDefaults(suiteName:"app.myfinbuddy.ios.ui-tests")!
            if ProcessInfo.processInfo.arguments.contains("-fresh") {
                prefs.removePersistentDomain(forName:"app.myfinbuddy.ios.ui-tests")
                prefs.set(UUID().uuidString,forKey:"fixture")
            }
            folder += prefs.string(forKey:"fixture") ?? ""
        }
        #endif
        testing = isolated
        defaults = prefs
        hidden = prefs.bool(forKey:"hideTotals")
        disk = LocalFile(root:URL.applicationSupportDirectory.appendingPathComponent(folder,isDirectory:true))
    }

    func restore() async {
        guard loading else { return }
        defer { loading = false }
        Monitoring.shared.start()
        if !testing {
            Keychain.discardLegacyCredential()
            defaults.removeObject(forKey:"private.resumeCloud")
        }
        #if DEBUG && targetEnvironment(simulator)
        let arguments = ProcessInfo.processInfo.arguments
        if testing && arguments.contains("-demoProfiles") {
            busy = true
            defer { busy = false }
            do {
                let next = try await SimulatorProfiles.open(fresh:arguments.contains("-fresh"))
                try await openAccount(next)
            } catch { issue = error.localizedDescription }
            return
        }
        #endif
        if remembered == .device { await enter(.device) }
        else if remembered == .cloud && !testing {
            guard let user = GoogleAccount.restore() else {
                defaults.removeObject(forKey:"mode")
                return
            }
            busy = true
            defer { busy = false }
            do {
                let next = try Account(user:user)
                try await openAccount(next)
            } catch {
                issue = "Couldn’t sync your account. Check your connection and sign in again, or use Private Mode."
            }
        }
    }

    func signIn() async {
        guard !busy, mode == .welcome else { return }
        busy = true
        connecting = true
        defer { busy = false; connecting = false; loadingAccount = false }
        Monitoring.open(.connect)
        do {
            let next = try await Monitoring.measure(.connect) {
                let user = try await GoogleAccount.signIn { loadingAccount = true }
                return try Account(user:user)
            }
            try await openAccount(next)
        } catch is CancellationError { return }
        catch { issue = error.localizedDescription }
    }

    private func selectedKey(_ account: Account) -> String {
        let digest = SHA256.hash(data:Data(account.user.uid.utf8))
        return "selectedProfile." + Data(digest).base64EncodedString()
    }

    private func openAccount(_ personal: Account) async throws {
        // Restore a shared workspace directly. The server checks membership before any records load.
        let key = selectedKey(personal)
        var next = personal
        var ledger: Ledger?
        if let id = defaults.string(forKey:key), UUID(uuidString:id) != nil {
            do {
                let selected = try personal.selecting(id)
                ledger = try await selected.load()
                next = selected
            } catch let error as APIError where error == .denied(403) || error == .denied(404) {
                defaults.removeObject(forKey:key)
                issue = "Your last profile is no longer available. Personal is open."
            }
        }
        if ledger == nil { ledger = try await personal.load() }
        guard let ledger else { throw APIError.malformed }
        identity = GoogleIdentity(user:personal.user)
        loadPortrait()
        activate(next,ledger:ledger)
        Task { await refreshProfiles() }
    }

    private func loadPortrait() {
        photoTask?.cancel()
        portrait = nil
        guard let url = identity?.photo else { return }
        photoTask = Task { [weak self] in
            guard let bytes = try? await API.photoData(url), !Task.isCancelled,
                  self?.identity?.photo == url, let image = UIImage(data:bytes),
                  image.size.width <= 4096, image.size.height <= 4096 else { return }
            self?.portrait = image
        }
    }

    private func activate(_ next: Account, ledger: Ledger) {
        directoryRequest = UUID()
        checkingProfiles = false
        account?.stop()
        account = next
        defaults.set(next.profileID, forKey:selectedKey(next))
        setWorkspace(.cloud,ledger:ledger)
        next.personal?.observe(in:self)
    }

    func refreshProfiles() async {
        guard mode == .cloud, let current = account, !checkingProfiles, !changingProfile else { return }
        let request = UUID()
        directoryRequest = request
        checkingProfiles = true
        defer { if request == directoryRequest { checkingProfiles = false } }
        do {
            let latest = try await current.directory()
            guard current === account, request == directoryRequest else { return }
            directory = latest
            directoryProblem = nil
        } catch {
            guard current === account, request == directoryRequest, !Task.isCancelled else { return }
            directoryProblem = "Couldn’t refresh profiles. Check your connection and try again."
        }
    }

    func switchProfile(_ id: String?) async throws {
        guard !busy, mode == .cloud, let current = account, id != current.profileID,
              id == nil || directory.profiles.contains(where: { $0.id == id }) else { return }
        busy = true
        changingProfile = true
        defer { busy = false; changingProfile = false }
        try await select(id, from:current)
    }

    private func select(_ id: String?, from current: Account) async throws {
        let (next, synced) = try await Monitoring.measure(.switchProfile) {
            let next = try current.selecting(id)
            let synced = try await next.load()
            guard self.account === current else { throw CancellationError() }
            return (next, synced)
        }
        // Opening the workspace starts another Dynatrace action. Finish the
        // switch first so its duration and outcome reach the same session.
        activate(next,ledger:synced)
    }

    func applyProfile(_ change: ProfileAction) async throws {
        guard !busy, mode == .cloud, let current = account, directory.hasRoom else {
            throw Feedback("You can have up to five active profiles, including Personal.")
        }
        busy = true
        changingProfile = true
        directoryRequest = UUID()
        checkingProfiles = false
        defer { busy = false; changingProfile = false }
        let profile = try await Monitoring.measure(change.operation) { try await current.update(change) }
        guard current === account else { throw CancellationError() }
        directory.include(profile)
        do { try await select(profile.id,from:current) }
        catch { throw Feedback("Your profile is ready. Open it from Profiles when you’re back online.") }
    }

    func invite(_ address: String, role: String, tools: [String]) async throws {
        guard !busy, mode == .cloud, let current = account, current.profileID != nil, book.role == "owner"
        else { throw APIError.denied(403) }
        busy = true
        defer { busy = false }
        try await Monitoring.measure(.invite) { try await current.invite(address,role:role,tools:tools) }
    }

    private func setWorkspace(_ next: Workspace, ledger: Ledger) {
        refreshAfterEdit = false
        sheet = nil
        path = []
        tab = 0
        month = Day.month
        book = ledger
        stale = nil
        mode = next
        if next == .sample || next == .welcome { defaults.removeObject(forKey:"mode") }
        else { defaults.set(next.rawValue, forKey:"mode") }
        Monitoring.shared.show(screen, workspace:next)
        if next != .welcome { Monitoring.reportWorkspace(next, opened:true) }
    }

    private func disconnect() throws {
        if !testing && AppServices.firebaseActive { try GoogleAccount.signOut() }
        clearAccount()
    }

    private func clearAccount() {
        if let account { defaults.removeObject(forKey:selectedKey(account)) }
        account?.stop()
        account = nil
        photoTask?.cancel()
        photoTask = nil
        portrait = nil
        identity = nil
        directoryRequest = UUID()
        checkingProfiles = false
        directory = ProfileDirectory()
        directoryProblem = nil
    }

    func enter(_ next: Workspace) async {
        guard !busy, !privateMode, next == .device || (next == .sample && mode == .welcome) else { return }
        busy = true
        defer { busy = false }
        do {
            // Never seed this ledger from a sample or a connected profile.
            let ledger = next == .device ? try await disk.read() : Ledger.sample()
            try disconnect()
            setWorkspace(next, ledger:ledger)
        } catch { issue = error.localizedDescription }
    }

    func leave() {
        guard !busy, !Monitoring.shared.applying else { return }
        do { try disconnect() }
        catch { sheet = nil; issue = error.localizedDescription; return }
        Monitoring.reportWorkspace(mode, opened:false)
        setWorkspace(.welcome, ledger:Ledger())
    }

    func toggleTab(_ next: Int) {
        Monitoring.open(.tab(next))
        path = []
        tab = next
    }
    func amount(_ paise: Int) -> String { hidden ? "••••" : money(paise) }
    func new(_ kind: Kind) { sheet = .record(.new(kind,month:month),true) }
    func edit(_ record: Record) { sheet = .record(record,false) }

    private func handle(_ error: Error, saved: Bool = false) {
        let message = error.localizedDescription
        if let e = error as? APIError, e == .denied(401) || e == .denied(403) || e == .denied(404) {
            clearAccount()
            setWorkspace(.welcome, ledger:Ledger())
            issue = message
        } else {
            stale = saved ? "Saved. Refresh to see the latest records." : message
        }
    }
    func syncError(_ error: Error) {
        if mode == .cloud { handle(error) }
    }
    func replaceSyncedBook(_ latest: Ledger) {
        guard mode == .cloud, account?.personal != nil else { return }
        book = latest
    }
    func refresh(userInitiated: Bool = false) async {
        guard mode == .cloud, !busy, let account, sheet == nil else { return }
        busy = true
        refreshing = !userInitiated
        defer { busy = false; refreshing = false }
        do {
            let data = userInitiated
                ? try await Monitoring.measure(.refresh) { try await account.load() }
                : try await account.load()
            guard self.account === account else { return }
            book = data
            if userInitiated { Task { await refreshProfiles() } }
            refreshAfterEdit = false
            stale = nil
        } catch { handle(error) }
    }

    func commit(_ change: Change) async throws {
        try await Monitoring.measure(Operation(change)) { try await persist(change) }
    }
    private func persist(_ change: Change) async throws {
        guard !busy, mode != .welcome else { throw Feedback("Wait for the current update to finish.") }
        guard stale == nil else { throw Feedback("Close this form and refresh before saving.") }
        busy = true
        defer { busy = false }
        var copy = book
        try copy.apply(change)
        switch mode {
        case .device:
            do { try await disk.write(copy) }
            catch { throw Feedback("Your changes couldn’t be saved. Check available storage and try again.") }
            book = copy
        case .sample: book = copy
        case .cloud:
            guard let account else { throw APIError.denied(401) }
            do { try await account.send(change,revision:book.revision) }
            catch APIError.denied(401) { handle(APIError.denied(401)); throw APIError.denied(401) }
            catch APIError.denied(403) { handle(APIError.denied(403)); throw APIError.denied(403) }
            catch APIError.disconnected {
                throw Feedback("Couldn’t confirm the save. Retry here with the same details, or close and refresh to check the result.")
            }
            // An acknowledged change must never be submitted twice on reload failure.
            do {
                let next = try await account.load()
                guard self.account === account else { return }
                book = next
                refreshAfterEdit = false
                stale = nil
            } catch { handle(error,saved:true) }
        case .welcome: return
        }
        sheet = nil
    }
}
