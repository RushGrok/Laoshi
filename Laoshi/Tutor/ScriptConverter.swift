import Foundation

enum ChineseScript: String, CaseIterable, Sendable {
    case simplified
    case traditional

    static let `default` = ChineseScript.simplified
}

/// Converts model Chinese into the learner's preferred Simplified or Traditional
/// script with the system Hans <-> Hant transform.
enum ScriptConverter {
    static func convert(_ text: String, to script: ChineseScript) -> String {
        guard !text.isEmpty else { return text }
        let transform: StringTransform
        switch script {
        case .simplified:
            transform = StringTransform("Hant-Hans")
        case .traditional:
            transform = StringTransform("Hans-Hant")
        }
        return text.applyingTransform(transform, reverse: false) ?? text
    }
}
