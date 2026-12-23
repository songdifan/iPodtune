import SwiftUI
import AppKit

/// 浅色（原生清爽）与深色（SONG 品牌规范曜石深空 + 电光青蓝紫渐变）双模式主题配置，自动跟随 macOS 系统外观
struct AppTheme {
    let colorScheme: ColorScheme

    var isDark: Bool { colorScheme == .dark }

    // 品牌固定主色卡
    static let brandCyan = Color(red: 0.00, green: 0.90, blue: 1.00)   // #00E5FF
    static let brandBlue = Color(red: 0.16, green: 0.45, blue: 1.00)   // #2973FF
    static let brandPurple = Color(red: 0.57, green: 0.36, blue: 0.98) // #915CFA

    static var brandGradient: LinearGradient {
        LinearGradient(
            colors: [brandCyan, brandBlue, brandPurple],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    var windowBackground: Color {
        isDark ? Color(red: 0.071, green: 0.082, blue: 0.125) : Color(nsColor: .windowBackgroundColor)
    }

    var sidebarBackground: Color {
        isDark ? Color(red: 0.082, green: 0.098, blue: 0.149) : Color.clear
    }

    var inspectorBackground: Color {
        isDark ? Color(red: 0.082, green: 0.098, blue: 0.149) : Color(nsColor: .underPageBackgroundColor)
    }

    var barBackground: Color {
        isDark ? Color(red: 0.090, green: 0.106, blue: 0.161) : Color(nsColor: .windowBackgroundColor)
    }

    var cardBackground: Color {
        isDark ? Color(red: 0.118, green: 0.141, blue: 0.212) : Color(nsColor: .controlBackgroundColor)
    }

    var selectedCardBackground: Color {
        isDark ? Self.brandBlue.opacity(0.22) : Color.accentColor.opacity(0.14)
    }

    var selectedBorderStyle: AnyShapeStyle {
        isDark ? AnyShapeStyle(Self.brandGradient.opacity(0.75)) : AnyShapeStyle(Color.accentColor.opacity(0.45))
    }

    var cardBorderColor: Color {
        isDark ? Color.white.opacity(0.08) : Color.primary.opacity(0.07)
    }

    var accentColor: Color {
        isDark ? Self.brandCyan : Color.accentColor
    }
}

/// 窗口右上角纯图形品牌 LOGO（自动随系统深/浅色调整投影微光）
struct BrandTopRightLogoView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if let img = BrandLogoLoader.shared.image {
                Image(nsImage: img)
                    .interpolation(.high)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
                    .shadow(
                        color: AppTheme.brandBlue.opacity(colorScheme == .dark ? 0.55 : 0.20),
                        radius: 4,
                        x: 0,
                        y: 1
                    )
            } else {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(AppTheme.brandGradient)
            }
        }
        .help("iPodTune")
    }
}

@MainActor
private final class BrandLogoLoader {
    static let shared = BrandLogoLoader()
    private(set) lazy var image: NSImage? = loadImage()

    private func loadImage() -> NSImage? {
        if let bundleURL = Bundle.main.url(forResource: "BrandLogo", withExtension: "png"),
           let img = NSImage(contentsOf: bundleURL) {
            return img
        }
        let cwdURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/BrandLogo.png")
        if FileManager.default.fileExists(atPath: cwdURL.path),
           let img = NSImage(contentsOf: cwdURL) {
            return img
        }
        if let execURL = Bundle.main.executableURL {
            let relURL = execURL
                .deletingLastPathComponent()
                .appendingPathComponent("../Resources/BrandLogo.png")
                .standardizedFileURL
            if FileManager.default.fileExists(atPath: relURL.path),
               let img = NSImage(contentsOf: relURL) {
                return img
            }
        }
        return nil
    }
}
