import Foundation

private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct API: Sendable {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 45
        return URLSession(configuration:c,delegate:RejectRedirects(),delegateQueue:nil)
    }()
    private let token: String
    private let base: String
    private let prefix: String
    var shared: Bool { !prefix.isEmpty }
    init(session: String, profileID: String? = nil, emulator: Bool = false) throws {
        guard !session.isEmpty else { throw APIError.denied(401) }
        if let id = profileID {
            guard UUID(uuidString:id) != nil else { throw APIError.malformed }
            prefix = "/profiles/" + id
        } else { prefix = "" }
        token = session
        #if DEBUG
        if emulator {
            base = "http://127.0.0.1:5001/demo-finbuddy/asia-south1/finbuddyApi/api/v1"
            return
        }
        #endif
        base = "https://myfinbuddy.app/api/v1"
    }

    static func segment(_ value: String) throws -> String {
        guard !value.isEmpty, value.count <= 320, !value.contains("/"), !value.contains("\\"),
              value != ".", value != "..", value.rangeOfCharacter(from:.controlCharacters) == nil,
              let safe = value.addingPercentEncoding(withAllowedCharacters:.alphanumerics.union(CharacterSet(charactersIn:"_-."))) else { throw APIError.malformed }
        return safe
    }
    private func request(_ path: String, method: String = "GET", body: JSON? = nil,
                         key: String? = nil, revision: Int? = nil) async throws -> Data {
        guard let url = URL(string:base+path) else { throw APIError.malformed }
        var r = URLRequest(url:url)
        r.httpMethod = method
        r.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
        if let body {
            r.httpBody = try JSONSerialization.data(withJSONObject:body,options:.sortedKeys)
            r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        }
        r.setValue(key,forHTTPHeaderField:"Idempotency-Key")
        r.setValue(revision.map(String.init),forHTTPHeaderField:"If-Match")
        let response: (Data,URLResponse)
        do { response = try await Self.session.data(for:r) } catch { throw APIError.disconnected }
        guard let http = response.1 as? HTTPURLResponse else { throw APIError.malformed }
        guard (200...299).contains(http.statusCode) else { throw APIError.denied(http.statusCode) }
        return response.0
    }
    private func read(_ path: String) async throws -> JSON {
        let data = try await request(path)
        guard let j = try? JSONSerialization.jsonObject(with:data) as? JSON else { throw APIError.malformed }
        return j
    }
    private func pages(_ path: String) async throws -> [JSON] {
        var output: [JSON] = [], cursor = "", seen = Set<String>()
        for _ in 0..<500 {
            let page = try await read(prefix+"/"+path+"?limit=100"+cursor)
            guard let items = page["items"] as? [JSON] else { throw APIError.malformed }
            output += items
            guard let next = page["nextCursor"] as? String else { return output }
            guard seen.insert(next).inserted else { throw APIError.malformed }
            cursor = "&cursor=" + (try Self.segment(next))
        }
        throw Feedback("This account exceeds 50,000 records in one collection. Open FinBuddy on the web.")
    }

    func directory() async throws -> ProfileDirectory {
        try ProfileDirectory(await read("/profiles"))
    }

    func changeProfile(_ change: ProfileAction) async throws -> SharedProfile {
        let data: Data
        let expected: String
        switch change {
        case let .create(id, raw, kind, color):
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard UUID(uuidString:id) != nil, !name.isEmpty, name.utf16.count <= 60,
                  ["Household", "Business"].contains(kind), SharedProfile.colors.contains(color)
            else { throw APIError.denied(400) }
            expected = id
            data = try await request("/profiles", method:"POST", body:["name":name, "id":id, "kind":kind, "color":color])
        case .accept(let invitation):
            expected = invitation.profileID
            data = try await request("/profiles/invitations/" + Self.segment(invitation.id) + "/accept", method:"POST")
        case .restore(let profile):
            guard profile.archived, profile.role == "owner" else { throw APIError.denied(403) }
            expected = profile.id
            data = try await request("/profiles/" + Self.segment(profile.id), method:"PATCH", body:["archived":false])
        }
        guard let json = try? JSONSerialization.jsonObject(with:data) as? JSON else { throw APIError.malformed }
        let profile = try SharedProfile(json)
        guard profile.id == expected else { throw APIError.malformed }
        return profile
    }

    func invite(_ address: String, role: String, tools: [String]) async throws {
        guard shared, ["viewer","editor"].contains(role), !tools.isEmpty,
              Set(tools).isSubset(of: SharedProfile.toolNames.keys) else { throw APIError.denied(400) }
        _ = try await request(prefix+"/invitations", method:"POST",
                              body:["email":address.trimmingCharacters(in:.whitespacesAndNewlines).lowercased(),
                                    "role":role, "tools":tools])
    }

    // Only the provider's HTTPS photo endpoint. No Firebase token, cookies, redirects or disk cache.
    static func photoData(_ url: URL) async throws -> Data {
        guard GoogleIdentity.allowedPhoto(url) else { throw APIError.malformed }
        let (data, response) = try await session.data(from:url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.mimeType?.hasPrefix("image/") == true, data.count <= 3_000_000
        else { throw APIError.malformed }
        return data
    }

    func sharedBook() async throws -> Ledger {
        guard shared else { throw APIError.denied(403) }
        let profile = try SharedProfile(try await read(prefix))
        guard prefix == "/profiles/" + profile.id else { throw APIError.malformed }
        var book = Ledger()
        book.profileName = profile.name
        book.role = profile.role
        book.tools = Set(profile.tools)
        let source = self
        book.rows = try await withThrowingTaskGroup(of:[Record].self) { group in
            for kind in Kind.allCases where !kind.plan && book.allows(kind) {
                group.addTask {
                    let entries = try await source.pages(kind.rawValue)
                    return try entries.map { try Record.read(kind,$0) }
                }
            }
            var result: [Record] = []
            for try await part in group { result += part }
            return result
        }
        if book.allows(.expense) {
            let catalog = try await read(prefix+"/catalog")
            if let categories = catalog["categories"] as? [String] {
                book.builtin = categories.filter { name in !book.records(.category).contains(where:{ $0.name == name }) }
            }
            if let platforms = catalog["platforms"] as? [JSON] { book.apps = platforms.map { $0.string("name") } }
            for p in catalog["people"] as? [JSON] ?? [] { book.contacts[p.string("id")] = p.string("name") }
            if book.allows(.bill) {
                for p in try await pages("bill-payments") { book.payments[try p.required("id")] = try p.required("expenseId") }
            }
        }
        return try await withPlan(book)
    }

    func withPlan(_ startingBook: Ledger) async throws -> Ledger {
        var book = startingBook
        book.revision = 0
        if book.tools.contains("finvision") {
            do {
                let state = try await read(prefix+"/finvision")
                if state["adopted"] as? Bool == true, let plan = state["plan"] as? JSON {
                    book.revision = plan["revision"] as? Int ?? 0
                    for k in [Kind.goal,.schedule] {
                        guard let list = plan[k == .goal ? "goals" : "schedules"] as? [JSON] else { throw APIError.malformed }
                        book.rows += try list.map { try Record.read(k,$0) }
                    }
                }
            } catch APIError.denied(403) { book.tools.remove("finvision") }
        }
        return book
    }

    func send(_ change: Change, revision: Int) async throws {
        guard shared || change.kind.plan else { throw APIError.denied(403) }
        let match = change.kind.plan ? revision : nil
        switch change {
        case let .save(r,creating):
            var body = r.payload(shared:shared)
            let path = prefix+"/"+r.kind.rawValue
            if creating {
                if r.kind.plan { body["id"] = r.id }
                _ = try await request(path,method:"POST",body:body,key:r.kind.plan ? nil : r.id,revision:match)
            } else {
                _ = try await request(path+"/"+Self.segment(r.id),method:"PATCH",body:body,revision:match)
            }
        case .delete(let r):
            _ = try await request(prefix+"/"+r.kind.rawValue+"/"+Self.segment(r.id),method:"DELETE",revision:match)
        case let .pay(item,amount,day,link):
            var body: JSON = ["dueDate":item.due]
            if let link { body["expenseId"] = link } else { body["amountPaise"] = amount; body["date"] = day }
            _ = try await request(prefix+"/bills/"+Self.segment(item.bill.id)+"/payments",method:"POST",body:body)
        }
    }
    func download(_ expense: Record) async throws -> Receipt {
        guard expense.hasReceipt, expense.kind == .expense, shared else { throw APIError.malformed }
        let bytes = try await request(prefix+"/expenses/"+Self.segment(expense.id)+"/receipt")
        guard bytes.count <= 5*1024*1024 else { throw Feedback("This receipt is larger than 5 MB.") }
        return Receipt(name:"Receipt",type:bytes.starts(with:Data("%PDF".utf8)) ? "application/pdf" : "image/jpeg",bytes:bytes)
    }
}


