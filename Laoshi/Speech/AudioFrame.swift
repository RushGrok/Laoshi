import AVFoundation
import Foundation

/// Copy of one microphone buffer. Safe to hop off the audio thread.
/// Sprint 8 pitch tracking subscribes to the same frames.
struct AudioFrame: Sendable, Equatable {
    var samples: [Float]
    var sampleRate: Double
    var channelCount: Int

    var frameCount: Int {
        guard channelCount > 0 else { return 0 }
        return samples.count / channelCount
    }

    var rms: Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for sample in samples {
            sum += sample * sample
        }
        return sqrt(sum / Float(samples.count))
    }

    init(samples: [Float], sampleRate: Double, channelCount: Int) {
        self.samples = samples
        self.sampleRate = sampleRate
        self.channelCount = max(channelCount, 1)
    }

    init?(copying buffer: AVAudioPCMBuffer) {
        let frames = Int(buffer.frameLength)
        let channels = Int(buffer.format.channelCount)
        guard frames > 0, channels > 0 else { return nil }

        var copied = [Float](repeating: 0, count: frames * channels)
        let interleaved = buffer.format.isInterleaved
        if let data = buffer.floatChannelData {
            if interleaved {
                let source = data[0]
                for frame in 0..<frames {
                    for channel in 0..<channels {
                        copied[frame * channels + channel] = source[frame * channels + channel]
                    }
                }
            } else {
                for channel in 0..<channels {
                    let source = data[channel]
                    for frame in 0..<frames {
                        copied[frame * channels + channel] = source[frame]
                    }
                }
            }
        } else if let data = buffer.int16ChannelData {
            if interleaved {
                let source = data[0]
                for frame in 0..<frames {
                    for channel in 0..<channels {
                        copied[frame * channels + channel] =
                            Float(source[frame * channels + channel]) / Float(Int16.max)
                    }
                }
            } else {
                for channel in 0..<channels {
                    let source = data[channel]
                    for frame in 0..<frames {
                        copied[frame * channels + channel] = Float(source[frame]) / Float(Int16.max)
                    }
                }
            }
        } else {
            return nil
        }

        self.samples = copied
        self.sampleRate = buffer.format.sampleRate
        self.channelCount = channels
    }

    func makePCMBuffer() -> AVAudioPCMBuffer? {
        guard sampleRate > 0, frameCount > 0 else { return nil }
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: AVAudioChannelCount(channelCount),
            interleaved: false
        ) else { return nil }
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: format,
            frameCapacity: AVAudioFrameCount(frameCount)
        ) else { return nil }
        buffer.frameLength = AVAudioFrameCount(frameCount)
        guard let dest = buffer.floatChannelData else { return nil }
        for channel in 0..<channelCount {
            for frame in 0..<frameCount {
                dest[channel][frame] = samples[frame * channelCount + channel]
            }
        }
        return buffer
    }
}
