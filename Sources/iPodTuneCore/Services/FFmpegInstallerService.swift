import Foundation
import os

/// FFmpeg 转码引擎的检测与安装状态
public enum FFmpegInstallState: Equatable, Sendable {
    case checking
    case installed(path: String, version: String?)
    case notInstalled
    case installing(statusText: String, progress: Double?)
    case failed(message: String)
}

/// 负责检测本机 FFmpeg 可用性，并通过 Homebrew 执行一键安装
public actor FFmpegInstallerService {
    public init() {}

    /// 检测当前 ToolLocator 中的 ffmpeg / ffprobe 是否就绪
    public func checkStatus(locator: ToolLocator = ToolLocator()) -> (locator: ToolLocator, state: FFmpegInstallState) {
        guard locator.isReady, let ffmpegURL = locator.ffmpegURL else {
            return (locator, .notInstalled)
        }
        let version = ToolLocator.detectFFmpegVersion(at: ffmpegURL)
        return (locator, .installed(path: ffmpegURL.path, version: version))
    }

    /// 一键安装 FFmpeg（优先静默调用 Homebrew，若未安装 Homebrew 则在终端打开官方安装脚本）
    public func installFFmpeg(
        onProgress: @escaping @Sendable (String, Double?) -> Void
    ) async -> (locator: ToolLocator, state: FFmpegInstallState) {
        guard let brewURL = ToolLocator.findExecutable(named: "brew") else {
            return launchTerminalHomebrewInstaller()
        }

        onProgress("正在启动 Homebrew 安装 FFmpeg…", 0.12)

        let process = Process()
        process.executableURL = brewURL
        process.arguments = ["install", "ffmpeg"]

        var env = ProcessInfo.processInfo.environment
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        let defaultPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        if let existingPath = env["PATH"], !existingPath.isEmpty {
            env["PATH"] = "\(defaultPath):\(existingPath)"
        } else {
            env["PATH"] = defaultPath
        }
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let outputState = OSAllocatedUnfairLock(initialState: BrewOutputBuffer())

        let handleChunk: @Sendable (Data) -> Void = { data in
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            let update: (String, Double?)? = outputState.withLock { buf in
                buf.append(chunk)
            }
            if let (text, progress) = update {
                onProgress(text, progress)
            }
        }

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            handleChunk(handle.availableData)
        }
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            handleChunk(handle.availableData)
        }

        do {
            try process.run()
        } catch {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            return (ToolLocator(), .failed(message: "无法启动 Homebrew：\(error.localizedDescription)"))
        }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            process.terminationHandler = { _ in
                continuation.resume()
            }
        }

        stdoutPipe.fileHandleForReading.readabilityHandler = nil
        stderrPipe.fileHandleForReading.readabilityHandler = nil

        let remainingOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let remainingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        handleChunk(remainingOut)
        handleChunk(remainingErr)

        if process.terminationStatus == 0 {
            onProgress("正在验证 FFmpeg 安装结果…", 0.96)
            return checkStatus(locator: ToolLocator())
        } else {
            let lastLine = outputState.withLock { $0.lastNonEmptyLine }
            let message = lastLine ?? "Homebrew 安装失败（退出码 \(process.terminationStatus)）"
            return (ToolLocator(), .failed(message: message))
        }
    }

    private func launchTerminalHomebrewInstaller() -> (locator: ToolLocator, state: FFmpegInstallState) {
        let scriptURL = URL(fileURLWithPath: "/tmp/ipodtune_install_ffmpeg.command")
        let scriptContent = """
        #!/bin/zsh
        echo "=========================================="
        echo "  iPodTune · 安装 Homebrew 与 FFmpeg"
        echo "=========================================="
        if ! command -v brew >/dev/null 2>&1; then
          echo "正在安装 Homebrew，请按终端提示完成授权..."
          /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        fi
        if [ -x /opt/homebrew/bin/brew ]; then
          eval "$(/opt/homebrew/bin/brew shellenv)"
        elif [ -x /usr/local/bin/brew ]; then
          eval "$(/usr/local/bin/brew shellenv)"
        fi
        echo "正在安装 FFmpeg..."
        brew install ffmpeg
        echo ""
        echo "安装流程结束！请回到 iPodTune 点击「重新检测」。"
        read -n 1 -s -r -p "按任意键关闭窗口..."
        """

        do {
            try scriptContent.write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

            let openProcess = Process()
            openProcess.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            openProcess.arguments = [scriptURL.path]
            try openProcess.run()

            return (
                ToolLocator(),
                .failed(message: "未检测到 Homebrew，已在终端打开安装脚本，完成后请点击「重新检测」")
            )
        } catch {
            return (
                ToolLocator(),
                .failed(message: "未检测到 Homebrew，请先访问 https://brew.sh 安装后再试")
            )
        }
    }
}

private struct BrewOutputBuffer: Sendable {
    private var pendingFragment: String = ""
    var lastNonEmptyLine: String?

    mutating func append(_ chunk: String) -> (String, Double?)? {
        pendingFragment += chunk
        var latestUpdate: (String, Double?)?

        while let range = pendingFragment.rangeOfCharacter(from: .newlines) {
            let line = String(pendingFragment[..<range.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            pendingFragment.removeSubrange(..<range.upperBound)

            guard !line.isEmpty else { continue }
            lastNonEmptyLine = line

            if line.contains("Fetching") {
                latestUpdate = ("正在获取 FFmpeg 软件包清单…", 0.22)
            } else if line.contains("Downloading") {
                latestUpdate = ("正在下载 FFmpeg 及依赖库…", 0.45)
            } else if line.contains("Pouring") {
                latestUpdate = ("正在解压并部署 FFmpeg…", 0.75)
            } else if line.contains("Installing") || line.contains("Summary") || line.contains("Caveats") {
                latestUpdate = ("正在完成 FFmpeg 配置…", 0.92)
            }
        }
        return latestUpdate
    }
}
