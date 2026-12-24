import SwiftUI

extension Color {
    static let scoreGold = Color(red: 1.0, green: 0.843, blue: 0.0)

    // MARK: - Hex Conversion

    /// "#RRGGBB" 形式の文字列から Color を生成
    init?(hex: String) {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if hexSanitized.hasPrefix("#") { hexSanitized.removeFirst() }
        guard hexSanitized.count == 6,
              let value = UInt64(hexSanitized, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }

    /// Color -> "#RRGGBB" 形式の文字列
    var hexString: String? {
        guard let components = UIColor(self).cgColor.components else { return nil }
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
        if components.count >= 3 {
            r = components[0]; g = components[1]; b = components[2]
        } else {
            // グレースケール
            r = components[0]; g = components[0]; b = components[0]
        }
        return String(format: "#%02X%02X%02X",
                       Int(round(r * 255)),
                       Int(round(g * 255)),
                       Int(round(b * 255)))
    }

    /// 背景色として使ったとき、黒文字の方が読みやすいか（白・黄色などの明るい色）
    var prefersDarkForeground: Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a) else { return false }
        let luminance = 0.299 * r + 0.587 * g + 0.114 * b
        return luminance > 0.7
    }

    static func scoreboardBackground(for theme: ScoreboardStyle.Theme) -> Color {
        switch theme {
        case .dark:
            return .black.opacity(0.7)
        case .light:
            return .white.opacity(0.8)
        case .broadcast:
            return Color(red: 0.1, green: 0.1, blue: 0.3).opacity(0.85)
        case .minimal:
            return .black.opacity(0.4)
        case .led, .stadium, .neon, .chalk:
            return Color(uiColor: ScoreboardDesignRenderer.panelBackground(theme))
        }
    }

    static func scoreboardText(for theme: ScoreboardStyle.Theme) -> Color {
        switch theme {
        case .dark, .broadcast, .minimal:
            return .white
        case .light:
            return .black
        case .led, .stadium, .neon, .chalk:
            return Color(uiColor: ScoreboardDesignRenderer.panelText(theme))
        }
    }

    static func scoreboardScore(for theme: ScoreboardStyle.Theme) -> Color {
        switch theme {
        case .dark, .broadcast:
            return .scoreGold
        case .light:
            return .blue
        case .minimal:
            return .white
        case .led, .stadium, .neon, .chalk:
            return Color(uiColor: ScoreboardDesignRenderer.defaultColor(theme, team: .home))
        }
    }

    /// タイマーセクションの文字色（メインとの反転）
    static func scoreboardTimerText(for theme: ScoreboardStyle.Theme) -> Color {
        switch theme {
        case .dark, .broadcast, .minimal:
            return .black
        case .light:
            return .white
        case .led, .stadium, .neon, .chalk:
            return Color(uiColor: ScoreboardDesignRenderer.defaultTimerColor(theme))
        }
    }

    /// チームカラーを選んでいないときにカラーピッカーに出す色
    static func scoreboardDefaultTeamColor(for theme: ScoreboardStyle.Theme, team: Team) -> Color {
        theme.isPaidDesign
            ? Color(uiColor: ScoreboardDesignRenderer.defaultColor(theme, team: team))
            : scoreboardText(for: theme)
    }
}

extension Match {
    /// 編集UI（ゴールボタン・記録位置など）で使うチーム色。チームカラー未設定なら従来の青/赤。
    func editorTeamColor(at videoTime: TimeInterval, for team: Team) -> Color {
        if let hex = effectiveTeamColorHex(at: videoTime, for: team),
           let color = Color(hex: hex) {
            return color
        }
        return team == .home ? .blue : .red
    }
}
