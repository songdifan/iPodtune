import Foundation

/// iPod 官方机身配色
public enum IPodShellColor: String, CaseIterable, Hashable, Sendable {
    case white
    case silver
    case black
    case blackRed
    case spaceGray
    case darkGray
    case gold
    case pink
    case blue
    case green
    case orange
    case yellow
    case purple
    case red

    /// 中文展示名称
    public var displayName: String {
        switch self {
        case .white: return "白色"
        case .silver: return "银色"
        case .black: return "黑色"
        case .blackRed: return "U2 黑红特别版"
        case .spaceGray: return "深空灰色"
        case .darkGray: return "石墨灰"
        case .gold: return "金色"
        case .pink: return "粉色"
        case .blue: return "蓝色"
        case .green: return "绿色"
        case .orange: return "橙色"
        case .yellow: return "黄色"
        case .purple: return "紫色"
        case .red: return "(PRODUCT)RED 红色"
        }
    }

    /// 对应苹果官方 AMPDevices `.icns` 文件名中的颜色后缀
    public var iconFileColorSuffix: String {
        switch self {
        case .white: return "White"
        case .silver: return "Silver"
        case .black: return "Black"
        case .blackRed: return "BlackRed"
        case .spaceGray: return "SpaceGray"
        case .darkGray: return "DarkGray"
        case .gold: return "Gold"
        case .pink: return "Pink"
        case .blue: return "Blue"
        case .green: return "Green"
        case .orange: return "Orange"
        case .yellow: return "Yellow"
        case .purple: return "Purple"
        case .red: return "Red"
        }
    }

    /// 用于 UI 机身颜色圆点徽章的 sRGB 数值
    public var swatchRGB: (Double, Double, Double) {
        switch self {
        case .white: return (0.95, 0.95, 0.96)
        case .silver: return (0.78, 0.80, 0.82)
        case .black: return (0.16, 0.17, 0.19)
        case .blackRed: return (0.80, 0.14, 0.18)
        case .spaceGray: return (0.42, 0.44, 0.47)
        case .darkGray: return (0.33, 0.35, 0.38)
        case .gold: return (0.85, 0.74, 0.50)
        case .pink: return (0.93, 0.34, 0.58)
        case .blue: return (0.18, 0.56, 0.90)
        case .green: return (0.45, 0.78, 0.32)
        case .orange: return (0.96, 0.52, 0.18)
        case .yellow: return (0.95, 0.82, 0.22)
        case .purple: return (0.58, 0.36, 0.82)
        case .red: return (0.86, 0.18, 0.20)
        }
    }
}

/// 已解析的 iPod 外观信息（机身颜色 + macOS 原生官方高清 `.icns` 图标路径）
public struct IPodResolvedAppearance: Equatable, Sendable {
    public let shellColor: IPodShellColor?
    public let iconURL: URL?
    public let iconName: String

    public init(shellColor: IPodShellColor?, iconURL: URL?, iconName: String) {
        self.shellColor = shellColor
        self.iconURL = iconURL
        self.iconName = iconName
    }
}

/// 基于苹果官方序列号后 3/4 位、`libgpod` 型号颜色与 macOS 系统自带 `AMPDevices.framework` 512×512 `.icns` 图标的解析器
public enum IPodAppearanceResolver {
    private static let systemIconDirs: [String] = [
        "/System/Library/PrivateFrameworks/AMPDevices.framework/Versions/A/Resources",
        "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources"
    ]

    private struct SerialMatch {
        let color: IPodShellColor
        let iconPrefixOverride: String?
        let variantSuffix: String?

        init(_ color: IPodShellColor, prefix: String? = nil, variant: String? = nil) {
            self.color = color
            self.iconPrefixOverride = prefix
            self.variantSuffix = variant
        }
    }

