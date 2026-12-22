import SwiftUI
import iPodTuneCore

/// 为全部 21 款 iPod 机型绘制高辨识度的原生矢量示意图
struct IPodIllustrationView: View {
    let device: IPodDevice
    var height: CGFloat = 156

    var body: some View {
        ZStack {
            switch device.id {
            case "ipod-1g-scroll":
                ClassicOldWheelBody(height: height, isTouchWheel: false)
            case "ipod-2g-touchwheel":
                ClassicOldWheelBody(height: height, isTouchWheel: true)
            case "ipod-3g-dock":
                IPod3GDockBody(height: height)
            case "ipod-4g-clickwheel":
                ClickWheelIPodBody(
                    height: height,
                    aspect: 0.60,
                    shellColors: [.white, Color(white: 0.93)],
                    wheelColor: Color(white: 0.84),
                    screenStyle: .monochrome,
                    screenRatio: 0.34,
                    wheelScale: 0.66
                )
            case "ipod-4g-photo":
                ClickWheelIPodBody(
                    height: height,
                    aspect: 0.60,
                    shellColors: [.white, Color(white: 0.93)],
                    wheelColor: Color(white: 0.84),
                    screenStyle: .colorPhoto,
                    screenRatio: 0.35,
                    wheelScale: 0.66
                )
            case "ipod-5g-video":
                ClickWheelIPodBody(
                    height: height,
                    aspect: 0.60,
                    shellColors: [.white, Color(white: 0.94)],
                    wheelColor: Color(white: 0.87),
                    screenStyle: .colorVideo,
                    screenRatio: 0.42,
                    wheelScale: 0.58
                )
            case "ipod-classic-6g-7g":
                ClickWheelIPodBody(
                    height: height,
                    aspect: 0.60,
                    shellColors: [Color(white: 0.84), Color(white: 0.72)],
                    wheelColor: Color(white: 0.94),
                    screenStyle: .colorClassic,
                    screenRatio: 0.42,
                    wheelScale: 0.58
                )
            case "ipod-mini-1g":
                ClickWheelIPodBody(
                    height: height,
                    aspect: 0.54,
                    shellColors: [Color(red: 0.78, green: 0.85, blue: 0.92), Color(red: 0.65, green: 0.74, blue: 0.84)],
                    wheelColor: Color(white: 0.94),
                    screenStyle: .monochrome,
                    screenRatio: 0.30,
                    wheelScale: 0.72,
                    cornerFactor: 0.16
                )
            case "ipod-mini-2g":
                ClickWheelIPodBody(
                    height: height,
                    aspect: 0.54,
                    shellColors: [Color(red: 0.55, green: 0.84, blue: 0.77), Color(red: 0.42, green: 0.72, blue: 0.66)],
                    wheelColor: Color(white: 0.95),
                    screenStyle: .monochrome,
                    screenRatio: 0.30,
                    wheelScale: 0.72,
                    cornerFactor: 0.16
                )
            case "ipod-nano-1g":
                ClickWheelIPodBody(
                    height: height,
                    aspect: 0.44,
                    shellColors: [.white, Color(white: 0.93)],
                    wheelColor: Color(white: 0.86),
                    screenStyle: .colorPhoto,
                    screenRatio: 0.33,
                    wheelScale: 0.72
                )
            case "ipod-nano-2g":
                ClickWheelIPodBody(
                    height: height,
                    aspect: 0.44,
                    shellColors: [Color(red: 0.66, green: 0.86, blue: 0.47), Color(red: 0.52, green: 0.75, blue: 0.36)],
                    wheelColor: Color(white: 0.95),
                    screenStyle: .colorPhoto,
                    screenRatio: 0.33,
                    wheelScale: 0.72,
                    cornerFactor: 0.22
                )
            case "ipod-nano-3g":
                ClickWheelIPodBody(
                    height: height * 0.86,
                    aspect: 0.76,
                    shellColors: [Color(white: 0.88), Color(white: 0.76)],
                    wheelColor: Color(white: 0.96),
                    screenStyle: .colorCoverFlow,
                    screenRatio: 0.44,
                    wheelScale: 0.48
                )
            case "ipod-nano-4g":
                ClickWheelIPodBody(
                    height: height,
                    aspect: 0.42,
                    shellColors: [Color(red: 0.98, green: 0.56, blue: 0.24), Color(red: 0.88, green: 0.42, blue: 0.15)],
                    wheelColor: Color(white: 0.96),
                    screenStyle: .colorTall,
                    screenRatio: 0.45,
                    wheelScale: 0.72,
                    cornerFactor: 0.18
                )
            case "ipod-nano-5g":
                ClickWheelIPodBody(
                    height: height,
                    aspect: 0.42,
                    shellColors: [Color(red: 0.58, green: 0.40, blue: 0.84), Color(red: 0.42, green: 0.26, blue: 0.68)],
                    wheelColor: Color(white: 0.96),
                    screenStyle: .colorTall,
                    screenRatio: 0.48,
                    wheelScale: 0.70,
                    cornerFactor: 0.18
                )
            case "ipod-nano-6g":
                IPodNano6GBody(height: height * 0.66)
            case "ipod-nano-7g":
                IPodNano7GBody(height: height * 0.94)
            case "ipod-shuffle-1g":
                IPodShuffle1GBody(height: height)
            case "ipod-shuffle-2g":
                IPodShuffle2GBody(height: height * 0.54)
            case "ipod-shuffle-3g-4g":
                IPodShuffle4GBody(height: height * 0.60)
            case "ipod-touch-1g-4g":
                IPodTouchBody(
                    height: height,
                    aspect: 0.54,
                    bezelColor: Color(white: 0.10),
                    rimColor: Color(white: 0.82),
                    screenColors: [Color(red: 0.10, green: 0.24, blue: 0.48), Color(red: 0.16, green: 0.55, blue: 0.76)],
                    badge: nil
                )
            case "ipod-touch-5g-6g":
                IPodTouchBody(
                    height: height,
                    aspect: 0.49,
                    bezelColor: Color(white: 0.97),
                    rimColor: Color(red: 0.30, green: 0.68, blue: 0.94),
                    screenColors: [Color(red: 0.15, green: 0.46, blue: 0.88), Color(red: 0.34, green: 0.78, blue: 0.95)],
                    badge: nil
                )
            case "ipod-touch-7g":
                IPodTouchBody(
                    height: height,
                    aspect: 0.49,
                    bezelColor: Color(white: 0.08),
                    rimColor: Color(white: 0.45),
                    screenColors: [Color(red: 0.14, green: 0.14, blue: 0.40), Color(red: 0.42, green: 0.22, blue: 0.72), Color(red: 0.14, green: 0.64, blue: 0.84)],
                    badge: "24-bit"
                )
            default:
                ClickWheelIPodBody(
                    height: height,
                    aspect: 0.60,
                    shellColors: [.white, Color(white: 0.93)],
                    wheelColor: Color(white: 0.86),
                    screenStyle: .colorVideo,
                    screenRatio: 0.42,
                    wheelScale: 0.58
                )
            }
        }
        .frame(height: height + 10)
        .shadow(color: Color.black.opacity(0.14), radius: 10, x: 0, y: 6)
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: device.id)
    }
}

