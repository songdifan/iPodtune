import Foundation

public enum AudioConversionError: LocalizedError, Sendable {
    case ffmpegNotFound
    case unsupportedFormatForDevice(String)
    case conversionFailed(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .ffmpegNotFound:
            return "未找到 ffmpeg，请先通过 Homebrew 安装（brew install ffmpeg）。"
        case .unsupportedFormatForDevice(let msg):
            return msg
        case .conversionFailed(let msg):
            return "转码失败：\(msg)"
        case .cancelled:
            return "已取消转码"
        }
    }
}

public struct ConversionResult: Sendable {
    public let outputURL: URL
    public let copiedDirectly: Bool

    public init(outputURL: URL, copiedDirectly: Bool) {
        self.outputURL = outputURL
        self.copiedDirectly = copiedDirectly
    }
}

/// 核心音频转码服务（优先调用 Apple 原生 AudioToolbox 编码器 aac_at，确保最佳音质与全代际 iPod 兼容）
public final class AudioConverterService: Sendable {
    private let locator: ToolLocator
    private let preferAudioToolboxAAC: Bool

    public init(locator: ToolLocator = ToolLocator(), preferAudioToolboxAAC: Bool = true) {
        self.locator = locator
        self.preferAudioToolboxAAC = preferAudioToolboxAAC
    }

    /// 计算最终输出文件路径
    public static func destinationURL(
        for track: AudioTrack,
        config: ConversionConfig,
        preserveExtension: Bool = false
    ) -> URL {
        var dir = config.outputDirectory
        if config.preserveFolderStructure, let sub = track.relativeSubpath, !sub.isEmpty {
            dir = dir.appendingPathComponent(sub, isDirectory: true)
        }
        let baseName = track.sourceURL.deletingPathExtension().lastPathComponent
        let ext = preserveExtension ? track.sourceURL.pathExtension.lowercased() : config.format.fileExtension
        return dir.appendingPathComponent("\(baseName).\(ext)")
    }

    /// 判断是否满足直通复制条件（无需重新编码）
    public static func shouldCopyDirectly(
        track: AudioTrack,
        device: IPodDevice,
        config: ConversionConfig
    ) -> Bool {
        guard config.copyCompatibleDirectly else { return false }
        guard track.compatibility(for: device).isDirectlyCompatible else { return false }
        guard let meta = track.metadata else { return false }

        // 若用户要求剥离封面且源文件含封面，则走转码/重封装移除封面
        if config.artworkMode == .stripArtwork && meta.hasArtwork {
            return false
        }
        // 若彩屏设备要求优化封面且源文件有封面，仅当不强制缩放或格式已匹配时直通；
        // 这里保持直通以保护已兼容歌曲的原始质量
        return true
    }

    /// 构建标准化的 ffmpeg 参数（纯函数，便于单元测试覆盖）
    public static func buildFFmpegArguments(
        inputURL: URL,
        outputURL: URL,
        metadata: AudioMetadata?,
        device: IPodDevice,
        config: ConversionConfig,
        useAudioToolboxAAC: Bool = true
    ) -> [String] {
        var args: [String] = [
            "-y",
            "-hide_banner",
            "-loglevel", "error",
            "-i", inputURL.path
        ]

        let hasArtwork = metadata?.hasArtwork ?? false
        let shouldEmbedArtwork = hasArtwork
            && config.artworkMode != .stripArtwork
            && config.format.supportsEmbeddedArtwork

        // 流映射：始终映射第一条音频流
        args += ["-map", "0:a:0"]
        if shouldEmbedArtwork {
            args += ["-map", "0:v:0?"]
        } else {
            args += ["-vn"]
        }

        // 保留完整元数据标签
        args += ["-map_metadata", "0"]

        // 采样率（安全钳制在设备支持的采样率内）
        let safeSampleRate = device.supportedSampleRates.contains(config.sampleRate)
            ? config.sampleRate
            : device.defaultSampleRate
        let safeBitDepth = min(config.bitDepth, device.maxBitDepth)

        // 音频编码器与容器参数
        switch config.format {
        case .aac:
            let encoder = useAudioToolboxAAC ? "aac_at" : "aac"
            args += [
                "-c:a", encoder,
                "-b:a", "\(config.bitrateKbps)k",
                "-ar", "\(safeSampleRate)",
                "-ac", "2",
                "-movflags", "+faststart"
            ]
        case .alac:
            let sampleFmt = safeBitDepth >= 24 ? "s32p" : "s16p"
            args += [
                "-c:a", "alac",
                "-sample_fmt", sampleFmt,
                "-ar", "\(safeSampleRate)",
                "-ac", "2",
                "-movflags", "+faststart"
            ]
        case .mp3:
            args += [
                "-c:a", "libmp3lame",
                "-b:a", "\(config.bitrateKbps)k",
                "-ar", "\(safeSampleRate)",
                "-ac", "2",
                "-id3v2_version", "3"
            ]
        case .aiff:
            let pcmCodec = safeBitDepth >= 24 ? "pcm_s24be" : "pcm_s16be"
            args += [
                "-c:a", pcmCodec,
                "-ar", "\(safeSampleRate)",
                "-ac", "2",
                "-write_id3v2", "1"
            ]
        case .wav:
            let pcmCodec = safeBitDepth >= 24 ? "pcm_s24le" : "pcm_s16le"
            args += [
                "-c:a", pcmCodec,
                "-ar", "\(safeSampleRate)",
                "-ac", "2"
            ]
        }

        // 专辑封面编码与尺寸规范化
        if shouldEmbedArtwork {
            switch config.artworkMode {
            case .optimizeForDevice:
                let maxDim = device.maxArtworkDimension ?? 600
                // 保持宽高比，不超过 maxDim，强制输出 Baseline JPEG (mjpeg)
                args += [
                    "-c:v", "mjpeg",
                    "-vf", "scale='min(\(maxDim),iw)':'min(\(maxDim),ih)':force_original_aspect_ratio=decrease",
                    "-q:v", "3",
                    "-disposition:v:0", "attached_pic"
                ]
            case .keepOriginal:
                args += [
                    "-c:v", "copy",
                    "-disposition:v:0", "attached_pic"
                ]
            case .stripArtwork:
                break
            }
        }

        args += ["-progress", "pipe:1", "-nostats", outputURL.path]
        return args
    }

