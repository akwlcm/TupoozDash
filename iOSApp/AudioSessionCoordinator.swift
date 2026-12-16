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

/// Single thread-safe coordinator for the shared `AVAudioSession` used by both
/// `BackgroundKeepAlive` (lock-screen casting) and `VoiceNavigationManager` (TTS ducking).
///
/// Key iOS gotcha: `.duckOthers` is only reliably released by re-issuing `setCategory` WITHOUT
/// `.duckOthers`. While `BackgroundKeepAlive` holds the session we must NEVER call
/// `setActive(false)` when a spoken line finishes — only clear `.duckOthers` to restore the
/// rider's music while preserving lock-screen streaming.
final class AudioSessionCoordinator {
    static let shared = AudioSessionCoordinator()

    /// Diagnostic sink; never carries audio content.
    var onLog: ((String) -> Void)? {
        get { lock.withLock { _onLog } }
        set { lock.withLock { _onLog = newValue } }
    }

    private struct AppliedState: Equatable {
        let active: Bool
        let ducking: Bool
    }

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "NinebotDash.audio.session", qos: .userInitiated)
    private var _onLog: ((String) -> Void)?
    private var keepAliveActive = false
    private var speechWanted = false
    private var speechRestoreWork: DispatchWorkItem?
    private var appliedState: AppliedState?

    private init() {}

    /// Category options currently required for the shared session (used by `BackgroundKeepAlive`
    /// when starting or recovering playback on route/interruption changes).
    var desiredCategoryOptions: AVAudioSession.CategoryOptions {
        lock.withLock {
            speechWanted ? [.mixWithOthers, .duckOthers] : [.mixWithOthers]
        }
    }

    /// Synchronously records whether `BackgroundKeepAlive` currently needs the session active.
    /// When `active == false`, deactivates the session only if voice guidance is also idle.
    func setKeepAliveActive(_ active: Bool) {
        let shouldDeactivateNow: Bool = lock.withLock {
            keepAliveActive = active
            if active {
                appliedState = AppliedState(active: true, ducking: speechWanted)
                return false
            }
            if speechWanted {
                // Voice guidance is currently speaking; keep session active until speech ends.
                return false
            }
            appliedState = AppliedState(active: false, ducking: false)
            return true
        }
        if shouldDeactivateNow {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// Called immediately before and after speaking.
    ///
    /// Deactivation is delayed (300 ms) so back-to-back announcements do not toggle the category
    /// repeatedly — each toggle fires a route-change notification and can wedge the restore.
    func setSpeechActive(_ active: Bool) {
        if active {
            let changed: Bool = lock.withLock {
                speechRestoreWork?.cancel()
                speechRestoreWork = nil
                let wasWanted = speechWanted
                speechWanted = true
                return !wasWanted
            }
            guard changed else { return }
            apply(reason: "语音播报开始")
        } else {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                let changed: Bool = self.lock.withLock {
                    self.speechRestoreWork = nil
                    let wasWanted = self.speechWanted
                    self.speechWanted = false
                    return wasWanted
                }
                guard changed else { return }
                self.apply(reason: "语音播报结束")
            }
            lock.withLock {
                speechRestoreWork?.cancel()
                speechRestoreWork = work
            }
            queue.asyncAfter(deadline: .now() + 0.3, execute: work)
        }
    }

    /// Forces release (interruption `.began` / teardown) — no debounce.
    func forceRelease() {
        let changed: Bool = lock.withLock {
            speechRestoreWork?.cancel()
            speechRestoreWork = nil
            let wasWanted = speechWanted
            speechWanted = false
            return wasWanted
        }
        guard changed else { return }
        apply(reason: "语音会话强制释放")
    }

    private func apply(reason: String) {
        queue.async { [weak self] in
            self?.applyNow(reason: reason)
        }
    }

    private func applyNow(reason: String) {
        let (speech, keepAlive, previous): (Bool, Bool, AppliedState?) = lock.withLock {
            (speechWanted, keepAliveActive, appliedState)
        }

        let target = AppliedState(active: speech || keepAlive, ducking: speech)
        if previous == target { return }

        let session = AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions = target.ducking
            ? [.mixWithOthers, .duckOthers]
            : [.mixWithOthers]

        do {
            try session.setCategory(.playback, mode: .default, options: options)
            if target.active {
                try session.setActive(true)
            } else {
                try session.setActive(false, options: .notifyOthersOnDeactivation)
            }
            lock.withLock {
                appliedState = target
            }
        } catch {
            // Never leave a stale cache behind on failure: the next request must retry.
            let logger: ((String) -> Void)? = lock.withLock {
                appliedState = nil
                return _onLog
            }
            logger?("音频会话配置失败（\(reason)）：\(error.localizedDescription)")
        }
    }
}
#endif