// MARK: - 屏幕样式

private enum IPodScreenStyle {
    case monochrome
    case colorPhoto
    case colorVideo
    case colorClassic
    case colorCoverFlow
    case colorTall
}

private struct IPodScreenContent: View {
    let style: IPodScreenStyle

    var body: some View {
        switch style {
        case .monochrome:
            ZStack(alignment: .topLeading) {
                LinearGradient(
                    colors: [Color(red: 0.76, green: 0.80, blue: 0.75), Color(red: 0.68, green: 0.73, blue: 0.68)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("iPod")
                            .font(.system(size: 7, weight: .bold, design: .monospaced))
                        Spacer()
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color.black.opacity(0.65))
                            .frame(width: 9, height: 4)
                    }
                    .padding(.horizontal, 5)
                    .padding(.top, 3)

                    Rectangle()
                        .fill(Color.black.opacity(0.35))
                        .frame(height: 0.8)

                    VStack(alignment: .leading, spacing: 2.5) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color.black.opacity(0.75))
                            .frame(height: 6)
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color.black.opacity(0.28))
                            .frame(width: 44, height: 4)
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color.black.opacity(0.22))
                            .frame(width: 36, height: 4)
                    }
                    .padding(.horizontal, 5)
                    .padding(.top, 1)
                }
                .foregroundStyle(Color.black.opacity(0.8))
            }
        case .colorPhoto, .colorVideo, .colorClassic, .colorCoverFlow, .colorTall:
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.08, green: 0.24, blue: 0.50), Color(red: 0.14, green: 0.58, blue: 0.78)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                VStack(spacing: 4) {
                    // 顶部蓝色状态条
                    HStack {
                        Circle().fill(Color.white.opacity(0.85)).frame(width: 3, height: 3)
                        Spacer()
                        RoundedRectangle(cornerRadius: 1).fill(Color.green.opacity(0.9)).frame(width: 8, height: 4)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.22))

                    Spacer(minLength: 0)

                    if style == .colorCoverFlow {
                        HStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 2).fill(Color.orange.opacity(0.8)).frame(width: 14, height: 14)
                            RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.95)).frame(width: 22, height: 22)
                                .overlay(Image(systemName: "music.note").font(.system(size: 10)).foregroundStyle(Color.blue))
                            RoundedRectangle(cornerRadius: 2).fill(Color.pink.opacity(0.8)).frame(width: 14, height: 14)
                        }
                    } else {
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(
                                    LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)
                                )
                                .frame(width: 20, height: 20)
                                .overlay(Image(systemName: "music.note").font(.system(size: 9, weight: .bold)).foregroundStyle(.white))

                            VStack(alignment: .leading, spacing: 2.5) {
                                Capsule().fill(Color.white.opacity(0.92)).frame(width: 26, height: 3)
                                Capsule().fill(Color.white.opacity(0.55)).frame(width: 18, height: 2.5)
                                Capsule().fill(Color.cyan.opacity(0.85)).frame(width: 22, height: 2)
                            }
                        }
                    }

                    Spacer(minLength: 0)
                }
            }
        }
    }
}

