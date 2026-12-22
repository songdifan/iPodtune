import SwiftUI
import AppKit
import iPodTuneCore

/// 按照 macOS 访达原生样式显示已连接 iPod 的官方分色实机图片（优先加载系统 512×512 `.icns`）
struct ConnectedIPodIconView: View {
    let connected: ConnectedIPodState
    var size: CGFloat = 72

    var body: some View {
        let appearance = IPodAppearanceResolver.resolve(for: connected)
        if let iconURL = appearance.iconURL, let nsImage = SystemIPodIconCache.shared.image(for: iconURL) {
            Image(nsImage: nsImage)
                .interpolation(.high)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            IPodIllustrationView(device: connected.recognizedDevice, height: size * 0.92)
                .frame(width: size, height: size)
        }
    }
}

/// 机身配色小圆点 + 中文颜色名胶囊（例如 `● 粉色`）
struct IPodColorBadgeView: View {
    let color: IPodShellColor

    var body: some View {
        let rgb = color.swatchRGB
        HStack(spacing: 5) {
            Circle()
                .fill(Color(red: rgb.0, green: rgb.1, blue: rgb.2))
                .frame(width: 8, height: 8)
                .overlay(
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.7)
                )
            Text(color.displayName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.85))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Color.secondary.opacity(0.11), in: Capsule())
    }
}

@MainActor
private final class SystemIPodIconCache {
    static let shared = SystemIPodIconCache()
    private var cache: [String: NSImage] = [:]

    func image(for url: URL) -> NSImage? {
        if let hit = cache[url.path] {
            return hit
        }
        guard let img = NSImage(contentsOf: url) else { return nil }
        cache[url.path] = img
        return img
    }
}
