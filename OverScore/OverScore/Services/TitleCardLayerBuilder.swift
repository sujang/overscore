import AVFoundation
import QuartzCore
import UIKit

/// ハイライトの最後に入れるタイトルカード（一言・チーム名・年度）。
/// 書き出し（CALayer）と編集画面のプレビュー（SwiftUI の HighlightTitleCardPreview）で同じ Layout を使い、見た目を揃える。
enum TitleCardLayerBuilder {

    /// 寸法はすべて動画の短辺に対する比率。位置は動画の高さに対する比率（行の中心）
    enum Layout {
        static let messageFontRatio: CGFloat = 0.12
        static let teamFontRatio: CGFloat = 0.075
        static let seasonFontRatio: CGFloat = 0.05
        static let messageCenterY: CGFloat = 0.40
        static let accentCenterY: CGFloat = 0.52
        static let teamCenterY: CGFloat = 0.62
        static let seasonCenterY: CGFloat = 0.72
        static let accentWidthRatio: CGFloat = 0.28
        static let accentHeightRatio: CGFloat = 0.008
        /// 文字は動画の幅のこの割合に収まるよう縮める
        static let maxTextWidthRatio: CGFloat = 0.88
        static let seasonOpacity: CGFloat = 0.75
        /// チームカラーが未設定のときの線の色
        static let defaultAccent = UIColor(red: 1.0, green: 0.82, blue: 0.25, alpha: 1)

        static func messageFont(size: CGFloat) -> UIFont { .systemFont(ofSize: size, weight: .heavy) }
        static func teamFont(size: CGFloat) -> UIFont { .systemFont(ofSize: size, weight: .bold) }
        static func seasonFont(size: CGFloat) -> UIFont { .systemFont(ofSize: size, weight: .semibold) }

        /// 動画の幅に収まる文字の大きさ
        static func fittedFontSize(
            text: String,
            preferredSize: CGFloat,
            maxWidth: CGFloat,
            font: (CGFloat) -> UIFont
        ) -> CGFloat {
            guard !text.isEmpty else { return preferredSize }
            let width = (text as NSString).size(withAttributes: [.font: font(preferredSize)]).width
            guard width > maxWidth, width > 0 else { return preferredSize }
            return max(8, floor(preferredSize * maxWidth / width))
        }
    }

    /// 動画全体を覆うレイヤーを返す。親レイヤーは isGeometryFlipped = true（原点が左上）の前提。
    /// - Parameters:
    ///   - startTime: カードを表示し始める時刻（ハイライトの最後の場面が終わる時刻）
    ///   - totalDuration: 書き出す動画全体の長さ
    static func buildLayer(
        card: HighlightTitleCard,
        videoSize: CGSize,
        startTime: TimeInterval,
        totalDuration: TimeInterval,
        accentColor: CGColor?
    ) -> CALayer {
        let container = CALayer()
        container.frame = CGRect(origin: .zero, size: videoSize)
        container.opacity = 0

        let shortSide = min(videoSize.width, videoSize.height)
        let maxWidth = videoSize.width * Layout.maxTextWidthRatio
        let lines = card.lines

        if !lines.message.isEmpty {
            container.addSublayer(textLayer(
                lines.message,
                preferredSize: shortSide * Layout.messageFontRatio,
                font: Layout.messageFont,
                centerY: videoSize.height * Layout.messageCenterY,
                videoSize: videoSize,
                maxWidth: maxWidth,
                color: UIColor.white
            ))
        }

        let accent = CALayer()
        let accentSize = CGSize(width: shortSide * Layout.accentWidthRatio, height: max(2, shortSide * Layout.accentHeightRatio))
        accent.frame = CGRect(
            x: (videoSize.width - accentSize.width) / 2,
            y: videoSize.height * Layout.accentCenterY - accentSize.height / 2,
            width: accentSize.width,
            height: accentSize.height
        )
        accent.backgroundColor = accentColor ?? Layout.defaultAccent.cgColor
        accent.cornerRadius = accentSize.height / 2
        container.addSublayer(accent)

        if !lines.teamName.isEmpty {
            container.addSublayer(textLayer(
                lines.teamName,
                preferredSize: shortSide * Layout.teamFontRatio,
                font: Layout.teamFont,
                centerY: videoSize.height * Layout.teamCenterY,
                videoSize: videoSize,
                maxWidth: maxWidth,
                color: UIColor.white
            ))
        }
        if !lines.season.isEmpty {
            container.addSublayer(textLayer(
                lines.season,
                preferredSize: shortSide * Layout.seasonFontRatio,
                font: Layout.seasonFont,
                centerY: videoSize.height * Layout.seasonCenterY,
                videoSize: videoSize,
                maxWidth: maxWidth,
                color: UIColor.white.withAlphaComponent(Layout.seasonOpacity)
            ))
        }

        // 最後の場面が終わったら（黒にフェードした後）フェードインし、最後まで表示する
        guard totalDuration > 0 else { return container }
        let start = min(max(startTime / totalDuration, 0), 1)
        let shown = min((startTime + HighlightTitleCard.fadeInDuration) / totalDuration, 1)
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = [0, 0, 1, 1]
        animation.keyTimes = [0, NSNumber(value: start), NSNumber(value: shown), 1]
        animation.duration = totalDuration
        animation.beginTime = AVCoreAnimationBeginTimeAtZero
        animation.isRemovedOnCompletion = false
        animation.fillMode = .both
        container.add(animation, forKey: "titleCardVisibility")
        return container
    }

    private static func textLayer(
        _ text: String,
        preferredSize: CGFloat,
        font: (CGFloat) -> UIFont,
        centerY: CGFloat,
        videoSize: CGSize,
        maxWidth: CGFloat,
        color: UIColor
    ) -> CATextLayer {
        let size = Layout.fittedFontSize(text: text, preferredSize: preferredSize, maxWidth: maxWidth, font: font)
        let uiFont = font(size)
        let textSize = (text as NSString).size(withAttributes: [.font: uiFont])

        let layer = CATextLayer()
        layer.frame = CGRect(
            x: (videoSize.width - ceil(textSize.width)) / 2,
            y: centerY - ceil(textSize.height) / 2,
            width: ceil(textSize.width),
            height: ceil(textSize.height)
        )
        layer.string = NSAttributedString(string: text, attributes: [
            .font: uiFont,
            .foregroundColor: color,
        ])
        layer.alignmentMode = .center
        layer.contentsScale = 2
        return layer
    }
}