// MARK: - 1. 初代 1G (Scroll Wheel) & 2G (Touch Wheel)：滚轮外围 4 枚独立按键

private struct ClassicOldWheelBody: View {
    let height: CGFloat
    let isTouchWheel: Bool

    var body: some View {
        let width = height * 0.61
        let wheelSize = width * 0.62

        ZStack {
            RoundedRectangle(cornerRadius: width * 0.12)
                .fill(LinearGradient(colors: [.white, Color(white: 0.92)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: width * 0.12).strokeBorder(Color(white: 0.72), lineWidth: 1.5))

            VStack(spacing: height * 0.06) {
                IPodScreenContent(style: .monochrome)
                    .frame(width: width * 0.78, height: height * 0.32)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.black.opacity(0.35), lineWidth: 1))

                // 滚轮 + 外围 4 枚独立实体弧形按键
                ZStack {
                    Circle()
                        .strokeBorder(Color(white: 0.78), lineWidth: isTouchWheel ? 5 : 6)
                        .frame(width: wheelSize + 12, height: wheelSize + 12)

                    Circle()
                        .fill(Color(white: isTouchWheel ? 0.90 : 0.86))
                        .overlay(Circle().strokeBorder(Color(white: 0.72), lineWidth: 1))
                        .frame(width: wheelSize, height: wheelSize)

                    Circle()
                        .fill(Color.white)
                        .overlay(Circle().strokeBorder(Color(white: 0.75), lineWidth: 1))
                        .frame(width: wheelSize * 0.36, height: wheelSize * 0.36)

                    // 外围 4 个独立按键小圆标
                    Group {
                        Circle().fill(Color(white: 0.55)).frame(width: 4, height: 4).offset(y: -(wheelSize / 2 + 6))
                        Circle().fill(Color(white: 0.55)).frame(width: 4, height: 4).offset(y: (wheelSize / 2 + 6))
                        Circle().fill(Color(white: 0.55)).frame(width: 4, height: 4).offset(x: -(wheelSize / 2 + 6))
                        Circle().fill(Color(white: 0.55)).frame(width: 4, height: 4).offset(x: (wheelSize / 2 + 6))
                    }
                }
            }
            .padding(.vertical, height * 0.08)
        }
        .frame(width: width, height: height)
    }
}

