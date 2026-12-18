// Apple-only (#85): these tests exercise the app layer in MomentTallyKit,
// which (like the SwiftUI beneath it) does not exist on Linux.
#if canImport(MomentTallyKit)
import Foundation
import Testing
@testable import MomentTallyKit
@testable import MomentTallyCore

/// The clock every surface spells times in (#393): 24-hour in every
/// locale, even one whose own cycle is 12-hour.
@Suite struct ClockFormatTests {

    /// `hour:minute` today in UTC, formatted with `TimeSpan.clock` for
    /// `locale` in UTC, so the host's zone cannot move the hour.
    private func clock(_ hour: Int, _ minute: Int, _ locale: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(from: DateComponents(
            year: 2026, month: 12, day: 15, hour: hour, minute: minute))!
        var style = TimeSpan.clock(in: Locale(identifier: locale))
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    @Test func twelveHourLocaleReadsTwentyFourHour() {
        #expect(clock(13, 27, "en_US") == "13:27")
        #expect(clock(0, 5, "en_US") == "00:05")
        #expect(clock(12, 12, "en_US") == "12:12")
    }

    @Test func twentyFourHourLocalesStayTwentyFourHour() {
        #expect(clock(13, 27, "en_GB") == "13:27")
        #expect(clock(13, 27, "de_DE") == "13:27")
        #expect(clock(9, 3, "de_DE") == "09:03")
    }
}
#endif
