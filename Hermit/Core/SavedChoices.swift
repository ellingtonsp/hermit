import Foundation

/// Settings the computer keeps, changed here at once and saved one at a time, in the order they were made.
/// What shows is always the computer's last word with the changes still waiting on top, so an early answer can't undo
/// a later tap, and a save that fails takes back only itself.
@MainActor @Observable
final class SavedChoices<Value> {
    private struct Change {
        let apply: (inout Value) -> Void
        let save: @MainActor (Value) async throws -> Value
    }

    private(set) var shown: Value?
    /// Why the last save failed, until the next change.
    var problem: String?
    private var waiting: [Change] = []
    @ObservationIgnored private var saved: Value?
    @ObservationIgnored private var changes = 0

    var isSaving: Bool { !waiting.isEmpty }

    /// Takes what the computer has, unless something changed here while it was being read.
    func read(_ fetch: @MainActor () async throws -> Value) async throws {
        let before = changes, wasSaving = isSaving
        let latest = try await fetch()
        guard saved == nil || (!wasSaving && before == changes) else { return }
        saved = latest
        show()
    }

    /// `save` is given the settings as they'll be, built on what the computer last confirmed, and answers with what it kept.
    func change(_ apply: @escaping (inout Value) -> Void, save: @escaping @MainActor (Value) async throws -> Value) {
        guard saved != nil else { return }
        changes += 1
        problem = nil
        waiting.append(Change(apply: apply, save: save))
        show()
        if waiting.count == 1 { Task { await saveWaiting() } }
    }

    private func saveWaiting() async {
        while let next = waiting.first, var value = saved {
            next.apply(&value)
            do { saved = try await next.save(value) } catch { problem = AppStore.friendly(error) }
            waiting.removeFirst()
            show()
        }
    }

    private func show() {
        shown = saved.map { saved in waiting.reduce(into: saved) { $1.apply(&$0) } }
    }
}
