import ImageIO
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// A file a bot mentioned, by the path or name it wrote.
struct LinkedFile: Identifiable, Equatable {
    let path: String
    /// A picture a bot showed by its `https` address, which is fetched from there and not from the Mac.
    var remote: URL?
    var id: String { path }
    var name: String { remote.map { MessageMedia.Item(source: .remote($0), alt: "").name } ?? path.split(separator: "/").last.map(String.init) ?? path }

    init(path: String) { self.path = path }

    init(remote: URL) {
        path = remote.absoluteString
        self.remote = remote
    }

    init(_ item: MessageMedia.Item) {
        switch item.source {
        case .path(let path): self.init(path: path)
        case .remote(let url): self.init(remote: url)
        }
    }
}

/// Fetches a bot's file from the Mac and shows it: Markdown and text as the chat would, anything else
/// in the system's own viewer. The copy is temporary and goes when the sheet closes.
struct LinkedFileView: View {
    let file: LinkedFile
    /// Whose folder the file is in. A picture from the web needs none.
    let bot: Bot?
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var loaded: Loaded?
    @State private var errorText: String?

    private struct Loaded {
        let name: String
        let url: URL
        let text: String?
        let isMarkdown: Bool
    }

    var body: some View {
        NavigationStack {
            Group {
                if let loaded {
                    content(loaded)
                } else if let errorText {
                    VStack(spacing: 14) {
                        Image(systemName: "doc.questionmark").font(.system(size: scaled(34))).foregroundStyle(Theme.tertiary)
                        Text(errorText).font(.system(size: scaled(16))).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                        Button("Try Again") { Task { await load() } }.font(.system(size: scaled(16), weight: .medium))
                    }
                    .padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Theme.background)
            .navigationTitle(loaded?.name ?? file.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                if let loaded {
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: loaded.url) { Label("Share", systemImage: "square.and.arrow.up") }
                    }
                }
            }
        }
        .foregroundStyle(Theme.primary)
        .task { await load() }
        .onDisappear { if let url = loaded?.url { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) } }
    }

    @ViewBuilder private func content(_ loaded: Loaded) -> some View {
        if let text = loaded.text {
            ScrollView {
                Group {
                    if loaded.isMarkdown {
                        MarkdownText(text: text)
                    } else {
                        Text(text).font(.system(size: scaled(14), design: .monospaced)).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
        } else {
            QuickLookPreview(url: loaded.url).ignoresSafeArea(edges: .bottom)
        }
    }

    private func load() async {
        errorText = nil
        do {
            let data: Data, name: String
            if let remote = file.remote {
                data = try await MediaStore.fetchRemote(remote)
                name = Self.pictureName(file.name, for: data)
            } else {
                guard let bot, let api = store.api(for: bot.profile) else {
                    errorText = "\(bot?.name ?? "That bot") isn't connected."
                    return
                }
                (data, name) = try await api.file(file.path)
            }
            let folder = FileManager.default.temporaryDirectory.appending(path: "bot-files/\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: name)
            try data.write(to: url, options: .completeFileProtection)
            let kind = url.pathExtension.lowercased()
            let isMarkdown = ["md", "markdown"].contains(kind)
            // Very long text is left to the system viewer, which pages it.
            let text = (isMarkdown || ["txt", "log", "csv", "tsv"].contains(kind)) && data.count < 400_000
                ? String(data: data, encoding: .utf8) : nil
            loaded = Loaded(name: name, url: url, text: text, isMarkdown: isMarkdown)
        } catch let error as APIError where error.status == 404 && error.message.hasPrefix("Request failed") {
            errorText = "Your \(Host.name)'s Hermit setup is too old to open files. Update it in Settings, then try again."
        } catch is MediaStore.Failure {
            errorText = "That picture couldn't be loaded."
        } catch {
            errorText = AppStore.friendly(error)
        }
    }

    /// The system viewer goes by a file's ending, and a picture's address often has none.
    static func pictureName(_ name: String, for data: Data) -> String {
        let known = MessageMedia.imageEndings.contains { name.lowercased().hasSuffix("." + $0) }
        guard !known else { return name }
        let kind = CGImageSourceCreateWithData(data as CFData, nil).flatMap(CGImageSourceGetType).flatMap { UTType($0 as String) }
        return (name.isEmpty ? "Picture" : name) + "." + (kind?.preferredFilenameExtension ?? "png")
    }
}

private struct QuickLookPreview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
}
