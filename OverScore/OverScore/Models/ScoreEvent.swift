import Foundation
import SwiftData

enum ScoreEventKind: String, Codable, CaseIterable {
    case point   // 通常の得点（ラリー単位など）
    case setWon  // セット獲得（バレーボール等）
}

@Model
final class ScoreEvent {
    var id: UUID
    var teamRawValue: String
    var timestamp: TimeInterval
    var createdAt: Date
    /// イベント種別。既存レコードは既定で .point になるよう Optional + フォールバックで扱う
    var kindRawValue: String?
    /// 1回の得点で入る点数（バスケの2点・3点など）。既存レコードは nil → 1点として扱う
    var pointsValue: Int?

    var match: Match?

    var team: Team {
        get { Team(rawValue: teamRawValue) ?? .home }
        set { teamRawValue = newValue.rawValue }
    }

    var kind: ScoreEventKind {
        get { ScoreEventKind(rawValue: kindRawValue ?? "") ?? .point }
        set { kindRawValue = newValue.rawValue }
    }

    /// この得点で入る点数（最低1点）
    var points: Int {
        get { max(1, pointsValue ?? 1) }
        set { pointsValue = max(1, newValue) }
    }

    /// スコア（得点の累計）への寄与。セット獲得イベントは0
    var scoreValue: Int {
        kind == .point ? points : 0
    }

    init(team: Team, timestamp: TimeInterval, kind: ScoreEventKind = .point, points: Int = 1) {
        self.id = UUID()
        self.teamRawValue = team.rawValue
        self.timestamp = timestamp
        self.createdAt = Date()
        self.kindRawValue = kind.rawValue
        self.pointsValue = max(1, points)
    }
}

extension Sequence where Element == ScoreEvent {
    /// 指定チームの得点合計（.point イベントの点数の和）
    func totalPoints(for team: Team) -> Int {
        reduce(0) { $0 + ($1.team == team ? $1.scoreValue : 0) }
    }
}
