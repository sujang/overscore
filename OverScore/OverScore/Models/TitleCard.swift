import Foundation

/// 書き出す動画の前（オープニング）・後（エンディング）に数秒入れるタイトルカード。
/// 試合全体・ハイライトのどちらの書き出しにも入る。無料で使える。
enum TitleCardPosition: String, Codable, CaseIterable, Identifiable {
    case opening
    case ending

    var id: String { rawValue }

    /// 表示する長さ（秒）
    var duration: TimeInterval {
        switch self {
        case .opening: return 3
        case .ending: return 4
        }
    }
}

/// カード1枚の設定。文字は上から 1行目（大）・2行目（中）・3行目（小）。
/// 各行は nil なら試合の内容から自動で作り（TitleCardLines.automatic）、文字を書き換えるとその文字を使う。
struct TitleCard: Codable, Equatable {
    var isEnabled: Bool = false
    var line1: String?
    var line2: String?
    var line3: String?

    /// 自動の内容から書き換えた行があるか
    var hasCustomText: Bool { line1 != nil || line2 != nil || line3 != nil }

    /// 表示する行。書き換えていない行は automatic の内容を使う
    func resolvedLines(automatic: TitleCardLines) -> TitleCardLines {
        TitleCardLines(
            line1: line1 ?? automatic.line1,
            line2: line2 ?? automatic.line2,
            line3: line3 ?? automatic.line3
        )
    }
}

/// 表示する3行（前後の空白は除く。空の行は表示しない）
struct TitleCardLines: Equatable {
    var line1: String
    var line2: String
    var line3: String

    init(line1: String, line2: String, line3: String) {
        self.line1 = line1.trimmingCharacters(in: .whitespacesAndNewlines)
        self.line2 = line2.trimmingCharacters(in: .whitespacesAndNewlines)
        self.line3 = line3.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isEmpty: Bool { line1.isEmpty && line2.isEmpty && line3.isEmpty }
}

/// 試合ごとに保存するオープニング・エンディングの設定
struct TitleCardSettings: Codable, Equatable {
    var opening = TitleCard()
    var ending = TitleCard()

    subscript(position: TitleCardPosition) -> TitleCard {
        get { position == .opening ? opening : ending }
        set {
            if position == .opening { opening = newValue } else { ending = newValue }
        }
    }
}

/// 書き出しに入れるカード（オンで、表示する文字があるもの）
struct ActiveTitleCards: Equatable {
    var opening: TitleCardLines?
    var ending: TitleCardLines?

    static let none = ActiveTitleCards()

    var isEmpty: Bool { opening == nil && ending == nil }
    var openingDuration: TimeInterval { opening == nil ? 0 : TitleCardPosition.opening.duration }
    var endingDuration: TimeInterval { ending == nil ? 0 : TitleCardPosition.ending.duration }
    var totalDuration: TimeInterval { openingDuration + endingDuration }
}

extension Match {
    var titleCardSettings: TitleCardSettings {
        get {
            guard let data = titleCardsData,
                  let settings = try? JSONDecoder().decode(TitleCardSettings.self, from: data) else {
                return TitleCardSettings()
            }
            return settings
        }
        set {
            titleCardsData = try? JSONEncoder().encode(newValue)
        }
    }

    /// 書き換えていない行に入る内容。
    /// オープニング: 対戦カード / 試合情報（大会名など） / 試合日。
    /// エンディング: 最終スコア / 対戦カード / 試合情報。
    func automaticTitleCardLines(for position: TitleCardPosition) -> TitleCardLines {
        let matchup = "\(homeTeamName) vs \(awayTeamName)"
        let info = matchInfo ?? ""
        switch position {
        case .opening:
            return TitleCardLines(
                line1: matchup,
                line2: info,
                line3: createdAt.formatted(date: .long, time: .omitted)
            )
        case .ending:
            return TitleCardLines(line1: finalScoreText, line2: matchup, line3: info)
        }
    }

    func titleCardLines(for position: TitleCardPosition) -> TitleCardLines {
        titleCardSettings[position].resolvedLines(automatic: automaticTitleCardLines(for: position))
    }

    /// 書き出しに入れるカード。オフ、または表示する文字がなければ入れない
    var activeTitleCards: ActiveTitleCards {
        let settings = titleCardSettings
        func active(_ position: TitleCardPosition) -> TitleCardLines? {
            guard settings[position].isEnabled else { return nil }
            let lines = titleCardLines(for: position)
            return lines.isEmpty ? nil : lines
        }
        return ActiveTitleCards(opening: active(.opening), ending: active(.ending))
    }

    /// 「2 - 1」。セット数を表示する競技はセット数、PK 戦があれば「2 - 2 (PK 4 - 3)」
    var finalScoreText: String {
        let showsSets = scoreboardStyle.showSetCount
        let home = showsSets ? homeSetCount : homeScore
        let away = showsSets ? awaySetCount : awayScore
        // 数値は文字列補間すると地域の書式で桁区切りが入るため、String(home) で渡す
        let score = "\(String(home)) - \(String(away))"
        guard !pkKicks.isEmpty else { return score }
        return "\(score) (PK \(String(homePKScore)) - \(String(awayPKScore)))"
    }
}
