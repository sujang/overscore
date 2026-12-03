import QuartzCore
import UIKit

/// 無料版の書き出し動画に入れるウォーターマーク（右下の「OverScore」表示）
enum WatermarkLayerBuilder {
    static let text = "OverScore"

    /// 動画全体を覆うレイヤーを返す。親レイヤーは isGeometryFlipped = true（原点が左上）の前提。
    static func buildLayer(videoSize: CGSize) -> CALayer {
        let container = CALayer()
        container.frame = CGRect(origin: .zero, size: videoSize)

        // 縦長・横長どちらでも同じ見た目になるよう、短辺を基準に大きさを決める
        let shortSide = min(videoSize.width, videoSize.height)
        let fontSize = max(14, (shortSide * 0.045).rounded())
        let font = UIFont.systemFont(ofSize: fontSize, weight: .heavy)

        let textSize = (text as NSString).size(withAttributes: [.font: font])
        let paddingX = fontSize * 0.6
        let paddingY = fontSize * 0.3
        let margin = shortSide * 0.03

        let badgeSize = CGSize(
            width: ceil(textSize.width + paddingX * 2),
            height: ceil(textSize.height + paddingY * 2)
        )

        let badge = CALayer()
        badge.frame = CGRect(
            x: videoSize.width - margin - badgeSize.width,
            y: videoSize.height - margin - badgeSize.height,
            width: badgeSize.width,
            height: badgeSize.height
        )
        badge.backgroundColor = UIColor.black.withAlphaComponent(0.45).cgColor
        badge.cornerRadius = badgeSize.height * 0.25

        let textLayer = CATextLayer()
        textLayer.frame = CGRect(
            x: paddingX,
            y: paddingY,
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
