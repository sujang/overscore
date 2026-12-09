import QuartzCore
import UIKit

/// 無料版の書き出し動画に入れるウォーターマーク（右下にアプリアイコンと「OverScore」）
enum WatermarkLayerBuilder {
    static let text = "OverScore"
    /// アプリアイコンをもとにした画像（旧名の文字を消してある）
    static let iconImageName = "WatermarkIcon"

    /// バッジの大きさと配置。レイヤーの構築と、Pro 案内の比較画像（ロゴ部分の差し替え）で同じ値を使う
    struct Metrics {
        let font: UIFont
        let textSize: CGSize
        let paddingX: CGFloat
        let iconSide: CGFloat
        let iconGap: CGFloat
        let iconImage: CGImage?
        /// 動画上のバッジの位置（原点が左上）
        let badgeFrame: CGRect
    }

    static func metrics(videoSize: CGSize) -> Metrics {
        // 縦長・横長どちらでも同じ見た目になるよう、短辺を基準に大きさを決める
        let shortSide = min(videoSize.width, videoSize.height)
        let fontSize = max(14, (shortSide * 0.045).rounded())
        let font = UIFont.systemFont(ofSize: fontSize, weight: .heavy)

        let textSize = (text as NSString).size(withAttributes: [.font: font])
        let paddingX = fontSize * 0.6
        let paddingY = fontSize * 0.3
        let margin = shortSide * 0.03

        // アイコンは文字より一回り大きくし、バッジの上下の余白に少しはみ出す程度にする
        let iconImage = UIImage(named: iconImageName)?.cgImage
        let iconSide = iconImage == nil ? 0 : ceil(textSize.height * 1.25)
        let iconGap = iconImage == nil ? 0 : fontSize * 0.35
        let contentHeight = max(textSize.height, iconSide)

        let badgeSize = CGSize(
            width: ceil(iconSide + iconGap + textSize.width + paddingX * 2),
            height: ceil(contentHeight + paddingY * 2)
        )
        let badgeFrame = CGRect(
            x: videoSize.width - margin - badgeSize.width,
            y: videoSize.height - margin - badgeSize.height,
            width: badgeSize.width,
            height: badgeSize.height
        )
        return Metrics(
            font: font,
            textSize: textSize,
            paddingX: paddingX,
            iconSide: iconSide,
            iconGap: iconGap,
            iconImage: iconImage,
            badgeFrame: badgeFrame
        )
    }

    /// 動画全体を覆うレイヤーを返す。親レイヤーは isGeometryFlipped = true（原点が左上）の前提。
    static func buildLayer(videoSize: CGSize) -> CALayer {
        let container = CALayer()
        container.frame = CGRect(origin: .zero, size: videoSize)

        let m = metrics(videoSize: videoSize)
        let font = m.font
        let textSize = m.textSize
        let paddingX = m.paddingX
        let iconImage = m.iconImage
        let iconSide = m.iconSide
        let iconGap = m.iconGap
        let badgeSize = m.badgeFrame.size

        let badge = CALayer()
        badge.frame = m.badgeFrame
        badge.backgroundColor = UIColor.black.withAlphaComponent(0.45).cgColor
        badge.cornerRadius = badgeSize.height * 0.25

        if let iconImage {
            let iconLayer = CALayer()
            iconLayer.frame = CGRect(
                x: paddingX,
                y: (badgeSize.height - iconSide) / 2,
                width: iconSide,
                height: iconSide
            )
            iconLayer.contents = iconImage
            iconLayer.contentsGravity = .resizeAspect
            // iOS のアイコンと同じく角を丸める（画像自体の角丸より少し大きめにして縁を整える）
            iconLayer.cornerRadius = iconSide * 0.225
            iconLayer.masksToBounds = true
            iconLayer.opacity = 0.95
            badge.addSublayer(iconLayer)
        }

        let textLayer = CATextLayer()
        textLayer.frame = CGRect(
            x: paddingX + iconSide + iconGap,
            y: (badgeSize.height - textSize.height) / 2,
            width: ceil(textSize.width),
            height: ceil(textSize.height)
        )
        textLayer.string = NSAttributedString(
            string: text,
            attributes: [
                .font: font,
                .foregroundColor: UIColor.white.withAlphaComponent(0.9),
            ]
        )
        textLayer.alignmentMode = .center
        textLayer.contentsScale = 2

        badge.addSublayer(textLayer)
        container.addSublayer(badge)
        return container
    }
}
