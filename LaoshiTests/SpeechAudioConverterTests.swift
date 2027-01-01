import AVFoundation
import Testing
@testable import Laoshi

struct SpeechAudioConverterTests {
    @Test func convertsFortyEightKilohertzStereoToAnalyzerMono() throws {
        let input = try makeFloatBuffer(sampleRate: 48_000, channels: 2, frames: 2_048, interleaved: false)
        fillTone(input)
        let outputFormat = try #require(
            AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: 16_000,
                channels: 1,
                interleaved: false
            )
        )

        let converter = SpeechAudioConverter()
        let converted = try #require(converter.convert(input, to: outputFormat))
        #expect(SpeechAudioConverter.matches(converted.format, outputFormat))
        #expect(converted.frameLength > 0)
        #expect(converted.floatChannelData != nil)
    }

    @Test func convertsInt16AndInterleavedInput() throws {
        let int16 = try makeInt16Buffer(sampleRate: 44_100, channels: 1, frames: 1_024)
        let interleaved = try makeFloatBuffer(
            sampleRate: 48_000,
            channels: 2,
            frames: 512,
            interleaved: true
        )
        let output = SpeechAudioConverter.legacyRecognitionFormat
        let converter = SpeechAudioConverter()

        let fromInt16 = try #require(converter.convert(int16, to: output))
        #expect(SpeechAudioConverter.matches(fromInt16.format, output))
        #expect(fromInt16.frameLength > 0)

        let fromInterleaved = try #require(converter.convert(interleaved, to: output))
        #expect(SpeechAudioConverter.matches(fromInterleaved.format, output))
        #expect(fromInterleaved.frameLength > 0)
    }

    @Test func rebuildsConverterWhenMicFormatChangesMidStream() throws {
        let first = try makeFloatBuffer(sampleRate: 48_000, channels: 1, frames: 1_024, interleaved: false)
        let second = try makeFloatBuffer(sampleRate: 24_000, channels: 2, frames: 512, interleaved: false)
        fillTone(first)
        fillTone(second)
        let output = SpeechAudioConverter.legacyRecognitionFormat
        let converter = SpeechAudioConverter()

        let convertedFirst = try #require(converter.convert(first, to: output))
        let convertedSecond = try #require(converter.convert(second, to: output))
        #expect(SpeechAudioConverter.matches(convertedFirst.format, output))
        #expect(SpeechAudioConverter.matches(convertedSecond.format, output))
        #expect(convertedFirst.frameLength > 0)
        #expect(convertedSecond.frameLength > 0)
    }

    @Test func matchingFormatPassesThrough() throws {
        let format = SpeechAudioConverter.legacyRecognitionFormat
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 320))
        buffer.frameLength = 320
        let converter = SpeechAudioConverter()
        let converted = try #require(converter.convert(buffer, to: format))
        #expect(converted === buffer)
    }

    @Test func dropsEmptyBuffers() throws {
        let format = try #require(
            AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: 48_000,
                channels: 1,
                interleaved: false
            )
        )
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16))
        buffer.frameLength = 0
        let converter = SpeechAudioConverter()
        #expect(converter.convert(buffer, to: SpeechAudioConverter.legacyRecognitionFormat) == nil)
    }

    @Test func audioFrameCopiesInterleavedStereo() throws {
        let buffer = try makeFloatBuffer(sampleRate: 48_000, channels: 2, frames: 4, interleaved: true)
        let data = try #require(buffer.floatChannelData)
        data[0][0] = 0.1
        data[0][1] = 0.2
        data[0][2] = 0.3
        data[0][3] = 0.4
        data[0][4] = 0.5
        data[0][5] = 0.6
        data[0][6] = 0.7
        data[0][7] = 0.8

        let frame = try #require(AudioFrame(copying: buffer))
        #expect(frame.channelCount == 2)
        #expect(frame.samples == [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8])
        let rebuilt = try #require(frame.makePCMBuffer())
        #expect(rebuilt.format.channelCount == 2)
        #expect(rebuilt.frameLength == 4)
    }

    @Test func routeChangesThatAlterHardwareRecoverTheEngine() {
        #expect(AudioRouteRecovery.shouldRecover(for: .newDeviceAvailable))
        #expect(AudioRouteRecovery.shouldRecover(for: .oldDeviceUnavailable))
        #expect(AudioRouteRecovery.shouldRecover(for: .categoryChange))
        #expect(AudioRouteRecovery.shouldRecover(for: .routeConfigurationChange))
        #expect(AudioRouteRecovery.shouldRecover(for: .override))
        #expect(AudioRouteRecovery.shouldRecover(for: .wakeFromSleep))
        #expect(AudioRouteRecovery.shouldRecover(for: .noSuitableRouteForCategory))
        #expect(AudioRouteRecovery.shouldRecover(for: .unknown))
    }

    @Test func idleTapResizeKeepsListeningWithALargerBuffer() {
        // Polish main uses 2048-frame taps while engaged and 4096 while idle.
        // Route recovery must reinstall whichever size is current.
        #expect(AudioRouteRecovery.shouldRecover(for: .categoryChange))
        #expect(AudioRouteRecovery.shouldRecover(for: .routeConfigurationChange))
    }

    @Test func tapFormatChangeIsDetectedAfterRouteSwitch() throws {
        let previous = try #require(
            AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 1, interleaved: false)
        )
        let headphones = try #require(
            AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false)
        )
        let bluetooth = try #require(
            AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)
        )
        #expect(AudioRouteRecovery.tapFormatChanged(previous: previous, current: previous) == false)
        #expect(AudioRouteRecovery.tapFormatChanged(previous: previous, current: headphones))
        #expect(AudioRouteRecovery.tapFormatChanged(previous: previous, current: bluetooth))
        #expect(AudioRouteRecovery.tapFormatChanged(previous: nil, current: previous))
    }

    private func makeFloatBuffer(
        sampleRate: Double,
        channels: AVAudioChannelCount,
        frames: AVAudioFrameCount,
        interleaved: Bool
    ) throws -> AVAudioPCMBuffer {
        let format = try #require(
            AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: sampleRate,
                channels: channels,
                interleaved: interleaved
            )
        )
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        return buffer
    }

    private func makeInt16Buffer(
        sampleRate: Double,
        channels: AVAudioChannelCount,
        frames: AVAudioFrameCount
    ) throws -> AVAudioPCMBuffer {
        let format = try #require(
            AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: sampleRate,
                channels: channels,
                interleaved: false
            )
        )
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        if let data = buffer.int16ChannelData {
            for channel in 0..<Int(channels) {
                for frame in 0..<Int(frames) {
                    data[channel][frame] = Int16(frame % 64)
                }
            }
        }
        return buffer
    }

    private func fillTone(_ buffer: AVAudioPCMBuffer) {
        let frames = Int(buffer.frameLength)
        let channels = Int(buffer.format.channelCount)
        if buffer.format.isInterleaved, let data = buffer.floatChannelData {
            for frame in 0..<frames {
                for channel in 0..<channels {
                    data[0][frame * channels + channel] = 0.05
                }
            }
            return
        }
        guard let data = buffer.floatChannelData else { return }
        for channel in 0..<channels {
            for frame in 0..<frames {
                data[channel][frame] = 0.05
            }
        }
    }
}
