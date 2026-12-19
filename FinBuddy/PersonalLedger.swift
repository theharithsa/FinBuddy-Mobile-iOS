import Foundation
@preconcurrency import FirebaseFirestore
@preconcurrency import FirebaseStorage

/// Collection names and field units match the personal FinBuddy web workspace.
enum PersonalSchema {
    static let platforms = ["Cash", "Other", "Swiggy", "Zomato", "UberEats", "Dunzo", "Amazon", "Flipkart", "Myntra", "Nykaa", "BigBasket", "Grofers/Blinkit", "JioMart", "Meesho", "Ola", "Uber", "Rapido", "Metro", "IRCTC", "RedBus", "Netflix", "Amazon Prime", "Disney+ Hotstar", "Zee5", "SonyLIV", "YouTube Premium", "Spotify", "BookMyShow", "Paytm", "PhonePe", "Google Pay", "CRED", "MobiKwik", "Practo", "1mg", "PharmEasy", "BYJU\\", "Unacademy", "Vedantu", "MakeMyTrip", "Cleartrip", "Goibibo", "OYO", "Airbnb"]
    static let people = ["default-0": "Myself", "default-1": "Spouse/Partner", "default-2": "Family", "default-3": "Kids", "default-4": "Parents", "default-5": "Friends", "default-6": "Colleagues"]
    static let categories = ["Food & Dining", "Transportation", "Shopping", "Entertainment", "Bills & Utilities", "Healthcare", "Education", "Travel", "Other"]
    static let collections: [Kind:String] = [
        .income:"householdIncome", .bill:"householdBills", .holding:"householdHoldings",
        .expense:"expenses", .template:"templates", .budget:"budgets",
        .category:"customCategories", .person:"customPeople"
    ]
    static let payments = "householdBillPayments"
    static let apps = "expenseApps"
    static let all = Array(collections.values) + [payments, apps]

    static func appDocument(_ value: String) -> String? {
        let name = value.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator:" ")
        guard !name.isEmpty, name.utf16.count <= 80,
              !platforms.contains(where: { $0.lowercased() == name.lowercased() }) else { return nil }
        let allowed = CharacterSet(charactersIn:"abcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")
        return name.lowercased().addingPercentEncoding(withAllowedCharacters:allowed).map { "app-" + $0 }
    }

    static func receiptPath(_ value: String?, uid: String, bucket: String, emulator: Bool) -> String? {
        guard let value, let url = URLComponents(string:value), url.user == nil, url.password == nil else { return nil }
        let hostOK = emulator
            ? url.scheme == "http" && ["127.0.0.1","localhost"].contains(url.host) && url.port == 9199
            : url.scheme == "https" && url.host == "firebasestorage.googleapis.com" && (url.port == nil || url.port == 443)
        let folder = "prod/receipts/" + uid + "/"
        let prefix = "/v0/b/" + bucket + "/o/" + folder
        guard hostOK, url.path.hasPrefix(prefix) else { return nil }
        let file = String(url.path.dropFirst(prefix.count))
        guard (try? API.segment(file)) != nil else { return nil }
        return folder + file
    }

    static func fields(_ record: Record, uid: String, creating: Bool, timestamp: String) -> JSON {
        var values = record.payload(shared:false)
        if creating {
            if [.expense,.template,.category,.person].contains(record.kind) { values["createdAt"] = timestamp }
            if record.kind == .budget { values["spent"] = 0.0 }
            if [.category,.person].contains(record.kind) {
                values["isPublic"] = false
                values["userId"] = uid
                values["createdBy"] = "FinBuddy member"
            }
        }
        return values
    }
}

@MainActor final class PersonalLedger {
    private let uid: String
    private let db: Firestore
    private let owner: DocumentReference
    private let storage: Storage
    private let emulator: Bool
    private var reviewed: [String:[String:JSON]] = [:]
    private var listeners: [ListenerRegistration] = []

    init(uid: String, db: Firestore, storage: Storage, emulator: Bool = false) {
        self.uid = uid
        self.db = db
        self.storage = storage
        self.emulator = emulator
        owner = db.collection("prod/data/users").document(uid)
    }

    private func attachment(_ fields: JSON?) -> StorageReference? {
        guard let path = PersonalSchema.receiptPath(fields?["receiptUrl"] as? String, uid:uid,
                                                    bucket:storage.reference().bucket, emulator:emulator) else { return nil }
        return storage.reference(withPath:path)
    }

