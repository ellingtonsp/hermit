import SwiftUI

/// The blocks that are drawings: charts, bars, a donut, rings, a timeline, a heatmap and a callout. Each has a height
/// known before it's drawn, and draws once with plain shapes. Swift Charts lays out axes, scales and hidden
/// accessibility elements for every chart, which a list of messages would pay for on each card.
struct CardDrawingView: View {
    let block: CardBlock
    let look: String
    @Environment(\.cardTint) private var cardTint

    static let looks: Set<String> = ["chart", "bars", "donut", "rings", "timeline", "heatmap", "callout"]

    private var items: [CardBlock.Item] { block.items ?? [] }
    private var tint: Color { CardTint.color(block.tint) ?? cardTint ?? .blue }

    var body: some View {
        switch look {
        case "chart": CardChart(block: block, tint: tint)
        case "bars": titled { bars }
        case "donut": titled { donut }
        case "rings": titled { rings }
        case "timeline": titled { timeline }
        case "heatmap": heatmap
        default: callout
        }
    }

    private func titled(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardBlockHeading(label: block.label, detail: block.detail)
            content()
        }
    }

    // MARK: Amounts

    private var bars: some View {
        let most = max(items.compactMap(\.amount).max() ?? 1, .leastNonzeroMagnitude)
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        if let bot = item.bot { CardBotFace(profile: bot, size: 20) }
                        Text(item.title ?? "").lineLimit(1)
                        Spacer(minLength: 8)
                        Text(item.trailing ?? "").foregroundStyle(Theme.secondary).monospacedDigit().lineLimit(1)
                    }
                    .font(.system(size: scaled(14)))
                    Bar(share: (item.amount ?? 0) / most)
                        .fill(CardTint.color(item.tint) ?? tint)
                        .background(Theme.fill, in: Capsule())
                        .frame(height: 8)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var donut: some View {
        let whole = max(items.compactMap(\.amount).reduce(0, +), .leastNonzeroMagnitude)
        let colors = CardLook.colors(items.count, tints: items.map(\.tint), base: tint)
        return HStack(spacing: 18) {
            Canvas { context, size in
                let line: CGFloat = 15, gap = items.count > 1 ? 0.012 : 0
                var start = 0.0
                for (index, item) in items.enumerated() {
                    let share = (item.amount ?? 0) / whole
                    defer { start += share }
                    guard share > 0 else { continue }
                    // A sliver stays visible instead of vanishing into the gap.
                    let end = max(start + share - gap, start + 0.004)
                    context.stroke(Self.arc(from: start, to: end, in: size, inset: line / 2), with: .color(colors[index]), lineWidth: line)
                }
            }
            .frame(width: 104, height: 104)
            .overlay {
                if let text = block.text {
                    Text(text).font(.system(size: 18, weight: .semibold)).minimumScaleFactor(0.5).lineLimit(1).frame(width: 62)
                }
            }
            .accessibilityHidden(block.text == nil)
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in legend(item, color: colors[index]) }
            }
        }
    }

    private var rings: some View {
        let colors = CardLook.colors(items.count, tints: items.map(\.tint), base: tint)
        return HStack(spacing: 18) {
            Canvas { context, size in
                let line: CGFloat = 11
                for (index, item) in items.enumerated() {
                    let inset = line / 2 + CGFloat(index) * (line + 3)
                    context.stroke(Self.arc(from: 0, to: 1, in: size, inset: inset), with: .color(colors[index].opacity(0.18)), lineWidth: line)
                    let share = min(1, max(0, item.amount ?? 0))
                    if share > 0 {
                        context.stroke(Self.arc(from: 0, to: share, in: size, inset: inset), with: .color(colors[index]),
                                       style: StrokeStyle(lineWidth: line, lineCap: .round))
                    }
                }
            }
            .frame(width: 104, height: 104)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in legend(item, color: colors[index]) }
            }
        }
    }

    private func legend(_ item: CardBlock.Item, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(item.title ?? "").lineLimit(2)
            Spacer(minLength: 6)
            Text(item.trailing ?? "").foregroundStyle(Theme.secondary).monospacedDigit().lineLimit(1)
        }
        .font(.system(size: scaled(14)))
        .accessibilityElement(children: .combine)
    }

    /// Shares of a turn, from the top.
    nonisolated private static func arc(from start: Double, to end: Double, in size: CGSize, inset: CGFloat) -> Path {
        Path {
            $0.addArc(center: CGPoint(x: size.width / 2, y: size.height / 2), radius: max(1, min(size.width, size.height) / 2 - inset),
                      startAngle: .degrees(start * 360 - 90), endAngle: .degrees(end * 360 - 90), clockwise: false)
        }
    }

    private struct Bar: Shape {
        let share: Double
        func path(in rect: CGRect) -> Path {
            guard share > 0 else { return Path() }
            let width = max(rect.height, rect.width * CGFloat(min(1, share)))
            return Path(roundedRect: CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height), cornerRadius: rect.height / 2)
        }
    }

    // MARK: Time

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                let color = CardTint.color(item.tint) ?? (item.done == true ? .green : tint)
                HStack(alignment: .top, spacing: 12) {
                    marker(item, color: color).frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(item.title ?? "").font(.system(size: scaled(15), weight: item.now == true ? .semibold : .regular))
                                .foregroundStyle(item.done == true ? Theme.secondary : Theme.primary)
                            Spacer(minLength: 6)
                            if let time = item.trailing {
                                Text(time).font(.system(size: scaled(13))).monospacedDigit().lineLimit(1)
                                    .foregroundStyle(item.now == true ? color : Theme.secondary)
                            }
                        }
                        if let detail = item.detail {
                            Text(detail).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                        }
                    }
                    .padding(.top, 3)
                    .padding(.bottom, index < items.count - 1 ? 16 : 0)
                }
                // Behind the row, so the line is as long as the row turns out to be.
                .background(alignment: .topLeading) {
                    if index < items.count - 1 {
                        Rectangle().fill(item.done == true ? color.opacity(0.5) : Theme.hairline)
                            .frame(width: 2).padding(.leading, 12).padding(.top, 28).padding(.bottom, 2)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private func marker(_ item: CardBlock.Item, color: Color) -> some View {
        if let bot = item.bot {
            CardBotFace(profile: bot, size: 26)
        } else if let symbol = CardLook.symbol(item.symbol) ?? (item.done == true ? "checkmark" : nil) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(item.now == true ? Color.white : color)
                .frame(width: 26, height: 26)
                .background(item.now == true ? color : color.opacity(0.16), in: Circle())
        } else {
            Circle().fill(item.now == true ? color : .clear)
                .overlay { Circle().strokeBorder(color, lineWidth: 2.5) }
                .frame(width: 13, height: 13)
        }
    }

    private var heatmap: some View {
        let values = block.values ?? []
        let most = max(values.max() ?? 1, .leastNonzeroMagnitude), columns = max(1, (values.count + 6) / 7)
        let color = tint, empty = Theme.fill
        return VStack(alignment: .leading, spacing: 8) {
            CardBlockHeading(label: block.label, detail: block.detail)
            Canvas { context, size in
                let gap: CGFloat = 3
                let side = min(14, (size.height - gap * 6) / 7, (size.width - gap * CGFloat(columns - 1)) / CGFloat(columns))
                // Four strengths and an empty one, a fill each, however many days there are.
                var paths = [Path](repeating: Path(), count: 5)
                for (index, value) in values.enumerated() {
                    let level = value <= 0 ? 0 : min(4, Int((value / most * 4).rounded(.up)))
                    paths[level].addRoundedRect(in: CGRect(x: CGFloat(index / 7) * (side + gap), y: CGFloat(index % 7) * (side + gap),
                                                           width: side, height: side), cornerSize: CGSize(width: 3, height: 3))
                }
                context.fill(paths[0], with: .color(empty))
                for level in 1...4 { context.fill(paths[level], with: .color(color.opacity(0.1 + 0.225 * Double(level)))) }
            }
            // As tall as its squares come out at this width, and never bigger than 14 points each.
            .aspectRatio(CGFloat(columns * 17 - 3) / 116, contentMode: .fit)
            .frame(maxWidth: CGFloat(columns * 17 - 3), maxHeight: 116)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(block.label ?? "Activity"), \(values.filter { $0 > 0 }.count) of \(values.count) days")
    }

    private var callout: some View {
        let color = CardTint.color(block.tint) ?? cardTint ?? .blue
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: CardLook.symbol(block.symbol) ?? "lightbulb.fill")
                .font(.system(size: scaled(15), weight: .semibold)).foregroundStyle(color)
                .padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                if let label = block.label { Text(label).font(.system(size: scaled(15), weight: .semibold)) }
                MarkdownText(text: block.text ?? "")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// What a drawing shows, with its headline figure on the right.
struct CardBlockHeading: View {
    let label: String?
    let detail: String?

    var body: some View {
        if label != nil || detail != nil {
            HStack(alignment: .firstTextBaseline) {
                Text(label ?? "").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                Spacer(minLength: 8)
                if let detail { Text(detail).font(.system(size: scaled(13), weight: .semibold)) }
            }
        }
    }
}

/// Bars, lines or filled lines over time, up to three of them, with a dashed line for a target.
struct CardChart: View {
    let block: CardBlock
    let tint: Color

    /// The lowest and highest the chart covers. Bars and filled lines start from zero, or they'd exaggerate; a line
    /// shows its own range.
    nonisolated static func range(_ series: [[Double]], target: Double?, fromZero: Bool) -> ClosedRange<Double> {
        let all = series.flatMap { $0 } + (target.map { [$0] } ?? [])
        var low = all.min() ?? 0, high = all.max() ?? 1
        if fromZero { low = min(0, low); high = max(0, high) }
        if high - low <= 0 { high = low + max(1, abs(low)) }
        return low...high
    }

    /// Which labels fit under the chart: every one, or evenly spaced ones ending on the last.
    nonisolated static func shownLabels(_ count: Int, most: Int = 7) -> [Int] {
        guard count > most else { return Array(0..<count) }
        let step = (count + most - 1) / most
        return stride(from: count - 1, through: 0, by: -step).reversed()
    }

    /// 1200 is 1.2k, so the top of the scale stays short.
    nonisolated static func short(_ value: Double, unit: String?) -> String {
        let size = abs(value)
        let (scaled, suffix) = size >= 1e9 ? (value / 1e9, "B") : size >= 1e6 ? (value / 1e6, "M") : size >= 1e4 ? (value / 1e3, "k") : (value, "")
        let number = (abs(scaled) >= 100 || scaled == scaled.rounded() ? String(format: "%.0f", scaled) : String(format: "%.1f", scaled)) + suffix
        guard let unit else { return number }
        // Money goes in front, everything else after.
        return ["$", "€", "£", "¥"].contains(unit) ? (value < 0 ? "-" + unit + number.dropFirst() : unit + number) : number + (unit.count > 1 && unit.first?.isLetter == true ? " " : "") + unit
    }

    var body: some View {
        let lines = block.series ?? [CardBlock.Series(values: block.values ?? [])]
        let style = block.style ?? "bar", count = lines.first?.values.count ?? 0
        let range = Self.range(lines.map(\.values), target: block.target, fromZero: style != "line")
        let colors = CardLook.colors(lines.count, tints: lines.map(\.tint), base: tint)
        VStack(alignment: .leading, spacing: 8) {
            CardBlockHeading(label: block.label, detail: block.detail ?? (lines.count > 1 ? nil : lines.first?.values.last.map { Self.short($0, unit: block.unit) }))
            Canvas { context, size in
                Self.draw(lines.map(\.values), style: style, range: range, target: block.target, colors: colors, in: size, context: context)
            }
            .frame(height: 112)
            .overlay(alignment: .topTrailing) {
                if count > 1 { Text(Self.short(range.upperBound, unit: block.unit)).font(.system(size: 10)).foregroundStyle(Theme.tertiary) }
            }
            if let labels = block.labels, labels.count == count { axis(labels, bars: style == "bar") }
            if lines.count > 1 {
                HStack(spacing: 14) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        HStack(spacing: 5) {
                            Circle().fill(colors[index]).frame(width: 7, height: 7)
                            Text(line.name ?? "").font(.system(size: scaled(12))).foregroundStyle(Theme.secondary).lineLimit(1)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(lines))
    }

    private func spoken(_ lines: [CardBlock.Series]) -> String {
        ([block.label ?? "Chart"] + lines.map { line in
            let ends = [line.values.first, line.values.last].compactMap { $0.map { Self.short($0, unit: block.unit) } }
            return (line.name.map { $0 + " " } ?? "") + "from " + ends.joined(separator: " to ")
        }).joined(separator: ", ")
    }

    private func axis(_ labels: [String], bars: Bool) -> some View {
        let shown = Self.shownLabels(labels.count)
        return Canvas { context, size in
            for index in shown {
                let x = Self.x(index, of: labels.count, width: size.width, bars: bars)
                let text = context.resolve(Text(labels[index]).font(.system(size: 10)).foregroundStyle(Theme.secondary))
                let half = text.measure(in: size).width / 2
                context.draw(text, at: CGPoint(x: min(max(x, half), size.width - half), y: size.height / 2))
            }
        }
        .frame(height: 13)
    }

    /// The middle of a bar, or a point on a line that runs from edge to edge.
    nonisolated static func x(_ index: Int, of count: Int, width: CGFloat, bars: Bool) -> CGFloat {
        bars ? width * (CGFloat(index) + 0.5) / CGFloat(max(1, count)) : 3 + (width - 6) * CGFloat(index) / CGFloat(max(1, count - 1))
    }

    nonisolated private static func draw(_ series: [[Double]], style: String, range: ClosedRange<Double>, target: Double?, colors: [Color],
                                         in size: CGSize, context: GraphicsContext) {
        let top: CGFloat = 14, floor = size.height - 1
        let y = { (value: Double) in floor - (floor - top) * CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound)) }
        var grid = Path()
        for line in [top, (top + floor) / 2, floor] { grid.move(to: CGPoint(x: 0, y: line)); grid.addLine(to: CGPoint(x: size.width, y: line)) }
        context.stroke(grid, with: .color(Theme.hairline), lineWidth: 1)
        let zero = y(max(range.lowerBound, min(range.upperBound, 0)))
        for (which, values) in series.enumerated() {
            if style == "bar" {
                let slot = size.width / CGFloat(max(1, values.count)), group = min(slot * 0.7, 34 * CGFloat(series.count))
                let width = max(1, group / CGFloat(series.count) - (series.count > 1 ? 1.5 : 0))
                var path = Path()
                for (index, value) in values.enumerated() {
                    let x = x(index, of: values.count, width: size.width, bars: true) - group / 2 + CGFloat(which) * group / CGFloat(series.count)
                    let end = y(value)
                    // Something too small to see still leaves a mark. Zero leaves none.
                    guard value != 0 else { continue }
                    path.addRoundedRect(in: CGRect(x: x, y: min(end, zero), width: width, height: max(2, abs(end - zero))),
                                        cornerSize: CGSize(width: min(4, width / 2), height: min(4, width / 2)))
                }
                context.fill(path, with: .color(colors[which]))
            } else {
                var path = Path()
                for (index, value) in values.enumerated() {
                    let point = CGPoint(x: x(index, of: values.count, width: size.width, bars: false), y: y(value))
                    if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                if style == "area", let end = path.currentPoint {
                    var under = path
                    under.addLine(to: CGPoint(x: end.x, y: zero)); under.addLine(to: CGPoint(x: 3, y: zero)); under.closeSubpath()
                    context.fill(under, with: .linearGradient(Gradient(colors: [colors[which].opacity(0.35), colors[which].opacity(0.03)]),
                                                              startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: floor)))
                }
                context.stroke(path, with: .color(colors[which]), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                if let end = path.currentPoint {
                    context.fill(Path(ellipseIn: CGRect(x: end.x - 3.5, y: end.y - 3.5, width: 7, height: 7)), with: .color(colors[which]))
                }
            }
        }
        if let target {
            var line = Path()
            line.move(to: CGPoint(x: 0, y: y(target))); line.addLine(to: CGPoint(x: size.width, y: y(target)))
            context.stroke(line, with: .color(Theme.secondary), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
        }
    }
}
