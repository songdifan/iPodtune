import Foundation

public enum MediaProbeError: LocalizedError, Sendable {
    case ffprobeNotFound
    case executionFailed(String)
    case invalidOutput

    public var errorDescription: String? {
        switch self {
        case .ffprobeNotFound:
            return "未找到 ffprobe，请确认已通过 Homebrew 安装 ffmpeg（brew install ffmpeg）。"
        case .executionFailed(let msg):
            return "音频探测失败：\(msg)"
        case .invalidOutput:
            return "无法解析音频文件信息。"
        }
    }
}

/// 基于 ffprobe 的音频信息探测服务
public final class MediaProbeService: Sendable {
    private let locator: ToolLocator

    public static let supportedInputExtensions: Set<String> = [
        "flac", "wav", "aif", "aiff", "m4a", "alac", "aac", "mp3",
        "ogg", "opus", "wma", "ape", "wv", "dsf", "dff", "mpc", "caf", "m4b"
    ]

    public init(locator: ToolLocator = ToolLocator()) {
        self.locator = locator
    }

    /// 递归扫描文件或文件夹中所有受支持的音频文件，并返回 (fileURL, relativeSubpath)
    public static func collectAudioFiles(from urls: [URL]) -> [(URL, String?)] {
        let fm = FileManager.default
        var results: [(URL, String?)] = []
        var seen = Set<URL>()

        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }

            if isDir.boolValue {
                let baseName = url.lastPathComponent
                if let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for case let fileURL as URL in enumerator {
                        let ext = fileURL.pathExtension.lowercased()
                        guard supportedInputExtensions.contains(ext) else { continue }
                        let standardized = fileURL.standardizedFileURL
                        if seen.insert(standardized).inserted {
                            let relativeDir = fileURL.deletingLastPathComponent().path
                                .replacingOccurrences(of: url.path, with: "")
                                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                            let sub = relativeDir.isEmpty ? baseName : "\(baseName)/\(relativeDir)"
                            results.append((standardized, sub))
                        }
                    }
                }
            } else {
                let ext = url.pathExtension.lowercased()
                guard supportedInputExtensions.contains(ext) else { continue }
                let standardized = url.standardizedFileURL
                if seen.insert(standardized).inserted {
                    results.append((standardized, nil))
                }
            }
        }
        return results
    }

    /// 异步探测单个音频文件的编码、采样率、位深、码率、元数据与封面
    public func probe(url: URL) async throws -> AudioMetadata {
        guard let ffprobeURL = locator.ffprobeURL else {
            throw MediaProbeError.ffprobeNotFound
        }

        let data = try await runProcess(
            executableURL: ffprobeURL,
            arguments: [
                "-v", "quiet",
                "-print_format", "json",
                "-show_format",
                "-show_streams",
                url.path
            ]
        )

        let decoded: FFProbeOutput
        do {
            decoded = try JSONDecoder().decode(FFProbeOutput.self, from: data)
        } catch {
            throw MediaProbeError.invalidOutput
        }

        let audioStream = decoded.streams?.first { $0.codecType == "audio" }
        let hasArtwork = decoded.streams?.contains { stream in
            stream.codecType == "video" && (
                stream.disposition?.attachedPic == 1 ||
                ["mjpeg", "png", "bmp", "webp"].contains(stream.codecName?.lowercased() ?? "")
            )
        } ?? false

        let tags = Self.mergedTags(formatTags: decoded.format?.tags, streamTags: audioStream?.tags)
        let title = tags["title"] ?? url.deletingPathExtension().lastPathComponent
        let artist = tags["artist"] ?? tags["album_artist"] ?? ""
        let album = tags["album"] ?? ""
        let albumArtist = tags["album_artist"] ?? tags["albumartist"] ?? ""
        let genre = tags["genre"] ?? ""
        let trackNumber = Self.parseSlashNumber(tags["track"] ?? tags["tracknumber"])
        let discNumber = Self.parseSlashNumber(tags["disc"] ?? tags["discnumber"])
        let year = Self.parseYear(tags["date"] ?? tags["year"])

        let codecName = audioStream?.codecName ?? url.pathExtension.lowercased()
        let sampleRate = Int(audioStream?.sampleRate ?? "") ?? 44100
        let channels = audioStream?.channels ?? 2

        let bitDepth = Self.inferBitDepth(stream: audioStream)
        let rawBitrate = Int(audioStream?.bitRate ?? decoded.format?.bitRate ?? "") ?? 0
        let bitrateKbps = rawBitrate > 0 ? Int((Double(rawBitrate) / 1000.0).rounded()) : nil

        let duration = Double(decoded.format?.duration ?? audioStream?.duration ?? "") ?? 0
        let fileSize = Int64(decoded.format?.size ?? "") ?? Self.fileSize(at: url)

        return AudioMetadata(
            title: title,
            artist: artist,
            album: album,
            albumArtist: albumArtist,
            genre: genre,
            trackNumber: trackNumber,
            discNumber: discNumber,
            year: year,
            codecName: codecName,
            sampleRate: sampleRate,
            bitDepth: bitDepth,
            bitrateKbps: bitrateKbps,
            channels: channels,
            durationSeconds: duration,
            fileSizeBytes: fileSize,
            hasArtwork: hasArtwork
        )
    }

    /// 提取内嵌专辑封面缩略图（JPEG 字节流，最长边 160px，兼容 FLAC/MP3/M4A/AIFF/APE 等全部格式）
    public func extractArtworkThumbnail(url: URL, maxDimension: Int = 160) async -> Data? {
        guard let ffmpegURL = locator.ffmpegURL else { return nil }
        do {
            let data = try await runProcess(
                executableURL: ffmpegURL,
                arguments: [
                    "-v", "error",
                    "-i", url.path,
                    "-an",
                    "-map", "0:v:0",
                    "-frames:v", "1",
                    "-vf", "scale='min(\(maxDimension),iw)':'min(\(maxDimension),ih)':force_original_aspect_ratio=decrease",
                    "-f", "image2pipe",
                    "-vcodec", "mjpeg",
                    "-q:v", "4",
                    "pipe:1"
                ]
            )
            return data.isEmpty ? nil : data
        } catch {
            return nil
        }
    }

    private static func mergedTags(formatTags: [String: String]?, streamTags: [String: String]?) -> [String: String] {
        var result: [String: String] = [:]
        if let streamTags {
            for (k, v) in streamTags { result[k.lowercased()] = v }
        }
        if let formatTags {
            for (k, v) in formatTags { result[k.lowercased()] = v }
        }
        return result
    }

    private static func parseSlashNumber(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        let first = raw.split(separator: "/").first.map(String.init)?.trimmingCharacters(in: .whitespaces)
        return first.flatMap(Int.init)
    }

    private static func parseYear(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4 else { return nil }
        return Int(trimmed.prefix(4))
    }

    private static func inferBitDepth(stream: FFProbeStream?) -> Int? {
        guard let stream else { return nil }
        if let raw = Int(stream.bitsPerRawSample ?? ""), raw > 0 {
            return raw
        }
        if let perSample = stream.bitsPerSample, perSample > 0 {
            return perSample
        }
        switch stream.sampleFmt?.lowercased() {
        case "s16", "s16p": return 16
        case "s24", "s24p": return 24
        case "s32", "s32p", "flt", "fltp":
            if let codec = stream.codecName?.lowercased(), codec.contains("24") { return 24 }
            if let codec = stream.codecName?.lowercased(), codec.contains("16") { return 16 }
            return nil
        default:
            return nil
        }
    }

    private static func fileSize(at url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    private func runProcess(executableURL: URL, arguments: [String]) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executableURL
                process.arguments = arguments

                let stdout = Pipe()
                let stderr = Pipe()
                process.standardOutput = stdout
                process.standardError = stderr

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: MediaProbeError.executionFailed(error.localizedDescription))
                    return
                }

                let outBox = ProbeDataBox()
                let errBox = ProbeDataBox()
                let ioGroup = DispatchGroup()

                ioGroup.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    outBox.set(stdout.fileHandleForReading.readDataToEndOfFile())
                    ioGroup.leave()
                }

                ioGroup.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    errBox.set(stderr.fileHandleForReading.readDataToEndOfFile())
                    ioGroup.leave()
                }

                ioGroup.wait()
                process.waitUntilExit()

                if process.terminationStatus == 0 {
                    continuation.resume(returning: outBox.get())
                } else {
                    let errStr = String(data: errBox.get(), encoding: .utf8) ?? "退出码 \(process.terminationStatus)"
                    continuation.resume(throwing: MediaProbeError.executionFailed(errStr))
                }
            }
        }
    }
}

