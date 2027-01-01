import Foundation

/// End-of-utterance detection from recognizer partials, finals, and silence.
struct TurnTaking: Sendable {
    var silenceTimeout: Duration
    private(set) var committed = ""
    private(set) var partial = ""
    private var lastVoiceAt: ContinuousClock.Instant?
    private var heardSpeech = false

    init(silenceTimeout: Duration = .milliseconds(900)) {
        self.silenceTimeout = silenceTimeout
    }

    var currentText: String {
        Self.join(committed, partial)
    }

    mutating func apply(_ event: RecognitionEvent, now: ContinuousClock.Instant = .now) -> String? {
        switch event {
        case .partial(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            partial = trimmed
            if !trimmed.isEmpty {
                heardSpeech = true
                lastVoiceAt = now
            }
            return nil
        case .finalized(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                committed = Self.join(committed, trimmed)
                heardSpeech = true
                lastVoiceAt = now
            }
            partial = ""
            return nil
        case .restarted:
            if !partial.isEmpty {
                committed = Self.join(committed, partial)
                partial = ""
            }
            return nil
        case .failed:
            return emitIfReady(force: true)
        }
    }

    mutating func tick(now: ContinuousClock.Instant = .now) -> String? {
        guard heardSpeech, let lastVoiceAt else { return nil }
        guard lastVoiceAt.duration(to: now) >= silenceTimeout else { return nil }
        return emitIfReady(force: true)
    }

    mutating func reset() {
        committed = ""
        partial = ""
        lastVoiceAt = nil
        heardSpeech = false
    }

    private mutating func emitIfReady(force: Bool) -> String? {
        let text = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard force, !text.isEmpty else { return nil }
        reset()
        return text
    }

    static func join(_ left: String, _ right: String) -> String {
        let a = left.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = right.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        if a.hasSuffix(b) { return a }
        if b.hasPrefix(a) { return b }
        let needsSpace = Self.needsSpace(between: a, and: b)
        return needsSpace ? a + " " + b : a + b
    }

    private static func needsSpace(between left: String, and right: String) -> Bool {
        guard let last = left.last, let first = right.first else { return false }
        return last.isASCII && first.isASCII && last.isLetter && first.isLetter
    }
}
