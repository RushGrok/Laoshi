# LLM

On-device Qwen inference lives here.

- `ModelRuntime` downloads Hugging Face weights into the Hub cache, loads them with MLX, and generates a reply with timing metrics.
- Hugging Face download and tokenizer adapters live in `HuggingFaceIntegration.swift` so later sprints can swap in a download manager without macros.
- Sprint 2 uses `mlx-community/Qwen2.5-0.5B-Instruct-4bit`. Weights are never committed.
- MLX needs a real Metal GPU. The simulator build compiles and shows a “run this on a real device” message instead of loading the model.
- `LLMService` / `MockLLMService` remain the tutor-facing stub until streaming chat lands.
- A full download manager is a later sprint.
