import Testing
@testable import Laoshi

struct BargeInTests {
    @Test func learnerSpeechWhileSpeakingStopsPlayback() {
        let action = BargeIn.action(
            phase: .speaking,
            heardSpeech: true,
            transcript: "等一下",
            spokenText: "你好！我是你的中文老师。"
        )
        #expect(action == .stopSpeakingAndCancelGeneration)
    }

    @Test func learnerSpeechWhileGeneratingCancelsTheTurn() {
        let action = BargeIn.action(
            phase: .generating,
            heardSpeech: true,
            transcript: "老师",
            spokenText: ""
        )
        #expect(action == .stopSpeakingAndCancelGeneration)
    }

    @Test func echoOfLaoshiSpeechDoesNotBargeIn() {
        let spoken = "你好！我是你的中文老师。"
        #expect(EchoFilter.isEcho("你好我是你的中文老师", spoken: spoken))
        let action = BargeIn.action(
            phase: .speaking,
            heardSpeech: true,
            transcript: "你好我是你的中文老师",
            spokenText: spoken
        )
        #expect(action == .none)
    }

    @Test func idleListeningDoesNotBargeIn() {
        let action = BargeIn.action(
            phase: .listening,
            heardSpeech: true,
            transcript: "你好",
            spokenText: ""
        )
        #expect(action == .none)
    }

    @Test func fillerBackchannelDoesNotInterrupt() {
        for filler in ["嗯", "对", "哦", "好", "uh", "um", "OK"] {
            let action = BargeIn.action(
                phase: .speaking,
                heardSpeech: true,
                transcript: filler,
                spokenText: "你好！我是你的中文老师。",
                speechDuration: .milliseconds(800)
            )
            #expect(action == .none, "Filler \(filler) should not interrupt")
        }
    }

    @Test func realInterruptionStopsPlayback() {
        let action = BargeIn.action(
            phase: .speaking,
            heardSpeech: true,
            transcript: "等一下",
            spokenText: "你好！我是你的中文老师。"
        )
        #expect(action == .stopSpeakingAndCancelGeneration)
    }

    @Test func oneCharacterNeedsSustainedSpeech() {
        let brief = BargeIn.action(
            phase: .speaking,
            heardSpeech: true,
            transcript: "等",
            spokenText: "你好！",
            speechDuration: .milliseconds(120)
        )
        #expect(brief == .none)

        let sustained = BargeIn.action(
            phase: .speaking,
            heardSpeech: true,
            transcript: "等",
            spokenText: "你好！",
            speechDuration: .milliseconds(400)
        )
        #expect(sustained == .stopSpeakingAndCancelGeneration)
    }

    @Test @MainActor func conversationSessionBargeInStopsSpeechAndGeneration() async throws {
        let llm = MockLLMService(
            firstTokenDelay: .milliseconds(30),
            tokenDelay: .milliseconds(40)
        )
        let tutor = TutorEngine(
            llm: llm,
            uiFlushInterval: .milliseconds(10),
            restorePersistedLevel: false
        )
        let player = MockSpeechPlayer()
        player.holdSpeech = true
        player.isSpeaking = true
        player.spokenText = "你好！我是你的中文老师。"

        let session = VoiceConversationSession(
            tutor: tutor,
            player: player,
            speakGreetingOnStart: false,
            usesLiveAudio: false
        )
        await session.start()

        tutor.send("你好")
        try await waitUntil(timeout: .seconds(2)) {
            tutor.liveHanzi.count >= 2
        }

        await session.ingest(.partial("嗯"))
        #expect(player.stopCount == 0)
        #expect(player.isSpeaking)

        await session.ingest(.partial("等一下老师"))
        #expect(player.stopCount >= 1)
        #expect(!player.isSpeaking)

        try await waitUntil(timeout: .seconds(2)) {
            !tutor.isGenerating
        }
        #expect(tutor.lastTurnResult?.cancelled == true)
    }
}

@MainActor
private func waitUntil(
    timeout: Duration,
    poll: Duration = .milliseconds(15),
    condition: @escaping @MainActor () async -> Bool
) async throws {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if await condition() {
            return
        }
        try await Task.sleep(for: poll)
    }
    Issue.record("Timed out waiting for condition")
    throw VoiceTimeoutError()
}

private struct VoiceTimeoutError: Error {}
