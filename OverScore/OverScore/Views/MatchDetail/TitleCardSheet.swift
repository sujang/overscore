import SwiftUI

/// オープニング・エンディングのタイトルカードの設定。変更はその場で試合に保存する
struct TitleCardSheet: View {
    @Bindable var match: Match
    let videoAspectRatio: CGFloat
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                ForEach(TitleCardPosition.allCases) { position in
                    cardSection(position)
                }
            }
            .navigationTitle("オープニング・エンディング")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了", systemImage: "checkmark") { dismiss() }
                }
            }
        }
    }

    private func cardSection(_ position: TitleCardPosition) -> some View {
        let card = match.titleCardSettings[position]
        return Section {
            Toggle(position.toggleTitle, isOn: binding(position, \.isEnabled))
            if card.isEnabled {
                TitleCardPreview(
                    lines: match.titleCardLines(for: position),
                    accentColor: match.scoreboardStyle.homeTeamColor,
                    aspectRatio: videoAspectRatio
                )
                .frame(maxWidth: .infinity)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                TextField("1行目（大きな文字）", text: lineBinding(position, \.line1, automatic: \.line1))
                TextField("2行目", text: lineBinding(position, \.line2, automatic: \.line2))
                TextField("3行目（小さな文字）", text: lineBinding(position, \.line3, automatic: \.line3))
                if card.hasCustomText {
                    Button("自動の内容に戻す") {
                        var settings = match.titleCardSettings
                        settings[position].line1 = nil
                        settings[position].line2 = nil
                        settings[position].line3 = nil
                        match.titleCardSettings = settings
                    }
                }
            }
        } header: {
            Text(position.title)
        } footer: {
            Text(position.footer)
        }
    }

    private func binding<Value>(_ position: TitleCardPosition, _ keyPath: WritableKeyPath<TitleCard, Value>) -> Binding<Value> {
        Binding(
            get: { match.titleCardSettings[position][keyPath: keyPath] },
            set: {
                var settings = match.titleCardSettings
                settings[position][keyPath: keyPath] = $0
                match.titleCardSettings = settings
            }
        )
    }

    /// 書き換えるまでは自動の内容を表示し、書き換えたらその文字を保存する（空にするとその行は出さない）
    private func lineBinding(
        _ position: TitleCardPosition,
        _ keyPath: WritableKeyPath<TitleCard, String?>,
        automatic: KeyPath<TitleCardLines, String>
    ) -> Binding<String> {
        Binding(
            get: {
                match.titleCardSettings[position][keyPath: keyPath]
                    ?? match.automaticTitleCardLines(for: position)[keyPath: automatic]
            },
            set: {
                var settings = match.titleCardSettings
                settings[position][keyPath: keyPath] = $0
                match.titleCardSettings = settings
            }
        )
    }
}

private extension TitleCardPosition {
    var title: LocalizedStringKey {
        switch self {
        case .opening: return "オープニング"
        case .ending: return "エンディング"
        }
    }

    var toggleTitle: LocalizedStringKey {
        switch self {
        case .opening: return "動画の前に入れる"
        case .ending: return "動画の後に入れる"
        }
    }

    var footer: LocalizedStringKey {
        let seconds = Int(duration)
        switch self {
        case .opening: return "書き出す動画の最初に\(seconds)秒間表示します。最初は対戦カード・試合情報・試合日が入ります。試合全体とハイライトのどちらの書き出しにも入ります。"
        case .ending: return "書き出す動画の最後に\(seconds)秒間表示します。最初は最終スコア・対戦カード・試合情報が入ります。試合全体とハイライトのどちらの書き出しにも入ります。"
        }
    }
}

/// タイトルカードの見た目のプレビュー。書き出し（TitleCardLayerBuilder）と同じ比率で描く
struct TitleCardPreview: View {
    let lines: TitleCardLines
    let accentColor: Color?
    let aspectRatio: CGFloat

    private typealias Layout = TitleCardLayerBuilder.Layout

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let shortSide = min(size.width, size.height)
            let maxWidth = size.width * Layout.maxTextWidthRatio
            ZStack {
                Color.black
                if !lines.line1.isEmpty {
                    line(lines.line1, preferredSize: shortSide * Layout.line1FontRatio, font: Layout.line1Font, maxWidth: maxWidth)
                        .foregroundStyle(.white)
                        .position(x: size.width / 2, y: size.height * Layout.line1CenterY)
                }
                Capsule()
                    .fill(accentColor ?? Color(uiColor: Layout.defaultAccent))
                    .frame(width: shortSide * Layout.accentWidthRatio, height: max(1, shortSide * Layout.accentHeightRatio))
                    .position(x: size.width / 2, y: size.height * Layout.accentCenterY)
                if !lines.line2.isEmpty {
                    line(lines.line2, preferredSize: shortSide * Layout.line2FontRatio, font: Layout.line2Font, maxWidth: maxWidth)
                        .foregroundStyle(.white)
                        .position(x: size.width / 2, y: size.height * Layout.line2CenterY)
                }
                if !lines.line3.isEmpty {
                    line(lines.line3, preferredSize: shortSide * Layout.line3FontRatio, font: Layout.line3Font, maxWidth: maxWidth)
                        .foregroundStyle(.white.opacity(Layout.line3Opacity))
                        .position(x: size.width / 2, y: size.height * Layout.line3CenterY)
                }
            }
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
        .frame(maxHeight: 200)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }

    private func line(_ text: String, preferredSize: CGFloat, font: (CGFloat) -> UIFont, maxWidth: CGFloat) -> some View {
        let size = Layout.fittedFontSize(text: text, preferredSize: preferredSize, maxWidth: maxWidth, font: font)
        return Text(verbatim: text)
            .font(Font(font(size) as CTFont))
            .lineLimit(1)
            .fixedSize()
    }
}
