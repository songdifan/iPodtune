import XCTest
@testable import iPodTuneCore

final class FFmpegDetectionTests: XCTestCase {
    func testParseFFmpegVersionStandardOutput() {
        let output = """
        ffmpeg version 7.1.1 Copyright (c) 2000-2025 the FFmpeg developers
        built with Apple clang version 16.0.0
        """
        XCTAssertEqual(ToolLocator.parseFFmpegVersion(from: output), "v7.1.1")
    }

    func testParseFFmpegVersionWithLeadingV() {
        let output = "ffmpeg version v8.0-tessus Copyright (c) 2000-2025"
        XCTAssertEqual(ToolLocator.parseFFmpegVersion(from: output), "v8.0-tessus")
    }

    func testParseFFmpegVersionInvalidOrEmpty() {
        XCTAssertNil(ToolLocator.parseFFmpegVersion(from: ""))
        XCTAssertNil(ToolLocator.parseFFmpegVersion(from: "not ffmpeg output"))
        XCTAssertNil(ToolLocator.parseFFmpegVersion(from: "ffmpeg version"))
    }

    func testEmptyToolLocatorIsNotReady() {
        let locator = ToolLocator.empty
        XCTAssertNil(locator.ffmpegURL)
        XCTAssertNil(locator.ffprobeURL)
        XCTAssertFalse(locator.isReady)
    }

    func testToolLocatorReadyWhenBothFFmpegAndFFprobeProvided() {
        let locator = ToolLocator(
            ffmpegURL: URL(fileURLWithPath: "/tmp/fake-ffmpeg"),
            ffprobeURL: URL(fileURLWithPath: "/tmp/fake-ffprobe"),
            autoDetect: false
        )
        XCTAssertTrue(locator.isReady)
    }

    func testCheckStatusReturnsNotInstalledForEmptyLocator() async {
        let service = FFmpegInstallerService()
        let result = await service.checkStatus(locator: .empty)
        XCTAssertEqual(result.state, .notInstalled)
    }

    func testCheckStatusReturnsInstalledForProvidedPaths() async {
        let service = FFmpegInstallerService()
        let locator = ToolLocator(
            ffmpegURL: URL(fileURLWithPath: "/tmp/nonexistent-ffmpeg-binary"),
            ffprobeURL: URL(fileURLWithPath: "/tmp/nonexistent-ffprobe-binary"),
            autoDetect: false
        )
        let result = await service.checkStatus(locator: locator)
        XCTAssertEqual(result.state, .installed(path: "/tmp/nonexistent-ffmpeg-binary", version: nil))
    }
}
