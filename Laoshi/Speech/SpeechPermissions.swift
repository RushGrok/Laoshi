import AVFoundation
import Foundation
import Speech

enum SpeechPermissionError: Error, LocalizedError, Equatable {
    case microphoneDenied
    case speechDenied
    case recognizerUnavailable
    case onDeviceUnavailable

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            "Microphone access is off. Enable it in Settings so Laoshi can hear you."
        case .speechDenied:
            "Speech recognition is off. Enable it in Settings so Laoshi can understand your Chinese."
        case .recognizerUnavailable:
            "On-device speech recognition is not available for this language on this device."
        case .onDeviceUnavailable:
            "On-device speech recognition is not available. Laoshi does not send audio to a server."
        }
    }
}

enum SpeechPermissions {
    static func request() async -> SpeechPermissionError? {
        let mic = await requestMicrophone()
        if !mic { return .microphoneDenied }
        let speech = await requestSpeech()
        if !speech { return .speechDenied }
        return nil
    }

    private static func requestMicrophone() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { @Sendable granted in
                continuation.resume(returning: granted)
            }
        }
    }

    private static func requestSpeech() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }
}
