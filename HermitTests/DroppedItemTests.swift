import Foundation
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Hermit

@MainActor
struct DroppedItemTests {
    @Test func whatWasDraggedDecidesWhereItGoes() {
        let finder = "com.apple.finder.node"
        let kind = { (types: [UTType], name: String?) in DroppedItem.kind(types: types.map(\.identifier), name: name) }
        // As Finder really sends them: no name and no address.
        #expect(DroppedItem.kind(types: ["public.png", finder], name: nil) == .picture)
        #expect(DroppedItem.kind(types: ["public.plain-text", finder], name: nil) == .file)
        #expect(DroppedItem.kind(types: ["public.folder", finder], name: nil) == .folder)
        #expect(DroppedItem.kind(types: ["dyn.unknown", finder], name: nil) == .file)
        #expect(kind([.png, .fileURL], "Chart") == .picture)
        #expect(kind([.heic], "IMG_1") == .picture)
        #expect(kind([.svg, .fileURL], "Logo") == .file)
        #expect(kind([.pdf], "Quote") == .file)
        #expect(kind([.folder, .fileURL], "Trip") == .folder)
        // A text file, and words picked up from a page.
        #expect(kind([.plainText, .fileURL], "Notes") == .file)
        #expect(kind([.utf8PlainText, .rtf], nil) == .words)
        #expect(kind([.url, .utf8PlainText], nil) == .link)
        // A picture on a web page brings its address along.
        #expect(kind([.jpeg, .url], nil) == .picture)
        #expect(kind([], nil) == nil)
    }

    @Test func aNameKeepsItsEndingOrGetsOne() {
        #expect(DroppedItem.fileName("Quote.pdf", found: "x.pdf", type: .pdf) == "Quote.pdf")
        #expect(DroppedItem.fileName("Quote", found: "Quote.numbers", type: .item) == "Quote.numbers")
        #expect(DroppedItem.fileName(nil, found: nil, type: .png) == "File.png")
    }

    @Test func whatCouldntBeAddedIsSaidPlainly() {
        #expect(DroppedItem.problems([]) == nil)
        #expect(DroppedItem.problems([.folder, .folder]) == "Folders can't be sent. Drop the files inside instead.")
        #expect(DroppedItem.problems([.unreadable, .tooBig, .unreadable], left: 3)
                == "Files can be up to 25 MB. Couldn't read 2 of those. Only the first 20 were added.")
    }

    @Test func aFileIsReadWithItsNameAndHeldToTheLimit() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "drop-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "Notes.txt")
        try Data("hello".utf8).write(to: file)
        // Finder names what's dragged, without its ending when endings are hidden.
        let dragged = try #require(NSItemProvider(contentsOf: file))
        dragged.suggestedName = "Notes"
        guard case .file(let item) = await DroppedItem.load(dragged) else {
            Issue.record("not a file")
            return
        }
        #expect(item.name == "Notes.txt")
        #expect(item.data == Data("hello".utf8))
        #expect(!item.isImage)
        guard case .failure(.tooBig) = DroppedItem.read(file, most: 4), case .failure(.folder) = DroppedItem.read(folder, most: 4) else {
            Issue.record("a large file or a folder got through")
            return
        }
    }

    @Test func aDrawingStaysAsItIsAndAPhotoIsMadeSmaller() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 1500), format: format).image {
            UIColor.red.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 1500, height: 1500))
        }
        let png = try #require(picture.pngData()), jpeg = try #require(picture.jpegData(compressionQuality: 0.9))
        let drawing = try #require(await PendingAttachment.dropped(png, name: "Logo.png", type: .png))
        #expect(drawing.data == png && drawing.name == "Logo.png" && drawing.isImage)
        let photo = try #require(await PendingAttachment.dropped(jpeg, name: "Beach.jpeg", type: .jpeg))
        #expect(photo.name == "Beach.jpg" && UIImage(data: photo.data)?.size.width == 2048)
        #expect(await PendingAttachment.dropped(Data("no".utf8), name: "x.png", type: .png) == nil)
    }
}
