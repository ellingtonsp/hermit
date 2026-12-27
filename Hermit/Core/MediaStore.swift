import CryptoKit
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// A picture in a message, and whose message it is. A name like `out/chart.png` only means something in
/// one bot's folder, so the same words in another bot's chat are another picture.
struct MediaRef: Hashable, Sendable {
    let item: MessageMedia.Item
    /// The bot's profile, or nothing where a screen doesn't know its bot.
    let owner: String

    var id: String {
        switch item.source {
        case .remote: item.key
        case .path: owner + "|" + item.key
        }
    }
}

/// How big each picture is, so a message's height is known before its pictures are fetched. Kept on disk:
/// a picture seen once is laid out at its real shape the first time, on every later open. Safe from any
/// thread, because messages are measured away from the main one.
final class MediaSizes: @unchecked Sendable {
    static let shared = MediaSizes(file: MediaStore.folder.appending(path: "sizes.json"))
    /// Posted on the main thread, with the picture's id as `object`, when a shape is learned or changes.
    static let changed = Notification.Name("hermit.mediaSizeChanged")

    private struct Entry: Codable {
        var w: Double
        var h: Double
        /// When the Mac last refused it, for a picture that can't be shown.
        var refused: Double?
        var at: Double
    }

    private let lock = NSLock()
    private var known: [String: Entry]
    private let file: URL?
    private var saving = false
    private static let most = 4000

    init(file: URL?) {
        self.file = file
        known = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    func state(_ id: String) -> MediaLayout.State {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = known[id] else {
            // Only a picture never fetched: the site of one seen before already has its address.
            if id.hasPrefix("https://"), let url = URL(string: id), PictureGate.holds(url) { return .held }
            return .unknown
        }
        return entry.refused != nil ? .unavailable : .sized(CGSize(width: entry.w, height: entry.h))
    }

    /// True for a little while after the Mac refused a picture, so scrolling past it doesn't ask again.
    func wasJustRefused(_ id: String, within seconds: Double = 600) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return known[id]?.refused.map { Date.now.timeIntervalSince1970 - $0 < seconds } ?? false
    }

    func set(_ id: String, pixels: CGSize) {
        change(id, to: Entry(w: pixels.width, h: pixels.height, refused: nil, at: Date.now.timeIntervalSince1970))
    }

    func setUnavailable(_ id: String) {
        let now = Date.now.timeIntervalSince1970
        change(id, to: Entry(w: 0, h: 0, refused: now, at: now))
    }

    private func change(_ id: String, to entry: Entry) {
        lock.lock()
        let old = known[id]
        known[id] = entry
        let same = old.map { $0.w == entry.w && $0.h == entry.h && ($0.refused == nil) == (entry.refused == nil) } ?? false
        lock.unlock()
        save()
        guard !same else { return }
        DispatchQueue.main.async { NotificationCenter.default.post(name: Self.changed, object: id) }
    }

    func clear() {
        lock.lock()
        known = [:]
        lock.unlock()
        save()
    }

    func forget(_ id: String) {
        lock.lock()
        known[id] = nil
        lock.unlock()
        save()
    }

    /// A moment after the last change, since pictures tend to arrive in a run.
    private func save() {
        guard file != nil else { return }
        lock.lock()
        let already = saving
        saving = true
        lock.unlock()
        guard !already else { return }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) { [self] in write() }
    }

    func write() {
        guard let file else { return }
        lock.lock()
        saving = false
        if known.count > Self.most {
            for key in known.sorted(by: { $0.value.at < $1.value.at }).prefix(known.count - Self.most * 3 / 4).map(\.key) { known[key] = nil }
        }
        let data = try? JSONEncoder().encode(known)
        lock.unlock()
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data?.write(to: file, options: .atomic)
    }
}

/// Fetches the pictures bots send and keeps them small. A local path comes through the bridge's `/files`,
/// the same call a file link makes, and an `https` address is loaded directly. A picture is only ever decoded
/// to about the size it's drawn at, away from the main thread: a screenshot at full size is tens of megabytes.
final class MediaStore: @unchecked Sendable {
    static let shared = MediaStore()

