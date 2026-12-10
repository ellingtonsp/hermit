import Contacts
import MapKit
import SwiftUI

/// How each kind of Tidings card looks: its name, glyph and colour. The colours are darkened in light mode so
/// the kind's name reads on white.
enum TidingKind {
    static func name(_ kind: String) -> String {
        switch kind {
        case "trip": "Trip"
        case "followup": "Follow-up"
        case "headsup": "Heads-up"
        case "link": "Reading"
        default: "To-do"
        }
    }

    /// A to-do is a check, and a trip a compass, since most trips are outings, not flights.
    static func symbol(_ kind: String) -> String {
        switch kind {
        case "trip": "safari"
        case "followup": "arrow.uturn.left.circle"
        case "headsup": "exclamationmark.circle"
        case "link": "book"
        default: "checkmark.circle"
        }
    }

    static func tint(_ kind: String) -> Color {
        switch kind {
        case "trip": Color.tiding(0x6AAEFF, 0x0A62CC)
        case "followup": Color.tiding(0xFFA552, 0xB2510B)
        case "headsup": Color.tiding(0xFFD24D, 0x946200)
        case "link": Color.tiding(0xC3A6FF, 0x6D3BD8)
        default: Color.tiding(0x5EDDB4, 0x0B7A5C)
        }
    }

    /// The order kinds are offered in the feed's chips.
    static let order = ["action", "followup", "headsup", "trip", "link"]
}

extension Color {
    /// A colour for dark mode and one for light.
    static func tiding(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// The small picture on a card. Every shape is read aloud as one sentence.
struct TidingVisualView: View {
    let visual: TidingVisual
    let place: String?
    let tint: Color
    /// A contact photo for a person in a people shape, when the card's photo is of them.
    var face: UIImage?
    /// Whether the phone may make map pictures (Background photos → Maps). A place shape without one still
    /// shows its travel time.
    var maps = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            shape
            if let note = visual.note, !note.isEmpty {
                Text(note).font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    @ViewBuilder private var shape: some View {
        switch visual.type {
        case "timeline": timeline
        case "date": dateTile
        case "change": change
        case "choice": choice
        case "queue": queue
        case "place": placeView
        case "people": peopleView
        default: EmptyView()
        }
    }

    // MARK: Timeline

    private var timeline: some View {
        let blocks = (visual.blocks ?? []).compactMap { block -> (String, Int, Int)? in
            guard let start = TidingVisual.minutes(block.start), let end = TidingVisual.minutes(block.end), end > start else { return nil }
            return (block.label, start, end)
        }
        let first = blocks.first
        let low = ((blocks.map(\.1).min() ?? 0) / 60) * 60
        let high = (((blocks.map(\.2).max() ?? 60) + 59) / 60) * 60
        let span = CGFloat(max(high - low, 60))
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let day = visual.day, !day.isEmpty {
                    Text(day).font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                if let caption = timelineCaption(blocks) {
                    Text(caption).font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(tint)
                }
            }
            GeometryReader { geometry in
                let width = geometry.size.width
                let x = { (minute: Int) in CGFloat(minute - low) / span * width }
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                        ZStack(alignment: .leading) {
                            if index == 0 {
                                RoundedRectangle(cornerRadius: 6).fill(tint.opacity(0.22))
                                    .frame(width: max(x(block.2) - x(block.1), 4)).offset(x: x(block.1))
                            } else if let first {
                                // Inside what's already set it's plain; the part outside is striped. The outline goes
                                // on last, so nothing covers it.
                                let inStart = max(block.1, first.1), inEnd = min(block.2, first.2)
                                Stripes(color: tint.opacity(0.35))
                                    .background(Theme.background)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .frame(width: max(x(block.2) - x(block.1), 4)).offset(x: x(block.1))
                                if inEnd > inStart {
                                    UnevenRoundedRectangle(cornerRadii: .init(topLeading: inStart == block.1 ? 6 : 0,
                                                                              bottomLeading: inStart == block.1 ? 6 : 0,
                                                                              bottomTrailing: inEnd == block.2 ? 6 : 0,
                                                                              topTrailing: inEnd == block.2 ? 6 : 0))
                                        .fill(Theme.background).overlay(tint.opacity(0.12).clipShape(Rectangle()))
                                        .frame(width: x(inEnd) - x(inStart)).offset(x: x(inStart))
                                }
                                RoundedRectangle(cornerRadius: 6).stroke(tint, lineWidth: 1.2)
                                    .frame(width: max(x(block.2) - x(block.1), 4)).offset(x: x(block.1))
                            }
                            Text(block.0).font(.system(size: scaled(11), weight: .semibold)).foregroundStyle(Theme.primary)
                                .lineLimit(1).padding(.horizontal, 6)
                                .frame(width: max(x(block.2) - x(block.1), 60), alignment: .leading)
                                .offset(x: min(x(block.1), width - 60))
                        }
                        .frame(height: 24)
                    }
                    HStack(spacing: 0) {
                        ForEach(Array(stride(from: low, through: high, by: 60)), id: \.self) { hour in
                            Text(Self.hour(hour)).font(.system(size: scaled(10))).foregroundStyle(Theme.tertiary)
                                .frame(maxWidth: .infinity, alignment: hour == low ? .leading : hour == high ? .trailing : .center)
                        }
                    }
                }
            }
            .frame(height: CGFloat(blocks.count) * 29 + 14)
        }
        .padding(12)
        .panel()
    }

