import CryptoKit
import SwiftUI
import UIKit

/// The newest Mac build, published with Hermit's plugin so every copy of the app can find it.
struct MacUpdate: Decodable, Equatable, Sendable {
    let version: String?
    let build: Int?
    let notes: String?
    let size: Int?
    var sha256: String? = nil
    var url: String? = nil
}

/// Checks for a newer Mac build and installs it in place. The update is downloaded as a disk image and
/// checked against its published fingerprint. Then a small script checks the app inside is signed by
/// Hermit's developer, waits for this copy to quit, swaps the new one in and opens it. If this copy can't
/// be replaced where it is, the disk image opens for you to drag Hermit across yourself.
@MainActor
@Observable
final class MacUpdater {
    static let shared = MacUpdater()
    /// Written by scripts/release-mac.sh. Public, so it needs no pairing and no particular Mac.
    nonisolated static let manifest = URL(string: "https://raw.githubusercontent.com/ellingtonsp/hermit-bridge/main/mac.json")!
    /// Downloads only ever come from this project's releases.
    nonisolated static let downloads = "https://github.com/ellingtonsp/hermit-bridge/releases/download/"

    private(set) var available: MacUpdate?
    private(set) var downloading = false
    private var lastCheck = Date.distantPast
    var errorText: String?

