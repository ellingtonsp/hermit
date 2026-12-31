import SwiftUI

/// A card's native building blocks, drawn in the app's own style so a card a bot or its owner designed still
/// looks like it belongs. A block this version doesn't know is skipped.
struct CardBlocksView: View {
    let blocks: [CardBlock]
    /// What the user has entered in the card's inputs, by id.
    var inputs: Binding<[String: CardValue]>? = nil
    var locked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                if block.type == "input", let inputs, let id = block.id {
                    CardInputView(block: block, value: Binding(get: { inputs.wrappedValue[id] ?? CardInputView.start(block) },
                                                                set: { inputs.wrappedValue[id] = $0 }))
                        .disabled(locked)
                } else {
                    CardBlockView(block: block)
                }
            }
        }
    }

    /// Every input's starting value, so a button sees one even if it was never touched.
    static func defaults(_ blocks: [CardBlock]?) -> [String: CardValue] {
        var values: [String: CardValue] = [:]
        for block in blocks ?? [] where block.type == "input" {
            if let id = block.id { values[id] = CardInputView.start(block) }
        }
        return values
    }
}

/// One field the user fills in on a card: text, a switch, a choice, a date or a number.
struct CardInputView: View {
    let block: CardBlock
    @Binding var value: CardValue

    static func start(_ block: CardBlock) -> CardValue {
        switch block.kind {
        case "toggle": .bool(block.valueBool ?? false)
        case "number": .number(block.value ?? 0)
        case "choice": .string(block.valueText ?? block.options?.first ?? "")
        case "date": .string(block.valueText ?? Self.day.string(from: .now))
        default: .string(block.valueText ?? "")
        }
    }

    private static let day: DateFormatter = {
        let format = DateFormatter()
        format.calendar = Calendar(identifier: .iso8601)
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return format
    }()

    private var text: Binding<String> {
        Binding(get: { if case .string(let v) = value { v } else { "" } }, set: { value = .string($0) })
    }

