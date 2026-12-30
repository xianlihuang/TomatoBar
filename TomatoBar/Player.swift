import AVFoundation
import Combine
import SwiftUI

enum TBBackgroundSound: String, CaseIterable, Identifiable {
    case ticking, rain, waves, wind, stream, forest, fire, storm

    var id: String { rawValue }

    var assetName: String { rawValue }

    var fileTypeHint: AVFileType {
        self == .ticking ? .wav : .m4a
    }
}

final class TBPlayer: ObservableObject {
    enum Sound {
        case windup, ding, background
    }

    // MARK: - Preferences

    @Published var isWindupEnabled: Bool {
        didSet {
            defaults.set(isWindupEnabled, forKey: TBPreferences.windupEnabled)
            if isWindupEnabled {
                if windupVolume <= 0 {
                    windupVolume = 0.8
                }
            } else {
                windupSound?.stop()
            }
        }
    }

    @Published var windupVolume: Double {
        didSet {
            defaults.set(windupVolume, forKey: TBPreferences.windupVolume)
            applyVolume(windupSound, windupVolume)
            if windupVolume <= 0 {
                windupSound?.stop()
            }
        }
    }

    @Published var isDingEnabled: Bool {
        didSet {
            defaults.set(isDingEnabled, forKey: TBPreferences.dingEnabled)
            if isDingEnabled {
                if dingVolume <= 0 {
                    dingVolume = 0.8
                }
            } else {
                dingSound?.stop()
            }
        }
    }

    @Published var dingVolume: Double {
        didSet {
            defaults.set(dingVolume, forKey: TBPreferences.dingVolume)
            applyVolume(dingSound, dingVolume)
            if dingVolume <= 0 {
                dingSound?.stop()
            }
        }
    }

    @Published var isBackgroundSoundEnabled: Bool {
        didSet {
            defaults.set(isBackgroundSoundEnabled, forKey: TBPreferences.backgroundSoundEnabled)
            if isBackgroundSoundEnabled {
                if backgroundVolume <= 0 {
                    backgroundVolume = 0.8
                } else {
                    resumeBackgroundIfNeeded()
                }
            } else {
                if isPreviewingBackground {
                    cancelBackgroundPreview()
                    backgroundPlayer?.stop()
                    backgroundPlayer?.currentTime = 0
                    releaseBackgroundPlayerIfIdle()
                }
                if isBackgroundPlaying && !isPausedByTimer {
                    fadeOutBackground()
                } else {
                    cancelBackgroundFade()
                    backgroundPlayer?.stop()
                    backgroundPlayer?.currentTime = 0
                    releaseBackgroundPlayerIfIdle()
                }
            }
        }
    }

    @Published var backgroundSound: TBBackgroundSound {
        didSet {
            guard oldValue != backgroundSound else {
                return
            }
            defaults.set(backgroundSound.rawValue, forKey: TBPreferences.backgroundSoundName)

            let wasPreviewing = isPreviewingBackground
            cancelBackgroundPreview()
            cancelBackgroundFade()
            backgroundPlayer?.stop()
            backgroundPlayer?.currentTime = 0
            backgroundPlayer = nil
            loadedBackgroundSound = nil

            let stored = storedVolume(for: backgroundSound)
            isLoadingSoundVolume = true
            backgroundVolume = stored
            isLoadingSoundVolume = false

            if wasPreviewing {
                resumeBackgroundPreview()
            } else if isBackgroundPlaying {
                resumeBackgroundIfNeeded()
            }
        }
    }

    @Published var backgroundVolume: Double {
        didSet {
            guard !isLoadingSoundVolume else {
                return
            }
            defaults.set(backgroundVolume, forKey: volumeKey(for: backgroundSound))
            defaults.set(backgroundVolume, forKey: TBPreferences.backgroundVolume)
            applyVolume(backgroundPlayer, backgroundVolume, fadeDuration: 0.06)

            if backgroundVolume <= 0 {
                if isPreviewingBackground {
                    cancelBackgroundPreview()
                }
                if isBackgroundPlaying && !isPausedByTimer {
                    cancelBackgroundFade()
                    backgroundPlayer?.stop()
                    backgroundPlayer?.currentTime = 0
                    releaseBackgroundPlayerIfIdle()
                } else {
                    backgroundPlayer?.stop()
                    backgroundPlayer?.currentTime = 0
                    releaseBackgroundPlayerIfIdle()
                }
            } else {
                resumeBackgroundIfNeeded()
            }
        }
    }

