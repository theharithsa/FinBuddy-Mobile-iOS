import SwiftUI
import GoogleSignIn
import DynatraceSessionReplay

@main struct FinBuddyApp: App {
    @State private var store = Store()
    @State private var opening = true
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var shield = PreviewShield()
    @Environment(\.scenePhase) private var phase
    @AppStorage("appearance") private var appearance = "System"
    @AppStorage("fontStyle") private var fontStyle = "System"
    @AppStorage("privacyShield") private var privacy = true
    var body: some Scene {
        WindowGroup {
            @Bindable var store = store
            ZStack {
                if opening || store.loading || store.loadingAccount {
                    LaunchView(message:store.loadingAccount || store.remembered == .cloud ? "Syncing your finances…" :
                                store.remembered == .device ? "Opening Private Mode…" : "Opening FinBuddy…")
                        .transition(.opacity).zIndex(1).allowsHitTesting(false)
                } else if store.mode == .welcome {
                    Welcome().transition(.opacity)
                } else {
                    MainView().sensitivePresentation()
                        .transition(reduce ? .identity : .opacity.combined(with:.offset(y:10)))
                }
            }
            .background(paper.ignoresSafeArea()).environment(store).tint(accent)
            .fontDesign(fontStyle == "Rounded" ? .rounded : fontStyle == "Serif" ? .serif : .default)
            .preferredColorScheme(appearance == "System" ? nil : appearance == "Dark" ? .dark : .light)
            .environment(\.timeZone,Day.zone)
            .environment(\.calendar,Day.calendar)
            .animation(reduce ? nil : .easeInOut(duration:0.32),value:opening || store.loading || store.loadingAccount)
            .animation(reduce ? nil : .easeOut(duration:0.27),value:store.mode)
            .task {
                // Warm the session in parallel with the initial logo reveal. Never add a delay after a slow load.
                let start = ContinuousClock.now
                // Paint the launch surface before synchronous SDK setup on the main actor.
                try? await Task.sleep(for:.milliseconds(65))
                guard !Task.isCancelled else { return }
                await store.restore()
                if !reduce { try? await Task.sleep(until:start.advanced(by:.milliseconds(620)), clock:.continuous) }
                opening = false
            }
            .onOpenURL { url in _ = GIDSignIn.sharedInstance.handle(url) }
            .onChange(of: store.screen, initial: true) { _, screen in
                Monitoring.shared.show(screen, workspace: store.mode)
            }
            .onChange(of:phase) { old,new in
                if (privacy || store.privateMode) && new != .active { shield.show() } else { shield.hide() }
                if new == .active && old != .active { Task { await store.refresh() } }
            }
            .alert("FinBuddy",isPresented:Binding(get:{ store.issue != nil },set:{ if !$0 { store.issue = nil } })) {
                Button("OK") { store.issue = nil }
            } message: { Text(store.issue ?? "") }
        }
    }
}

