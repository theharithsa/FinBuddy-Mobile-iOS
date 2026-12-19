import SwiftUI

// The template vectors share the paths in Android's drawable/category_*.xml.
// Keep the stored web identifiers separate from the images used for presentation.
struct CategoryMark: Equatable {
    let icon: String
    let tone: Int

    static let builtins: [String: CategoryMark] = [
        "food & dining": .init(icon:"dining", tone:0xA5461F),
        "transportation": .init(icon:"transport", tone:0x305FA6),
        "shopping": .init(icon:"shopping", tone:0x11755B),
        "entertainment": .init(icon:"entertainment", tone:0x973562),
        "bills & utilities": .init(icon:"utilities", tone:0x825100),
        "healthcare": .init(icon:"health", tone:0xA53751),
        "education": .init(icon:"education", tone:0x5744AF),
        "travel": .init(icon:"travel", tone:0x12658A),
        "other": other
    ]
    static let other = CategoryMark(icon:"note", tone:0x4C5969)
    static let choices = ["dining","transport","shopping","entertainment","utilities","health",
                          "education","travel","groceries","note","home","money","calendar","book",
                          "receipt","water","flame","phone","wifi","tv","music","fitness","shield",
                          "fuel","bike","card","tools","milk","person","family","heart","child","star"]
    static let colors = ["#6245C6","#11755B","#305FA6","#A5461F","#825100","#973562"]
    private static let symbols = [
        "home":"house", "money":"wallet.bifold", "calendar":"calendar", "book":"book",
        "receipt":"receipt", "water":"drop", "flame":"flame", "phone":"iphone", "wifi":"wifi",
        "tv":"tv", "music":"music.note", "fitness":"dumbbell", "shield":"shield", "fuel":"fuelpump",
        "bike":"bicycle", "card":"creditcard", "tools":"wrench.and.screwdriver", "milk":"waterbottle",
        "person":"person", "family":"person.2", "heart":"heart", "child":"figure.child", "star":"star"
    ]
    private static let legacy = [
        "🍽":"dining","🚗":"transport","🛍":"shopping","🎬":"entertainment","⚡":"utilities",
        "🏥":"health","📚":"education","✈":"travel","📝":"note","🏠":"home","💰":"money",
        "⭐":"star","🛒":"groceries","📱":"phone","💳":"card","🧾":"receipt","💧":"water",
        "🔥":"flame","📺":"tv","🎵":"music","🛡":"shield","⛽":"fuel","🏍":"bike",
        "👤":"person","👥":"family","👫":"family","👶":"child","💑":"heart"
    ]

    static func custom(_ icon: String, _ color: String) -> Self {
        let key = legacy[icon.replacingOccurrences(of:"\u{FE0F}", with:"")] ?? icon.lowercased()
        let rgb = color.hasPrefix("#") && color.count == 7 && color.dropFirst().allSatisfy(\.isHexDigit)
            ? Int(color.dropFirst(), radix:16) : nil
        return Self(icon:choices.contains(key) ? key : "note", tone:rgb ?? 0x6245C6)
    }

    // Replay masking wraps the rendered image in a SwiftUI view.
    @ViewBuilder var image: some View {
        if let symbol = Self.symbols[icon] {
            Image(systemName:symbol).resizable().scaledToFit()
        } else {
            Image(icon == "note" ? "CategoryOther" : "Category" + icon.capitalized)
                .resizable().scaledToFit()
        }
    }

    var luminance: Double {
        func linear(_ channel: Int) -> Double {
            let value = Double(channel & 255) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(tone >> 16) + 0.7152 * linear(tone >> 8) + 0.0722 * linear(tone)
    }

    var color: Color { adaptiveColor(tone, tone) }
}

extension Ledger {
    func categoryMark(_ name: String) -> CategoryMark {
        let key = name.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        if let mark = CategoryMark.builtins[key] { return mark }
        if let item = rows.first(where: {
            $0.kind == .category && $0.name.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() == key
        }) { return .custom(item.icon, item.color) }
        switch key {
        case "health & medical": return CategoryMark.builtins["healthcare"] ?? .other
        case "housing": return .init(icon:"home", tone:0x5744AF)
        case "groceries": return .init(icon:"groceries", tone:0x11755B)
        default: return .other
        }
    }

