import SwiftUI

struct More: View {
    @Environment(Store.self) var store
    var body: some View {
        FullPage(title:"More") { Avatar() } content: {
            VStack(spacing:10) {
                SectionLabel(title:"Money Tools")
                VStack(spacing:0) {
                    row("chart.xyaxis.line","FinVision",.vision)
                    if store.book.allows(.income) { row("arrow.down.left","Income",.collection(.income)) }
                    if store.book.allows(.bill) { row("calendar","Bills & EMIs",.collection(.bill)) }
                    if store.book.allows(.budget) { row("chart.pie","Budgets",.collection(.budget)) }
                    if store.book.allows(.expense) {
                        row("chart.bar","Overview",.overview)
                        row("repeat","Recurring templates",.collection(.template),true)
                    }
                }
            }
            VStack(spacing:10) {
                SectionLabel(title:"Your FinBuddy")
                VStack(spacing:0) {
                    if store.book.allows(.expense) {
                        row("square.grid.2x2","Categories",.collection(.category))
                        row("person.2","People",.collection(.person))
                    }
                    row("gearshape","Settings",.settings)
                    row("questionmark.circle","Help centre",.help,true)
                }
            }
            Button { store.sheet = .profile } label: {
                VStack(spacing:0) {
                    LineItem(icon:"person.crop.circle.fill",title:store.activeTitle,detail:store.mode == .device ? "Stored on this iPhone" : store.book.profileName,arrow:true,last:true)
                }
            }.buttonStyle(.plain)
        }
    }
    private func row(_ icon:String,_ text:String,_ route:Route,_ last:Bool = false) -> some View {
        NavigationLink(value:route) { LineItem(icon:icon,title:text,arrow:true,last:last,plainIcon:true) }.buttonStyle(.plain)
    }
}

struct Profile: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    @State var confirm = false
    var action: String {
        switch store.mode {
        case .sample: "Leave sample household"
        case .cloud: "Sign out"
        default: "Leave Private Mode"
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PrivateSummary(store.book.profileName,value:store.activeTitle)

                } footer: {
                    switch store.mode {
                    case .sample: Text("This is fictional data. Leaving the sample household resets your changes.")
                    case .cloud: Text("Your account syncs with FinBuddy. Signing out keeps your records in your account.")
                    default: Text("This ledger stays on your iPhone. Switching workspaces keeps it here. Removing the app deletes it.")
                    }
                }
                Button(action,role:.destructive) { confirm = true }.disabled(store.busy).controlID("leave")
            }.navigationTitle("Profile").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Close",systemImage:"xmark") { dismiss() } } }
                .confirmationDialog(action+"?",isPresented:$confirm,titleVisibility:.visible) {
                    Button("Continue",role:.destructive) { store.leave() }.controlID("confirmLeave")
                }
        }
    }
}
struct SettingsView: View {
    @Environment(Store.self) var store
    @AppStorage("appearance") var appearance = "System"
    @AppStorage("fontStyle") var fontStyle = "System"
    @AppStorage("privacyShield") var privacy = true
    var body: some View {
        @Bindable var theme = Theme.current
        @Bindable var store = store
        ScrollView {
            VStack(alignment:.leading, spacing:24) {
                PrivateModeSection()
                group("Appearance", footer:"Your iPhone controls text size, contrast, motion and Liquid Glass transparency.") {
                    Picker("Appearance",selection:$appearance) {
                        ForEach(["System","Light","Dark"],id:\.self) { Text($0) }
                    }.pickerStyle(.segmented)
                        .onChange(of: appearance) { _, _ in Monitoring.tap("Change appearance") }
                    Divider()
                    choice("Accent colour", id:"accentChoice", selection:$theme.palette, options:Theme.choices)
                        .onChange(of: theme.palette) { _, _ in Monitoring.tap("Change accent") }
                    Divider()
                    choice("Font", id:"fontChoice", selection:$fontStyle, options:["System","Rounded","Serif"])
                        .onChange(of: fontStyle) { _, _ in Monitoring.tap("Change font") }
                    Divider()
                    Button("Reset appearance") { appearance = "System"; fontStyle = "System"; theme.palette = "Rose" }
                        .frame(minHeight:44)
                }
                group("App icon", footer:"Choose the icon that appears on your Home Screen.") {
                    BadgeChoice()
                }
                group("Privacy", footer:"Dynatrace receives performance, crash and activity reports in all modes. Business events describe actions and outcomes without amounts, notes or receipts. Replay masks sensitive screens.") {
                    Toggle("Hide amounts in summaries",isOn:$store.hidden)
                    Divider()
                    if store.privateMode {
                        Toggle("Hide app switcher preview", isOn: .constant(true)).disabled(true)
                    } else {
                        Toggle("Hide app switcher preview",isOn:$privacy)
                            .onChange(of: privacy) { _, _ in Monitoring.tap("Change app switcher privacy") }
                    }
                    Divider()
                    MonitoringControls()
                    if !store.privateMode {
                        Divider()
                        Link("Privacy policy",destination:URL(string:"https://myfinbuddy.app/docs/privacy-policy.html")!)
                            .frame(minHeight:44)
                    }
                }
                group("FinBuddy", footer:"") {
                    Button(store.mode == .cloud ? "Switch profiles" : "Profile and connection") { store.sheet = .profile }.frame(minHeight:44)
                    Divider()
                    NavigationLink("Help centre",value:Route.help).frame(minHeight:44)
                    Divider()
                    LabeledContent("Version",value:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.0")
                        .frame(minHeight:44)
                }
            }.padding(20)
        }.background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Settings")
            .navigationBarBackButtonHidden(Monitoring.shared.stoppingReplay)
            .disabled(Monitoring.shared.stoppingReplay)
            .accessibilityHidden(Monitoring.shared.stoppingReplay)
            .overlay {
                // Keep the user on a masked, non-financial surface while the
                // SDK applies its asynchronous replay preference.
                if Monitoring.shared.stoppingReplay {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Stopping replay…").font(.headline)
                        Text("Your financial screens will stay hidden until Dynatrace confirms the change.")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(paper.ignoresSafeArea())
                    .sensitivePresentation()
                    .controlID("stoppingReplay")
                }
            }
    }

    private func group<Content: View>(_ title: String, footer: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment:.leading, spacing:8) {
            Text(title).font(.headline).padding(.leading,14).accessibilityAddTraits(.isHeader)
            VStack(alignment:.leading, spacing:7) { content() }
                .padding(.horizontal,16).padding(.vertical,10)
                .background(paper, in:.rect(cornerRadius:18))
            if !footer.isEmpty {
                Text(footer).font(.footnote).foregroundStyle(subtle).padding(.horizontal,14)
            }
        }
    }

