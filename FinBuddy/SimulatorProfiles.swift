#if DEBUG && targetEnvironment(simulator)
import Foundation
import FirebaseCore
@preconcurrency import FirebaseAuth
@preconcurrency import FirebaseFirestore
@preconcurrency import FirebaseStorage

// Only the UI-test sandbox can start this disposable, loopback-only account.
@MainActor enum SimulatorProfiles {
    static func open(fresh: Bool) async throws -> Account {
        let options = FirebaseOptions(googleAppID:"1:123456789:ios:abcdef1234567890", gcmSenderID:"123456789")
        options.projectID = "demo-finbuddy"
        options.apiKey = "emulator-only"
        options.storageBucket = "demo-finbuddy.appspot.com"
        let name = "ProfilesUITests"
        FirebaseApp.configure(name:name,options:options)
        guard let app = FirebaseApp.app(name:name) else { throw APIError.malformed }
        app.isDataCollectionDefaultEnabled = false
        let auth = Auth.auth(app:app)
        auth.useEmulator(withHost:"127.0.0.1",port:9099)
        let db = Firestore.firestore(app:app)
        let settings = db.settings
        settings.host = "127.0.0.1:8080"
        settings.isSSLEnabled = false
        settings.cacheSettings = MemoryCacheSettings()
        db.settings = settings
        let storage = Storage.storage(app:app)
        storage.useEmulator(withHost:"127.0.0.1",port:9199)
        if !fresh, let user = auth.currentUser {
            return try Account(testUser:user, firebase:app, db:db, storage:storage)
        }
        let user = try await auth.createUser(withEmail: UUID().uuidString+"@example.test", password: UUID().uuidString).user
        let info = user.createProfileChangeRequest()
        info.displayName = "Maya Rao"
        try await info.commitChanges()
        let account = try Account(testUser:user, firebase:app, db:db, storage:storage)
        for record in [
            Record(kind:.income,name:"Salary",amount:8600000,date:Day.today),
            Record(kind:.expense,name:"Groceries",amount:1320000,date:Day.today,category:"Food & Dining",app:"Cash"),
            Record(kind:.bill,name:"Home loan",amount:2050000,date:Day.today,subtype:"monthly"),
            Record(kind:.bill,name:"Broadband",amount:99000,date:Day.today,subtype:"monthly")
        ] {
            try await account.send(.save(record,creating:true),revision:0)
        }
        for (title, kind, color) in [("Our home","Household","rose"),("Design studio","Business","ocean")] {
            let group = try await account.update(.create(id:UUID().uuidString.lowercased(),name:title,kind:kind,color:color))
            let shared = try account.selecting(group.id)
            try await shared.send(.save(Record(kind:.income,name:"Income",amount:2400000,date:Day.today),creating:true),revision:0)
        }
        return account
    }
}
#endif