    static var currentBuild: Int { Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") ?? 0 }

    /// Newer means a higher build number. Versions are for people.
    nonisolated static func isNewer(_ update: MacUpdate, than build: Int) -> Bool {
        (update.build ?? 0) > build
    }

    /// Where to fetch an update from, or nil if its address isn't one of ours.
    nonisolated static func download(for update: MacUpdate) -> URL? {
        guard let address = update.url, address.hasPrefix(downloads), let url = URL(string: address),
              url.host() == "github.com" else { return nil }
        return url
    }

    nonisolated static func fingerprint(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// What Check for Updates found, shown once.
    enum Answer: Equatable { case ready(MacUpdate), current, unreachable }
    var answer: Answer?
    nonisolated static let pace: TimeInterval = 3600

    /// Looks again for as long as the app is open. A Mac app stays open for days and, unlike an iPhone's, is
    /// hardly ever in the background, so coming back to it can't be relied on.
    func watch() async {
        while !Task.isCancelled {
            await check()
            try? await Task.sleep(for: .seconds(600))
        }
    }

    /// Check for Updates in the Hermit menu: looks now, and says what it found either way.
    func ask() async {
        lastCheck = .distantPast
        let reached = await check()
        answer = available.map(Answer.ready) ?? (reached ? .current : .unreachable)
    }

    /// At most once an hour, or again in ten minutes when it couldn't be reached. False when it couldn't.
    @discardableResult
    func check() async -> Bool {
        #if targetEnvironment(macCatalyst)
        // The published app is Hermit itself, under another ID, so Hermit Dev could never install it.
        guard !AppIdentity.isDev, Date.now.timeIntervalSince(lastCheck) > Self.pace else { return true }
        lastCheck = .now
        var found: MacUpdate?
        var request = URLRequest(url: Self.manifest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 {
            found = try? JSONDecoder().decode(MacUpdate.self, from: data)
        }
        // An older setup hosted updates on the owner's own Mac.
        if found == nil, let profile = AppStore.shared.pairedProfiles.first, let api = AppStore.shared.api(for: profile) {
            found = try? await api.macUpdate()
        }
        var current = Self.currentBuild
        #if DEBUG
        // HERMES_UPDATE_FROM=15 pretends to be that build and installs what it finds, to try an update.
        if let pretend = ProcessInfo.processInfo.environment["HERMES_UPDATE_FROM"].flatMap(Int.init) { current = pretend }
        #endif
        guard let found else {
            lastCheck = .distantPast
            return false
        }
        guard Self.isNewer(found, than: current) else { return true }
        available = found
        #if DEBUG
        if ProcessInfo.processInfo.environment["HERMES_UPDATE_FROM"] != nil { await install() }
        #endif
        #endif
        return true
    }

    /// True once an update had to be handed over as a disk image.
    private(set) var manual = false
    nonisolated static let team = AppIdentity.team
    nonisolated static let notOurs: Int32 = 3

    /// What an update's signature has to prove: a Developer ID certificate Apple issued to the team, on an app
    /// with this ID. The team name written in a signature proves nothing by itself, so it's never read alone.
    nonisolated static func requirement(id: String) -> String {
        """
        anchor apple generic and identifier "\(id)" and certificate 1[field.1.2.840.113635.100.6.2.6] exists \
        and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "\(team)"
        """
    }

    /// Mounts the disk image, checks the app inside, and copies it next to the running one. Arguments: the disk
    /// image, the running app, its bundle ID, and the `requirement` its signature must meet. Gatekeeper is asked
    /// too, as it would be for a download, so an app Apple hasn't notarized is refused. Nothing is replaced yet.
    nonisolated static let stageScript = """
    dmg=$1; app=$2; id=$3
    [ -w "$(dirname "$app")" ] && [ -w "$app" ] || exit 2
    case "$app" in /Volumes/*|*/AppTranslocation/*) exit 2;; esac
    mount=$(mktemp -d /tmp/hermit-update.XXXXXX) || exit 2
    trap 'hdiutil detach "$mount" -quiet -force; rmdir "$mount"' EXIT
    hdiutil attach "$dmg" -nobrowse -readonly -mountpoint "$mount" -quiet || exit 2
    new="$mount/Hermit.app"
    /usr/bin/codesign --verify --deep --strict -R="$4" "$new" || exit \(notOurs)
    /usr/sbin/spctl -a -t exec "$new" || exit \(notOurs)
    [ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$new/Contents/Info.plist")" = "$id" ] || exit \(notOurs)
    rm -rf "$app.update"
    ditto "$new" "$app.update" || { rm -rf "$app.update"; exit 2; }
    """

    /// Waits for this copy to quit, puts the staged app in its place and opens it. If the swap fails,
    /// the old app is put back. Arguments: this app's process ID, the app, and the disk image.
    nonisolated static let swapScript = """
    pid=$1; app=$2; dmg=$3
    n=0; while kill -0 "$pid" 2>/dev/null && [ $n -lt 100 ]; do sleep 0.2; n=$((n+1)); done
    rm -rf "$app.old"
    if mv "$app" "$app.old" && mv "$app.update" "$app"; then
        rm -rf "$app.old" "$dmg"
    else
        [ -d "$app" ] || mv "$app.old" "$app"
        rm -rf "$app.update"
    fi
    open "$app"
    """

    /// Runs a shell script. A Mac app built from iPad code has no `Process`, so this starts `/bin/sh`
    /// directly. Returns its exit status, or 0 at once when not waiting.
    @discardableResult
    nonisolated static func run(_ script: String, _ arguments: [String], wait: Bool = true) -> Int32 {
        #if targetEnvironment(macCatalyst)
        var argv = (["/bin/sh", "-c", script, "hermit-update"] + arguments).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // Its own session, so it outlives the app that started it.
        if !wait { posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID)) }
        var pid: pid_t = 0
        guard posix_spawn(&pid, "/bin/sh", nil, &attributes, argv, nil) == 0 else { return -1 }
        guard wait else { return 0 }
        var status: Int32 = 0
        waitpid(pid, &status, 0)
        return (status & 0x7f) == 0 ? (status >> 8) & 0xff : -1
        #else
        return -1
        #endif
    }

    func install() async {
        guard let update = available else { return }
        downloading = true
        errorText = nil
        defer { downloading = false }
        do {
            let data: Data
            if let url = Self.download(for: update) {
                let (bytes, response) = try await URLSession.shared.data(from: url)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                data = bytes
            } else if let profile = AppStore.shared.pairedProfiles.first, let api = AppStore.shared.api(for: profile) {
                data = try await api.downloadMacUpdate()
            } else {
                throw URLError(.badURL)
            }
            if let expected = update.sha256, Self.fingerprint(data) != expected.lowercased() {
                errorText = "The update didn't match its published fingerprint, so it wasn't opened. Try again later."
                return
            }
            let name = "Hermit-\(update.version ?? "update").dmg"
            // Kept out of Downloads unless you need it, since a Mac asks before an app writes there.
            var file = FileManager.default.temporaryDirectory.appending(path: name)
            try data.write(to: file, options: .atomic)
            #if targetEnvironment(macCatalyst)
            // Only a download that matched its fingerprint is installed without you.
            if update.sha256 != nil {
                let (image, app, id) = (file.path, Bundle.main.bundlePath, Bundle.main.bundleIdentifier ?? "")
                let staged = await Task.detached { Self.run(Self.stageScript, [image, app, id, Self.requirement(id: id)]) }.value
                if staged == 0 {
                    // Left running on its own: it waits for this copy to quit, then swaps and reopens.
                    Self.run(Self.swapScript, ["\(ProcessInfo.processInfo.processIdentifier)", app, image], wait: false)
                    try? await Task.sleep(for: .milliseconds(300))
                    exit(0)
                }
                if staged == Self.notOurs {
                    errorText = "The update isn't signed by Hermit's developer, so it wasn't installed."
                    return
                }
            }
            #endif
            // Opening the disk image shows Hermit next to Applications, ready to drag across.
            let kept = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].appending(path: name)
            try? FileManager.default.removeItem(at: kept)
            try FileManager.default.moveItem(at: file, to: kept)
            file = kept
            manual = true
            await UIApplication.shared.open(file)
        } catch {
            errorText = "The update didn't download. \(AppStore.friendly(error))"
        }
    }
}

