import Foundation
import Testing
@testable import Hermit

@MainActor
@Suite struct InviteCardTests {
    @Test(arguments: [
        ("sam@example.com", "", "sam@example.com", false),
        ("  sam@example.com  ", "", "sam@example.com", false),
        ("Sam Lee <sam@example.com>", "Sam Lee", "sam@example.com", false),
        ("\"Sam Lee\" <sam@example.com>", "Sam Lee", "sam@example.com", false),
        ("Sam Lee", "Sam Lee", "", true),
        ("Sam <not an address>", "Sam <not an address>", "", true),
    ])
    func aGuestIsReadAsTheBotWroteIt(text: String, name: String, email: String, asked: Bool) {
        let guest = InviteCardBody.guest(text)
        #expect(guest.name == name)
        #expect(guest.email == email)
        #expect(guest.asked == asked)
    }

    @Test func anAddressIsCheckedWithoutItsSpaces() {
        #expect(InviteCardBody.isEmail("sam@example.com "))
        #expect(InviteCardBody.isEmail("sam@gmail.c"))
        #expect(!InviteCardBody.isEmail("sam@example"))
        #expect(!InviteCardBody.isEmail("sam lee@example.com"))
        #expect(!InviteCardBody.isEmail(""))
    }

    @Test func eachGuestIsInvitedOnce() {
        let guests = ["Sam@Example.com", "sam@example.com ", "lee@example.com", "Pat", "pat"].map(InviteCardBody.guest)
        #expect(InviteCardBody.addresses(guests) == ["Sam@Example.com", "lee@example.com"])
        #expect(InviteCardBody.unique(guests).count == 3)
        #expect(InviteCardBody.addresses([]) == [])
    }

    /// New York, where the clocks went forward on 14 March 2027, so that day was 23 hours long.
    private var newYork: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func day(_ month: Int, _ day: Int, hour: Int = 0) -> Date {
        newYork.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour))!
    }

    @Test func anAllDayEventEndsOnItsLastDay() {
        // Ending the next midnight is the day itself, even on the day the clocks change.
        #expect(InviteCardBody.lastDay(start: day(3, 14), end: day(3, 15), calendar: newYork) == day(3, 14))
        #expect(InviteCardBody.lastDay(start: day(6, 1), end: day(6, 2), calendar: newYork) == day(6, 1))
        // Several days.
        #expect(InviteCardBody.lastDay(start: day(3, 13), end: day(3, 16), calendar: newYork) == day(3, 15))
        // An end with a time is on the day of that time.
        #expect(InviteCardBody.lastDay(start: day(3, 13), end: day(3, 15, hour: 10), calendar: newYork) == day(3, 15))
        // A last day given as the first day, or before it, is one day.
        #expect(InviteCardBody.lastDay(start: day(3, 14), end: day(3, 14), calendar: newYork) == day(3, 14))
        #expect(InviteCardBody.lastDay(start: day(3, 14), end: day(3, 10), calendar: newYork) == day(3, 14))
    }

    @Test func aMeetingShowsTheEndsDayOnlyWhenItsAnotherDay() {
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(year: 2027, month: 6, day: 4, hour: 23))!
        let midnight = calendar.date(byAdding: .hour, value: 1, to: start)!
        let late = calendar.date(byAdding: .hour, value: 2, to: start)!
        let plain = { (date: Date) in date.formatted(date: .omitted, time: .shortened) }
        #expect(InviteCardBody.endTime(start: start, end: midnight) == plain(midnight))
        #expect(InviteCardBody.endTime(start: start, end: late) != plain(late))
        #expect(InviteCardBody.times(start: start, end: start, allDay: true) == "All day")
        #expect(InviteCardBody.times(start: start, end: late, allDay: true) != "All day")
    }
}
