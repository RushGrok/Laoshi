import UIKit

/// Receives background URLSession relaunch events for model downloads.
final class BackgroundDownloadDelegate: NSObject, UIApplicationDelegate {
    static var onBackgroundEvents: ((String, @escaping () -> Void) -> Void)?

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        Self.onBackgroundEvents?(identifier, completionHandler)
    }
}
