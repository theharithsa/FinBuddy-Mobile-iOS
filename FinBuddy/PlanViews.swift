import SwiftUI
import Charts

struct Savings: View {
    @Environment(Store.self) var store
    var body: some View {
        let holdings = store.book.records(.holding).sorted { $0.amount > $1.amount }
        FullPage(title:"Savings") {
            if store.book.allows(.holding) && !store.readOnly {
                Button { store.new(.holding) } label: {
                    Image(systemName:"plus").font(.title3.bold()).foregroundStyle(ink).frame(width:44,height:44)
                }.buttonStyle(.plain).glassEffect(.regular.interactive(),in:.circle).accessibilityLabel("Add holding")
            }
        } content: {
            if store.book.allows(.holding) {
                AmountHero(title:holdings.map(\.date).max().map { "Last recorded "+Day.label($0,"d MMM yyyy") } ?? "Recorded savings",
                           amount:store.amount(holdings.total),note:"Separate from your monthly balance")
                VStack(spacing:5) {
                    SectionLabel(title:"Holdings")
                    if holdings.isEmpty { AddLine(kind:.holding) }
                    else { EntryRows(items:holdings,arrow:true) }
                }
            } else { NoAccess() }
            if store.book.tools.contains("finvision") {
                Button { store.path.append(.vision) } label: {
                    VStack(spacing:5) {
                        SectionLabel(title:"FinVision",opensDetail:true)
                        ForEach(store.book.records(.goal)) { g in
                            let saved = store.book.assigned(g)
                            let fraction = Double(saved)/Double(max(1,g.amount))
                            VStack(alignment:.leading,spacing:13) {
                                HStack {
                                    Text(g.name).font(.headline)
                                    Spacer()
                                    if !store.hidden { Text(fraction.formatted(.percent.precision(.fractionLength(0)))).font(.subheadline.bold()).foregroundStyle(ink) }
                                }
                                if !store.hidden {
                                    ProgressView(value:min(1,fraction)).tint(accent)
                                    Text(money(saved)+" saved of "+money(g.amount)).font(.subheadline).foregroundStyle(subtle)
                                }
                            }.padding(.vertical,12)
                        }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).controlID("plan")
            }
        }
    }
}

struct VisionPlan: View {
    @Environment(Store.self) var store
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                if store.book.allows(.goal) {
                    SectionLabel(title:"Goals")
                    ForEach(store.book.records(.goal)) { goal in
                        GoalPanel(goal:goal)
                    }
                    AddLine(kind:.goal)
                    SectionLabel(title:"Monthly Deposits").padding(.top,8)
                    let schedules = store.book.records(.schedule)
                    if !schedules.isEmpty { EntryRows(items:schedules,arrow:true) }
                    AddLine(kind:.schedule)
                    Text("Estimates assume deposits at the start of each month. Actual returns can vary. Plans don’t change your ledger.").font(.footnote).foregroundStyle(subtle)
                } else {
                    ContentUnavailableView("Connect FinVision",systemImage:"chart.xyaxis.line",description:Text("Set up FinVision on the web with the same Google account, then refresh here."))
                    Link("Open FinVision",destination:URL(string:"https://myfinbuddy.app/finvision")!).buttonStyle(.glass)
                }
            }.padding(20)
        }.navigationTitle("FinVision").background(paper).foregroundStyle(ink).refreshable { await store.refresh(userInitiated: true) }
    }
}

struct GoalPanel: View {
    @Environment(Store.self) var store
    let goal: Record
    private struct Dot: Identifiable { let id, value: Int }
    private var samples: [Dot] {
        let first = Day.index(Day.month), last = Day.index(goal.month)
        guard last > first else { return [] }
        let count = min(last-first,24)
        return (0...count).compactMap { i in
            let n = first + (last-first)*i/count
            var g = goal
            g.date = Day.at(n)
            return store.book.forecast(g).map { Dot(id:n-first,value:$0) }
        }
    }
    var body: some View {
        let saved = store.book.assigned(goal)
        let estimate = store.book.forecast(goal)
        let missing = goal.allocations.contains { a in !store.book.records(.holding).contains { $0.id == a.holdingId } }
        VStack(alignment:.leading,spacing:12) {
            Button { store.edit(goal) } label: {
                HStack {
                    Text(goal.name).font(.headline).multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName:store.readOnly ? "chevron.right" : "pencil.circle.fill").font(.title2).foregroundStyle(accent)
                }.contentShape(Rectangle()).frame(minHeight:38)
            }.buttonStyle(.plain)
            Text("Target "+store.amount(goal.amount)+" by "+Day.label(goal.month,"MMM yyyy")).font(.subheadline).foregroundStyle(subtle)
            if missing { Label("A linked holding is unavailable. Check the allocation.",systemImage:"exclamationmark.triangle").font(.footnote).foregroundStyle(subtle) }
            if !store.hidden, let estimate {
                let gap = max(0,goal.amount-estimate)
                let series = samples
                Text(money(estimate)).font(.largeTitle.bold()).minimumScaleFactor(0.6).lineLimit(1)
                Text(gap > 0 ? money(gap)+" below target" : "Target covered in this estimate").font(.subheadline.bold()).foregroundStyle(subtle)
                if let end = series.last, end.id > 0 {
                    Chart {
                        RuleMark(y:.value("Target",Double(goal.amount)/100)).lineStyle(StrokeStyle(lineWidth:1,dash:[4,4])).foregroundStyle(subtle)
                        ForEach(series) { dot in
                            AreaMark(x:.value("Months from now",Double(dot.id)),y:.value("Estimated rupees",Double(dot.value)/100))
                                .foregroundStyle(.linearGradient(colors:[accent.opacity(0.14),accent.opacity(0.02)],startPoint:.top,endPoint:.bottom))
                            LineMark(x:.value("Months from now",Double(dot.id)),y:.value("Estimated rupees",Double(dot.value)/100))
                                .foregroundStyle(accent).lineStyle(StrokeStyle(lineWidth:2.5))
                        }
                    }
                    .chartXScale(domain:0.0...Double(end.id))
                    .chartYScale(domain:0.0...Double(max(1,goal.amount,estimate))/100)
                    .chartXAxis(.hidden).chartYAxis(.hidden).frame(height:92)
                    HStack { Text(Day.label(Day.month,"MMM yy")); Spacer(); Text(Day.label(goal.month,"MMM yy")) }.font(.caption).foregroundStyle(subtle)
                }
                Divider()
                PrivateSummary("Linked savings",value:money(saved))
                let linked = store.book.records(.schedule).filter { $0.goalId == goal.id }
                let principal = linked.compactMap { r in
                    Projection.deposit(r,from:r.includePast ? r.month : Day.month,through:goal.month,after:r.balanceThrough)?.principal
                }.reduce(0,+)
                PrivateSummary("Planned deposits",value:money(principal))
                PrivateSummary("Estimated growth",value:money(estimate-saved-principal))
                let n = Day.index(goal.month)-Day.index(Day.month)+1
                if gap > 0 && n > 0 { Text("To close the gap without extra growth, set aside "+money((gap+n-1)/n)+" more each month.").font(.footnote).foregroundStyle(subtle) }
            } else if !store.hidden { Text("Estimate unavailable for these terms.").foregroundStyle(subtle) }
        }.padding(.vertical,8)
    }
}
