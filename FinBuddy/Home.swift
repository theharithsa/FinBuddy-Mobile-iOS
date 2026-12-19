import SwiftUI

struct MonthButton: View {
    @Environment(Store.self) var store
    var body: some View {
        let m = store.month
        Button { store.sheet = .month } label: {
            HStack(spacing:5) {
                ViewThatFits(in:.horizontal) {
                    Text(Day.label(m, m.prefix(4) == Day.month.prefix(4) ? "MMMM" : "MMM yy")).fixedSize()
                    Text(Day.label(m,"MMM")).fixedSize()
                }.font(.subheadline.weight(.medium))
                Image(systemName:"chevron.down").font(.system(size:10,weight:.bold))
            }.foregroundStyle(ink).padding(.horizontal, 6).frame(minHeight: 44)
        }.buttonStyle(.plain)
            .accessibilityLabel(Day.label(m,"MMMM yyyy")).controlID("month")
    }
}
enum Greeting {
    static func text(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        // The ledger intentionally uses India time. Greetings follow the phone.
        switch calendar.component(.hour, from:date) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }
}

private struct HomeGreeting: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        TimelineView(.everyMinute) { context in
            let greeting = Greeting.text(at:context.date)
            let first = store.givenName
            VStack(alignment:.leading,spacing:1) {
                if !first.isEmpty {
                    Text(greeting+",").font(.subheadline.weight(.medium)).foregroundStyle(subtle)
                        .contentTransition(.opacity).lineLimit(2)
                }
                Text(first.isEmpty ? greeting : first)
                    .font(.largeTitle.bold()).tracking(-0.9).lineLimit(2).minimumScaleFactor(0.72)
                    .privacySensitive()
            }.accessibilityElement(children:.ignore).accessibilityLabel(first.isEmpty ? greeting : greeting+", "+first)
                .accessibilityAddTraits(.isHeader)
                .animation(reduce ? nil : .easeOut(duration:0.25),value:greeting)
        }.id(phase == .active).sensitivePresentation()
    }
}

struct Portrait: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduce
    var side: CGFloat = 38
    var body: some View {
        let full = store.identity?.displayName ?? store.book.profileName
        let letters = full.split(whereSeparator: { $0.isWhitespace }).prefix(2).map { String($0.prefix(1)) }.joined()
        ZStack {
            Circle().fill(Color(uiColor:.tertiarySystemFill))
            if store.privateMode {
                Image(systemName:"lock.fill")
            } else if let image = store.portrait, store.mode == .cloud {
                Image(uiImage:image).resizable().scaledToFill().frame(width:side,height:side)
                    .clipShape(Circle()).transition(.opacity)
            } else if letters.isEmpty {
                Image(systemName:"person.fill")
            } else {
                Text(letters.uppercased()).lineLimit(1).minimumScaleFactor(0.5)
            }
        }
        .font(.system(size:side * 0.37,weight:.semibold)).foregroundStyle(ink)
        .frame(width:side,height:side).clipShape(Circle())
        .animation(reduce ? nil : .easeOut(duration:0.2),value:store.portrait != nil)
        .privacySensitive().sensitivePresentation().accessibilityHidden(true)
    }
}

struct Avatar: View {
    @Environment(Store.self) var store
    var expanded = false
    var body: some View {
        Button { store.sheet = .profile } label: {
            if expanded {
                HStack(spacing:8) {
                    Portrait(side:35)
                    Text(store.mode == .sample ? "Sample" : store.profileTitle)
                        .font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth:126,alignment:.leading).fixedSize(horizontal:true,vertical:false)
                        .privacySensitive()
                    Image(systemName:"chevron.down").font(.caption2.bold()).foregroundStyle(subtle)
                }
                .foregroundStyle(ink).padding(.leading,5).padding(.trailing,14).frame(minHeight:46)
                .glassEffect(.regular.interactive())
                .overlay(alignment:.topTrailing) {
                    if !store.directory.invitations.isEmpty {
                        Circle().fill(accent).frame(width:10,height:10).padding(2).background(paper,in:.circle)
                    }
                }
            } else { Portrait().frame(width:44,height:44).contentShape(Rectangle()) }
        }.buttonStyle(.plain)
            .accessibilityLabel("Profile, "+store.profileTitle)
            .accessibilityHint(store.mode == .cloud ? "Switch profiles or manage invitations" : "Open profile")
            .sensitivePresentation().controlID("profile")
    }
}

