import Foundation
import HealthKit

/// Apple Health, read on this device for Watching: a plain line for each of the last seven days, the week's
/// workouts and the latest weight. Read-only, and only what's listed in `kinds`. The Mac keeps the lines while
/// Health is on there, for Tidings and for the bots the owner names.
@MainActor
final class HealthSummary {
    static let shared = HealthSummary()

    private let store = HKHealthStore()
    private var observing = false

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private static let quantities: [HKQuantityTypeIdentifier] = [
        .stepCount, .appleExerciseTime, .activeEnergyBurned, .restingHeartRate, .heartRateVariabilitySDNN, .bodyMass,
    ]

    private static var kinds: Set<HKObjectType> {
        var kinds: Set<HKObjectType> = Set(quantities.map { HKQuantityType($0) })
        kinds.insert(HKCategoryType(.sleepAnalysis))
        kinds.insert(HKCategoryType(.mindfulSession))
        kinds.insert(HKObjectType.workoutType())
        return kinds
    }

    /// Asks once. Health never says whether reading was allowed, so this only reports that the sheet was shown.
    func requestAccess() async -> Bool {
        guard Self.isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: [], read: Self.kinds)
            return true
        } catch {
            return false
        }
    }

    /// Wakes the app when a workout or a night's sleep is saved, so the Mac hears within the hour rather than the
    /// next time Hermit opens. Started at launch while Health is on, since Health only wakes an app that asked.
    func observe(_ changed: @escaping @MainActor () async -> Void) {
        guard Self.isAvailable, !observing else { return }
        observing = true
        for (kind, frequency) in [(HKObjectType.workoutType() as HKSampleType, HKUpdateFrequency.immediate),
                                  (HKCategoryType(.sleepAnalysis), .hourly)] {
            let query = HKObserverQuery(sampleType: kind, predicate: nil) { _, completion, error in
                nonisolated(unsafe) let finish = completion
                guard error == nil else { return finish() }
                Task { @MainActor in
                    await changed()
                    finish()
                }
            }
            store.execute(query)
            store.enableBackgroundDelivery(for: kind, frequency: frequency) { _, _ in }
        }
    }

    func stopObserving() {
        guard observing else { return }
        observing = false
        store.disableAllBackgroundDelivery { _, _ in }
    }

    /// The lines the Mac keeps, oldest day first. Empty when nothing could be read.
    func lines(days: Int = 7, now: Date = .now) async -> [String] {
        guard Self.isAvailable else { return [] }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -(days - 1), to: today) else { return [] }
        let span = DateInterval(start: start, end: now)

        async let steps = daily(.stepCount, .count(), sum: true, span)
        async let exercise = daily(.appleExerciseTime, .minute(), sum: true, span)
        async let energy = daily(.activeEnergyBurned, .kilocalorie(), sum: true, span)
        async let resting = daily(.restingHeartRate, HKUnit.count().unitDivided(by: .minute()), sum: false, span)
        async let variability = daily(.heartRateVariabilitySDNN, .secondUnit(with: .milli), sum: false, span)
        // A night counts for the day it ends on, so the evening before the first day is read too.
        async let sleep = asleep(DateInterval(start: start.addingTimeInterval(-12 * 3600), end: now))
        async let mindful = minutes(of: HKCategoryType(.mindfulSession), span) { _ in true }
        async let workouts = workoutLines(span)
        async let weight = latestWeight()

        let (stepsByDay, exerciseByDay, energyByDay, restingByDay, variabilityByDay) = await (steps, exercise, energy, resting, variability)
        let (sleepByDay, mindfulByDay) = await (sleep, mindful)
        var lines: [String] = []
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            var parts: [String] = []
            if let value = sleepByDay[day], value >= 30 { parts.append("slept " + Self.duration(minutes: value)) }
            if let value = stepsByDay[day], value > 0 { parts.append("\(Self.number(value)) steps") }
            if let value = exerciseByDay[day], value >= 1 { parts.append("\(Int(value)) min exercise") }
            if let value = energyByDay[day], value >= 1 { parts.append("\(Self.number(value)) active kcal") }
            if let value = restingByDay[day] { parts.append("resting heart rate \(Int(value.rounded()))") }
            if let value = variabilityByDay[day] { parts.append("HRV \(Int(value.rounded())) ms") }
            if let value = mindfulByDay[day], value >= 1 { parts.append("\(Int(value)) min mindful") }
            guard !parts.isEmpty else { continue }
            let label = calendar.isDate(day, inSameDayAs: today) ? Self.dayLabel(day) + " (today, so far)" : Self.dayLabel(day)
            lines.append(label + ": " + parts.joined(separator: ", "))
        }
        lines += await workouts
        if let weight = await weight { lines.append(weight) }
        return lines
    }

    // MARK: Reading

    private func daily(_ identifier: HKQuantityTypeIdentifier, _ unit: HKUnit, sum: Bool, _ span: DateInterval) async -> [Date: Double] {
        let type = HKQuantityType(identifier)
        let predicate = HKQuery.predicateForSamples(withStart: span.start, end: span.end)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: HKSamplePredicate.quantitySample(type: type, predicate: predicate),
            options: sum ? .cumulativeSum : .discreteAverage,
            anchorDate: Calendar.current.startOfDay(for: span.start),
            intervalComponents: DateComponents(day: 1))
        guard let collection = try? await descriptor.result(for: store) else { return [:] }
        var values: [Date: Double] = [:]
        collection.enumerateStatistics(from: span.start, to: span.end) { statistics, _ in
            let quantity = sum ? statistics.sumQuantity() : statistics.averageQuantity()
            if let quantity { values[Calendar.current.startOfDay(for: statistics.startDate)] = quantity.doubleValue(for: unit) }
        }
        return values
    }

    /// Minutes asleep for each day a night ended on. A watch and a phone often both record a night, so the
    /// intervals are merged before they're added up rather than counted twice.
    private func asleep(_ span: DateInterval) async -> [Date: Double] {
        let asleep: Set<Int> = [HKCategoryValueSleepAnalysis.asleepCore.rawValue, HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
                                HKCategoryValueSleepAnalysis.asleepREM.rawValue, HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue]
        return await minutes(of: HKCategoryType(.sleepAnalysis), span) { asleep.contains($0.value) }
    }

    private func minutes(of type: HKCategoryType, _ span: DateInterval, where keep: @escaping (HKCategorySample) -> Bool) async -> [Date: Double] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: type, predicate: HKQuery.predicateForSamples(withStart: span.start, end: span.end))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await descriptor.result(for: store) else { return [:] }
        var merged: [DateInterval] = []
        for sample in samples where keep(sample) && sample.endDate > sample.startDate {
            if let last = merged.last, sample.startDate <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, sample.endDate))
            } else {
                merged.append(DateInterval(start: sample.startDate, end: sample.endDate))
            }
        }
        var byDay: [Date: Double] = [:]
        for interval in merged {
            byDay[Calendar.current.startOfDay(for: interval.end), default: 0] += interval.duration / 60
        }
        return byDay
    }

    private func workoutLines(_ span: DateInterval) async -> [String] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: span.start, end: span.end))],
            sortDescriptors: [SortDescriptor(\.startDate)], limit: 30)
        guard let workouts = try? await descriptor.result(for: store) else { return [] }
        let metric = Locale.current.measurementSystem != .us
        return workouts.map { workout in
            var parts = [Self.activityName(workout.workoutActivityType), Self.duration(minutes: workout.duration / 60)]
            if let distance = workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()
                ?? workout.statistics(for: HKQuantityType(.distanceCycling))?.sumQuantity()
                ?? workout.statistics(for: HKQuantityType(.distanceSwimming))?.sumQuantity() {
                let value = distance.doubleValue(for: metric ? .meterUnit(with: .kilo) : .mile())
                if value >= 0.05 { parts.append(String(format: "%.1f %@", value, metric ? "km" : "mi")) }
            }
            if let energy = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()),
               energy >= 1 {
                parts.append("\(Self.number(energy)) kcal")
            }
            if let heart = workout.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?
                .doubleValue(for: HKUnit.count().unitDivided(by: .minute())) {
                parts.append("average heart rate \(Int(heart.rounded()))")
            }
            return "\(Self.dayLabel(workout.startDate)) \(workout.startDate.formatted(date: .omitted, time: .shortened)) workout: "
                + parts.joined(separator: ", ")
        }
    }

    private func latestWeight() async -> String? {
        let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.bodyMass))],
                                                 sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1)
        guard let sample = try? await descriptor.result(for: store).first,
              Date.now.timeIntervalSince(sample.startDate) < 60 * 86400 else { return nil }
        let metric = Locale.current.measurementSystem != .us
        let value = sample.quantity.doubleValue(for: metric ? .gramUnit(with: .kilo) : .pound())
        return String(format: "Latest weight: %.1f %@, on %@", value, metric ? "kg" : "lb", Self.dayLabel(sample.startDate))
    }

    // MARK: Words

    static func dayLabel(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    static func duration(minutes: Double) -> String {
        let total = Int(minutes.rounded())
        return total >= 60 ? "\(total / 60)h \(total % 60)m" : "\(total) min"
    }

    static func number(_ value: Double) -> String {
        Int(value.rounded()).formatted(.number)
    }

    static func activityName(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: "Run"
        case .walking: "Walk"
        case .cycling: "Ride"
        case .swimming: "Swim"
        case .hiking: "Hike"
        case .yoga: "Yoga"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Strength training"
        case .highIntensityIntervalTraining: "HIIT"
        case .rowing: "Row"
        case .elliptical: "Elliptical"
        case .stairClimbing: "Stairs"
        case .coreTraining: "Core training"
        case .pilates: "Pilates"
        case .dance, .cardioDance, .socialDance: "Dance"
        case .tennis: "Tennis"
        case .pickleball: "Pickleball"
        case .golf: "Golf"
        case .soccer: "Soccer"
        case .basketball: "Basketball"
        case .crossTraining: "Cross training"
        case .mindAndBody: "Mind and body"
        case .cooldown: "Cooldown"
        default: "Workout"
        }
    }
}
