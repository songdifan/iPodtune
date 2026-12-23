import Foundation

/// 定位系统或内置的 ffmpeg / ffprobe / ipodtune-gpod / brew 可执行文件
public struct ToolLocator: Sendable {
    public let ffmpegURL: URL?
    public let ffprobeURL: URL?
    public let gpodHelperURL: URL?
    public let brewURL: URL?

    public init(
        ffmpegURL: URL? = nil,
        ffprobeURL: URL? = nil,
        gpodHelperURL: URL? = nil,
        brewURL: URL? = nil,
        autoDetect: Bool = true
    ) {
        self.ffmpegURL = ffmpegURL ?? (autoDetect ? Self.findExecutable(named: "ffmpeg") : nil)
        self.ffprobeURL = ffprobeURL ?? (autoDetect ? Self.findExecutable(named: "ffprobe") : nil)
        self.gpodHelperURL = gpodHelperURL ?? (autoDetect ? Self.findExecutable(named: "ipodtune-gpod") : nil)
        self.brewURL = brewURL ?? (autoDetect ? Self.findExecutable(named: "brew") : nil)
    }

    /// 供单元测试模拟工具未安装状态
    public static let empty = ToolLocator(autoDetect: false)

    public var isReady: Bool {
        ffmpegURL != nil && ffprobeURL != nil
    }

    public var isGpodReady: Bool {
        gpodHelperURL != nil
    }

    /// 从 `ffmpeg -version` 输出首行解析版本号（如 `"ffmpeg version 7.1.1 Copyright ..."` -> `"v7.1.1"`）
    public static func parseFFmpegVersion(from output: String) -> String? {
        guard let firstLine = output
            .split(whereSeparator: \.isNewline)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !firstLine.isEmpty else {
            return nil
        }
        let tokens = firstLine.split(whereSeparator: \.isWhitespace).map(String.init)
        guard tokens.count >= 3, tokens[0].lowercased() == "ffmpeg", tokens[1].lowercased() == "version" else {
            return nil
        }
        let rawVersion = tokens[2]
        guard !rawVersion.isEmpty else { return nil }
        return rawVersion.hasPrefix("v") ? rawVersion : "v\(rawVersion)"
    }

    /// 运行 `ffmpeg -version` 获取当前可执行文件版本
    public static func detectFFmpegVersion(at ffmpegURL: URL) -> String? {
        let process = Process()
        process.executableURL = ffmpegURL
        process.arguments = ["-version"]

        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()

        do {
            try process.run()
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let text = String(data: data, encoding: .utf8) else {
                return nil
            }
            return parseFFmpegVersion(from: text)
        } catch {
            return nil
        }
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