    /// 苹果官方 4 位序列号后缀（2010–2019 年 12 位序列号机型）
    private static let fourCharSerialMap: [String: SerialMatch] = {
        var map: [String: SerialMatch] = [:]
        func add(_ codes: [String], _ color: IPodShellColor, prefix: String? = nil, variant: String? = nil) {
            for c in codes { map[c] = SerialMatch(color, prefix: prefix, variant: variant) }
        }

        // iPod nano 6G (iPod17)
        add(["DCMN", "DCMP"], .silver, prefix: "iPod17")
        add(["DDVX", "DDW4"], .darkGray, prefix: "iPod17")
        add(["DDVY", "DDW5"], .blue, prefix: "iPod17")
        add(["DDW0", "DDW6"], .green, prefix: "iPod17")
        add(["DDW1", "DDW7"], .orange, prefix: "iPod17")
        add(["DDW2", "DDW8"], .pink, prefix: "iPod17")
        add(["DDW3", "DDW9"], .red, prefix: "iPod17")

        // iPod shuffle 4G 2010 (iPod133)
        add(["DCMJ"], .silver, prefix: "iPod133")
        add(["DCMK"], .pink, prefix: "iPod133")
        add(["DFDM"], .orange, prefix: "iPod133")
        add(["DFDN"], .green, prefix: "iPod133")
        add(["DFDP"], .blue, prefix: "iPod133")

        // iPod shuffle 4G 2012 (iPod133B)
        add(["F4RT"], .pink, prefix: "iPod133B", variant: "B")
        add(["F4RV"], .yellow, prefix: "iPod133B", variant: "B")
        add(["F4RW"], .blue, prefix: "iPod133B", variant: "B")
        add(["F4RY"], .green, prefix: "iPod133B", variant: "B")
        add(["F4T0"], .purple, prefix: "iPod133B", variant: "B")
        add(["F4T1"], .silver, prefix: "iPod133B", variant: "B")
        add(["F4VF"], .darkGray, prefix: "iPod133B", variant: "B")
        add(["F4VG"], .red, prefix: "iPod133B", variant: "B")
        add(["FJDH"], .spaceGray, prefix: "iPod133B", variant: "B")

        // iPod shuffle 4G 2015 (iPod133D)
        add(["GK67"], .pink, prefix: "iPod133D", variant: "D")
        add(["GK68"], .gold, prefix: "iPod133D", variant: "D")
        add(["GK69"], .silver, prefix: "iPod133D", variant: "D")
        add(["GK6C"], .blue, prefix: "iPod133D", variant: "D")
        add(["GK6D"], .spaceGray, prefix: "iPod133D", variant: "D")
        add(["GK6F"], .red, prefix: "iPod133D", variant: "D")

        // iPod nano 7G 2012 (iPod18)
        add(["F0GD", "F0GM"], .pink, prefix: "iPod18")
        add(["F0GF", "F0GN"], .yellow, prefix: "iPod18")
        add(["F0GG", "F0GP"], .blue, prefix: "iPod18")
        add(["F0GH", "F0GQ"], .green, prefix: "iPod18")
        add(["F0GJ", "F0GR"], .purple, prefix: "iPod18")
        add(["F0GK", "F0GT"], .silver, prefix: "iPod18")
        add(["F0GL", "F0GV"], .darkGray, prefix: "iPod18")
        add(["F4LN", "F4LP"], .red, prefix: "iPod18")
        add(["FJQ1"], .spaceGray, prefix: "iPod18")

        // iPod nano 7G 2015 (iPod18A)
        add(["GK60"], .pink, prefix: "iPod18A", variant: "A")
        add(["GK61"], .gold, prefix: "iPod18A", variant: "A")
        add(["GK62"], .blue, prefix: "iPod18A", variant: "A")
        add(["GK63"], .silver, prefix: "iPod18A", variant: "A")
        add(["GK64"], .spaceGray, prefix: "iPod18A", variant: "A")
        add(["GK65"], .red, prefix: "iPod18A", variant: "A")

        // iPod touch 4G White / Black
        add(["DNQW", "DNQY", "DNR0", "DDP8", "DDPC", "DPNG", "DKPH", "DKPJ", "DKPK", "DMFW", "DMFY", "DMG0", "F0MF", "DPMW"], .white)
        add(["DCP7", "DCP9", "DCPC", "DT75", "DT77", "DT78", "DDP7", "DDP9", "DFHW", "DFHY", "DFJ0", "DMFR", "DMFV", "F0MD"], .black)

        return map
    }()

