import Foundation

/// App-wide preferences. Playback settings can be overridden per display;
/// everything else here is global.
struct AppSettings: Codable, Hashable {
    /// The wallpaper used by every display that has not been given its own.
    var globalItemID: UUID?
    var defaultPlayback: PlaybackSettings = PlaybackSettings()
    /// Import-time caps. Anything larger than this is re-encoded once, at import,
    /// so playback stays a straight hardware decode.
    var importResolution: ResolutionChoice = .p2160
    var importFrameRate: FrameRateChoice = .fps60
    /// Efficiency switches.
    /// Off by default: a wallpaper that quietly stops in Low Power Mode looks
    /// broken, and the switch is in Settings for anyone who wants it.
    var pauseInLowPowerMode: Bool = false
    /// Bumped when a default changes, so an existing install can pick the new
    /// default up once without overwriting a choice made later.
    var settingsVersion: Int = 1
    var pauseOnBattery: Bool = false
    /// Off by default: some window managers keep the desktop hidden from the
    /// occlusion check, and a desktop that silently goes black is worse than a
    /// wallpaper that keeps decoding.
    var pauseWhenDesktopHidden: Bool = false
    var showSponsors: Bool = true
    var launchAtLogin: Bool = false
    var animateBackdrop: Bool = true
    /// Set when the person chooses "Don't ask again" in the yt-dlp prompt, so
    /// Glint stops offering to install it at launch.
    var ytDlpPromptDismissed: Bool = false
    /// Look for a newer Glint at launch and once a day. Nothing is installed
    /// without a press of the button.
    var checkForUpdates: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        globalItemID = try container.decodeIfPresent(UUID.self, forKey: .globalItemID)
        defaultPlayback = try container.decodeIfPresent(PlaybackSettings.self, forKey: .defaultPlayback) ?? PlaybackSettings()
        importResolution = try container.decodeIfPresent(ResolutionChoice.self, forKey: .importResolution) ?? .p2160
        importFrameRate = try container.decodeIfPresent(FrameRateChoice.self, forKey: .importFrameRate) ?? .fps60
        pauseInLowPowerMode = try container.decodeIfPresent(Bool.self, forKey: .pauseInLowPowerMode) ?? false

        // Version 1 stopped pausing in Low Power Mode by default. Installs from
        // before that never chose the setting, so they move to the new default
        // once instead of staying silently paused.
        if try container.decodeIfPresent(Int.self, forKey: .settingsVersion) == nil {
            pauseInLowPowerMode = false
        }
        settingsVersion = 1
        pauseOnBattery = try container.decodeIfPresent(Bool.self, forKey: .pauseOnBattery) ?? false
        pauseWhenDesktopHidden = try container.decodeIfPresent(Bool.self, forKey: .pauseWhenDesktopHidden) ?? false
        showSponsors = try container.decodeIfPresent(Bool.self, forKey: .showSponsors) ?? true
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        animateBackdrop = try container.decodeIfPresent(Bool.self, forKey: .animateBackdrop) ?? true
        ytDlpPromptDismissed = try container.decodeIfPresent(Bool.self, forKey: .ytDlpPromptDismissed) ?? false
        checkForUpdates = try container.decodeIfPresent(Bool.self, forKey: .checkForUpdates) ?? true
    }
}
