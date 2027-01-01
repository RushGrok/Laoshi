# LLM

`MockLLMService.generate(prompt:)` streams tagged HANZI / ENGLISH lines one character at a time. Pinyin is generated on device after parsing.

The download manager stores verified weights in `Application Support/LaoshiModels/<repo-name>/`. Each model is pinned to a mlx-community commit: 0.5B `a5339a4131f135d0fdc6a5c8b5bbed2753bbe0f3`, 1.5B `8b403126fc14f14cfc99bb4cfa72ecbc129ea677`. `DownloadedModelLocator` is the production `ModelLocator`. `localModelDirectory(for:)` returns that directory only after a full verified download, and throws `ModelLocatorError.notAvailable` otherwise.

`MLXLLMService` loads only from `localModelDirectory(for:)`. It does not download weights and does not use the network. `PromptBuilder` already renders the Qwen chat template, so generation encodes that raw text and does not apply a second template. Stop, barge-in, memory warnings, and backgrounding cancel the MLX generation task so GPU work actually halts.

The simulator and unit tests always use `MockLLMService`. On a real device, Settings can switch between the mock and `MLXLLMService`. Device builds construct `MLXLLMService` with `DownloadedModelLocator`.

Packages: `mlx-swift` plus `mlx-swift-lm` (`MLXLLM` / `MLXLMCommon`). Those libraries moved out of current `mlx-swift-examples`, which no longer ships them.