    /// 苹果官方 3 位序列号后缀（2004–2010 年 11 位序列号机型）
    private static let threeCharSerialMap: [String: SerialMatch] = {
        var map: [String: SerialMatch] = [:]
        func add(_ codes: [String], _ color: IPodShellColor, prefix: String? = nil, variant: String? = nil) {
            for c in codes { map[c] = SerialMatch(color, prefix: prefix, variant: variant) }
        }

        // iPod mini 1G (iPod3)
        add(["QKM", "QKR"], .gold, prefix: "iPod3")
        add(["QKL", "QKQ"], .blue, prefix: "iPod3")
        add(["QKK", "QKP"], .pink, prefix: "iPod3")
        add(["QKJ", "QKN"], .green, prefix: "iPod3")

        // iPod mini 2G (iPod3B)
        add(["S4E", "S4F", "S43", "S44"], .blue, prefix: "iPod3B", variant: "B")
        add(["S4G", "S4H", "S45", "S46"], .pink, prefix: "iPod3B", variant: "B")
        add(["S4J", "S4K", "S47", "S48"], .green, prefix: "iPod3B", variant: "B")

        // iPod 4G / Photo / 5G U2 & Black
        add(["S2X"], .blackRed, prefix: "iPod4")
        add(["TM2"], .blackRed, prefix: "iPod5")
        add(["V9V", "W9G", "WEM"], .blackRed, prefix: "iPod6")
        add(["TK2", "TK3", "TJT", "TJU", "UPR"], .black, prefix: "iPod7")
        add(["TXK", "TXM", "TXL", "TXN", "UK8", "V9M", "V9N", "V9R", "V9S", "WEE", "WEF", "WEJ", "WEK", "WUA", "WUC"], .black, prefix: "iPod6")

        // iPod nano 2G (iPod9)
        add(["V8T", "V8U", "VQ5", "VQ6"], .silver, prefix: "iPod9")
        add(["V8W", "V8X"], .blue, prefix: "iPod9")
        add(["VQH", "VQJ"], .green, prefix: "iPod9")
        add(["VQK", "VQL"], .pink, prefix: "iPod9")
        add(["VQT", "VQU"], .black, prefix: "iPod9")
        add(["WL2", "WL3", "X9A", "X9B"], .red, prefix: "iPod9")

        // iPod shuffle 2G (iPod130 / 130C / 130F)
        add(["VTE", "VTF", "YX6", "YXG", "1ZH"], .silver, prefix: "iPod130")
        add(["XQS", "XQU"], .pink, prefix: "iPod130")
        add(["XQV", "XQX"], .blue, prefix: "iPod130")
        add(["XQY", "XR0"], .green, prefix: "iPod130")
        add(["XR1", "XR3"], .orange, prefix: "iPod130")
        add(["YX7", "YXH", "1ZK"], .blue, prefix: "iPod130C", variant: "C")
        add(["YX8", "YXJ", "1ZM"], .green, prefix: "iPod130C", variant: "C")
        add(["YX9", "YXK", "1ZP"], .red, prefix: "iPod130C", variant: "C")
        add(["YXA", "YXL", "1ZR"], .purple, prefix: "iPod130C", variant: "C")
        add(["436", "3FK"], .pink, prefix: "iPod130F", variant: "F")
        add(["437", "3FL"], .blue, prefix: "iPod130F", variant: "F")
        add(["438", "3FM"], .green, prefix: "iPod130F", variant: "F")
        add(["439", "3W6"], .red, prefix: "iPod130F", variant: "F")
        add(["8CQ"], .gold, prefix: "iPod130F", variant: "F")

        // iPod classic 6G / 7G (iPod11 / 11B)
        add(["Y5N", "YMU", "2C5", "9ZS"], .silver, prefix: "iPod11")
        add(["YMV", "YMX"], .black, prefix: "iPod11")
        add(["2C7", "9ZU"], .black, prefix: "iPod11B", variant: "B")

        // iPod nano 3G (iPod12)
        add(["Y0P", "Y0R"], .silver, prefix: "iPod12")
        add(["YXR"], .blue, prefix: "iPod12")
        add(["YXT"], .green, prefix: "iPod12")
        add(["YXV"], .red, prefix: "iPod12")
        add(["YXX", "Y7H", "Y7K"], .black, prefix: "iPod12")
        add(["13F"], .pink, prefix: "iPod12")

        // iPod nano 4G (iPod15)
        add(["1P1", "2ME", "4M7", "5B7"], .silver, prefix: "iPod15")
        add(["37G", "3QS", "4RL", "5B8"], .blue, prefix: "iPod15")
        add(["37H", "3QT", "4RM", "5B9"], .pink, prefix: "iPod15")
        add(["37K", "3QU", "4RS", "5BA"], .purple, prefix: "iPod15")
        add(["37L", "3QW", "4RY", "5BB"], .orange, prefix: "iPod15")
        add(["37P", "3QX", "4S0", "5BC"], .green, prefix: "iPod15")
        add(["37Q", "3QY", "4S4", "5BD"], .yellow, prefix: "iPod15")
        add(["37S", "3QZ", "5BE"], .red, prefix: "iPod15")
        add(["3R0", "4S5", "5BF"], .black, prefix: "iPod15")

        // iPod shuffle 3G (iPod132 / 132B)
        add(["0NJ", "4NZ", "6FB", "6FP", "A1S"], .silver, prefix: "iPod132")
        add(["890", "891", "6FC", "6FQ", "A78"], .darkGray, prefix: "iPod132")
        add(["ALB", "A1U"], .green, prefix: "iPod132")
        add(["ALD", "A7B"], .blue, prefix: "iPod132")
        add(["ALG", "A7D"], .pink, prefix: "iPod132")
        add(["A1L"], .silver, prefix: "iPod132B", variant: "B")

        // iPod nano 5G (iPod16)
        add(["71V", "72Q"], .silver, prefix: "iPod16")
        add(["71Y", "72R"], .black, prefix: "iPod16")
        add(["721", "72S"], .purple, prefix: "iPod16")
        add(["726", "72X"], .blue, prefix: "iPod16")
        add(["72A", "734"], .green, prefix: "iPod16")
        add(["72D", "738"], .yellow, prefix: "iPod16")
        add(["72F", "739"], .orange, prefix: "iPod16")
        add(["72K", "73A"], .red, prefix: "iPod16")
        add(["72L", "73B"], .pink, prefix: "iPod16")

        return map
    }()

