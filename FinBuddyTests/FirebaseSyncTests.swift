#if DEBUG
import XCTest
import FirebaseCore
@preconcurrency import FirebaseAuth
@preconcurrency import FirebaseFirestore
@preconcurrency import FirebaseStorage
@testable import FinBuddy

/// This target only runs against the local Firebase emulators. It never signs
/// in to an existing Google account or writes into the shipping project.
@MainActor final class FirebaseSyncTests: XCTestCase {
    // A failed upload or assertion must not leave the named emulator app in
    // FirebaseApp.allApps when the next test configures the default app.
    private func registerCleanup(for name: String) {
        addTeardownBlock { @MainActor in
            guard let app = FirebaseApp.app(name:name) else { return }
            do {
                try Auth.auth(app:app).signOut()
                try await Firestore.firestore(app:app).terminate()
            } catch { XCTFail("Could not close the emulator session") }
            let deleted = await app.delete()
            XCTAssertTrue(deleted, "Could not remove the emulator app")
        }
    }

    func testOwnerSyncAndSharedProfile() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["FB_FIREBASE_EMULATORS"] == "1",
                          "Start the demo-finbuddy Firebase emulators to exercise account sync.")
        let options = FirebaseOptions(googleAppID:"1:123456789:ios:abcdef1234567890", gcmSenderID:"123456789")
        options.projectID = "demo-finbuddy"
        options.apiKey = "emulator-only"
        options.storageBucket = "demo-finbuddy.appspot.com"
        let name = "FinBuddyEmulator"
        FirebaseApp.configure(name:name,options:options)
        registerCleanup(for:name)
        let app = try XCTUnwrap(FirebaseApp.app(name:name))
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
        let user = try await auth.createUser(withEmail:UUID().uuidString + "@example.test",
                                             password:UUID().uuidString).user
        let account = try Account(testUser:user,firebase:app,db:db,storage:storage)
        let root = db.document("prod/data/users/" + user.uid)
        let month = Day.month
        let income = Record(kind:.income,name:"Test income",amount:3100000,date:Day.today)
        let bill = Record(kind:.bill,name:"Internet",amount:95000,date:Day.today,subtype:"monthly")
        var row = Record(kind:.expense,name:"Lunch",amount:72500,date:Day.today,category:"Food & Dining",app:"Test Card")
        let initial = try await account.load()
        XCTAssertTrue(initial.rows.isEmpty)
        for record in [income,row,bill] { try await account.send(.save(record,creating:true), revision:0) }
        try await account.send(.save(income,creating:true),revision:0)
        let stored = try await root.collection("expenses").document(row.id).getDocument(source:.server)
        XCTAssertEqual(stored.get("amount") as? Double,725)
        let salary = try await root.collection("householdIncome").document(income.id).getDocument(source:.server)
        XCTAssertEqual(salary.get("amountPaise") as? Int,3100000)
        let second = try await account.load()
        XCTAssertTrue(second.apps.contains("Test Card"))
        XCTAssertEqual(second.records(.income).count,1)
        XCTAssertEqual(second.summary(month).left,income.amount - row.amount - bill.amount)
        let occurrence = try XCTUnwrap(second.summary(month).unpaid.first)
        for _ in 0..<2 {
            try await account.send(.pay(occurrence,amount:bill.amount,day:Day.today,link:nil),revision:0)
        }
        let paid = try await account.load()
        XCTAssertEqual(paid.summary(month).unpaid.count,0)
        XCTAssertEqual(paid.summary(month).left,income.amount - row.amount - bill.amount)
        XCTAssertEqual(paid.records(.expense).count,2)

        // A write from a second client must be visible on the next read.
        try await stored.reference.updateData(["amount":805.25])
        row.amount = 88000
        do {
            try await account.send(.save(row,creating:false),revision:0)
            XCTFail("Stale edit overwrote another client's change")
        } catch { XCTAssertEqual(error as? APIError,.denied(409)) }
        let updated = try await account.load()
        XCTAssertEqual(updated.records(.expense).first(where: { $0.id == row.id })?.amount,80525)
        try await account.send(.save(row,creating:false),revision:0)
        let approved = try await account.load()
        XCTAssertEqual(approved.records(.expense).first(where: { $0.id == row.id })?.amount,88000)
        let receipt = Receipt(name:"test.pdf",type:"application/pdf",bytes:Data("%PDF-1.7 Synthetic fixture".utf8))
        row.receipt = receipt
        try await account.send(.save(row,creating:false),revision:0)
        let withFile = try await account.load()
        let persisted = try XCTUnwrap(withFile.records(.expense).first { $0.id == row.id })
        XCTAssertTrue(persisted.hasReceipt)
        let downloaded = try await account.download(persisted)
        XCTAssertEqual(downloaded.bytes,receipt.bytes)
        try await account.send(.delete(persisted),revision:0)
        let afterDelete = try await account.load()
        XCTAssertFalse(afterDelete.records(.expense).contains { $0.id == row.id })

        let groupID = UUID().uuidString.lowercased()
        let change = ProfileAction.create(id:groupID,name:"Test home",kind:"Household",color:"rose")
        let added = try await account.update(change)
        XCTAssertEqual(added.name,"Test home")
        let repeated = try await account.update(change)
        XCTAssertEqual(repeated.id,added.id)
        let profiles = try await account.directory().profiles
        XCTAssertEqual(profiles.first?.id,groupID)
        let group = try account.selecting(groupID)
        let shared = try await group.load()
        XCTAssertTrue(shared.rows.isEmpty)
        try await group.send(.save(income,creating:true),revision:0)
        let groupIncome = try await group.load().records(.income)
        XCTAssertEqual(groupIncome.first?.amount,income.amount)
        let personal = try await account.load()
        XCTAssertEqual(personal.records(.income).count,1)
        let email = UUID().uuidString.lowercased()+"@example.test"
        try await group.invite(email,role:"viewer",tools:["income"])
        try await verifyInvitation(options:options, email:email, groupID:groupID, income:income)

        // Archive via the web contract, then restore from the native directory.
        let url = try XCTUnwrap(URL(string:"http://127.0.0.1:5001/demo-finbuddy/asia-south1/finbuddyApi/api/v1/profiles/"+groupID))
        var req = URLRequest(url:url)
        req.httpMethod = "PATCH"
        req.setValue("Bearer " + (try await user.getIDToken()),forHTTPHeaderField:"Authorization")
        req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject:["archived":true])
        let (_,response) = try await URLSession.shared.data(for:req)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode,200)
        let archived = try await account.directory()
        XCTAssertTrue(archived.profiles.isEmpty)
        let target = try XCTUnwrap(archived.archived.first)
        XCTAssertEqual(target.id,groupID)
        let restored = try await account.update(.restore(target))
        XCTAssertFalse(restored.archived)
        let reopened = try await group.load()
        XCTAssertEqual(reopened.records(.income).count,1)
        try auth.signOut()
        do {
            _ = try await account.load()
            XCTFail("The signed-out session was reused")
        } catch { XCTAssertEqual(error as? APIError,.denied(401)) }
    }

    private func verifyInvitation(options:FirebaseOptions,email:String,groupID:String,income:Record) async throws {
        let name = "FinBuddyViewerEmulator"
        FirebaseApp.configure(name:name,options:options)
        registerCleanup(for:name)
        let app = try XCTUnwrap(FirebaseApp.app(name:name))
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
        let viewer = try await auth.createUser(withEmail:email,password:UUID().uuidString).user
        let account = try Account(testUser:viewer,firebase:app,db:db,storage:storage)
        let pending = try await account.directory()
        XCTAssertTrue(pending.invitations.isEmpty)
        // Use the Auth emulator's out-of-band inbox. This cannot contact a real mailbox.
        try await viewer.sendEmailVerification()
        let inbox = try XCTUnwrap(URL(string:"http://127.0.0.1:9099/emulator/v1/projects/demo-finbuddy/oobCodes"))
        let (data,_) = try await URLSession.shared.data(from:inbox)
        let codes = (try JSONSerialization.jsonObject(with:data) as? JSON)?["oobCodes"] as? [JSON]
        let verification = try XCTUnwrap(codes?.last(where:{ $0.string("email") == email })?["oobCode"] as? String)
        try await auth.applyActionCode(verification)
        try await viewer.reload()
        _ = try await viewer.getIDToken(forcingRefresh:true)
        let verified = try await account.directory()
        let invite = try XCTUnwrap(verified.invitations.first)
        XCTAssertEqual(invite.role,"viewer")
        let shared = try await account.update(.accept(invite))
        XCTAssertEqual(shared.id,groupID)
        let selected = try account.selecting(shared.id)
        let ledger = try await selected.load()
        XCTAssertEqual(ledger.role,"viewer")
        XCTAssertEqual(ledger.tools,["income"])
        XCTAssertEqual(ledger.records(.income).first?.amount,income.amount)
        do {
            try await selected.send(.save(Record(kind:.income,name:"Read only",amount:200,date:Day.today),creating:true),revision:0)
            XCTFail("Viewer was allowed to write")
        } catch { XCTAssertEqual(error as? APIError,.denied(403)) }
        try auth.signOut()
    }
}
#endif
