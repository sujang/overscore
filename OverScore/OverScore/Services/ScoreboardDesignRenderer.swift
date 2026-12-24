import CoreText
import UIKit

/// 別売りデザイン（LED・Stadium・Neon・Chalk）のスコアボードを描く。
///
/// プレビュー（ScoreboardDesignView）と書き出し（ScoreboardLayerBuilder）の両方が、ここで計算した配置と
/// ここで描いた画像をそのまま並べる。描画のコードが1か所なので、見た目を変えるときに両方を直す必要はない。
///
/// 配置は `unit`（= base を 100 とした単位）で計算し、使う側が base / unit を掛けて拡大・縮小する。
enum ScoreboardDesignRenderer {
    static let unit: CGFloat = 100
    /// 発光や影がはみ出す分の余白（unit 単位）。画像はこの分だけ外側まで描く
    static let bleed: CGFloat = 90

    // MARK: - 内容と配置

    /// 配置を決める内容。スコアや時刻のように試合中に変わるものは含めない
    struct Content: Hashable {
        var theme: ScoreboardStyle.Theme
        var homeName: String
        var awayName: String
        var periodLabels: [String] = []
        var showTimer = false
        var showPlusPrefix = false
        var timerOnRight = false
        var showScore = true
        var maxScoreDigits = 1
        var homeTimeoutCount = 0
        var awayTimeoutCount = 0
        var showSetCount = false
    }

    struct Layout {
        var size: CGSize = .zero
        /// セット数のバッジのために上に足した高さ
        var topExtra: CGFloat = 0
        var periodRect: CGRect?
        /// 時計の文字枠。0 番は「+」（使わないときは幅0）、以降は 分・分・コロン・秒・秒
        var timerSlots: [CGRect] = []
        var clockRect: CGRect?
        var homeNameRect: CGRect = .zero
        var awayNameRect: CGRect = .zero
        var homeScoreRect: CGRect = .zero
        var awayScoreRect: CGRect = .zero
        /// スコアを表示しないときの「vs」
        var versusRect: CGRect?
        var homeDotsX: CGFloat = 0
        var awayDotsX: CGFloat = 0
        /// ホームとアウェイの境目
        var splitX: CGFloat = 0

        var centerY: CGFloat { topExtra + (size.height - topExtra) / 2 }
        var bounds: CGRect { CGRect(origin: .zero, size: size) }
        /// セット数のバッジの上端と高さ。得点の数字や枠に重ならないよう、topExtra の範囲に収める
        static let setCountBadgeY: CGFloat = 16
        static let setCountBadgeHeight: CGFloat = 60
        /// セット数のバッジの幅。左右のバッジが重ならないようにする
        var setCountBadgeWidth: CGFloat { min(200, awayScoreRect.midX - homeScoreRect.midX - 10) }
    }

    /// 1つのデザインの寸法（unit 単位）
    private struct Spec {
        var edge: CGFloat = 0
        var clockPadding: CGFloat
        var nameOuter: CGFloat
        var nameInner: CGFloat
        /// スコアの外側（Stadium の中央の黒い帯の余白）
        var scorePadding: CGFloat = 0
        var scoreGap: CGFloat
        var periodSize: CGFloat
        var timerSize: CGFloat
        var nameSize: CGFloat
        var scoreSize: CGFloat
    }

    private static func spec(_ theme: ScoreboardStyle.Theme) -> Spec {
        switch theme {
        case .stadium:
            return Spec(clockPadding: 50, nameOuter: 60, nameInner: 83, scorePadding: 30, scoreGap: 0,
                        periodSize: 55, timerSize: 74, nameSize: 82, scoreSize: 142)
        case .neon:
            return Spec(edge: 55, clockPadding: 35, nameOuter: 70, nameInner: 70, scoreGap: 44,
                        periodSize: 55, timerSize: 68, nameSize: 72, scoreSize: 135)
        case .chalk:
            return Spec(clockPadding: 50, nameOuter: 75, nameInner: 80, scoreGap: 25,
                        periodSize: 62, timerSize: 74, nameSize: 80, scoreSize: 112)
        case .led, .dark, .light, .broadcast, .minimal:
            return Spec(clockPadding: 45, nameOuter: 70, nameInner: 90, scoreGap: 35,
                        periodSize: 62, timerSize: 80, nameSize: 78, scoreSize: 118)
        }
    }