    /// 解析已连接实体 iPod 的精确机身颜色与 macOS 原生官方高清 `.icns` 图标路径
    public static func resolve(for connected: ConnectedIPodState) -> IPodResolvedAppearance {
        resolve(
            deviceID: connected.recognizedDevice.id,
            familyId: connected.familyId,
            usbProductId: connected.usbProductId,
            serialNumber: connected.serialNumber,
            rawModelColorName: connected.rawModelColorName,
            modelNumber: connected.modelNumber
        )
    }

    public static func resolve(
        deviceID: String,
        familyId: Int = -1,
        usbProductId: Int? = nil,
        serialNumber: String = "",
        rawModelColorName: String = "",
        modelNumber: String = ""
    ) -> IPodResolvedAppearance {
        let cleanSerial = serialNumber.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        var matchedColor: IPodShellColor? = nil
        var prefixOverride: String? = nil

        // 1. 优先按 4 位 / 3 位苹果官方序列号后缀精准查表
        if cleanSerial.count >= 4 {
            let last4 = String(cleanSerial.suffix(4))
            if let hit = fourCharSerialMap[last4] {
                matchedColor = hit.color
                prefixOverride = hit.iconPrefixOverride
            }
        }
        if matchedColor == nil && cleanSerial.count >= 3 {
            let last3 = String(cleanSerial.suffix(3))
            if let hit = threeCharSerialMap[last3] {
                matchedColor = hit.color
                prefixOverride = hit.iconPrefixOverride
            }
        }

        // 2. 兜底解析 libgpod 返回的 modelName（如 "Pink", "Black", "Silver", "U2"）
        if matchedColor == nil {
            matchedColor = parseColor(fromModelName: rawModelColorName)
        }

        // 3. 解析候选官方 `.icns` 名称列表并匹配系统真实存在的高清图标文件
        let candidates = candidateIconNames(
            deviceID: deviceID,
            familyId: familyId,
            usbProductId: usbProductId,
            prefixOverride: prefixOverride,
            color: matchedColor
        )

        for name in candidates {
            if let url = locateSystemIcon(named: name) {
                return IPodResolvedAppearance(shellColor: matchedColor, iconURL: url, iconName: name)
            }
        }

        return IPodResolvedAppearance(shellColor: matchedColor, iconURL: nil, iconName: candidates.first ?? "iPodGeneric")
    }

