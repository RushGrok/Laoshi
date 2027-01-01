import Foundation

/// Stop-token rules for Qwen2.5 chat generation. Pure so unit tests do not need a GPU.
enum StopTokenHandling {
    static let imEnd = "<|im_end|>"
    static let endOfText = "<|endoftext|>"

    static let extraEOSTokens: Set<String> = [imEnd, endOfText]

    /// True when decoded text or a token id is a generation stop.
    static func shouldStop(
        decodedToken: String,
        tokenID: Int?,
        eosTokenIDs: Set<Int>
    ) -> Bool {
        if let tokenID, eosTokenIDs.contains(tokenID) {
            return true
        }
        let trimmed = decodedToken.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed == imEnd || trimmed == endOfText || extraEOSTokens.contains(trimmed)
    }

    /// Drops stop markers if a detokenizer still emitted them.
    static func strippingStopTokens(from text: String) -> String {
        var cleaned = text
        for token in extraEOSTokens {
            cleaned = cleaned.replacingOccurrences(of: token, with: "")
        }
        return cleaned
    }

    /// Collects EOS ids from the tokenizer plus the Qwen stop strings.
    static func eosTokenIDs(
        tokenizerEOS: Int?,
        convert: (String) -> Int?
    ) -> Set<Int> {
        var ids = Set<Int>()
        if let tokenizerEOS {
            ids.insert(tokenizerEOS)
        }
        for token in extraEOSTokens {
            if let id = convert(token) {
                ids.insert(id)
            }
        }
        return ids
    }
}
