# LLM

On-device Qwen inference lives here.

- `ModelDownloadManager` downloads Hugging Face weights once into Application Support, excludes them from iCloud backup, resumes interrupted downloads, verifies sizes and checksums, and can offload a model to free space.
- `ModelRuntime` loads a verified local directory with MLX and generates a reply with timing metrics.
- Supported models, all 4-bit from `mlx-community`: Qwen2.5 0.5B, 1.5B (default), and 3B. The choice is stored in settings and does not require a rebuild.
- Weights are never committed.
- MLX needs a real Metal GPU. The simulator build compiles, can download a model, and shows a “run this on a real device” message instead of loading it.
- `LLMService` / `MockLLMService` remain the tutor-facing stub until streaming chat lands.