struct SharedProfile: Identifiable, Sendable, Equatable {
    static let colors = ["rose","ocean","forest","lavender","marigold","indigo","clay","jade","slate","monochrome"]
    static let toolNames = ["expenses":"Expenses", "income":"Income", "bills":"Bills & EMIs",
                            "budgets":"Budgets", "savings":"Savings & investments", "finvision":"FinVision"]
    let id: String
    let name: String
    let kind: String
    let color: String
    let role: String
    let tools: [String]
    let archived: Bool

    init(_ object: JSON, archived expected: Bool = false) throws {
        id = try object.required("id")
        name = try object.required("name")
        role = try object.required("role")
        archived = object["archived"] as? Bool ?? false
        kind = object["kind"] as? String ?? "Household"
        color = object["color"] as? String ?? "rose"
        guard UUID(uuidString:id) != nil, ["owner","editor","viewer"].contains(role),
              let enabled = object["tools"] as? [String], archived == expected
        else { throw APIError.malformed }
        tools = enabled
    }
}

struct ProfileInvitation: Identifiable, Sendable, Equatable {
    let id: String
    let profileID: String
    let name: String
    let role: String
    let tools: [String]
    init(_ object: JSON) throws {
        id = try object.required("id")
        profileID = try object.required("profileId")
        name = try object.required("profileName")
        role = try object.required("role")
        guard UUID(uuidString:id) != nil, UUID(uuidString:profileID) != nil, ["viewer","editor"].contains(role),
              let enabled = object["tools"] as? [String], !enabled.isEmpty else { throw APIError.malformed }
        tools = enabled
    }
}

