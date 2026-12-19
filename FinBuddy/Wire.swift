import Foundation

typealias JSON = [String:Any]
enum APIError: LocalizedError, Equatable {
    case denied(Int), malformed, disconnected
    var errorDescription: String? {
        switch self {
        case .denied(401): "Your session expired. Sign in with Google again."
        case .denied(403): "Access denied. Check your role in this profile."
        case .denied(404): "This item or profile is unavailable. Refresh to check access."
        case .denied(409), .denied(412): "The record changed. Close this form and refresh before trying again."
        case .denied(400), .denied(422): "FinBuddy couldn’t accept these details. Review the fields and try again."
        case .denied(429): "FinBuddy is busy. Wait a moment and try again."
        case .malformed: "FinBuddy sent an incomplete response. Refresh to try again."
        default: "Couldn’t reach FinBuddy. Check your connection and try again."
        }
    }
}
extension Dictionary where Key == String, Value == Any {
    func string(_ field: String) -> String { self[field] as? String ?? "" }
    func required(_ field: String) throws -> String {
        guard !string(field).isEmpty else { throw APIError.malformed }
        return string(field)
    }
}

extension Record {
    static func read(_ k: Kind, _ j: JSON) throws -> Record {
        let id = try j.required("id")
        _ = try API.segment(id)
        var r = Record(kind:k,id:id,name:j.string("name"))
        if let value = (j["amount"] ?? j["limit"]) as? Double {
            guard value.isFinite, (0...Double(INR.maxPaise)/100).contains(value) else { throw APIError.malformed }
            r.amount = Int((value*100).rounded())
        } else {
            r.amount = (j["amountPaise"] ?? j["targetPaise"] ?? j["monthlyPaise"]) as? Int ?? 0
        }
        guard (0...INR.maxPaise).contains(r.amount) else { throw APIError.malformed }
        r.date = ["date","dueDate","asOf","targetMonth","startMonth"].compactMap { j[$0] as? String }.first ?? ""
        if [.expense,.bill,.income,.holding].contains(k) {
            r.date = String(r.date.prefix(10))
            guard r.date.count == 10, Day.key(Day.date(r.date)) == r.date else { throw APIError.malformed }
        }
        r.category = j.string("category")
        r.subtype = ["repeat","kind","frequency","type"].compactMap { j[$0] as? String }.first ?? ""
        r.note = j.string(k == .person ? "relationship" : "description")
        r.app = j.string("app")
        r.peopleIds = j["peopleIds"] as? [String] ?? []
        r.paymentKey = j.string("billPaymentKey")
        r.hasReceipt = j["hasReceipt"] as? Bool == true
        if k == .expense { r.name = j.string("description") }
        if let color = j["color"] as? String { r.color = color }
        r.icon = j.string("icon")
        r.endMonth = j["endMonth"] as? String
        r.goalId = j["goalId"] as? String
        r.assetKey = j["assetKey"] as? String
        r.balanceThrough = j["balanceThroughMonth"] as? String
        r.includePast = j["includePastInstalments"] as? Bool == true
        r.annualRate = j["annualRate"] as? Double ?? 0
        for a in j["allocations"] as? [JSON] ?? [] {
            guard let bp = a["basisPoints"] as? Int, (1...10000).contains(bp) else { throw APIError.malformed }
            r.allocations.append(Allocation(holdingId:try a.required("holdingId"),basisPoints:bp))
        }
        return r
    }
    func payload(shared: Bool) -> JSON {
        var body: JSON
        switch kind {
        case .income: body = ["name":name,"amountPaise":amount,"date":date]
        case .bill: body = ["name":name,"amountPaise":amount,"dueDate":date,"repeat":subtype]
        case .holding: body = ["name":name,"amountPaise":amount,"asOf":date,"kind":subtype]
        case .budget: body = ["category":category,"limit":Double(amount)/100]
        case .expense:
            body = ["amount":Double(amount)/100,"date":date,"description":name,"category":category,"app":app,"peopleIds":peopleIds]
            if shared, let receipt {
                body["receipt"] = ["name":receipt.name,"type":receipt.type,"bytes":receipt.bytes.base64EncodedString()]
            }
        case .person, .category:
            body = ["name":name,"color":color,"icon":icon.isEmpty ? (kind == .person ? "User" : "Tag") : icon]
            if kind == .person { body["relationship"] = note }
        case .template:
            body = ["name":name,"amount":Double(amount)/100,"description":note,"category":category,"frequency":subtype]
        case .goal:
            body = ["name":name,"targetPaise":amount,"targetMonth":month,
                    "allocations":allocations.map { ["holdingId":$0.holdingId,"basisPoints":$0.basisPoints] as JSON }]
        case .schedule:
            body = ["name":name,"monthlyPaise":amount,"startMonth":month,"endMonth":endMonth as Any,
                    "annualRate":annualRate,"type":subtype,"includePastInstalments":includePast,
                    "balanceThroughMonth":balanceThrough as Any,"goalId":goalId as Any,"assetKey":assetKey as Any]
        }
        return body
    }
}
