import Foundation
import Observation
import os
import Dynatrace
import DynatraceSessionReplay

/// This allowlist deliberately takes no record, account, token or free text.
enum Screen: Equatable {
    case welcome, connect, home, expenses, savings, more, settings, profile, month
    case list(Kind), overview, plan, help, developer, filters, receipt, payment, privateOptions
    case editor(Kind, Bool)

    var name: String {
        switch self {
        case .welcome: "Welcome"
        case .connect: "Google sign-in"
        case .home: "Home"
        case .expenses: "Expenses"
        case .savings: "Savings"
        case .more: "More"
        case .settings: "Settings"
        case .profile: "Profile"
        case .month: "Month picker"
        case .overview: "Overview"
        case .plan: "FinVision"
        case .privateOptions: "Private Mode settings"
        case .help: "Help"
        case .developer: "Developer options"
        case .filters: "Expense filters"
        case .receipt: "Receipt"
        case .payment: "Bill payment"
        case .list(let kind): "Manage " + kind.name
        case .editor(let kind, let creating): (creating ? "Add " : "Edit ") + kind.name
        }
    }

    static let validNames = Set(
        [Screen.welcome, .connect, .home, .expenses, .savings, .more, .settings, .profile,
         .month, .overview, .plan, .help, .filters, .receipt, .payment, .privateOptions].map(\.name)
        + Kind.allCases.flatMap { [Screen.list($0).name, Screen.editor($0,true).name, Screen.editor($0,false).name] }
    )
    static func tab(_ index: Int) -> Screen {
        switch index {
        case 1: .expenses
        case 2: .savings
        case 3: .more
        default: .home
        }
    }
}

extension Route {
    var screen: Screen {
        switch self {
        case .collection(let kind): .list(kind)
        case .vision: .plan
        case .overview: .overview
        case .settings: .settings
        case .privateOptions: .privateOptions
        case .help: .help
        }
    }
}

extension Sheet {
    var screen: Screen {
        switch self {
        case .month: .month
        case .profile: .profile
        case .record(let r, let creating): .editor(r.kind, creating)
        case .payment: .payment
        }
    }
}

enum Operation {
    case save(Kind, Bool), delete(Kind), pay(link: Bool)
    case connect, refresh, scan, download
    case switchProfile, createProfile, acceptInvitation, restoreProfile, invite, changeIcon

    init(_ change: Change) {
        switch change {
        case .save(let r, let creating): self = .save(r.kind, creating)
        case .delete(let r): self = .delete(r.kind)
        case .pay(_, _, _, let link): self = .pay(link: link != nil)
        }
    }
    var name: String {
        switch self {
        case .save(let kind, let creating): (creating ? "Save " : "Update ") + kind.name
        case .delete(let kind): "Delete " + kind.name
        case .pay(let link): link ? "Link bill payment" : "Record bill payment"
        case .connect: "Sign in with Google"
        case .refresh: "Refresh records"
        case .switchProfile: "Switch profile"
        case .createProfile: "Create profile"
        case .acceptInvitation: "Accept profile invitation"
        case .restoreProfile: "Restore profile"
        case .invite: "Invite to profile"
        case .changeIcon: "Change app icon"
        case .scan: "Scan receipt"
        case .download: "Download receipt"
        }
    }
}

enum TelemetryPrivacy {
    // There is no reason to collect object IDs, pagination cursors, search terms
    // or arbitrary UI labels. Rebuild request paths from known route names.
    static func safeURL(_ input: String) -> String {
        let fallback = "https://redacted.invalid/"
        guard let url = URL(string: input), url.host == "myfinbuddy.app",
              url.scheme == "https", url.path.hasPrefix("/api/v1/") else { return fallback }
        let routes: Set<String> = ["profiles", "profile", "expenses", "income", "bills", "holdings",
            "budgets", "bill-templates", "categories", "people", "finvision", "goals", "schedules",
            "bill-payments", "payments", "catalog", "receipt"]
        let path = url.path.split(separator: "/").dropFirst(2).map {
            routes.contains(String($0)) ? String($0) : "_"
        }
        return "https://myfinbuddy.app/api/v1/" + path.joined(separator: "/")
    }

    static func maySend(_ fields: NSDictionary) -> Bool {
        // Keep Firebase, Google OAuth and receipt request details out of RUM.
        if let value = fields["url.full"] as? String, safeURL(value) == "https://redacted.invalid/" { return false }
        // Apple menus can resolve transaction or category text as element
        // labels server-side. Only the explicit names above are safe to send.
        if (fields["characteristics.has_user_interaction"] as? NSNumber)?.boolValue == true { return false }
        return fields["interaction.type"] == nil
    }

