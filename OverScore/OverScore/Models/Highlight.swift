import Foundation

/// スコア編集画面でユーザーが付けた「ハイライトにしたい場面」の印
struct HighlightMarker: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    /// 動画内の時刻（複数動画を結合した時間軸）
    var timestamp: TimeInterval
}

/// ハイライト作成の設定（試合ごとに保存）
struct HighlightSettings: Codable, Equatable {
    /// 場面の何秒前から切り出すか
    var preRoll: TimeInterval = HighlightSettings.defaultPreRoll
    /// 場面の何秒後まで切り出すか
    var postRoll: TimeInterval = HighlightSettings.defaultPostRoll
    /// 得点シーンを含めるか。nil は競技ごとの既定値（SportType.highlightsScoresByDefault）
    var includeScores: Bool?
    /// ハイライトから外した得点・マーカーの ID
    var excludedIDs: Set<UUID> = []
    /// 最後に入れるタイトルカード。nil は一度も設定していない（既定値は Match.highlightTitleCard で作る）
    var titleCard: HighlightTitleCard?

    static let defaultPreRoll: TimeInterval = 8
    static let defaultPostRoll: TimeInterval = 4
    /// 無料版で付けられるマーカーの数
    static let freeMarkerLimit = 3
}

/// ハイライトの最後に数秒入れるタイトルカード（卒団ムービーなど向け）。無料で使える。
struct HighlightTitleCard: Codable, Equatable {
    var isEnabled: Bool = false
    /// 大きく表示する一言（例「祝 卒団」）
    var message: String = String(localized: "祝 卒団")
    var teamName: String = ""
    /// 年度などの小さな文字（例「2026年度」）
    var season: String = ""

    /// 表示する長さ（秒）。ハイライトの最後に、この長さの黒い区間を足して表示する
    static let duration: TimeInterval = 4
    /// 表示し始めのフェードイン（秒）
    static let fadeInDuration: TimeInterval = 0.6