    private func timelineCaption(_ blocks: [(String, Int, Int)]) -> String? {
        guard let first = blocks.first, blocks.count > 1 else { return nil }
        let past = (blocks.dropFirst().map(\.2).max() ?? 0) - first.2
        if past > 0 { return "Runs \(Self.duration(past)) past" }
        let overlap = blocks.dropFirst().map { min($0.2, first.2) - max($0.1, first.1) }.max() ?? 0
        return overlap > 0 ? "Overlaps \(Self.duration(overlap))" : nil
    }

    static func duration(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    static func hour(_ minutes: Int) -> String {
        let date = Calendar.current.date(bySettingHour: (minutes / 60) % 24, minute: 0, second: 0, of: .now) ?? .now
        return date.formatted(.dateTime.hour())
    }

    // MARK: Date

    private var dateTile: some View {
        let day = visual.date.flatMap(TidingVisual.day) ?? .now
        return HStack(alignment: .center, spacing: 12) {
            VStack(spacing: 0) {
                Text(day.formatted(.dateTime.month(.abbreviated)).uppercased())
                    .font(.system(size: scaled(11), weight: .bold)).foregroundStyle(tint)
                Text(day.formatted(.dateTime.day())).font(.system(size: scaled(24), weight: .semibold)).monospacedDigit()
            }
            .frame(width: 54, height: 56)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.hairline))
            VStack(alignment: .leading, spacing: 3) {
                if let label = visual.label, !label.isEmpty {
                    Text(label).font(.system(size: scaled(14), weight: .semibold)).lineLimit(2)
                }
                Text([Self.countdown(to: day), visual.time, visual.end.flatMap(TidingVisual.day).map { "until " + $0.formatted(.dateTime.month(.abbreviated).day()) }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: scaled(12), weight: .medium)).foregroundStyle(Theme.secondary)
                if let days = visual.days, !days.isEmpty { week(days) }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .panel()
    }

    private func week(_ days: [String]) -> some View {
        let names = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
        return HStack(spacing: 4) {
            ForEach(names, id: \.self) { name in
                let on = days.contains(name)
                Text(String(name.prefix(1)).uppercased())
                    .font(.system(size: scaled(10), weight: .bold))
                    .foregroundStyle(on ? Theme.pillText : Theme.tertiary)
                    .frame(width: 18, height: 18)
                    .background(on ? tint : Theme.fill, in: Circle())
            }
        }
        .padding(.top, 2)
    }

    static func countdown(to day: Date, from now: Date = .now) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: day)).day ?? 0
        switch days {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        case let n where n > 1: return n < 14 ? "In \(n) days" : day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        default: return "\(-days) days ago"
        }
    }

    // MARK: Change

    private var toneColor: Color {
        switch visual.tone {
        case "better": Color.tiding(0x5EDDB4, 0x0B7A5C)
        case "worse": Color.tiding(0xFFA552, 0xB2510B)
        default: tint
        }
    }

    private var change: some View {
        let before = visual.from ?? "", after = visual.to ?? ""
        let version = before.contains(".") && after.contains(".")
        let number = { (text: String) -> Double? in
            Double(text.split(whereSeparator: { "–-".contains($0) }).last.map(String.init) ?? "")
        }
        return VStack(alignment: .leading, spacing: 8) {
            if let label = visual.label, !label.isEmpty {
                Text(label).font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(before + (visual.unit ?? "")).foregroundStyle(Theme.secondary)
                Image(systemName: "arrow.right").font(.system(size: scaled(13), weight: .bold)).foregroundStyle(Theme.tertiary)
                Text(after + (visual.unit ?? "")).foregroundStyle(toneColor).fontWeight(.semibold)
            }
            .font(version ? .system(size: scaled(17), design: .monospaced) : .system(size: scaled(20)))
            .monospacedDigit()
            if let scale = visual.scale, scale > 0, let a = number(before), let b = number(after) {
                VStack(spacing: 4) {
                    meter(a / scale, Theme.tertiary)
                    meter(b / scale, toneColor)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }

    private func meter(_ fraction: Double, _ color: Color) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.fill)
                Capsule().fill(color).frame(width: max(6, geometry.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 6)
    }

    // MARK: Choice

    private var choice: some View {
        HStack(spacing: 8) {
            ForEach(Array((visual.options ?? []).prefix(3).enumerated()), id: \.offset) { _, option in
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.label).font(.system(size: scaled(12), weight: .medium)).foregroundStyle(Theme.secondary)
                    if let value = option.value, !value.isEmpty {
                        Text(value).font(.system(size: scaled(16), weight: .semibold)).monospacedDigit()
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .panel(12)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(tint.opacity(0.35)))
            }
        }
    }

    // MARK: Queue

    private var queue: some View {
        VStack(spacing: 0) {
            ForEach(Array((visual.items ?? []).prefix(4).enumerated()), id: \.offset) { index, item in
                if index > 0 { Divider().overlay(Theme.hairline) }
                HStack(spacing: 10) {
                    Circle().fill(stateColor(item.state)).frame(width: 8, height: 8)
                    Text(item.label).font(.system(size: scaled(14))).lineLimit(1)
                    Spacer(minLength: 6)
                    if let age = item.age, !age.isEmpty {
                        Text(age).font(.system(size: scaled(11), weight: .semibold)).monospacedDigit()
                            .foregroundStyle(item.state == "late" ? stateColor("late") : Theme.secondary)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background((item.state == "late" ? stateColor("late") : Theme.secondary).opacity(0.14), in: Capsule())
                    }
                }
                .padding(.vertical, 8)
            }
        }
        .padding(.horizontal, 12)
        .panel()
    }

    /// "Late" is the only warm colour.
    private func stateColor(_ state: String?) -> Color {
        switch state {
        case "late": Color.tiding(0xFFA552, 0xB2510B)
        case "risky": Color.tiding(0xFFD24D, 0x946200)
        case "done": Color.tiding(0x5EDDB4, 0x0B7A5C)
        default: Theme.tertiary
        }
    }

    // MARK: Place

    private var placeView: some View {
        ZStack(alignment: .bottomLeading) {
            if maps, let place {
                MapPicture(place: place, satellite: false)
                    .frame(height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.fill).frame(height: 44)
            }
            HStack(spacing: 6) {
                Image(systemName: travelSymbol).font(.system(size: scaled(12), weight: .semibold))
                Text(travelText).font(.system(size: scaled(12), weight: .semibold)).lineLimit(1)
            }
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(.regularMaterial, in: Capsule())
            .padding(8)
        }
    }

    private var travelSymbol: String {
        switch visual.by {
        case "walk": "figure.walk"
        case "transit": "tram.fill"
        case "car": "car.fill"
        default: "mappin"
        }
    }

    private var travelText: String {
        let way = ["walk": "walk", "transit": "by transit", "car": "drive"][visual.by ?? ""]
        if let minutes = visual.minutes { return way.map { "\(minutes) min \($0)" } ?? "\(minutes) min away" }
        return place ?? "Place"
    }

    // MARK: People

    private var peopleView: some View {
        HStack(spacing: 10) {
            HStack(spacing: -8) {
                ForEach(Array((visual.people ?? []).prefix(3).enumerated()), id: \.offset) { index, person in
                    Group {
                        if index == 0, let face {
                            Image(uiImage: face).resizable().scaledToFill()
                        } else {
                            Text(Self.initials(person.name)).font(.system(size: scaled(14), weight: .semibold))
                                .foregroundStyle(tint)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(tint.opacity(0.16))
                        }
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Theme.background, lineWidth: 2))
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text((visual.people ?? []).map(\.name).joined(separator: ", "))
                    .font(.system(size: scaled(14), weight: .semibold)).lineLimit(1)
                let notes = (visual.people ?? []).compactMap(\.note)
                let when = visual.date.flatMap(TidingVisual.day).map { Self.countdown(to: $0) }
                let line = ([notes.first, when].compactMap { $0 }).joined(separator: " · ")
                if !line.isEmpty {
                    Text(line).font(.system(size: scaled(12))).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .panel()
    }

    static func initials(_ name: String) -> String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    // MARK: VoiceOver

    private var spoken: String {
        switch visual.type {
        case "timeline":
            let blocks = (visual.blocks ?? []).map { "\($0.label) \($0.start) to \($0.end)" }.joined(separator: ", ")
            return [visual.day, blocks].compactMap { $0 }.joined(separator: ": ")
        case "date":
            let day = visual.date.flatMap(TidingVisual.day)
            return [visual.label, day.map { Self.countdown(to: $0) }, visual.time].compactMap { $0 }.joined(separator: ", ")
        case "change":
            return "\(visual.label ?? "") from \(visual.from ?? "") to \(visual.to ?? "")\(visual.unit ?? "")"
        case "choice":
            return "Options: " + (visual.options ?? []).map { [$0.label, $0.value].compactMap { $0 }.joined(separator: " ") }.joined(separator: ", or ")
        case "queue":
            return (visual.items ?? []).map { [$0.label, $0.age].compactMap { $0 }.joined(separator: ", ") }.joined(separator: "; ")
        case "place": return travelText
        default:
            return (visual.people ?? []).map { [$0.name, $0.note].compactMap { $0 }.joined(separator: ", ") }.joined(separator: "; ")
        }
    }
}

private extension View {
    /// A shape's panel: solid underneath, so it reads the same over a photo as on the plain card.
    func panel(_ radius: CGFloat = 14) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.background)
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.fill))
        }
    }
}

