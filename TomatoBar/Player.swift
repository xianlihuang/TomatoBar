import AVFoundation
import Combine
import SwiftUI

enum TBBackgroundSound: String, CaseIterable, Identifiable {
    case ticking, rain, waves, wind

    var id: String { rawValue }

    var assetName: String { rawValue }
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
                }
                backgroundPlayer?.stop()
                backgroundPlayer?.currentTime = 0
            }
        }
    }

    @Published var backgroundSound: TBBackgroundSound {
        didSet {
            guard oldValue != backgroundSound else {
                return
            }
            defaults.set(backgroundSound.rawValue, forKey: TBPreferences.backgroundSoundName)

            // Only the selected sound is kept in memory.
            backgroundPlayer?.stop()
            backgroundPlayer?.currentTime = 0
            backgroundPlayer = nil
            loadedBackgroundSound = nil

            if isPreviewingBackground {
                resumeBackgroundPreview()
            } else if isBackgroundPlaying {
                resumeBackgroundIfNeeded()
            }
        }
    }

    @Published var backgroundVolume: Double {
        didSet {
            defaults.set(backgroundVolume, forKey: TBPreferences.backgroundVolume)
            applyVolume(backgroundPlayer, backgroundVolume)

            if backgroundVolume <= 0 {
                if isPreviewingBackground {
                    cancelBackgroundPreview()
                }
                backgroundPlayer?.stop()
                backgroundPlayer?.currentTime = 0
            } else {
                resumeBackgroundIfNeeded()
            }
        }
    }

    @Published private(set) var isPreviewingBackground = false
    @Published private(set) var isBackgroundPlaying = false

    private let defaults: UserDefaults
    private var windupSound: AVAudioPlayer?
    private var dingSound: AVAudioPlayer?

    /// The active ambience player. Loaded lazily and released when the user
    /// switches to another sound, so only one loop occupies memory.
    private var backgroundPlayer: AVAudioPlayer?
    private var loadedBackgroundSound: TBBackgroundSound?
    private var previewWorkItem: DispatchWorkItem?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let storedWindupVolume = Self.clamp(
            defaults.object(forKey: TBPreferences.windupVolume) as? Double ?? 1
        )
        let storedDingVolume = Self.clamp(
            defaults.object(forKey: TBPreferences.dingVolume) as? Double ?? 1
        )
        let legacyTickingVolume = defaults.object(forKey: TBPreferences.tickingVolume) as? Double
        let storedBackgroundVolume = Self.clamp(
            defaults.object(forKey: TBPreferences.backgroundVolume) as? Double
                ?? legacyTickingVolume
                ?? 1
        )

        windupVolume = storedWindupVolume
        dingVolume = storedDingVolume
        backgroundVolume = storedBackgroundVolume

        isWindupEnabled = (defaults.object(forKey: TBPreferences.windupEnabled) as? Bool)
            ?? (storedWindupVolume > 0)
        isDingEnabled = (defaults.object(forKey: TBPreferences.dingEnabled) as? Bool)
            ?? (storedDingVolume > 0)
        isBackgroundSoundEnabled = (defaults.object(forKey: TBPreferences.backgroundSoundEnabled) as? Bool)
            ?? (storedBackgroundVolume > 0)
        backgroundSound = TBBackgroundSound(
            rawValue: defaults.string(forKey: TBPreferences.backgroundSoundName) ?? ""
        ) ?? .ticking

        windupSound = Self.makePlayer(named: "windup")
        dingSound = Self.makePlayer(named: "ding")

        windupSound?.prepareToPlay()
        dingSound?.prepareToPlay()
        applyVolume(windupSound, windupVolume)
        applyVolume(dingSound, dingVolume)
    }

    deinit {
        previewWorkItem?.cancel()
    }

    // MARK: - Playback

    func playWindup() {
        guard isWindupEnabled, windupVolume > 0 else {
            return
        }
        windupSound?.stop()
        windupSound?.currentTime = 0
        windupSound?.play()
    }

    func playDing() {
        guard isDingEnabled, dingVolume > 0 else {
            return
        }
        dingSound?.stop()
        dingSound?.currentTime = 0
        dingSound?.play()
    }

    func startBackgroundSound() {
        cancelBackgroundPreview()
        isBackgroundPlaying = true
        guard isBackgroundSoundEnabled, backgroundVolume > 0,
              let player = loadBackgroundPlayer()
        else {
            return
        }
        player.stop()
        player.currentTime = 0
        player.play()
    }

    func stopBackgroundSound() {
        cancelBackgroundPreview()
        isBackgroundPlaying = false
        backgroundPlayer?.stop()
        backgroundPlayer?.currentTime = 0
    }

    func stopAll() {
        cancelBackgroundPreview()
        isBackgroundPlaying = false
        [windupSound, dingSound, backgroundPlayer].forEach {
            $0?.stop()
            $0?.currentTime = 0
        }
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

    // MARK: - Background preview

    private func toggleBackgroundPreview() {
        if isPreviewingBackground {
            cancelBackgroundPreview()
            backgroundPlayer?.stop()
            backgroundPlayer?.currentTime = 0
            return
        }

        // Never let a short preview interrupt the ambience of an active focus
        // interval.
        guard !isBackgroundPlaying else {
            return
        }

        guard isBackgroundSoundEnabled, backgroundVolume > 0 else {
            return
        }
        resumeBackgroundPreview()
    }

    private func resumeBackgroundPreview() {
        previewWorkItem?.cancel()
        guard isBackgroundSoundEnabled, backgroundVolume > 0,
              let player = loadBackgroundPlayer()
        else {
            isPreviewingBackground = false
            return
        }

        player.stop()
        player.currentTime = 0
        player.play()
        isPreviewingBackground = true

        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.isPreviewingBackground else {
                return
            }
            self.isPreviewingBackground = false
            self.previewWorkItem = nil
            if !self.isBackgroundPlaying {
                self.backgroundPlayer?.stop()
                self.backgroundPlayer?.currentTime = 0
            }
        }
        previewWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: workItem)
    }

    private func cancelBackgroundPreview() {
        previewWorkItem?.cancel()
        previewWorkItem = nil
        if isPreviewingBackground {
            isPreviewingBackground = false
        }
    }

    // MARK: - Background playback helpers

    private func resumeBackgroundIfNeeded() {
        guard isBackgroundPlaying,
              isBackgroundSoundEnabled,
              backgroundVolume > 0,
              !isPreviewingBackground,
              let player = loadBackgroundPlayer()
        else {
            return
        }
        if !player.isPlaying {
            player.play()
        }
    }

    private func loadBackgroundPlayer() -> AVAudioPlayer? {
        if loadedBackgroundSound == backgroundSound, let backgroundPlayer {
            return backgroundPlayer
        }

        backgroundPlayer?.stop()
        backgroundPlayer = nil
        loadedBackgroundSound = nil

        guard let player = Self.makePlayer(named: backgroundSound.assetName) else {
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

    private func applyVolume(_ player: AVAudioPlayer?, _ volume: Double) {
        player?.setVolume(Float(Self.clamp(volume)), fadeDuration: 0)
    }

    private static func clamp(_ volume: Double) -> Double {
        min(max(volume, 0), 2)
    }

    private static func makePlayer(named name: String) -> AVAudioPlayer? {
        guard let asset = NSDataAsset(name: name) else {
            print("sound asset missing: \(name)")
            return nil
        }

        do {
            return try AVAudioPlayer(data: asset.data, fileTypeHint: AVFileType.wav.rawValue)
        } catch {
            print("cannot create audio player for \(name): \(error)")
            return nil
        }
    }
}
