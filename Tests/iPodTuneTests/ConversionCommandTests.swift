import XCTest
@testable import iPodTuneCore

final class ConversionCommandTests: XCTestCase {
    func testFFmpegArgsForClassic5GALACWithArtwork() throws {
        let device = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-5g-video" })
        let config = ConversionConfig(
            format: .alac,
            bitrateKbps: 256,
            sampleRate: 44100,
            bitDepth: 16,
            artworkMode: .optimizeForDevice
        )
        let meta = AudioMetadata(title: "Test", codecName: "flac", sampleRate: 96000, bitDepth: 24, hasArtwork: true)

        let args = AudioConverterService.buildFFmpegArguments(
            inputURL: URL(fileURLWithPath: "/tmp/in.flac"),
            outputURL: URL(fileURLWithPath: "/tmp/out.m4a"),
            metadata: meta,
            device: device,
            config: config
        )

        XCTAssertTrue(args.contains("-c:a"))
        XCTAssertTrue(args.contains("alac"))
        XCTAssertTrue(args.contains("s16p"))
        XCTAssertTrue(args.contains("44100"))
        XCTAssertTrue(args.contains("-c:v"))
        XCTAssertTrue(args.contains("mjpeg"))
        XCTAssertTrue(args.contains("attached_pic"))
        XCTAssertFalse(args.contains("-vn"))
    }

    func testFFmpegArgsForIPod1GStripsArtworkAndUsesID3v23() throws {
        let device = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-1g-scroll" })
        var config = ConversionConfig(format: .mp3, bitrateKbps: 320, sampleRate: 44100, bitDepth: 16)
        config.sanitize(for: device, adaptArtworkMode: true)

        let meta = AudioMetadata(title: "OldSchool", codecName: "flac", sampleRate: 44100, bitDepth: 16, hasArtwork: true)
        let args = AudioConverterService.buildFFmpegArguments(
            inputURL: URL(fileURLWithPath: "/tmp/in.flac"),
            outputURL: URL(fileURLWithPath: "/tmp/out.mp3"),
            metadata: meta,
            device: device,
            config: config
        )

        XCTAssertTrue(args.contains("libmp3lame"))
        XCTAssertTrue(args.contains("-id3v2_version"))
        XCTAssertTrue(args.contains("3"))
        XCTAssertTrue(args.contains("-vn"))
    }

    func testFFmpegArgsForShuffle1GUsesAudioToolboxAAC() throws {
        let device = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-shuffle-1g" })
        var config = ConversionConfig(format: .aac, bitrateKbps: 192, sampleRate: 44100, bitDepth: 16)
        config.sanitize(for: device, adaptArtworkMode: true)

        let args = AudioConverterService.buildFFmpegArguments(
            inputURL: URL(fileURLWithPath: "/tmp/in.flac"),
            outputURL: URL(fileURLWithPath: "/tmp/out.m4a"),
            metadata: AudioMetadata(title: "Shuffle", codecName: "flac", sampleRate: 44100, bitDepth: 16, hasArtwork: true),
            device: device,
            config: config,
            useAudioToolboxAAC: true
        )

        XCTAssertTrue(args.contains("aac_at"))
        XCTAssertTrue(args.contains("192k"))
        XCTAssertTrue(args.contains("-vn"))
    }
}