struct FullPage<Header: View, Content: View>: View {
    @Environment(Store.self) var store
    @Environment(\.dynamicTypeSize) private var type
    let title: String?
    @ViewBuilder var header: () -> Header
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let layout = type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    if let title {
                        Text(title).font(.largeTitle.bold()).tracking(-0.8)
                            .lineLimit(2).minimumScaleFactor(0.72).accessibilityAddTraits(.isHeader)
                            .layoutPriority(1)
                    } else { HomeGreeting() }
                    if !type.isAccessibilitySize { Spacer(minLength: 2) }
                    HStack(spacing: 6) { header() }
                }.id("pageTop")
                content()
            }.padding(.horizontal, 20).padding(.top, 9).padding(.bottom, 26)
        }
        .scrollIndicators(.hidden)
        .safeAreaBar(edge: .top, spacing: 0) {
            // Keep rows clear of the clock when the large title leaves the screen.
            paper.frame(height: 1)
                .background(paper, ignoresSafeAreaEdges: .top)
                .overlay(alignment: .top) {
                    LinearGradient(colors: [paper, paper.opacity(0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 10)
                }
                .allowsHitTesting(false)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .foregroundStyle(ink).background(paper.ignoresSafeArea())
        .refreshable { await store.refresh(userInitiated: true) }
    }
}
struct MonthView: View {
    @Environment(Store.self) var store
    @State var year = 2026
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:20) {
                    HStack {
                        Button { Monitoring.tap("Previous year"); year -= 1 } label: { Image(systemName:"chevron.left").frame(width:44,height:44) }
                            .disabled(year <= 1900).accessibilityLabel("Previous year")
                        Spacer()
                        Text(String(year)).font(.title.bold())
                        Spacer()
                        Button { Monitoring.tap("Next year"); year += 1 } label: { Image(systemName:"chevron.right").frame(width:44,height:44) }
                            .disabled(year >= 2200).accessibilityLabel("Next year")
                    }
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:4),spacing:10) {
                        ForEach(0..<12,id:\.self) { i in
                            let m = Day.at(year*12+i)
                            Button { Monitoring.tap("Select month"); store.month = m; dismiss() } label: {
                                Text(Day.label(m,"MMM")).font(.headline).frame(maxWidth:.infinity,minHeight:46)
                                    .foregroundStyle(m == store.month ? Color.white : ink)
                                    .background(m == store.month ? Theme.current.button : panel,in:.capsule)
                            }
                        }
                    }
                    Button("This month") { Monitoring.tap("Select current month"); store.month = Day.month; dismiss() }.buttonStyle(.glass)
                }.padding(20)
            }.background(paper).navigationTitle("Choose month").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Close",systemImage:"xmark") { dismiss() } } }
        }.onAppear { year = Int(store.month.prefix(4)) ?? year }
    }
}

