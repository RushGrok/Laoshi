import Foundation
import os
import UIKit

/// Loads the selected runtime, unloads on memory pressure, background, or idle,
/// and republishes the model that actually fit in memory.
@MainActor
final class LLMRuntimeController {
    let llm: any LLMService
    private let logger = Logger(subsystem: "com.example.laoshi", category: "llm")
    private let locator: (any ModelLocator)?
    private var memoryObserver: NSObjectProtocol?
    private var thermalObserver: NSObjectProtocol?
    private var powerObserver: NSObjectProtocol?
    private var idleTask: Task<Void, Never>?
    private weak var tutor: TutorEngine?
    private(set) var lastDecision = ThermalPowerPolicy.decide(ThermalPowerConditions())

    init(llm: any LLMService, locator: (any ModelLocator)? = nil) {
        self.llm = llm
        self.locator = locator
    }

    func attach(tutor: TutorEngine) {
        self.tutor = tutor
    }

    func start() {
        observeMemoryWarnings()
        observeThermalAndPower()
        applyCurrentPolicy()
    }

    func handleScenePhase(_ phase: ScenePhaseLike) {
        switch phase {
        case .background:
            cancelIdleUnload()
            Task { await unloadForBackground() }
        case .active:
            noteActivity()
        case .inactive:
            break
        }
    }

    func loadIfNeeded(requested: ModelChoice? = nil) async {
        let requestedChoice = requested ?? tutor?.model ?? .default
        let decision = await currentDecision(requested: requestedChoice)
        apply(decision)
        tutor?.model = decision.model
        do {
            try await llm.load(model: decision.model)
            if let mlx = llm as? MLXLLMService, let loaded = mlx.loadedModel {
                tutor?.model = loaded
                logger.info("Runtime ready model=\(loaded.rawValue, privacy: .public)")
            }
            noteActivity()
        } catch {
            logger.error("Model load failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func unloadForBackground() async {
        cancelIdleUnload()
        tutor?.stopGeneration()
        await llm.unload()
        logger.info("Unloaded model for background or memory warning")
        RuntimeSignpost.event("modelUnload", "background-or-memory")
    }

    /// Restarts the idle timer. Generation, speech, and learner turns call this.
    func noteActivity() {
        scheduleIdleUnload()
    }

    private func currentDecision(requested: ModelChoice) async -> ThermalPowerDecision {
        let ready0_5B: Bool
        let ready1_5B: Bool
        if let locator {
            ready0_5B = await locator.isReady(.qwen0_5B)
            ready1_5B = await locator.isReady(.qwen1_5B)
        } else {
            ready0_5B = true
            ready1_5B = true
        }
        let conditions = ThermalPowerPolicy.liveConditions(
            requestedModel: requested,
            ready0_5B: ready0_5B,
            ready1_5B: ready1_5B
        )
        return ThermalPowerPolicy.decide(conditions)
    }

    private func applyCurrentPolicy() {
        Task { [weak self] in
            guard let self else { return }
            let requested = self.tutor?.model ?? .default
            let decision = await self.currentDecision(requested: requested)
            self.apply(decision)
        }
    }

    private func apply(_ decision: ThermalPowerDecision) {
        lastDecision = decision
        llm.applyRuntimeLimits(maxTokens: decision.maxTokens, cacheLimitBytes: decision.cacheLimitBytes)
        logger.info(
            "Thermal policy model=\(decision.model.rawValue, privacy: .public) maxTokens=\(decision.maxTokens, privacy: .public) cacheLimitBytes=\(decision.cacheLimitBytes, privacy: .public) lowPowerOrHeat=\(decision.shortenedReplies, privacy: .public)"
        )
        RuntimeSignpost.event(
            "thermalPolicy",
            "model=\(decision.model.rawValue) maxTokens=\(decision.maxTokens)"
        )
    }

    private func observeMemoryWarnings() {
        guard memoryObserver == nil else { return }
        memoryObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.unloadForBackground()
            }
        }
    }

    private func observeThermalAndPower() {
        if thermalObserver == nil {
            thermalObserver = NotificationCenter.default.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    await self?.reactToPressureChange()
                }
            }
        }
        if powerObserver == nil {
            powerObserver = NotificationCenter.default.addObserver(
                forName: .NSProcessInfoPowerStateDidChange,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    await self?.reactToPressureChange()
                }
            }
        }
    }

    private func reactToPressureChange() async {
        let requested = tutor?.model ?? .default
        let previous = lastDecision
        let decision = await currentDecision(requested: requested)
        apply(decision)
        RuntimeSignpost.event(
            "thermalChange",
            "state=\(ProcessInfo.processInfo.thermalState.rawValue) lowPower=\(ProcessInfo.processInfo.isLowPowerModeEnabled)"
        )
        guard decision.model != previous.model else { return }
        guard tutor?.isGenerating != true else { return }
        logger.info(
            "Pressure changed, reloading \(decision.model.rawValue, privacy: .public)"
        )
        await llm.unload()
        await loadIfNeeded(requested: requested)
    }

    private func scheduleIdleUnload() {
        cancelIdleUnload()
        let delay = lastDecision.idleUnloadDelay
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            await self.unloadIfIdle()
        }
    }

    private func cancelIdleUnload() {
        idleTask?.cancel()
        idleTask = nil
    }

    private func unloadIfIdle() async {
        guard tutor?.isGenerating != true else {
            scheduleIdleUnload()
            return
        }
        tutor?.stopGeneration()
        await llm.unload()
        logger.info("Unloaded model after idle")
        RuntimeSignpost.event("idleUnload")
    }
}

enum ScenePhaseLike {
    case active
    case inactive
    case background
}
