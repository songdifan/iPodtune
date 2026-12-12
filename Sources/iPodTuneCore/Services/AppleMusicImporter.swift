import Foundation

/// 将转换完成的音频文件导入 macOS「音乐」(Apple Music) 应用
public enum AppleMusicImporter {
    public static func importFiles(_ urls: [URL]) async -> (imported: Int, errorMessage: String?) {
        guard !urls.isEmpty else { return (0, nil) }

        // 使用 AppleScript 调用 Music.app 的 add 命令导入文件
        let posixPaths = urls.map { url in
            let escaped = url.path
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "POSIX file \"\(escaped)\""
        }.joined(separator: ", ")

        let script = """
        tell application "Music"
            add {\(posixPaths)}
        end tell
        """

        return await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]

            let stderr = Pipe()
            process.standardError = stderr

            process.terminationHandler = { proc in
                if proc.terminationStatus == 0 {
                    continuation.resume(returning: (urls.count, nil))
                } else {
                    let data = stderr.fileHandleForReading.readDataToEndOfFile()
                    let msg = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(returning: (0, msg ?? "导入 Apple Music 失败"))
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(returning: (0, error.localizedDescription))
            }
        }
    }
}
