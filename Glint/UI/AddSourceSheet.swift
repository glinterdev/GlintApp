import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Where new wallpapers come from: a GIF, a video file, or a YouTube link.
struct AddSourceSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var importer: ImportService
    @EnvironmentObject private var tools: ToolInstaller

    @State private var tab: Tab = .files
    @State private var link = ""
    @State private var showsPicker = false
    @State private var dropTargeted = false
    @State private var copied = false
    @State private var showsInstall = false

    enum Tab: String, CaseIterable, Identifiable {
        case files
        case youtube

        var id: String { rawValue }

        var title: String {
            switch self {
            case .files: return "File"
            case .youtube: return "YouTube"
            }
        }

        var symbol: String {
            switch self {
            case .files: return "square.and.arrow.down"
            case .youtube: return "play.rectangle"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            tabs

            if tab == .files {
                filesTab
            } else {
                youtubeTab
            }

            if importer.isBusy {
                progressList
            }

            footer
        }
        .padding(20)
        .frame(width: 540)
        .onAppear { tools.refreshStatus() }
        .sheet(isPresented: $showsInstall) {
            YtDlpInstallSheet()
        }
        .fileImporter(isPresented: $showsPicker,
                      allowedContentTypes: [UTType.movie,
                                             UTType.mpeg4Movie,
                                             UTType.quickTimeMovie,
                                             UTType.gif,
                                             UTType.video],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                model.importFiles(urls)
            case .failure(let error):
                model.showToast(.error, "Could not open that file", error.localizedDescription)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.logoTop, Theme.logoBottom],
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1) {
                Text("Add a wallpaper")
                    .font(.system(size: 15, weight: .semibold))
                Text("A GIF, a video file, or a YouTube link.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textDim)
            }

            Spacer(minLength: 0)
        }
    }

    private var tabs: some View {
        HStack(spacing: 5) {
            ForEach(Tab.allCases) { item in
                Button {
                    withAnimation(Theme.quick) { tab = item }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 10, weight: .semibold))
                        Text(item.title)
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .foregroundStyle(tab == item ? Color.white : Color.white.opacity(0.6))
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(tab == item ? Color.white.opacity(0.13) : Color.clear)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private var filesTab: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(dropTargeted ? 0.10 : 0.045))

                VStack(spacing: 7) {
                    Image(systemName: "square.and.arrow.down.on.square")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(Theme.accent)
                    Text("Drop a GIF, MP4, MOV or M4V here")
                        .font(.system(size: 12, weight: .medium))
                    Text("A GIF is converted once into a seamless hardware-decoded loop.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textDim)
                }
            }
            .frame(height: 148)
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.panelStroke, style: StrokeStyle(lineWidth: 1, dash: [6, 6]))
            )
            .animation(Theme.quick, value: dropTargeted)
            .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropTargeted) { providers in
                for provider in providers {
                    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                        guard let data = item as? Data,
                              let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                        Task { @MainActor in
                            model.importFiles([url])
                        }
                    }
                }
                return !providers.isEmpty
            }

            Button {
                showsPicker = true
            } label: {
                Label("Choose a file…", systemImage: "folder")
            }
            .glassButton(prominent: true)
        }
    }

    private var youtubeTab: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                TextField("https://youtube.com/watch?v=…", text: $link)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .onSubmit(fetch)

                Button("Fetch", action: fetch)
                    .glassButton(prominent: true)
                    .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if tools.ytDlpInstalled {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.mint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("The video is downloaded once, at the resolution set in Settings → Importing.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textDim)
                        Text("Up to 1080p is H.264; 1440p and 4K use YouTube's AV1 streams, which macOS can play. Its WebM/VP9 streams are skipped, and a 4K file can be about a gigabyte.")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textFaint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.warm)
                        Text("yt-dlp is not installed yet, so YouTube links cannot be fetched.")
                            .font(.system(size: 11, weight: .medium))
                    }

                    HStack(spacing: 8) {
                        Text(YouTubeImporter.installHint)
                            .font(.system(size: 11, design: .monospaced))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.black.opacity(0.35))
                            )

                        Button(copied ? "Copied" : "Copy command") {
                            let pasteboard = NSPasteboard.general
                            pasteboard.clearContents()
                            pasteboard.setString(YouTubeImporter.installHint, forType: .string)
                            copied = true
                        }
                        .glassButton()

                        Spacer(minLength: 0)
                    }

                    HStack(spacing: 8) {
                        Button {
                            showsInstall = true
                        } label: {
                            Label("Install yt-dlp now", systemImage: "arrow.down.circle.fill")
                        }
                        .glassButton(prominent: true)

                        Text("or run the command above in Terminal")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textFaint)

                        Spacer(minLength: 0)
                    }

                    if !ToolInstaller.hasHomebrew {
                        Text("Homebrew was not found on this Mac. Install it from brew.sh first, or download yt-dlp yourself.")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textFaint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(11)
                .quietCard(14)
            }

            Text("Glint is not affiliated with YouTube. Only download videos you have the rights to use.")
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textFaint)
        }
    }

    private var progressList: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(importer.active) { job in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(job.title)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Text(job.detail)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textDim)
                            .lineLimit(1)
                    }
                    ProgressView(value: job.fraction)
                        .tint(Theme.accent)
                }
            }
        }
        .padding(11)
        .quietCard(14)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text("Everything stays on this Mac.")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textFaint)
            Spacer(minLength: 8)
            Button("Done") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
    }

    private func fetch() {
        let value = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        model.importLink(value)
        link = ""
    }
}
