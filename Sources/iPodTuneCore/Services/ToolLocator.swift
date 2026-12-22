import Foundation

/// 定位系统或内置的 ffmpeg / ffprobe / ipodtune-gpod 可执行文件
public struct ToolLocator: Sendable {
    public let ffmpegURL: URL?
    public let ffprobeURL: URL?
    public let gpodHelperURL: URL?

    public init(
        ffmpegURL: URL? = nil,
        ffprobeURL: URL? = nil,
        gpodHelperURL: URL? = nil
    ) {
        self.ffmpegURL = ffmpegURL ?? Self.findExecutable(named: "ffmpeg")
        self.ffprobeURL = ffprobeURL ?? Self.findExecutable(named: "ffprobe")
        self.gpodHelperURL = gpodHelperURL ?? Self.findExecutable(named: "ipodtune-gpod")
    }

    public var isReady: Bool {
        ffmpegURL != nil && ffprobeURL != nil
    }

    public var isGpodReady: Bool {
        gpodHelperURL != nil
    }

    public static func findExecutable(named name: String) -> URL? {
        var candidates: [URL] = []

        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("bin/\(name)"))
            candidates.append(resourceURL.appendingPathComponent(name))
        }

        // 开发与 swift test 环境：检查工程目录 Resources/bin/
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        candidates.append(cwd.appendingPathComponent("Resources/bin/\(name)"))

        // 基于源码文件路径回溯工程根目录（便于在任意工作目录运行 swift test）
        let sourceFileURL = URL(fileURLWithPath: #filePath)
        let projectRoot = sourceFileURL
            .deletingLastPathComponent() // Services
            .deletingLastPathComponent() // iPodTuneCore
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // iPodTune
        candidates.append(projectRoot.appendingPathComponent("Resources/bin/\(name)"))

        let standardPaths = [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/opt/local/bin/\(name)",
            "/usr/bin/\(name)"
        ]
        candidates.append(contentsOf: standardPaths.map { URL(fileURLWithPath: $0) })

        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                candidates.append(URL(fileURLWithPath: String(dir)).appendingPathComponent(name))
            }
        }

        let fm = FileManager.default
        for url in candidates {
            if fm.isExecutableFile(atPath: url.path) {
                return url
            }
        }
        return nil
    }
}
