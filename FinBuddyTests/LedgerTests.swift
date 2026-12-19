import XCTest
import UIKit
import FirebaseCore
import PDFKit
@testable import FinBuddy

final class LedgerTests: XCTestCase {
    func testGreetingUsesDeviceHours() throws {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT:0))
        for (hour,text) in [(0,"Good evening"),(4,"Good evening"),(5,"Good morning"),(11,"Good morning"),
                            (12,"Good afternoon"),(16,"Good afternoon"),(17,"Good evening"),(23,"Good evening")] {
            let date = Date(timeIntervalSince1970:TimeInterval(hour*3600))
            XCTAssertEqual(Greeting.text(at:date,calendar:calendar),text)
        }
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT:5*3600+1800))
        XCTAssertEqual(Greeting.text(at:Date(timeIntervalSince1970:7*3600),calendar:calendar),"Good afternoon")
    }

    func testProviderNamesAndPhotoPrivacy() throws {
        let url = try XCTUnwrap(URL(string:"https://lh3.googleusercontent.com/a/photo"))
        XCTAssertEqual(GoogleIdentity(displayName:"  Maya   Rao  ",photo:url).givenName,"Maya")
        XCTAssertEqual(GoogleIdentity(displayName:"Maya Rao",givenName:"Maya Rose").givenName,"Maya Rose")
        XCTAssertEqual(GoogleIdentity(displayName:nil).givenName,"")
        XCTAssertTrue(GoogleIdentity.allowedPhoto(url))
        XCTAssertFalse(TelemetryPrivacy.maySend(["url.full":url.absoluteString]))
        for value in ["http://lh3.googleusercontent.com/a", "https://notgoogleusercontent.com/a",
                      "https://lh3.googleusercontent.com.example.test/a","file:///photo","https://user@lh3.googleusercontent.com/a"] {
            XCTAssertNil(GoogleIdentity(displayName:nil,photo:URL(string:value)).photo)
        }
    }

    func testDirectoryRolesInvitationAndArchive() throws {
        let group = UUID().uuidString.lowercased()
        let member: JSON = ["id":group,"name":"Sharing","role":"viewer","tools":["income"],"kind":"Business","color":"jade","archived":false]
        var archived = member
        archived["archived"] = true
        archived["role"] = "owner"
        archived["id"] = UUID().uuidString.lowercased()
        let invite: JSON = ["id":UUID().uuidString.lowercased(),"role":"editor","tools":["income"],"profileId":group,"profileName":"Sharing"]
        let directory = try ProfileDirectory(["profiles":[member],"invitations":[invite],"archived":[archived]])
        XCTAssertEqual(directory.profiles.first?.kind,"Business")
        XCTAssertEqual(directory.archived.first?.role,"owner")
        XCTAssertEqual(directory.invitations.first?.profileID,group)
        XCTAssertThrowsError(try SharedProfile(archived))
        XCTAssertThrowsError(try ProfileDirectory(["profiles":[["id":"../"]]]))
        XCTAssertTrue(directory.hasRoom)
        for op in [Operation.createProfile,.acceptInvitation,.restoreProfile,.switchProfile,.invite,.changeIcon] {
            let event = BusinessEvent(mode:.cloud,activity:.operation(op),outcome:.succeeded)
            XCTAssertEqual(event.attributes.count,4)
            XCTAssertFalse(event.attributes.values.contains { $0.contains("Sharing") || $0.contains(group) })
        }
    }
    func testIndianAmountsAndWireUnits() throws {
        XCTAssertEqual(INR.parse("1,23,456.70"),12345670)
        XCTAssertEqual(money(12345670),"₹1,23,456.70")
        XCTAssertEqual(INR.parse("1,00,00,00,000"),INR.maxPaise)
        for invalid in ["-1","0.222","1e6","12,34","360.","", "1,00,00,00,000.01"] {
            XCTAssertNil(INR.parse(invalid))
        }
        let expense = Record(kind:.expense,name:"Lunch",amount:36025,date:"2026-12-13",category:"Food & Dining")
        XCTAssertEqual(expense.payload(shared:false)["amount"] as? Double,360.25)
        let salary = Record(kind:.income,name:"Salary",amount:36025)
        XCTAssertEqual(salary.payload(shared:false)["amountPaise"] as? Int,36025)
        let original: JSON = ["id":"abc","amount":49.95,"category":"Other","date":"2026-12-13T00:00:00.000Z"]
        let read = try Record.read(.expense,original)
        XCTAssertEqual(read.amount,4995)
        XCTAssertEqual(read.date,"2026-12-13")
        XCTAssertEqual(read.title,"Other")
    }

    func testApprovedCashFlowAndDuplicatePayment() throws {
        var book = Ledger.sample()
        let month = Day.month
        XCTAssertEqual(book.summary(month).left,4556000)
        let lunch = Record(kind:.expense,name:"Lunch",amount:36000,category:"Food & Dining")
        try book.apply(.save(lunch,creating:true))
        let bill = try XCTUnwrap(book.summary(month).unpaid.first)
        let change = Change.pay(bill,amount:320000,day:Day.today,link:nil)
        XCTAssertEqual(book.summary(month).left,4520000)
        try book.apply(change)
        try book.apply(change)
        let summary = book.summary(month)
        XCTAssertEqual(summary.left,4520000)
        XCTAssertEqual(summary.due,2250000)
        XCTAssertEqual(summary.spent,1630000)
        let paid = try XCTUnwrap(summary.expenses.first { $0.paymentKey == bill.id })
        try book.apply(.delete(paid))
        XCTAssertEqual(book.summary(month).due,2570000)
        XCTAssertEqual(book.summary(month).left,4520000)
    }

    func testLinkExpenseOnlyOnce() throws {
        var book = Ledger.sample()
        let summary = book.summary(Day.month), link = try XCTUnwrap(summary.expenses.first { $0.paymentKey.isEmpty })
        try book.apply(.pay(summary.unpaid[0],amount:link.amount,day:Day.today,link:link.id))
        XCTAssertEqual(book.summary(Day.month).spent,summary.spent)
        XCTAssertThrowsError(try book.apply(.pay(summary.unpaid[1],amount:link.amount,day:Day.today,link:link.id)))
    }
    func testClampedDueDatesArrearsAndHistory() throws {
        let bill = Record(kind:.bill,name:"Rent",amount:20000,date:"2024-01-31",subtype:"monthly")
        let expense = Record(kind:.expense,name:"Rent",amount:20000,date:"2024-03-02",category:"Housing")
        var book = Ledger(rows:[bill,expense])
        book.payments[bill.id+"_2024-02"] = expense.id
        let feb = book.summary("2024-02",today:"2024-03-03")
        XCTAssertEqual(feb.unpaid.map(\.due),["2024-01-31","2024-02-29"])
        let march = book.summary("2024-03",today:"2024-03-03")
        XCTAssertEqual(march.unpaid.map(\.due),["2024-01-31","2024-03-31"])
        XCTAssertEqual(march.bills.count,3)
        let yearly = Record(kind:.bill,name:"Renewal",amount:100,date:"2024-02-29",subtype:"yearly")
        XCTAssertEqual(Ledger(rows:[yearly]).summary("2025-03").unpaid.map(\.due),["2024-02-29","2025-02-28"])
    }

    func testPlanSeparatesRecordedSavingsAndFutureDeposits() throws {
        var book = Ledger.sample(today:"2026-12-13")
        let g = try XCTUnwrap(book.records(.goal).first)
        XCTAssertEqual(book.assigned(g),2500000)
        XCTAssertEqual(book.forecast(g,month:"2026-12"),7662297)
        XCTAssertEqual(book.records(.holding).total,22500000)
        var duplicate = g
        duplicate.id = "second"
        duplicate.allocations[0].basisPoints = 5001
        XCTAssertThrowsError(try book.apply(.save(duplicate,creating:true)))
        var r = try XCTUnwrap(book.records(.schedule).first)
        r.annualRate = 0
        r.balanceThrough = "2027-01"
        try book.apply(.save(r,creating:false))
        XCTAssertEqual(book.forecast(g,month:"2026-12"),6500000)
        r.annualRate = 2
        r.endMonth = "2200-12"
        XCTAssertNil(Projection.deposit(r,from:r.month,through:"2200-12"))
    }

    func testPermissionsAndIdentifiers() throws {
        var book = Ledger.sample()
        book.role = "viewer"
        XCTAssertThrowsError(try book.apply(.delete(book.rows[0])))
        book.role = "editor"
        book.tools = ["expenses"]
        XCTAssertThrowsError(try book.apply(.save(Record(kind:.income,name:"Salary",amount:100),creating:true)))
        XCTAssertThrowsError(try API(session:""))
        for id in ["../x","..",".","a/b","", "\n"] { XCTAssertThrowsError(try API.segment(id)) }
        XCTAssertEqual(try API.segment("a#?"),"a%23%3F")
    }

    func testReceiptTotalAndPrivacy() throws {
        let text = "Udupi Café\n13/12/2025\nSubtotal 410\nDiscount 50\nGrand total ₹360.25\nTotal tax 12\nUPI"
        let result = ReceiptHints.parse(text)
        XCTAssertEqual(result.total,36025)
        XCTAssertEqual(result.date,"2025-12-13")
        XCTAssertEqual(result.name,"Udupi Café")
        XCTAssertEqual(result.app,"UPI")
        XCTAssertEqual(result.category,"Food & Dining")
        XCTAssertNil(ReceiptHints.parse("Subtotal 45\nTax 6\nOrder 345").total)
        let data = Data("test".utf8)
        let expense = Record(kind:.expense,receipt:Receipt(name:"file.pdf",type:"application/pdf",bytes:data))
        XCTAssertNil(expense.payload(shared:false)["receipt"])
        XCTAssertEqual((expense.payload(shared:true)["receipt"] as? JSON)?["bytes"] as? String,data.base64EncodedString())
    }

    @MainActor func testPDFReview() async throws {
        let pdf = UIGraphicsPDFRenderer(bounds:CGRect(x:0,y:0,width:350,height:500)).pdfData { context in
            context.beginPage()
            ("Udupi Cafe\nGrand total 360.00\nUPI" as NSString).draw(in:CGRect(x:20,y:20,width:300,height:300),withAttributes:[.font:UIFont.systemFont(ofSize:20)])
        }
        let (file,hints) = try await ReceiptReader.prepare(pdf)
        XCTAssertEqual(file.type,"application/pdf")
        XCTAssertEqual(hints.total,36000)
    }

    func testProtectedStorageAndFailedDecode() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = LocalFile(root:root)
        let fixture = Ledger.sample()
        try await file.write(fixture)
        let loaded = try await file.read()
        XCTAssertEqual(loaded.rows,fixture.rows)
        let path = root.appendingPathComponent("ledger-v1.sealed")
        let ciphertext = try Data(contentsOf:path)
        XCTAssertNil(ciphertext.range(of:Data("Chai and breakfast".utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(Ledger.self,from:ciphertext))
        #if !targetEnvironment(simulator)
        let attrs = try FileManager.default.attributesOfItem(atPath:path.path)
        XCTAssertEqual(attrs[.protectionKey] as? FileProtectionType,.complete)
        #endif
        var corrupt = ciphertext
        corrupt[corrupt.count-1] ^= 1
        try corrupt.write(to:path)
        do { _ = try await file.read(); XCTFail("Should not replace invalid data") } catch {}
        XCTAssertEqual(try Data(contentsOf:path),corrupt)
    }
}