    private func decode(collection: String, snapshot: QuerySnapshot, into book: inout Ledger) throws -> [String:JSON] {
        let data = Dictionary(uniqueKeysWithValues: snapshot.documents.map { ($0.documentID, $0.data()) })
        if collection == PersonalSchema.payments {
            book.payments = try data.mapValues { try $0.required("expenseId") }
        } else if collection == PersonalSchema.apps {
            book.apps = Array(Set(PersonalSchema.platforms + data.values.compactMap { $0["name"] as? String })).sorted()
        } else if let kind = PersonalSchema.collections.first(where: { $0.value == collection })?.key {
            let rows = try data.map { id, fields in
                var value = fields
                value["id"] = id
                if kind == .expense {
                    value["hasReceipt"] = attachment(fields) != nil
                    value.removeValue(forKey:"receiptUrl")
                }
                return try Record.read(kind,value)
            }
            book.rows.removeAll { $0.kind == kind }
            book.rows += rows.sorted { ($0.date,$0.id) > ($1.date,$1.id) }
        }
        return data
    }

    func load() async throws -> Ledger {
        var book = Ledger()
        book.builtin = PersonalSchema.categories
        book.contacts = PersonalSchema.people
        var staged: [String:[String:JSON]] = [:]
        let source = owner
        do {
            try await withThrowingTaskGroup(of:(String,QuerySnapshot).self) { group in
                for name in PersonalSchema.all {
                    group.addTask { (name, try await source.collection(name).getDocuments(source:.server)) }
                }
                for try await (name, snapshot) in group {
                    staged[name] = try decode(collection:name, snapshot:snapshot, into:&book)
                }
            }
        } catch { throw Self.failure(error) }
        reviewed = staged
        return book
    }

    /// Only the active account owns listeners. A late callback cannot replace
    /// a form's snapshot, another profile or an on-device workspace.
    func observe(in store: Store) {
        stop()
        for name in PersonalSchema.all {
            let registration = owner.collection(name).addSnapshotListener { [weak self, weak store] snapshot, error in
                Task { @MainActor in
                    guard let self, let store, store.mode == .cloud, store.account?.personal === self else { return }
                    if let error { store.syncError(Self.failure(error)); return }
                    guard let snapshot, !snapshot.metadata.isFromCache, !snapshot.metadata.hasPendingWrites else { return }
                    guard !store.busy, store.sheet == nil else { store.refreshAfterEdit = true; return }
                    do {
                        var next = store.book
                        let latest = try self.decode(collection:name,snapshot:snapshot,into:&next)
                        self.reviewed[name] = latest
                        store.replaceSyncedBook(next)
                    } catch { store.syncError(Self.failure(error)) }
                }
            }
            listeners.append(registration)
        }
    }
    func stop() {
        for item in listeners { item.remove() }
        listeners.removeAll()
    }

    nonisolated static func failure(_ error: Error) -> Error {
        if error is APIError || error is Feedback { return error }
        let ns = error as NSError
        if ns.domain == "FIRFirestoreErrorDomain" {
            if ns.code == 7 { return APIError.denied(403) }
            if ns.code == 16 { return APIError.denied(401) }
            if ns.code == 10 { return APIError.denied(409) }
        }
        return APIError.disconnected
    }

    func download(_ row: Record) async throws -> Receipt {
        guard row.kind == .expense, row.hasReceipt,
              let file = attachment(reviewed["expenses"]?[row.id]) else { throw APIError.denied(404) }
        do {
            let bytes = try await file.data(maxSize:10 * 1024 * 1024)
            return Receipt(name:"Receipt", type:bytes.starts(with:Data("%PDF".utf8)) ? "application/pdf" : "image/jpeg",bytes:bytes)
        } catch { throw Feedback("Couldn’t open the receipt. Refresh and try again.") }
    }

    private func upload(_ receipt: Receipt) async throws -> StorageReference {
        let ext = receipt.type == "application/pdf" ? "pdf" : receipt.type == "image/png" ? "png" : "jpg"
        let file = storage.reference(withPath:"prod/receipts/\(uid)/\(UUID().uuidString).\(ext)")
        let metadata = StorageMetadata()
        metadata.contentType = receipt.type
        metadata.cacheControl = "private, no-store"
        do {
            _ = try await file.putDataAsync(receipt.bytes,metadata:metadata)
            return file
        } catch { throw Feedback("Couldn’t upload the receipt. Check your connection and try again.") }
    }

    func send(_ change: Change) async throws {
        switch change {
        case let .pay(item, amount, day, link):
            try await pay(item, amount:amount, day:day, link:link)
        case .save(let row, let creating):
            try await write(row, creating:creating, deleting:false)
        case .delete(let row):
            try await write(row, creating:false, deleting:true)
        }
    }