    // タイムアウトの点は標準テーマと同じ寸法
    static let dotSize: CGFloat = 30
    static let dotSpacing: CGFloat = 10
    static let dotRows = 3

    static func layout(for content: Content) -> Layout {
        let theme = content.theme
        let s = spec(theme)
        var layout = Layout()
        layout.topExtra = content.showSetCount ? 70 : 0
        let height: CGFloat = 202.5
        let centerY = layout.topExtra + height / 2

        // 時計とピリオド
        let periodWidth = content.periodLabels
            .map { textWidth($0, font: font(theme, .period)) }.max() ?? 0
        let slotWidths: [CGFloat] = content.showTimer
            ? [content.showPlusPrefix ? slotWidth("+", theme) : 0,
               slotWidth("0", theme), slotWidth("0", theme), slotWidth(":", theme),
               slotWidth("0", theme), slotWidth("0", theme)]
            : []
        let timerWidth = slotWidths.reduce(0, +)
        let clockGap: CGFloat = periodWidth > 0 && timerWidth > 0 ? 35 : 0
        let hasClock = periodWidth > 0 || timerWidth > 0
        let clockWidth = hasClock ? periodWidth + clockGap + timerWidth + s.clockPadding * 2 : 0

        func placeClock(at x: CGFloat) {
            guard hasClock else { return }
            layout.clockRect = CGRect(x: x, y: layout.topExtra, width: clockWidth, height: height)
            var cursor = x + s.clockPadding
            if periodWidth > 0 {
                layout.periodRect = CGRect(x: cursor, y: centerY - 50, width: periodWidth, height: 100)
                cursor += periodWidth + clockGap
            }
            for width in slotWidths {
                layout.timerSlots.append(CGRect(x: cursor, y: centerY - 50, width: width, height: 100))
                cursor += width
            }
        }

        var x = s.edge
        if !content.timerOnRight {
            placeClock(at: x)
            x += clockWidth
        }

        let nameFont = font(theme, .name)
        let homeWidth = textWidth(content.homeName, font: nameFont)
        x += s.nameOuter
        layout.homeNameRect = CGRect(x: x, y: centerY - 60, width: homeWidth, height: 120)
        x += homeWidth + s.nameInner

        let homeDots = dotColumnWidth(content.homeTimeoutCount)
        if homeDots > 0 {
            layout.homeDotsX = x
            x += homeDots + 35
        }

        x += s.scorePadding
        if content.showScore {
            let size = scoreBoxSize(theme, digits: content.maxScoreDigits)
            layout.homeScoreRect = CGRect(x: x, y: centerY - size.height / 2, width: size.width, height: size.height)
            x += size.width + s.scoreGap / 2
            layout.splitX = x
            x += s.scoreGap / 2
            layout.awayScoreRect = CGRect(x: x, y: centerY - size.height / 2, width: size.width, height: size.height)
            x += size.width
        } else {
            let width = textWidth("vs", font: font(theme, .period)) + 40
            layout.versusRect = CGRect(x: x, y: centerY - 50, width: width, height: 100)
            layout.splitX = x + width / 2
            x += width
        }
        x += s.scorePadding

        let awayDots = dotColumnWidth(content.awayTimeoutCount)
        if awayDots > 0 {
            x += 35
            layout.awayDotsX = x
            x += awayDots
        }

        x += s.nameInner
        let awayWidth = textWidth(content.awayName, font: nameFont)
        layout.awayNameRect = CGRect(x: x, y: centerY - 60, width: awayWidth, height: 120)
        x += awayWidth + s.nameOuter

        if content.timerOnRight {
            placeClock(at: x)
            x += clockWidth
        }
        x += s.edge

        layout.size = CGSize(width: x, height: layout.topExtra + height)
        return layout
    }

    private static func dotColumnWidth(_ count: Int) -> CGFloat {
        guard count > 0 else { return 0 }
        let columns = CGFloat((count + dotRows - 1) / dotRows)
        return columns * dotSize + (columns - 1) * dotSpacing
    }

    private static func scoreBoxSize(_ theme: ScoreboardStyle.Theme, digits: Int) -> CGSize {
        let sample = String(repeating: "0", count: max(1, digits))
        switch theme {
        case .stadium:
            return CGSize(width: max(150, textWidth(sample, font: font(theme, .score)) + 30), height: 160)
        case .neon:
            return CGSize(width: max(110, textWidth(sample, font: font(theme, .score)) + 10), height: 150)
        case .chalk:
            return CGSize(width: 162 + CGFloat(max(0, digits - 2)) * 55, height: 162)
        case .led, .dark, .light, .broadcast, .minimal:
            let pitch = spec(theme).scoreSize / 7
            return CGSize(width: CGFloat(digits * 6 - 1) * pitch + 50, height: spec(theme).scoreSize + 42)
        }
    }