extension Record {
    var symbol: String {
        let search = (title+" "+category+" "+subtype).lowercased()
        if kind == .income { return "arrow.down.left" }
        if kind == .person { return "person.fill" }
        if kind == .schedule { return "calendar.badge.clock" }
        if kind == .goal { return "target" }
        if search.contains("broadband") { return "wifi" }
        if search.contains("wheeler") { return "scooter" }
        if search.contains("school") || search.contains("education") { return "graduationcap.fill" }
        if search.contains("rent") || search.contains("housing") { return "house.fill" }
        if search.contains("chai") || search.contains("coffee") { return "cup.and.saucer.fill" }
        if search.contains("fuel") { return "fuelpump.fill" }
        if search.contains("transport") || search.contains("travel") { return "car.fill" }
        if search.contains("food") || search.contains("dining") { return "fork.knife" }
        if search.contains("health") { return "heart.fill" }
        if search.contains("shopping") { return "bag.fill" }
        if search.contains("sip") || search.contains("shares") { return "chart.line.uptrend.xyaxis" }
        if search.contains("deposit") { return "building.columns.fill" }
        if kind == .holding { return "shield.fill" }
        if kind == .bill { return "calendar" }
        return "tag.fill"
    }
    var subtitle: String {
        let when = date == Day.today ? "Today" : Day.label(date)
        switch kind {
        case .expense: return when + " · " + (paymentKey.isEmpty ? category : "Bill payment") + (hasReceipt || receipt != nil ? " · Receipt" : "")
        case .income: return when
        case .person: return note
        case .template: return subtype.capitalized + " · " + category
        case .holding:
            let kindLabel = subtype == "Mutual fund / SIP" ? "Mutual fund" : subtype
            return kindLabel + " · " + Day.label(date, date.prefix(4) == Day.today.prefix(4) ? "d MMM" : "d MMM yy")
        case .goal: return "By "+Day.label(date,"MMM yyyy")
        case .schedule: return subtype+" · Monthly"
        case .bill: return subtype.capitalized+" · "+Day.label(date,"d MMM yy")
        default: return ""
        }
    }
}

struct EntryRows: View {
    @Environment(Store.self) var store
    let items: [Record]
    var arrow = false
    var body: some View {
        VStack(spacing:0) {
            ForEach(items) { r in
                Button { store.edit(r) } label: {
                    LineItem(icon:r.symbol,title:r.title,detail:r.subtitle.isEmpty ? nil : r.subtitle,
                             value:r.kind.hasAmount ? store.amount(r.amount) : nil,arrow:arrow,last:r.id == items.last?.id,
                             categoryMark:store.book.categoryMark(for:r))
                }.buttonStyle(.plain).controlID("entry-"+r.kind.rawValue)
            }
        }
    }
}
struct BillRows: View {
    @Environment(Store.self) var store
    let items: [Occurrence]
    var body: some View {
        VStack(spacing:0) {
            ForEach(items) { o in
                Button {
                    if let paid = o.expense { store.edit(paid) }
                    else { store.sheet = .payment(o) }
                } label: {
                    let status = o.expense == nil ? Day.relative(o.due) : "Paid"
                    let detail = o.due.prefix(4) == Day.today.prefix(4) ? status : String(o.due.prefix(4)) + " · " + status
                    LineItem(icon: o.bill.symbol, title: o.bill.name, detail: detail,
                             value: store.amount(o.expense?.amount ?? o.bill.amount),
                             last: o.id == items.last?.id, date: o.due)
                }.buttonStyle(.plain).controlID(o.expense == nil ? "unpaidBill" : "paidBill")
            }
        }
    }
}
struct AddLine: View {
    @Environment(Store.self) var store
    let kind: Kind
    var body: some View {
        if !store.readOnly && store.book.allows(kind) {
            Button { store.new(kind) } label: {
                Label("Add "+kind.name,systemImage:"plus.circle.fill").font(.headline).foregroundStyle(accent).frame(maxWidth:.infinity,minHeight:54)
                    .background(panel,in:.rect(cornerRadius:16))
            }.buttonStyle(.plain).controlID("new-"+kind.rawValue)
        } else { Text("No records to show.").foregroundStyle(subtle) }
    }
}
struct Home: View {
    @Environment(Store.self) var store
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var summaryVisible = true

