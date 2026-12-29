import SwiftUI

/// The places down the side of a wide window on iPad and Mac. Each shows its list in the middle column,
/// and what's opened from it on the right. On a phone they're buttons and sheets, as before.
enum HomePlace: String, CaseIterable, Identifiable {
    case chats, waiting, tidings, projects, routines

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chats: "Chats"
        case .waiting: "Waiting on You"
        case .tidings: "Tidings"
        case .projects: "Projects"
        case .routines: "Routines"
        }
    }

    /// One word, for a phone's bar.
    var short: String { self == .waiting ? "Waiting" : title }

    /// The places in a phone's bar, in order: Projects while it's on, Tidings while the computer has it.
    /// Routines stay under More, since five places and search crowd a phone.
    static func bar(projects: Bool, tidings: Bool) -> [HomePlace] {
        [.chats] + (projects ? [.projects] : []) + [.waiting] + (tidings ? [.tidings] : [])
    }

    /// The place a phone shows: the one picked, or the chats once that place has left the bar.
    static func shown(_ picked: HomePlace, among places: [HomePlace]) -> HomePlace {
        places.contains(picked) ? picked : .chats
    }

    /// A page of its own rather than a list to open things from.
    var isFeed: Bool { self == .waiting || self == .tidings || self == .routines }

    var symbol: String {
        switch self {
        case .chats: "bubble.left.and.bubble.right"
        case .waiting: "tray"
        case .tidings: "sparkles"
        case .projects: "circle.hexagongrid"
        case .routines: "clock.arrow.circlepath"
        }
    }
}

/// A project's or an area's page, opened beside its list.
enum PageRef: Hashable {
    case project(String)
    case area(String)
}

extension EnvironmentValues {
    /// Set when a page shows in a column of a wide window rather than in a sheet, so it has no close button.
    @Entry var inColumn = false
    /// Opens a project or area page in the right-hand column. Nil on a phone, where pages open as sheets.
    @Entry var openPage: ((PageRef) -> Void)? = nil
    /// In a window too narrow for the places, a page's title is the way to the others.
    @Entry var placeSwitcher: PlaceSwitcher? = nil
}

struct PlaceSwitcher {
    let place: Binding<HomePlace>
    let places: [HomePlace]
    /// Brings the places column back, where there's room for it.
    var showPlaces: (() -> Void)? = nil
}

/// A page's title: plain in a sheet or beside the places, a menu of places when they're folded away.
struct PlaceTitle: View {
    let title: String
    @Environment(\.placeSwitcher) private var switcher

    var body: some View {
        if let switcher {
            PlaceHeader(place: switcher.place, places: switcher.places, switcher: true, padded: false, showPlaces: switcher.showPlaces)
        } else {
            Text(title).font(.system(size: scaled(19)))
        }
    }
}

/// The places, with how much each holds, and Settings and New at the top.
struct PlacesSidebar: View {
    @Binding var place: HomePlace
    let places: [HomePlace]
    let count: (HomePlace) -> Int
    let dot: (HomePlace) -> Bool
    let settings: () -> Void
    let newBot: () -> Void
    let newSideChat: () -> Void
    let newProject: () -> Void
    let newGroup: () -> Void
    let more: () -> Void
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Button(action: settings) { InitialsBadge(name: store.userName, size: 36) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Settings")
                    .help("Settings")
                Spacer()
                GlassCircleButton(systemName: "ellipsis", label: "Routines, tools, connectors and usage", action: more)
                Menu {
                    Button("New Bot", systemImage: "sparkles", action: newBot)
                    Button("New Side Chat", systemImage: "bubble.left.and.bubble.right", action: newSideChat)
                    Button("New Group", systemImage: "person.3", action: newGroup)
                    if places.contains(.projects) { Button("New Project", systemImage: "circle.hexagongrid", action: newProject) }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: scaled(17), weight: .medium))
                        .foregroundStyle(Theme.primary)
                        .frame(width: 40, height: 40)
                        .glass(Circle())
                }
                .accessibilityLabel("New")
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 14)
            VStack(spacing: 2) {
                ForEach(Array(places.enumerated()), id: \.element) { index, item in
                    row(item, shortcut: index + 1)
                }
            }
            .padding(.horizontal, 8)
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.surface)
    }

    private func row(_ item: HomePlace, shortcut: Int) -> some View {
        let on = item == place
        let number = count(item)
        return Button {
            Haptics.tap()
            place = item
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.symbol)
                    .font(.system(size: scaled(15), weight: .medium))
                    .frame(width: 24)
                    .foregroundStyle(on ? Theme.primary : Theme.secondary)
                Text(item.title).font(.system(size: scaled(15), weight: on ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 4)
                if number > 0 {
                    Text("\(number)").font(.system(size: scaled(13), weight: .semibold)).monospacedDigit()
                        .foregroundStyle(Theme.secondary)
                } else if dot(item) {
                    Circle().fill(Theme.pill).frame(width: 8, height: 8).accessibilityLabel("New")
                }
            }
            .foregroundStyle(Theme.primary)
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(on ? Theme.fill : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // ⌘1, ⌘2…, as Mail and Finder number their sidebars.
        .keyboardShortcut(KeyEquivalent(Character(String(shortcut))), modifiers: .command)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityValue(number > 0 ? "\(number)" : "")
        .hoverEffect(.highlight)
    }
}

/// A column's title, and in a window too narrow for the places beside it, the way to the other places.
struct PlaceHeader: View {
    @Binding var place: HomePlace
    let places: [HomePlace]
    let switcher: Bool
    var padded = true
    var showPlaces: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
            if let showPlaces {
                GlassCircleButton(systemName: "sidebar.left", label: "Show places", action: showPlaces)
            }
            if switcher {
                Menu {
                    Picker("Place", selection: $place) {
                        ForEach(places) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(place.title).font(.system(size: scaled(19), weight: .semibold))
                        Image(systemName: "chevron.down").font(.system(size: scaled(12), weight: .bold))
                            .foregroundStyle(Theme.secondary)
                    }
                    .foregroundStyle(Theme.primary)
                }
                .accessibilityLabel("\(place.title). Choose a place")
            } else {
                Text(place.title).font(.system(size: scaled(19), weight: .semibold))
            }
            Spacer()
        }
        .padding(.horizontal, padded ? 20 : 0)
        .padding(.top, padded ? 10 : 0)
        .padding(.bottom, padded ? 4 : 0)
    }
}
