import Foundation
import Observation
@preconcurrency import WhisperKit

/// A Whisper model the owner can download, from Argmax's Core ML builds of OpenAI's models
/// (huggingface.co/argmaxinc/whisperkit-coreml). Sizes are the download, measured from that repository.
struct WhisperModel: Identifiable, Sendable, Equatable {
    /// The model's folder in that repository.
    let id: String
    let title: String
    let detail: String
    let megabytes: Int

    /// All three are on Argmax's list for iPhone 15 Pro and later, and for Apple Silicon Macs.
    static let offered: [WhisperModel] = [
        WhisperModel(id: "openai_whisper-base", title: "Base", detail: "Quickest, fine for clear speech", megabytes: 147),
        WhisperModel(id: "openai_whisper-small", title: "Small", detail: "More accurate, a little slower", megabytes: 486),
        WhisperModel(id: "openai_whisper-large-v3-v20240930_626MB", title: "Large v3 Turbo",
                     detail: "Most accurate, and slowest to load. Compressed to fit a phone", megabytes: 627),
    ]

    static func named(_ id: String?) -> WhisperModel? { offered.first { $0.id == id } }

    var size: String {
        megabytes >= 1000 ? String(format: "%.1f GB", Double(megabytes) / 1000) : "\(megabytes) MB"
    }
}

/// The models on this device: downloading only when asked, kept where iCloud backups skip them, and deleted on
/// request. A model counts as installed once it has been downloaded and loaded once, which also fetches its
/// tokenizer and lets Core ML prepare it for this device, so dictation never waits on either.
@MainActor
@Observable
final class WhisperLibrary {
    static let shared = WhisperLibrary()
    static let chosenKey = "whisperModel"

    enum State: Equatable {
        case absent
        case downloading(Double)
        case preparing
        case installed
        case failed(String)
    }

    private(set) var states: [String: State] = [:]
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]

    init() { refresh() }

    /// Application Support, not Caches, so iOS doesn't clear a model to make room, but never backed up.
    nonisolated static var root: URL {
        URL.applicationSupportDirectory.appending(path: "Whisper", directoryHint: .isDirectory)
    }

    nonisolated static func folder(for id: String) -> URL {
        HubApiWrapper(downloadBase: root).localRepoLocation(HubApiWrapper.Repo(id: "argmaxinc/whisperkit-coreml"))
            .appending(path: id, directoryHint: .isDirectory)
    }

    private nonisolated static func readyMark(for id: String) -> URL { folder(for: id).appending(path: ".hermit-ready") }

    nonisolated static func isInstalled(_ id: String) -> Bool {
        FileManager.default.fileExists(atPath: readyMark(for: id).path)
    }

    var installed: [WhisperModel] { WhisperModel.offered.filter { states[$0.id] == .installed } }

    /// The model dictation uses: the one picked, or else the only one there is.
    var chosen: WhisperModel? {
        let picked = UserDefaults.standard.string(forKey: Self.chosenKey)
        return installed.first { $0.id == picked } ?? installed.first
    }

    func choose(_ model: WhisperModel) {
        UserDefaults.standard.set(model.id, forKey: Self.chosenKey)
        // Observers of `chosen` read the defaults, so a change to the states is what redraws them.
        states = states
    }

    func refresh() {
        for model in WhisperModel.offered where tasks[model.id] == nil {
            if Self.isInstalled(model.id) {
                states[model.id] = .installed
            } else if case .failed = states[model.id] {
                // Kept, so the reason stays on screen.
            } else {
                states[model.id] = .absent
            }
        }
    }

    func download(_ model: WhisperModel) {
        guard tasks[model.id] == nil, states[model.id] != .installed else { return }
        states[model.id] = .downloading(0)
        tasks[model.id] = Task {
            do {
                try Self.makeRoot()
                try Self.checkSpace(for: model)
                let folder = try await WhisperKit.download(variant: model.id, downloadBase: Self.root,
                                                            progressCallback: progressReporter(model.id))
                try Task.checkCancellation()
                states[model.id] = .preparing
                try await WhisperEngine.shared.prepare(folder: folder)
                // Deleted or stopped while it was being set up: it mustn't be marked installed.
                try Task.checkCancellation()
                FileManager.default.createFile(atPath: Self.readyMark(for: model.id).path, contents: Data())
                states[model.id] = .installed
                // The first one downloaded is the one used, until another is picked.
                if !Self.isInstalled(UserDefaults.standard.string(forKey: Self.chosenKey) ?? "") {
                    UserDefaults.standard.set(model.id, forKey: Self.chosenKey)
                }
            } catch {
                try? FileManager.default.removeItem(at: Self.folder(for: model.id))
                states[model.id] = Task.isCancelled || error is CancellationError ? .absent : .failed(Self.reason(error))
            }
            tasks[model.id] = nil
        }
    }

    func cancel(_ model: WhisperModel) {
        tasks[model.id]?.cancel()
    }

    func delete(_ model: WhisperModel) {
        tasks[model.id]?.cancel()
        Task { await WhisperEngine.shared.unload(folder: Self.folder(for: model.id)) }
        try? FileManager.default.removeItem(at: Self.folder(for: model.id))
        states[model.id] = .absent
        if installed.isEmpty {
            // Tokenizers and download notes go too, so nothing is left behind.
            try? FileManager.default.removeItem(at: Self.root)
        }
    }

    /// Set once on the folder, which covers everything inside it.
    private static func makeRoot() throws {
        var root = Self.root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
    }

    private static func checkSpace(for model: WhisperModel) throws {
        let free = (try? Self.root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? .max
        // Room for the model and for Core ML's prepared copy of it.
        if free < Int64(model.megabytes) * 2_000_000 {
            throw DictationFailure(message: "Not enough space. \(model.title) needs about \(model.size), twice over while it's set up.")
        }
    }

    private static func reason(_ error: Error) -> String {
        if let failure = error as? DictationFailure { return failure.message }
        if error is URLError { return "The download stopped. Check the connection and try again." }
        return "Couldn't set it up. Try again."
    }

    fileprivate func progressed(_ id: String, _ fraction: Double) {
        guard case .downloading = states[id] else { return }
        states[id] = .downloading(fraction)
    }
}