/// Diagonal stripes, for the part of a time that runs outside what's already set.
private struct Stripes: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            var path = Path()
            var x: CGFloat = -size.height
            while x < size.width {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += 6
            }
            context.stroke(path, with: .color(color), lineWidth: 1.5)
        }
    }
}

/// A still map of a named place, made on the device. Nothing goes through the Mac.
struct MapPicture: View {
    let place: String
    let satellite: Bool
    @State private var image: UIImage?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Theme.fill
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                        .transition(.opacity)
                }
            }
            .task(id: "\(place) \(scheme) \(Int(geometry.size.width))") {
                let made = await TidingPhotos.shared.map(of: place, size: geometry.size, satellite: satellite, dark: scheme == .dark)
                withAnimation(.easeOut(duration: 0.3)) { image = made }
            }
        }
    }
}

/// Photos for Tidings cards, kept for the session so scrolling never fetches twice.
@MainActor
final class TidingPhotos {
    static let shared = TidingPhotos()
    private var kept: [String: UIImage] = [:]
    private var places: [String: CLLocationCoordinate2D] = [:]
    private var missing: Set<String> = []

    /// The Mac's copy of a link or Google contact photo.
    func mac(_ name: String, api: HermesAPI?) async -> UIImage? {
        let key = "mac " + name
        if let image = kept[key] { return image }
        guard !missing.contains(key), let api, let data = try? await api.tidingImage(name), let image = UIImage(data: data) else {
            missing.insert(key)
            return nil
        }
        kept[key] = image
        return image
    }

