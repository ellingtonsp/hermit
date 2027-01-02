import SwiftUI

@main
struct HermitWatchApp: App {
    @State private var phone = PhoneLink.shared

    init() {
        #if DEBUG
        if WatchPreview.show() { return }
        #endif
        PhoneLink.shared.start()
    }

    var body: some Scene {
        WindowGroup { NowView().environment(phone) }
            // A newer check, or the lock, reaches the watch face without the app being opened.
            .backgroundTask(.watchConnectivity) { await PhoneLink.shared.takeWaiting() }
    }
}

extension Color {
    init(hex: String) {
        let value = UInt64(hex, radix: 16) ?? 0x8E8E93
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}

/// A bot's own face once the iPhone has sent it, and its shape and color until then.
struct WristBotFace: View {
    let bot: WristSummary.Bot?
    var size: CGFloat = 30
    @Environment(PhoneLink.self) private var phone

    var body: some View {
        Group {
            if let bot {
                if let face = phone.faces[bot.id], let image = UIImage(data: face.png) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .clipShape(RoundedRectangle(cornerRadius: face.isPhoto ? size * 0.26 : 0, style: .continuous))
                } else {
                    ZStack {
                        AvatarOutline(kind: bot.shape).fill(Color(hex: bot.colorHex))
                        WingMark(size: size).foregroundStyle(.black)
                    }
                    .task { await phone.loadFace(bot.id) }
                }
            } else {
                Image(systemName: "eye.slash").font(.system(size: size * 0.5)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