    @Published private(set) var isPreviewingBackground = false
    @Published private(set) var isBackgroundPlaying = false
    @Published private(set) var isPausedByTimer = false

    /// True only while the timer is actively running and the ambience should
    /// be audible as part of a focus session. A paused session still counts
    /// as playing for bookkeeping, but previews and sound switching are
    /// quiet there, so it is excluded here.
    var isBackgroundActivelyPlaying: Bool {
        isBackgroundPlaying && !isPausedByTimer
    }

    private let defaults: UserDefaults
    private var windupSound: AVAudioPlayer?
    private var dingSound: AVAudioPlayer?
    private var windupReleaseWorkItem: DispatchWorkItem?
    private var dingReleaseWorkItem: DispatchWorkItem?

    /// The active ambience player. Loaded lazily and released when the user
    /// switches to another sound or stops focusing, so only one loop occupies
    /// memory and idle keeps no decoded audio buffers around.
    private var backgroundPlayer: AVAudioPlayer?
    private var loadedBackgroundSound: TBBackgroundSound?
    private var previewWorkItem: DispatchWorkItem?
    private var previewFadeWorkItem: DispatchWorkItem?
    private var backgroundFadeWorkItem: DispatchWorkItem?
    private var isLoadingSoundVolume = false

    private let backgroundFadeIn: TimeInterval = 1.2
    private let backgroundFadeOut: TimeInterval = 0.8
    private let previewDuration: TimeInterval = 2.6
    private let previewFadeOut: TimeInterval = 0.6

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let selectedSound = TBBackgroundSound(
            rawValue: defaults.string(forKey: TBPreferences.backgroundSoundName) ?? ""
        ) ?? .ticking

        // Volume sliders were removed from the UI in 4.0.13; keep every sound
        // at full volume internally so previously saved values (including 0)
        // cannot leave a sound silent with no way to raise it.
        windupVolume = 1
        dingVolume = 1
        backgroundSound = selectedSound
        backgroundVolume = 1

        isWindupEnabled = (defaults.object(forKey: TBPreferences.windupEnabled) as? Bool) ?? true
        isDingEnabled = (defaults.object(forKey: TBPreferences.dingEnabled) as? Bool) ?? true
        isBackgroundSoundEnabled = (defaults.object(forKey: TBPreferences.backgroundSoundEnabled) as? Bool) ?? true

