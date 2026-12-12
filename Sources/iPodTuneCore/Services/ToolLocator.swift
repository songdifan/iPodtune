import Foundation

/// 定位系统或内置的 ffmpeg / ffprobe 可执行文件
public struct ToolLocator: Sendable {
    public let ffmpegURL: URL?
    public let ffprobeURL: URL?

    public init(ffmpegURL: URL? = nil, ffprobeURL: URL? = nil) {
        self.ffmpegURL = ffmpegURL ?? Self.findExecutable(named: "ffmpeg")
        self.ffprobeURL = ffprobeURL ?? Self.findExecutable(named: "ffprobe")
    }

    public var isReady: Bool {
        ffmpegURL != nil && ffprobeURL != nil
    }

    public static func findExecutable(named name: String) -> URL? {
        var candidates: [URL] = []

        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("bin/\(name)"))
            candidates.append(resourceURL.appendingPathComponent(name))
        }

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
