import Foundation

/// Prompt token budgets for the on-device Qwen models.
///
/// These are starting values for sprint 5. Retune them once sprint 2 measures
/// real prefill speed on the 2021 iPad mini (4 GB RAM). Keep 0.5B smaller than
/// 1.5B so the slower model still leaves room for generation.
enum PromptBudget {
    /// Qwen2.5-Instruct 0.5B prompt budget, in approximate tokens.
    static let qwen0_5B = 640

    /// Qwen2.5-Instruct 1.5B prompt budget, in approximate tokens.
    static let qwen1_5B = 768

    static func tokens(for model: ModelChoice) -> Int {
        switch model {
        case .qwen0_5B:
            return qwen0_5B
        case .qwen1_5B:
            return qwen1_5B
        }
    }
}
