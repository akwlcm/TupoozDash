// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import AVFoundation
import Foundation

/// Plays an in-memory ultra-low-level (~ -130 dBFS, 20 Hz, ±2 LSB) WAV loop with `.mixWithOthers`
/// so iOS keeps the render and UDP streaming timer active when the iPhone is locked or backgrounded,
/// without interrupting the rider's music or voice navigation and without triggering iOS zero-silence
/// audio-session suspension audits.
final class BackgroundKeepAlive {
    private var player: AVAudioPlayer?
    private var observers: [NSObjectProtocol] = []
    private(set) var isRunning = false

    var onLog: ((String) -> Void)?

    deinit {
        stop()
    }

    func start() {
        guard !isRunning else { return }
        do {
            try configureAndActivateAudioSession()
            let wav = Self.makeSubAudibleKeepAliveWAV(durationSeconds: 1.0, sampleRate: 8000, freqHz: 20.0)
            let p = try AVAudioPlayer(data: wav)
            p.numberOfLoops = -1
            // Non-zero low volume + ±2 LSB 20 Hz tone (~ -130 dBFS): completely inaudible to human ears,
            // yet avoids modern iOS zero-silence / volume==0 background audio suspension.
            p.volume = 0.005
            p.prepareToPlay()
            guard p.play() else {
                p.stop()
                handlePlaybackFailure("后台保活音频启动失败：AVAudioPlayer.play() 返回 false")
                return
            }
            player = p
            isRunning = true
            AudioSessionCoordinator.shared.setKeepAliveActive(true)
            registerAudioObservers()
        } catch {
            handlePlaybackFailure("后台保活音频启动失败：\(error.localizedDescription)")
        }
    }

    func stop() {
        removeAudioObservers()
        player?.stop()
        player = nil
        isRunning = false
        AudioSessionCoordinator.shared.setKeepAliveActive(false)
    }

    private func handlePlaybackFailure(_ message: String) {
        removeAudioObservers()
        player?.stop()
        player = nil
        isRunning = false
        AudioSessionCoordinator.shared.setKeepAliveActive(false)
        onLog?(message)
    }

    private func configureAndActivateAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: AudioSessionCoordinator.shared.desiredCategoryOptions)
        try session.setActive(true)
    }

    private func registerAudioObservers() {
        removeAudioObservers()
        let center = NotificationCenter.default

        let interruption = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            self?.handleInterruption(note)
        }
        let routeChange = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            self?.handleRouteChange(note)
        }
        observers = [interruption, routeChange]
    }

    private func removeAudioObservers() {
        let center = NotificationCenter.default
        for token in observers {
            center.removeObserver(token)
        }
        observers.removeAll()
    }

    private func handleInterruption(_ notification: Notification) {
        guard isRunning,
              let info = notification.userInfo,
              let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else {
            return
        }
        switch type {
        case .began:
            onLog?("后台保活音频被系统/通话打断，等待结束后自动恢复")
        case .ended:
            resumePlaybackIfNeeded(reason: "音频中断结束")
        @unknown default:
            break
        }
    }

    private func handleRouteChange(_ notification: Notification) {
        guard isRunning,
              let info = notification.userInfo,
              let reasonRaw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else {
            return
        }
        if reason == .oldDeviceUnavailable || reason == .newDeviceAvailable || reason == .categoryChange {
            resumePlaybackIfNeeded(reason: "音频路由变更")
        }
    }

    private func resumePlaybackIfNeeded(reason: String) {
        guard isRunning, let player else { return }
        if !player.isPlaying {
            do {
                try configureAndActivateAudioSession()
                player.volume = 0.005
                player.prepareToPlay()
                if player.play() {
                    onLog?("后台保活音频已自动恢复（\(reason)）")
                } else {
                    handlePlaybackFailure("后台保活音频恢复失败（\(reason)）：AVAudioPlayer.play() 返回 false，已重置状态以便回前台重连")
                }
            } catch {
                handlePlaybackFailure("后台保活音频恢复失败（\(reason)）：\(error.localizedDescription)")
            }
        }
    }

    /// Synthesizes a 16-bit mono PCM WAV carrying a 20 Hz ±2 LSB sine wave (approx -78 dBFS sample level;
    /// combined with `volume = 0.005`, effective output is ~ -130 dBFS — completely inaudible).
    private static func makeSubAudibleKeepAliveWAV(durationSeconds: Double, sampleRate: UInt32, freqHz: Double) -> Data {
        let numSamples = UInt32(Double(sampleRate) * durationSeconds)
        let bitsPerSample: UInt16 = 16
        let channels: UInt16 = 1
        let byteRate = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        let dataSize = numSamples * UInt32(blockAlign)
        let riffSize = 36 + dataSize

        var d = Data(capacity: Int(44 + dataSize))
        func appendLE<T: FixedWidthInteger>(_ val: T) {
            var le = val.littleEndian
            withUnsafeBytes(of: &le) { d.append(contentsOf: $0) }
        }

        d.append(contentsOf: "RIFF".utf8)
        appendLE(riffSize)
        d.append(contentsOf: "WAVE".utf8)
        d.append(contentsOf: "fmt ".utf8)
        appendLE(UInt32(16))
        appendLE(UInt16(1))
        appendLE(channels)
        appendLE(sampleRate)
        appendLE(byteRate)
        appendLE(blockAlign)
        appendLE(bitsPerSample)
        d.append(contentsOf: "data".utf8)
        appendLE(dataSize)

        let sr = Double(sampleRate)
        let twoPiF = 2.0 * Double.pi * freqHz
        for i in 0..<Int(numSamples) {
            let sample = Int16((sin(twoPiF * Double(i) / sr) * 2.0).rounded())
            appendLE(sample)
        }
        return d
    }
}
#endif
