import Foundation

/// A finished phone call: when, how long, and what each side said. Kept on the Mac.
struct CallRecord: Codable, Equatable, Sendable {
    struct Line: Codable, Equatable, Hashable, Sendable {
        var who: String
        var text: String
    }

    var session: String
    var started: Double
    var seconds: Int
    var lines: [Line]

    var startedAt: Date { Date(timeIntervalSince1970: started) }

    var length: String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// Calls go where they happened: before the first line that came after the call began.
    static func merge(_ calls: [CallRecord], into lines: [ChatLine], times: [String: Double]) -> [ChatLine] {
        guard !calls.isEmpty else { return lines }
        var result: [ChatLine] = []
        var pending = calls.sorted { $0.started < $1.started }
        for line in lines {
            while let call = pending.first, let time = times[line.id], time > call.started {
                result.append(ChatLine(id: "call-\(Int(call.started))", kind: .call(call)))
                pending.removeFirst()
            }
            result.append(line)
        }
        result += pending.map { ChatLine(id: "call-\(Int($0.started))", kind: .call($0)) }
        return result
    }
}

struct CallList: Decodable, Sendable { let calls: [CallRecord] }
