import Foundation

// Matches api/shared/planning-forecast.ts. All cash and estimates are integer paise.
struct Projection {
    let count: Int
    let principal: Int
    let value: Int
    var interest: Int { value - principal }
    static let limit = 9_007_199_254_740_991

    static func deposit(_ r: Record, from: String, through: String, after: String? = nil) -> Projection? {
        let first = max(Day.index(r.date), Day.index(from), after.map { Day.index($0)+1 } ?? 0)
        let last = Day.index(min(r.endMonth ?? through, through))
        let n = max(0, last - first + 1)
        guard n <= 120_000, (0...INR.maxPaise).contains(r.amount), (0...2).contains(r.annualRate) else { return nil }
        let principal = n * r.amount
        let rate = r.subtype == "RD" ? log1p(r.annualRate / 4) / 3 : log1p(r.annualRate) / 12
        let value = rate == 0 || n == 0 ? Double(principal) :
            Double(r.amount) * expm1(Double(n)*rate) / expm1(rate) * exp(rate)
        guard value.isFinite, value <= Double(limit) else { return nil }
        return Projection(count:n, principal:principal, value:Int(value.rounded()))
    }
}

extension Ledger {
    func assigned(_ goal: Record) -> Int {
        let accounts = records(.holding)
        return goal.allocations.reduce(0) { sum, part in
            let balance = accounts.first { $0.id == part.holdingId }?.amount ?? 0
            return sum + balance * part.basisPoints / 10_000
        }
    }

    func forecast(_ goal: Record, month: String = Day.month) -> Int? {
        var total = assigned(goal)
        for r in records(.schedule) where r.goalId == goal.id {
            guard let p = Projection.deposit(r, from:r.includePast ? r.month : month, through:goal.month, after:r.balanceThrough),
                  p.value <= Projection.limit - total else { return nil }
            total += p.value
        }
        return total
    }

    static func sample(today: String = Day.today) -> Ledger {
        let current = String(today.prefix(7)), previous = Day.shift(current,-1), target = Day.shift(current,9)
        let now = Int(today.suffix(2)) ?? 13
        func day(_ d: Int) -> String { Day.on(current,min(now,d)) }
        let bike = Record(kind:.bill,name:"Two-wheeler EMI",amount:320000,date:Day.on(current,23),subtype:"monthly")
        let broadband = Record(kind:.bill,name:"Broadband",amount:75000,date:day(5),subtype:"monthly")
        let key = broadband.id + "_" + current
        let paid = Record(kind:.expense,name:"Broadband",amount:75000,date:day(5),category:"Bills & Utilities",paymentKey:key)
        let fd = Record(kind:.holding,name:"Bank fixed deposit",amount:5000000,date:today,subtype:"FD / RD")
        let goal = Record(kind:.goal,name:"Family emergency fund",amount:12000000,date:target,allocations:[Allocation(holdingId:fd.id,basisPoints:5000)])
        let person = Record(kind:.person,name:"Aarav",note:"Family")
        return Ledger(rows:[
            Record(kind:.income,name:"Salary",amount:8400000,date:day(1)),
            Record(kind:.income,name:"Salary",amount:8200000,date:previous+"-01"),
            Record(kind:.expense,name:"Chai and breakfast",amount:24000,date:day(9),category:"Food & Dining",app:"UPI"),
            Record(kind:.expense,name:"Fuel and travel",amount:348000,date:day(7),category:"Transportation",app:"Credit card"),
            paid,
            Record(kind:.expense,name:"Household groceries",amount:827000,date:day(4),category:"Shopping",peopleIds:[person.id]),
            Record(kind:.expense,name:"Groceries",amount:740000,date:previous+"-01",category:"Shopping"),
            Record(kind:.expense,name:"Fuel",amount:320000,date:previous+"-02",category:"Transportation"),
            bike, broadband,
            Record(kind:.bill,name:"School fees",amount:450000,date:Day.on(current,26),subtype:"once"),
            Record(kind:.bill,name:"Rent",amount:1800000,date:Day.on(current,31),subtype:"monthly"),
            Record(kind:.holding,name:"Emergency savings",amount:7500000,date:today,subtype:"Savings"),
            Record(kind:.holding,name:"Monthly SIP",amount:10000000,date:today,subtype:"Mutual fund / SIP"),
            fd, goal,
            Record(kind:.schedule,name:"Family RD",amount:500000,date:current,subtype:"RD",endMonth:target,annualRate:0.07,goalId:goal.id),
            Record(kind:.budget,amount:1000000,category:"Shopping"),
            Record(kind:.budget,amount:500000,category:"Transportation"),
            Record(kind:.budget,amount:450000,category:"Food & Dining"),
            Record(kind:.template,name:"Weekly groceries",amount:180000,category:"Shopping",note:"Groceries",subtype:"weekly"),
            person
        ],payments:[key:paid.id],profileName:"Ananya Rao")
    }
}
