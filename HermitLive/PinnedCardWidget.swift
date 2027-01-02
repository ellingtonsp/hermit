import AppIntents
import SwiftUI
import WidgetKit

/// A card you pinned from a chat. It shows the app's last saved copy, which follows the bot's newer card.
struct PinnedCardWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "PinnedCard", intent: PickPinnedCardIntent.self, provider: PinnedCardProvider()) { entry in
            UnlessLocked { PinnedCardView(card: entry.card) }
                .containerBackground(for: .widget) { Color(white: 0.07) }
        }
        .configurationDisplayName("Pinned Card")
        .description("A card from a bot, kept up to date.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .notForCarPlay()
    }
}

struct PinnedCardEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Card")
    static let defaultQuery = PinnedCardQuery()

    let id: String
    let title: String
    let botName: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)", subtitle: "\(botName)") }

    static var all: [PinnedCardEntity] {
        PinnedCard.load().reversed().map { PinnedCardEntity(id: $0.id, title: $0.title, botName: $0.botName) }
    }
}

struct PinnedCardQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [PinnedCardEntity] {
        // Still the card that was picked, without its name, while Hermit's lock is on.
        if WidgetLock.isOn { return identifiers.map { PinnedCardEntity(id: $0, title: "Card", botName: "Hermit is locked") } }
        return PinnedCardEntity.all.filter { identifiers.contains($0.id) }
    }
    func suggestedEntities() async throws -> [PinnedCardEntity] { PinnedCardEntity.all }
    func defaultResult() async -> PinnedCardEntity? { PinnedCardEntity.all.first }
}

struct PickPinnedCardIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Card"

    @Parameter(title: "Card") var card: PinnedCardEntity?
}

struct PinnedCardEntry: TimelineEntry {
    let date: Date
    let card: PinnedCard?
}

struct PinnedCardProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PinnedCardEntry { PinnedCardEntry(date: .now, card: .sample) }

    func snapshot(for configuration: PickPinnedCardIntent, in context: Context) async -> PinnedCardEntry {
        context.isPreview ? placeholder(in: context) : entry(configuration)
    }

    func timeline(for configuration: PickPinnedCardIntent, in context: Context) async -> Timeline<PinnedCardEntry> {
        // The app asks for a reload when a pinned card changes.
        Timeline(entries: [entry(configuration)], policy: .never)
    }

    /// The card picked, or the one pinned last when none is or the picked one was unpinned.
    private func entry(_ configuration: PickPinnedCardIntent) -> PinnedCardEntry {
        let cards = PinnedCard.load()
        return PinnedCardEntry(date: .now, card: cards.first { $0.id == configuration.card?.id } ?? cards.last)
    }
}

private struct PinnedCardView: View {
    @Environment(\.widgetFamily) private var family
    let card: PinnedCard?

    var body: some View {
        if let card {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Face(profile: card.profile, color: Color(hex: card.colorHex), size: 18)
                    Text(card.app ?? card.botName).font(.system(size: 11, weight: .medium)).foregroundStyle(.gray).lineLimit(1)
                    Spacer(minLength: 4)
                    if let status = card.status, family == .systemMedium {
                        Text(status).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(hex: card.colorHex)).lineLimit(1)
                    }
                }
                Text(card.title).font(.system(size: family == .systemSmall ? 14 : 16, weight: .semibold))
                    .foregroundStyle(.white).lineLimit(family == .systemSmall && !card.rows.isEmpty ? 1 : 2)
                if let status = card.status, family == .systemSmall {
                    Text(status).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(hex: card.colorHex)).lineLimit(1)
                }
                if let progress = card.progress {
                    ProgressView(value: progress).tint(Color(hex: card.colorHex))
                }
                content(card)
                Spacer(minLength: 0)
                (Text("Updated ") + Text(card.updated, style: .relative) + Text(" ago"))
                    .font(.system(size: 10)).foregroundStyle(.gray.opacity(0.7)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetURL(URL(string: "hermit://chat/\(card.profile)"))
        } else {
            VStack(spacing: 4) {
                Image(systemName: "pin").font(.system(size: 18)).foregroundStyle(.gray)
                Text("No card pinned").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                Text("Touch and hold a card in a chat, then Pin to Home Screen").font(.system(size: 11))
                    .foregroundStyle(.gray).multilineTextAlignment(.center)
            }
        }
    }

    @ViewBuilder private func content(_ card: PinnedCard) -> some View {
        let room = family == .systemSmall ? (card.progress == nil ? 3 : 2) : (card.progress == nil ? 4 : 3)
        if card.rows.isEmpty {
            if let body = card.body ?? card.subtitle {
                Text(body).font(.system(size: 12)).foregroundStyle(.gray).lineLimit(family == .systemSmall ? 4 : 3)
            }
        } else if family == .systemSmall {
            ForEach(Array(card.rows.prefix(room).enumerated()), id: \.offset) { _, row in line(row) }
        } else {
            // Two columns, filled down the left first.
            let rows = Array(card.rows.prefix(room * 2))
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 5) { ForEach(Array(rows.prefix(room).enumerated()), id: \.offset) { _, row in line(row) } }
                if rows.count > room {
                    VStack(spacing: 5) { ForEach(Array(rows.dropFirst(room).enumerated()), id: \.offset) { _, row in line(row) } }
                }
            }
        }
    }

    private func line(_ row: PinnedCard.Row) -> some View {
        HStack(spacing: 6) {
            Text(row.label).font(.system(size: 12)).foregroundStyle(.gray).lineLimit(1)
            Spacer(minLength: 2)
            Text(row.value).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint(row.tint) ?? .white).lineLimit(1)
        }
    }

    private func tint(_ name: String?) -> Color? {
        switch name {
        case "green": .green
        case "red": .red
        case "orange": .orange
        case "yellow": .yellow
        case "blue": .blue
        case "purple": .purple
        case "gray": .gray
        default: nil
        }
    }
}

extension PinnedCard {
    static let sample = PinnedCard(id: "sales/id:acme", profile: "sales", botName: "Sales", colorHex: "8FE3D6", app: "Deals",
                                   title: "Acme deal", subtitle: nil, status: "Negotiating", body: nil,
                                   rows: [.init(label: "Value", value: "$48,000"), .init(label: "Close", value: "Jan 14"),
                                          .init(label: "Owner", value: "Sales"), .init(label: "Risk", value: "Low", tint: "green")],
                                   progress: 0.6, updated: .now)
}
