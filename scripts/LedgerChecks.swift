import Foundation

// Run against the app's actual ledger and planning code without account services.
@main
enum LedgerChecks {
    static func main() {
        precondition(INR.parse("1,23,456.78") == 12_345_678)
        precondition(INR.parse("1.001") == nil)
        precondition(Day.on("2024-02", 31) == "2024-02-29")
        precondition(Day.shift("2026-12", 1) == "2027-01")

        let expense = Record(kind:.expense, amount:1250, date:"2026-03-02", category:"Shopping")
        let income = Record(kind:.income, amount:5000, date:"2026-03-01")
        let book = Ledger(rows:[expense, income])
        let march = book.summary("2026-03", today:"2026-03-10")
        precondition(march.left == 3750)
        precondition(book.summary("2026-04", today:"2026-04-10").spent == 0)

        let plan = Record(kind:.schedule, amount:1000, date:"2026-12-01", subtype:"RD")
        let deposits = Projection.deposit(plan, from:"2026-12", through:"2027-02")
        precondition(deposits?.principal == 3000 && deposits?.interest == 0)
        print("Ledger checks passed")
    }
}
