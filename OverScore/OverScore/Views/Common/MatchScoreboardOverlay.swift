import SwiftUI

/// 動画の指定時刻における試合のスコアボード（動画の上に重ねるプレビュー）
struct MatchScoreboardOverlay: View {
    let match: Match
    /// 試合全体の時間軸での時刻
    let time: TimeInterval
    let videoAspectRatio: CGFloat

    var body: some View {
        let score = match.scoreAt(time: time)
        let timerSeg = match.activeTimerSegment(at: time)
        ScoreboardPreviewView(
            homeTeamName: match.homeTeamName,
            awayTeamName: match.awayTeamName,
            homeScore: score.home,
            awayScore: score.away,
            style: match.scoreboardStyle,
            currentPeriodLabel: match.currentPeriodLabel(at: time),
            matchInfo: match.matchInfo,
            pkKicks: match.pkKicksAt(time: time),
            videoAspectRatio: videoAspectRatio,
            timerShowPlusPrefix: timerSeg?.showPlusPrefix ?? false,
            timerDisplayColor: timerSeg?.timerColorHex.flatMap { Color(hex: $0) },
            penaltyTimers: match.penaltyTimers,
            timeouts: match.timeouts,
            timerSegments: match.timerSegments,
            currentVideoTime: time,
            homeSetCount: match.effectiveSetCount(at: time, for: .home),
            awaySetCount: match.effectiveSetCount(at: time, for: .away),
            maxScore: max(match.sortedEvents.totalPoints(for: .home), match.sortedEvents.totalPoints(for: .away))
        )
        .allowsHitTesting(false)
    }
}