    /// A picture ready to draw.
    final class Picture: @unchecked Sendable {
        /// Downsampled. Carries its frames when it's a GIF that plays.
        let image: UIImage
        /// The size of the original, which is what the layout goes by.
        let pixels: CGSize
        /// A GIF too big to play here, showing its first frame. It plays in the viewer.
        let isStillOfGIF: Bool
        let cost: Int

        init(image: UIImage, pixels: CGSize, isStillOfGIF: Bool, cost: Int) {
            self.image = image
            self.pixels = pixels
            self.isStillOfGIF = isStillOfGIF
            self.cost = cost
        }
    }

    enum Failure: Error {
        /// The Mac or the site said no, or it isn't a picture. Asking again soon won't help.
        case refused
        /// Offline, a restart, a timeout: worth another try the next time it's on screen.
        case transient
    }

    struct GIFLimits: Sendable {
        var bytes = 8 * 1024 * 1024
        var frames = 150
        var decoded = 48 * 1024 * 1024
    }

    static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "chat-media")
    /// The most the Mac hands over, and so the most taken from anywhere.
    static let largest = 25 * 1024 * 1024
    /// The longest side a picture is decoded to. Set by the transcript for the column it draws.
    nonisolated(unsafe) static var maxPixel: CGFloat = 1024
    private static let diskLimit = 150 * 1024 * 1024
    /// A file this small is kept as it came. Anything bigger is kept as the smaller picture drawn from it.
    private static let keptWhole = 600 * 1024

    private let memory = NSCache<NSString, Picture>()
    private let folder: URL?
    private let sizes: MediaSizes
    private let fetch: @Sendable (MediaRef) async throws -> Data
    private let loader = Loader()

    init(folder: URL? = MediaStore.folder, sizes: MediaSizes = .shared,
         fetch: @escaping @Sendable (MediaRef) async throws -> Data = MediaStore.fetchLive) {
        self.folder = folder
        self.sizes = sizes
        self.fetch = fetch
        memory.totalCostLimit = 48 * 1024 * 1024
        if folder != nil { DispatchQueue.global(qos: .utility).async { [self] in trim() } }
    }

    /// What's already in memory, for a cell that's being filled right now.
    func cached(_ ref: MediaRef) -> Picture? { memory.object(forKey: ref.id as NSString) }

    /// The picture, from memory, the disk or its source, or nil if it can't be had. Many callers asking for
    /// the same one share a single fetch, and three run at once at most.
    func picture(for ref: MediaRef) async -> Picture? {
        if let known = cached(ref) { return known }
        return await loader.task(ref.id) { [self] in await load(ref) }.value
    }

    /// Starts fetching pictures whose shape isn't known yet, so their rows settle before they're scrolled to.
    func prepare(_ refs: [MediaRef]) {
        for ref in refs where cached(ref) == nil && sizes.state(ref.id) == .unknown {
            Task.detached(priority: .utility) { [self] in _ = await picture(for: ref) }
        }
    }

    /// Waits a moment for pictures never seen before, so a reply that has just arrived is drawn once, at
    /// its real size. Never longer than `limit`: a slow picture gets a guessed shape and settles later.
    func settle(_ refs: [MediaRef], within limit: Duration, clock: some Clock<Duration> = ContinuousClock()) async {
        let unseen = refs.filter { cached($0) == nil && sizes.state($0.id) == .unknown }
        guard !unseen.isEmpty else { return }
        prepare(unseen)
        let end = clock.now.advanced(by: limit)
        while clock.now < end, unseen.contains(where: { sizes.state($0.id) == .unknown }) {
            try? await clock.sleep(for: .milliseconds(15))
        }
    }

    /// A picture as it came, for the viewer: big enough to zoom into, and the file itself to share.
    struct Original: Sendable {
        let picture: Picture
        let data: Data
    }

    /// The most pixels the viewer decodes a picture to, about 64 MB of bitmap. A long screenshot is kept
    /// whole so its text can be read; only something far bigger is made smaller.
    static let viewerPixels: CGFloat = 16_000_000

    static func viewerSide(for pixels: CGSize, budget: CGFloat = viewerPixels) -> CGFloat {
        let longest = max(pixels.width, pixels.height), area = pixels.width * pixels.height
        return area <= budget ? longest : (longest * (budget / area).squareRoot()).rounded(.down)
    }

    /// Fetched again each time and kept by nobody but the viewer, so the chat's own pictures stay small.
    func original(for ref: MediaRef) async -> Original? {
        guard sizes.state(ref.id) != .held, let data = try? await fetch(ref), data.count <= Self.largest else { return nil }
        return await Task.detached(priority: .userInitiated) {
            guard let size = Self.pixelSize(of: data) else { return nil }
            let limits = GIFLimits(bytes: Self.largest, frames: 400, decoded: 96 * 1024 * 1024)
            return Self.decode(data, maxPixel: Self.viewerSide(for: size), limits: limits).map { Original(picture: $0, data: data) }
        }.value
    }

    static func pixelSize(of data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat, width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }

    func clear() {
        memory.removeAllObjects()
        sizes.clear()
        UserDefaults.standard.removeObject(forKey: PictureGate.key)
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    private func load(_ ref: MediaRef) async -> Picture? {
        if let known = cached(ref) { return known }
        let file = folder?.appending(path: Self.fileName(ref.id))
        if let file, let data = try? Data(contentsOf: file), let picture = Self.decode(data, shrunkFrom: sizes.state(ref.id)) {
            return keep(picture, for: ref)
        }
        guard !sizes.wasJustRefused(ref.id), sizes.state(ref.id) != .held else { return nil }
        do {
            let data = try await fetch(ref)
            guard data.count <= Self.largest, let picture = Self.decode(data) else { throw Failure.refused }
            if let file, let copy = Self.diskCopy(of: picture, from: data) {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? copy.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
            return keep(picture, for: ref)
        } catch Failure.refused {
            sizes.setUnavailable(ref.id)
            return nil
        } catch {
            return nil
        }
    }

    private func keep(_ picture: Picture, for ref: MediaRef) -> Picture {
        memory.setObject(picture, forKey: ref.id as NSString, cost: picture.cost)
        sizes.set(ref.id, pixels: picture.pixels)
        return picture
    }

    private static func fileName(_ id: String) -> String {
        SHA256.hash(data: Data(id.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// Oldest first, once the folder passes its limit. iOS may also empty Caches whenever it likes.
    private func trim() {
        guard let folder, let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return }
        var entries = files.compactMap { url -> (URL, Int, Date)? in
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = values.fileSize, let date = values.contentModificationDate, url.lastPathComponent != "sizes.json" else { return nil }
            return (url, size, date)
        }
        var total = entries.reduce(0) { $0 + $1.1 }
        guard total > Self.diskLimit else { return }
        entries.sort { $0.2 < $1.2 }
        for (url, size, _) in entries where total > Self.diskLimit * 2 / 3 {
            try? FileManager.default.removeItem(at: url)
            total -= size
        }
    }

    // MARK: Decoding

    /// A picture no bigger than it's drawn. `CGImageSource` makes the small one straight from the file, so
    /// the full-size bitmap never exists. Nil if the data isn't a picture.
    static func decode(_ data: Data, maxPixel: CGFloat = MediaStore.maxPixel, limits: GIFLimits = GIFLimits(),
                       shrunkFrom known: MediaLayout.State = .unknown) -> Picture? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0, let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat, width > 0, height > 0 else { return nil }
        // Orientations five to eight are turned on their side.
        let turned = (properties[kCGImagePropertyOrientation] as? Int).map { $0 >= 5 } ?? false
        var pixels = turned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        // A copy kept on disk is already small. The layout still goes by the original's size.
        if case .sized(let original) = known, original.width >= pixels.width { pixels = original }

        func frame(_ index: Int, longest: CGFloat) -> CGImage? {
            CGImageSourceCreateThumbnailAtIndex(source, index, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: longest,
            ] as CFDictionary)
        }
        func bytes(_ image: CGImage) -> Int { image.bytesPerRow * image.height }

        let isGIF = (CGImageSourceGetType(source) as String?) == UTType.gif.identifier && count > 1
        if isGIF, data.count <= limits.bytes, count <= limits.frames {
            // Smaller frames if that's what it takes to hold them all.
            var longest = min(maxPixel, max(width, height))
            while longest > 160, Int(longest * longest * min(width, height) / max(width, height)) * 4 * count > limits.decoded { longest /= 2 }
            let frames = (0..<count).compactMap { frame($0, longest: longest) }
            let cost = frames.reduce(0) { $0 + bytes($1) }
            if frames.count == count, cost <= limits.decoded {
                let duration = (0..<count).reduce(0.0) { $0 + delay(source, $1) }
                if let image = UIImage.animatedImage(with: frames.map { UIImage(cgImage: $0) }, duration: duration) {
                    return Picture(image: image, pixels: pixels, isStillOfGIF: false, cost: cost)
                }
            }
        }
        guard let still = frame(0, longest: maxPixel) else { return nil }
        return Picture(image: UIImage(cgImage: still), pixels: pixels, isStillOfGIF: isGIF, cost: bytes(still))
    }

    /// How long a GIF's frame stays up. Browsers treat a delay under a fiftieth of a second as a tenth.
    private static func delay(_ source: CGImageSource, _ index: Int) -> Double {
        let gif = (CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any])?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let value = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
        return value < 0.02 ? 0.1 : value
    }

    /// What's written to disk: a small file or a GIF that plays as it came, and anything else as the
    /// smaller picture, since that's all that's ever drawn.
    static func diskCopy(of picture: Picture, from data: Data) -> Data? {
        if picture.image.images != nil || data.count <= keptWhole { return data }
        guard let image = picture.image.cgImage else { return nil }
        let opaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, (opaque ? UTType.jpeg : UTType.png).identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? out as Data : nil
    }

    // MARK: Fetching

    private static let session: URLSession = {
        // No cookies and nothing kept: a picture's host learns the device's address and no more.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration)
    }()

    static func fetchLive(_ ref: MediaRef) async throws -> Data {
        switch ref.item.source {
        case .remote(let url):
            return try await fetchRemote(url)
        case .path(let path):
            // Files from the Mac are an integration, and this is where one is asked for.
            guard Integrations.isOn(Integrations.files) else { throw Failure.refused }
            let api: HermesAPI? = await MainActor.run {
                let store = AppStore.shared
                if !ref.owner.isEmpty { return store.api(for: ref.owner) }
                // With no bot to say whose folder, only a full path can be found, through any paired bot.
                guard FileLinks.isFull(path), let bot = store.bots.first(where: \.usesBotChat) ?? store.bots.first else { return nil }
                return store.api(for: bot.profile)
            }
            guard let api else { throw Failure.transient }
            do {
                return try await api.file(path).data
            } catch let error as APIError where (400..<500).contains(error.status) && error.status != 408 && error.status != 429 {
                throw Failure.refused
            } catch {
                throw Failure.transient
            }
        }
    }

    /// An `https` picture, read up to the limit and no further.
    static func fetchRemote(_ url: URL) async throws -> Data {
        guard url.scheme?.lowercased() == "https" else { throw Failure.refused }
        let bytes: URLSession.AsyncBytes, response: URLResponse
        do {
            (bytes, response) = try await session.bytes(from: url)
        } catch {
            throw Failure.transient
        }
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw Failure.transient }
        guard status == 200 else { throw status >= 500 || status == 429 || status == 408 ? Failure.transient : Failure.refused }
        guard response.expectedContentLength <= Int64(largest) else { throw Failure.refused }
        var data = Data()
        data.reserveCapacity(max(0, Int(response.expectedContentLength)))
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > largest { throw Failure.refused }
            }
        } catch Failure.refused {
            throw Failure.refused
        } catch {
            throw Failure.transient
        }
        return data
    }
}

/// One fetch per picture however many ask, and a few at a time.
private actor Loader {
    private var running: [String: Task<MediaStore.Picture?, Never>] = [:]
    private var active = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private static let atOnce = 3

    func task(_ id: String, make: @escaping @Sendable () async -> MediaStore.Picture?) -> Task<MediaStore.Picture?, Never> {
        if let known = running[id] { return known }
        let task = Task.detached(priority: .userInitiated) { [self] in
            await enter()
            let result = await make()
            await leave(id)
            return result
        }
        running[id] = task
        return task
    }

    private func enter() async {
        if active < Self.atOnce {
            active += 1
        } else {
            await withCheckedContinuation { waiting.append($0) }
        }
    }

    private func leave(_ id: String) {
        running[id] = nil
        if waiting.isEmpty { active -= 1 } else { waiting.removeFirst().resume() }
    }
}
