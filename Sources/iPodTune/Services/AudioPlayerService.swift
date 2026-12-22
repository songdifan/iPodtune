import Foundation
import AVFoundation
import iPodTuneCore

/// 统一可播放音轨模型（同时支持本地转换队列歌曲与 iPod 设备内歌曲）
struct PlayableAudioItem: Identifiable, Hashable, Sendable {
    let id: UUID
    let title: String
    let artistAlbum: String
    let primaryURL: URL
    let fallbackURL: URL?
    let durationSeconds: Double
    let artworkData: Data?
    let artworkFileURL: URL?
    let hasArtwork: Bool

    static func from(track: AudioTrack) -> PlayableAudioItem {
        let fallback: URL?
        if case .completed(let outURL, _) = track.state {
            fallback = outURL
        } else {
            fallback = nil
        }
        return PlayableAudioItem(
            id: track.id,
            title: track.displayTitle,
            artistAlbum: track.displayArtistAlbum,
            primaryURL: track.sourceURL,
            fallbackURL: fallback,
            durationSeconds: track.metadata?.durationSeconds ?? 0,
            artworkData: track.artworkData,
            artworkFileURL: nil,
            hasArtwork: track.metadata?.hasArtwork == true
        )
    }

    static func from(deviceTrack: IPodLibraryTrack) -> PlayableAudioItem? {
        guard let url = deviceTrack.audioURL else { return nil }
        return PlayableAudioItem(
            id: deviceTrack.id,
            title: deviceTrack.displayTitle,
            artistAlbum: deviceTrack.displayArtistAlbum,
            primaryURL: url,
            fallbackURL: nil,
            durationSeconds: deviceTrack.durationSeconds,
            artworkData: nil,
            artworkFileURL: deviceTrack.artworkURL,
            hasArtwork: deviceTrack.artworkURL != nil
        )
    }
}

/// 内置音频试听播放服务：优先使用原生 AVAudioPlayer，遇 OGG/APE/Opus/WMA/DSD 等格式自动通过 ffmpeg 解码到用户配置的缓存目录预览
@MainActor
@Observable
final class AudioPlayerService: NSObject, AVAudioPlayerDelegate {
    var currentItem: PlayableAudioItem?
    var currentTrackID: UUID? { currentItem?.id }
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
    var cacheRootDirectory: URL = ConversionConfig.defaultCacheDirectory

    var onTrackFinished: (() -> Void)?

    private var player: AVAudioPlayer?
    private var progressTimer: Timer?
    private var loadTask: Task<Void, Never>?
    private let locator: ToolLocator

    private var previewCacheDir: URL {
        cacheRootDirectory.appendingPathComponent("PreviewCache", isDirectory: true)
    }

    init(locator: ToolLocator = ToolLocator(), cacheRootDirectory: URL = ConversionConfig.defaultCacheDirectory) {
        self.locator = locator
        self.cacheRootDirectory = cacheRootDirectory
        super.init()
    }

    func togglePlay(item: PlayableAudioItem) {
        if currentItem?.id == item.id {
            if isPlaying {
                pause()
            } else if player != nil {
                resume()
            } else {
                play(item: item)
            }
        } else {
            play(item: item)
        }
    }

    func togglePlay(track: AudioTrack) {
        togglePlay(item: .from(track: track))
    }

    func play(track: AudioTrack) {
        play(item: .from(track: track))
    }

    func play(item: PlayableAudioItem) {
        loadTask?.cancel()
        stopInternal(clearItem: false)

        currentItem = item
        playbackError = nil
        currentTime = 0
        duration = item.durationSeconds

        let targetURL: URL
        if FileManager.default.fileExists(atPath: item.primaryURL.path) {
            targetURL = item.primaryURL
        } else if let fb = item.fallbackURL, FileManager.default.fileExists(atPath: fb.path) {
            targetURL = fb
        } else {
            playbackError = "找不到音频文件：\(item.primaryURL.lastPathComponent)"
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
        let itemID = item.id

        loadTask = Task {
            do {
                let tempWAV = try await Self.decodeToPreviewWAV(
                    ffmpegURL: ffmpegURL,
                    sourceURL: targetURL,
                    cacheDir: cacheDir,
                    itemID: itemID
                )
                guard !Task.isCancelled, self.currentItem?.id == itemID else { return }
                self.isLoading = false
                if !self.startAVAudioPlayer(url: tempWAV) {
                    self.playbackError = "无法播放该音频文件"
                }
            } catch {
                guard !Task.isCancelled, self.currentItem?.id == itemID else { return }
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
        stopInternal(clearItem: true)
    }

    private func stopInternal(clearItem: Bool) {
        stopTimer()
        player?.stop()
        player = nil
        isPlaying = false
        isLoading = false
        currentTime = 0
        duration = 0
        if clearItem {
            currentItem = nil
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
        itemID: UUID
    ) async throws -> URL {
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let outURL = cacheDir.appendingPathComponent("\(itemID.uuidString).wav")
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
