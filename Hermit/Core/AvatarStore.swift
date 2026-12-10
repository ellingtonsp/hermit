import Foundation
import Observation
import SwiftUI
import UIKit

/// A bot's signature color and the text color that stays readable on it.
struct BotAccent: Equatable {
    let fill: Color
    let ink: Color
}

/// Hermes's own bot faces, cached on disk by the avatar's modified time.
@MainActor
@Observable
final class AvatarStore {
    static let shared = AvatarStore()

    private var images: [String: UIImage] = [:] {
        didSet {
            accents = [:]
            photos = [:]
        }
    }
    @ObservationIgnored private var accents: [String: BotAccent] = [:]

    private var directory: URL {
        let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return root.appending(path: "avatars", directoryHint: .isDirectory)
    }

    init() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for file in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
            let name = file.deletingPathExtension().lastPathComponent
            if let profile = name.split(separator: "@").first, let image = UIImage(contentsOfFile: file.path) {
                images[String(profile)] = image
            }
        }
    }

    func image(for profile: String) -> UIImage? { images[profile] }

    @ObservationIgnored private var photos: [String: Bool] = [:]

    /// A photo fills its corners, where a Hermes face is clear. A photo fills the whole tile behind a face,
    /// and a drawn face sits inside it.
    func isPhoto(_ profile: String) -> Bool {
        guard let image = images[profile] else { return false }
        if let known = photos[profile] { return known }
        let photo = Self.cornersOpaque(image)
        photos[profile] = photo
        return photo
    }

    private static func cornersOpaque(_ image: UIImage) -> Bool {
        guard let source = image.cgImage else { return false }
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return false }
        let corners = [0, side - 1, side * (side - 1), side * side - 1]
        return corners.allSatisfy { pixels[$0 * 4 + 3] > 240 }
    }

    /// The color of the bot's real face, so its chat matches it.
    func accent(for bot: Bot) -> BotAccent {
        if bot.usesBotChat, let image = images[bot.profile] {
            if let cached = accents[bot.profile] { return cached }
            if let sampled = Self.sample(image) {
                accents[bot.profile] = sampled
                return sampled
            }
        }
        return bot.color == .white ? BotAccent(fill: Theme.pill, ink: Theme.pillText)
            : BotAccent(fill: bot.color.value, ink: .white)
    }

    /// Averages the face's opaque pixels. Eyes are dark and small, so they're skipped.
    private static func sample(_ image: UIImage) -> BotAccent? {
        guard let source = image.cgImage else { return nil }
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var red = 0.0, green = 0.0, blue = 0.0, count = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) where pixels[index + 3] > 200 {
            let r = Double(pixels[index]), g = Double(pixels[index + 1]), b = Double(pixels[index + 2])
            if r + g + b < 120 { continue }
            red += r
            green += g
            blue += b
            count += 1
        }
        guard count > 0 else { return nil }
        let (r, g, b) = (red / count / 255, green / count / 255, blue / count / 255)
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return BotAccent(fill: Color(red: r, green: g, blue: b), ink: luminance > 0.55 ? .black.opacity(0.88) : .white)
    }

    /// The share sheet runs in its own process, so it reads faces from the app group.
    private func share(_ data: Data, profile: String) {
        guard let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppIdentity.group) else { return }
        try? data.write(to: shared.appending(path: "\(profile).png"))
        guard let image = UIImage(data: data) else { return }
        let size = CGSize(width: 96, height: 96)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        try? small.write(to: shared.appending(path: "\(profile)-small.png"))
    }

    func load(profile: String, stamp: Int, api: HermesAPI) async {
        let file = directory.appending(path: "\(profile)@\(stamp).png")
        if let cached = try? Data(contentsOf: file) {
            share(cached, profile: profile)
            return
        }
        guard let data = try? await api.avatar(of: profile), let image = UIImage(data: data) else { return }
        let stale = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        stale.filter { $0.lastPathComponent.hasPrefix("\(profile)@") }
            .forEach { try? FileManager.default.removeItem(at: $0) }
        try? data.write(to: file)
        images[profile] = image
        share(data, profile: profile)
    }
}