    /// 执行单首歌曲的转换（或直通复制）
    public func convert(
        track: AudioTrack,
        device: IPodDevice,
        config: ConversionConfig,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> ConversionResult {
        guard device.supports(format: config.format) else {
            throw AudioConversionError.unsupportedFormatForDevice(
                "\(device.name) 官方不支持输出为 \(config.format.rawValue)"
            )
        }

        let copyDirect = Self.shouldCopyDirectly(track: track, device: device, config: config)
        let outputURL = Self.destinationURL(for: track, config: config, preserveExtension: copyDirect)
        let fm = FileManager.default
        try fm.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        if copyDirect {
            if fm.fileExists(atPath: outputURL.path) {
                try fm.removeItem(at: outputURL)
            }
            try fm.copyItem(at: track.sourceURL, to: outputURL)
            onProgress(1.0)
            return ConversionResult(outputURL: outputURL, copiedDirectly: true)
        }

        guard let ffmpegURL = locator.ffmpegURL else {
            throw AudioConversionError.ffmpegNotFound
        }

        let arguments = Self.buildFFmpegArguments(
            inputURL: track.sourceURL,
            outputURL: outputURL,
            metadata: track.metadata,
            device: device,
            config: config,
            useAudioToolboxAAC: preferAudioToolboxAAC
        )

        let totalDurationMicros = max(1.0, (track.metadata?.durationSeconds ?? 0) * 1_000_000.0)
        try await runFFmpeg(
            ffmpegURL: ffmpegURL,
            arguments: arguments,
            totalDurationMicros: totalDurationMicros,
            onProgress: onProgress
        )

        onProgress(1.0)
        return ConversionResult(outputURL: outputURL, copiedDirectly: false)
    }

    private func runFFmpeg(
        ffmpegURL: URL,
        arguments: [String],
        totalDurationMicros: Double,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try Task.checkCancellation()

        let process = Process()
        process.executableURL = ffmpegURL
        process.arguments = arguments

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let progressBuffer = ProgressLineAccumulator(totalMicros: totalDurationMicros, onProgress: onProgress)
                stdout.fileHandleForReading.readabilityHandler = { handle in
                    let chunk = handle.availableData
                    guard !chunk.isEmpty else { return }
                    progressBuffer.append(chunk)
                }

                process.terminationHandler = { proc in
                    stdout.fileHandleForReading.readabilityHandler = nil
                    if proc.terminationReason == .uncaughtSignal && Task.isCancelled {
                        continuation.resume(throwing: AudioConversionError.cancelled)
                        return
                    }
                    if proc.terminationStatus == 0 {
                        continuation.resume(returning: ())
                    } else {
                        let errData = stderr.fileHandleForReading.readDataToEndOfFile()
                        let errText = String(data: errData, encoding: .utf8)?
                            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "ffmpeg 退出码 \(proc.terminationStatus)"
                        continuation.resume(throwing: AudioConversionError.conversionFailed(errText))
                    }
                }

                do {
                    try process.run()
                } catch {
                    stdout.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(throwing: AudioConversionError.conversionFailed(error.localizedDescription))
                }
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }
    }
}

/// 线程安全地解析 ffmpeg `-progress pipe:1` 的逐行输出
private final class ProgressLineAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private let totalMicros: Double
    private let onProgress: @Sendable (Double) -> Void

    init(totalMicros: Double, onProgress: @escaping @Sendable (Double) -> Void) {
        self.totalMicros = totalMicros
        self.onProgress = onProgress
    }

    func append(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        buffer.append(data)

        guard let text = String(data: buffer, encoding: .utf8) else { return }
        let lines = text.components(separatedBy: .newlines)
        if lines.count <= 1 { return }

        let remainder = lines.last ?? ""
        buffer = Data(remainder.utf8)

        for line in lines.dropLast() {
            if line.hasPrefix("out_time_us="),
               let value = Double(line.dropFirst("out_time_us=".count)),
               totalMicros > 1 {
                let ratio = min(0.99, max(0.0, value / totalMicros))
                onProgress(ratio)
            } else if line == "progress=end" {
                onProgress(1.0)
            }
        }
    }
}