    func categoryMark(for record: Record) -> CategoryMark? {
        switch record.kind {
        case .category: return .custom(record.icon, record.color)
        case .expense, .budget, .template: return categoryMark(record.category)
        default: return nil
        }
    }
}

struct CategoryBadge: View {
    let mark: CategoryMark
    var size: CGFloat = 47
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let dark = scheme == .dark
        let color = mark.color
        let bright = mark.luminance > 0.26
        let legible = bright ? color.mix(with:.black, by:0.42) : color
        let foreground = dark ? legible.mix(with:.white, by:0.65) : legible
        mark.image
            .frame(width:size * 0.62, height:size * 0.62)
            .foregroundStyle(contrast == .increased ? ink : foreground)
            .frame(width:size, height:size)
            .background(color.mix(with:dark ? .black : .white, by:dark ? 0.68 : 0.87),
                        in:.rect(cornerRadius:size / 3))
            .accessibilityHidden(true)
    }
}

struct CategoryPicker: View {
    @Environment(Store.self) private var store
    @Binding var selection: String
    let emptyTitle: String

    var body: some View {
        Picker("Category", selection:$selection) {
            Text(emptyTitle).tag("")
            ForEach(store.book.categories, id:\.self) { name in
                Label { Text(name) } icon: { store.book.categoryMark(name).image.frame(width:24, height:24) }
                    .tag(name)
            }
        }
    }
}

struct CategoryStylePicker: View {
    @Binding var record: Record

    var body: some View {
        let current = CategoryMark.custom(record.icon, record.color)
        NavigationLink {
            List {
                Section("Color") {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:44))]) {
                        ForEach(CategoryMark.colors, id:\.self) { hex in
                            Button {
                                record.color = hex
                                Monitoring.tap("Choose category color")
                            } label: {
                                Circle().fill(CategoryMark.custom("note", hex).color)
                                    .frame(width:32, height:32)
                                    .overlay {
                                        if hex.lowercased() == record.color.lowercased() {
                                            Image(systemName:"checkmark").foregroundStyle(.white)
                                        }
                                    }.frame(width:44, height:44)
                            }.buttonStyle(.plain)
                                .accessibilityLabel(colorNames[hex] ?? hex)
                                .accessibilityAddTraits(hex.lowercased() == record.color.lowercased() ? .isSelected : [])
                        }
                    }
                }
                Section("Icon") {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:52))], spacing:12) {
                        ForEach(CategoryMark.choices, id:\.self) { key in
                            Button {
                                record.icon = key
                                Monitoring.tap("Choose category icon")
                            } label: {
                                CategoryBadge(mark:.custom(key, record.color), size:46)
                                    .overlay {
                                        if key == current.icon {
                                            RoundedRectangle(cornerRadius:16).strokeBorder(ink,lineWidth:2)
                                        }
                                    }
                            }.buttonStyle(.plain)
                                .accessibilityLabel(key == "note" ? "Other" : key.capitalized)
                                .accessibilityAddTraits(key == current.icon ? .isSelected : [])
                        }
                    }.padding(.vertical,4)
                }
            }.navigationTitle("Category style").navigationBarTitleDisplayMode(.inline)
        } label: {
            HStack {
                Text("Icon and color")
                Spacer()
                CategoryBadge(mark:current,size:36)
            }
        }
    }

    private let colorNames = ["#6245C6":"Purple", "#11755B":"Green", "#305FA6":"Blue",
                              "#A5461F":"Orange", "#825100":"Gold", "#973562":"Pink"]
}