final class MonitoringTests: XCTestCase {
    func testPrivateStringsNeverBecomeActionNames() {
        for kind in Kind.allCases {
            let r = Record(kind: kind, name: "private test", amount: 541827)
            XCTAssertEqual(Operation(.save(r, creating: true)).name, "Save " + kind.name)
            XCTAssertEqual(Operation(.save(r, creating: false)).name, "Update " + kind.name)
            XCTAssertEqual(Operation(.delete(r)).name, "Delete " + kind.name)
            XCTAssertEqual(Sheet.record(r, false).screen.name, "Edit " + kind.name)
        }
        XCTAssertEqual(Operation.pay(link: true).name, "Link bill payment")
        XCTAssertEqual(Operation.pay(link: false).name, "Record bill payment")
    }

    func testScrubProfileAndReceiptPaths() {
        XCTAssertEqual(TelemetryPrivacy.safeURL("https://myfinbuddy.app/api/v1/profiles/abc/expenses/def/receipt?cursor=123#section"),
                       "https://myfinbuddy.app/api/v1/profiles/_/expenses/_/receipt")
        XCTAssertEqual(TelemetryPrivacy.safeURL("file:///path/secret.jpg"), "https://redacted.invalid/")
        XCTAssertEqual(TelemetryPrivacy.safeURL("https://other.example/api/v1/profile"), "https://redacted.invalid/")
    }