    private static func parseColor(fromModelName raw: String) -> IPodShellColor? {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty, lower != "invalid", lower != "unknown", lower != "ipod" else { return nil }

        if lower.contains("u2") || lower.contains("blackred") { return .blackRed }
        if lower.contains("space") && lower.contains("gray") { return .spaceGray }
        if lower.contains("dark") && lower.contains("gray") { return .darkGray }
        if lower.contains("graphite") || lower.contains("slate") { return .darkGray }
        if lower.contains("pink") { return .pink }
        if lower.contains("blue") { return .blue }
        if lower.contains("green") { return .green }
        if lower.contains("orange") { return .orange }
        if lower.contains("yellow") { return .yellow }
        if lower.contains("purple") { return .purple }
        if lower.contains("red") { return .red }
        if lower.contains("gold") { return .gold }
        if lower.contains("silver") { return .silver }
        if lower.contains("black") { return .black }
        if lower.contains("white") { return .white }
        return nil
    }

    private static func candidateIconNames(
        deviceID: String,
        familyId: Int,
        usbProductId: Int?,
        prefixOverride: String?,
        color: IPodShellColor?
    ) -> [String] {
        // iPod touch 系列在 CoreTypes.bundle 中命名规则独立
        if deviceID.hasPrefix("ipod-touch") {
            if color == .white {
                return ["com.apple.ipod-touch-4-white", "com.apple.ipod-touch"]
            }
            return ["com.apple.ipod-touch-4-black", "com.apple.ipod-touch"]
        }

        // 无分色的单图标经典机型
        switch deviceID {
        case "ipod-1g-scroll", "ipod-2g-touchwheel":
            return ["iPod1", "iPodGeneric"]
        case "ipod-3g-dock":
            return ["iPod2", "iPodGeneric"]
        case "ipod-shuffle-1g":
            return ["iPod128", "iPodGeneric"]
        default:
            break
        }

        let basePrefixes: [String] = {
            if let ov = prefixOverride {
                return [ov]
            }
            switch deviceID {
            case "ipod-mini-1g": return ["iPod3"]
            case "ipod-mini-2g": return ["iPod3B", "iPod3"]
            case "ipod-4g-clickwheel": return ["iPod4"]
            case "ipod-4g-photo": return ["iPod5"]
            case "ipod-5g-video": return ["iPod6"]
            case "ipod-classic-6g-7g": return ["iPod11", "iPod11B"]
            case "ipod-nano-1g": return ["iPod7"]
            case "ipod-nano-2g": return ["iPod9"]
            case "ipod-nano-3g": return ["iPod12"]
            case "ipod-nano-4g": return ["iPod15"]
            case "ipod-nano-5g": return ["iPod16"]
            case "ipod-nano-6g": return ["iPod17"]
            case "ipod-nano-7g": return ["iPod18A", "iPod18"]
            case "ipod-shuffle-2g": return ["iPod130", "iPod130C", "iPod130F"]
            case "ipod-shuffle-3g-4g":
                if usbProductId == 0x1302 || familyId == 132 {
                    return ["iPod132", "iPod132B"]
                }
                return ["iPod133D", "iPod133B", "iPod133"]
            default:
                if familyId > 0 { return ["iPod\(familyId)"] }
                return ["iPodGeneric"]
            }
        }()

        var candidates: [String] = []
        if let color {
            let suffix = color.iconFileColorSuffix
            for p in basePrefixes {
                candidates.append("\(p)-\(suffix)")
                // 深灰与黑色在部分机型中互为别名（例如 Shuffle 3G/4G 与 Nano 6G/7G）
                if color == .black {
                    candidates.append("\(p)-DarkGray")
                    candidates.append("\(p)-SpaceGray")
                } else if color == .darkGray || color == .spaceGray {
                    candidates.append("\(p)-Black")
                    candidates.append("\(p)-DarkGray")
                }
            }
        }

        // 各机型兜底默认代表色
        let fallbackColors = ["Silver", "White", "Black", "Blue", "Pink"]
        for p in basePrefixes {
            candidates.append(p)
            for fc in fallbackColors {
                candidates.append("\(p)-\(fc)")
            }
        }
        candidates.append("iPodGeneric")
        return candidates
    }

    private static func locateSystemIcon(named name: String) -> URL? {
        let fm = FileManager.default
        let filename = name.hasSuffix(".icns") ? name : "\(name).icns"
        for dir in systemIconDirs {
            let fullPath = (dir as NSString).appendingPathComponent(filename)
            if fm.fileExists(atPath: fullPath) {
                return URL(fileURLWithPath: fullPath)
            }
        }
        return nil
    }
}
