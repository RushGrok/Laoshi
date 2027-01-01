import Foundation
import os

/// Lightweight Instruments markers. Filter on subsystem `com.example.laoshi`.
enum RuntimeSignpost {
    static let logger = Logger(subsystem: "com.example.laoshi", category: "runtime")
    static let signposter = OSSignposter(subsystem: "com.example.laoshi", category: "runtime")

    static func event(_ name: StaticString, _ message: String = "") {
        signposter.emitEvent(name)
        if message.isEmpty {
            logger.info("\(name, privacy: .public)")
        } else {
            logger.info("\(name, privacy: .public) \(message, privacy: .public)")
        }
    }

    static func begin(_ name: StaticString) -> OSSignpostIntervalState {
        signposter.beginInterval(name)
    }

    static func end(_ name: StaticString, _ state: OSSignpostIntervalState) {
        signposter.endInterval(name, state)
    }
}
