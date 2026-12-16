// Copyright (c) 2026 Mostiiima / NYK555 (ported for NinebotDash)
// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Voice architecture ported from Mostiiima/NinebotDash-VoiceiOS (GPL-3.0).

#if os(iOS)
import AVFoundation
import Foundation

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

@MainActor
final class VoiceNavigationManager: NSObject {
    var isEnabled: Bool = false {
        didSet { if !isEnabled { stopAndClear() } }
    }

    /// 0…1, relative to the system volume.
    var volume: Float = 0.8
    /// `AVSpeechUtterance` rate; ~0.51 reads naturally at riding speed.
    var rate: Float = 0.51

    var density: VoiceAnnounceDensity = .standard {
        didSet { planner.density = density }
    }

    var onLog: ((String) -> Void)?

    private var synthesizer: AVSpeechSynthesizer?
    private var voice: AVSpeechSynthesisVoice?
    private var hasResolvedVoice = false
    private var audioObserversRegistered = false
    private var planner = VoiceAnnouncementPlanner()

    private struct PendingSpeech {
        let utterance: AVSpeechUtterance
        let priority: VoiceAnnouncePriority
    }

    private static let maxQueueDepth = 3

    private var current: PendingSpeech?
    private var queue: [PendingSpeech] = []
    private var sessionActive = false
    private var lastArrivalKey: String?
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        // Keep cold launch free of AVSpeechSynthesizer / AVAudioSession initialization;
        // resources are created lazily on first actual speech request.
    }

    private func ensureSynthesizer() -> AVSpeechSynthesizer {
        if let existing = synthesizer {
            return existing
        }
        let synth = AVSpeechSynthesizer()
        synth.delegate = self
        synthesizer = synth
        if !hasResolvedVoice {
            hasResolvedVoice = true
            voice = Self.resolveVoice()
        }
        if !audioObserversRegistered {
            audioObserversRegistered = true
            registerAudioObservers()
        }
        return synth
    }

    deinit {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    // MARK: - Session lifecycle

    func setSessionActive(_ active: Bool) {
        guard sessionActive != active else { return }
        sessionActive = active
        if !active { stopAndClear() }
    }

    func beginSession(destination: String, totalMeters: Double, isReroute: Bool) {
        sessionActive = true
        lastArrivalKey = nil
        planner.beginRoute()
        if isReroute {
            announce(VoiceAnnouncementPlanner.rerouteSucceeded(destination: destination))
        } else {
            announce(VoiceAnnouncementPlanner.planningSucceeded(destination: destination, totalMeters: totalMeters))
        }
    }

    func endSession(keepSpeaking: Bool = false) {
        sessionActive = false
        planner.endRoute()
        lastArrivalKey = nil
        if keepSpeaking {
            queue.removeAll()
            if synthesizer != nil && current == nil && synthesizer?.isSpeaking != true {
                AudioSessionCoordinator.shared.setSpeechActive(false)
            }
        } else {
            stopAndClear()
        }
    }

    // MARK: - Inputs

    func consumeHUD(_ hud: NavigationHUDState) {
        guard isEnabled, sessionActive, !hud.isDemoRoute else { return }
        guard let line = planner.plan(hud: hud, now: ProcessInfo.processInfo.systemUptime) else { return }
        speak(line.text, priority: line.priority)
    }

    func announceArrival(destination: String) {
        guard isEnabled, sessionActive else { return }
        let key = "\(planner.epoch)|\(destination)"
        guard lastArrivalKey != key else { return }
        lastArrivalKey = key
        speak(VoiceAnnouncementPlanner.arrived().text, priority: .high)
    }

    func announce(_ announcement: VoiceAnnouncement) {
        guard isEnabled, sessionActive else { return }
        speak(announcement.text, priority: announcement.priority)
    }

    func playSample() {
        speak(VoiceAnnouncementPlanner.sample().text, priority: .high)
    }

    func stopAndClear() {
        queue.removeAll()
        let hadActiveSpeech = (current != nil) || (synthesizer?.isSpeaking == true)
        current = nil
        if let synth = synthesizer, synth.isSpeaking {
            synth.stopSpeaking(at: .immediate)
        }
        if hadActiveSpeech {
            AudioSessionCoordinator.shared.setSpeechActive(false)
        }
    }

    // MARK: - Queue

    private func speak(_ text: String, priority: VoiceAnnouncePriority) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let synth = ensureSynthesizer()
        let utterance = makeUtterance(trimmed)
        let pending = PendingSpeech(utterance: utterance, priority: priority)

        if let current, priority > current.priority {
            queue.removeAll { $0.priority < priority }
            synth.stopSpeaking(at: .immediate)
            self.current = pending
            startSpeech(pending, using: synth)
            return
        }
        if current == nil && !synth.isSpeaking {
            current = pending
            startSpeech(pending, using: synth)
            return
        }
        if queue.count >= Self.maxQueueDepth {
            queue.removeAll { $0.priority < priority }
            while queue.count >= Self.maxQueueDepth {
                queue.removeFirst()
            }
        }
        queue.append(pending)
    }

    private func startSpeech(_ pending: PendingSpeech, using synth: AVSpeechSynthesizer? = nil) {
        let activeSynth = synth ?? ensureSynthesizer()
        AudioSessionCoordinator.shared.setSpeechActive(true)
        activeSynth.speak(pending.utterance)
    }

    private func advance(from utterance: AVSpeechUtterance) {
        guard let current, current.utterance === utterance else { return }
        self.current = nil

        if !queue.isEmpty {
            let next = queue.removeFirst()
            self.current = next
            startSpeech(next)
            return
        }
        AudioSessionCoordinator.shared.setSpeechActive(false)
    }

    // MARK: - Utterance construction

    private func makeUtterance(_ text: String) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = rate
        utterance.volume = max(0.0, min(1.0, volume))
        utterance.pitchMultiplier = 1.0
        utterance.preUtteranceDelay = 0
        utterance.postUtteranceDelay = 0.05
        return utterance
    }

    private static func resolveVoice() -> AVSpeechSynthesisVoice? {
        // Keep the original system Mandarin voice used by the earlier implementation.
        // Do not rank installed enhanced voices: that changes the rider's familiar voice.
        return AVSpeechSynthesisVoice(language: "zh-CN")
    }

    // MARK: - Audio session notifications

    private func registerAudioObservers() {
        let center = NotificationCenter.default
        let interruption = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            Task { @MainActor in self?.handleInterruption(note) }
        }
        let routeChange = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            Task { @MainActor in self?.handleRouteChange(note) }
        }
        observers = [interruption, routeChange]
    }

    private func handleInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
               let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
               let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            // Stopping explicitly (not just clearing `current`) matters: otherwise the interrupted
            // utterance is cancelled while current==nil, advance() returns early, and the ducked
            // session is NEVER released.
            stopAndClear()
            AudioSessionCoordinator.shared.forceRelease()
            onLog?("来电打断，已暂停语音导航播报")
        case .ended:
            AudioSessionCoordinator.shared.setSpeechActive(false)
            onLog?("通话结束，语音导航恢复")
        @unknown default:
            break
        }
    }

    private func handleRouteChange(_ notification: Notification) {
        guard let info = notification.userInfo,
               let raw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
               let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        guard reason == .oldDeviceUnavailable || reason == .newDeviceAvailable else { return }
        onLog?("音频输出设备已切换，语音将通过当前设备播放")
    }
}

extension VoiceNavigationManager: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.advance(from: utterance) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.advance(from: utterance) }
    }
}
#endif
