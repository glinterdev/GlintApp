import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var sponsors: SponsorService
    @EnvironmentObject private var tools: ToolInstaller
    @EnvironmentObject private var updates: UpdateService

    var body: some View {
        PageScaffold(title: "Settings",
                     subtitle: "Quality, battery behaviour, imports, and where sponsorships live.") {
            playbackQuality
            efficiency
            importing
            youtubeSupport
            sponsorships
            storage
            updatesSection
            about
        }
        .onAppear { tools.refreshStatus() }
    }

    // MARK: - Playback

    private var playbackQuality: some View {
        SectionCard("Playback quality",
                    caption: "The default for every display. Each display can override it on the Displays page.") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 166), spacing: 8)],
                      alignment: .leading,
                      spacing: 8) {
                ForEach(PlaybackPreset.allCases) { preset in
                    presetButton(preset)
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 188), spacing: 12, alignment: .leading)],
                      alignment: .leading,
                      spacing: 10) {
                Picker("Frame rate", selection: defaultFrameRateBinding) {
                    ForEach(FrameRateChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }

                Picker("Resolution", selection: defaultResolutionBinding) {
                    ForEach(ResolutionChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }

                Picker("Fit", selection: defaultFillBinding) {
                    ForEach(FillMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            }

            Text("Matching the source is the cheapest: the decoder hands frames straight to the screen with no extra processing. Capping the frame rate or resolution adds a compositor pass.")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func presetButton(_ preset: PlaybackPreset) -> some View {
        let selected = PlaybackPreset.matching(model.store.settings.defaultPlayback) == preset
        return Button {
            model.setDefaultPlayback(preset.settings)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: preset.symbol)
                        .font(.system(size: 10, weight: .semibold))
                    Text(preset.title)
                        .font(.system(size: 11.5, weight: .semibold))
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8, weight: .bold))
                    }
                }
                Text(preset.detail)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textDim)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.22) : Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Theme.accent.opacity(0.5) : Theme.panelStroke,
                                  lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Efficiency

    private var efficiency: some View {
        SectionCard("Efficiency",
                    caption: "Decoding stops the moment nothing can be seen. These switches add more places to stop.") {
            VStack(spacing: 9) {
                toggleRow("Pause in Low Power Mode",
                          detail: "Stops every wallpaper while macOS is saving power.",
                          isOn: bindingFor(\.pauseInLowPowerMode))
                toggleRow("Pause while on battery",
                          detail: "Keeps wallpapers running only when the Mac is plugged in.",
                          isOn: batteryBinding)
                toggleRow("Pause when the desktop is covered",
                          detail: "Experimental: stops the wallpaper when other windows hide it completely.",
                          isOn: bindingFor(\.pauseWhenDesktopHidden))
                toggleRow("Animate the app backdrop",
                          detail: "Blurs the active wallpaper behind the app's glass panels.",
                          isOn: bindingFor(\.animateBackdrop))
            }

            HStack(spacing: 6) {
                Image(systemName: "bolt.horizontal.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.accent)
                Text(model.pauseReason.map { "Paused now: \($0)" } ?? "Nothing is paused right now.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textDim)
            }
        }
    }

    private func toggleRow(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textFaint)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
                .tint(Theme.accent)
        }
    }

    // MARK: - Importing

    private var importing: some View {
        SectionCard("Importing",
                    caption: "Everything is re-encoded once at import, so playback stays a straight hardware decode. For YouTube links this cap is also the download resolution.") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 198), spacing: 12, alignment: .leading)],
                      alignment: .leading,
                      spacing: 10) {
                Picker("Cap resolution", selection: importResolutionBinding) {
                    ForEach(ResolutionChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }

                Picker("Cap frame rate", selection: importFrameRateBinding) {
                    ForEach(FrameRateChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
            }

            Toggle(isOn: Binding(get: { model.store.settings.launchAtLogin },
                                 set: { model.setLaunchAtLogin($0) })) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Launch Glint at login")
                        .font(.system(size: 11.5, weight: .medium))
                    Text("Your desktop is live as soon as you log in.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textFaint)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(Theme.accent)
        }
    }

    // MARK: - Sponsors

    private var sponsorships: some View {
        SectionCard("Sponsorship placements",
                    caption: "Switched off: no card appears anywhere in Glint for now. The cards and sponsors.json are kept, so placements can come back without losing them.") {
            HStack(spacing: 9) {
                Button {
                    if let url = sponsors.writeEditableCopy() {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                        model.showToast(.success, "sponsors.json created",
                                         "Edit it, then reopen Glint to load your campaigns.")
                    } else {
                        model.showToast(.error, "Could not write sponsors.json")
                    }
                } label: {
                    Label("Create sponsors.json", systemImage: "doc.badge.plus")
                }
                .glassButton()

                Text("\(sponsors.sponsors.count) cards loaded")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textFaint)

                Spacer(minLength: 0)
            }

            Text("Slots kept: " + Sponsor.Slot.allCases.map { $0.title }.joined(separator: " · "))
                .font(.system(size: 10))
                .foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - YouTube support

    private var youtubeSupport: some View {
        SectionCard("YouTube support",
                    caption: "Fetching a YouTube link needs yt-dlp, a free command-line tool. GIFs and video files need nothing extra.") {
            HStack(spacing: 9) {
                Circle()
                    .fill(tools.ytDlpInstalled ? Theme.mint : Theme.warm)
                    .frame(width: 7, height: 7)

                VStack(alignment: .leading, spacing: 1) {
                    Text(tools.ytDlpInstalled ? "yt-dlp is installed" : "yt-dlp is not installed")
                        .font(.system(size: 11.5, weight: .medium))
                    Text(tools.isRunning
                         ? "Installing with Homebrew…"
                         : (ToolInstaller.hasHomebrew
                            ? "Glint can install it with Homebrew for you."
                            : "Homebrew was not found; yt-dlp can be downloaded by hand."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textFaint)
                }

                Spacer(minLength: 8)

                if tools.ytDlpInstalled {
                    Button("Check again") {
                        tools.refreshStatus()
                        model.showToast(tools.ytDlpInstalled ? .success : .info,
                                         tools.ytDlpInstalled ? "yt-dlp found" : "yt-dlp is still missing")
                    }
                    .glassButton()
                } else {
                    Button {
                        model.presentYtDlpPrompt()
                    } label: {
                        Label("Install yt-dlp…", systemImage: "arrow.down.circle")
                    }
                    .glassButton(prominent: true)
                }
            }

            Toggle(isOn: Binding(get: { !model.store.settings.ytDlpPromptDismissed },
                                  set: { model.allowYtDlpPromptAtLaunch($0) })) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Ask me to install it at launch")
                        .font(.system(size: 11.5, weight: .medium))
                    Text("Glint offers to set up yt-dlp when it opens and the tool is missing.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textFaint)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(Theme.accent)
        }
    }

    // MARK: - Storage and about

    private var storage: some View {
        SectionCard("Storage",
                    caption: "Wallpapers and their previews live in Application Support.") {
            HStack(spacing: 9) {
                statPill("Items", "\(model.store.items.count)")
                statPill("On disk", model.store.librarySizeLabel)
                Spacer(minLength: 8)
                Button {
                    NSWorkspace.shared.open(model.store.rootURL)
                } label: {
                    Label("Open folder", systemImage: "folder")
                }
                .glassButton()
            }
        }
    }

    // MARK: - Updates

    private var updatesSection: some View {
        SectionCard("Updates",
                    caption: "Glint looks for a newer version when it opens and once a day. Nothing is installed until you press Install.") {
            Toggle(isOn: Binding(get: { model.store.settings.checkForUpdates },
                                 set: { model.setAutomaticUpdateChecks($0) })) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Check for updates automatically")
                        .font(.system(size: 11.5, weight: .medium))
                    Text(updateStatusLine)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(Theme.accent)

            HStack(spacing: 9) {
                switch updates.phase {
                case .available(let version, _):
                    Button {
                        Task { await updates.install() }
                    } label: {
                        Label("Install Glint \(version)", systemImage: "arrow.down.app.fill")
                    }
                    .glassButton(prominent: true)
                case .downloading(let fraction):
                    ProgressView(value: fraction)
                        .frame(maxWidth: 180)
                    Text("\(Int(fraction * 100))%")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textDim)
                case .installing:
                    ProgressView().controlSize(.small)
                    Text("Installing…")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textDim)
                default:
                    Button {
                        Task { await updates.check(userInitiated: true) }
                    } label: {
                        Label("Check now", systemImage: "arrow.clockwise")
                    }
                    .glassButton()
                    .disabled(!updates.isConfigured)
                }
                Spacer(minLength: 0)
            }

            if case .failed(let message) = updates.phase {
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.warm)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var updateStatusLine: String {
        if !updates.isConfigured {
            return "Updates are not set up in this build yet."
        }
        switch updates.phase {
        case .checking: return "Checking GitHub…"
        case .upToDate: return "You have the latest version."
        case .available(let version, _): return "Glint \(version) is ready to install."
        case .downloading: return "Downloading the update…"
        case .installing: return "Installing…"
        case .failed: return "The last check did not finish."
        case .idle:
            if let last = updates.lastChecked {
                return "Last checked \(last.formatted(date: .abbreviated, time: .shortened))."
            }
            return "Not checked yet this session."
        }
    }

    private var about: some View {
        SectionCard("About") {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Glint \(version)")
                        .font(.system(size: 11.5, weight: .medium))
                    Text("A live desktop for macOS. Nothing is captured from your screen: Glint only plays your own files behind your windows.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func statPill(_ title: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(Theme.textFaint)
            Text(value)
                .font(.system(size: 10.5, weight: .semibold))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .quietCard(9)
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    // MARK: - Bindings

    private func bindingFor(_ keyPath: WritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(get: { model.store.settings[keyPath: keyPath] },
                set: { newValue in
                    model.store.settings[keyPath: keyPath] = newValue
                    model.syncNow()
                })
    }

    private var batteryBinding: Binding<Bool> {
        Binding(get: { model.store.settings.pauseOnBattery },
                set: { model.setPauseOnBattery($0) })
    }

    private var defaultFrameRateBinding: Binding<FrameRateChoice> {
        Binding(get: { model.store.settings.defaultPlayback.frameRate },
                set: { value in
                    var updated = model.store.settings.defaultPlayback
                    updated.frameRate = value
                    model.setDefaultPlayback(updated)
                })
    }

    private var defaultResolutionBinding: Binding<ResolutionChoice> {
        Binding(get: { model.store.settings.defaultPlayback.resolution },
                set: { value in
                    var updated = model.store.settings.defaultPlayback
                    updated.resolution = value
                    model.setDefaultPlayback(updated)
                })
    }

    private var defaultFillBinding: Binding<FillMode> {
        Binding(get: { model.store.settings.defaultPlayback.fill },
                set: { value in
                    var updated = model.store.settings.defaultPlayback
                    updated.fill = value
                    model.setDefaultPlayback(updated)
                })
    }

    private var importResolutionBinding: Binding<ResolutionChoice> {
        Binding(get: { model.store.settings.importResolution },
                set: { model.store.settings.importResolution = $0 })
    }

    private var importFrameRateBinding: Binding<FrameRateChoice> {
        Binding(get: { model.store.settings.importFrameRate },
                set: { model.store.settings.importFrameRate = $0 })
    }
}