// MARK: - 2. iPod 3G (Dock Connector)：标志性 4 枚红色背光横向触控键

private struct IPod3GDockBody: View {
    let height: CGFloat

    var body: some View {
        let width = height * 0.60
        let wheelSize = width * 0.56

        ZStack {
            RoundedRectangle(cornerRadius: width * 0.13)
                .fill(LinearGradient(colors: [.white, Color(white: 0.93)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: width * 0.13).strokeBorder(Color(white: 0.74), lineWidth: 1.5))

            VStack(spacing: height * 0.045) {
                IPodScreenContent(style: .monochrome)
                    .frame(width: width * 0.78, height: height * 0.30)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.black.opacity(0.35), lineWidth: 1))

                // 3G 标志性 4 枚红光触控圆键
                HStack(spacing: width * 0.06) {
                    ForEach(0..<4, id: \.self) { _ in
                        Circle()
                            .fill(Color(white: 0.95))
                            .overlay(Circle().strokeBorder(Color(red: 0.92, green: 0.25, blue: 0.22).opacity(0.85), lineWidth: 1.2))
                            .overlay(Circle().fill(Color(red: 0.95, green: 0.25, blue: 0.20).opacity(0.7)).frame(width: 4, height: 4))
                            .frame(width: width * 0.13, height: width * 0.13)
                    }
                }

                // 下方纯白触摸滚轮
                ZStack {
                    Circle()
                        .fill(Color(white: 0.95))
                        .overlay(Circle().strokeBorder(Color(white: 0.78), lineWidth: 1))
                        .frame(width: wheelSize, height: wheelSize)
                    Circle()
                        .fill(Color.white)
                        .overlay(Circle().strokeBorder(Color(white: 0.78), lineWidth: 1))
                        .frame(width: wheelSize * 0.38, height: wheelSize * 0.38)
                }
            }
            .padding(.vertical, height * 0.07)
        }
        .frame(width: width, height: height)
    }
}

// MARK: - 3. 通用 Click Wheel 家族（4G / photo / 5G / Classic / Mini / Nano 1G-5G）

private struct ClickWheelIPodBody: View {
    let height: CGFloat
    let aspect: CGFloat
    let shellColors: [Color]
    let wheelColor: Color
    let screenStyle: IPodScreenStyle
    let screenRatio: CGFloat
    let wheelScale: CGFloat
    var cornerFactor: CGFloat = 0.13