/// On the Mac, above the inbox when a newer build is waiting.
struct MacUpdateBanner: View {
    @State private var updater = MacUpdater.shared

    var body: some View {
        if let update = updater.available {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill").font(.system(size: scaled(20))).foregroundStyle(Theme.primary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Hermit \(update.version ?? "") is ready").font(.system(size: scaled(15), weight: .semibold))
                        Text(updater.downloading ? "Updating…"
                             : updater.manual ? "Quit Hermit, drag it into Applications, then reopen it."
                             : "Hermit installs it and reopens.")
                            .font(.system(size: scaled(12))).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Button("Update") { Task { await updater.install() } }
                        .buttonStyle(.prominent)
                        .disabled(updater.downloading)
                }
                if let errorText = updater.errorText {
                    Text(errorText).font(.system(size: scaled(12))).foregroundStyle(Theme.danger)
                }
            }
            .padding(14)
            .glass(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
        }
    }
}

extension View {
    /// The update notice, on a page that has no notices of its own. Nothing outside the Mac app.
    @ViewBuilder func macUpdateNotice() -> some View {
        #if targetEnvironment(macCatalyst)
        safeAreaInset(edge: .bottom, spacing: 0) { MacUpdateBanner().frame(maxWidth: 560) }
        #else
        self
        #endif
    }

    /// Looks for updates while the app is open, and says what Check for Updates found.
    @ViewBuilder func macUpdates() -> some View {
        #if targetEnvironment(macCatalyst)
        modifier(MacUpdates())
        #else
        self
        #endif
    }
}

#if targetEnvironment(macCatalyst)
private struct MacUpdates: ViewModifier {
    @State private var updater = MacUpdater.shared

    func body(content: Content) -> some View {
        content
            .task { await updater.watch() }
            .alert(title, isPresented: Binding(get: { updater.answer != nil }, set: { if !$0 { updater.answer = nil } }),
                   presenting: updater.answer) { answer in
                if case .ready = answer {
                    Button("Update") { Task { await updater.install() } }
                    Button("Later", role: .cancel) {}
                } else {
                    Button("OK", role: .cancel) {}
                }
            } message: { answer in
                switch answer {
                case .ready: Text("Hermit installs it and reopens.")
                case .current: Text("Build \(MacUpdater.currentBuild) is the newest.")
                case .unreachable: Text("Check your connection and try again.")
                }
            }
    }

    private var title: String {
        switch updater.answer {
        case .ready(let update): "Hermit \(update.version ?? "") is ready"
        case .unreachable: "Couldn't check for updates"
        default: "Hermit is up to date"
        }
    }
}
#endif