    /// The person's photo in this device's Contacts. Asks for access once, the first time one is wanted.
    func contact(_ name: String) async -> UIImage? {
        let key = "contact " + name.lowercased()
        if let image = kept[key] { return image }
        guard !missing.contains(key) else { return nil }
        let store = CNContactStore()
        if CNContactStore.authorizationStatus(for: .contacts) == .notDetermined {
            _ = try? await store.requestAccess(for: .contacts)
        }
        let status = CNContactStore.authorizationStatus(for: .contacts)
        guard status == .authorized || status.rawValue == 4 /* limited */ else {
            missing.insert(key)
            return nil
        }
        let found = await Task.detached { () -> Data? in
            let keys = [CNContactImageDataKey, CNContactThumbnailImageDataKey, CNContactGivenNameKey, CNContactFamilyNameKey] as [CNKeyDescriptor]
            let matches = (try? store.unifiedContacts(matching: CNContact.predicateForContacts(matchingName: name), keysToFetch: keys)) ?? []
            return matches.lazy.compactMap { $0.imageData ?? $0.thumbnailImageData }.first
        }.value
        guard let found, let image = UIImage(data: found) else {
            missing.insert(key)
            return nil
        }
        kept[key] = image
        return image
    }

    /// Street level where Apple has it, else from above.
    func lookAround(at place: String, size: CGSize) async -> UIImage? {
        let key = "around \(place) \(Int(size.width))"
        if let image = kept[key] { return image }
        guard !missing.contains(key), let point = await coordinate(of: place) else { return nil }
        let request = MKLookAroundSceneRequest(coordinate: point)
        if let scene = try? await request.scene {
            let options = MKLookAroundSnapshotter.Options()
            options.size = size
            if let snapshot = try? await MKLookAroundSnapshotter(scene: scene, options: options).snapshot {
                kept[key] = snapshot.image
                return snapshot.image
            }
        }
        let image = await map(of: place, size: size, satellite: true, dark: false)
        if image == nil { missing.insert(key) }
        return image
    }

