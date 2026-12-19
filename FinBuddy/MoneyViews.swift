import SwiftUI
import DynatraceSessionReplay

struct AmountHero: View {
    let title: String
    let amount: String
    let note: String
    @ScaledMetric(relativeTo: .largeTitle) private var valueSize: CGFloat = 44
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.body.weight(.medium)).foregroundStyle(subtle)
            Text(amount).font(.system(size: min(valueSize, 66), weight: .bold))
                .tracking(-1.5).lineLimit(1).minimumScaleFactor(0.46)
                .contentTransition(.numericText()).privacySensitive()
            if !note.isEmpty { Text(note).font(.subheadline).foregroundStyle(subtle) }
            Hairline().padding(.top, 16)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct NoAccess: View {
    var body: some View {
        ContentUnavailableView("Limited access",systemImage:"lock",description:Text("Ask the profile owner to enable this tool."))
    }
}

struct Expenses: View {
    @Environment(Store.self) var store
    @State var query = ""
    @State var category = ""
    @State var person = ""
    @State var method = ""
    @State var receiptOnly = false
    @State var filter = false
    var filtered: Bool { !category.isEmpty || !person.isEmpty || !method.isEmpty || receiptOnly || !query.isEmpty }
    var results: [Record] {
        store.summary.expenses.filter { r in
            (query.isEmpty || (r.title+" "+r.category+" "+r.app+" "+INR.digits(r.amount)).localizedCaseInsensitiveContains(query))
                && (category.isEmpty || r.category == category)
                && (method.isEmpty || r.app == method)
                && (person.isEmpty || r.peopleIds.contains(person))
                && (!receiptOnly || r.receipt != nil || r.hasReceipt)
        }
    }
    var comparison: String {
        if filtered || store.hidden || store.month > Day.month { return "" }
        let month = store.month, prev = Day.shift(month,-1)
        let day = month == Day.month ? Int(Day.today.suffix(2)) ?? 1 : 31
        let end = Day.on(prev,day)
        let cutoff = Day.on(month,day)
        let before = store.book.records(.expense).filter { $0.month == prev && $0.date <= end }.total
        let delta = store.summary.expenses.filter { $0.date <= cutoff }.total - before
        let prefix = delta == 0 ? "Same as " : money(abs(delta))+(delta > 0 ? " more than " : " less than ")
        return prefix+"1–"+Day.label(end,"d MMMM")
    }
    var body: some View {
        let matches = results
        FullPage(title:"Expenses") { MonthButton() } content: {
            if !store.book.allows(.expense) { NoAccess() }
            else {
                HStack(spacing:10) {
                    HStack {
                        Image(systemName:"magnifyingglass").foregroundStyle(subtle)
                        TextField("Search expenses",text:$query).autocorrectionDisabled().submitLabel(.search)
                            .onSubmit { Monitoring.tap("Search expenses") }
                        if !query.isEmpty { Button("Clear",systemImage:"xmark.circle.fill") { query = "" }.labelStyle(.iconOnly) }
                    }.padding(.horizontal,14).frame(minHeight:46).background(panel,in:.capsule)
                    Button { Monitoring.open(.filters); filter = true } label: {
                        Image(systemName:filtered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                            .font(.system(size:19,weight:.semibold)).foregroundStyle(filtered ? accent : ink).frame(width:44,height:44)
                    }.buttonStyle(.plain).glassEffect(.regular.interactive(),in:.circle).accessibilityLabel("Filter expenses")
                }
                AmountHero(title:filtered ? "\(matches.count) matching expenses" : "Spent in "+Day.label(store.month,"MMMM"),
                           amount:store.amount(matches.total),note:comparison).padding(.vertical,-5)
                if filtered { Button("Clear filters") { Monitoring.tap("Clear filters"); reset() }.foregroundStyle(accent) }
                if matches.isEmpty {
                    if filtered { ContentUnavailableView.search }
                    else { AddLine(kind:.expense) }
                } else {
                    let today = matches.filter { $0.date == Day.today }, others = matches.filter { $0.date != Day.today }
                    if !today.isEmpty {
                        VStack(spacing:5) { SectionLabel(title:"Today"); EntryRows(items:today) }
                    }
                    if !others.isEmpty {
                        VStack(spacing:10) {
                            SectionLabel(title:store.month == Day.month ? "This Month" : Day.label(store.month,"MMMM yyyy"))
                            EntryRows(items:others)
                        }
                    }
                }
            }
        }.sheet(isPresented:$filter) {
            NavigationStack {
                Form {
                    CategoryPicker(selection:$category, emptyTitle:"All")
                    Picker("Paid with",selection:$method) {
                        Text("All").tag("")
                        ForEach(store.book.apps,id:\.self) { Text($0).tag($0) }
                    }
                    Picker("People",selection:$person) {
                        Text("All").tag("")
                        ForEach(store.book.people.keys.sorted(),id:\.self) { Text(store.book.people[$0] ?? "").tag($0) }
                    }
                    Toggle("With receipts",isOn:$receiptOnly)
                    Button("Reset filters") { Monitoring.tap("Reset filters"); reset() }
                }.navigationTitle("Filters").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Show \(matches.count)") { Monitoring.tap("Apply expense filters"); filter = false } }
            }.sensitivePresentation().presentationDetents([.medium,.large])
                .onAppear { Monitoring.shared.show(.filters) }
                .onDisappear { Monitoring.shared.show(store.screen) }
        }
    }
    func reset() { query = ""; category = ""; method = ""; person = ""; receiptOnly = false }
}

struct CollectionView: View {
    @Environment(Store.self) var store
    var kind: Kind
    var title: String {
        switch kind {
        case .income: "Income"
        case .bill: "Bills & EMIs"
        case .budget: "Budgets"
        case .template: "Recurring templates"
        case .person: "People"
        case .category: "Categories"
        default: kind.name.capitalized
        }
    }
    var body: some View {
        let m = store.summary
        let items = kind == .income ? m.income : store.book.records(kind)
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                if [.income,.bill,.budget].contains(kind) { MonthButton() }
                if kind == .bill {
                    if store.book.allows(.expense) {
                        AmountHero(title:"Still due",amount:store.amount(m.due),note:"\(m.unpaid.count) outstanding · \(m.bills.count-m.unpaid.count) paid")
                        if !m.unpaid.isEmpty { SectionLabel(title:"Outstanding"); BillRows(items:m.unpaid) }
                        let paid = m.bills.filter { $0.expense != nil }
                        if !paid.isEmpty { SectionLabel(title:"Paid"); BillRows(items:paid) }
                    }
                    if !items.isEmpty { SectionLabel(title:"Schedules"); EntryRows(items:items,arrow:true) }
                } else if kind == .budget && store.book.allows(.expense) {
                    BudgetView(items:items,expenses:m.expenses)
                } else {
                    if kind == .income && !items.isEmpty { AmountHero(title:"Received",amount:store.amount(items.total),note:Day.label(store.month,"MMMM yyyy")) }
                    if !items.isEmpty { EntryRows(items:items,arrow:true) }
                    if kind == .template { Text("Open a template to reuse it for a new expense.").font(.footnote).foregroundStyle(subtle) }
                }
                if kind != .category || !store.readOnly { AddLine(kind:kind) }
                if kind == .category {
                    SectionLabel(title:"Built-in categories")
                    VStack(spacing: 0) {
                        ForEach(store.book.builtin,id:\.self) { c in
                            LineItem(icon:"tag",title:c,last:c == store.book.builtin.last,
                                     categoryMark:store.book.categoryMark(c))
                        }
                    }
                }
            }.padding(20)
        }.navigationTitle(title).background(paper).foregroundStyle(ink)
            .refreshable { await store.refresh(userInitiated: true) }
            .toolbar {
                if !store.readOnly {
                    Button("Add "+kind.name,systemImage:"plus") { store.new(kind) }
                }
            }
    }
}