    func testSuppressRawTouchLabelsAndKeepActions() {
        XCTAssertFalse(TelemetryPrivacy.maySend(["characteristics.has_user_interaction": true]))
        XCTAssertFalse(TelemetryPrivacy.maySend(["interaction.type": "touch"]))
        XCTAssertTrue(TelemetryPrivacy.maySend(["user_action.custom_name": "Open Savings"]))
    }

    func testPrivateEventsUseFixedFields() {
        let secret = "fixture-private-note"
        let row = Record(kind:.expense, name:secret, amount:73455, category:secret)
        let operation = Operation(Change.save(row, creating:true))
        let event = BusinessEvent(mode:.device, activity:.operation(operation), outcome:.succeeded)
        XCTAssertEqual(event.type, "finbuddy.ios.expense.create")
        XCTAssertEqual(event.attributes["finbuddy.workspace"], "private")
        XCTAssertEqual(event.attributes["finbuddy.outcome"], "succeeded")
        XCTAssertEqual(Set(event.attributes.keys), ["finbuddy.build","finbuddy.workspace","finbuddy.outcome","finbuddy.operation"])
        XCTAssertFalse(event.attributes.description.contains(secret))
        XCTAssertFalse(event.attributes.description.contains("73455"))
        XCTAssertFalse(TelemetryPrivacy.maySend(["url.full":"https://accounts.google.com/oauth?code=private"]))
        XCTAssertFalse(TelemetryPrivacy.maySend(["url.full":"https://firebasestorage.googleapis.com/v0/b/bucket/o/secret"]))
    }

