import SwiftUI
import UniformTypeIdentifiers

/// Lets you drop files, pictures, links and text anywhere on a chat in the Mac app, and says so while they're over it.
struct FileDrop: ViewModifier {
    let onDrop: ([NSItemProvider]) -> Void
    @State private var isOver = false

    func body(content: Content) -> some View {
        if Device.isMac {
            content
                .background { DropCatcher(isOver: $isOver, onDrop: onDrop) }
                .overlay {
                    if isOver { DropHint().transition(.opacity) }
                }
                .animation(.easeOut(duration: 0.15), value: isOver)
        } else {
            content
        }
    }

    /// Whether a drag has anything a text box can't take as words.
    static func holdsFiles(_ providers: [NSItemProvider]) -> Bool {
        providers.contains {
            switch kind($0) {
            case .picture, .file, .folder: true
            case .link, .words, nil: false
            }
        }
    }

    static func kind(_ provider: NSItemProvider) -> DroppedItem.Kind? {
        DroppedItem.kind(types: provider.registeredTypeIdentifiers, name: provider.suggestedName)
    }
}

/// Listens on the window and takes what's let go over the chat. SwiftUI's `onDrop` took a drag from Finder and then
/// never finished it.
private struct DropCatcher: UIViewRepresentable {
    @Binding var isOver: Bool
    let onDrop: ([NSItemProvider]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Marker {
        let view = Marker()
        view.isUserInteractionEnabled = false
        view.catcher = context.coordinator
        context.coordinator.marker = view
        return view
    }

    func updateUIView(_ view: Marker, context: Context) { context.coordinator.parent = self }

    static func dismantleUIView(_ view: Marker, coordinator: Coordinator) { coordinator.listen(on: nil) }

    /// As large as the chat, to tell what's over it.
    final class Marker: UIView {
        weak var catcher: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            catcher?.listen(on: window)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIDropInteractionDelegate {
        var parent: DropCatcher
        weak var marker: Marker?
        private var interaction: UIDropInteraction?

        init(_ parent: DropCatcher) { self.parent = parent }

        func listen(on view: UIView?) {
            if let interaction { interaction.view?.removeInteraction(interaction) }
            interaction = nil
            guard let view else { return }
            let added = UIDropInteraction(delegate: self)
            view.addInteraction(added)
            interaction = added
        }

        func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
            // Not something picked up inside Hermit.
            session.localDragSession == nil && session.items.contains { FileDrop.kind($0.itemProvider) != nil }
        }

        func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
            let over = isOverChat(session)
            if parent.isOver != over { parent.isOver = over }
            return UIDropProposal(operation: over ? .copy : .cancel)
        }

        /// Not over the list beside it, and not while a sheet covers it.
        private func isOverChat(_ session: any UIDropSession) -> Bool {
            guard let marker, let window = marker.window, window.rootViewController?.presentedViewController == nil else { return false }
            return marker.bounds.contains(session.location(in: marker))
        }

        func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) { parent.isOver = false }

        func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) { parent.isOver = false }

        func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
            parent.isOver = false
            #if DEBUG
            NSLog("Dropped: %@", session.items.map { "\($0.itemProvider.registeredTypeIdentifiers)" }.joined(separator: " "))
            #endif
            parent.onDrop(session.items.map(\.itemProvider))
        }
    }
}

private struct DropHint: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(Theme.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            .background(Theme.background.opacity(0.85), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                VStack(spacing: 10) {
                    Image(systemName: "paperclip").font(.system(size: scaled(28), weight: .medium))
                    Text("Drop to attach").font(.headline)
                }
                .foregroundStyle(Theme.secondary)
            }
            .padding(14)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