struct MainView: View {
    @Environment(Store.self) var store
    @Environment(\.accessibilityReduceMotion) var calm
    @State private var slowRefresh = false
    var body: some View {
        @Bindable var store = store
        NavigationStack(path:$store.path) {
            // Keep the system tab bar alive while the page underneath changes.
            ZStack {
                switch store.tab {
                case 1: Expenses()
                case 2: Savings()
                case 3: More()
                default: Home()
                }
            }
            .safeAreaBar(edge: .bottom, spacing: 0) { Tabs() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for:Route.self) { route in
                switch route {
                case .collection(let kind): CollectionView(kind:kind)
                case .overview: Overview()
                case .vision: VisionPlan()
                case .settings: SettingsView()
                case .help: Help()
                case .privateOptions: PrivateModeDetails()
                }
            }
        }.safeAreaInset(edge:.top,spacing:0) {
            if let text = store.stale {
                Button { Task { await store.refresh(userInitiated: true) } } label: {
                    Label(text+" Tap to refresh.",systemImage:"arrow.clockwise").font(.footnote.bold()).padding(10)
                        .frame(maxWidth:.infinity).background(panel)
                }
            }
        }
        .task(id:store.refreshing) {
            guard store.refreshing else { slowRefresh = false; return }
            try? await Task.sleep(for:.milliseconds(450))
            if !Task.isCancelled && store.refreshing { slowRefresh = true }
        }
        .overlay(alignment:.top) {
            if slowRefresh {
                HStack(spacing:8) {
                    ProgressView().controlSize(.small)
                    Text("Syncing…").font(.footnote.weight(.medium))
                }
                .padding(.horizontal,16).padding(.vertical,9)
                .glassEffect(.regular).allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .animation(calm ? nil : .easeInOut(duration:0.2),value:slowRefresh)
        .animation(calm ? nil : .easeOut(duration:0.18),value:store.tab)
        .sheet(item:$store.sheet) { sheet in
            Group {
                switch sheet {
                case .record(let r,let creating): Editor(record:r,creating:creating)
                case .payment(let item): PaymentView(item:item)
                case .month: MonthView().presentationDetents([.medium,.large])
                case .profile:
                    if store.mode == .cloud { CloudProfiles().presentationDetents([.large]) }
                    else { Profile().presentationDetents([.medium,.large]) }
                }
            }.sensitivePresentation().interactiveDismissDisabled(store.busy)
        }
    }
}

struct Tabs: View {
    @Environment(Store.self) var store
    // UITabBar includes the horizontal glass margins and space below its lens.
    // Align the visible part with the separate action at the top of the row.
    private let diameter: CGFloat = 62

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            SystemTabs(selection: store.tab, tint: accent, select: store.toggleTab)
                .frame(maxWidth: .infinity)
                .frame(height: diameter, alignment: .top)
            if store.book.allows(.expense) && !store.readOnly {
                Button { store.new(.expense) } label: {
                    Image(systemName:"plus").font(.system(size:26,weight:.semibold))
                        .foregroundStyle(ink).frame(width:diameter,height:diameter).contentShape(Circle())
                }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(),in:.circle)
                    .hoverEffect(.highlight)
                    .accessibilityLabel("Add expense").controlID("addExpense")
                    .padding(.trailing, 20)
            }
        }
        .padding(.vertical, 6)
    }
}

/// Let iOS render the glass, track each item under a finger or pointer, and
/// adapt to Liquid Glass, Reduce Transparency and Reduce Motion preferences.
private struct SystemTabs: UIViewRepresentable {
    let selection: Int
    let tint: Color
    let select: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(select: select) }

    func makeUIView(context: Context) -> UITabBar {
        let bar = UITabBar()
        bar.itemPositioning = .fill
        let symbols = ["house", "list.bullet.rectangle", "wallet.bifold", "ellipsis"]
        bar.items = symbols.enumerated().map { index, symbol in
            let selected = symbol == "ellipsis" ? symbol : symbol + ".fill"
            let item = UITabBarItem(title: nil, image: UIImage(systemName: symbol),
                                    selectedImage: UIImage(systemName: selected))
            item.tag = index
            item.accessibilityLabel = Screen.tab(index).name
            item.accessibilityIdentifier = "tab\(index)"
            return item
        }
        bar.delegate = context.coordinator
        return bar
    }

    func updateUIView(_ bar: UITabBar, context: Context) {
        context.coordinator.select = select
        bar.tintColor = UIColor(tint)
        // Preserve UIKit's in-progress highlight when SwiftUI refreshes.
        if bar.selectedItem?.tag != selection {
            bar.selectedItem = bar.items?.first { $0.tag == selection }
        }
    }

    final class Coordinator: NSObject, UITabBarDelegate {
        var select: (Int) -> Void
        init(select: @escaping (Int) -> Void) { self.select = select }

        func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
            select(item.tag)
        }
    }
}