private final class ProbeDataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func set(_ newData: Data) { lock.lock(); data = newData; lock.unlock() }
    func get() -> Data { lock.lock(); defer { lock.unlock() }; return data }
}

// MARK: - ffprobe JSON DTO

private struct FFProbeOutput: Decodable {
    let streams: [FFProbeStream]?
    let format: FFProbeFormat?
}

private struct FFProbeStream: Decodable {
    let codecType: String?
    let codecName: String?
    let sampleFmt: String?
    let sampleRate: String?
    let channels: Int?
    let bitsPerSample: Int?
    let bitsPerRawSample: String?
    let bitRate: String?
    let duration: String?
    let disposition: FFProbeDisposition?
    let tags: [String: String]?

    enum CodingKeys: String, CodingKey {
        case codecType = "codec_type"
        case codecName = "codec_name"
        case sampleFmt = "sample_fmt"
        case sampleRate = "sample_rate"
        case channels
        case bitsPerSample = "bits_per_sample"
        case bitsPerRawSample = "bits_per_raw_sample"
        case bitRate = "bit_rate"
        case duration
        case disposition
        case tags
    }
}

private struct FFProbeDisposition: Decodable {
    let attachedPic: Int?

    enum CodingKeys: String, CodingKey {
        case attachedPic = "attached_pic"
    }
}

private struct FFProbeFormat: Decodable {
    let duration: String?
    let size: String?
    let bitRate: String?
    let tags: [String: String]?

    enum CodingKeys: String, CodingKey {
        case duration
        case size
        case bitRate = "bit_rate"
        case tags
    }
}
