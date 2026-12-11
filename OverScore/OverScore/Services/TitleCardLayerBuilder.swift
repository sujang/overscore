import AVFoundation
import QuartzCore
import UIKit

/// 動画の前後に入れるタイトルカード（3行の文字）。
/// 書き出し（CALayer）と設定画面のプレビュー（SwiftUI の TitleCardPreview）で同じ Layout を使い、見た目を揃える。
enum TitleCardLayerBuilder {

    /// 寸法はすべて動画の短辺に対する比率。位置は動画の高さに対する比率（行の中心）
    enum Layout {
        static let line1FontRatio: CGFloat = 0.12
        static let line2FontRatio: CGFloat = 0.075
        static let line3FontRatio: CGFloat = 0.05
        static let line1CenterY: CGFloat = 0.40
        static let accentCenterY: CGFloat = 0.52
        static let line2CenterY: CGFloat = 0.62
        static let line3CenterY: CGFloat = 0.72
        static let accentWidthRatio: CGFloat = 0.28
        static let accentHeightRatio: CGFloat = 0.008
        /// 文字は動画の幅のこの割合に収まるよう縮める
        static let maxTextWidthRatio: CGFloat = 0.88
        static let line3Opacity: CGFloat = 0.75
        /// チームカラーが未設定のときの線の色
        static let defaultAccent = UIColor(red: 1.0, green: 0.82, blue: 0.25, alpha: 1)

        static func line1Font(size: CGFloat) -> UIFont { .systemFont(ofSize: size, weight: .heavy) }
        static func line2Font(size: CGFloat) -> UIFont { .systemFont(ofSize: size, weight: .bold) }
        static func line3Font(size: CGFloat) -> UIFont { .systemFont(ofSize: size, weight: .semibold) }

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

    /// 表示し始め・消えるときのフェードの長さ（秒）
    static let fadeDuration: TimeInterval = 0.6

    /// 動画全体を覆う黒いカードのレイヤーを返す。親レイヤーは isGeometryFlipped = true（原点が左上）の前提。
    /// カードは不透明なので、下の映像（長さを確保するための静止画）やスコアボードを隠す。
    /// - オープニング: 0 秒から表示し、本編が始まる時刻（range の終わり）から本編の上でフェードアウトする
    /// - エンディング: 本編が終わる時刻（range の始まり）からフェードインし、最後まで表示する
    static func buildLayer(
        lines: TitleCardLines,
        position: TitleCardPosition,
        videoSize: CGSize,
        range: ClosedRange<TimeInterval>,
        totalDuration: TimeInterval,
        accentColor: CGColor?
    ) -> CALayer {
        let container = CALayer()
        container.frame = CGRect(origin: .zero, size: videoSize)
        container.backgroundColor = UIColor.black.cgColor
        container.opacity = 0

        let shortSide = min(videoSize.width, videoSize.height)
        let maxWidth = videoSize.width * Layout.maxTextWidthRatio

        if !lines.line1.isEmpty {
            container.addSublayer(textLayer(
                lines.line1,
                preferredSize: shortSide * Layout.line1FontRatio,
                font: Layout.line1Font,
                centerY: videoSize.height * Layout.line1CenterY,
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

        if !lines.line2.isEmpty {
            container.addSublayer(textLayer(
                lines.line2,
                preferredSize: shortSide * Layout.line2FontRatio,
                font: Layout.line2Font,
                centerY: videoSize.height * Layout.line2CenterY,
                videoSize: videoSize,
                maxWidth: maxWidth,
                color: UIColor.white
            ))
        }
        if !lines.line3.isEmpty {
            container.addSublayer(textLayer(
                lines.line3,
                preferredSize: shortSide * Layout.line3FontRatio,
                font: Layout.line3Font,
                centerY: videoSize.height * Layout.line3CenterY,
                videoSize: videoSize,
                maxWidth: maxWidth,
                color: UIColor.white.withAlphaComponent(Layout.line3Opacity)
            ))
        }

        guard totalDuration > 0 else { return container }
        func keyTime(_ time: TimeInterval) -> NSNumber {
            NSNumber(value: min(max(time / totalDuration, 0), 1))
        }
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        switch position {
        case .opening:
            animation.values = [1, 1, 0, 0]
            animation.keyTimes = [0, keyTime(range.upperBound), keyTime(range.upperBound + fadeDuration), 1]
        case .ending:
            animation.values = [0, 0, 1, 1]
            animation.keyTimes = [0, keyTime(range.lowerBound), keyTime(range.lowerBound + fadeDuration), 1]
        }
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