    var body: some View {
        let label = block.label ?? ""
        switch block.kind {
        case "toggle":
            Toggle(isOn: Binding(get: { if case .bool(let v) = value { v } else { false } }, set: { value = .bool($0) })) {
                Text(label).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            }
                .font(.system(size: scaled(15)))
        case "choice":
            VStack(alignment: .leading, spacing: 6) {
                if !label.isEmpty { Text(label).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary) }
                Picker(label, selection: text) {
                    ForEach(block.options ?? [], id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        case "date":
            DatePicker(label, selection: Binding(get: { Self.day.date(from: text.wrappedValue) ?? .now },
                                                 set: { text.wrappedValue = Self.day.string(from: $0) }),
                       displayedComponents: .date)
                .font(.system(size: scaled(15)))
        case "number":
            HStack {
                Text(label).font(.system(size: scaled(15)))
                Spacer()
                TextField(block.placeholder ?? "0", value: Binding(get: { if case .number(let v) = value { v } else { 0 } },
                                                                   set: { value = .number($0) }), format: .number)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 120)
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                if !label.isEmpty { Text(label).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary) }
                TextField(block.placeholder ?? "", text: text, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.system(size: scaled(16)))
                    .padding(10)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }
}

enum CardTint {
    static func color(_ name: String?) -> Color? {
        switch name {
        case "green": .green
        case "red": .red
        case "orange": .orange
        case "yellow": .yellow
        case "blue": .blue
        case "purple": .purple
        case "gray": .gray
        case "teal": .teal
        case "pink": .pink
        case "indigo": .indigo
        default: nil
        }
    }
}

/// Two to four headline numbers side by side. Every tile is as tall as the tallest, and the values share a line
/// even when one label takes two.
struct MetricTiles: View {
    let items: [CardBlock.Item]
    /// How tall each label is by itself, so a shorter one can keep the tallest one's room below it.
    @State private var labelHeights: [Int: CGFloat] = [:]

    private var labelHeight: CGFloat? { items.indices.compactMap { labelHeights[$0] }.max() }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                VStack(alignment: .leading, spacing: 3) {
                    // Two lines, so "Due this week" fits beside two other tiles instead of trailing off.
                    Text(item.label ?? "").font(.system(size: scaled(12))).foregroundStyle(Theme.secondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { labelHeights[index] = $0 }
                        .frame(minHeight: labelHeight, alignment: .topLeading)
                    Text(item.value ?? "").font(.system(size: scaled(22), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    if let delta = item.delta {
                        Label(delta, systemImage: item.trend == "up" ? "arrow.up.right" : item.trend == "down" ? "arrow.down.right" : "arrow.right")
                            .font(.system(size: scaled(12), weight: .medium))
                            // Up is good by default; a tint says otherwise, for spend, burn or errors.
                            .foregroundStyle(CardTint.color(item.tint) ?? (item.trend == "up" ? Color.green : item.trend == "down" ? Color.red : Theme.secondary))
                            .labelStyle(.titleAndIcon)
                    }
                }
                .padding(12)
                // Before the background, so it fills the row's height too.
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
        // The tallest tile sets the height. Without this the tiles would take all the room they're offered.
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct CardBlockView: View {
    let block: CardBlock
    @Environment(\.cardTint) private var cardTint

    var body: some View {
        if let look = block.look, CardDrawingView.looks.contains(look) {
            CardDrawingView(block: block, look: look)
        } else {
            plain
        }
    }

    @ViewBuilder private var plain: some View {
        switch block.type {
        case "text": text
        case "fields": fields
        case "chips": chips
        case "metrics": MetricTiles(items: block.items ?? [])
        case "progress": progress
        case "list": list
        case "table": table
        case "sparkline": sparkline
        case "image": image
        case "divider": Rectangle().fill(Theme.hairline).frame(height: 1)
        default: EmptyView()
        }
    }

    @ViewBuilder private var text: some View {
        if let value = block.text {
            switch block.style {
            case "headline": Text(value).font(.system(size: scaled(16), weight: .semibold))
            case "caption": Text(value).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
            default: MarkdownText(text: value)
            }
        }
    }

    private var fields: some View {
        VStack(spacing: 0) {
            ForEach(Array((block.items ?? []).enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(item.label ?? "").foregroundStyle(Theme.tertiary).frame(width: 84, alignment: .leading)
                    Text(item.value ?? "").frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }
                .font(.system(size: scaled(15)))
                .padding(.vertical, 8)
                if index < (block.items?.count ?? 0) - 1 { Rectangle().fill(Theme.hairline).frame(height: 1) }
            }
        }
    }

    private var chips: some View {
        WrapLayout(spacing: 6) {
            ForEach(Array((block.items ?? []).enumerated()), id: \.offset) { _, item in
                let tint = CardTint.color(item.tint)
                Text(item.text ?? "")
                    .font(.system(size: scaled(13), weight: .medium))
                    .foregroundStyle(tint ?? Theme.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background((tint ?? Theme.secondary).opacity(0.14), in: Capsule())
            }
        }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let label = block.label { Text(label).font(.system(size: scaled(15))) }
                Spacer()
                Text(block.detail ?? "\(Int(((block.value ?? 0) * 100).rounded()))%")
                    .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
            }
            ProgressView(value: block.value ?? 0).tint(CardTint.color(block.tint) ?? cardTint ?? Theme.primary)
        }
        .accessibilityElement(children: .combine)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array((block.items ?? []).enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 10) {
                    if let done = item.done {
                        Image(systemName: done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(done ? (CardTint.color(item.tint) ?? .green) : Theme.tertiary)
                    } else if let bot = item.bot {
                        CardBotFace(profile: bot, symbol: item.symbol, tint: CardTint.color(item.tint), size: 28)
                    } else if let symbol = CardLook.symbol(item.symbol) {
                        Image(systemName: symbol).foregroundStyle(CardTint.color(item.tint) ?? Theme.secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title ?? "")
                            .strikethrough(item.done == true, color: Theme.tertiary)
                            .foregroundStyle(item.done == true ? Theme.secondary : Theme.primary)
                        if let detail = item.detail {
                            Text(detail).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    if let trailing = item.trailing {
                        Text(trailing).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                    }
                }
                .font(.system(size: scaled(15)))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var table: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    ForEach(Array((block.columns ?? []).enumerated()), id: \.offset) { _, column in
                        Text(column).font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.secondary)
                    }
                }
                Rectangle().fill(Theme.hairline).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                ForEach(Array((block.rows ?? []).enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(cell).font(.system(size: scaled(14))).lineLimit(2)
                        }
                    }
                }
            }
        }
    }

    private var sparkline: some View {
        let values = block.values ?? []
        let tint = CardTint.color(block.tint) ?? cardTint ?? Theme.primary
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let label = block.label { Text(label).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary) }
                Spacer()
                if let last = values.last {
                    Text(String(format: "%g", last)).font(.system(size: scaled(13), weight: .semibold))
                }
            }
            Sparkline(values: values).stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .frame(height: 44)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(block.label ?? "Trend"), latest \(values.last.map { String(format: "%g", $0) } ?? "none")")
    }

    @ViewBuilder private var image: some View {
        if let url = block.url.flatMap(URL.init(string:)), url.scheme == "https" {
            CardPicture(url: url, alt: block.alt)
        } else if let bot = block.bot {
            CardBotFace(profile: bot, tint: CardTint.color(block.tint), size: 120)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(block.alt ?? CardBotFace.name(bot))
        }
    }
}

/// A picture on a card from the web, held for a tap when its address looks like it carries something.
private struct CardPicture: View {
    let url: URL
    let alt: String?

