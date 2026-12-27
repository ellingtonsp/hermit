import Foundation
import Testing
@testable import Hermit

@MainActor
@Suite struct WelcomeTests {
    private func fresh() -> (Welcome, UserDefaults) {
        let defaults = UserDefaults(suiteName: "welcome-\(UUID().uuidString)")!
        return (Welcome(defaults: defaults), defaults)
    }

    private let asked = Date(timeIntervalSince1970: 1_000_000)
    private func card(_ id: String) -> InboxState.Need { .init(kind: "card", title: "A card", card: id) }

    @Test func carriesOnWhereItStopped() {
        let (welcome, defaults) = fresh()
        welcome.begin()
        welcome.words = "Unhappy customers"
        welcome.advance()
        let again = Welcome(defaults: defaults)
        #expect(again.step == .look)
        #expect(again.words == "Unhappy customers")
        #expect(again.isWaitingToShow)
        again.show()
        again.postpone()
        #expect(!Welcome(defaults: defaults).isWaitingToShow)
        #expect(Welcome(defaults: defaults).step == .look)
    }

    @Test func finishingOffersTheGuideAndNeverStartsAgain() {
        let (welcome, defaults) = fresh()
        welcome.begin()
        Welcome.Step.allCases.forEach { _ in welcome.advance() }
        #expect(welcome.step == nil)
        #expect(welcome.offersGuide)
        welcome.begin()
        #expect(welcome.step == nil)
        #expect(Welcome(defaults: defaults).finished)
    }

    @Test func leavingOffersNothing() {
        let (welcome, _) = fresh()
        welcome.begin()
        welcome.leave()
        #expect(welcome.step == nil && !welcome.offersGuide)
    }

    @Test func notificationsWaitForTheirStepUnlessPutAway() {
        let (welcome, _) = fresh()
        #expect(!welcome.holdsNotifications)
        welcome.begin()
        #expect(welcome.holdsNotifications)
        welcome.postpone()
        #expect(!welcome.holdsNotifications)
        welcome.begin()
        welcome.advance()
        welcome.advance()
        #expect(welcome.step == .rhythm && welcome.holdsNotifications)
        welcome.advance()
        #expect(!welcome.holdsNotifications)
    }

    @Test func onlyACardThatCameAfterAskingCounts() {
        let (welcome, _) = fresh()
        #expect(welcome.look(needs: [card("old")], busy: false) == .ready)
        welcome.asked(alreadyWaiting: [card("old")], at: asked)
        #expect(welcome.look(needs: [card("old")], busy: true, now: asked + 60) == .looking)
        #expect(welcome.look(needs: [card("old"), card("new")], busy: true, now: asked + 60) == .found(card("new")))
        // A turn takes a moment to show as running.
        #expect(welcome.look(needs: [], busy: false, now: asked + 5) == .looking)
        #expect(welcome.look(needs: [], busy: false, now: asked + 60) == .nothing)
    }

    @Test func answeringTheCardMovesOn() {
        let (welcome, _) = fresh()
        welcome.begin()
        welcome.advance()
        welcome.asked(alreadyWaiting: [], at: asked)
        welcome.follow(needs: [])
        #expect(welcome.step == .look)
        welcome.follow(needs: [card("new")])
        #expect(welcome.step == .look)
        welcome.follow(needs: [])
        #expect(welcome.step == .rhythm)
    }

    @Test func theRequestSaysWhatMattersAndContactsNoOne() {
        let request = Welcome.request(words: "  Bills and renewals ")
        #expect(request.contains("What matters to me: Bills and renewals\n"))
        #expect(request.contains("contact no one"))
        #expect(Welcome.request(words: " ").contains("I haven't said yet."))
    }

    @Test func aFeatureTheComputerHasntAllowedNeedsAStep() {
        #expect(GetMoreView.Status.of(on: true, allowed: false) == .needsComputer)
        #expect(GetMoreView.Status.of(on: true, allowed: nil) == .on)
        #expect(GetMoreView.Status.of(on: false, allowed: true) == .ready)
    }

    @Test func theNextBriefSkipsTheWeekend() throws {
        // In this device's time zone, which the words are written in.
        let calendar = Calendar(identifier: .gregorian)
        // A Friday at 9:00, after that day's brief.
        let friday = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 8, hour: 9)))
        let time = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 8, hour: 7, minute: 30)))
        let weekday = try #require(MorningBrief.next(time: time, weekdaysOnly: true, after: friday, calendar: calendar))
        #expect(calendar.dateComponents([.day, .hour, .minute], from: weekday) == DateComponents(day: 11, hour: 7, minute: 30))
        let daily = try #require(MorningBrief.next(time: time, weekdaysOnly: false, after: friday, calendar: calendar))
        #expect(calendar.component(.day, from: daily) == 9)
        #expect(MorningBrief.words(for: daily, now: friday, calendar: calendar).hasPrefix("tomorrow at "))
        #expect(MorningBrief.words(for: weekday, now: friday, calendar: calendar).hasPrefix("Monday at "))
    }
}