    /// 表示する行（空の行は詰める）。上から 一言・チーム名・年度
    var lines: (message: String, teamName: String, season: String) {
        (message.trimmingCharacters(in: .whitespacesAndNewlines),
         teamName.trimmingCharacters(in: .whitespacesAndNewlines),
         season.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var hasContent: Bool {
        let l = lines
        return !(l.message.isEmpty && l.teamName.isEmpty && l.season.isEmpty)
    }

    /// 日本の学年度（4月始まり）。1〜3月の試合は前の年の年度にする
    static func defaultSeason(for date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> String {
        let components = calendar.dateComponents([.year, .month], from: date)
        let year = (components.year ?? 2026) - ((components.month ?? 4) < 4 ? 1 : 0)
        // 文字列補間で Int を渡すと地域の書式で「2,026年度」のように桁区切りが入るため、書式は自前で当てる
        return String(format: String(localized: "%lld年度"), year)
    }
}

/// ハイライトの元になる場面（得点またはマーカー）
struct HighlightMoment: Identifiable, Equatable {
    enum Kind: Equatable {
        case score(Team)
        case marker
    }

    let id: UUID
    let kind: Kind
    let timestamp: TimeInterval
}

/// ハイライト動画の1区間。元動画の sourceStart から duration 秒を、ハイライト内の destStart に置く。
struct HighlightClip: Equatable {
    let sourceStart: TimeInterval
    let duration: TimeInterval
    let destStart: TimeInterval
    /// この区間に含まれる場面
    let momentIDs: [UUID]

    var sourceEnd: TimeInterval { sourceStart + duration }
    var destEnd: TimeInterval { destStart + duration }
}

enum HighlightPlanner {
    /// 試合の得点とマーカーを時刻順に並べる（除外したものも含む）
    static func moments(for match: Match, includeScores: Bool) -> [HighlightMoment] {
        var result: [HighlightMoment] = []
        if includeScores {
            for event in match.sortedEvents where event.kind == .point {
                result.append(HighlightMoment(id: event.id, kind: .score(event.team), timestamp: event.timestamp))
            }
        }
        for marker in match.highlightMarkers {
            result.append(HighlightMoment(id: marker.id, kind: .marker, timestamp: marker.timestamp))
        }
        return result.sorted { $0.timestamp < $1.timestamp }
    }

    /// 場面の前後を切り出し、重なる区間はまとめる
    static func clips(
        moments: [HighlightMoment],
        preRoll: TimeInterval,
        postRoll: TimeInterval,
        videoDuration: TimeInterval
    ) -> [HighlightClip] {
        guard videoDuration > 0 else { return [] }

        var ranges: [(start: TimeInterval, end: TimeInterval, ids: [UUID])] = []
        for moment in moments.sorted(by: { $0.timestamp < $1.timestamp }) {
            let start = max(0, moment.timestamp - preRoll)
            let end = min(videoDuration, moment.timestamp + postRoll)
            guard end > start else { continue }

            if let last = ranges.last, start <= last.end {
                ranges[ranges.count - 1] = (last.start, max(last.end, end), last.ids + [moment.id])
            } else {
                ranges.append((start, end, [moment.id]))
            }
        }

        var clips: [HighlightClip] = []
        var dest: TimeInterval = 0
        for range in ranges {
            let duration = range.end - range.start
            clips.append(HighlightClip(sourceStart: range.start, duration: duration, destStart: dest, momentIDs: range.ids))
            dest += duration
        }
        return clips
    }

    /// ハイライト内の時刻を元動画の時刻に変換する（プレビューのスコアボード表示用）
    static func sourceTime(forHighlightTime time: TimeInterval, clips: [HighlightClip]) -> TimeInterval {
        guard let first = clips.first else { return time }
        for clip in clips where time < clip.destEnd {
            return clip.sourceStart + max(0, time - clip.destStart)
        }
        let last = clips.last ?? first
        return last.sourceEnd
    }
}

extension SportType {
    /// 得点のたびにハイライトにするのが自然な競技か（バスケ・バレーは得点が多すぎるので既定でオフ）
    var highlightsScoresByDefault: Bool {
        switch self {
        case .soccer, .rugby: return true
        case .basketball, .volleyball: return false
        }
    }
}

extension Match {
    var highlightMarkers: [HighlightMarker] {
        get {
            guard let data = highlightMarkersData,
                  let markers = try? JSONDecoder().decode([HighlightMarker].self, from: data) else { return [] }
            return markers
        }
        set {
            highlightMarkersData = try? JSONEncoder().encode(newValue.sorted { $0.timestamp < $1.timestamp })
        }
    }

    var highlightSettings: HighlightSettings {
        get {
            guard let data = highlightSettingsData,
                  let settings = try? JSONDecoder().decode(HighlightSettings.self, from: data) else {
                return HighlightSettings()
            }
            return settings
        }
        set {
            highlightSettingsData = try? JSONEncoder().encode(newValue)
        }
    }

    /// タイトルカードの設定。未設定ならホームのチーム名と試合日の年度を入れた既定値（オフ）を返す
    var highlightTitleCard: HighlightTitleCard {
        get {
            highlightSettings.titleCard ?? HighlightTitleCard(
                teamName: homeTeamName,
                season: HighlightTitleCard.defaultSeason(for: createdAt)
            )
        }
        set {
            var settings = highlightSettings
            settings.titleCard = newValue
            highlightSettings = settings
        }
    }

    /// 書き出しに入れるタイトルカード。オフ、または何も書いていなければ nil
    var activeHighlightTitleCard: HighlightTitleCard? {
        let card = highlightTitleCard
        return card.isEnabled && card.hasContent ? card : nil
    }

    var includesScoresInHighlight: Bool {
        highlightSettings.includeScores ?? sportType.highlightsScoresByDefault
    }

    /// ハイライトに使う区間。無料版は切り出す長さを既定値に固定する。
    func highlightClips(videoDuration: TimeInterval, isPro: Bool) -> [HighlightClip] {
        let settings = highlightSettings
        let moments = HighlightPlanner.moments(for: self, includeScores: includesScoresInHighlight)
            .filter { !settings.excludedIDs.contains($0.id) }
        return HighlightPlanner.clips(
            moments: moments,
            preRoll: isPro ? settings.preRoll : HighlightSettings.defaultPreRoll,
            postRoll: isPro ? settings.postRoll : HighlightSettings.defaultPostRoll,
            videoDuration: videoDuration
        )
    }
}