    private func write(_ row: Record, creating: Bool, deleting: Bool) async throws {
        guard let collection = PersonalSchema.collections[row.kind] else { throw APIError.malformed }
        _ = try API.segment(row.id)
        let ref = owner.collection(collection).document(row.id)
        let original = reviewed[collection]?[row.id]
        if !creating {
            guard let original else { throw APIError.denied(409) }
            if original["isPublic"] as? Bool == true { throw Feedback("Manage this public item in FinBuddy on the web.") }
        }
        var fields = PersonalSchema.fields(row, uid:uid, creating:creating, timestamp:Date().ISO8601Format())
        var uploadRef: StorageReference?
        if row.kind == .expense, !deleting, let receipt = row.receipt {
            let file = try await upload(receipt)
            uploadRef = file
            do {
                fields["receiptUrl"] = try await file.downloadURL().absoluteString
                fields["receiptFileName"] = receipt.name
            } catch {
                try? await file.delete()
                throw Feedback("Couldn’t finish the receipt upload.")
            }
        }
        let app = row.kind == .expense && !deleting ? PersonalSchema.appDocument(row.app) : nil
        let appRef = app.map { owner.collection(PersonalSchema.apps).document($0) }
        let values = fields
        do {
            _ = try await db.runTransaction { tx, failure in
                do {
                    let current = try tx.getDocument(ref).data()
                    if creating {
                        if let current {
                            // A retry uses the same document ID. Never overwrite a conflicting row.
                            let same = values.filter { $0.key != "createdAt" }.allSatisfy { key, value in
                                (current[key] as? NSObject)?.isEqual(value) == true
                            }
                            guard same else { throw APIError.denied(409) }
                            return nil
                        }
                        tx.setData(values, forDocument:ref)
                    } else {
                        guard let original, let current, NSDictionary(dictionary:original).isEqual(to:current) else {
                            throw APIError.denied(409)
                        }
                        if deleting { tx.deleteDocument(ref) }
                        else { tx.updateData(values, forDocument:ref) }
                    }
                    if let appRef { tx.setData(["name":row.app], forDocument:appRef) }
                } catch { failure?.pointee = error as NSError }
                return nil
            }
        } catch {
            // Never delete a file after an uncertain commit.
            if (error as NSError).domain == (APIError.denied(409) as NSError).domain {
                if let uploadRef { try? await uploadRef.delete() }
                throw APIError.denied(409)
            }
            throw Self.failure(error)
        }
        if (deleting || uploadRef != nil), row.kind == .expense, let old = attachment(original) {
            try? await old.delete()
        }
    }

    private func pay(_ item: Occurrence, amount: Int, day: String, link: String?) async throws {
        _ = try API.segment(item.bill.id)
        _ = try API.segment(item.id)
        let id = link ?? "bill-" + item.id
        _ = try API.segment(id)
        let bill = owner.collection("householdBills").document(item.bill.id)
        let expenses = owner.collection("expenses")
        let expense = expenses.document(id)
        let payments = owner.collection(PersonalSchema.payments).document(item.id)
        let original = reviewed["householdBills"]?[item.bill.id]
        let reviewedExpense = reviewed["expenses"]?[id]
        do {
            _ = try await db.runTransaction { tx, failure in
                do {
                    guard let original, let current = try tx.getDocument(bill).data(),
                          NSDictionary(dictionary:original).isEqual(to:current) else { throw APIError.denied(409) }
                    if let previous = try tx.getDocument(payments).data()?["expenseId"] as? String {
                        _ = try API.segment(previous)
                        if try tx.getDocument(expenses.document(previous)).exists { return nil }
                    }
                    let prior = try tx.getDocument(expense).data()
                    if link != nil {
                        guard let prior, let reviewedExpense, NSDictionary(dictionary:prior).isEqual(to:reviewedExpense),
                              prior.string("billPaymentKey").isEmpty || prior.string("billPaymentKey") == item.id else {
                            throw APIError.denied(409)
                        }
                        tx.updateData(["billPaymentKey":item.id], forDocument:expense)
                    } else if let prior {
                        guard prior.string("billPaymentKey") == item.id else { throw APIError.denied(409) }
                    } else {
                        tx.setData(["amount":Double(amount)/100, "date":day, "category":"Bills & Utilities",
                                    "description":item.bill.name, "billPaymentKey":item.id, "createdAt":Date().ISO8601Format()],
                                   forDocument:expense)
                    }
                    tx.setData(["expenseId":id,"dueDate":item.due], forDocument:payments)
                } catch { failure?.pointee = error as NSError }
                return nil
            }
        } catch {
            if (error as NSError).domain == (APIError.denied(409) as NSError).domain { throw APIError.denied(409) }
            throw Self.failure(error)
        }
    }
}