/// Defined outside the main actor, since the download reports from its own queue. See docs/ENGINEERING.md, Swift 6.
private func progressReporter(_ id: String) -> ProgressCallback {
    { progress in
        let fraction = progress.fractionCompleted
        Task { @MainActor in WhisperLibrary.shared.progressed(id, fraction) }
    }
}

/// Runs a downloaded model. One stays loaded between stretches and is let go after a few quiet minutes, since the
/// biggest takes most of a gigabyte of memory.
actor WhisperEngine {
    static let shared = WhisperEngine()
    static let idle: Duration = .seconds(180)

    private var kit: WhisperKit?
    private var loadedFolder: URL?
    /// One load at a time: a second caller waits for the first instead of loading the model twice.
    private var loading: Task<Void, Error>?
    private var loadingFolder: URL?
    private var lastUse = ContinuousClock.now
    /// While a stretch is being written out, the model is never let go.
    private var busy = 0

    /// Loads it once after downloading: fetches the tokenizer and lets Core ML prepare the model for this device,
    /// which takes a while the first time. Then lets it go again unless dictation is using it.
    func prepare(folder: URL) async throws {
        let wasLoaded = loadedFolder == folder
        try await load(folder: folder)
        if !wasLoaded { await unload(folder: folder) }
    }

    func load(folder: URL) async throws {
        lastUse = .now
        if kit != nil, loadedFolder == folder { return }
        if let loading, loadingFolder == folder { return try await loading.value }
        await unloadAny()
        let task = Task { try await self.install(folder: folder) }
        loading = task
        loadingFolder = folder
        defer {
            if loadingFolder == folder {
                loading = nil
                loadingFolder = nil
            }
        }
        try await task.value
    }

    private func install(folder: URL) async throws {
        let config = WhisperKitConfig(modelFolder: folder.path, tokenizerFolder: WhisperLibrary.root,
                                      verbose: false, logLevel: .none, prewarm: false, load: true, download: false)
        kit = try await WhisperKit(config)
        loadedFolder = folder
        scheduleUnload()
    }

    func unload(folder: URL) async {
        guard loadedFolder == folder else { return }
        await unloadAny()
    }

    private func unloadAny() async {
        guard let kit else { return }
        self.kit = nil
        loadedFolder = nil
        await kit.unloadModels()
    }

    /// 16 kHz mono samples, written out.
    func transcribe(_ samples: [Float], folder: URL) async throws -> String {
        busy += 1
        defer {
            busy -= 1
            lastUse = .now
            scheduleUnload()
        }
        try await load(folder: folder)
        guard let kit, loadedFolder == folder else { throw CancellationError() }
        let language = Self.language
        let options = DecodingOptions(task: .transcribe, language: language, temperatureFallbackCount: 3,
                                      usePrefillPrompt: language != nil, detectLanguage: language == nil,
                                      skipSpecialTokens: true, withoutTimestamps: true)
        let results = try await kit.transcribe(audioArray: samples, decodeOptions: options)
        return results.map(\.text).joined(separator: " ")
    }

    /// The device's language when Whisper knows it, so it isn't guessed from each short stretch.
    static var language: String? {
        guard let code = Locale.current.language.languageCode?.identifier, Constants.languageCodes.contains(code) else { return nil }
        return code
    }

    private func scheduleUnload() {
        Task {
            try? await Task.sleep(for: Self.idle)
            await unloadIfIdle()
        }
    }

    private func unloadIfIdle() async {
        guard let loadedFolder, busy == 0, ContinuousClock.now - lastUse >= Self.idle else { return }
        await unload(folder: loadedFolder)
    }

    /// Our own WAV: a 44-byte header, then 16-bit samples.
    static func samples(fromWAV wav: Data) -> [Float] {
        guard wav.count > 44 else { return [] }
        return wav.dropFirst(44).withUnsafeBytes { raw in
            raw.bindMemory(to: Int16.self).map { Float(Int16(littleEndian: $0)) / 32_768 }
        }
    }
}

/// Stretches written out by a Whisper model on this device.
struct WhisperTranscriber: StretchTranscriber {
    let model: WhisperModel
    /// On the device, so a look a second costs no network and no one else's computer.
    var writesAsYouSpeak: Bool { true }

    func prepare() async {
        try? await WhisperEngine.shared.load(folder: WhisperLibrary.folder(for: model.id))
    }

    func transcribe(_ wav: Data) async throws -> String {
        guard WhisperLibrary.isInstalled(model.id) else {
            throw DictationFailure(message: "The Whisper model was deleted, so dictation stopped.")
        }
        do {
            return try await WhisperEngine.shared.transcribe(WhisperEngine.samples(fromWAV: wav),
                                                             folder: WhisperLibrary.folder(for: model.id))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw DictationFailure(message: "Whisper couldn't write that out, so dictation stopped.")
        }
    }
}
