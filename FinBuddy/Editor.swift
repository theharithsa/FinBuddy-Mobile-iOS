import SwiftUI

struct Editor: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    @State var r: Record
    let creating: Bool
    @State var digits: String
    @State var rate: String
    @State var confirm = false
    @State var failure: String?
    @State var scanning = false
    @State var reviewedScan = false
    @State var saveSubmitted = false
    @FocusState var focused: Bool
    @State private var keyboardVisible = false

    init(record: Record,creating:Bool) {
        self.creating = creating
        _r = State(initialValue:record)
        _digits = State(initialValue:record.amount > 0 || !creating ? INR.digits(record.amount) : "")
        _rate = State(initialValue:String(format:"%.8g",record.annualRate*100))
    }

    var k: Kind { r.kind }
    var title: String { (store.readOnly ? "" : creating ? "Add " : "Edit ")+k.name }
    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if k.hasAmount {
                        Section {
                            VStack(spacing:3) {
                                Text(k == .goal ? "Target amount" : k == .schedule ? "Monthly deposit" : k == .budget ? "Monthly limit" : "Amount")
                                    .font(.subheadline.weight(.medium)).foregroundStyle(subtle)
                                TextField("₹0",text:$digits)
                                    .font(.system(size:46,weight:.bold,design:.rounded)).multilineTextAlignment(.center)
                                    .keyboardType(.decimalPad).focused($focused)
                                    .accessibilityLabel("Amount in rupees").controlID("amount")
                                if !digits.isEmpty {
                                    Text(INR.parse(digits).map(money) ?? "Use up to two decimal places").font(.footnote).foregroundStyle(subtle)
                                }
                            }.frame(maxWidth:.infinity)
                        }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    }
                    if k == .expense {
                        ReceiptControl(r:$r,digits:$digits,scanning:$scanning,reviewed:$reviewedScan)
                    }
                    Section {
                        fields
                    } footer: {
                        if store.mode == .sample { Text("Changes to this sample household reset when you leave.") }
                        if k == .template { Text("Reuse this template when you log a purchase. It won’t add charges automatically.") }
                    }
                    if k == .goal { allocationFields }
                    if k == .schedule { scheduleFields }
                }.disabled(saveSubmitted)
                if k == .template && !creating && !store.readOnly {
                    Button("Use for a new expense",systemImage:"plus.circle") {
                        var expense = Record.new(.expense,month:store.month)
                        expense.category = r.category
                        expense.amount = INR.parse(digits) ?? r.amount
                        expense.name = r.note.isEmpty ? r.name : r.note
                        Monitoring.tap("Use expense template")
                        store.sheet = .record(expense,true)
                    }
                }
                if !store.readOnly && !creating {
                        if r.hasReceipt && !store.canAttach {
                            Text("Use the web workspace to remove an existing attachment or delete this expense.").font(.footnote)
                        } else {
                            Button("Delete "+k.name,role:.destructive) { Monitoring.tap("Review deletion"); confirm = true }.disabled(store.busy || scanning)
                        }
                }
            }.listSectionSpacing(18).scrollDismissesKeyboard(.interactively)
                .scrollContentBackground(.hidden).background(Color(uiColor: .systemGroupedBackground))
                .sensitivePresentation().navigationTitle(title.prefix(1).uppercased()+title.dropFirst()).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { Monitoring.tap("Cancel edit"); dismiss() }
                            .tint(.primary).disabled(store.busy)
                    }
                    if !store.readOnly {
                        ToolbarItem(placement: .confirmationAction) {
                            if store.busy || saveSubmitted { ProgressView() }
                            else {
                                Button("Save " + k.name, systemImage: "checkmark") { commit(delete: false) }
                                    .buttonStyle(.glassProminent).tint(Theme.current.button)
                                    .controlID("save").disabled(scanning)
                            }
                        }
                        if keyboardVisible {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Done", systemImage: "keyboard.chevron.compact.down") {
                                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                                }.tint(.primary)
                            }
                        }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardVisible = true }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardVisible = false }
                .confirmationDialog("Delete "+k.name+"?",isPresented:$confirm,titleVisibility:.visible) {
                    Button("Delete",role:.destructive) { commit(delete:true) }
                } message: { Text(!r.paymentKey.isEmpty ? "Deleting this payment expense reopens the bill." : "This removes the record from "+store.activeTitle+".") }
                .alert("Check your changes",isPresented:Binding(get:{ failure != nil },set:{ if !$0 { failure = nil } })) {
                    Button("OK") { failure = nil }
                } message: { Text(failure ?? "") }
        }
    }
    @ViewBuilder var fields: some View {
        if k != .expense && k != .budget {
            TextField("Name",text:$r.name).controlID("name")
        }
        if k == .category {
            CategoryStylePicker(record:$r)
        }
        if [.expense,.template,.budget].contains(k) {
            CategoryPicker(selection:$r.category, emptyTitle:"Choose").controlID("category")
                .onChange(of: r.category) { _, _ in Monitoring.tap("Choose category") }
        }
        if k == .expense {
            HStack { Text("Note"); TextField("Optional",text:$r.name,axis:.vertical).multilineTextAlignment(.trailing).lineLimit(1...4).controlID("note") }
        }
        if [.income,.bill,.expense,.holding].contains(k) {
            DatePicker(k == .bill ? "First due date" : k == .holding ? "Recorded on" : "Date",
                       selection:Binding(get:{ Day.date(r.date) },set:{ r.date = Day.key($0) }),displayedComponents:.date)
        }
        if k == .expense {
            HStack {
                Text("Paid with")
                TextField("Choose",text:$r.app).multilineTextAlignment(.trailing)
                Menu("Choose",systemImage:"chevron.up.chevron.down") {
                    ForEach(store.book.apps,id:\.self) { app in Button(app) { Monitoring.tap("Choose payment method"); r.app = app } }
                }.labelStyle(.iconOnly).frame(minWidth:40,minHeight:38)
            }
            if !store.book.people.isEmpty {
                NavigationLink {
                    List(store.book.people.keys.sorted(),id:\.self) { id in
                        Button {
                            Monitoring.tap("Change expense participants")
                            if r.peopleIds.contains(id) { r.peopleIds.removeAll { $0 == id } } else { r.peopleIds.append(id) }
                        } label: {
                            HStack { Text(store.book.people[id] ?? ""); Spacer(); if r.peopleIds.contains(id) { Image(systemName:"checkmark") } }
                        }.disabled(store.readOnly)
                    }.navigationTitle("People")
                } label: {
                    PrivateSummary("People",value:r.peopleIds.isEmpty ? "Choose" : r.peopleIds.compactMap { store.book.people[$0] }.joined(separator:", "))
                }
            }
            if !r.paymentKey.isEmpty { Label("Linked bill payment",systemImage:"link").font(.footnote).foregroundStyle(subtle) }
        }
        if k == .bill || k == .holding || k == .template {
            let choices = k == .bill ? Record.repeats : k == .holding ? Record.holdingKinds : Record.frequencies
            Picker(k == .holding ? "Type" : "Repeat",selection:$r.subtype) {
                ForEach(choices,id:\.self) { Text(k == .holding ? $0 : $0.capitalized).tag($0) }
            }
        }
        if k == .template || k == .person { TextField(k == .person ? "Relationship (optional)" : "Expense note",text:$r.note) }
        if k == .goal { MonthField(label:"Target month",month:$r.date) }
    }

    @ViewBuilder var allocationFields: some View {
        Section {
            let holdings = store.book.records(.holding)
            ForEach(holdings) { h in
                let bp = r.allocations.first(where:{ $0.holdingId == h.id })?.basisPoints ?? 0
                let share = Binding<Double>(get:{ Double(bp) },set:{ value in
                    r.allocations.removeAll { $0.holdingId == h.id }
                    if value > 0 { r.allocations.append(Allocation(holdingId:h.id,basisPoints:Int(value))) }
                })
                VStack(alignment:.leading) {
                    PrivateSummary(h.name,value:INR.digits(bp)+"%")
                    Slider(value:share,in:0...10000,step:100).accessibilityLabel(h.name)
                        .accessibilityValue(INR.digits(bp)+"%")
                }
            }
            ForEach(r.allocations.filter { a in !holdings.contains { $0.id == a.holdingId } },id:\.holdingId) { missing in
                Button("Unlink missing holding",role:.destructive) { r.allocations.removeAll { $0 == missing } }
            }
            if holdings.isEmpty { Text("Add a holding in Savings to allocate a balance.").foregroundStyle(subtle) }
            else { PrivateSummary("Allocated",value:money(store.book.assigned(r))) }
        } header: { Text("Link savings") } footer: { Text("Choose a share of each holding. Linking it won’t move money.") }
    }

    @ViewBuilder var scheduleFields: some View {
        Section("Forecast assumptions") {
            Picker("Type",selection:$r.subtype) {
                ForEach(Array(Set(["RD","SIP","Other",r.subtype])).sorted(),id:\.self) { Text($0).tag($0) }
            }
            HStack {
                Text("Annual rate")
                TextField("0",text:$rate).multilineTextAlignment(.trailing).keyboardType(.decimalPad)
                Text("%")
            }
            MonthField(label:"Start",month:$r.date)
            Toggle("Set an end month",isOn:Binding(get:{ r.endMonth != nil },set:{ r.endMonth = $0 ? Day.shift(r.date,11) : nil }))
            if let end = r.endMonth { MonthField(label:"End",month:Binding(get:{ end },set:{ r.endMonth = $0 })) }
            if r.assetKey == nil {
                Picker("Goal",selection:$r.goalId) {
                    Text("None").tag(String?.none)
                    ForEach(store.book.records(.goal)) { g in Text(g.name).tag(Optional(g.id)) }
                }
            } else { Text("Linked asset · "+(r.assetKey ?? "")) }
            Toggle("Include earlier deposits",isOn:$r.includePast).onChange(of:r.includePast) { _,v in if v { r.balanceThrough = nil } }
            if !r.includePast {
                Toggle("Skip deposits already recorded",isOn:Binding(get:{ r.balanceThrough != nil },set:{ r.balanceThrough = $0 ? Day.month : nil }))
                if let value = r.balanceThrough { MonthField(label:"Recorded through",month:Binding(get:{ value },set:{ r.balanceThrough = $0 })) }
            }
        }
        if let end = r.endMonth ?? store.book.records(.goal).first(where:{ $0.id == r.goalId })?.month,
           let amount = INR.parse(digits), let pct = Double(rate) {
            let estimate = Record(kind:.schedule,amount:amount,date:r.date,subtype:r.subtype,endMonth:end,annualRate:pct/100)
            if let result = Projection.deposit(estimate,from:r.month,through:end) {
                Section("Estimated maturity") {
                    PrivateSummary("Deposits",value:String(result.count))
                    PrivateSummary("Principal",value:money(result.principal))
                    PrivateSummary("Growth",value:money(result.interest))
                    PrivateSummary("Total",value:money(result.value)).bold()
                }
            }
        }
    }
    func commit(delete: Bool) {
        guard !saveSubmitted else { return }
        focused = false
        if !delete {
            if k.hasAmount {
                guard let amount = INR.parse(digits) else { Monitoring.tap("Invalid amount"); failure = "Enter rupees with up to two decimal places."; return }
                r.amount = amount
            }
            if k == .schedule {
                guard let pct = Double(rate), (0...200).contains(pct) else { Monitoring.tap("Invalid rate"); failure = "Enter a rate between 0 and 200%."; return }
                r.annualRate = pct / 100
            }
            r.name = r.name.trimmingCharacters(in:.whitespacesAndNewlines)
            r.app = r.app.trimmingCharacters(in:.whitespacesAndNewlines)
        }
        saveSubmitted = true
        Task {
            do { try await store.commit(delete ? .delete(r) : .save(r,creating:creating)) }
            catch { failure = error.localizedDescription; saveSubmitted = false }
        }
    }
}

