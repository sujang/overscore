import SwiftUI

/// 別売りデザインのスコアボードのプレビュー。
/// ScoreboardDesignRenderer が描いた画像を、書き出し（ScoreboardLayerBuilder）と同じ配置で並べる。
struct ScoreboardDesignView: View {
    typealias Renderer = ScoreboardDesignRenderer

    let content: Renderer.Content
    /// チームカラー（nil ならデザインの既定の色）
    var homeColor: UIColor?
    var awayColor: UIColor?
    var homeScore = 0
    var awayScore = 0
    /// 表示中の時刻（"12:34"）。nil なら時計の数字を出さない（PK 中など）
    var timerText: String?
    var timerShowsPlus = false
    var timerColor: UIColor?
    var periodLabel: String?
    var homeTimeouts: [TimeoutEvent] = []
    var awayTimeouts: [TimeoutEvent] = []
    var currentVideoTime: TimeInterval = 0
    var homeSetCount = 0
    var awaySetCount = 0
    var homeFlash = false
    var awayFlash = false
    /// スコアボードの基準の大きさ（ポイント）
    let base: CGFloat
    /// この View の外側で掛かる拡大率。画像の解像度を決めるのに使う
    var outerScale: CGFloat = 1

    @Environment(\.displayScale) private var displayScale

    private var k: CGFloat { base / Renderer.unit }

