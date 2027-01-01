import Foundation
import os
import Synchronization

#if !targetEnvironment(simulator)
import MLX
#endif

/// Records MLX failures so generation can cancel instead of trapping the process.
/// The default MLX handler prints the error and exits. `asyncEval` during
/// `TokenIterator.next()` runs on the generation worker, which has no task-local
/// handler, so a process-wide non-fatal handler is required.
enum MLXErrorSafety {
    private static let installed = Mutex(false)
    private static let lastMessage = Mutex<String?>(nil)
    private static let logger = Logger(subsystem: "com.example.laoshi", category: "llm")

    static func install() {
        #if !targetEnvironment(simulator)
        installed.withLock { alreadyInstalled in
            guard !alreadyInstalled else { return }
            alreadyInstalled = true
            // `withError` installs MLX's Swift trampoline. Replace the C handler
            // afterwards so generation-thread failures cannot call `fatalError`.
            _ = try? withError { true }
            mlx_set_error_handler(nonFatalMLXErrorHandler, nil, nil)
        }
        #endif
    }

    static func record(_ message: String) {
        lastMessage.withLock { $0 = message }
        logger.error("MLX error: \(message, privacy: .public)")
    }

    static func takeError() -> String? {
        lastMessage.withLock { message in
            let current = message
            message = nil
            return current
        }
    }

    static func peekError() -> String? {
        lastMessage.withLock { $0 }
    }
}

#if !targetEnvironment(simulator)
@_silgen_name("mlx_set_error_handler")
private func mlx_set_error_handler(
    _ handler: (@convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void)?,
    _ data: UnsafeMutableRawPointer?,
    _ dtor: (@convention(c) (UnsafeMutableRawPointer?) -> Void)?
)

private let nonFatalMLXErrorHandler:
    @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void = { message, _ in
        let text = message.map { String(cString: $0) } ?? "unknown MLX error"
        MLXErrorSafety.record(text)
    }
#endif