    var body: some View {
        let width = height * aspect
        let wheelSize = width * wheelScale

        ZStack {
            RoundedRectangle(cornerRadius: width * cornerFactor)
                .fill(LinearGradient(colors: shellColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(
                    RoundedRectangle(cornerRadius: width * cornerFactor)
                        .strokeBorder(Color.black.opacity(0.18), lineWidth: 1.2)
                )

            VStack(spacing: height * 0.065) {
                IPodScreenContent(style: screenStyle)
                    .frame(width: width * 0.80, height: height * screenRatio)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.black.opacity(0.32), lineWidth: 1))

                // 经典 Click Wheel
                ZStack {
                    Circle()
                        .fill(wheelColor)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 1))
                        .frame(width: wheelSize, height: wheelSize)

                    Group {
                        Circle().fill(Color.black.opacity(0.35)).frame(width: 3, height: 3).offset(y: -wheelSize * 0.35)
                        Circle().fill(Color.black.opacity(0.35)).frame(width: 3, height: 3).offset(y: wheelSize * 0.35)
                        Circle().fill(Color.black.opacity(0.35)).frame(width: 3, height: 3).offset(x: -wheelSize * 0.35)
                        Circle().fill(Color.black.opacity(0.35)).frame(width: 3, height: 3).offset(x: wheelSize * 0.35)
                    }

                    Circle()
                        .fill(LinearGradient(colors: shellColors, startPoint: .top, endPoint: .bottom))
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.16), lineWidth: 1))
                        .frame(width: wheelSize * 0.36, height: wheelSize * 0.36)
                }
            }
            .padding(.vertical, height * 0.07)
        }
        .frame(width: width, height: height)
    }
}

// MARK: - 4. iPod nano 6G（方形多点触控夹子）

private struct IPodNano6GBody: View {
    let height: CGFloat

    var body: some View {
        let size = height
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.14)
                .fill(LinearGradient(colors: [Color(white: 0.82), Color(white: 0.68)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: size * 0.14).strokeBorder(Color.black.opacity(0.22), lineWidth: 1.2))

            // 满屏 2x2 经典图标网格
            RoundedRectangle(cornerRadius: size * 0.08)
                .fill(Color(white: 0.10))
                .overlay {
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            MiniAppTile(color: .orange, symbol: "music.note")
                            MiniAppTile(color: .blue, symbol: "radio")
                        }
                        HStack(spacing: 8) {
                            MiniAppTile(color: .green, symbol: "figure.run")
                            MiniAppTile(color: .gray, symbol: "gearshape.fill")
                        }
                    }
                }
                .padding(size * 0.08)
        }
        .frame(width: size, height: size)
    }
}

private struct MiniAppTile: View {
    let color: Color
    let symbol: String

    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(color.gradient)
            .frame(width: 26, height: 26)
            .overlay(Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white))
    }
}

// MARK: - 5. iPod nano 7G（修长蓝牙大屏 + 圆形 Home 键）

private struct IPodNano7GBody: View {
    let height: CGFloat

    var body: some View {
        let width = height * 0.52
        ZStack {
            RoundedRectangle(cornerRadius: width * 0.14)
                .fill(LinearGradient(colors: [Color(white: 0.96), Color(white: 0.88)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: width * 0.14).strokeBorder(Color(red: 0.36, green: 0.68, blue: 0.92), lineWidth: 2))

            VStack(spacing: height * 0.04) {
                IPodScreenContent(style: .colorTall)
                    .frame(width: width * 0.82, height: height * 0.70)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.black.opacity(0.2), lineWidth: 1))

                Circle()
                    .fill(Color(white: 0.92))
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.22), lineWidth: 1))
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.28), lineWidth: 0.8).frame(width: 6, height: 6))
                    .frame(width: width * 0.24, height: width * 0.24)
            }
            .padding(.vertical, height * 0.06)
        }
        .frame(width: width, height: height)
    }
}

// MARK: - 6. iPod shuffle 1G（经典纯白口香糖 U 盘）

private struct IPodShuffle1GBody: View {
    let height: CGFloat

