import SwiftUI
import UIKit

struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    /// Closed by the presenter. A stored dismiss action can go stale and leave a black camera view up.
    let onClose: () -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraPicker

        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.onClose()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.onClose() }
    }
}

/// Chips above the composer, so a file can be checked or removed before sending.
struct PendingAttachmentsRow: View {
    @Binding var items: [PendingAttachment]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items) { item in
                    ZStack(alignment: .topTrailing) {
                        if let image = item.thumbnail {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        } else {
                            VStack(spacing: 3) {
                                Image(systemName: "doc").font(.system(size: scaled(18)))
                                Text(item.name).font(.system(size: scaled(10))).lineLimit(1)
                            }
                            .padding(6)
                            .frame(width: 84, height: 64)
                            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        Button {
                            Haptics.tap()
                            withAnimation(.snappy) { items.removeAll { $0.id == item.id } }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: scaled(9), weight: .bold))
                                .foregroundStyle(Theme.pillText)
                                .frame(width: 20, height: 20)
                                .background(Theme.pill, in: Circle())
                                // Easier to hit than it looks. The offset leaves the circle where it was.
                                .frame(width: 36, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressable(0.85))
                        .offset(x: 13, y: -13)
                        .accessibilityLabel("Remove \(item.name)")
                    }
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 6)
        }
    }
}