struct BudgetView: View {
    @Environment(Store.self) var store
    let items: [Record]
    let expenses: [Record]
    var body: some View {
        let categories = Set(items.map(\.category))
        let spent = expenses.filter { categories.contains($0.category) }.total
        if !items.isEmpty {
            AmountHero(title:"Budgeted spending",amount:store.amount(spent),
                       note:store.hidden ? "" : "Of "+money(items.total)+" · "+money(abs(items.total-spent))+(spent > items.total ? " over" : " left"))
            ForEach(items) { r in
                let used = expenses.filter { $0.category == r.category }.total
                Button { store.edit(r) } label: {
                    VStack(alignment:.leading,spacing:10) {
                        HStack {
                            CategoryBadge(mark:store.book.categoryMark(r.category),size:38)
                            Text(r.category).font(.headline)
                            Spacer()
                            Image(systemName:"chevron.right").font(.footnote.bold()).foregroundStyle(subtle)
                        }
                        if !store.hidden {
                            ProgressView(value:min(1,Double(used)/Double(max(1,r.amount)))).tint(used > r.amount ? Color(uiColor:.systemRed) : accent)
                            Text(money(used)+" of "+money(r.amount)).font(.subheadline).foregroundStyle(used > r.amount ? Color(uiColor:.systemRed) : subtle)
                        }
                    }.padding(.vertical, 5).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Text("Only expenses in budgeted categories count towards these monthly limits.").font(.footnote).foregroundStyle(subtle)
        }
    }
}

struct Overview: View {
    @Environment(Store.self) var store
    var body: some View {
        let m = store.summary
        let groups = Dictionary(grouping:m.expenses,by:\.category).mapValues(\.total)
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                MonthButton()
                if store.book.allows(.expense) {
                    AmountHero(title:"Month’s spending",amount:store.amount(m.spent),note:"\(m.expenses.count) expenses")
                    SectionLabel(title:"By category")
                    VStack(spacing: 0) {
                        ForEach(groups.keys.sorted { groups[$0,default:0] > groups[$1,default:0] },id:\.self) { key in
                            let value = groups[key,default:0]
                            VStack {
                                HStack {
                                    CategoryBadge(mark:store.book.categoryMark(key),size:32)
                                    Text(key).bold()
                                    Spacer()
                                    Text(store.amount(value))
                                }
                                if !store.hidden { ProgressView(value:Double(value)/Double(max(1,m.spent))).tint(accent) }
                            }.padding(.vertical,12)
                        }
                    }
                    SectionLabel(title:"Six months")
                    VStack(spacing: 0) {
                        ForEach((-5)...0,id:\.self) { i in
                            let month = Day.shift(store.month,i)
                            let total = store.book.records(.expense).filter { $0.month == month }.total
                            Button { Monitoring.tap("Select overview month"); store.month = month } label: {
                                LineItem(icon:"calendar",title:Day.label(month,"MMM yyyy"),value:store.amount(total),last:i == 0)
                            }.buttonStyle(.plain)
                        }
                    }
                } else { NoAccess() }
            }.padding(20)
        }.navigationTitle("Overview").background(paper).foregroundStyle(ink)
    }
}