    private func choice(_ title: String, id: String, selection: Binding<String>, options: [String]) -> some View {
        Menu {
            ForEach(options, id:\.self) { option in
                Button {
                    selection.wrappedValue = option
                } label: {
                    if selection.wrappedValue == option { Label(option,systemImage:"checkmark") }
                    else { Text(option) }
                }
            }
        } label: {
            HStack {
                Text(title).foregroundStyle(ink)
                Spacer()
                Text(selection.wrappedValue)
                Image(systemName:"chevron.up.chevron.down").font(.caption.bold())
            }.frame(minHeight:44).contentShape(Rectangle())
        }.accessibilityLabel(Text(title)).accessibilityValue(Text(selection.wrappedValue)).controlID(id)
    }
}
struct Help: View {
    @Environment(Store.self) var store
    var body: some View {
        List {
            Section("Your month") {
                Text("Income minus expenses and unpaid bills gives the amount left. Unpaid bills carry forward. Tap a due bill to record a payment or link an expense.")
                Text("Use the plus button for a purchase. Scanning suggests fields. Check the total, date and category before saving.")
            }
            Section("Your records") {
                Text("Private records stay on this phone and are excluded from backups. Sample records reset when you leave. Sign in with Google to sync with the website.")
                Text("Pull down to refresh a connected profile. If a save was interrupted, retry the same form or refresh to see whether it succeeded.")
            }
            Section("Private Mode") {
                Text("Choose Private Mode in Settings to use an encrypted ledger offline. Return to Settings to leave. Your private records stay separate and never sync to a connected account.")
            }
            if !store.privateMode {
                Link("FinBuddy help centre",destination:URL(string:"https://myfinbuddy.app/docs/index.html")!)
                Link("Terms and conditions",destination:URL(string:"https://myfinbuddy.app/docs/terms-and-conditions.html")!)
            }
        }.navigationTitle("Help centre")
    }
}

private struct MonitoringControls: View {
    private var monitor: Monitoring { .shared }
    var body: some View {
        Toggle("Usage and crash reports", isOn: Binding(
            get: { monitor.enabled },
            set: { monitor.configure(usage: $0, replay: false) }
        )).controlID("monitorUsage").disabled(monitor.applying)
        Divider()
        Toggle("Masked session replay", isOn: Binding(
            get: { monitor.replay },
            set: { monitor.configure(usage: true, replay: $0) }
        )).controlID("monitorReplay").disabled(!monitor.enabled || monitor.applying)
        if let warning = monitor.warning { Text(warning).font(.footnote) }
    }
}
