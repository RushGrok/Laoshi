import Foundation
import os
import UIKit

/// Loads the selected runtime, unloads on memory pressure or background, and
/// republishes the model that actually fit in memory.
@MainActor
final class LLMRuntimeController {
    let llm: any LLMService
    private let logger = Logger(subsystem: "com.example.laoshi", category: "llm")
    private var memoryObserver: NSObjectProtocol?
    private weak var tutor: TutorEngine?

    init(llm: any LLMService) {
        self.llm = llm
    }

    func attach(tutor: TutorEngine) {
        self.tutor = tutor
    }

    func start() {
        observeMemoryWarnings()
    }

    func handleScenePhase(_ phase: ScenePhaseLike) {
        switch phase {
        case .background:
            Task { await unloadForBackground() }
        case .active:
            break
        case .inactive:
            break
        }
    }

    func loadIfNeeded(requested: ModelChoice? = nil) async {
        let choice = requested ?? tutor?.model ?? .default
        tutor?.model = choice
        do {
            try await llm.load(model: choice)
            if let mlx = llm as? MLXLLMService, let loaded = mlx.loadedModel {
                tutor?.model = loaded
                logger.info("Runtime ready model=\(loaded.rawValue, privacy: .public)")
            }
        } catch {
            logger.error("Model load failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func unloadForBackground() async {
        tutor?.stopGeneration()
        await llm.unload()
        logger.info("Unloaded model for background or memory warning")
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
}

enum ScenePhaseLike {
    case active
    case inactive
    case background
}
