import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Hermit

struct MediaStoreTests {
    private static func bitmap(_ width: Int, _ height: Int, shade: CGFloat = 0.4) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(red: shade, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private static func file(_ frames: [CGImage], as type: UTType) -> Data {
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, frames.count, nil)!
        for frame in frames {
            CGImageDestinationAddImage(destination, frame, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.2]] as CFDictionary)
        }
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    private static let photo = file([bitmap(3000, 2000)], as: .png)
    private static let clip = file((0..<5).map { bitmap(100, 80, shade: CGFloat($0) / 5) }, as: .gif)

    private func ref(_ path: String = "/bot/out/chart.png", owner: String = "family") -> MediaRef {
        MediaRef(item: .init(source: .path(path), alt: ""), owner: owner)
    }

    private func scratch() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "media-tests-\(UUID().uuidString)")
    }

    /// Counts fetches, from any thread.
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func add() { lock.withLock { count += 1 } }
        var value: Int { lock.withLock { count } }
    }

    // MARK: Decoding

    @Test func aBigPictureIsOnlyEverDecodedSmall() throws {
        let picture = try #require(MediaStore.decode(Self.photo, maxPixel: 600))
        #expect(picture.pixels == CGSize(width: 3000, height: 2000))
        #expect(picture.image.cgImage?.width == 600)
        #expect(picture.image.cgImage?.height == 400)
        // A few hundred kilobytes, where the whole picture would be 24 megabytes.
        #expect(picture.cost < 1_200_000)
    }

    @Test func whatIsNotAPictureIsRefused() {
        #expect(MediaStore.decode(Data("<html>not found</html>".utf8)) == nil)
        #expect(MediaStore.decode(Data()) == nil)
    }

    @Test func aSmallGIFPlays() throws {
        let picture = try #require(MediaStore.decode(Self.clip))
        #expect(picture.image.images?.count == 5)
        #expect(abs(picture.image.duration - 1.0) < 0.01)
        #expect(picture.pixels == CGSize(width: 100, height: 80))
        #expect(!picture.isStillOfGIF)
    }

    @Test func aGIFPastItsLimitsShowsItsFirstFrame() throws {
        for limits in [MediaStore.GIFLimits(frames: 3), MediaStore.GIFLimits(bytes: 100), MediaStore.GIFLimits(decoded: 1000)] {
            let picture = try #require(MediaStore.decode(Self.clip, limits: limits))
            #expect(picture.image.images == nil)
            #expect(picture.isStillOfGIF)
        }
    }

    @Test func aBigPictureIsKeptOnDiskAsTheSmallOne() throws {
        let picture = try #require(MediaStore.decode(Self.photo, maxPixel: 600))
        let padded = Self.photo + Data(count: 700_000)
        let copy = try #require(MediaStore.diskCopy(of: picture, from: padded))
        #expect(copy.count < 200_000)
        let again = try #require(MediaStore.decode(copy, maxPixel: 600, shrunkFrom: .sized(picture.pixels)))
        #expect(again.pixels == CGSize(width: 3000, height: 2000))
        // A small file and a GIF that plays are kept as they came.
        #expect(MediaStore.diskCopy(of: picture, from: Self.photo) == Self.photo)
        let clip = try #require(MediaStore.decode(Self.clip))
        #expect(MediaStore.diskCopy(of: clip, from: Self.clip + Data(count: 700_000))?.count == Self.clip.count + 700_000)
    }

    // MARK: Sizes

    @Test func aSizeIsRememberedAcrossLaunches() {
        let file = scratch().appending(path: "sizes.json")
        let sizes = MediaSizes(file: file)
        #expect(sizes.state("a") == .unknown)
        sizes.set("a", pixels: CGSize(width: 800, height: 600))
        sizes.setUnavailable("b")
        #expect(sizes.wasJustRefused("b") && !sizes.wasJustRefused("a"))
        sizes.write()
        let later = MediaSizes(file: file)
        #expect(later.state("a") == .sized(CGSize(width: 800, height: 600)))
        #expect(later.state("b") == .unavailable)
        later.clear()
        #expect(later.state("a") == .unknown)
    }

    // MARK: The viewer

    @Test func theViewerGetsThePictureAsItCameAndTheChatsCopyStaysSmall() async {
        let store = MediaStore(folder: nil, sizes: MediaSizes(file: nil)) { _ in Self.photo }
        let ref = ref()
        let small = await store.picture(for: ref)
        let original = await store.original(for: ref)
        #expect(small?.image.size.width == 1024)
        #expect(original?.picture.image.size == CGSize(width: 3000, height: 2000))
        #expect(original?.data == Self.photo)
        // What the chat draws is still the small one.
        #expect(store.cached(ref)?.image.size.width == 1024)
    }

    @Test func theViewerPlaysAGIF() async {
        let store = MediaStore(folder: nil, sizes: MediaSizes(file: nil)) { _ in Self.clip }
        let original = await store.original(for: ref("/bot/out/clip.gif"))
        #expect(original?.picture.image.images?.count == 5)
    }

    @Test func theViewerHasNothingWhenThePictureCantBeHad() async {
        let refused = MediaStore(folder: nil, sizes: MediaSizes(file: nil)) { _ in throw MediaStore.Failure.refused }
        #expect(await refused.original(for: ref()) == nil)
        let text = MediaStore(folder: nil, sizes: MediaSizes(file: nil)) { _ in Data("not a picture".utf8) }
        #expect(await text.original(for: ref()) == nil)
    }

    @Test func onlyAPictureFarTooBigIsMadeSmallerForTheViewer() {
        // A long screenshot keeps every pixel, so its text can be read.
        #expect(MediaStore.viewerSide(for: CGSize(width: 1300, height: 4550)) == 4550)
        // 8000 by 6000 is 48 million pixels, three times the most: each side shrinks by the root of three.
        let side = MediaStore.viewerSide(for: CGSize(width: 8000, height: 6000))
        #expect(side == 4618)
        #expect(side * side * 0.75 <= MediaStore.viewerPixels)
    }

    // MARK: Fetching

    @Test func manyAskersShareOneFetchAndTheSizeIsLearned() async {
        let counter = Counter(), sizes = MediaSizes(file: nil)
        let store = MediaStore(folder: nil, sizes: sizes) { _ in
            counter.add()
            try? await Task.sleep(for: .milliseconds(50))
            return Self.clip
        }
        let ref = ref()
        #expect(store.cached(ref) == nil)
        async let first = store.picture(for: ref)
        async let second = store.picture(for: ref)
        let both = await [first, second]
        #expect(both.allSatisfy { $0 != nil })
        #expect(counter.value == 1)
        #expect(sizes.state(ref.id) == .sized(CGSize(width: 100, height: 80)))
        #expect(store.cached(ref) != nil)
        _ = await store.picture(for: ref)
        #expect(counter.value == 1)
    }

    @Test func aRefusalIsRememberedAndAHiccupIsNot() async {
        let counter = Counter(), sizes = MediaSizes(file: nil)
        let store = MediaStore(folder: nil, sizes: sizes) { ref in
            counter.add()
            throw ref.item.name == "gone.png" ? MediaStore.Failure.refused : MediaStore.Failure.transient
        }
        let gone = ref("/elsewhere/gone.png"), later = ref("/bot/later.png")
        #expect(await store.picture(for: gone) == nil)
        #expect(sizes.state(gone.id) == .unavailable)
        #expect(await store.picture(for: gone) == nil)
        #expect(counter.value == 1)
        #expect(await store.picture(for: later) == nil)
        #expect(sizes.state(later.id) == .unknown)
        #expect(await store.picture(for: later) == nil)
        #expect(counter.value == 3)
    }

    /// Advances only when the deadline loop sleeps, independent of a busy CI machine.
    private final class AdvancingClock: Clock, @unchecked Sendable {
        typealias Instant = ContinuousClock.Instant
        typealias Duration = Swift.Duration
        private let lock = NSLock()
        private var instant = ContinuousClock.now
        var now: Instant { lock.withLock { instant } }
        var minimumResolution: Duration { .nanoseconds(1) }
        func sleep(until deadline: Instant, tolerance: Duration?) async throws {
            lock.withLock { instant = max(instant, deadline) }
        }
    }

    @Test func aNewRepliesPicturesAreWaitedForButNotForLong() async {
        let sizes = MediaSizes(file: nil)
        let quick = MediaStore(folder: nil, sizes: sizes) { _ in Self.clip }
        await quick.settle([ref("/bot/quick.gif")], within: .seconds(5))
        #expect(sizes.state(ref("/bot/quick.gif").id) == .sized(CGSize(width: 100, height: 80)))

        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.yield(()); gate.continuation.finish() }
        let slow = MediaStore(folder: nil, sizes: sizes) { _ in
            for await _ in gate.stream { break }
            return Self.clip
        }
        let clock = AdvancingClock(), start = clock.now
        await slow.settle([ref("/bot/slow.gif")], within: .milliseconds(100), clock: clock)
        let waited = start.duration(to: clock.now)
        #expect(waited >= .milliseconds(100))
        #expect(waited <= .milliseconds(115))
        #expect(sizes.state(ref("/bot/slow.gif").id) == .unknown)
        // Known shapes do not sleep at all, regardless of the requested deadline.
        let knownStart = clock.now
        await slow.settle([ref("/bot/quick.gif")], within: .seconds(5), clock: clock)
        #expect(clock.now == knownStart)
    }

    @Test func whatIsNotAPictureCountsAsRefused() async {
        let sizes = MediaSizes(file: nil)
        let store = MediaStore(folder: nil, sizes: sizes) { _ in Data("nope".utf8) }
        #expect(await store.picture(for: ref()) == nil)
        #expect(sizes.state(ref().id) == .unavailable)
    }

    @Test func aPictureSeenOnceComesFromDiskTheNextTime() async {
        let folder = scratch(), sizes = MediaSizes(file: nil)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = MediaStore(folder: folder, sizes: sizes) { _ in Self.clip }
        #expect(await first.picture(for: ref()) != nil)
        let second = MediaStore(folder: folder, sizes: sizes) { _ in throw MediaStore.Failure.transient }
        #expect(await second.picture(for: ref())?.image.images?.count == 5)
        // The same name in another bot's chat is another picture.
        #expect(await second.picture(for: ref(owner: "sales")) == nil)
    }

    @Test func theSameNameInTwoBotsIsTwoPictures() {
        #expect(ref(owner: "family").id != ref(owner: "sales").id)
        let remote = MessageMedia.Item(source: .remote(URL(string: "https://example.com/a.png")!), alt: "")
        #expect(MediaRef(item: remote, owner: "family").id == MediaRef(item: remote, owner: "sales").id)
    }
}
