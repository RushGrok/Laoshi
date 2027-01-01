# LLM

`MockLLMService.generate(prompt:)` streams tagged HANZI / ENGLISH lines one character at a time. Pinyin is generated on device after parsing.

The download manager stores verified weights in Application Support/LaoshiModels/<repo-name>/. `DownloadedModelLocator` is the production `ModelLocator`: `localModelDirectory(for:)` returns that directory only after a full verified download, and throws `ModelLocatorError.notAvailable` otherwise. The runtime should load from that URL and must not use the network. `LLM/ModelLocator.swift` matches the runtime contract so the two changes can merge cleanly.

`MLXLLMService` is not on main yet. When it lands, construct it with `DownloadedModelLocator` rather than a hub locator. The current app still talks to `MockLLMService`.
