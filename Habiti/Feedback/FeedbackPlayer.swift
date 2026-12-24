import AVFoundation
import CoreHaptics
import HabitiCore
import UIKit

/// The feedback that can be played (design section 2.3).
enum FeedbackKind: Equatable {
    /// One of the five moments, with its haptic pattern and sound (HAP-01).
    case moment(FeedbackMoment)
    /// The selection tap: switching view or tab, and logs that don't change the outcome.
    case selection
    /// A soft, low tap when a completed habit is undone.
    case undo
    /// The warning pattern when a habit is deleted.
    case warning
    /// A tick while a list scrolls (HAP-06).
    case scrollTick
    /// A faint tap when Day view settles on a date line (HAP-07).
    case snap
}

/// Something that plays feedback. The app uses `FeedbackPlayer`; tests can use a stand-in.
@MainActor
protocol FeedbackPlaying {
    func play(_ kind: FeedbackKind, settings: AppSettings)
}

/// Plays Habiti's haptics and sounds (spec section 8).
///
/// - Each moment is one AHAP file per sound style, containing the haptic pattern and the sound, so
///   they are always in sync (HAP-01). The files are made by scripts/make_sounds.py.
/// - Sounds use the "ambient" audio category, so they respect the ring/silent switch, mix with
///   music and never interrupt a podcast (HAP-02).
/// - Without haptics (iPad, or haptics switched off) only the sound plays; with sounds off only the
///   haptic plays (HAP-03).
@MainActor
final class FeedbackPlayer: FeedbackPlaying {
    static let shared = FeedbackPlayer()

    private var engine: CHHapticEngine?
    private var engineRunning = false
    private var audioResources: [String: CHHapticAudioResourceID] = [:]
    private let soundPlayer = SoundPlayer()
    private var patterns: [String: [String: Any]] = [:]
    /// iOS's own selection tick has no strength to set, so a stronger tap takes its place (HAP-05).
    private let selection = UIImpactFeedbackGenerator(style: .medium)
    private let softImpact = UIImpactFeedbackGenerator(style: .soft)
    private let notification = UINotificationFeedbackGenerator()
    /// A little lighter than a change of screen, because it repeats.
    private let scrollTick = UIImpactFeedbackGenerator(style: .medium)

    /// Whether this device has a Taptic Engine. iPads don't (spec 4.17 hides the switch there).
    let supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    private init() {
        configureAudioSession()
    }

    private func configureAudioSession() {
        // HAP-02: ambient respects the silent switch and mixes with other audio.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
    }

    private func startEngine() -> CHHapticEngine? {
        if let engine, engineRunning { return engine }
        guard supportsHaptics else { return nil }
        do {
            let engine = try engine ?? CHHapticEngine(audioSession: AVAudioSession.sharedInstance())
            engine.isAutoShutdownEnabled = true
            engine.playsHapticsOnly = false
            engine.stoppedHandler = { [weak self] _ in
                Task { @MainActor in self?.engineRunning = false }
            }
            engine.resetHandler = { [weak self] in
                Task { @MainActor in
                    self?.engineRunning = false
                    self?.audioResources = [:]
                }
            }
            try engine.start()
            self.engine = engine
            engineRunning = true
            return engine
        } catch {
            engineRunning = false
            return nil
        }
    }

    // MARK: Playing

    func play(_ kind: FeedbackKind, settings: AppSettings) {
        switch kind {
        case .moment(let moment):
            playMoment(moment, style: settings.soundStyle, haptics: settings.hapticsOn, sounds: settings.soundsOn)
        case .selection:
            if settings.hapticsOn { selection.impactOccurred(intensity: 0.7) }
        case .undo:
            if settings.hapticsOn { softImpact.impactOccurred(intensity: 1) }
        case .warning:
            if settings.hapticsOn { playWarning() }
        case .scrollTick:
            #if DEBUG
            ScrollHapticCount.shared.ticks += 1
            #endif
            guard settings.hapticsOn else { return }
            scrollTick.impactOccurred(intensity: 0.6)
            // Keeps the Taptic Engine awake for the next one.
            scrollTick.prepare()
        case .snap:
            #if DEBUG
            ScrollHapticCount.shared.snaps += 1
            #endif
            if settings.hapticsOn { softImpact.impactOccurred(intensity: 0.7) }
        }
    }

