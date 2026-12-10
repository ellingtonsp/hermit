import CoreLocation
import Foundation

/// Places the owner saves on this device, such as Home or the gym, and when they arrive at or leave one. The
/// device watches only these circles, through Core Location's region monitoring, so it learns "arrived at Home"
/// and never a trail of where they go. Events wait here until the Mac has them.
@MainActor
@Observable
final class Places {
    static let shared = Places()

    struct Place: Codable, Equatable, Identifiable, Sendable {
        var id = UUID()
        var name: String
        var latitude: Double
        var longitude: Double
        var radius: Double = 150
    }

    struct Event: Codable, Equatable, Sendable {
        let at: Date
        let place: String
        /// "arrived" or "left".
        let kind: String
    }

    private(set) var saved: [Place] = []
    private(set) var authorization: CLAuthorizationStatus = .notDetermined

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let delegate = RegionDelegate()
    @ObservationIgnored private var watching = false
    /// Called with nothing when an event is waiting, so the store can send it.
    @ObservationIgnored var onEvent: (@MainActor () async -> Void)?

    private static let savedKey = "places.saved"
    private static let pendingKey = "places.pending"
    private static let statesKey = "places.states"
    /// Region monitoring's limit is twenty per app, and Hermit needs no more.
    static let maxPlaces = 20

    /// Region monitoring is for a device that moves around.
    static var isAvailable: Bool {
        #if targetEnvironment(macCatalyst)
        false
        #else
        true
        #endif
    }

    init() {
        if let data = defaults.data(forKey: Self.savedKey), let places = try? JSONDecoder().decode([Place].self, from: data) {
            saved = places
        }
        authorization = manager.authorizationStatus
        manager.delegate = delegate
    }

    var canWatch: Bool { authorization == .authorizedAlways }

    /// False where Core Location can't watch regions at all, such as the simulator.
    var canMonitor: Bool { CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) }

    /// Asks for "Always", which region monitoring needs to notice arriving while Hermit is closed. iOS asks for
    /// "While Using" first, then offers Always later on its own.
    func requestAccess() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.requestAlwaysAuthorization()
        Task {
            try? await Task.sleep(for: .seconds(1))
            authorization = manager.authorizationStatus
        }
    }

    func refreshAuthorization() {
        authorization = manager.authorizationStatus
    }

    /// Where the device is now, once, for saving a place. Gives up after twenty seconds indoors with no fix.
    func here() async -> CLLocationCoordinate2D? {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        return await withTaskGroup(of: CLLocationCoordinate2D?.self) { group in
            group.addTask { await Self.firstFix() }
            group.addTask {
                try? await Task.sleep(for: .seconds(20))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private nonisolated static func firstFix() async -> CLLocationCoordinate2D? {
        do {
            for try await update in CLLocationUpdate.liveUpdates() {
                if let location = update.location, location.horizontalAccuracy >= 0, location.horizontalAccuracy < 200 {
                    return location.coordinate
                }
                if update.authorizationDenied || update.authorizationDeniedGlobally { return nil }
            }
        } catch {}
        return nil
    }

    func add(_ name: String, at coordinate: CLLocationCoordinate2D) async {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, saved.count < Self.maxPlaces else { return }
        let place = Place(name: String(name.prefix(60)), latitude: coordinate.latitude, longitude: coordinate.longitude)
        saved.append(place)
        save()
        if watching { watch(place) }
    }

    func remove(_ place: Place) async {
        saved.removeAll { $0.id == place.id }
        save()
        var states = self.states
        states[place.id.uuidString] = nil
        defaults.set(states, forKey: Self.statesKey)
        for region in manager.monitoredRegions where region.identifier == place.id.uuidString {
            manager.stopMonitoring(for: region)
        }
    }

    /// Starts watching the saved places. Called at launch: Core Location relaunches Hermit in the background for
    /// a crossing and tells the delegate set here.
    func start() async {
        manager.delegate = delegate
        guard Self.isAvailable, Integrations.isOn(Integrations.places, default: false), canWatch,
              CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        watching = true
        let wanted = Set(saved.map(\.id.uuidString))
        for region in manager.monitoredRegions where !wanted.contains(region.identifier) {
            manager.stopMonitoring(for: region)
        }
        for place in saved { watch(place) }
    }

    /// Stops watching and forgets anything not yet sent.
    func stop() async {
        watching = false
        for region in manager.monitoredRegions { manager.stopMonitoring(for: region) }
        defaults.removeObject(forKey: Self.pendingKey)
        defaults.removeObject(forKey: Self.statesKey)
    }

    private func watch(_ place: Place) {
        let region = CLCircularRegion(center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
                                      radius: min(place.radius, manager.maximumRegionMonitoringDistance),
                                      identifier: place.id.uuidString)
        region.notifyOnEntry = true
        region.notifyOnExit = true
        manager.startMonitoring(for: region)
        // Learns which side it's on now, so the first crossing is known as one.
        manager.requestState(for: region)
    }

    private var states: [String: String] { defaults.dictionary(forKey: Self.statesKey) as? [String: String] ?? [:] }

    /// A change of side is an event. The first side a place reports is only noted: adding Home while at home
    /// isn't arriving there.
    fileprivate func heard(_ identifier: String, inside: Bool, at date: Date) async {
        guard let place = saved.first(where: { $0.id.uuidString == identifier }) else { return }
        let now = inside ? "inside" : "outside"
        var states = self.states
        let before = states[identifier]
        states[identifier] = now
        defaults.set(states, forKey: Self.statesKey)
        guard let before, before != now else { return }
        pending.append(Event(at: date, place: place.name, kind: inside ? "arrived" : "left"))
        await onEvent?()
    }

    /// Events the Mac doesn't have yet, oldest first.
    var pending: [Event] {
        get {
            guard let data = defaults.data(forKey: Self.pendingKey) else { return [] }
            return (try? JSONDecoder().decode([Event].self, from: data)) ?? []
        }
        set {
            defaults.set(try? JSONEncoder().encode(Array(newValue.suffix(60))), forKey: Self.pendingKey)
        }
    }

    func sent(_ events: [Event]) {
        pending.removeAll { events.contains($0) }
    }

    /// Where the owner is, by their saved places' last states. Nil when at none of them.
    var current: String? {
        let inside = states.filter { $0.value == "inside" }.keys
        return saved.first { inside.contains($0.id.uuidString) }?.name
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(saved), forKey: Self.savedKey)
    }
}

/// Core Location's callbacks for saved places. Kept apart from `Places` so that can stay observable and on the
/// main actor; the manager calls in on the main thread, where it was made.
private final class RegionDelegate: NSObject, CLLocationManagerDelegate {
    func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        guard state != .unknown else { return }
        let identifier = region.identifier, inside = state == .inside
        Task { @MainActor in await Places.shared.heard(identifier, inside: inside, at: .now) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in Places.shared.refreshAuthorization() }
    }
}
