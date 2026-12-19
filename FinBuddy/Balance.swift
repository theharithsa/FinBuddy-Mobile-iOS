import SwiftUI

// Each mark belongs to one share of the circle. The number at the centre
// carries the same information for VoiceOver and Differentiate Without Color.
struct ShareDial: View {
    let fraction: Double
    let description: String
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var ready = false
    private var progress: Double { min(1, max(0, fraction)) }
    private var percent: String { progress.formatted(.percent.precision(.fractionLength(0))) }

    var body: some View {
        ZStack {
            TickRing(fraction: 1, length: differentiate ? 0.12 : 0.21)
                .stroke(Color(uiColor: .systemGray4), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            TickRing(fraction: ready || reduce ? progress : 0, length: 0.21)
                .stroke(accent, style: StrokeStyle(lineWidth: contrast == .increased ? 3 : 2.4, lineCap: .round))
                .animation(reduce ? nil : .easeOut(duration: 0.48), value: ready)
                .animation(reduce ? nil : .easeInOut(duration: 0.3), value: progress)
            Text(percent).font(.system(size: 19,weight: .semibold)).tracking(-0.6)
                .lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(ink)
                .contentTransition(.numericText())
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(description)
        .accessibilityValue(percent)
        .onAppear { ready = true }
    }
}

private struct TickRing: Shape {
    var fraction: Double
    let length: CGFloat
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let radius = max(0, min(rect.width, rect.height) / 2 - 2)
        let count = 60
        var path = Path()
        for i in 0..<Int((Double(count) * fraction).rounded()) {
            let angle = Double(i) / Double(count) * 2 * .pi
            let x = sin(angle) * radius, y = -cos(angle) * radius
            path.move(to: CGPoint(x: rect.midX + x * (1-length), y: rect.midY + y * (1-length)))
            path.addLine(to: CGPoint(x: rect.midX + x, y: rect.midY + y))
        }
        return path
    }
}

struct BalanceSummary: View {
    let income: Int
    let spent: Int
    let due: Int
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(Store.self) private var store
    @ScaledMetric(relativeTo: .largeTitle) private var valueSize: CGFloat = 49
    private var left: Int { income - spent - due }
    private var empty: Bool { income == 0 && spent == 0 && due == 0 }
    private var stacked: Bool { type >= .xxLarge || max(income, spent, due) >= 10_000_000 }
    private var fraction: Double { income > 0 ? Double(max(0, left)) / Double(income) : 0 }

    var body: some View {
        let hidden = store.hidden
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("Left after bills").font(.body.weight(.medium)).foregroundStyle(subtle)
                Button { store.hidden.toggle() } label: {
                    Image(systemName: hidden ? "eye.slash" : "eye")
                        .font(.system(size: 17, weight: .medium)).foregroundStyle(subtle)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(hidden ? "Show amounts" : "Hide amounts")
                Spacer(minLength:4)
                MonthButton()
            }
            HStack(spacing:12) {
                Text(store.amount(left))
                    .font(.system(size: min(valueSize, 66), weight: .bold))
                    .tracking(-1.9).lineLimit(1).minimumScaleFactor(0.4)
                    .contentTransition(.numericText()).privacySensitive()
                    .animation(reduce ? nil : .easeOut(duration: 0.28), value: left)
                Spacer(minLength: 0)
                if income > 0 && left >= 0 && !hidden && !type.isAccessibilitySize {
                    ShareDial(fraction: fraction, description: "Income left")
                        .frame(width:72,height:72)
                }
            }.padding(.top,-3)
            if empty {
                Text("No income recorded yet").foregroundStyle(subtle).padding(.top, 6)
            } else {
                if !hidden && type.isAccessibilitySize && income > 0 && left >= 0 {
                    Text(fraction.formatted(.percent.precision(.fractionLength(0)))+" of income left")
                        .font(.body).foregroundStyle(subtle)
                }
                if stacked {
                    VStack(spacing: 4) { ForEach(0..<3, id: \.self) { metric($0) } }
                        .padding(.top, 14)
                } else {
                    HStack(spacing: 0) {
                        metric(0)
                        Divider().frame(height: 34).padding(.horizontal, 16)
                        metric(1)
                        Divider().frame(height: 34).padding(.horizontal, 16)
                        metric(2)
                    }.padding(.top, 21)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func metric(_ i: Int) -> some View {
        let label = ["Income", "Spent", "Bills due"][i]
        let total = store.amount([income, spent, due][i])
        let caption = Text(label).font(.subheadline).foregroundStyle(subtle)
        let amount = Text(total).font(.title3.weight(.semibold)).tracking(-0.4)
            .lineLimit(1).minimumScaleFactor(0.65).contentTransition(.numericText()).privacySensitive()
        return Button {
            switch i {
            case 0: store.path.append(.collection(.income))
            case 1: store.toggleTab(1)
            default: store.path.append(.collection(.bill))
            }
        } label: {
            Group {
                if stacked {
                    ViewThatFits(in: .horizontal) {
                        HStack { caption.fixedSize(); Spacer(); amount.fixedSize() }
                        VStack(alignment: .leading, spacing: 2) { caption; amount }
                    }
                } else {
                    VStack(alignment: .leading,spacing: 4) { caption; amount }
                }
            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).controlID("metric\(i)")
    }
}
