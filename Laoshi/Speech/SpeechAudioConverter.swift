import AVFoundation
import Foundation
import os

/// Converts microphone PCM into the exact format a recognizer will accept.
/// SpeechAnalyzer does not resample or remix, and `AnalyzerInput(buffer:)` traps
/// when the buffer format is not the analyzer format.
final class SpeechAudioConverter {
    private var converter: AVAudioConverter?
    private let logger = Logger(subsystem: "com.example.laoshi", category: "speech")

    /// 16 kHz mono Float32 is a stable on-device format for `SFSpeechRecognizer`.
    static let legacyRecognitionFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )!

    func convert(_ buffer: AVAudioPCMBuffer, to outputFormat: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard buffer.frameLength > 0, buffer.format.sampleRate > 0, buffer.format.channelCount > 0 else {
            return nil
        }
        if Self.matches(buffer.format, outputFormat) {
            return buffer
        }

        if needsNewConverter(for: buffer.format, output: outputFormat) {
            converter = AVAudioConverter(from: buffer.format, to: outputFormat)
            converter?.primeMethod = .none
            if converter == nil {
                logger.error(
                    "Could not convert \(Self.describe(buffer.format), privacy: .public) to \(Self.describe(outputFormat), privacy: .public)"
                )
                return nil
            }
        }
        guard let converter else { return nil }

        let ratio = outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up) + 64)
        guard let output = AVAudioPCMBuffer(
            pcmFormat: outputFormat,
            frameCapacity: max(capacity, 1)
        ) else {
            logger.error("Could not allocate a converted speech buffer.")
            return nil
        }

        var consumed = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return buffer
        }

        if let conversionError {
            logger.error("Speech conversion failed: \(conversionError.localizedDescription, privacy: .public)")
            return nil
        }

        switch status {
        case .haveData, .inputRanDry, .endOfStream:
            return output.frameLength > 0 ? output : nil
        case .error:
            logger.error("Speech converter returned an error status.")
            return nil
        @unknown default:
            return output.frameLength > 0 ? output : nil
        }
    }

    static func matches(_ lhs: AVAudioFormat, _ rhs: AVAudioFormat) -> Bool {
        lhs.sampleRate == rhs.sampleRate
            && lhs.channelCount == rhs.channelCount
            && lhs.commonFormat == rhs.commonFormat
            && lhs.isInterleaved == rhs.isInterleaved
    }

    static func describe(_ format: AVAudioFormat) -> String {
        "\(Int(format.sampleRate))Hz ch=\(format.channelCount) common=\(format.commonFormat.rawValue) interleaved=\(format.isInterleaved)"
    }

    private func needsNewConverter(for input: AVAudioFormat, output: AVAudioFormat) -> Bool {
        guard let converter else { return true }
        return !Self.matches(converter.inputFormat, input) || !Self.matches(converter.outputFormat, output)
    }
}

/// Decides when the shared mic engine must rebuild its tap after a route change.
enum AudioRouteRecovery {
    static func shouldRecover(for reason: AVAudioSession.RouteChangeReason) -> Bool {
        switch reason {
        case .newDeviceAvailable,
             .oldDeviceUnavailable,
             .routeConfigurationChange,
             .categoryChange,
             .override,
             .wakeFromSleep,
             .noSuitableRouteForCategory:
            return true
        case .unknown:
            return true
        @unknown default:
            return true
        }
    }

    static func tapFormatChanged(previous: AVAudioFormat?, current: AVAudioFormat) -> Bool {
        guard let previous else { return true }
        return !SpeechAudioConverter.matches(previous, current)
    }
}
