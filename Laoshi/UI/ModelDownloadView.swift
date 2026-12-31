import SwiftUI

struct ModelDownloadView: View {
    @Bindable var session: HomeSession

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color(red: 0.16, green: 0.24, blue: 0.38))

            Text(session.settings.selectedModel.displayName)
                .font(.subheadline)
                .foregroundStyle(Color(red: 0.28, green: 0.40, blue: 0.56))

            Text("About \(session.settings.selectedModel.sizeDescription). Downloads once, then stays on this phone.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if session.phase == .downloading || session.phase == .loading || session.phase == .checking {
                ProgressView(value: progressValue)
                Text(session.statusText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if session.phase == .downloading, session.downloadProgress.phase == .downloading {
                    Text(session.downloadProgress.megabytesText + " · " + session.downloadProgress.timeLeftText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color(red: 0.28, green: 0.40, blue: 0.56))
                }
            }

            if let errorMessage = session.errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.red)
            }

            if session.phase == .needsDownload || session.phase == .failed {
                Button(session.phase == .failed ? "Retry" : "Download") {
                    Task { await session.retry() }
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.22, green: 0.38, blue: 0.58))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var title: String {
        switch session.phase {
        case .checking:
            "Checking the model"
        case .needsDownload, .downloading:
            "Download Teacher Colton"
        case .loading:
            "Loading the model"
        case .failed:
            "Could not prepare the model"
        case .ready:
            "Model ready"
        }
    }

    private var progressValue: Double {
        if session.phase == .loading {
            return session.loadProgress.fractionCompleted
        }
        return session.downloadProgress.fractionCompleted
    }
}
