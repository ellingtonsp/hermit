import Foundation
import UIKit
#if canImport(MetricKit)
import MetricKit
#endif

/// What a problem report carries, collected only when someone sends one. Nothing here leaves the device on its
/// own, and it never holds keys, addresses, names or anything said in a chat: versions, settings that change
/// behaviour, which requests failed and how, and the crash reports Apple hands the app.
enum Diagnostics {
    /// Where reports go. One place, so it's easy to change.
    static let supportEmail = "stephen@parkerellington.com"

    private static let queue = DispatchQueue(label: "hermit.diagnostics")
    private static let keptLines = 200

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appending(path: "Diagnostics", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static var errorLog: URL { folder.appending(path: "errors.log") }

    // MARK: Failed requests

    /// A request that failed: when, how, and to which kind of address. The path keeps its shape and loses
    /// anything that looks like an id, and the query and any message are left out, since either can hold words.
    nonisolated static func noteFailure(status: Int, request: URLRequest, detail: String? = nil) {
        let path = request.url.map { shape(of: $0.path) } ?? "?"
        let line = "\(ISO8601DateFormatter().string(from: .now)) \(request.httpMethod ?? "GET") \(path) \(status)\(detail.map { " \($0)" } ?? "")\n"
        queue.async {
            var lines = (try? String(contentsOf: errorLog, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
            lines.append(line.trimmingCharacters(in: .newlines))
            try? (lines.suffix(keptLines).joined(separator: "\n") + "\n").write(to: errorLog, atomically: true, encoding: .utf8)
        }
    }

    /// A bot's name follows `/hermes/` and `/p/`, and is the owner's own word, so it goes too.
    nonisolated static func shape(of path: String) -> String {
        let parts = path.split(separator: "/").map(String.init)
        return parts.enumerated().map { index, text in
            if index > 0, ["hermes", "p", "avatars"].contains(parts[index - 1]) { return ":bot" }
            let looksLikeID = text.count > 16 || text.contains(where: \.isNumber) && text.count > 6
            return looksLikeID ? ":id" : text
        }.reduce("") { $0 + "/" + $1 }
    }

    static var recentFailures: [String] {
        queue.sync { (try? String(contentsOf: errorLog, encoding: .utf8))?.split(separator: "\n").suffix(60).map(String.init) ?? [] }
    }

    // MARK: Crashes

    /// Apple's crash, hang and CPU reports, kept for a week and only ever attached to a report someone sends.
    static var crashFiles: [URL] {
        let found = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return found.filter { $0.lastPathComponent.hasPrefix("crash-") }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    static func saveDiagnostic(_ json: Data, at date: Date) {
        let name = "crash-\(Int(date.timeIntervalSince1970)).json"
        try? json.write(to: folder.appending(path: name), options: .atomic)
        let weekAgo = Date.now.addingTimeInterval(-7 * 86_400)
        for (index, file) in crashFiles.enumerated() {
            let made = (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            if index >= 5 || made < weekAgo { try? FileManager.default.removeItem(at: file) }
        }
    }

    // MARK: The report

    /// Everything a report would carry about this device and its server, as plain JSON the sender can read.
    @MainActor static func summary(store: AppStore) async -> [String: Any] {
        let info = Bundle.main.infoDictionary ?? [:]
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
        let receipt = Bundle.main.appStoreReceiptURL?.lastPathComponent
        var app: [String: Any] = [
            "name": info["CFBundleDisplayName"] as? String ?? "Hermit",
            "version": info["CFBundleShortVersionString"] as? String ?? "?",
            "build": info["CFBundleVersion"] as? String ?? "?",
            "from": receipt == "sandboxReceipt" ? "TestFlight" : "App Store or Xcode",
        ]
        #if DEBUG
        app["debug"] = true
        #endif
        let device: [String: Any] = [
            "kind": Device.name,
            "model": model,
            "system": "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
            "language": Locale.current.identifier,
            "lowPower": ProcessInfo.processInfo.isLowPowerModeEnabled,
            "textSize": UIApplication.shared.preferredContentSizeCategory.rawValue,
        ]
        var server: [String: Any] = [:]
        if store.isDemo {
            server["connection"] = "demo"
        } else if let host = URL(string: store.serverURL)?.host() {
            // How it's reached, never where.
            server["connection"] = host.hasSuffix(".ts.net") ? "Tailscale" : "own address"
            server["platform"] = Host.platform
            server["bots"] = store.pairedProfiles.count
            server["ownDeviceKey"] = store.hasDeviceKey
            server["proxySignIn"] = ProxyAuth.shared.signedInHost != nil
            server["proxyHeaders"] = ProxyAuth.shared.hasHeaders
            if let profile = store.pairedProfiles.first, let api = store.api(for: profile) {
                async let status = try? api.bridgeStatus()
                async let update = try? api.bridgeUpdate()
                let (bridge, versions) = await (status, update)
                server["hermes"] = bridge?.hermes?.version ?? "unknown"
                server["hermesCompatible"] = bridge?.hermes?.compatible
                server["bridge"] = versions?.installed ?? "unknown"
                server["bridgeLatest"] = versions?.latest
                server["reachable"] = bridge != nil
            }
        } else {
            server["connection"] = "not paired"
        }
        return ["app": app, "device": device, "server": server, "recentFailures": recentFailures,
                "crashReports": crashFiles.count, "made": ISO8601DateFormatter().string(from: .now)]
    }

    static func json(_ summary: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
    }
}

#if canImport(MetricKit)
/// Receives Apple's crash and hang reports, which arrive on a later launch, and keeps them for a report.
final class CrashCatcher: NSObject, MXMetricManagerSubscriber, Sendable {
    static let shared = CrashCatcher()

    func start() {
        MXMetricManager.shared.add(self)
        // Reports from before this launch, in case the last one ended before they were handed over.
        for payload in MXMetricManager.shared.pastDiagnosticPayloads { keep(payload) }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads { keep(payload) }
    }

    private func keep(_ payload: MXDiagnosticPayload) {
        let interesting = (payload.crashDiagnostics?.isEmpty == false) || (payload.hangDiagnostics?.isEmpty == false)
            || (payload.cpuExceptionDiagnostics?.isEmpty == false) || (payload.diskWriteExceptionDiagnostics?.isEmpty == false)
        guard interesting else { return }
        Diagnostics.saveDiagnostic(payload.jsonRepresentation(), at: payload.timeStampEnd)
    }
}
#endif