    var body: some View {
        CardWebPicture(url: url) {
            if PictureGate.holds(url) {
                Button { PictureGate.allow(url) } label: {
                    Text("Tap to load picture from \(PictureGate.site(url))")
                        .font(.system(size: scaled(14)))
                        .foregroundStyle(Theme.secondary)
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .background(Theme.fill)
                }
                .buttonStyle(.plain)
            } else {
                Theme.fill.frame(height: 120)
            }
        } picture: { image in
            Image(uiImage: image).resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: 240)
                .accessibilityLabel(alt ?? "Image")
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A bot's face on a card, from the same signed-in cache its chat uses, so nothing new is fetched. A bot the
/// Mac doesn't know, or one whose face hasn't loaded, shows the item's symbol, or else its initials.
struct CardBotFace: View {
    enum Look: Equatable {
        case face(photo: Bool)
        case symbol(String)
        case initials(String)
    }

    let profile: String
    var symbol: String?
    /// A ring around the face, in the item's tint.
    var tint: Color?
    let size: CGFloat
    @State private var avatars = AvatarStore.shared

    nonisolated static func look(hasFace: Bool, isPhoto: Bool, symbol: String?, name: String) -> Look {
        if hasFace { return .face(photo: isPhoto) }
        if let symbol, !symbol.isEmpty { return .symbol(symbol) }
        return .initials(initials(name))
    }

    /// "Chief of Staff" is CS, "nobody" is N.
    nonisolated static func initials(_ name: String) -> String {
        let words = name.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" })
            .filter { !["of", "and", "the"].contains($0.lowercased()) }
        let letters = words.prefix(2).compactMap(\.first).map { String($0).uppercased() }.joined()
        return letters.isEmpty ? "?" : letters
    }

    @MainActor static func name(_ profile: String) -> String {
        AppStore.shared.displayName(handle: profile)
    }

    var body: some View {
        let image = avatars.image(for: profile)
        Group {
            switch Self.look(hasFace: image != nil, isPhoto: avatars.isPhoto(profile), symbol: symbol, name: Self.name(profile)) {
            case .face(let photo):
                if let image {
                    if photo {
                        Image(uiImage: image).resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle())
                    } else {
                        Image(uiImage: image).resizable().scaledToFit().frame(width: size * 0.78, height: size * 0.78)
                            .frame(width: size, height: size)
                            .background(Theme.fill, in: Circle())
                    }
                }
            case .symbol(let symbol):
                Image(systemName: symbol)
                    .font(.system(size: size * 0.62))
                    .foregroundStyle(tint ?? Theme.secondary)
                    .frame(width: size, height: size)
            case .initials(let letters):
                Text(letters)
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: size, height: size)
                    .background(Theme.fill, in: Circle())
            }
        }
        .overlay {
            // The symbol already wears the tint, so only a face or initials get the ring.
            if let tint, image != nil || symbol == nil {
                Circle().strokeBorder(tint, lineWidth: max(1.5, size / 16))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A line through the values, scaled to fill its frame.
private struct Sparkline: Shape {
    let values: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1, let low = values.min(), let high = values.max() else { return path }
        let span = high - low == 0 ? 1 : high - low
        for (index, value) in values.enumerated() {
            let point = CGPoint(x: rect.minX + rect.width * CGFloat(index) / CGFloat(values.count - 1),
                                y: rect.maxY - rect.height * CGFloat((value - low) / span))
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}