struct Welcome: View {
    @Environment(Store.self) var store
    @Environment(\.accessibilityReduceMotion) var calm
    @State private var entered = false
    private static let googleIcon: UIImage? = {
        guard let url = Bundle.main.url(forResource: "GoogleSignIn_GoogleSignIn", withExtension: "bundle"),
              let bundle = Bundle(url: url) else { return nil }
        return UIImage(named: "google", in: bundle, compatibleWith: nil)
    }()
    var body: some View {
        GeometryReader { g in
            ScrollView {
                VStack(spacing:0) {
                    Spacer(minLength:12)
                    ZStack {
                        Circle().stroke(rule, lineWidth: 0.5)
                        Circle().inset(by: 11).stroke(rule, lineWidth: 0.5)
                        BadgeArtwork(badge:.current,side:g.size.height < 700 ? 84 : 114)
                        Circle().fill(accent).frame(width: 10, height: 10)
                            .frame(maxHeight: .infinity,alignment: .top).offset(y: -5).rotationEffect(.degrees(42))
                    }
                    .frame(width: g.size.height < 700 ? 156 : 208, height: g.size.height < 700 ? 156 : 208)
                    .scaleEffect(entered ? 1 : 0.86).opacity(entered ? 1 : 0).padding(.bottom, 26)
                    Text("FinBuddy").font(.system(size: 47, weight: .bold)).tracking(-1.5)
                    Text("Know what’s left after bills.\nPlan for what’s next.")
                        .font(.title3).multilineTextAlignment(.center).lineSpacing(2)
                        .foregroundStyle(subtle).padding(.top, 9)
                    Spacer(minLength:36)
                    Button {
                        Task { await store.signIn() }
                    } label: {
                        HStack(spacing: 12) {
                            if store.busy { ProgressView() }
                            else if let icon = Self.googleIcon {
                                Image(uiImage: icon).renderingMode(.original).resizable().scaledToFit()
                                    .frame(width: 22, height: 22).accessibilityHidden(true)
                            }
                            Text("Continue with Google").font(.headline)
                        }
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(panel, in: Capsule())
                        .overlay { Capsule().stroke(rule, lineWidth: 0.6) }
                        .contentShape(Capsule())
                    }.controlID("googleSignIn")
                    Text("Sync your finances across devices.").font(.footnote).foregroundStyle(subtle).padding(.top,8)
                    Button { Task { await store.enter(.device) } } label: {
                        Label("Use Private Mode", systemImage:"lock.fill")
                            .font(.headline).frame(maxWidth:.infinity,minHeight:52)
                            .glassEffect(.regular.interactive())
                    }.padding(.top,18).controlID("local")
                    Text("No account needed. Your records stay on this iPhone.")
                        .font(.footnote).foregroundStyle(subtle).multilineTextAlignment(.center).padding(.top,8)
                    Button("Explore the sample household") { Task { await store.enter(.sample) } }
                        .font(.body.weight(.semibold)).foregroundStyle(accent).padding(.vertical,17).controlID("sample")
                    Text("Usage reports and masked replay are on by default in all modes. Manage them in Settings.")
                        .font(.caption).foregroundStyle(subtle).multilineTextAlignment(.center)
                }.buttonStyle(.plain).disabled(store.busy).padding(.horizontal,24).padding(.bottom,16)
                    .frame(maxWidth:.infinity,minHeight:g.size.height)
            }
        }.foregroundStyle(ink).background(paper.ignoresSafeArea()).onAppear { withAnimation(calm ? nil : .spring(duration:0.8,bounce:0.15)) { entered = true } }
    }
}

// A separate scene window covers presented sheets as well as the navigation stack.
@MainActor private final class PreviewShield {
    private var cover: UIWindow?
    func show() {
        guard cover == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where:{ $0.activationState != .unattached }) else { return }
        let window = UIWindow(windowScene:scene)
        window.windowLevel = .alert + 1
        window.isUserInteractionEnabled = false
        window.rootViewController = UIHostingController(rootView:paper.ignoresSafeArea().overlay { BadgeArtwork(badge:.current,side:80) })
        window.isHidden = false
        cover = window
    }
    func hide() {
        cover?.isHidden = true
        cover = nil
    }
}