    func testStripInteractionValuesBeforeUpload() {
        let data: NSMutableDictionary = [
            "ui_element.detected_name": "sensitive",
            "ui_element.components": ["sensitive"],
            "ui_element.responder.detected_name": "sensitive",
            "ui_element.responder.components": [["name": "sensitive"]],
            "ui_element.id": "sensitive", "url.query": "sensitive",
            "url.full": "https://myfinbuddy.app/api/v1/bills/sensitive/payments",
            "url.path": "/api/v1/bills/sensitive/payments",
            "user_action.custom_name": "Record bill payment"
        ]
        TelemetryPrivacy.sanitize(data)
        XCTAssertFalse(data.description.contains("sensitive"))
        XCTAssertEqual(data["user_action.custom_name"] as? String, "Record bill payment")
        XCTAssertEqual(data["url.path"] as? String, "/api/v1/bills/_/payments")
    }
}

@MainActor final class PrivateModeTests: XCTestCase {
    func testGoogleRegistrationAndURLHandler() async throws {
        AppServices.activate()
        let app = try XCTUnwrap(FirebaseApp.app())
        XCTAssertEqual(app.options.bundleID, "app.myfinbuddy.ios")
        XCTAssertEqual(app.options.projectID, "finbuddy-2025")
        XCTAssertEqual(app.options.googleAppID, "1:1080442347255:ios:84a5f1d606f613ba2cfdf2")
        XCTAssertFalse(app.isDataCollectionDefaultEnabled)
        XCTAssertTrue(AppServices.firebaseActive)
        let client = try XCTUnwrap(app.options.clientID)
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey:"GIDClientID") as? String, client)
        let expected = client.split(separator:".").reversed().joined(separator:".")
        let schemes = Bundle.main.object(forInfoDictionaryKey:"CFBundleURLTypes") as? [[String:Any]]
        XCTAssertEqual(schemes?.first?["CFBundleURLSchemes"] as? [String], [expected])
        XCTAssertFalse(Monitoring.shared.enabled)
        XCTAssertFalse(Monitoring.shared.replay)
    }
    func testSameCollectionsAndOwnerBoundReceipts() throws {
        XCTAssertEqual(PersonalSchema.collections[.income], "householdIncome")
        XCTAssertEqual(PersonalSchema.collections[.template], "templates")
        XCTAssertEqual(PersonalSchema.collections[.category], "customCategories")
        XCTAssertEqual(PersonalSchema.appDocument("Local / Card"), "app-local%20%2F%20card")
        let url = "https://firebasestorage.googleapis.com/v0/b/bucket/o/prod%2Freceipts%2Fowner%2Fbill.jpg?alt=media"
        XCTAssertEqual(PersonalSchema.receiptPath(url,uid:"owner",bucket:"bucket",emulator:false),"prod/receipts/owner/bill.jpg")
        XCTAssertNil(PersonalSchema.receiptPath(url,uid:"other",bucket:"bucket",emulator:false))
        XCTAssertNil(PersonalSchema.receiptPath(url,uid:"owner",bucket:"other",emulator:false))
        XCTAssertNil(PersonalSchema.receiptPath(url.replacingOccurrences(of:"bill.jpg",with:"..%2Fleak"),uid:"owner",bucket:"bucket",emulator:false))
        XCTAssertThrowsError(try API(session:"test",profileID:"../other"))
    }

    func testOfflineReceiptAndLedgerPersistence() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = LocalFile(root: root)
        var book = try await file.read()
        XCTAssertTrue(book.rows.isEmpty)
        for kind in Kind.allCases { XCTAssertTrue(book.allows(kind)) }
        var expense = Record.new(.expense,month: Day.month)
        expense.amount = 72000
        expense.name = "Private receipt"
        expense.category = "Food & Dining"
        expense.note = "Lunch"
        expense.receipt = Receipt(name: "private.pdf", type: "application/pdf", bytes: Data("receipt-fixture".utf8))
        try book.apply(.save(expense,creating:true))
        try await file.write(book)
        let data = try Data(contentsOf: root.appendingPathComponent("ledger-v1.sealed"))
        XCTAssertNil(data.range(of: Data("Private receipt".utf8)))
        XCTAssertNil(data.range(of: Data("receipt-fixture".utf8).base64EncodedData()))
        let reopened = try await LocalFile(root: root).read()
        XCTAssertEqual(reopened.records(.expense).first?.receipt, expense.receipt)
        XCTAssertEqual(reopened.rows,book.rows)
    }
}

