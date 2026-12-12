import XCTest
@testable import iPodTuneCore

/// 端到端真实转码测试：自动生成 24-bit/96kHz FLAC（含封面与元数据），调用真实 ffmpeg 转码，并用 ffprobe 校验输出规格
final class EndToEndConversionTests: XCTestCase {
    private var tempDir: URL!
    private var locator: ToolLocator!
    private var probeService: MediaProbeService!
    private var converterService: AudioConverterService!

    override func setUpWithError() throws {
        locator = ToolLocator()
        try XCTSkipUnless(locator.isReady, "本机未安装 ffmpeg/ffprobe，跳过端到端转码测试")
        probeService = MediaProbeService(locator: locator)
        converterService = AudioConverterService(locator: locator)
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("iPodTuneTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir, FileManager.default.fileExists(atPath: tempDir.path) {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    /// 用 ffmpeg 合成一首 2 秒的 24-bit / 96kHz FLAC，带元数据标签与 1200x1200 彩色封面
    private func generateHiResFLACWithArtwork() throws -> URL {
        let ffmpeg = try XCTUnwrap(locator.ffmpegURL)
        let coverURL = tempDir.appendingPathComponent("cover.jpg")
        let flacURL = tempDir.appendingPathComponent("HiResSample.flac")

        // 1. 生成 1200x1200 测试封面
        try runSync(ffmpeg, args: [
            "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "color=c=0x1e6091:s=1200x1200",
            "-frames:v", "1",
            coverURL.path
        ])

        // 2. 生成 24-bit / 96kHz 双声道正弦波 FLAC 并嵌入封面与元数据
        try runSync(ffmpeg, args: [
            "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=96000:duration=2",
            "-i", coverURL.path,
            "-map", "0:a:0", "-map", "1:v:0",
            "-c:a", "flac", "-sample_fmt", "s32", "-bits_per_raw_sample", "24", "-ac", "2",
            "-c:v", "mjpeg", "-disposition:v:0", "attached_pic",
            "-metadata", "title=夜曲测试",
            "-metadata", "artist=测试歌手",
            "-metadata", "album=经典专辑",
            flacURL.path
        ])

        return flacURL
    }

    func testConvertHiResFLACForIPod5GVideoALAC() async throws {
        let inputURL = try generateHiResFLACWithArtwork()
        let sourceMeta = try await probeService.probe(url: inputURL)
        XCTAssertEqual(sourceMeta.codecName, "flac")
        XCTAssertEqual(sourceMeta.sampleRate, 96000)
        XCTAssertEqual(sourceMeta.bitDepth, 24)
        XCTAssertTrue(sourceMeta.hasArtwork)

        let device = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-5g-video" })
        let outDir = tempDir.appendingPathComponent("out-5g", isDirectory: true)
        var config = ConversionConfig(
            format: .alac,
            sampleRate: 44100,
            bitDepth: 16,
            artworkMode: .optimizeForDevice,
            outputDirectory: outDir
        )
        config.sanitize(for: device, adaptArtworkMode: true)

        let track = AudioTrack(sourceURL: inputURL, metadata: sourceMeta, state: .idle)
        let result = try await converterService.convert(track: track, device: device, config: config) { _ in }
        XCTAssertFalse(result.copiedDirectly)

        let outMeta = try await probeService.probe(url: result.outputURL)
        XCTAssertEqual(outMeta.codecName, "alac")
        XCTAssertEqual(outMeta.sampleRate, 44100)
        XCTAssertEqual(outMeta.bitDepth, 16)
        XCTAssertEqual(outMeta.title, "夜曲测试")
        XCTAssertEqual(outMeta.artist, "测试歌手")
        XCTAssertTrue(outMeta.hasArtwork, "彩屏 iPod 5G 应保留并优化封面")
    }

    func testConvertHiResFLACForAncientIPod1GMP3StripsArtwork() async throws {
        let inputURL = try generateHiResFLACWithArtwork()
        let sourceMeta = try await probeService.probe(url: inputURL)

        let device = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-1g-scroll" })
        let outDir = tempDir.appendingPathComponent("out-1g", isDirectory: true)
        var config = ConversionConfig(
            format: .mp3,
            bitrateKbps: 320,
            sampleRate: 44100,
            bitDepth: 16,
            outputDirectory: outDir
        )
        config.sanitize(for: device, adaptArtworkMode: true)

        let track = AudioTrack(sourceURL: inputURL, metadata: sourceMeta, state: .idle)
        let result = try await converterService.convert(track: track, device: device, config: config) { _ in }
        XCTAssertFalse(result.copiedDirectly)

        let outMeta = try await probeService.probe(url: result.outputURL)
        XCTAssertEqual(outMeta.codecName, "mp3")
        XCTAssertEqual(outMeta.sampleRate, 44100)
        XCTAssertEqual(outMeta.title, "夜曲测试")
        XCTAssertFalse(outMeta.hasArtwork, "单色屏初代 iPod 1G 应剥离封面以节省空间")
    }

    func testConvertHiResFLACForShuffle1GAACAudioToolbox() async throws {
        let inputURL = try generateHiResFLACWithArtwork()
        let sourceMeta = try await probeService.probe(url: inputURL)

        let device = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-shuffle-1g" })
        let outDir = tempDir.appendingPathComponent("out-shuffle1g", isDirectory: true)
        var config = ConversionConfig(
            format: .aac,
            bitrateKbps: 192,
            sampleRate: 44100,
            outputDirectory: outDir
        )
        config.sanitize(for: device, adaptArtworkMode: true)

        let track = AudioTrack(sourceURL: inputURL, metadata: sourceMeta, state: .idle)
        let result = try await converterService.convert(track: track, device: device, config: config) { _ in }

        let outMeta = try await probeService.probe(url: result.outputURL)
        XCTAssertEqual(outMeta.codecName, "aac")
        XCTAssertEqual(outMeta.sampleRate, 44100)
        XCTAssertFalse(outMeta.hasArtwork, "无屏 shuffle 1G 应剥离封面")
    }

    func testCompatibleTrackCopiesDirectlyWithoutReencoding() async throws {
        // 先生成一个原生兼容的 AAC 文件，再验证直通复制
        let ffmpeg = try XCTUnwrap(locator.ffmpegURL)
        let aacURL = tempDir.appendingPathComponent("AlreadyCompatible.m4a")
        try runSync(ffmpeg, args: [
            "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=44100:duration=1",
            "-c:a", "aac_at", "-b:a", "256k", "-ar", "44100", "-ac", "2",
            aacURL.path
        ])

        let meta = try await probeService.probe(url: aacURL)
        let device = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-classic-6g-7g" })
        let outDir = tempDir.appendingPathComponent("out-copy", isDirectory: true)
        let config = ConversionConfig(
            format: .aac,
            bitrateKbps: 256,
            sampleRate: 44100,
            copyCompatibleDirectly: true,
            outputDirectory: outDir
        )

        let track = AudioTrack(sourceURL: aacURL, metadata: meta, state: .idle)
        XCTAssertTrue(track.compatibility(for: device).isDirectlyCompatible)

        let result = try await converterService.convert(track: track, device: device, config: config) { _ in }
        XCTAssertTrue(result.copiedDirectly, "已兼容文件应直接复制避免二次压缩")
        let srcData = try Data(contentsOf: aacURL)
        let dstData = try Data(contentsOf: result.outputURL)
        XCTAssertEqual(srcData, dstData)
    }

    func testExtractArtworkThumbnailFromFLAC() async throws {
        let inputURL = try generateHiResFLACWithArtwork()
        let thumbData = await probeService.extractArtworkThumbnail(url: inputURL, maxDimension: 160)
        let data = try XCTUnwrap(thumbData, "应能从 FLAC 文件中提取出专辑封面缩略图")
        XCTAssertGreaterThan(data.count, 100)
        // 验证 JPEG 魔数 FF D8 FF
        XCTAssertEqual(data[0], 0xFF)
        XCTAssertEqual(data[1], 0xD8)
    }

    private func runSync(_ executable: URL, args: [String]) throws {
        let proc = Process()
        proc.executableURL = executable
        proc.arguments = args
        let stderr = Pipe()
        proc.standardError = stderr
        try proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let err = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            XCTFail("命令执行失败 (\(proc.terminationStatus)): \(err)")
        }
    }
}
