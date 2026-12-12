import Foundation
import AVFoundation
import iPodTuneCore

/// 内置音频试听播放服务：优先使用原生 AVAudioPlayer，遇 OGG/APE/Opus/WMA/DSD 等格式自动通过 ffmpeg 解码预览
@MainActor
@Observable
final class AudioPlayerService: NSObject, AVAudioPlayerDelegate {
    var currentTrackID: UUID?
    var isPlaying: Bool = false
    var isLoading: Bool = false
    var currentTime: Double = 0
    var duration: Double = 0
    var volume: Float = 0.85 {
        didSet {
            player?.volume = volume
        }
    }
    var playbackError: String?

    var onTrackFinished: (() -> Void)?

    private var player: AVAudioPlayer?
    private var progressTimer: Timer?
    private var loadTask: Task<Void, Never>?
    private let locator: ToolLocator
    private var previewCacheDir: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("iPodTune-Preview", isDirectory: true)
    }

    init(locator: ToolLocator = ToolLocator()) {
        self.locator = locator
        super.init()
    }

    func togglePlay(track: AudioTrack) {
        if currentTrackID == track.id {
            if isPlaying {
                pause()
            } else if player != nil {
                resume()
            } else {
                play(track: track)
            }
        } else {
            play(track: track)
        }
    }

    func play(track: AudioTrack) {
        loadTask?.cancel()
        stopInternal(clearTrackID: false)

        currentTrackID = track.id
        playbackError = nil
        currentTime = 0
        duration = track.metadata?.durationSeconds ?? 0

        // 若歌曲已转换完成，优先试听源文件；若源文件不可达则回退输出文件
        let targetURL: URL
        if FileManager.default.fileExists(atPath: track.sourceURL.path) {
            targetURL = track.sourceURL
        } else if case .completed(let outURL, _) = track.state {
            targetURL = outURL
        } else {
            playbackError = "找不到音频文件：\(track.sourceURL.lastPathComponent)"
            return
        }

        // 1. 优先尝试 Apple 原生 AVAudioPlayer（原生支持 FLAC / ALAC / AAC / MP3 / WAV / AIFF）
        if startAVAudioPlayer(url: targetURL) {
            return
        }

        // 2. 回退：通过 ffmpeg 解码为临时 WAV 供 AVAudioPlayer 流畅播放与拖拽
        guard let ffmpegURL = locator.ffmpegURL else {
            playbackError = "当前格式需依赖 ffmpeg 解码试听，但未检测到 ffmpeg。"
            return
        }

        isLoading = true
        let cacheDir = self.previewCacheDir
        let trackID = track.id

        loadTask = Task {
            do {
                let tempWAV = try await Self.decodeToPreviewWAV(
                    ffmpegURL: ffmpegURL,
                    sourceURL: targetURL,
                    cacheDir: cacheDir,
                    trackID: trackID
                )
                guard !Task.isCancelled, self.currentTrackID == trackID else { return }
                self.isLoading = false
                if !self.startAVAudioPlayer(url: tempWAV) {
                    self.playbackError = "无法播放该音频文件"
                }
            } catch {
                guard !Task.isCancelled, self.currentTrackID == trackID else { return }
                self.isLoading = false
                self.playbackError = "解码试听失败：\(error.localizedDescription)"
            }
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        stopTimer()
    }

    func resume() {
        guard let player else { return }
        player.volume = volume
        if player.play() {
            isPlaying = true
            startTimer()
        }
    }

    func seek(to seconds: Double) {
        guard let player else { return }
        let clamped = max(0, min(seconds, player.duration))
        player.currentTime = clamped
        currentTime = clamped
    }

    func stop() {
        loadTask?.cancel()
        stopInternal(clearTrackID: true)
    }

    private func stopInternal(clearTrackID: Bool) {
        stopTimer()
        player?.stop()
        player = nil
        isPlaying = false
        isLoading = false
        currentTime = 0
        duration = 0
        if clearTrackID {
            currentTrackID = nil
            playbackError = nil
        }
    }

    private func startAVAudioPlayer(url: URL) -> Bool {
        do {
            let newPlayer = try AVAudioPlayer(contentsOf: url)
            newPlayer.delegate = self
            newPlayer.volume = volume
            newPlayer.prepareToPlay()
            guard newPlayer.play() else { return false }

            self.player = newPlayer
            self.duration = newPlayer.duration
            self.currentTime = 0
            self.isPlaying = true
            self.playbackError = nil
            startTimer()
            return true
        } catch {
            return false
        }
    }

    private func startTimer() {
        stopTimer()
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let player = self.player, player.isPlaying else { return }
                self.currentTime = player.currentTime
                if self.duration <= 0 {
                    self.duration = player.duration
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.progressTimer = timer
    }

    private func stopTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isPlaying = false
            self.stopTimer()
            self.currentTime = self.duration
            if flag {
                self.onTrackFinished?()
            }
        }
    }

    private static func decodeToPreviewWAV(
        ffmpegURL: URL,
        sourceURL: URL,
        cacheDir: URL,
        trackID: UUID
    ) async throws -> URL {
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let outURL = cacheDir.appendingPathComponent("\(trackID.uuidString).wav")
        if FileManager.default.fileExists(atPath: outURL.path) {
            return outURL
        }

        return try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = ffmpegURL
            process.arguments = [
                "-y", "-hide_banner", "-loglevel", "error",
                "-i", sourceURL.path,
                "-vn", "-c:a", "pcm_s16le", "-ar", "44100", "-ac", "2",
                outURL.path
            ]

            let stderr = Pipe()
            process.standardError = stderr
            process.terminationHandler = { proc in
                if proc.terminationStatus == 0 {
                    continuation.resume(returning: outURL)
                } else {
                    let msg = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "ffmpeg 错误"
                    continuation.resume(throwing: NSError(domain: "AudioPlayerService", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: msg]))
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
