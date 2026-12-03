import AppKit
import SwiftUI

/// The prompt Glint shows when it opens and yt-dlp is missing, and the sheet
/// behind "Install yt-dlp…" in Settings and the Add window.
struct YtDlpInstallSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var tools: ToolInstaller

    @State private var dontAskAgain = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            explanation

            if !tools.log.isEmpty {
                logBox
            }

            if let message = tools.failureMessage {
                failureBox(message)
            }

            commandRow
            footer
        }
        .padding(20)
        .frame(width: 540)
        .onAppear {
            tools.refreshStatus()
            dontAskAgain = model.store.settings.ytDlpPromptDismissed
        }
    }

    private var header: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.warm, Theme.accent],
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
                Image(systemName: "play.rectangle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(tools.ytDlpInstalled ? "YouTube links are ready" : "Add YouTube links")
                    .font(.system(size: 15, weight: .semibold))
                Text(tools.ytDlpInstalled
                     ? "yt-dlp is installed on this Mac."
                     : "Glint needs one small tool to download a YouTube link.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textDim)
            }

            Spacer(minLength: 8)

            Badge(text: tools.statusLabel.uppercased(),
                  color: tools.ytDlpInstalled ? Theme.mint : Theme.warm)
        }
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("GIFs and video files need nothing extra. For a YouTube link, Glint uses yt-dlp to download the video once, then loops it like any other wallpaper.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)

            Text("It installs with Homebrew in your own account. Nothing is downloaded or installed until you press the button, and you can stop at any time.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)

            Text("Only download videos you have the rights to use. Glint is not affiliated with YouTube.")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var logBox: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(tools.log.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(line.hasPrefix("$") ? Theme.accent : Color.white.opacity(0.72))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            }
            .padding(9)
        }
        .frame(height: 116)
        .defaultScrollAnchor(.bottom)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(0.35))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Theme.panelStroke, lineWidth: 1)
        )
    }

    private func failureBox(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.warm)

                VStack(alignment: .leading, spacing: 3) {
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Text("The whole Homebrew output is in the log above, and is also saved in your Glint folder.")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textFaint)
                }
            }

            HStack(spacing: 8) {
                Button("Copy log") {
                    tools.copyLog()
                    model.showToast(.info, "Homebrew log copied")
                }
                .glassButton()

                Button("Show log") {
                    tools.revealLog()
                }
                .glassButton()

                Spacer(minLength: 0)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.warm.opacity(0.12))
        )
    }

    private var commandRow: some View {
        HStack(spacing: 8) {
            Text(YouTubeImporter.installHint)
                .font(.system(size: 11, design: .monospaced))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.black.opacity(0.35))
                )

            Button("Copy") {
                tools.copyInstallCommand()
                model.showToast(.info, "Command copied", YouTubeImporter.installHint)
            }
            .glassButton()

            Spacer(minLength: 0)

            if !ToolInstaller.hasHomebrew {
                Button {
                    tools.openHomebrewSite()
                } label: {
                    Label("Get Homebrew", systemImage: "arrow.up.right.square")
                }
                .glassButton()
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Toggle(isOn: $dontAskAgain) {
                Text("Don't ask again")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textDim)
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .tint(Theme.accent)

            Spacer(minLength: 8)

            if tools.isRunning {
                Button("Stop install") {
                    tools.cancel()
                }
                .glassButton()
            } else if tools.ytDlpInstalled {
                Button("Done") {
                    model.dismissYtDlpPrompt(dontAskAgain: dontAskAgain)
                    dismiss()
                }
                .glassButton(prominent: true)
                .keyboardShortcut(.defaultAction)
            } else {
                Button("Not now") {
                    model.dismissYtDlpPrompt(dontAskAgain: dontAskAgain)
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                if ToolInstaller.hasHomebrew {
                    Button {
                        tools.install()
                    } label: {
                        Label("Install yt-dlp", systemImage: "arrow.down.circle.fill")
                    }
                    .glassButton(prominent: true)
                } else {
                    Button {
                        tools.openYtDlpDownloads()
                    } label: {
                        Label("Download yt-dlp", systemImage: "arrow.up.right.square")
                    }
                    .glassButton(prominent: true)
                }
            }
        }
    }
}