struct MonthField: View {
    let label: String
    @Binding var month: String
    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Picker("Month",selection:Binding(get:{ Day.index(month)%12 },set:{ month = Day.at((Day.index(month)/12)*12+$0) })) {
                ForEach(0..<12,id:\.self) { Text(Day.label(Day.at(24000+$0),"MMM")).tag($0) }
            }.labelsHidden().accessibilityLabel(label+" month")
            Picker("Year",selection:Binding(get:{ Day.index(month)/12 },set:{ month = Day.at($0*12+Day.index(month)%12) })) {
                ForEach(1900...2200,id:\.self) { Text(String($0)).tag($0) }
            }.labelsHidden().accessibilityLabel(label+" year")
        }.pickerStyle(.menu)
    }
}

struct PaymentView: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    let item: Occurrence
    @State var amount: String
    @State var paid = Date()
    @State var existing = false
    @State var link = ""
    @State var errorText: String?
    init(item:Occurrence) { self.item = item; _amount = State(initialValue:INR.digits(item.bill.amount)) }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PrivateSummary(item.bill.name,value:money(item.bill.amount)).font(.headline)
                    PrivateSummary("Due",value:Day.label(item.due,"d MMM yyyy"))
                    if !store.readOnly {
                        Button("Edit bill schedule",systemImage:"calendar") { store.edit(item.bill) }
                    }
                }
                if !store.readOnly && store.book.allows(.expense) {
                    Section {
                        Picker("Payment",selection:$existing) { Text("Record").tag(false); Text("Link expense").tag(true) }.pickerStyle(.segmented)
                        if existing {
                            Picker("Expense",selection:$link) {
                                Text("Choose").tag("")
                                ForEach(store.book.records(.expense).filter { $0.paymentKey.isEmpty && $0.date <= Day.today }.sorted { $0.date > $1.date }) { e in
                                    Text(e.title+" · "+Day.label(e.date,"d MMM yy")+" · "+money(e.amount)).tag(e.id)
                                }
                            }
                        } else {
                            HStack { Text("₹"); TextField("Amount",text:$amount).keyboardType(.decimalPad) }
                            DatePicker("Paid on",selection:$paid,in:...Date(),displayedComponents:.date)
                        }
                    } footer: {
                        Text(existing ? "Link a recorded expense without adding it again." : "This creates one expense and marks this bill as paid.")
                    }
                    Button { submit() } label: {
                        Primary(title:existing ? "Link expense" : "Record payment",symbol:"checkmark")
                    }.buttonStyle(.plain).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                        .disabled(store.busy || (existing && link.isEmpty)).controlID("pay")
                }
            }.sensitivePresentation().navigationTitle("Bill payment").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Close",systemImage:"xmark") { Monitoring.tap("Cancel bill payment"); dismiss() }.tint(.primary).disabled(store.busy) } }
            .alert("Payment",isPresented:Binding(get:{errorText != nil},set:{_ in errorText = nil})) { Button("OK") {} } message:{ Text(errorText ?? "") }
        }.presentationDetents([.large])
    }
    func submit() {
        Task {
            do { try await store.commit(.pay(item,amount:existing ? item.bill.amount : INR.parse(amount) ?? 0,day:Day.key(paid),link:existing ? link : nil)) }
            catch { errorText = error.localizedDescription }
        }
    }
}
