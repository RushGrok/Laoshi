# LLM

`MockLLMService` streams canned Chinese replies one character at a time with delays so the chat UI can be built before MLX. `MockLLMService.structuredReply` returns tagged HANZI / ENGLISH lines for tutor-brain tests. Pinyin is generated on device after parsing. `generate(prompt:)` still streams the original canned Chinese. Later sprints will add the on-device MLX model runtime and the model download manager.