    /// Plays one moment in one style, also used by the previews in Settings and the feedback lab.
    func playMoment(_ moment: FeedbackMoment, style: SoundStyle, haptics: Bool, sounds: Bool) {
        let name = "\(style.rawValue)-\(moment.rawValue)"
        let useHaptics = haptics && supportsHaptics
        if useHaptics, let engine = startEngine(), let pattern = pattern(named: name, engine: engine, sounds: sounds) {
            do {
                let player = try engine.makePlayer(with: pattern)
                try player.start(atTime: CHHapticTimeImmediate)
                return
            } catch {
                // Fall through to the sound on its own.
            }
        }
        if sounds {
            soundPlayer.play(name)
        }
    }

    /// Two full taps, each with a short buzz under it. iOS's own warning has no strength to set, so it only
    /// stands in when the pattern can't play.
    private func playWarning() {
        guard supportsHaptics else { return }
        let events = [0, 0.16].flatMap { time in
            [
                CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5),
                ], relativeTime: time),
                CHHapticEvent(eventType: .hapticContinuous, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.8),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5),
                ], relativeTime: time, duration: 0.06),
            ]
        }
        do {
            guard let engine = startEngine() else { throw CancellationError() }
            try engine.makePlayer(with: CHHapticPattern(events: events, parameters: [])).start(atTime: CHHapticTimeImmediate)
        } catch {
            notification.notificationOccurred(.warning)
        }
    }

    // MARK: AHAP files

    /// Reads an AHAP file into Core Haptics events. The audio event refers to the sound file next to
    /// it, which is registered with the engine; with sounds off it is left out.
    private func pattern(named name: String, engine: CHHapticEngine, sounds: Bool) -> CHHapticPattern? {
        guard let dictionary = ahap(named: name), let entries = dictionary["Pattern"] as? [[String: Any]] else { return nil }
        var events: [CHHapticEvent] = []
        var curves: [CHHapticParameterCurve] = []
        for entry in entries {
            if let event = entry["Event"] as? [String: Any] {
                let time = event["Time"] as? Double ?? 0
                let parameters = (event["EventParameters"] as? [[String: Any]] ?? []).compactMap(Self.eventParameter)
                switch event["EventType"] as? String {
                case "HapticTransient":
                    events.append(CHHapticEvent(eventType: .hapticTransient, parameters: parameters, relativeTime: time))
                case "HapticContinuous":
                    let duration = event["EventDuration"] as? Double ?? 0.1
                    events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: parameters, relativeTime: time, duration: duration))
                case "AudioCustom":
                    guard sounds, let file = event["EventWaveformPath"] as? String, let id = audioResource(file, engine: engine) else { continue }
                    events.append(CHHapticEvent(audioResourceID: id, parameters: parameters, relativeTime: time))
                default:
                    continue
                }
            } else if let curve = entry["ParameterCurve"] as? [String: Any] {
                let time = curve["Time"] as? Double ?? 0
                let points = (curve["ParameterCurveControlPoints"] as? [[String: Any]] ?? []).map {
                    CHHapticParameterCurve.ControlPoint(relativeTime: $0["Time"] as? Double ?? 0, value: Float($0["ParameterValue"] as? Double ?? 0))
                }
                curves.append(CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: points, relativeTime: time))
            }
        }
        return try? CHHapticPattern(events: events, parameterCurves: curves)
    }

    private func ahap(named name: String) -> [String: Any]? {
        if let cached = patterns[name] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "ahap"),
              let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        patterns[name] = object
        return object
    }

    private func audioResource(_ file: String, engine: CHHapticEngine) -> CHHapticAudioResourceID? {
        if let id = audioResources[file] { return id }
        let name = (file as NSString).deletingPathExtension
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav"),
              let id = try? engine.registerAudioResource(url) else { return nil }
        audioResources[file] = id
        return id
    }

    private static func eventParameter(_ entry: [String: Any]) -> CHHapticEventParameter? {
        guard let id = entry["ParameterID"] as? String, let value = entry["ParameterValue"] as? Double else { return nil }
        switch id {
        case "HapticIntensity": return CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(value))
        case "HapticSharpness": return CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(value))
        case "AudioVolume": return CHHapticEventParameter(parameterID: .audioVolume, value: Float(value))
        default: return nil
        }
    }
}

/// Plays sounds without haptics, away from the main thread: starting a sound makes iOS set up its audio,
/// which can hold up the screen for a moment.
private final class SoundPlayer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.lukeavr.habiti.sounds", qos: .userInteractive)
    /// Only used on `queue`.
    private var players: [String: AVAudioPlayer] = [:]

    func play(_ name: String) {
        queue.async { [self] in
            if players[name] == nil, let url = Bundle.main.url(forResource: name, withExtension: "wav") {
                players[name] = try? AVAudioPlayer(contentsOf: url)
            }
            players[name]?.currentTime = 0
            players[name]?.play()
        }
    }
}
