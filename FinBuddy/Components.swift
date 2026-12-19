import SwiftUI
import DynatraceSessionReplay

// Use iOS surfaces at their current elevation. The accent is reserved for
// selection, the primary action and the data we want to draw attention to.
let paper = Color(uiColor: .systemBackground)
let panel = Color(uiColor: .secondarySystemBackground)
let ink = Color(uiColor: .label)
let rule = Color(uiColor: .separator)
let subtle = adaptiveColor(0x66666B, 0xABABB2, highContrast: (0x464649, 0xD1D1D6))

func adaptiveColor(_ light: Int, _ dark: Int, highContrast: (Int, Int)? = nil) -> Color {
    Color(uiColor: UIColor { traits in
        let pair = traits.accessibilityContrast == .high ? highContrast ?? (light, dark) : (light, dark)
        let n = traits.userInterfaceStyle == .dark ? pair.1 : pair.0
        return UIColor(red: CGFloat(n >> 16) / 255, green: CGFloat(n >> 8 & 255) / 255,
                       blue: CGFloat(n & 255) / 255, alpha: 1)
    })
}

@MainActor @Observable final class Theme {
    static let current = Theme()
    static let choices = ["Rose", "Graphite", "Lavender", "Ocean", "Forest"]
    var palette = UserDefaults.standard.string(forKey: "palette") ?? "Rose" {
        didSet { UserDefaults.standard.set(palette, forKey: "palette") }
    }

    // Keep UIKit dynamic-color identities stable between SwiftUI updates.
    private static let colors = [
        "Rose": adaptiveColor(0xD91C41, 0xFF5067, highContrast: (0xB00930, 0xFF8291)),
        "Graphite": ink, "Lavender": adaptiveColor(0x6545C4, 0xB9A7FF),
        "Ocean": adaptiveColor(0x0060BA, 0x80BFFF), "Forest": adaptiveColor(0x00694B, 0x79E2BB)
    ]
    private static let fills = [
        "Rose": adaptiveColor(0xD4143B, 0xCF1038, highContrast: (0xAB0A32, 0xAB0A32)),
        "Graphite": adaptiveColor(0x19191B, 0x434347), "Lavender": adaptiveColor(0x6545C4, 0x6545C4),
        "Ocean": adaptiveColor(0x0059BE, 0x0059BE), "Forest": adaptiveColor(0x00694B, 0x00694B)
    ]
    var accent: Color { Self.colors[palette] ?? Self.colors["Rose"]! }
    var button: Color { Self.fills[palette] ?? Self.fills["Rose"]! }

}

@MainActor var accent: Color { Theme.current.accent }

struct Mark: View {
    var side: CGFloat = 36
    private static let image: UIImage = {
        let path = Bundle.main.bundleURL.appendingPathComponent("Buddy.png").path
        return UIImage(contentsOfFile: path) ?? UIImage(systemName: "leaf.fill")!
    }()
    var body: some View {
        Image(uiImage: Self.image).renderingMode(.template).resizable().scaledToFit()
            .frame(width: side, height: side).foregroundStyle(ink).accessibilityHidden(true)
    }
}

struct SectionLabel: View {
    let title: String
    var opensDetail = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(title).font(.title2.bold()).tracking(-0.42)
            if opensDetail {
                Image(systemName: "chevron.forward").font(.body.weight(.bold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel)).accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }.foregroundStyle(ink).accessibilityAddTraits(.isHeader)
    }
}

struct Badge: View {
    let icon: String
    var size: CGFloat = 47
    var body: some View {
        Image(systemName: icon).font(.system(size: size * 0.45, weight: .medium))
            .symbolRenderingMode(.hierarchical).foregroundStyle(ink)
            .frame(width: size,height: size)
            .background(panel, in: .rect(cornerRadius: size * 0.21))
            .accessibilityHidden(true)
    }
}

struct Hairline: View {
    @Environment(\.displayScale) private var scale
    var body: some View {
        Rectangle().fill(rule).frame(height: 1 / scale).accessibilityHidden(true)
    }
}

struct LineItem: View {
    var icon: String
    var title: String
    var detail: String? = nil
    var value: String? = nil
    var arrow = false
    var last = false
    var date: String? = nil
    var plainIcon = false
    var categoryMark: CategoryMark? = nil
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 13) {
                if let date {
                    DateThumbnail(date: date)
                } else if let categoryMark {
                    CategoryBadge(mark:categoryMark)
                } else if plainIcon {
                    Image(systemName: icon).font(.system(size: 21,weight: .regular))
                        .frame(width: 30).foregroundStyle(accent).accessibilityHidden(true)
                } else {
                    Badge(icon: icon)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(plainIcon ? .body : .body.weight(.medium)).foregroundStyle(ink)
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(subtle) }
                    if type >= .xxLarge, let value { price(value) }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if type < .xxLarge, let value { price(value).layoutPriority(1) }
                if arrow {
                    Image(systemName: "chevron.forward").font(.footnote.bold())
                        .foregroundStyle(Color(uiColor: .tertiaryLabel)).accessibilityHidden(true)
                }
            }
            .padding(.vertical, plainIcon ? 12 : 9).frame(minHeight: 48)
            if !last { Hairline().padding(.leading, plainIcon ? 43 : 60) }
        }.contentShape(Rectangle())
    }

    private func price(_ value: String) -> some View {
        Text(value).font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(ink)
            .lineLimit(1).minimumScaleFactor(0.62).contentTransition(.numericText())
    }
}

struct DateThumbnail: View {
    let date: String
    var body: some View {
        VStack(spacing: -1) {
            Text(Day.label(date,"MMM").uppercased()).font(.system(size: 10, weight: .bold))
                .tracking(0.4).foregroundStyle(accent)
            Text(Day.label(date,"d")).font(.system(size: 22,weight: .medium)).foregroundStyle(ink)
        }
        .frame(width: 47, height: 47)
        .background(paper, in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(rule, lineWidth: 0.65) }
        .accessibilityLabel(Day.label(date, "d MMMM yyyy"))
    }
}

struct Primary: View {
    let title: String
    var symbol: String? = nil
    var body: some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol) }
            Text(title)
        }.font(.headline).foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 54)
            .glassEffect(.regular.tint(Theme.current.button).interactive(), in: .capsule)
    }
}

// Keep the native accessibility element as the hit target. Replay masking
// is applied independently to the content and the financial presentation.
extension View {
    func controlID(_ identifier: String) -> some View {
        accessibilityIdentifier(identifier)
    }
}

extension View {
    // The replay boundary must never become a touch or accessibility target.
    func sensitivePresentation() -> some View {
        background {
            DTSwiftUIMaskMarker(kind: .image, color: nil)
                .ignoresSafeArea(.container)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

// The SwiftUI instrumentor skips the implicit text in LabeledContent's
// string initializer. Use real Text views and mask the row as a unit.
struct PrivateSummary: View {
    let title: String
    let value: String

    init(_ title: String, value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        LabeledContent {
            Text(value)
        } label: {
            Text(title)
        }.sensitivePresentation()
    }
}
