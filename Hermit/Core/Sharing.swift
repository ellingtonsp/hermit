import Foundation
import ImageIO
import Intents
import UIKit
import UniformTypeIdentifiers

/// Telling iOS about each conversation is what puts bots in the share sheet's top row.
enum ShareSuggestions {
    @MainActor
    static func donate(bot: Bot) {
        let face = AvatarStore.shared.image(for: bot.profile)?.pngData().map { INImage(imageData: $0) }
        let person = INPerson(personHandle: INPersonHandle(value: bot.profile, type: .unknown), nameComponents: nil,
                              displayName: bot.name, image: face, contactIdentifier: nil, customIdentifier: bot.profile)
        let intent = INSendMessageIntent(recipients: [person], outgoingMessageType: .outgoingMessageText, content: nil,
                                         speakableGroupName: INSpeakableString(spokenPhrase: bot.name),
                                         conversationIdentifier: bot.profile, serviceName: nil, sender: nil,
                                         attachments: nil)
        if let face { intent.setImage(face, forParameterNamed: \.speakableGroupName) }
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .outgoing
        interaction.donate(completion: nil)
    }
}

/// A file waiting in the composer.
struct PendingAttachment: Identifiable, @unchecked Sendable {
    let id = UUID()
    let name: String
    let data: Data
    /// Small enough to redraw freely. Decoding full photos on every render stalls the screen.
    var thumbnail: UIImage?

    var isImage: Bool { thumbnail != nil }

    /// Shrinks a photo off the main thread. iPhone photos can be 48 megapixels, and handling them
    /// on the main thread freezes the UI while the picker is closing.
    static func prepare(_ data: Data, name: String = "Photo.jpg") async -> PendingAttachment? {
        await Task.detached(priority: .userInitiated) { downsample(data, name: name) }.value
    }

    /// A dropped picture. Drawings and screenshots keep their sharp edges and clear backgrounds unless they're
    /// large. Photos are made smaller like any other, which also leaves out where they were taken.
    static func dropped(_ data: Data, name: String, type: UTType) async -> PendingAttachment? {
        await Task.detached(priority: .userInitiated) {
            if data.count <= 5_000_000, [UTType.png, .gif, .webP].contains(where: type.conforms(to:)) {
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let small = cgImage(source, maxPixels: 640) else { return nil }
                return PendingAttachment(name: name, data: data, thumbnail: UIImage(cgImage: small))
            }
            return downsample(data, name: (name as NSString).deletingPathExtension + ".jpg")
        }.value
    }

    private static func cgImage(_ source: CGImageSource, maxPixels: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary)
    }

    private static func downsample(_ data: Data, name: String) -> PendingAttachment? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let large = cgImage(source, maxPixels: 2048),
              let jpeg = UIImage(cgImage: large).jpegData(compressionQuality: 0.82) else { return nil }
        return PendingAttachment(name: name, data: jpeg, thumbnail: cgImage(source, maxPixels: 640).map(UIImage.init))
    }
}
