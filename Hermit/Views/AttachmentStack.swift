import SwiftUI
import UIKit

/// Keeps fetched photos in memory, so swiping a stack doesn't refetch them.
@MainActor
enum PhotoCache {
    static var images = PhotoShelf()
}

/// Photos by path, holding the most recently used up to a limit. A photo being sent is kept past it, under
/// `local:`, since the phone's copy is the only one until the upload has a path of its own.
struct PhotoShelf {
    /// Bytes once drawn: about a dozen full-size photos.
    var limit = 150_000_000
    /// Uploads that failed never get a path, so only this many of the newest are kept past the limit.
    var sending = 40
    private var photos: [String: UIImage] = [:]
    /// Least recently used first.
    private var order: [String] = []

    init(limit: Int = 150_000_000, sending: Int = 40) {
        self.limit = limit
        self.sending = sending
    }

    var count: Int { photos.count }

    subscript(path: String) -> UIImage? {
        mutating get {
            guard let photo = photos[path] else { return nil }
            order.removeAll { $0 == path }
            order.append(path)
            return photo
        }
        set {
            order.removeAll { $0 == path }
            photos[path] = newValue
            if newValue != nil { order.append(path) }
            trim()
        }
    }

    mutating func removeAll() {
        photos = [:]
        order = []
    }

    private static func cost(_ photo: UIImage) -> Int {
        Int(photo.size.width * photo.scale * photo.size.height * photo.scale) * 4
    }

    private mutating func trim() {
        var total = photos.values.reduce(0) { $0 + Self.cost($1) }
        guard total > limit else { return }
        // Once it's uploaded, the same picture is here under its path too, and the local one can go.
        let uploaded = Set(photos.filter { !$0.key.hasPrefix("local:") }.map { ObjectIdentifier($0.value) })
        let waiting = order.filter { path in
            path.hasPrefix("local:") && photos[path].map { !uploaded.contains(ObjectIdentifier($0)) } == true
        }
        var kept = Set(waiting.suffix(sending))
        // The one just put in stays, however large.
        if let newest = order.last { kept.insert(newest) }
        for path in order where total > limit && !kept.contains(path) {
            total -= photos[path].map(Self.cost) ?? 0
            photos[path] = nil
        }
        order.removeAll { photos[$0] == nil }
    }
}

/// Sent files. One photo shows plainly, several stack up and swipe, and other files are chips.
struct AttachmentStack: View {
    let files: [SentFile]
    let bot: Bot
    @Environment(AppStore.self) private var store
    @State private var photos: [(file: SentFile, image: UIImage)] = []
    @State private var front = 0
    @State private var drag: CGFloat = 0
    /// Where the stack is drawn in the window, for the viewer's picture to open out of and close back into.
    @State private var place: CGRect = .zero
    /// The front photo is out of the stack and in the viewer.
    @State private var lifted = false

    private var accent: BotAccent { AvatarStore.shared.accent(for: bot) }
    private var others: [SentFile] { files.filter { file in !photos.contains { $0.file == file } } }

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if !photos.isEmpty { stack }
            ForEach(others, id: \.self) { chip($0) }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .task { await load() }
    }

    /// The same viewer a bot's pictures open in. Closing on another photo brings that one to the front of
    /// the stack first, so it has somewhere to go back to.
    private func view() {
        let shown = photos, tile = place.insetBy(dx: 9, dy: 9)
        FilePresenter.view(shown.map { ViewedPicture.photo($0.image, name: $0.file.name) }, start: front) { index in
            guard shown.indices.contains(index), tile.width > 0 else { return nil }
            if front != index, index < photos.count { front = index }
            return MediaViewerController.Origin(frame: tile, image: shown[index].image, radius: 22, fills: true) { lifted = $0 }
        }
    }

    private var stack: some View {
        ZStack {
            ForEach(Array(photos.indices.reversed()), id: \.self) { index in
                let depth = (index - front + photos.count) % photos.count
                if depth < 3 {
                    Image(uiImage: photos[index].image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 210, height: 210)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.hairline))
                        .opacity(lifted && depth == 0 ? 0 : 1)
                        .rotationEffect(.degrees(depth == 0 ? Double(drag) / 22 : Double(depth) * (index.isMultiple(of: 2) ? 3.5 : -3.5)))
                        .offset(x: depth == 0 ? drag : CGFloat(depth) * -7, y: CGFloat(depth) * 5)
                        .scaleEffect(1 - CGFloat(depth) * 0.04)
                        .zIndex(Double(3 - depth))
                }
            }
        }
        .frame(width: 228, height: 228)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place = $0 }
        .overlay(alignment: .bottomTrailing) {
            if photos.count > 1 {
                Text("\(front + 1)/\(photos.count)")
                    .font(.system(size: scaled(12), weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(.black.opacity(0.5), in: Capsule())
                    .padding(14)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            view()
        }
        .gesture(photos.count > 1 ? swipe : nil)
        .accessibilityLabel("\(photos.count) photos")
        .accessibilityAddTraits(.isButton)
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { drag = $0.translation.width }
            .onEnded { value in
                let flung = abs(value.translation.width) > 60
                withAnimation(.spring(duration: 0.32, bounce: 0.25)) {
                    if flung { front = (front + 1) % photos.count }
                    drag = 0
                }
                if flung { Haptics.step() }
            }
    }

    private func chip(_ file: SentFile) -> some View {
        HStack(spacing: 8) {
            Image(systemName: file.isImage ? "photo" : "doc")
            Text(file.name).lineLimit(1)
        }
        .font(.system(size: scaled(15)))
        .foregroundStyle(accent.ink)
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(accent.fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func load() async {
        // Cached photos show at once, so a stack never collapses and reappears when the chat reloads.
        photos = files.compactMap { file in PhotoCache.images[file.path].map { (file, $0) } }
        guard photos.count < files.filter(\.isImage).count else { return }
        var loaded: [(file: SentFile, image: UIImage)] = []
        for file in files where file.isImage {
            if let cached = PhotoCache.images[file.path] {
                loaded.append((file, cached))
            } else if let data = try? await store.api(for: bot.profile)?.file(at: file.path), let image = UIImage(data: data) {
                PhotoCache.images[file.path] = image
                loaded.append((file, image))
            }
        }
        photos = loaded
    }
}