    private static func slotWidth(_ character: String, _ theme: ScoreboardStyle.Theme) -> CGFloat {
        if theme == .led {
            let pitch = spec(theme).timerSize / 7
            return character == ":" ? pitch * 2 : pitch * 6
        }
        return textWidth(character, font: font(theme, .timer))
    }

    // MARK: - 色

    static func defaultColor(_ theme: ScoreboardStyle.Theme, team: Team) -> UIColor {
        switch theme {
        case .stadium: return team == .home ? rgb(0x0B4FD8) : rgb(0xD3202F)
        case .neon: return team == .home ? rgb(0x22E0FF) : rgb(0xFF4FA3)
        case .chalk: return team == .home ? rgb(0x8FC4FF) : rgb(0xFF9D94)
        case .led, .dark, .light, .broadcast, .minimal: return team == .home ? rgb(0x3F8CFF) : rgb(0xFF4A3D)
        }
    }

    /// 暗い地に線や光として使う色は、濃い色のままだと見えないので明るくする
    private static func toned(_ color: UIColor, _ theme: ScoreboardStyle.Theme) -> UIColor {
        let target: CGFloat
        switch theme {
        case .neon: target = 0.45
        case .chalk: target = 0.62
        case .led: target = 0.38
        case .stadium, .dark, .light, .broadcast, .minimal: return color
        }
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return color }
        let luminance = 0.299 * r + 0.587 * g + 0.114 * b
        guard luminance < target else { return color }
        let mix = (target - luminance) / (1 - luminance)
        return UIColor(red: r + (1 - r) * mix, green: g + (1 - g) * mix, blue: b + (1 - b) * mix, alpha: 1)
    }

    /// Stadium のチームカラーの面に載せる文字色
    private static func foreground(on color: UIColor) -> UIColor {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return .white }
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.62 ? rgb(0x0D1117) : .white
    }

    /// 時計の文字色（ユーザーがセグメントごとの色を選んでいないとき）
    static func defaultTimerColor(_ theme: ScoreboardStyle.Theme) -> UIColor {
        switch theme {
        case .stadium: return rgb(0x0D1117)
        case .neon: return .white
        case .chalk: return chalkInk
        case .led, .dark, .light, .broadcast, .minimal: return ledGreen
        }
    }

    /// 試合情報・PK・ペナルティタイマーの小さなパネルの色
    static func panelBackground(_ theme: ScoreboardStyle.Theme) -> UIColor {
        switch theme {
        case .stadium: return rgb(0x0D1117).withAlphaComponent(0.92)
        case .neon: return neonGround
        case .chalk: return chalkBoard
        case .led, .dark, .light, .broadcast, .minimal: return ledGround
        }
    }

    static func panelText(_ theme: ScoreboardStyle.Theme) -> UIColor {
        switch theme {
        case .stadium, .neon: return .white
        case .chalk: return chalkInk
        case .led, .dark, .light, .broadcast, .minimal: return ledText
        }
    }

    /// パネルの枠線。太さは base に対する比率
    static func panelBorder(_ theme: ScoreboardStyle.Theme) -> (color: UIColor, width: CGFloat)? {
        switch theme {
        case .led: return (ledFrame, 0.05)
        case .neon: return (defaultColor(.neon, team: .home), 0.05)
        case .chalk: return (chalkFrame, 0.08)
        case .stadium, .dark, .light, .broadcast, .minimal: return nil
        }
    }

    private static let ledGround = rgb(0x12100F)
    private static let ledFrame = rgb(0x4A4441)
    private static let ledText = rgb(0xFFF3DC)
    private static let ledGreen = rgb(0x8EF07A)
    private static let ledAmber = rgb(0xFFB21A)
    private static let neonGround = rgb(0x090812).withAlphaComponent(0.88)
    private static let chalkBoard = rgb(0x2C4A3E)
    private static let chalkFrame = rgb(0xB07D4B)
    private static let chalkInk = rgb(0xF6F3E8)

    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }

    // MARK: - フォント

    private enum Role { case period, timer, name, score }

    private static func font(_ theme: ScoreboardStyle.Theme, _ role: Role) -> UIFont {
        let s = spec(theme)
        let size: CGFloat
        switch role {
        case .period: size = s.periodSize
        case .timer: size = s.timerSize
        case .name: size = s.nameSize
        case .score: size = s.scoreSize
        }
        if theme == .stadium, role == .timer || role == .score {
            return .monospacedDigitSystemFont(ofSize: size, weight: .black)
        }
        return panelFont(theme, size: size)
    }

    /// デザインの書体。同梱フォントにない文字（ハングルなど）はシステムの書体で補われる
    static func panelFont(_ theme: ScoreboardStyle.Theme, size: CGFloat) -> UIFont {
        switch theme {
        case .led: return UIFont(name: "DotGothic16-Regular", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .medium)
        case .neon: return UIFont(name: "RoundedMplus1c-Bold", size: size) ?? .systemFont(ofSize: size, weight: .bold)
        case .chalk: return UIFont(name: "YuseiMagic-Regular", size: size) ?? .systemFont(ofSize: size, weight: .medium)
        case .stadium: return .systemFont(ofSize: size, weight: .black)
        case .dark, .light, .broadcast, .minimal: return .systemFont(ofSize: size, weight: .semibold)
        }
    }

    // MARK: - 画像

    // NSCache はスレッドセーフ
    nonisolated(unsafe) private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    /// 画像の解像度を段階に丸める。ピンチで大きさを変えている間に、毎回描き直さないようにするため
    static func pixelScale(forBasePixels basePixels: CGFloat) -> CGFloat {
        let steps: [CGFloat] = [36, 60, 100, 160, 260]
        return (steps.first { $0 >= basePixels } ?? 400) / unit
    }

    /// スコア・時計の数字とピリオド以外の、動かない部分すべて。`Layout.bounds` を bleed だけ広げた範囲の画像
    static func boardImage(_ content: Content, layout: Layout, home: UIColor, away: UIColor, scale: CGFloat) -> UIImage {
        image(
            key: "board|\(content)|\(key(home))|\(key(away))",
            rect: layout.bounds.insetBy(dx: -bleed, dy: -bleed),
            scale: scale
        ) { context, scale in
            drawBoard(content, layout: layout, home: home, away: away, in: context, scale: scale)
        }
    }

    /// 片方のチームのスコア。スコアの枠を bleed だけ広げた範囲の画像
    static func scoreImage(_ text: String, theme: ScoreboardStyle.Theme, size: CGSize, color: UIColor, scale: CGFloat) -> UIImage {
        let box = CGRect(origin: .zero, size: size)
        return image(
            key: "score|\(theme)|\(text)|\(size)|\(key(color))",
            rect: box.insetBy(dx: -bleed, dy: -bleed),
            scale: scale
        ) { context, scale in
            let center = CGPoint(x: box.midX, y: box.midY)
            switch theme {
            case .led:
                let height = spec(theme).scoreSize
                let pitch = height / 7
                // 消灯しているドットの位置に合わせて右詰めにする
                let x = box.maxX - 25 - (CGFloat(text.count * 6 - 1) * pitch)
                drawDots(text, at: CGPoint(x: x, y: box.midY - height / 2), height: height, color: ledAmber, lit: true, in: context, scale: scale)
            case .neon:
                drawGlowingText(text, font: font(theme, .score), center: center, glow: toned(color, theme), in: context, scale: scale)
            case .chalk:
                drawText(text, font: font(theme, .score), color: chalkInk, center: center, in: context)
            case .stadium, .dark, .light, .broadcast, .minimal:
                drawText(text, font: font(theme, .score), color: .white, center: center, in: context)
            }
        }
    }

    /// 時計の1文字。文字枠を bleed だけ広げた範囲の画像
    static func timerImage(_ character: String, theme: ScoreboardStyle.Theme, size: CGSize, color: UIColor, scale: CGFloat) -> UIImage {
        let box = CGRect(origin: .zero, size: size)
        return image(
            key: "timer|\(theme)|\(character)|\(size)|\(key(color))",
            rect: box.insetBy(dx: -bleed, dy: -bleed),
            scale: scale
        ) { context, scale in
            if theme == .led {
                let height = spec(theme).timerSize
                drawDots(character, at: CGPoint(x: 0, y: box.midY - height / 2), height: height, color: color, lit: true, in: context, scale: scale)
            } else {
                drawText(character, font: font(theme, .timer), color: color, center: CGPoint(x: box.midX, y: box.midY), in: context)
            }
        }
    }

    /// ピリオド（前半・後半など）。枠を bleed だけ広げた範囲の画像
    static func periodImage(_ label: String, theme: ScoreboardStyle.Theme, size: CGSize, scale: CGFloat) -> UIImage {
        let box = CGRect(origin: .zero, size: size)
        let color: UIColor
        switch theme {
        case .stadium: color = rgb(0x0D1117)
        case .neon: color = UIColor.white.withAlphaComponent(0.85)
        case .chalk: color = rgb(0xFFE48A)
        case .led, .dark, .light, .broadcast, .minimal: color = ledGreen
        }
        return image(
            key: "period|\(theme)|\(label)|\(size)",
            rect: box.insetBy(dx: -bleed, dy: -bleed),
            scale: scale
        ) { context, _ in
            drawText(label, font: font(theme, .period), color: color, center: CGPoint(x: box.midX, y: box.midY), in: context)
        }
    }

    private static func key(_ color: UIColor) -> String {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return "\(Int(r * 255)),\(Int(g * 255)),\(Int(b * 255)),\(Int(a * 255))"
    }

    private static func image(
        key: String,
        rect: CGRect,
        scale: CGFloat,
        draw: (_ context: CGContext, _ scale: CGFloat) -> Void
    ) -> UIImage {
        let cacheKey = "\(key)|\(scale)" as NSString
        if let cached = cache.object(forKey: cacheKey) { return cached }

        let format = UIGraphicsImageRendererFormat()
        // 影のぼかしは座標変換の影響を受けないので、1ポイント = 1ピクセルで描いて倍率を自分で掛ける
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        let size = CGSize(width: ceil(rect.width * scale), height: ceil(rect.height * scale))
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.scaleBy(x: size.width / rect.width, y: size.height / rect.height)
            context.translateBy(x: -rect.minX, y: -rect.minY)
            draw(context, scale)
        }
        cache.setObject(image, forKey: cacheKey, cost: Int(size.width * size.height) * 4)
        return image
    }

    // MARK: - ボードの描画

    private static func drawBoard(
        _ content: Content,
        layout: Layout,
        home: UIColor,
        away: UIColor,
        in context: CGContext,
        scale: CGFloat
    ) {
        switch content.theme {
        case .stadium:
            drawStadium(content, layout: layout, home: home, away: away, in: context, scale: scale)
        case .neon:
            drawNeon(content, layout: layout, home: toned(home, .neon), away: toned(away, .neon), in: context, scale: scale)
        case .chalk:
            drawChalk(content, layout: layout, home: toned(home, .chalk), away: toned(away, .chalk), in: context, scale: scale)
        case .led, .dark, .light, .broadcast, .minimal:
            drawLED(content, layout: layout, home: toned(home, .led), away: toned(away, .led), in: context, scale: scale)
        }
    }

    private static func drawLED(_ content: Content, layout: Layout, home: UIColor, away: UIColor, in context: CGContext, scale: CGFloat) {
        let body = layout.bounds
        fill(UIBezierPath(roundedRect: body, cornerRadius: 18), ledFrame, in: context)
        fill(UIBezierPath(roundedRect: body.insetBy(dx: 9, dy: 9), cornerRadius: 10), .black, in: context)
        fill(UIBezierPath(roundedRect: body.insetBy(dx: 13, dy: 13), cornerRadius: 7), ledGround, in: context)

        if let clock = layout.clockRect {
            let x = content.timerOnRight ? clock.minX : clock.maxX
            context.setFillColor(ledFrame.cgColor)
            context.fill(CGRect(x: x - 3, y: 9, width: 6, height: body.height - 18))
        }
        // 時計の消灯ドット（「+」は使うときだけ点灯させる）
        let unlit = rgb(0x1C241A)
        let timerHeight = spec(.led).timerSize
        for (index, slot) in layout.timerSlots.enumerated() where index > 0 {
            drawDots(index == 3 ? ":" : "8", at: CGPoint(x: slot.minX, y: slot.midY - timerHeight / 2),
                     height: timerHeight, color: unlit, lit: false, in: context, scale: scale)
        }

        for (name, rect, color) in [(content.homeName, layout.homeNameRect, home), (content.awayName, layout.awayNameRect, away)] {
            drawText(name, font: font(.led, .name), color: ledText, center: CGPoint(x: rect.midX, y: rect.midY - 16), in: context)
            // チームカラーのドットの列。幅に合わせて間隔を割り付ける
            let count = max(1, Int((rect.width / 20).rounded()))
            let pitch = rect.width / CGFloat(count)
            context.setFillColor(color.cgColor)
            for i in 0..<count {
                context.fillEllipse(in: CGRect(x: rect.minX + (CGFloat(i) + 0.5) * pitch - 8, y: rect.midY + 43, width: 16, height: 16))
            }
        }

        if content.showScore {
            let height = spec(.led).scoreSize
            for box in [layout.homeScoreRect, layout.awayScoreRect] {
                fill(UIBezierPath(roundedRect: box, cornerRadius: 12), rgb(0x3B3431), in: context)
                fill(UIBezierPath(roundedRect: box.insetBy(dx: 5, dy: 5), cornerRadius: 8), rgb(0x050404), in: context)
                drawDots(String(repeating: "8", count: max(1, content.maxScoreDigits)),
                         at: CGPoint(x: box.minX + 25, y: box.midY - height / 2),
                         height: height, color: rgb(0x2A2320), lit: false, in: context, scale: scale)
            }
        }
        drawVersus(content, layout: layout, color: ledText, in: context)
    }

    private static func drawStadium(_ content: Content, layout: Layout, home: UIColor, away: UIColor, in context: CGContext, scale: CGFloat) {
        let body = layout.bounds
        let ink = rgb(0x0D1117)
        let shape = UIBezierPath(roundedRect: body, cornerRadius: 10)

        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 8 * scale), blur: 35 * scale, color: UIColor.black.withAlphaComponent(0.35).cgColor)
        fill(shape, ink, in: context)
        context.restoreGState()

        context.saveGState()
        context.addPath(shape.cgPath)
        context.clip()

        let teamsMinX = content.timerOnRight ? 0 : (layout.clockRect?.maxX ?? 0)
        let teamsMaxX = content.timerOnRight ? (layout.clockRect?.minX ?? body.maxX) : body.maxX
        context.setFillColor(home.cgColor)
        context.fill(CGRect(x: teamsMinX, y: 0, width: layout.splitX - teamsMinX, height: body.height))
        context.setFillColor(away.cgColor)
        context.fill(CGRect(x: layout.splitX, y: 0, width: teamsMaxX - layout.splitX, height: body.height))
        if let clock = layout.clockRect {
            context.setFillColor(UIColor.white.cgColor)
            context.fill(CGRect(x: clock.minX, y: 0, width: clock.width, height: body.height))
        }

        // 中央の黒い平行四辺形
        let inner = layout.versusRect ?? layout.homeScoreRect.union(layout.awayScoreRect)
        let slant: CGFloat = 42
        let minX = inner.minX - 30, maxX = inner.maxX + 30
        let middle = UIBezierPath()
        middle.move(to: CGPoint(x: minX + slant / 2, y: 0))
        middle.addLine(to: CGPoint(x: maxX + slant / 2, y: 0))
        middle.addLine(to: CGPoint(x: maxX - slant / 2, y: body.height))
        middle.addLine(to: CGPoint(x: minX - slant / 2, y: body.height))
        middle.close()
        fill(middle, ink, in: context)

        if content.showScore {
            context.setStrokeColor(UIColor.white.withAlphaComponent(0.35).cgColor)
            context.setLineWidth(6)
            context.move(to: CGPoint(x: layout.splitX + 13, y: layout.centerY - 60))
            context.addLine(to: CGPoint(x: layout.splitX - 13, y: layout.centerY + 60))
            context.strokePath()
        }
        context.restoreGState()

        for (name, rect, color) in [(content.homeName, layout.homeNameRect, home), (content.awayName, layout.awayNameRect, away)] {
            drawText(name, font: font(.stadium, .name), color: foreground(on: color), center: CGPoint(x: rect.midX, y: rect.midY), in: context)
        }
        drawVersus(content, layout: layout, color: .white, in: context)
    }

    private static func drawNeon(_ content: Content, layout: Layout, home: UIColor, away: UIColor, in context: CGContext, scale: CGFloat) {
        let body = layout.bounds
        let radius = min(body.height / 2, 101)
        fill(UIBezierPath(roundedRect: body, cornerRadius: radius), neonGround, in: context)

        // 枠はホーム側とアウェイ側で色を分ける
        let outer = body.insetBy(dx: -bleed, dy: -bleed)
        let halves = [
            (home, CGRect(x: outer.minX, y: outer.minY, width: layout.splitX - outer.minX, height: outer.height)),
            (away, CGRect(x: layout.splitX, y: outer.minY, width: outer.maxX - layout.splitX, height: outer.height)),
        ]
        let border = UIBezierPath(roundedRect: body.insetBy(dx: 4.5, dy: 4.5), cornerRadius: radius - 4.5)
        for (color, half) in halves {
            context.saveGState()
            context.clip(to: half)
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(9)
            for blur in [60, 25] as [CGFloat] {
                context.setShadow(offset: .zero, blur: blur * scale, color: color.cgColor)
                context.addPath(border.cgPath)
                context.strokePath()
            }
            context.restoreGState()
        }

        for (name, rect, color) in [(content.homeName, layout.homeNameRect, home), (content.awayName, layout.awayNameRect, away)] {
            drawGlowingText(name, font: font(.neon, .name), center: CGPoint(x: rect.midX, y: rect.midY), glow: color, in: context, scale: scale)
        }
        drawVersus(content, layout: layout, color: .white, in: context)
    }

    private static func drawChalk(_ content: Content, layout: Layout, home: UIColor, away: UIColor, in context: CGContext, scale: CGFloat) {
        let body = layout.bounds
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 6 * scale), blur: 25 * scale, color: UIColor.black.withAlphaComponent(0.35).cgColor)
        fill(UIBezierPath(roundedRect: body, cornerRadius: 24), chalkFrame, in: context)
        context.restoreGState()

        let board = UIBezierPath(roundedRect: body.insetBy(dx: 14, dy: 14), cornerRadius: 12)
        fill(board, chalkBoard, in: context)

        // 黒板消しで拭いたあとの、うっすら白い跡
        context.saveGState()
        context.addPath(board.cgPath)
        context.clip()
        for (x, y, width, alpha) in [(0.3, 0.4, 0.4, 0.09), (0.78, 0.65, 0.3, 0.07)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            drawSmudge(center: CGPoint(x: body.width * x, y: body.height * y),
                       radii: CGSize(width: body.width * width, height: body.height * 0.65), alpha: alpha, in: context)
        }
        context.restoreGState()

        if let clock = layout.clockRect {
            let x = content.timerOnRight ? clock.minX : clock.maxX
            fill(UIBezierPath(roundedRect: CGRect(x: x - 2.5, y: layout.centerY - 58, width: 5, height: 116), cornerRadius: 2.5),
                 chalkInk.withAlphaComponent(0.45), in: context)
        }

        context.setLineCap(.round)
        context.setLineJoin(.round)
        for (name, rect, color, seed) in [(content.homeName, layout.homeNameRect, home, 3), (content.awayName, layout.awayNameRect, away, 4)] as [(String, CGRect, UIColor, UInt64)] {
            drawText(name, font: font(.chalk, .name), color: chalkInk, center: CGPoint(x: rect.midX, y: rect.midY - 13), in: context)
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(15)
            context.addPath(wobblyLine(from: CGPoint(x: rect.minX, y: rect.midY + 48), width: rect.width, seed: seed))
            context.strokePath()
        }
        if content.showScore {
            for (box, color, seed) in [(layout.homeScoreRect, home, 5), (layout.awayScoreRect, away, 8)] as [(CGRect, UIColor, UInt64)] {
                context.setStrokeColor(color.cgColor)
                context.setLineWidth(10)
                context.addPath(wobblyCircle(in: box, seed: seed))
                context.strokePath()
            }
        }
        drawVersus(content, layout: layout, color: chalkInk, in: context)
    }

    private static func drawVersus(_ content: Content, layout: Layout, color: UIColor, in context: CGContext) {
        guard let rect = layout.versusRect else { return }
        drawText("vs", font: font(content.theme, .period), color: color.withAlphaComponent(0.7),
                 center: CGPoint(x: rect.midX, y: rect.midY), in: context)
    }

    // MARK: - 描画の部品

    private static func fill(_ path: UIBezierPath, _ color: UIColor, in context: CGContext) {
        context.setFillColor(color.cgColor)
        context.addPath(path.cgPath)
        context.fillPath()
    }

    private static func makeLine(_ text: String, font: UIFont, color: UIColor) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    private static func textWidth(_ text: String, font: UIFont) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(makeLine(text, font: font, color: .white), nil, nil, nil))
    }

    /// 大文字・数字の高さの中央が center に来るように描く。書体ごとの行の高さの違いに左右されない
    private static func drawText(_ text: String, font: UIFont, color: UIColor, center: CGPoint, in context: CGContext) {
        let line = makeLine(text, font: font, color: color)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        context.saveGState()
        // UIKit の座標系（下向きが正）では、そのままだと文字が上下逆になる
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: center.x - width / 2, y: center.y + font.capHeight / 2)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    private static func drawGlowingText(_ text: String, font: UIFont, center: CGPoint, glow: UIColor, in context: CGContext, scale: CGFloat) {
        context.saveGState()
        for blur in [70, 30, 10] as [CGFloat] {
            context.setShadow(offset: .zero, blur: blur * scale, color: glow.cgColor)
            drawText(text, font: font, color: .white, center: center, in: context)
        }
        context.restoreGState()
    }

    private static func drawSmudge(center: CGPoint, radii: CGSize, alpha: CGFloat, in context: CGContext) {
        let colors = [UIColor.white.withAlphaComponent(alpha).cgColor, UIColor.white.withAlphaComponent(0).cgColor] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) else { return }
        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: radii.width, y: radii.height)
        context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
        context.restoreGState()
    }

    // MARK: LED のドット文字（5×7）

    private static let dotPatterns: [Character: [String]] = [
        "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
        "3": ["01110", "10001", "00001", "00110", "00001", "10001", "01110"],
        "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
        "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
        "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
        "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
        "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
        "+": ["00000", "00100", "00100", "11111", "00100", "00100", "00000"],
        ":": ["0", "0", "1", "0", "1", "0", "0"],
    ]

    /// - Parameter lit: true なら点灯しているドットだけを光らせて描く。false なら枠内の全ドットを消灯色で描く
    private static func drawDots(_ text: String, at origin: CGPoint, height: CGFloat, color: UIColor, lit: Bool, in context: CGContext, scale: CGFloat) {
        let pitch = height / 7
        let diameter = pitch * 0.82
        let path = CGMutablePath()
        var x = origin.x
        for character in text {
            guard let rows = dotPatterns[character], let columns = rows.first?.count else { continue }
            for (row, bits) in rows.enumerated() {
                for (column, bit) in bits.enumerated() where !lit || bit == "1" {
                    path.addEllipse(in: CGRect(
                        x: x + CGFloat(column) * pitch + (pitch - diameter) / 2,
                        y: origin.y + CGFloat(row) * pitch + (pitch - diameter) / 2,
                        width: diameter,
                        height: diameter
                    ))
                }
            }
            x += CGFloat(columns + 1) * pitch
        }
        context.saveGState()
        if lit {
            context.setShadow(offset: .zero, blur: pitch * 1.6 * scale, color: color.withAlphaComponent(0.8).cgColor)
        }
        context.setFillColor(color.cgColor)
        context.addPath(path)
        context.fillPath()
        context.restoreGState()
    }

    // MARK: チョークの線

    /// 毎回同じ形になる乱数（プレビューと書き出しで線の形を変えないため）
    private struct SeededRandom {
        var state: UInt64
        /// -1...1
        mutating func next() -> CGFloat {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((state >> 33) % 20001) / 10000 - 1
        }
    }

    private static func smoothPath(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard points.count > 2, let first = points.first, let last = points.last else { return path }
        path.move(to: first)
        for i in 1..<(points.count - 1) {
            let mid = CGPoint(x: (points[i].x + points[i + 1].x) / 2, y: (points[i].y + points[i + 1].y) / 2)
            path.addQuadCurve(to: mid, control: points[i])
        }
        path.addLine(to: last)
        return path
    }

    private static func wobblyLine(from start: CGPoint, width: CGFloat, seed: UInt64) -> CGPath {
        var random = SeededRandom(state: seed)
        return smoothPath((0...10).map { i in
            CGPoint(x: start.x + width * CGFloat(i) / 10, y: start.y + random.next() * 3.5)
        })
    }

    private static func wobblyCircle(in rect: CGRect, seed: UInt64) -> CGPath {
        var random = SeededRandom(state: seed)
        // 書き始めと書き終わりが少し重なるよう、1周より少し多く回す
        return smoothPath((0...26).map { i in
            let angle = -1.9 + CGFloat(i) / 24 * 2 * .pi
            let radius = 0.44 + random.next() * 0.018 + CGFloat(i) * 0.0012
            return CGPoint(x: rect.midX + cos(angle) * rect.width * radius, y: rect.midY + sin(angle) * rect.height * radius)
        })
    }
}
