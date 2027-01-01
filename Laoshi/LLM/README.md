# LLM

`MockLLMService.generate(prompt:)` streams tagged HANZI / ENGLISH lines one character at a time. Pinyin is generated on device after parsing.

The download manager stores verified weights in Application Support/LaoshiModels/<repo-name>/. Each model is pinned to a mlx-community commit: 0.5B `a5339a4131f135d0fdc6a5c8b5bbed2753bbe0f3`, 1.5B `8b403126fc14f14cfc99bb4cfa72ecbc129ea677`. `DownloadedModelLocator` is the production `ModelLocator`: `localModelDirectory(for:)` returns that directory only after a full verified download, and throws `ModelLocatorError.notAvailable` otherwise. The runtime should load from that URL and must not use the network. `LLM/ModelLocator.swift` matches the runtime contract so the two changes can merge cleanly. Background downloads set `taskDescription` so a relaunch can adopt an in-flight task, and finished files move into the model `.partial` directory.

`MLXLLMService` is not on main yet. When it lands, construct it with `DownloadedModelLocator` rather than a hub locator. The current app still talks to `MockLLMService`.