    static func sanitize(_ fields: NSMutableDictionary) {
        // Grail resolves ui_element.name AFTER ingestion. Strip both the
        // tapped view and its responder, including nested component labels.
        for key in fields.allKeys.compactMap({ $0 as? String }) where key.hasPrefix("ui_element.") {
            if key.hasSuffix(".detected_name") || key.hasSuffix(".name") {
                fields[key] = "Control"
            } else if !key.hasSuffix(".name_origin") {
                fields.removeObject(forKey: key)
            }
        }
        if let raw = fields["url.full"] as? String {
            let url = safeURL(raw)
            fields["url.full"] = url
            if fields["url.path"] != nil { fields["url.path"] = URL(string: url)?.path ?? "/" }
        }
        if let name = fields["view.name"] as? String, !Screen.validNames.contains(name) {
            fields["view.name"] = "FinBuddy"
        }
        for key in ["url.query", "url.fragment", "http.request.body", "http.response.body"] {
            fields.removeObject(forKey: key)
        }
    }
}

@MainActor @Observable
final class Monitoring {
    static let shared = Monitoring()
    private static let usageKey = "monitoring.usage"
    private static let replayKey = "monitoring.replay"
    private let defaults: UserDefaults
    private let allowed: Bool
    private(set) var enabled = false
    private(set) var replay = false
    private(set) var applying = false
    private(set) var stoppingReplay = false
    private(set) var warning: String?
    private let gate = OSAllocatedUnfairLock(initialState: false)
    private var started = false
    private var masked = false
    private var generation = 0
    private var currentScreen = Screen.welcome
    private var workspace = Workspace.welcome

    private init() {
        #if DEBUG
        let process = ProcessInfo.processInfo
        let test = process.arguments.contains("-uiTesting")
        defaults = test ? UserDefaults(suiteName: "app.myfinbuddy.ios.rum-tests")! : .standard
        if test && process.arguments.contains("-fresh") {
            defaults.removePersistentDomain(forName: "app.myfinbuddy.ios.rum-tests")
        }
        allowed = test ? process.arguments.contains("-verifyRUM")
            : process.environment["XCTestConfigurationFilePath"] == nil && NSClassFromString("XCTestCase") == nil
        #else
        defaults = .standard
        allowed = true
        #endif
    }

    func start() {
        guard allowed, !enabled, !applying, defaults.object(forKey: Self.usageKey) as? Bool ?? true else { return }
        // A local open or save must never wait on the availability of the network.
        configure(usage: true, replay: defaults.object(forKey: Self.replayKey) as? Bool ?? true, remember: false)
    }

    private func startAgent() {
        started = true
        // Lock the most restrictive policy before opting in. Never fall back to
        // recording with an unknown policy if the SDK rejects the lock.
        do {
            try AgentManager.setLockedMaskingConfiguration(MaskingConfiguration(maskingLevelType: .safest))
            masked = true
        } catch {
            masked = false
        }
        Dynatrace.startupWithInfoPlistSettings()
        Dynatrace.setAutomaticUserActionDetectionEnabled(false)
        let permission = gate
        _ = Dynatrace.addEventModifier { event in
            guard permission.withLock({ $0 }),
                  TelemetryPrivacy.maySend(event.fields) else { return nil }
            let fields = event.fields
            TelemetryPrivacy.sanitize(fields)
            event.fields = fields
            return event
        }
    }

    func configure(usage: Bool, replay requested: Bool, remember: Bool = true,
                   completion: @escaping @Sendable (Bool) -> Void = { _ in }) {
        guard allowed, !applying else { completion(false); return }
        if !started && usage { startAgent() }
        guard started else { completion(false); return }
        applying = true
        generation += 1
        let record = usage && requested && masked
        // Invalidate the upload path synchronously. The agent may take a few
        // seconds to finish changing privacy options and ending its session.
        gate.withLock { $0 = usage }
        stoppingReplay = replay && !record
        if !usage { enabled = false; pending.removeAll() }
        replay = false
        if remember {
            defaults.set(usage, forKey: Self.usageKey)
            defaults.set(record, forKey: Self.replayKey)
        }
        let options = Dynatrace.userPrivacyOptions()
        options.dataCollectionLevel = usage ? .userBehavior : .off
        options.crashReportingOptedIn = usage
        options.screenRecordOptedIn = NSNumber(value: record)
        Dynatrace.applyUserPrivacyOptions(options) { success in
            DispatchQueue.main.async {
                self.stoppingReplay = false
                self.applying = false
                self.gate.withLock { $0 = success && usage }
                self.enabled = success && usage
                self.replay = success && record
                self.warning = !success ? "Couldn’t apply your monitoring preference. Please retry."
                    : (usage && !self.masked ? "Replay is off because masking couldn’t be enabled." : nil)
                if self.enabled {
                    Dynatrace.startView(name: self.currentScreen.name)
                    for event in self.pending { self.report(event) }
                }
                self.pending.removeAll()
                completion(success)
            }
        }
    }

    func show(_ screen: Screen, workspace mode: Workspace? = nil) {
        if let mode { workspace = mode }
        guard currentScreen != screen else { return }
        currentScreen = screen
        if enabled { Dynatrace.startView(name: screen.name) }
    }