    var body: some View {
        let width = height * 0.32
        ZStack {
            RoundedRectangle(cornerRadius: width * 0.16)
                .fill(LinearGradient(colors: [.white, Color(white: 0.92)], startPoint: .leading, endPoint: .trailing))
                .overlay(RoundedRectangle(cornerRadius: width * 0.16).strokeBorder(Color(white: 0.74), lineWidth: 1.2))

            VStack(spacing: 0) {
                Spacer()
                ZStack {
                    Circle()
                        .fill(Color(white: 0.96))
                        .overlay(Circle().strokeBorder(Color(white: 0.78), lineWidth: 1))
                        .frame(width: width * 0.78, height: width * 0.78)
                    Circle()
                        .fill(Color(white: 0.88))
                        .frame(width: width * 0.34, height: width * 0.34)
                }
                Spacer()
                // 底部 USB 保护盖接缝
                Rectangle()
                    .fill(Color(white: 0.78))
                    .frame(height: 1)
                    .padding(.bottom, height * 0.20)
            }
        }
        .frame(width: width, height: height)
    }
}

// MARK: - 7. iPod shuffle 2G（横向铝制小夹子）

private struct IPodShuffle2GBody: View {
    let height: CGFloat

    var body: some View {
        let width = height * 1.52
        let wheelSize = height * 0.74

        ZStack {
            RoundedRectangle(cornerRadius: height * 0.14)
                .fill(LinearGradient(colors: [Color(white: 0.88), Color(white: 0.74)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: height * 0.14).strokeBorder(Color.black.opacity(0.2), lineWidth: 1.2))

            HStack {
                Spacer()
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.95))
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 1))
                        .frame(width: wheelSize, height: wheelSize)
                    Circle()
                        .fill(Color(white: 0.82))
                        .frame(width: wheelSize * 0.44, height: wheelSize * 0.44)
                }
                .padding(.trailing, height * 0.14)
            }
        }
        .frame(width: width, height: height)
    }
}

// MARK: - 8. iPod shuffle 3G / 4G（正方形铝制小夹子）

private struct IPodShuffle4GBody: View {
    let height: CGFloat

    var body: some View {
        let size = height
        let wheelSize = size * 0.72

        ZStack {
            RoundedRectangle(cornerRadius: size * 0.14)
                .fill(LinearGradient(colors: [Color(white: 0.88), Color(white: 0.74)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: size * 0.14).strokeBorder(Color.black.opacity(0.22), lineWidth: 1.2))

            ZStack {
                Circle()
                    .fill(Color(white: 0.16))
                    .frame(width: wheelSize, height: wheelSize)
                Circle()
                    .fill(Color(white: 0.82))
                    .frame(width: wheelSize * 0.48, height: wheelSize * 0.48)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 9. iPod touch 家族（1G–4G / 5G–6G / 7G）

private struct IPodTouchBody: View {
    let height: CGFloat
    let aspect: CGFloat
    let bezelColor: Color
    let rimColor: Color
    let screenColors: [Color]
    let badge: String?

    var body: some View {
        let width = height * aspect

        ZStack {
            RoundedRectangle(cornerRadius: width * 0.16)
                .fill(bezelColor)
                .overlay(RoundedRectangle(cornerRadius: width * 0.16).strokeBorder(rimColor, lineWidth: 2.2))

            VStack(spacing: height * 0.035) {
                // 顶部扬声器/摄像头微孔
                Circle()
                    .fill(Color.gray.opacity(0.5))
                    .frame(width: 4, height: 4)

                // 全彩屏幕
                ZStack {
                    LinearGradient(colors: screenColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    VStack(spacing: 6) {
                        Image(systemName: "waveform")
                            .font(.system(size: width * 0.28, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                        if let badge {
                            Text(badge)
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Color.black.opacity(0.35), in: Capsule())
                        }
                    }
                }
                .frame(width: width * 0.84, height: height * 0.72)
                .clipShape(RoundedRectangle(cornerRadius: 3))

                // Home 键
                Circle()
                    .fill(bezelColor == Color(white: 0.97) ? Color(white: 0.90) : Color(white: 0.16))
                    .overlay(Circle().strokeBorder(Color.gray.opacity(0.45), lineWidth: 1))
                    .frame(width: width * 0.20, height: width * 0.20)
            }
            .padding(.vertical, height * 0.045)
        }
        .frame(width: width, height: height)
    }
}