        // Audio players are created on first use. Loading AVFoundation and
        // decoding the WAV assets at launch added several megabytes to the
        // idle footprint even when no timer was ever started.
    }

    deinit {
        windupReleaseWorkItem?.cancel()
        dingReleaseWorkItem?.cancel()
        previewWorkItem?.cancel()
        previewFadeWorkItem?.cancel()
        backgroundFadeWorkItem?.cancel()
    }

    // MARK: - Playback

    func playWindup() {
        guard isWindupEnabled, windupVolume > 0 else {
            return
        }
        windupReleaseWorkItem?.cancel()
        windupReleaseWorkItem = nil
        if windupSound == nil {
            windupSound = Self.makePlayer(named: "windup", fileTypeHint: .wav)
            applyVolume(windupSound, windupVolume)
        }
        windupSound?.stop()
        windupSound?.currentTime = 0
        windupSound?.play()
        scheduleRelease(
            of: .windup,
            after: (windupSound?.duration ?? 0) + 0.2
        )
    }

    func playDing() {
        guard isDingEnabled, dingVolume > 0 else {
            return
        }
        dingReleaseWorkItem?.cancel()
        dingReleaseWorkItem = nil
        if dingSound == nil {
            dingSound = Self.makePlayer(named: "ding", fileTypeHint: .wav)
            applyVolume(dingSound, dingVolume)
        }
        dingSound?.stop()
        dingSound?.currentTime = 0
        dingSound?.play()
        scheduleRelease(
            of: .ding,
            after: (dingSound?.duration ?? 0) + 0.2
        )
    }

    private func scheduleRelease(of sound: Sound, after delay: TimeInterval) {
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            switch sound {
            case .windup:
                self.windupSound?.stop()
                self.windupSound = nil
                self.windupReleaseWorkItem = nil
                Self.reclaimAudioMemory()
            case .ding:
                self.dingSound?.stop()
                self.dingSound = nil
                self.dingReleaseWorkItem = nil
                Self.reclaimAudioMemory()
            case .background:
                break
            }
        }
        switch sound {
        case .windup:
            windupReleaseWorkItem = workItem
        case .ding:
            dingReleaseWorkItem = workItem
        case .background:
            break
        }
        DispatchQueue.main.asyncAfter(
            deadline: .now() + max(delay, 0.1),
            execute: workItem
        )
    }

    func startBackgroundSound() {
        cancelBackgroundPreview()
        cancelBackgroundFade()
        isBackgroundPlaying = true
        isPausedByTimer = false
        guard isBackgroundSoundEnabled, backgroundVolume > 0,
              let player = loadBackgroundPlayer()
        else {
            return
        }
        player.stop()
        player.currentTime = 0
        player.volume = 0
        player.play()
        player.setVolume(Float(Self.clamp(backgroundVolume)), fadeDuration: backgroundFadeIn)
    }

    func stopBackgroundSound() {
        cancelBackgroundPreview()
        isBackgroundPlaying = false
        isPausedByTimer = false
        fadeOutBackground()
    }

    func pauseBackgroundSound() {
        guard isBackgroundPlaying else {
            return
        }
        isPausedByTimer = true
        fadeOutBackground()
    }

    func resumeBackgroundSound() {
        guard isBackgroundPlaying else {
            return
        }
        isPausedByTimer = false
        // A sound-chip preview started while paused must not fight with the
        // resumed focus session: drop its pending stop/fade and hand the
        // player back to the session.
        cancelBackgroundPreview()
        resumeBackgroundIfNeeded()
    }

    func stopAll() {
        windupReleaseWorkItem?.cancel()
        windupReleaseWorkItem = nil
        dingReleaseWorkItem?.cancel()
        dingReleaseWorkItem = nil
        cancelBackgroundPreview()
        cancelBackgroundFade()
        isBackgroundPlaying = false
        isPausedByTimer = false
        [windupSound, dingSound, backgroundPlayer].forEach {
            $0?.stop()
            $0?.currentTime = 0
        }
        windupSound = nil
        dingSound = nil
        backgroundPlayer = nil
        loadedBackgroundSound = nil
        Self.reclaimAudioMemory()
    }

    func preview(_ sound: Sound) {
        switch sound {
        case .windup:
            playWindup()
        case .ding:
            playDing()
        case .background:
            toggleBackgroundPreview()
        }
    }

    func resetSettings() {
        let wasRunning = isBackgroundPlaying
        let wasPaused = isPausedByTimer
        let wasPreviewing = isPreviewingBackground

        isBackgroundPlaying = false
        isPausedByTimer = false
        cancelBackgroundPreview()
        cancelBackgroundFade()
        backgroundPlayer?.stop()
        backgroundPlayer?.currentTime = 0
        backgroundPlayer = nil
        loadedBackgroundSound = nil

        for sound in TBBackgroundSound.allCases {
            defaults.removeObject(forKey: volumeKey(for: sound))
        }
        defaults.removeObject(forKey: TBPreferences.tickingVolume)
        defaults.removeObject(forKey: TBPreferences.backgroundVolume)

        isWindupEnabled = true
        windupVolume = 1
        isDingEnabled = true
        dingVolume = 1
        isBackgroundSoundEnabled = true
        backgroundSound = .ticking
        backgroundVolume = 1

        if wasRunning {
            startBackgroundSound()
            if wasPaused {
                pauseBackgroundSound()
            }
        } else if wasPreviewing {
            resumeBackgroundPreview()
        }
    }

    // MARK: - Background preview

    private func toggleBackgroundPreview() {
        if isPreviewingBackground {
            cancelBackgroundPreview()
            backgroundPlayer?.stop()
            backgroundPlayer?.currentTime = 0
            releaseBackgroundPlayerIfIdle()
            return
        }

        // Never let a short preview interrupt the ambience of an active focus
        // interval. Idle, breaks and a paused timer may still be previewed.
        guard !isBackgroundActivelyPlaying else {
            return
        }

        guard isBackgroundSoundEnabled, backgroundVolume > 0 else {
            return
        }
        resumeBackgroundPreview()
    }

    /// Give immediate feedback when the user picks an ambience while no focus
    /// session is actively running it (idle, break, or paused). During an
    /// active focus the change is already audible through `backgroundSound`.
    func previewSelectedBackgroundIfIdle() {
        guard !isBackgroundActivelyPlaying,
              isBackgroundSoundEnabled,
              backgroundVolume > 0
        else {
            return
        }
        resumeBackgroundPreview()
    }

    /// Stop a running sound-chip preview when its popover goes away instead
    /// of letting a sample keep playing (and keep the decoded loop allocated)
    /// after the controls that started it have closed.
    func stopBackgroundPreview() {
        guard isPreviewingBackground else {
            return
        }
        cancelBackgroundPreview()
        backgroundPlayer?.stop()
        backgroundPlayer?.currentTime = 0
        if let player = backgroundPlayer {
            player.volume = Float(Self.clamp(backgroundVolume))
        }
        releaseBackgroundPlayerIfIdle()
    }

    private func resumeBackgroundPreview() {
        cancelBackgroundPreview()
        guard isBackgroundSoundEnabled, backgroundVolume > 0,
              let player = loadBackgroundPlayer()
        else {
            isPreviewingBackground = false
            return
        }

        cancelBackgroundFade()
        player.stop()
        player.currentTime = 0
        player.volume = 0
        player.play()
        player.setVolume(Float(Self.clamp(backgroundVolume)), fadeDuration: 0.4)
        isPreviewingBackground = true

        let fadeItem = DispatchWorkItem { [weak self] in
            guard let self, self.isPreviewingBackground else {
                return
            }
            self.backgroundPlayer?.setVolume(0, fadeDuration: self.previewFadeOut)
        }
        previewFadeWorkItem = fadeItem
        DispatchQueue.main.asyncAfter(
            deadline: .now() + max(previewDuration - previewFadeOut, 0),
            execute: fadeItem
        )

        let stopItem = DispatchWorkItem { [weak self] in
            guard let self, self.isPreviewingBackground else {
                return
            }
            self.isPreviewingBackground = false
            self.previewWorkItem = nil
            self.previewFadeWorkItem = nil
            if !self.isBackgroundActivelyPlaying {
                self.backgroundPlayer?.stop()
                self.backgroundPlayer?.currentTime = 0
                if let player = self.backgroundPlayer {
                    player.volume = Float(Self.clamp(self.backgroundVolume))
                }
                self.releaseBackgroundPlayerIfIdle()
            }
        }
        previewWorkItem = stopItem
        DispatchQueue.main.asyncAfter(deadline: .now() + previewDuration, execute: stopItem)
    }

    private func cancelBackgroundPreview() {
        previewWorkItem?.cancel()
        previewWorkItem = nil
        previewFadeWorkItem?.cancel()
        previewFadeWorkItem = nil
        if isPreviewingBackground {
            isPreviewingBackground = false
            if let player = backgroundPlayer, !isBackgroundPlaying || isPausedByTimer {
                player.setVolume(0, fadeDuration: 0)
            }
        }
    }

    // MARK: - Background playback helpers

    private func resumeBackgroundIfNeeded() {
        guard isBackgroundPlaying,
              isBackgroundSoundEnabled,
              backgroundVolume > 0,
              !isPreviewingBackground,
              !isPausedByTimer,
              let player = loadBackgroundPlayer()
        else {
            return
        }

        cancelBackgroundFade()
        if !player.isPlaying {
            player.currentTime = 0
            player.volume = 0
            player.play()
            player.setVolume(Float(Self.clamp(backgroundVolume)), fadeDuration: backgroundFadeIn)
        } else {
            player.setVolume(Float(Self.clamp(backgroundVolume)), fadeDuration: 0.25)
        }
    }

    private func fadeOutBackground() {
        cancelBackgroundFade()
        guard let player = backgroundPlayer else {
            return
        }
        player.setVolume(0, fadeDuration: backgroundFadeOut)
        let workItem = DispatchWorkItem { [weak self] in
            guard let self, let current = self.backgroundPlayer else {
                return
            }
            current.stop()
            current.currentTime = 0
            current.volume = Float(Self.clamp(self.backgroundVolume))
            self.backgroundFadeWorkItem = nil
            // A finished focus interval or a pause no longer needs the loop
            // in memory; resuming or previewing reloads it on demand.
            if !self.isBackgroundPlaying || self.isPausedByTimer {
                self.backgroundPlayer = nil
                self.loadedBackgroundSound = nil
                Self.reclaimAudioMemory()
            }
        }
        backgroundFadeWorkItem = workItem
        DispatchQueue.main.asyncAfter(
            deadline: .now() + backgroundFadeOut,
            execute: workItem
        )
    }

    private func cancelBackgroundFade() {
        backgroundFadeWorkItem?.cancel()
        backgroundFadeWorkItem = nil
    }

    /// Release the decoded loop once nothing needs it. The next preview or
    /// focus interval reloads it from the asset catalog on demand.
    private func releaseBackgroundPlayerIfIdle() {
        guard !isBackgroundActivelyPlaying, !isPreviewingBackground else {
            return
        }
        guard backgroundPlayer != nil || loadedBackgroundSound != nil else {
            return
        }
        backgroundPlayer = nil
        loadedBackgroundSound = nil
        Self.reclaimAudioMemory()
    }

    /// Audio decoding leaves large freed arenas resident. Return them to the
    /// system as soon as a clip or loop is released so idle stays lean.
    private static func reclaimAudioMemory() {
        malloc_zone_pressure_relief(nil, 0)
    }

    private func loadBackgroundPlayer() -> AVAudioPlayer? {
        if loadedBackgroundSound == backgroundSound, let backgroundPlayer {
            return backgroundPlayer
        }

        backgroundPlayer?.stop()
        backgroundPlayer = nil
        loadedBackgroundSound = nil

        guard let player = Self.makePlayer(
            named: backgroundSound.assetName,
            fileTypeHint: backgroundSound.fileTypeHint
        ) else {
            return nil
        }
        player.numberOfLoops = -1
        player.setVolume(Float(Self.clamp(backgroundVolume)), fadeDuration: 0)
        player.prepareToPlay()
        backgroundPlayer = player
        loadedBackgroundSound = backgroundSound
        return player
    }

    // MARK: - Volume

    private func volumeKey(for sound: TBBackgroundSound) -> String {
        "backgroundVolume.\(sound.rawValue)"
    }

    private func storedVolume(for sound: TBBackgroundSound) -> Double {
        if let value = defaults.object(forKey: volumeKey(for: sound)) as? Double {
            return Self.clamp(value)
        }
        if sound == .ticking,
           let legacy = defaults.object(forKey: TBPreferences.tickingVolume) as? Double
        {
            return Self.clamp(legacy)
        }
        if let shared = defaults.object(forKey: TBPreferences.backgroundVolume) as? Double {
            return Self.clamp(shared)
        }
        return 1
    }

    private func applyVolume(_ player: AVAudioPlayer?, _ volume: Double, fadeDuration: TimeInterval = 0) {
        player?.setVolume(Float(Self.clamp(volume)), fadeDuration: fadeDuration)
    }

    private static func clamp(_ volume: Double) -> Double {
        min(max(volume, 0), 2)
    }

    private static func makePlayer(named name: String, fileTypeHint: AVFileType) -> AVAudioPlayer? {
        guard let asset = NSDataAsset(name: name) else {
            print("sound asset missing: \(name)")
            return nil
        }

        do {
            return try AVAudioPlayer(data: asset.data, fileTypeHint: fileTypeHint.rawValue)
        } catch {
            print("cannot create audio player for \(name): \(error)")
            return nil
        }
    }
}