    private func begin(_ name: String) -> DTXUserAction? {
        guard enabled else { return nil }
        let action = Dynatrace.createUserAction(configuration: DTXUserActionConfiguration(customName: name))
        action.addEventProperty("event_properties.finbuddy.workspace", value: workspace.telemetryName)
        return action
    }

    // The only buffered values are closed enums. Nothing is persisted by the app.
    private var pending = [BusinessEvent]()

    private func report(_ event: BusinessEvent) {
        guard allowed else { return }
        guard enabled else {
            if applying && defaults.object(forKey: Self.usageKey) as? Bool != false && pending.count < 32 {
                pending.append(event)
            }
            return
        }
        let action = Dynatrace.createUserAction(configuration: DTXUserActionConfiguration(customName: event.name))
        action.addEventProperty("event_properties.finbuddy.workspace", value: event.mode.telemetryName)
        action.addEventProperty("event_properties.finbuddy.outcome", value: event.outcome.rawValue)
        action.complete()
        business(event)
    }

    private func business(_ event: BusinessEvent) {
        guard enabled, !applying else { return }
        Dynatrace.sendBizEvent(withType: event.type, attributes: event.attributes)
    }

    static func reportWorkspace(_ mode: Workspace, opened: Bool) {
        let log = shared
        log.workspace = mode
        log.report(BusinessEvent(mode: mode, activity: opened ? .open : .close, outcome: .succeeded))
    }

    static func tap(_ label: StaticString) {
        shared.begin(String(describing: label))?.complete()
    }

    static func open(_ screen: Screen) {
        let name: String
        switch screen {
        case .editor: name = screen.name
        case .list(let kind):
            switch kind {
            case .income: name = "Open Income"
            case .bill: name = "Open Bills"
            case .budget: name = "Open Budgets"
            case .template: name = "Open Templates"
            case .category: name = "Open Categories"
            case .person: name = "Open People"
            default: name = screen.name
            }
        default: name = "Open " + screen.name
        }
        shared.begin(name)?.complete()
    }

    /// Measure the entire operation, including asynchronous work. A withdrawal
    /// of consent invalidates in-flight actions even if the user opts in again.
    static func measure<T>(_ operation: Operation, _ work: () async throws -> T) async throws -> T {
        let revision = shared.generation
        let mode = shared.workspace
        let action = shared.begin(operation.name)
        var outcome = BusinessEvent.Outcome.failed
        defer {
            if revision == shared.generation {
                action?.addEventProperty("event_properties.finbuddy.outcome", value: outcome.rawValue)
                action?.complete()
                let event = BusinessEvent(mode: mode, activity: .operation(operation), outcome: outcome)
                if action == nil { shared.report(event) } else { shared.business(event) }
            }
        }
        do {
            let result = try await work()
            outcome = .succeeded
            return result
        } catch is CancellationError {
            outcome = .cancelled
            throw CancellationError()
        }
    }
}


extension Workspace {
    var telemetryName: String { self == .device ? "private" : rawValue }
}

/// No free-form payloads. The operation contains a kind and a flag, never the record.
struct BusinessEvent {
    enum Activity { case open, close, operation(Operation) }
    enum Outcome: String { case succeeded, failed, cancelled }
    let mode: Workspace
    let activity: Activity
    let outcome: Outcome
    var name: String {
        switch activity {
        case .open: switch mode {
            case .device: "Open Private Mode"
            case .sample: "Explore sample household"
            case .cloud: "Open synced profile"
            case .welcome: "Open Welcome"
        }
        case .close: mode == .device ? "Leave Private Mode" : "Leave workspace"
        case .operation(let op): op.name
        }
    }
    var type: String {
        let suffix: String
        switch activity {
        case .open: suffix = "workspace.open"
        case .close: suffix = "workspace.close"
        case .operation(let op):
            switch op {
            case .save(let kind, let creating): suffix = kind.name + (creating ? ".create" : ".update")
            case .delete(let kind): suffix = kind.name + ".delete"
            case .pay(let link): suffix = link ? "bill.link" : "bill.pay"
            case .connect: suffix = "auth.google"
            case .refresh: suffix = "profile.refresh"
            case .switchProfile: suffix = "profile.switch"
            case .createProfile: suffix = "profile.create"
            case .acceptInvitation: suffix = "profile.accept"
            case .restoreProfile: suffix = "profile.restore"
            case .invite: suffix = "profile.invite"
            case .changeIcon: suffix = "appearance.icon"
            case .scan: suffix = "receipt.scan"
            case .download: suffix = "receipt.download"
            }
        }
        return "finbuddy.ios." + suffix
    }
    var attributes: [String: String] {
        ["finbuddy.workspace": mode.telemetryName, "finbuddy.outcome": outcome.rawValue,
         "finbuddy.operation": name, "finbuddy.build": Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""]
    }
}
