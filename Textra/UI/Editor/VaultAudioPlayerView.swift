//
//  VaultAudioPlayerView.swift
//  Textra
//
//  Native inline AVAudioPlayer control for playing voice notes and audio embeds
//  directly inside Reading View, Simplified Mode, and standalone Audio tabs.
//

import SwiftUI
import AVFoundation

@Observable
@MainActor
private final class AudioPlaybackController: NSObject, AVAudioPlayerDelegate {
    var isPlaying = false
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var playbackRate: Float = 1.0
    var loadError: String?

    private var player: AVAudioPlayer?
    private var progressTimer: Timer?
    private var loadedURL: URL?

    func loadIfNeeded(url: URL) {
        if loadedURL == url, player != nil { return }
        stop()
        loadedURL = url
        loadError = nil
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.enableRate = true
            p.prepareToPlay()
            player = p
            duration = p.duration
            currentTime = 0
        } catch {
            loadError = error.localizedDescription
        }
    }

    func togglePlayPause(url: URL) {
        loadIfNeeded(url: url)
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            progressTimer?.invalidate()
            progressTimer = nil
        } else {
            player.rate = playbackRate
            player.play()
            isPlaying = true
            startTimer()
        }
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        player.currentTime = min(max(time, 0), duration)
        currentTime = player.currentTime
    }

    func cycleRate() {
        let rates: [Float] = [1.0, 1.25, 1.5, 2.0]
        if let idx = rates.firstIndex(of: playbackRate) {
            playbackRate = rates[(idx + 1) % rates.count]
        } else {
            playbackRate = 1.0
        }
        player?.rate = playbackRate
    }

    func stop() {
        progressTimer?.invalidate()
        progressTimer = nil
        player?.stop()
        player = nil
        isPlaying = false
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.isPlaying = false
            self?.currentTime = 0
            self?.progressTimer?.invalidate()
            self?.progressTimer = nil
        }
    }

    private func startTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let player = self.player else { return }
                self.currentTime = player.currentTime
            }
        }
    }
}

/// Compact native audio player widget rendered for `![[voice-....m4a]]` embeds and audio tabs.
public struct VaultAudioPlayerView: View {
    public let fileURL: URL
    public let displayTitle: String
    public let palette: TextraThemePalette
    public var compact: Bool = true

    @State private var controller = AudioPlaybackController()

    public init(
        fileURL: URL,
        displayTitle: String,
        palette: TextraThemePalette,
        compact: Bool = true
    ) {
        self.fileURL = fileURL
        self.displayTitle = displayTitle
        self.palette = palette
        self.compact = compact
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 14) {
            HStack(spacing: 10) {
                Button {
                    controller.togglePlayPause(url: fileURL)
                } label: {
                    Image(systemName: controller.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: compact ? 26 : 36))
                        .foregroundStyle(palette.accent)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform")
                            .font(.caption)
                            .foregroundStyle(palette.accent)
                        Text(displayTitle)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(verbatim: "\(formatTime(controller.currentTime)) / \(formatTime(controller.duration))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.secondaryText)
                    }

                    Slider(
                        value: Binding(
                            get: { controller.currentTime },
                            set: { controller.seek(to: $0) }
                        ),
                        in: 0...max(0.1, controller.duration)
                    )
                    .tint(palette.accent)
                }

                Button {
                    controller.cycleRate()
                } label: {
                    Text(verbatim: rateLabel)
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(palette.cardBackground, in: Capsule())
                }
                .buttonStyle(.plain)
                .help("audio.playbackSpeed")

                #if os(macOS)
                Button {
                    TextraPlatformActions.revealInFileBrowser(fileURL)
                } label: {
                    Image(systemName: "folder")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("audio.revealInFinder")
                #else
                ShareLink(item: fileURL) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                #endif
            }

            if let err = controller.loadError {
                Text(err)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
        }
        .padding(compact ? 12 : 20)
        .frame(maxWidth: compact ? 560 : 620, alignment: .leading)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(palette.border, lineWidth: 1)
        )
        .onAppear {
            controller.loadIfNeeded(url: fileURL)
        }
        .onDisappear {
            controller.stop()
        }
    }

    private var rateLabel: String {
        if controller.playbackRate == 1.0 { return "1×" }
        if controller.playbackRate == 1.25 { return "1.25×" }
        if controller.playbackRate == 1.5 { return "1.5×" }
        return "2×"
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let m = total / 60
        let s = total % 60
        return String(format: "%02d:%02d", m, s)
    }
}