    func map(of place: String, size: CGSize, satellite: Bool, dark: Bool) async -> UIImage? {
        guard size.width > 10, size.height > 10 else { return nil }
        let key = "map \(place) \(Int(size.width))x\(Int(size.height)) \(satellite) \(dark)"
        if let image = kept[key] { return image }
        guard !missing.contains(key), let point = await coordinate(of: place) else { return nil }
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: point, latitudinalMeters: satellite ? 400 : 1200, longitudinalMeters: satellite ? 400 : 1200)
        options.size = size
        options.preferredConfiguration = satellite ? MKImageryMapConfiguration() : MKStandardMapConfiguration(emphasisStyle: .muted)
        options.traitCollection = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else {
            missing.insert(key)
            return nil
        }
        // A pin where the place is, drawn into the picture.
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            snapshot.image.draw(at: .zero)
            if !satellite {
                let spot = snapshot.point(for: point)
                UIColor.systemRed.setFill()
                UIBezierPath(ovalIn: CGRect(x: spot.x - 6, y: spot.y - 6, width: 12, height: 12)).fill()
                UIColor.white.setStroke()
                let ring = UIBezierPath(ovalIn: CGRect(x: spot.x - 6, y: spot.y - 6, width: 12, height: 12))
                ring.lineWidth = 2
                ring.stroke()
            }
        }
        kept[key] = image
        return image
    }

    private func coordinate(of place: String) async -> CLLocationCoordinate2D? {
        if let point = places[place] { return point }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = place
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return nil }
        let point = item.placemark.coordinate
        places[place] = point
        return point
    }
}

/// The faded photo behind the top of a card. Decoration: VoiceOver skips it.
struct TidingBackdrop: View {
    let image: TidingImage
    let place: String?
    let api: HermesAPI?
    /// The switches, so a source turned off on the phone is never drawn.
    let allowed: (String) -> Bool
    /// Hands a person's photo to the card, for its people shape.
    var found: (UIImage) -> Void = { _ in }
    @State private var photo: UIImage?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                        .blur(radius: 1.5)
                        .opacity(scheme == .dark ? 0.5 : 0.6)
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.35),
                                                     .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                        .transition(.opacity)
                }
            }
            .task(id: "\(image.src ?? "") \(image.from ?? "") \(Int(geometry.size.width))") {
                let made = await load(size: geometry.size)
                withAnimation(.easeOut(duration: 0.4)) { photo = made }
                if let made, image.of == "person" { found(made) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func load(size: CGSize) async -> UIImage? {
        switch image.from {
        case "link" where allowed("photoLinks"), "google-contact" where allowed("photoGoogle"):
            if let src = image.src { return await TidingPhotos.shared.mac(src, api: api) }
            return nil
        case "maps" where allowed("photoMaps"):
            guard let place else { return nil }
            return await TidingPhotos.shared.lookAround(at: place, size: size)
        case "contact" where allowed("photoContacts"):
            guard let person = image.person else { return nil }
            return await TidingPhotos.shared.contact(person)
        default:
            return nil
        }
    }
}