    var body: some View {
        let layout = Renderer.layout(for: content)
        let scale = Renderer.pixelScale(forBasePixels: base * outerScale * displayScale)
        let theme = content.theme
        let home = homeColor ?? Renderer.defaultColor(theme, team: .home)
        let away = awayColor ?? Renderer.defaultColor(theme, team: .away)

        ZStack(alignment: .topLeading) {
            placed(Renderer.boardImage(content, layout: layout, home: home, away: away, scale: scale), at: layout.bounds)

            if let rect = layout.periodRect, let periodLabel, !periodLabel.isEmpty {
                placed(Renderer.periodImage(periodLabel, theme: theme, size: rect.size, scale: scale), at: rect)
            }

            ForEach(timerCharacters(slots: layout.timerSlots), id: \.slot) { item in
                placed(
                    Renderer.timerImage(
                        item.character,
                        theme: theme,
                        size: item.rect.size,
                        color: timerColor ?? Renderer.defaultTimerColor(theme),
                        scale: scale
                    ),
                    at: item.rect
                )
            }

            timeoutDots(homeTimeouts, x: layout.homeDotsX, centerY: layout.centerY, reversed: true)
            timeoutDots(awayTimeouts, x: layout.awayDotsX, centerY: layout.centerY, reversed: false)

            if content.showScore {
                score(homeScore, rect: layout.homeScoreRect, color: home, flashing: homeFlash, scale: scale)
                score(awayScore, rect: layout.awayScoreRect, color: away, flashing: awayFlash, scale: scale)
                if content.showSetCount {
                    setCountBadge(homeSetCount, scoreRect: layout.homeScoreRect, width: layout.setCountBadgeWidth)
                    setCountBadge(awaySetCount, scoreRect: layout.awayScoreRect, width: layout.setCountBadgeWidth)
                }
            }
        }
        .frame(width: layout.size.width * k, height: layout.size.height * k, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityText))
    }

    private var accessibilityText: String {
        content.showScore
            ? "\(content.homeName) \(homeScore) - \(awayScore) \(content.awayName)"
            : "\(content.homeName) vs \(content.awayName)"
    }

    /// 画像は余白（bleed）つきで描かれているので、その分だけ広げた位置に置く
    private func placed(_ image: UIImage, at rect: CGRect) -> some View {
        let outer = rect.insetBy(dx: -Renderer.bleed, dy: -Renderer.bleed)
        return Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .frame(width: outer.width * k, height: outer.height * k)
            .offset(x: outer.minX * k, y: outer.minY * k)
    }

    private func score(_ value: Int, rect: CGRect, color: UIColor, flashing: Bool, scale: CGFloat) -> some View {
        let outer = rect.insetBy(dx: -Renderer.bleed, dy: -Renderer.bleed)
        return Image(uiImage: Renderer.scoreImage("\(value)", theme: content.theme, size: rect.size, color: color, scale: scale))
            .resizable()
            .interpolation(.high)
            .frame(width: outer.width * k, height: outer.height * k)
            .scaleEffect(flashing ? 1.2 : 1.0)
            .animation(.bouncy(duration: 0.4, extraBounce: 0.3), value: flashing)
            .offset(x: outer.minX * k, y: outer.minY * k)
    }

    private struct TimerCharacter {
        let slot: Int
        let character: String
        let rect: CGRect
    }

    private func timerCharacters(slots: [CGRect]) -> [TimerCharacter] {
        guard let timerText, slots.count == 6 else { return [] }
        var items = zip(timerText.suffix(5), 1...5).map { character, slot in
            TimerCharacter(slot: slot, character: String(character), rect: slots[slot])
        }
        if timerShowsPlus, slots[0].width > 0 {
            items.append(TimerCharacter(slot: 0, character: "+", rect: slots[0]))
        }
        return items
    }

    /// 書き出しと同じく、発生前のタイムアウトの場所も空けておく
    @ViewBuilder
    private func timeoutDots(_ timeouts: [TimeoutEvent], x: CGFloat, centerY: CGFloat, reversed: Bool) -> some View {
        let sorted = timeouts.sorted { $0.timestamp < $1.timestamp }
        let rows = Renderer.dotRows
        let step = Renderer.dotSize + Renderer.dotSpacing
        let columns = (sorted.count + rows - 1) / rows
        let topY = centerY - (CGFloat(rows) * step - Renderer.dotSpacing) / 2

        ForEach(Array(sorted.enumerated()), id: \.offset) { index, timeout in
            if timeout.timestamp <= currentVideoTime {
                let column = reversed ? columns - 1 - index / rows : index / rows
                Circle()
                    .fill(timeout.isActive(at: currentVideoTime) ? Color.red : Color.yellow)
                    .frame(width: Renderer.dotSize * k, height: Renderer.dotSize * k)
                    .offset(x: (x + CGFloat(column) * step) * k, y: (topY + CGFloat(index % rows) * step) * k)
            }
        }
    }

    private func setCountBadge(_ count: Int, scoreRect: CGRect, width: CGFloat) -> some View {
        Text(verbatim: "[\(count)]")
            .font(.system(size: base * 0.4, weight: .bold))
            .foregroundStyle(.yellow)
            .frame(width: width * k, height: Renderer.Layout.setCountBadgeHeight * k)
            .background(Capsule().fill(.black.opacity(0.75)))
            // 書き出し（addSetCountOverlay）と同じ位置
            .offset(x: (scoreRect.midX - width / 2) * k, y: Renderer.Layout.setCountBadgeY * k)
    }
}

/// テーマ選択と購入画面に出す、別売りデザインの見本
struct ScoreboardDesignSample: View {
    let theme: ScoreboardStyle.Theme
    var homeName = "RED"
    var awayName = "BLUE"
    var showTimer = false

    var body: some View {
        let content = ScoreboardDesignRenderer.Content(
            theme: theme,
            homeName: homeName,
            awayName: awayName,
            showTimer: showTimer
        )
        let size = ScoreboardDesignRenderer.layout(for: content).size
        GeometryReader { geo in
            // 発光や影が切れないよう、左右に少し余白を残す
            let width = min(geo.size.width * 0.92, geo.size.height * 0.8 * size.width / size.height)
            ScoreboardDesignView(
                content: content,
                homeScore: 2,
                awayScore: 1,
                timerText: "12:34",
                base: width / size.width * ScoreboardDesignRenderer.unit
            )
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}
