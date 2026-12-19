import Foundation

struct Feedback: LocalizedError, Equatable {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

enum INR {
    static let maxPaise = 100_000_000_000
    static func parse(_ input: String) -> Int? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.range(of: #"^(?:[0-9]+|[0-9]{1,2}(?:,[0-9]{2})*,[0-9]{3}|[0-9]{1,3}(?:,[0-9]{3})+)(?:\.[0-9]{1,2})?$"#, options: .regularExpression) != nil else { return nil }
        let parts = s.replacingOccurrences(of: ",", with: "").split(separator: ".")
        guard let whole = Int(parts[0]), whole <= maxPaise / 100 else { return nil }
        let cents = parts.count == 2 ? Int((String(parts[1])+"0").prefix(2)) ?? 0 : 0
        let n = whole * 100 + cents
        return n <= maxPaise ? n : nil
    }
    static func digits(_ amount: Int) -> String {
        amount % 100 == 0 ? "\(amount / 100)" : "\(amount / 100)." + String(format: "%02d", abs(amount % 100))
    }
}
func money(_ n: Int) -> String {
    let f = NumberFormatter()
    f.locale = Locale(identifier: "en_IN")
    f.numberStyle = .decimal
    f.groupingSize = 3
    f.secondaryGroupingSize = 2
    f.minimumFractionDigits = n % 100 == 0 ? 0 : 2
    f.maximumFractionDigits = 2
    return (n < 0 ? "−₹" : "₹") + (f.string(from: NSNumber(value: Double(abs(n)) / 100)) ?? INR.digits(abs(n)))
}

// FinBuddy API dates are civil days in India, including when travelling.
enum Day {
    static let zone = TimeZone(identifier: "Asia/Kolkata")!
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }()
    static var today: String { key(Date()) }
    static var month: String { String(today.prefix(7)) }
    static func key(_ date: Date) -> String {
        let d = calendar.dateComponents([.year,.month,.day], from: date)
        return String(format: "%04d-%02d-%02d", d.year!, d.month!, d.day!)
    }
    static func date(_ key: String) -> Date {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count >= 2 else { return Date() }
        return calendar.date(from: DateComponents(year:p[0], month:p[1], day:p.count > 2 ? p[2] : 1, hour:12)) ?? Date()
    }
    static func label(_ key: String, _ format: String = "d MMM") -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_IN")
        f.timeZone = zone
        f.dateFormat = format
        return f.string(from: date(key))
    }
    static func index(_ key: String) -> Int {
        (Int(key.prefix(4)) ?? 0) * 12 + (Int(key.dropFirst(5).prefix(2)) ?? 1) - 1
    }
    static func at(_ i: Int) -> String {
        String(format:"%04d-%02d",i / 12,i % 12 + 1)
    }
    static func shift(_ month: String, _ delta: Int) -> String { at(index(month) + delta) }
    static func on(_ month: String, _ day: Int) -> String {
        let count = calendar.range(of:.day, in:.month, for:date(month))?.count ?? 28
        return month + String(format:"-%02d", min(count, max(day,1)))
    }
    static func relative(_ day: String) -> String {
        let n = calendar.dateComponents([.day], from:date(today), to:date(day)).day ?? 0
        switch n {
        case ..<0: return "Overdue"
        case 0: return "Today"
        case 1: return "Tomorrow"
        default: return "In \(n) days"
        }
    }
}

enum Kind: String, Codable, CaseIterable, Identifiable {
    case expense = "expenses", income, bill = "bills", holding = "holdings", budget = "budgets"
    case template = "bill-templates", person = "people", category = "categories"
    case goal = "finvision/goals", schedule = "finvision/schedules"
    var id: String { rawValue }
    var name: String {
        switch self {
        case .expense: "expense"
        case .income: "income"
        case .bill: "bill"
        case .holding: "holding"
        case .budget: "budget"
        case .template: "template"
        case .person: "person"
        case .category: "category"
        case .goal: "goal"
        case .schedule: "schedule"
        }
    }
    var plan: Bool { self == .goal || self == .schedule }
    var hasAmount: Bool { self != .person && self != .category }
    var tool: String {
        switch self {
        case .holding: "savings"
        case .goal, .schedule: "finvision"
        case .category, .person, .template: "expenses"
        default: rawValue
        }
    }
}