    var body: some View {
        let m = store.summary
        let holdings = store.book.records(.holding)
        let complete = [.income,.expense,.bill].allSatisfy { store.book.allows($0) }
        ScrollViewReader { proxy in
            FullPage(title:nil) {
                Avatar(expanded:true)
            } content: {
                if complete {
                    BalanceSummary(income: m.earned, spent: m.spent, due: m.due)
                        .onScrollVisibilityChange(threshold: 0.05) { visible in
                            withAnimation(reduce ? nil : .easeInOut(duration: 0.23)) { summaryVisible = visible }
                        }
                    Hairline()
                } else {
                    MonthButton()
                    Text("This profile has limited access. A monthly balance needs income, expenses and bills.")
                        .font(.callout).foregroundStyle(subtle)
                }
                if m.income.isEmpty && store.book.allows(.income) && !store.readOnly {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Start your " + Day.label(store.month,"MMMM")).font(.title2.bold())
                        Text("Add income you’ve received to see what’s left after spending and bills.")
                            .foregroundStyle(subtle)
                        Button { store.new(.income) } label: { Primary(title:"Add income",symbol:"plus") }
                            .controlID("firstIncome")
                    }.buttonStyle(.plain)
                }
                if store.book.allows(.bill) && store.book.allows(.expense) {
                    VStack(spacing: 3) {
                        heading("Coming Up") { store.path.append(.collection(.bill)) }
                        if m.unpaid.isEmpty {
                            if m.bills.isEmpty { AddLine(kind: .bill) }
                            else {
                                Label("All bills paid", systemImage:"checkmark.circle")
                                    .foregroundStyle(subtle).frame(maxWidth:.infinity, alignment:.leading).padding(.vertical, 8)
                            }
                        } else { BillRows(items: Array(m.unpaid.prefix(2))) }
                    }
                }
                if store.book.allows(.expense) {
                    VStack(spacing: 3) {
                        heading("Recent Expenses") { store.toggleTab(1) }
                        if m.expenses.isEmpty { AddLine(kind: .expense) }
                        else { EntryRows(items: Array(m.expenses.prefix(3))) }
                    }
                }
                if store.book.allows(.holding) {
                    VStack(spacing: 3) {
                        heading("Savings") { store.toggleTab(2) }
                        if holdings.isEmpty { AddLine(kind: .holding) }
                        else {
                            Button { store.toggleTab(2) } label: {
                                LineItem(icon: "wallet.bifold", title: "\(holdings.count) "+(holdings.count == 1 ? "holding" : "holdings"),
                                         detail: "Recorded values", value: store.amount(holdings.total), last: true)
                            }.buttonStyle(.plain)
                        }
                    }
                }
                if store.book.allows(.income) && !m.income.isEmpty {
                    VStack(spacing: 3) {
                        heading("Income") { store.path.append(.collection(.income)) }
                        EntryRows(items: m.income)
                    }
                }
            }
            .safeAreaBar(edge: .bottom, spacing: 0) {
                if complete && !summaryVisible {
                    CompactBalance(total: m.left) {
                        withAnimation(reduce ? nil : .smooth(duration: 0.42)) {
                            proxy.scrollTo("pageTop", anchor: .top)
                        }
                    }
                    .padding(.horizontal, 20)
                    .transition(reduce ? .identity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }

    func heading(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SectionLabel(title: title, opensDetail: true)
                .frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

private struct CompactBalance: View {
    let total: Int
    let returnToTop: () -> Void
    @Environment(Store.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        HStack(spacing: 0) {
            Button(action: { Monitoring.tap("Return to summary"); returnToTop() }) {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.up").font(.footnote.bold()).foregroundStyle(subtle)
                    let layout = type >= .xxLarge
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                        : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        Text("Left after bills").font(.subheadline)
                        if type < .xxLarge { Spacer(minLength: 0) }
                        Text(store.amount(total)).font(.headline).lineLimit(1).minimumScaleFactor(0.55).privacySensitive()
                    }
                    if type >= .xxLarge { Spacer(minLength: 0) }
                }
                .frame(minHeight: 48).contentShape(Rectangle())
            }
            .controlID("compactBalance")
            .accessibilityHint("Returns to the monthly summary")
            Button { store.hidden.toggle() } label: {
                Image(systemName: store.hidden ? "eye.slash" : "eye")
                    .font(.body).frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel(store.hidden ? "Show amounts" : "Hide amounts")
        }
        .buttonStyle(.plain).foregroundStyle(ink)
        .padding(.leading, 18).padding(.trailing, 5).padding(.vertical, type >= .xxLarge ? 8 : 2)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 27))
    }
}
