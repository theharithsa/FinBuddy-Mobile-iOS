import SwiftUI

enum AppBadge: String, CaseIterable, Identifiable {
    case ruby = "Ruby"
    case midnight = "Midnight"
    case classic = "Classic"
    var id: Self { self }
    var alternate: String? { self == .ruby ? nil : rawValue }

    @MainActor static var current: Self { IconSelection.shared.selected }
}

@MainActor @Observable private final class IconSelection {
    static let shared = IconSelection()
    // SpringBoard can keep Launch Services busy until the icon alert is dismissed.
    // A scene transition (including the privacy shield) must never query it mid-change.
    let supported = UIApplication.shared.supportsAlternateIcons
    private(set) var selected = AppBadge(rawValue:UIApplication.shared.alternateIconName ?? "") ?? .ruby

    func use(_ badge: AppBadge) async throws {
        try await UIApplication.shared.setAlternateIconName(badge.alternate)
        selected = badge
    }
}

struct BadgeArtwork: View {
    let badge: AppBadge
    let side: CGFloat
    var body: some View {
        let shape = RoundedRectangle(cornerRadius:side * 0.225, style:.continuous)
        Image("Badge" + badge.rawValue)
            .resizable().scaledToFill()
            .frame(width:side,height:side).clipShape(shape)
            .overlay { shape.stroke(.black.opacity(0.09),lineWidth:0.5) }
            .shadow(color:.black.opacity(0.11),radius:side*0.075,y:side*0.04)
            .accessibilityHidden(true)
    }
}

struct BadgeChoice: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var type
    private var selected: AppBadge { IconSelection.shared.selected }
    @State private var pending: AppBadge?
    @State private var failed = false

    var body: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment:.leading,spacing:16))
            : AnyLayout(HStackLayout(alignment:.top,spacing:8))
        layout {
            ForEach(AppBadge.allCases) { badge in
                let current = selected == badge
                Button {
                    guard !current, pending == nil else { return }
                    pending = badge
                    Task {
                        defer { pending = nil }
                        do {
                            try await Monitoring.measure(.changeIcon) {
                                try await IconSelection.shared.use(badge)
                            }
                        } catch { failed = true }
                    }
                } label: {
                    let label = type.isAccessibilitySize
                        ? AnyLayout(HStackLayout(spacing:14)) : AnyLayout(VStackLayout(spacing:9))
                    label {
                        BadgeArtwork(badge:badge,side:60)
                            .padding(4)
                            .overlay { RoundedRectangle(cornerRadius:18).stroke(current ? accent : .clear,lineWidth:2) }
                        Text(badge.rawValue).font(.subheadline.weight(current ? .semibold : .regular))
                            .foregroundStyle(current ? accent : ink).minimumScaleFactor(0.75)
                        if pending == badge { ProgressView() }
                        else {
                            Image(systemName:current ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(current ? accent : rule)
                        }
                    }
                    .frame(maxWidth:.infinity,alignment:type.isAccessibilitySize ? .leading : .center)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(badge.rawValue)
                    .accessibilityAddTraits(current ? .isSelected : [])
                    .controlID("badge"+badge.rawValue)
            }
        }
        .padding(.vertical,8)
        .disabled(pending != nil || !IconSelection.shared.supported)
        .animation(reduce ? nil : .snappy(duration:0.26),value:selected)
        .alert("Couldn’t change the app icon",isPresented:$failed) { Button("OK",role:.cancel) {} }
    }
}

// The launch screen and the first rendered frame share the system background.
// Keep account data off this surface, including while restoring a shared profile.
struct LaunchView: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var appeared = false
    @State private var showMessage = false
    let message: String

    var body: some View {
        VStack(spacing:20) {
            ZStack {
                Circle().stroke(rule.opacity(0.46),lineWidth:1)
                Circle().inset(by:10).stroke(rule.opacity(0.3),lineWidth:1)
                if !reduce {
                    Circle().trim(from:0.02,to:0.25)
                        .stroke(AngularGradient(colors:[.clear,accent],center:.center,startAngle:.zero,endAngle:.degrees(90)),
                                style:StrokeStyle(lineWidth:2.5,lineCap:.round))
                        .overlay(alignment:.bottom) { Circle().fill(accent).frame(width:8,height:8).offset(y:4) }
                        .rotationEffect(.degrees(appeared ? 345 : -15))
                        .animation(.linear(duration:1.65).repeatForever(autoreverses:false),value:appeared)
                }
                BadgeArtwork(badge:.current,side:96)
                    .scaleEffect(appeared || reduce ? 1 : 0.98)
                    .animation(reduce ? nil : .spring(duration:0.54,bounce:0.20),value:appeared)
            }.frame(width:166,height:166)
            Text("FinBuddy").font(.system(size:38,weight:.bold)).tracking(-1.25)
                .opacity(appeared || reduce ? 1 : 0)
                .offset(y:appeared || reduce ? 0 : 8)
                .animation(reduce ? nil : .easeOut(duration:0.35).delay(0.08),value:appeared)
            HStack(spacing:10) {
                if reduce { ProgressView() }
                Text(message).font(.callout).foregroundStyle(subtle)
            }
            .multilineTextAlignment(.center).opacity(showMessage ? 1 : 0)
        }
        .padding(.horizontal,24)
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(paper.ignoresSafeArea())
        .accessibilityElement(children:.ignore).accessibilityLabel("FinBuddy, "+message)
        .controlID("launch")
        .task {
            appeared = true
            try? await Task.sleep(for:.milliseconds(650))
            guard !Task.isCancelled else { return }
            withAnimation(reduce ? nil : .easeIn(duration:0.22)) { showMessage = true }
        }
    }
}