extension LedgerTests {
    func testCategoryArtwork() {
        let ledger = Ledger()
        let icons = PersonalSchema.categories.map { ledger.categoryMark($0).icon }
        XCTAssertEqual(icons, ["dining","transport","shopping","entertainment","utilities",
                               "health","education","travel","note"])
        XCTAssertEqual(ledger.categoryMark(" Bills & UTILITIES ").tone, 0x825100)
        XCTAssertEqual(ledger.categoryMark("Health & Medical"), ledger.categoryMark("Healthcare"))
        XCTAssertEqual(ledger.categoryMark("Housing").icon, "home")
        XCTAssertEqual(ledger.categoryMark("Unknown historical category"), .other)
        for name in ["Dining","Transport","Shopping","Entertainment","Utilities",
                     "Health","Education","Travel","Other","Groceries"] {
            XCTAssertNotNil(UIImage(named:"Category" + name), name)
        }
    }

    func testCustomCategoryArtwork() {
        let custom = Record(kind:.category, name:"Produce", color:"#045A47", icon:"groceries")
        let legacy = Record(kind:.category, name:"Commute", color:"#305FA6", icon:"🚗")
        let ledger = Ledger(rows:[custom,legacy])
        XCTAssertEqual(ledger.categoryMark(" produce "), CategoryMark(icon:"groceries", tone:0x045A47))
        XCTAssertEqual(ledger.categoryMark("commute").icon, "transport")
        XCTAssertEqual(CategoryMark.custom("✈️", "invalid"), CategoryMark(icon:"travel", tone:0x6245C6))
        for kind in [Kind.expense, .budget, .template] {
            let item = Record(kind:kind, name:"Coffee", category:"Commute")
            XCTAssertEqual(ledger.categoryMark(for:item), ledger.categoryMark(for:legacy))
        }
        XCTAssertNil(ledger.categoryMark(for:Record(kind:.income)))
        XCTAssertEqual(legacy.payload(shared:false)["icon"] as? String, "🚗")
    }
}
