import Foundation

/// One tone miss. Sprint 8 (tone training) will persist these and drill them.
struct ToneErrorEvent: Sendable, Equatable {
    var hanzi: String
    var expectedTone: Int
    var heardTone: Int?
    var date: Date

    init(hanzi: String, expectedTone: Int, heardTone: Int? = nil, date: Date = .now) {
        self.hanzi = hanzi
        self.expectedTone = expectedTone
        self.heardTone = heardTone
        self.date = date
    }
}

/// Later tone-training sprints fill this in. Sprint 5 only needs the seam.
protocol ToneErrorTracking: Sendable {
    func record(_ event: ToneErrorEvent)
    func recentErrors() -> [ToneErrorEvent]
}

/// No-op tracker until tone training lands.
final class StubToneErrorTracker: ToneErrorTracking, Sendable {
    func record(_ event: ToneErrorEvent) {
        _ = event
    }

    func recentErrors() -> [ToneErrorEvent] {
        []
    }
}
