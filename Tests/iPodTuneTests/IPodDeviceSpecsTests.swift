import XCTest
@testable import iPodTuneCore

final class IPodDeviceSpecsTests: XCTestCase {
    func testCatalogCoversAll20ModelsFrom2001To2019() {
        XCTAssertEqual(IPodCatalog.allDevices.count, 22)
        let ids = Set(IPodCatalog.allDevices.map(\.id))
        XCTAssertEqual(ids.count, IPodCatalog.allDevices.count, "所有 iPod 机型 ID 必须唯一")

        // 核实最古老到最新关键型号均存在
        XCTAssertNotNil(IPodCatalog.allDevices.first { $0.id == "ipod-1g-scroll" })
        XCTAssertNotNil(IPodCatalog.allDevices.first { $0.id == "ipod-2g-touchwheel" })
        XCTAssertNotNil(IPodCatalog.allDevices.first { $0.id == "ipod-3g-dock" })
        XCTAssertNotNil(IPodCatalog.allDevices.first { $0.id == "ipod-4g-clickwheel" })
        XCTAssertNotNil(IPodCatalog.allDevices.first { $0.id == "ipod-4g-photo" })
        XCTAssertNotNil(IPodCatalog.allDevices.first { $0.id == "ipod-mini-1g" })
        XCTAssertNotNil(IPodCatalog.allDevices.first { $0.id == "ipod-nano-4g" })
        XCTAssertNotNil(IPodCatalog.allDevices.first { $0.id == "ipod-nano-5g" })
        XCTAssertNotNil(IPodCatalog.allDevices.first { $0.id == "ipod-shuffle-1g" })
        XCTAssertNotNil(IPodCatalog.allDevices.first { $0.id == "ipod-touch-7g" })
    }

    func testAncientIPodFormatRestrictions() throws {
        let ipod1G = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-1g-scroll" })
        XCTAssertFalse(ipod1G.supportsALAC)
        XCTAssertFalse(ipod1G.supportsArtwork)
        XCTAssertEqual(ipod1G.maxBitDepth, 16)
        XCTAssertEqual(ipod1G.maxSampleRate, 44100)

        let shuffle1G = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-shuffle-1g" })
        XCTAssertFalse(shuffle1G.supportsALAC)
        XCTAssertFalse(shuffle1G.supportsAIFF)
        XCTAssertTrue(shuffle1G.supports(format: .wav))
        XCTAssertFalse(shuffle1G.supportsArtwork)

        let shuffle2G = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-shuffle-2g" })
        XCTAssertFalse(shuffle2G.supportsALAC)
        XCTAssertTrue(shuffle2G.supportsAIFF)

        let ipodPhoto = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-4g-photo" })
        XCTAssertTrue(ipodPhoto.supportsArtwork)
        XCTAssertEqual(ipodPhoto.maxArtworkDimension, 500)

        let touch7G = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-touch-7g" })
        XCTAssertTrue(touch7G.supportsALAC)
        XCTAssertEqual(touch7G.maxBitDepth, 24)
        XCTAssertEqual(touch7G.maxSampleRate, 48000)
    }

    func testConfigSanitizeWhenSwitchingToShuffle1G() throws {
        let shuffle1G = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-shuffle-1g" })
        var config = ConversionConfig(
            format: .alac,
            bitrateKbps: 256,
            sampleRate: 48000,
            bitDepth: 24,
            artworkMode: .optimizeForDevice
        )

        let notices = config.sanitize(for: shuffle1G, adaptArtworkMode: true)
        XCTAssertFalse(notices.isEmpty)
        XCTAssertEqual(config.format, .aac)
        XCTAssertEqual(config.sampleRate, 44100)
        XCTAssertEqual(config.bitDepth, 16)
        XCTAssertEqual(config.artworkMode, .stripArtwork)
    }

    func testTrackCompatibilityDetection() throws {
        let classic5G = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-5g-video" })
        let ipod1G = try XCTUnwrap(IPodCatalog.allDevices.first { $0.id == "ipod-1g-scroll" })

        // 24-bit / 96kHz FLAC 不被任何 iPod 原生支持
        let flacTrack = AudioTrack(
            sourceURL: URL(fileURLWithPath: "/tmp/hi-res.flac"),
            metadata: AudioMetadata(title: "HiRes", codecName: "flac", sampleRate: 96000, bitDepth: 24)
        )
        if case .unsupported = flacTrack.compatibility(for: classic5G) {} else {
            XCTFail("FLAC 应判定为 unsupported")
        }

        // 24-bit ALAC 在 Classic 5G 上超过位深上限
        let alac24 = AudioTrack(
            sourceURL: URL(fileURLWithPath: "/tmp/alac24.m4a"),
            metadata: AudioMetadata(title: "ALAC24", codecName: "alac", sampleRate: 44100, bitDepth: 24)
        )
        if case .needsConversion = alac24.compatibility(for: classic5G) {} else {
            XCTFail("24-bit ALAC 在 Classic 5G 上应判定为 needsConversion")
        }

        // 16-bit/44.1k ALAC 在 Classic 5G 上完全兼容，但在 1G 上不支持
        let alac16 = AudioTrack(
            sourceURL: URL(fileURLWithPath: "/tmp/alac16.m4a"),
            metadata: AudioMetadata(title: "ALAC16", codecName: "alac", sampleRate: 44100, bitDepth: 16)
        )
        XCTAssertTrue(alac16.compatibility(for: classic5G).isDirectlyCompatible)
        if case .unsupported = alac16.compatibility(for: ipod1G) {} else {
            XCTFail("1G Scroll Wheel 不支持 ALAC，应判定为 unsupported")
        }
    }
}