struct Allocation: Codable, Hashable {
    var holdingId: String
    var basisPoints: Int
}
struct Receipt: Codable, Equatable {
    var name: String
    var type: String
    var bytes: Data
}
struct Record: Codable, Identifiable, Equatable {
    static let holdingKinds = ["Savings","Mutual fund / SIP","FD / RD","EPF / PPF / NPS","Gold","Shares","Other"]
    static let repeats = ["once","monthly","yearly"]
    static let frequencies = ["weekly","bi-weekly","monthly","quarterly","yearly"]
    var kind: Kind
    var id = UUID().uuidString.lowercased()
    var name = ""
    var amount = 0
    var date = Day.today
    var category = ""
    var app = ""
    var peopleIds = [String]()
    var paymentKey = ""
    var note = ""
    var subtype = ""
    var receipt: Receipt?
    var hasReceipt = false
    var color = "#6245C6"
    var icon = ""
    var allocations = [Allocation]()
    var endMonth: String?
    var annualRate = 0.0
    var goalId: String?
    var assetKey: String?
    var includePast = false
    var balanceThrough: String?
    var title: String { name.isEmpty ? category : name }
    var month: String { String(date.prefix(7)) }
    static func new(_ kind: Kind, month: String) -> Self {
        var r = Record(kind:kind, date:month == Day.month ? Day.today : month+"-01")
        switch kind {
        case .bill: r.subtype = "monthly"
        case .template: r.subtype = "monthly"
        case .holding: r.subtype = "Savings"; r.date = Day.today
        case .schedule: r.date = Day.month; r.subtype = "RD"
        case .goal: r.date = Day.shift(Day.month,12)
        default: break
        }
        return r
    }
    func validate() throws {
        if kind.hasAmount && !(kind == .holding ? 0...INR.maxPaise : 1...INR.maxPaise).contains(amount) {
            throw Feedback("Enter an amount up to ₹1,00,00,00,000 with at most two decimal places.")
        }
        let maxLength = kind == .expense ? 1000 : kind.plan ? 160 : [.template,.category,.person].contains(kind) ? 100 : 80
        if (kind != .expense && kind != .budget && name.isEmpty) || name.count > maxLength {
            throw Feedback("Enter a name up to \(maxLength) characters.")
        }
        if [.expense,.template,.budget].contains(kind) && (category.isEmpty || category.count > 100) { throw Feedback("Choose a category.") }
        if app.count > 80 || peopleIds.count > 30 || note.count > (kind == .person ? 80 : 1000) { throw Feedback("Check the length of your details.") }
        if kind == .schedule {
            guard annualRate.isFinite, (0...2).contains(annualRate) else { throw Feedback("Choose an annual rate from 0 to 200%.") }
            if let endMonth, endMonth < month { throw Feedback("Choose an end month on or after the start.") }
            if includePast && balanceThrough != nil { throw Feedback("Choose one way to count earlier deposits.") }
        }
        if let receipt, receipt.bytes.count > 5_000_000 { throw Feedback("Choose a receipt smaller than 5 MB.") }
    }
}
struct Occurrence: Identifiable, Equatable {
    let bill: Record
    let due: String
    var expense: Record?
    var id: String { bill.id + "_" + due.prefix(7) }
}
struct Monthly {
    let expenses: [Record]
    let income: [Record]
    let bills: [Occurrence]
    var unpaid: [Occurrence] { bills.filter { $0.expense == nil } }
    var due: Int { unpaid.reduce(0) { $0 + $1.bill.amount } }
    var spent: Int { expenses.total }
    var earned: Int { income.total }
    var left: Int { earned - spent - due }
}
extension Array where Element == Record {
    var total: Int { reduce(0) { $0 + $1.amount } }
}

enum Change {
    case save(Record, creating: Bool)
    case delete(Record)
    case pay(Occurrence, amount: Int, day: String, link: String?)
    var kind: Kind {
        switch self {
        case let .save(r,_), let .delete(r): r.kind
        case .pay: .bill
        }
    }
}

