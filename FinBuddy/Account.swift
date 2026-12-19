import Foundation
import UIKit
import FirebaseCore
@preconcurrency import FirebaseAuth
@preconcurrency import FirebaseFirestore
@preconcurrency import FirebaseStorage
import GoogleSignIn

/// Google presents the account picker. Only Firebase credentials are used to read FinBuddy data.
@MainActor enum GoogleAccount {
    static func signIn(onAuthenticating: @MainActor () -> Void) async throws -> User {
        AppServices.activate()
        guard let client = FirebaseApp.app()?.options.clientID,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }),
              var presenter = scene.keyWindow?.rootViewController else {
            throw Feedback("Couldn’t open Google Sign-In. Return to FinBuddy and try again.")
        }
        while let next = presenter.presentedViewController { presenter = next }
        let google = GIDSignIn.sharedInstance
        google.configuration = GIDConfiguration(clientID: client)
        do {
            let result = try await google.signIn(withPresenting: presenter)
            guard let token = result.user.idToken?.tokenString else { throw APIError.denied(401) }
            onAuthenticating()
            let credential = GoogleAuthProvider.credential(withIDToken: token, accessToken: result.user.accessToken.tokenString)
            return try await Auth.auth().signIn(with: credential).user
        } catch let error as NSError {
            if error.domain == kGIDSignInErrorDomain && error.code == GIDSignInError.canceled.rawValue {
                throw CancellationError()
            }
            throw Feedback("Couldn’t sign in with Google. Check your connection and try again.")
        }
    }

    static func restore() -> User? {
        AppServices.activate()
        return Auth.auth().currentUser
    }

    static func signOut() throws {
        guard AppServices.firebaseActive else { return }
        do { try Auth.auth().signOut() }
        catch { throw Feedback("Couldn’t sign out. Unlock your iPhone and try again.") }
        GIDSignIn.sharedInstance.signOut()
    }
}

struct GoogleIdentity: Equatable, Sendable {
    let displayName: String
    let givenName: String
    let photo: URL?

    init(displayName: String?, givenName: String? = nil, photo: URL? = nil) {
        let full = displayName?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        let first = givenName?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        self.displayName = full
        self.givenName = first.isEmpty ? full.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? "" : first
        self.photo = photo.flatMap { Self.allowedPhoto($0) ? $0 : nil }
    }

    static func allowedPhoto(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased(),
              url.user == nil, url.password == nil, url.port == nil else { return false }
        return host.hasSuffix(".googleusercontent.com") || host == "lh3.google.com"
    }

    @MainActor init(user: User) {
        let provider = user.providerData.first { $0.providerID == "google.com" }
        let google = GIDSignIn.sharedInstance.currentUser
        let profile = provider != nil && google?.userID == provider?.uid ? google?.profile : nil
        let photo = [profile?.imageURL(withDimension: 288), provider?.photoURL, user.photoURL]
            .compactMap { $0 }.first(where: Self.allowedPhoto)
        self.init(displayName:profile?.name ?? provider?.displayName ?? user.displayName,
                  givenName:profile?.givenName, photo:photo)
    }
}

@MainActor final class Account {
    let profileID: String?
    let user: User
    let personal: PersonalLedger?
    let firebase: FirebaseApp
    let emulator: Bool

    private static let database: Firestore = {
        let store = Firestore.firestore()
        let settings = store.settings
        settings.cacheSettings = MemoryCacheSettings()
        store.settings = settings
        return store
    }()

    init(user: User, profileID: String? = nil) throws {
        guard let app = FirebaseApp.app(), user.uid == Auth.auth().currentUser?.uid else { throw APIError.denied(401) }
        _ = try API.segment(user.uid)
        self.user = user
        self.firebase = app
        self.profileID = profileID
        emulator = false
        personal = profileID == nil ? PersonalLedger(uid:user.uid, db:Self.database, storage:Storage.storage()) : nil
    }

    #if DEBUG
    /// Used only by a local emulator run with a named app and an isolated project.
    init(testUser: User, firebase: FirebaseApp, db: Firestore, storage: Storage, profileID: String? = nil) throws {
        guard firebase.options.projectID == "demo-finbuddy", db.settings.host == "127.0.0.1:8080" else { throw APIError.malformed }
        self.firebase = firebase
        user = testUser
        self.profileID = profileID
        emulator = true
        personal = profileID == nil ? PersonalLedger(uid:user.uid, db:db, storage:storage, emulator:true) : nil
    }
    #endif

    private func client() async throws -> API {
        guard let current = Auth.auth(app:firebase).currentUser, current.uid == user.uid else { throw APIError.denied(401) }
        let session: String
        do { session = try await current.getIDToken() }
        catch { throw Auth.auth(app:firebase).currentUser == nil ? APIError.denied(401) : APIError.disconnected }
        return try API(session:session, profileID:profileID, emulator:emulator)
    }

    func directory() async throws -> ProfileDirectory { try await client().directory() }
    func update(_ action: ProfileAction) async throws -> SharedProfile { try await client().changeProfile(action) }
    func invite(_ address: String, role: String, tools: [String]) async throws {
        try await client().invite(address, role:role, tools:tools)
    }

    func selecting(_ id: String?) throws -> Account {
        #if DEBUG
        if emulator {
            return try Account(testUser:user, firebase:firebase, db:Firestore.firestore(app:firebase),
                               storage:Storage.storage(app:firebase), profileID:id)
        }
        #endif
        return try Account(user:user,profileID:id)
    }

    func load() async throws -> Ledger {
        let api = try await client()
        if let personal {
            var book = try await personal.load()
            book.profileName = user.displayName ?? "Personal"
            do { return try await api.withPlan(book) }
            catch APIError.denied(401) { throw APIError.denied(401) }
            catch {
                // A separate planning service failure must never empty the owner's ledger.
                book.tools.remove("finvision")
                book.revision = 0
                return book
            }
        }
        return try await api.sharedBook()
    }

    func send(_ change: Change, revision: Int) async throws {
        guard Auth.auth(app:firebase).currentUser?.uid == user.uid else { throw APIError.denied(401) }
        if let personal, !change.kind.plan {
            try await personal.send(change)
        } else {
            try await client().send(change, revision:revision)
        }
    }

    func download(_ row: Record) async throws -> Receipt {
        guard Auth.auth(app:firebase).currentUser?.uid == user.uid else { throw APIError.denied(401) }
        if let personal { return try await personal.download(row) }
        return try await client().download(row)
    }

    func stop() { personal?.stop() }
}