struct ProfileDirectory: Sendable {
    static let limit = 5
    var profiles = [SharedProfile]()
    var invitations = [ProfileInvitation]()
    var archived = [SharedProfile]()
    var hasRoom: Bool { profiles.count + 1 < Self.limit }

    init() {}
    init(_ object: JSON) throws {
        guard let entries = object["profiles"] as? [JSON] else { throw APIError.malformed }
        profiles = try entries.filter { $0["archived"] as? Bool != true }.map { try SharedProfile($0) }
        invitations = try (object["invitations"] as? [JSON] ?? []).map { try ProfileInvitation($0) }
        archived = try (object["archived"] as? [JSON] ?? []).map { try SharedProfile($0, archived:true) }
    }

    mutating func include(_ profile: SharedProfile) {
        profiles.removeAll { $0.id == profile.id }
        profiles.append(profile)
        archived.removeAll { $0.id == profile.id }
        invitations.removeAll { $0.profileID == profile.id }
    }
}

enum ProfileAction: Sendable {
    case create(id:String, name:String, kind:String, color:String)
    case accept(ProfileInvitation)
    case restore(SharedProfile)

    var operation: Operation {
        switch self {
        case .create: .createProfile
        case .restore: .restoreProfile
        case .accept: .acceptInvitation
        }
    }
}