struct Ledger: Codable {
    var rows: [Record] = []
    var payments: [String:String] = [:]
    var profileName = "On this iPhone"
    var role = "owner"
    var tools: Set<String> = ["expenses","income","bills","budgets","savings","finvision"]
    var revision = 1
    var builtin = ["Food & Dining","Shopping","Transportation","Bills & Utilities","Health & Medical","Entertainment","Education","Housing","Travel","Other"]
    var apps = ["Cash","UPI","Google Pay","PhonePe","Credit card","Debit card"]
    var contacts: [String:String] = [:]
    var categories: [String] { Array(Set(builtin + records(.category).map(\.name) + rows.map(\.category))).filter { !$0.isEmpty }.sorted() }
    var people: [String:String] {
        var p = contacts
        for item in records(.person) { p[item.id] = item.name }
        return p
    }
    func records(_ kind: Kind) -> [Record] { rows.filter { $0.kind == kind } }
    func allows(_ kind: Kind) -> Bool { tools.contains(kind.tool) && (!kind.plan || revision > 0) }
    func summary(_ month: String, today: String = Day.today) -> Monthly {
        let cutoff = min(today, Day.on(month,31))
        let entries = records(.expense)
        var lookup: [String:Record] = [:]
        for e in entries where e.date <= cutoff { lookup[e.id] = e }
        var occurrences: [Occurrence] = []
        for bill in records(.bill) {
            let step = bill.subtype == "yearly" ? 12 : 1
            let start = Day.index(bill.month), end = Day.index(month)
            guard start <= end, start >= 12 else { continue }
            for i in stride(from:start, through:end, by:step) {
                let m = Day.at(i)
                let due = Day.on(m, Int(bill.date.suffix(2)) ?? 1)
                var item = Occurrence(bill:bill, due:due)
                item.expense = payments[item.id].flatMap { lookup[$0] }
                if m == month || item.expense == nil || item.expense?.month == month { occurrences.append(item) }
                if bill.subtype == "once" { break }
            }
        }
        occurrences.sort { ($0.due,$0.bill.name) < ($1.due,$1.bill.name) }
        return Monthly(expenses:entries.filter { $0.month == month }.sorted { $0.date > $1.date },
                       income:records(.income).filter { $0.month == month }.sorted { $0.date > $1.date }, bills:occurrences)
    }

    mutating func apply(_ change: Change) throws {
        guard role != "viewer", allows(change.kind) else { throw Feedback("This profile doesn’t allow that change.") }
        switch change {
        case let .save(r, creating):
            try r.validate()
            let index = rows.firstIndex { $0.id == r.id && $0.kind == r.kind }
            if creating != (index == nil) { throw Feedback("This item changed. Reopen it and try again.") }
            let others = records(r.kind).filter { $0.id != r.id }
            if r.kind == .budget && others.contains(where: { $0.category == r.category }) { throw Feedback("Edit the existing budget for this category.") }
            if r.kind == .category && (builtin + others.map(\.name)).contains(where: { $0.caseInsensitiveCompare(r.name) == .orderedSame }) {
                throw Feedback("This category already exists.")
            }
            if r.kind == .goal {
                var used: [String:Int] = [:]
                guard r.allocations.count <= 30, Set(r.allocations.map(\.holdingId)).count == r.allocations.count else { throw Feedback("Choose each holding once.") }
                for a in (others+[r]).flatMap(\.allocations) {
                    used[a.holdingId,default:0] += a.basisPoints
                    if a.basisPoints <= 0 || used[a.holdingId,default:0] > 10000 { throw Feedback("The total allocated across goals must stay within 100% of each holding.") }
                }
            }
            if r.kind == .schedule, let goal = r.goalId, !records(.goal).contains(where:{ $0.id == goal }) { throw Feedback("Choose a current goal.") }
            if let index { rows[index] = r } else { rows.insert(r, at:0) }
            if !r.app.isEmpty && !apps.contains(r.app) { apps.append(r.app) }
        case let .delete(r):
            guard rows.contains(where:{ $0.kind == r.kind && $0.id == r.id }) else { throw Feedback("This record has already been removed.") }
            if r.kind == .holding && records(.goal).contains(where:{ $0.allocations.contains(where:{ $0.holdingId == r.id }) }) { throw Feedback("Remove this holding from its goals first.") }
            if r.kind == .goal && records(.schedule).contains(where: { $0.goalId == r.id }) { throw Feedback("Unlink this goal from its schedules first.") }
            rows.removeAll { $0.id == r.id && $0.kind == r.kind }
            if r.kind == .expense { payments = payments.filter { $0.value != r.id } }
            if r.kind == .person { for i in rows.indices { rows[i].peopleIds.removeAll { $0 == r.id } } }
        case let .pay(item, amount, day, link):
            guard allows(.expense), day <= Day.today, (1...INR.maxPaise).contains(amount) else { throw Feedback("Check the date, amount and expense access.") }
            guard records(.bill).contains(item.bill) else { throw Feedback("The bill changed. Open it again.") }
            if let existing = payments[item.id], records(.expense).contains(where: { $0.id == existing }) { return }
            if let link {
                guard let i = rows.firstIndex(where: { $0.kind == .expense && $0.id == link && $0.paymentKey.isEmpty }) else { throw Feedback("Choose an expense that hasn’t been linked.") }
                rows[i].paymentKey = item.id
                payments[item.id] = link
            } else {
                let entry = Record(kind:.expense,id:"bill-"+item.id,name:item.bill.name,amount:amount,date:day,category:"Bills & Utilities",paymentKey:item.id)
                rows.insert(entry, at:0)
                payments[item.id] = entry.id
            }
        }
        if change.kind.plan { revision += 1 }
    }
}
