import Foundation
import Testing
@testable import MomentTallyCore

/// The ordering rule the store enforces and the editors display (#394):
/// one function, so a draft the editor accepts is a write the store takes.
@Suite struct SpanOrderTests {
    let now = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func finishedSpanNeedsEndAtOrAfterStart() {
        #expect(TimeSpan.orderProblem(start: now, end: now.addingTimeInterval(60), now: now) == nil)
        #expect(TimeSpan.orderProblem(start: now, end: now, now: now) == nil)
        #expect(TimeSpan.orderProblem(start: now, end: now.addingTimeInterval(-1), now: now)
                == .endBeforeStart)
    }

    /// A finished span is judged only against itself: both ends in the
    /// future is a planned moment, not an inversion.
    @Test func finishedSpanMaySitInTheFuture() {
        let later = now.addingTimeInterval(86_400)
        #expect(TimeSpan.orderProblem(start: later, end: later.addingTimeInterval(60), now: now) == nil)
    }

    @Test func runningSpanStartsAtOrBeforeNow() {
        #expect(TimeSpan.orderProblem(start: now.addingTimeInterval(-3600), end: nil, now: now) == nil)
        #expect(TimeSpan.orderProblem(start: now, end: nil, now: now) == nil)
        #expect(TimeSpan.orderProblem(start: now.addingTimeInterval(TimeSpan.startGrace), end: nil, now: now)
                == nil)
        #expect(TimeSpan.orderProblem(start: now.addingTimeInterval(TimeSpan.startGrace + 1), end: nil, now: now)
                == .startInFuture)
    }
}
