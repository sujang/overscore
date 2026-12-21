import AVFoundation
import UIKit

@MainActor
@Observable
final class VideoExportService {
    private(set) var progress: Float = 0
    private(set) var isExporting = false
    private(set) var exportedURL: URL?
    private(set) var error: Error?
    /// 最後の書き出しの条件（不具合の調査用に Analytics へ送る）。構築前は "stage": "plan" だけ
    private(set) var diagnostics: [String: String] = [:]

    private var exportSession: AVAssetExportSession?
    private var progressTimer: Timer?
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    /// コンポジション構築中（exportSession生成前）のキャンセル要求を拾うフラグ
    private var isCancelled = false

    enum ExportError: LocalizedError {
        case noVideoTrack
        case exportSessionCreationFailed
        case exportFailed(String)
        case cancelled
        case noHighlightClips

        var errorDescription: String? {
            switch self {
            case .noVideoTrack:
                return String(localized: "動画トラックが見つかりません")
            case .exportSessionCreationFailed:
                return String(localized: "エクスポートセッションの作成に失敗しました")
            case .exportFailed(let reason):
                return String(localized: "エクスポートに失敗: \(reason)")
            case .cancelled:
                return String(localized: "エクスポートがキャンセルされました")
            case .noHighlightClips:
                return String(localized: "ハイライトにする場面がありません")
            }
        }
    }

    /// 書き出す内容
    enum Content: Equatable {
        /// 試合全体
        case fullMatch
        /// 得点・マーカーの前後だけをつないだハイライト。isPro は切り出す長さの設定を使うかどうか
        case highlight(isPro: Bool)
    }

    /// - Parameter addWatermark: 無料版の書き出しでは true（右下に「OverScore」を入れる）
    func export(match: Match, content: Content = .fullMatch, addWatermark: Bool, fadeTransitions: Bool) async throws -> URL {
        let urls = match.videoURLs
        guard !urls.isEmpty else {
            throw ExportError.noVideoTrack
        }

        isExporting = true
        progress = 0
        exportedURL = nil
        error = nil
        isCancelled = false
        diagnostics = ["stage": "plan", "videoCount": String(urls.count)]
        UIApplication.shared.isIdleTimerDisabled = true
        beginBackgroundTask()

        do {
            let url = try await performExport(
                urls: urls,
                match: match,
                content: content,
                addWatermark: addWatermark,
                fadeTransitions: fadeTransitions
            )
            exportedURL = url
            isExporting = false
            progress = 1.0
            UIApplication.shared.isIdleTimerDisabled = false
            endBackgroundTask()
            return url
        } catch {
            self.error = error
            isExporting = false
            UIApplication.shared.isIdleTimerDisabled = false
            endBackgroundTask()
            throw error
        }
    }

    func cancel() {
        isCancelled = true
        exportSession?.cancelExport()
        progressTimer?.invalidate()
        progressTimer = nil
    }

    func cleanupExportedFile() {
        guard let url = exportedURL else { return }
        try? FileManager.default.removeItem(at: url)
        exportedURL = nil
    }

    // MARK: - Export Plan

    /// 出力の形式。確認画面の表示と実際のエクスポートで同じ判断を使うためにまとめている。
    struct ExportPlan {
        let result: VideoCompositionBuilder.Result
        let presetName: String
        /// 出力のフレーム間隔（Passthrough の場合は素材のもの）
        let frameDuration: CMTime
        /// ハイライトの場合の区間（result はこれらをつないだもの）
        var clips: [HighlightClip]? = nil
        /// ハイライトの場合の元動画（試合全体）の長さ。スコアボードはこの時間軸で作る
        var sourceDuration: CMTime? = nil

        var renderSize: CGSize { result.videoSize }
        var isPassthrough: Bool { presetName == AVAssetExportPresetPassthrough }
        var frameRate: Double { frameDuration.seconds > 0 ? 1.0 / frameDuration.seconds : 0 }
    }

    /// - Parameters:
    ///   - skipOverlay: スコアボードを重ねない
    ///   - addWatermark: ウォーターマークを重ねる（スコアボードなしでもレイヤー合成が必要になる）
    ///   - fadeTransitions: 動画（ハイライトなら場面）の切り替わりにブラックフェードを入れる
    ///   - highlightClips: ハイライトの場合、試合全体の長さから区間を求める関数（nil なら試合全体）
    ///   - titleCards: 前後に入れるタイトルカード（その長さの区間を足す）
    static func makePlan(
        urls: [URL],
        skipOverlay: Bool,
        addWatermark: Bool,
        fadeTransitions: Bool,
        highlightClips: ((TimeInterval) -> [HighlightClip])? = nil,
        titleCards: ActiveTitleCards = .none
    ) async throws -> ExportPlan {
        var fullResult = try await VideoCompositionBuilder.build(from: urls)
        if !fadeTransitions {
            fullResult.transitionTimes = []
        }

        // ハイライト、またはタイトルカードを入れる試合全体（全体を1つの区間として扱う）は、区間をつなぎ直して作る
        let sourceClips: [HighlightClip]?
        if let highlightClips {
            sourceClips = highlightClips(fullResult.duration.seconds)
        } else if !titleCards.isEmpty {
            sourceClips = [HighlightClip(
                sourceStart: 0,
                duration: fullResult.duration.seconds,
                destStart: 0,
                momentIDs: []
            )]
        } else {
            sourceClips = nil
        }

        if let sourceClips {
            guard !sourceClips.isEmpty else { throw ExportError.noHighlightClips }
            var result = try VideoCompositionBuilder.buildHighlight(
                from: fullResult,
                clips: sourceClips,
                leadDuration: titleCards.openingDuration,
                tailDuration: titleCards.endingDuration
            )
            // オープニングの分だけ後ろにずらした、書き出す動画の中での区間
            let clips = sourceClips.map {
                HighlightClip(
                    sourceStart: $0.sourceStart,
                    duration: $0.duration,
                    destStart: $0.destStart + titleCards.openingDuration,
                    momentIDs: $0.momentIDs
                )
            }
            if !fadeTransitions {
                result.transitionTimes = []
            }
            // 区間の切れ目がキーフレームと揃わないため、Passthrough は使わず常に再エンコードする
            let frameDuration = VideoCompositionBuilder.clampedFrameDuration(result.frameDuration)
            return ExportPlan(
                result: result,
                presetName: VideoCompositionBuilder.exportPresetName(
                    renderSize: result.videoSize,
                    frameDuration: frameDuration
                ),
                frameDuration: frameDuration,
                clips: clips,
                sourceDuration: fullResult.duration
            )
        }

        let result = fullResult
        if skipOverlay && !addWatermark {
            // オーバーレイなし: 素材が出力コーデック（通常 H.264、4K60 等は HEVC）・SDR で揃っていれば
            // Passthrough で高速エクスポート、それ以外は再エンコードして出力を揃える。
            // フェードを入れる場合も映像を作り直す必要があるため再エンコードする
            let reencodePreset = VideoCompositionBuilder.exportPresetName(
                renderSize: result.videoSize,
                frameDuration: result.frameDuration
            )
            let codec = reencodePreset == AVAssetExportPresetHEVCHighestQuality
                ? kCMVideoCodecType_HEVC
                : kCMVideoCodecType_H264
            let passthrough = result.transitionTimes.isEmpty
                ? await VideoCompositionBuilder.canPassthrough(urls: urls, codec: codec)
                : false
            return ExportPlan(
                result: result,
                presetName: passthrough ? AVAssetExportPresetPassthrough : reencodePreset,
                frameDuration: result.frameDuration
            )
        }

        // レイヤー合成は重いので高フレームレート素材は 60fps に丸める
        let frameDuration = VideoCompositionBuilder.clampedFrameDuration(result.frameDuration)
        return ExportPlan(
            result: result,
            presetName: VideoCompositionBuilder.exportPresetName(
                renderSize: result.videoSize,
                frameDuration: frameDuration
            ),
            frameDuration: frameDuration
        )
    }

    /// 出力ファイルサイズの見積もり（バイト）。見積もれなければ nil。
    /// スコアボードのレイヤーはサイズにほぼ影響しないため、合成なしの videoComposition で見積もる。
    static func estimatedFileSize(for plan: ExportPlan) async -> Int64? {
        // パススルー（動画のみ結合）は AVAssetExportSession の見積もりで落ちることがあるため
        // （figAssetExportSession_getTotalByteRateOfAllAssetTracks で EXC_BAD_ACCESS）、元動画のビットレートから自前で見積もる
        if plan.isPassthrough {
            return await passthroughEstimatedFileSize(for: plan.result.composition)
        }
        guard let session = AVAssetExportSession(
            asset: plan.result.composition,
            presetName: plan.presetName
        ) else { return nil }

        if !plan.isPassthrough {
            let videoComposition = VideoCompositionBuilder.makeVideoCompositionWithoutOverlay(result: plan.result)
            videoComposition.frameDuration = plan.frameDuration
            session.videoComposition = videoComposition
        }
        session.outputFileType = .mp4

        guard let bytes = try? await session.estimatedOutputFileLengthInBytes, bytes > 0 else { return nil }
        return bytes
    }

    /// パススルー書き出しのサイズ見積もり: 使う区間ごとに「元トラックの平均ビットレート × 長さ」を合計する
    private static func passthroughEstimatedFileSize(for composition: AVComposition) async -> Int64? {
        var assets: [URL: AVURLAsset] = [:]
        var totalBits: Double = 0
        for track in composition.tracks {
            for segment in track.segments where !segment.isEmpty {
                guard let url = segment.sourceURL else { continue }
                let asset = assets[url] ?? AVURLAsset(url: url)
                assets[url] = asset
                guard let sourceTrack = try? await asset.loadTrack(withTrackID: segment.sourceTrackID),
                      let dataRate = try? await sourceTrack.load(.estimatedDataRate),
                      dataRate > 0 else { continue }
                let seconds = segment.timeMapping.target.duration.seconds
                guard seconds.isFinite, seconds > 0 else { continue }
                totalBits += Double(dataRate) * seconds
            }
        }
        guard totalBits > 0 else { return nil }
        return Int64(totalBits / 8)
    }

    // MARK: - Core Export Pipeline

    private func performExport(urls: [URL], match: Match, content: Content, addWatermark: Bool, fadeTransitions: Bool) async throws -> URL {
        let titleCards = match.activeTitleCards
        let plan = try await Self.makePlan(
            urls: urls,
            skipOverlay: match.skipOverlay,
            addWatermark: addWatermark,
            fadeTransitions: fadeTransitions,
            highlightClips: Self.highlightClipsProvider(match: match, content: content),
            titleCards: titleCards
        )
        let result = plan.result
        diagnostics = Self.diagnostics(for: plan, videoCount: urls.count)

        // 構築中にキャンセルされていたらここで脱出
        // （build自体は中断できないため、セッション生成前の早期チェックで対応）
        if isCancelled {
            throw ExportError.cancelled
        }

        let videoSize = result.videoSize

        // Export
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("OverScore_\(UUID().uuidString)")
            .appendingPathExtension("mp4")

        if match.skipOverlay && !addWatermark && titleCards.isEmpty {
            guard let session = AVAssetExportSession(
                asset: result.composition,
                presetName: plan.presetName
            ) else {
                throw ExportError.exportSessionCreationFailed
            }

            if !plan.isPassthrough {
                session.videoComposition = VideoCompositionBuilder.makeVideoCompositionWithoutOverlay(result: result)
            }
            session.outputURL = outputURL
            session.outputFileType = .mp4

            self.exportSession = session
            startProgressMonitoring(session: session)

            await session.export()

            progressTimer?.invalidate()
            progressTimer = nil

            switch session.status {
            case .completed:
                return outputURL
            case .cancelled:
                throw ExportError.cancelled
            case .failed:
                recordSessionError(session.error)
                throw ExportError.exportFailed(session.error?.localizedDescription ?? "Unknown error")
            default:
                throw ExportError.exportFailed("Unexpected status: \(session.status.rawValue)")
            }
        }

        // レイヤー合成あり（スコアボード・タイトルカード・ウォーターマークのいずれか）
        let parentLayer = CALayer()
        parentLayer.frame = CGRect(origin: .zero, size: videoSize)
        parentLayer.isGeometryFlipped = true

        let videoLayer = CALayer()
        videoLayer.frame = CGRect(origin: .zero, size: videoSize)
        parentLayer.addSublayer(videoLayer)

        if !match.skipOverlay {
            if let clips = plan.clips, let sourceDuration = plan.sourceDuration {
                parentLayer.addSublayer(Self.makeHighlightScoreboardLayer(
                    match: match,
                    videoSize: videoSize,
                    sourceDuration: sourceDuration.seconds,
                    highlightDuration: result.duration.seconds,
                    clips: clips
                ))
            } else {
                parentLayer.addSublayer(Self.makeScoreboardLayer(
                    match: match,
                    videoSize: videoSize,
                    videoDuration: result.duration.seconds
                ))
            }
        }
        // カードは不透明で、その間はスコアボードを隠す（ウォーターマークはカードの上に出す）
        let totalDuration = result.duration.seconds
        let accentColor = match.scoreboardStyle.homeTeamColor.map { UIColor($0).cgColor }
        if let lines = titleCards.opening {
            parentLayer.addSublayer(TitleCardLayerBuilder.buildLayer(
                lines: lines,
                position: .opening,
                videoSize: videoSize,
                range: 0...titleCards.openingDuration,
                totalDuration: totalDuration,
                accentColor: accentColor
            ))
        }
        if let lines = titleCards.ending {
            parentLayer.addSublayer(TitleCardLayerBuilder.buildLayer(
                lines: lines,
                position: .ending,
                videoSize: videoSize,
                range: max(0, totalDuration - titleCards.endingDuration)...totalDuration,
                totalDuration: totalDuration,
                accentColor: accentColor
            ))
        }
        if addWatermark {
            parentLayer.addSublayer(WatermarkLayerBuilder.buildLayer(videoSize: videoSize))
        }

        let videoComposition = VideoCompositionBuilder.makeVideoComposition(
            result: result,
            videoLayer: videoLayer,
            parentLayer: parentLayer
        )

        guard let session = AVAssetExportSession(
            asset: result.composition,
            presetName: plan.presetName
        ) else {
            throw ExportError.exportSessionCreationFailed
        }

        session.videoComposition = videoComposition
        session.outputURL = outputURL
        session.outputFileType = .mp4

        self.exportSession = session

        // Start progress monitoring
        startProgressMonitoring(session: session)

        await session.export()

        progressTimer?.invalidate()
        progressTimer = nil

        switch session.status {
        case .completed:
            return outputURL
        case .cancelled:
            throw ExportError.cancelled
        case .failed:
            recordSessionError(session.error)
            throw ExportError.exportFailed(session.error?.localizedDescription ?? "Unknown error")
        default:
            throw ExportError.exportFailed("Unexpected status: \(session.status.rawValue)")
        }
    }

    /// 失敗の理由（ドメインとコード。下位のエラーがあればそれも）を diagnostics に残す
    private func recordSessionError(_ error: Error?) {
        guard let error = error as NSError? else { return }
        var summary = "\(error.domain):\(error.code)"
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            summary += "/\(underlying.domain):\(underlying.code)"
        }
        diagnostics["error"] = summary
    }

    /// 書き出しの条件を Analytics に送れる形にまとめる（個人を特定できる値は入れない）
    private static func diagnostics(for plan: ExportPlan, videoCount: Int) -> [String: String] {
        let size = plan.renderSize
        var values = [
            "stage": "export",
            "videoCount": String(videoCount),
            // 短辺（1080 / 2160 など）
            "resolution": String(Int(min(size.width, size.height).rounded())),
            "frameRate": String(Int(plan.frameRate.rounded())),
            "preset": plan.presetName.replacingOccurrences(of: "AVAssetExportPreset", with: ""),
            "outputMinutes": String(Int((plan.result.duration.seconds / 60).rounded())),
        ]
        if let clips = plan.clips {
            values["clipCount"] = String(clips.count)
        }
        if let sourceDuration = plan.sourceDuration {
            values["sourceMinutes"] = String(Int((sourceDuration.seconds / 60).rounded()))
        }
        return values
    }

    static func highlightClipsProvider(match: Match, content: Content) -> ((TimeInterval) -> [HighlightClip])? {
        guard case .highlight(let isPro) = content else { return nil }
        return { duration in match.highlightClips(videoDuration: duration, isPro: isPro) }
    }

    /// ハイライト用のスコアボード。
    /// 試合全体の時間軸で作ったスコアボードを区間ごとに用意し、timeOffset で区間の元の時刻に合わせて、
    /// その区間の間だけ表示する。得点・タイマーなどは元の時刻どおりの状態になる。
    private static func makeHighlightScoreboardLayer(
        match: Match,
        videoSize: CGSize,
        sourceDuration: TimeInterval,
        highlightDuration: TimeInterval,
        clips: [HighlightClip]
    ) -> CALayer {
        let container = CALayer()
        container.frame = CGRect(origin: .zero, size: videoSize)

        for clip in clips {
            let visibility = CALayer()
            visibility.frame = container.bounds
            visibility.opacity = 0

            let show = CAKeyframeAnimation(keyPath: "opacity")
            show.values = [0, 1, 0, 0]
            show.keyTimes = [
                0,
                NSNumber(value: clip.destStart / highlightDuration),
                NSNumber(value: min(clip.destEnd / highlightDuration, 1)),
                1,
            ]
            show.calculationMode = .discrete
            show.duration = highlightDuration
            show.beginTime = AVCoreAnimationBeginTimeAtZero
            show.isRemovedOnCompletion = false
            show.fillMode = .both
            visibility.add(show, forKey: "highlightClipVisibility")

            let scoreboard = makeScoreboardLayer(match: match, videoSize: videoSize, videoDuration: sourceDuration)
            // レイヤーの時刻 = ハイライト内の時刻 + (元の開始時刻 - ハイライト内の開始時刻)
            scoreboard.timeOffset = clip.sourceStart - clip.destStart
            visibility.addSublayer(scoreboard)

            container.addSublayer(visibility)
        }
        return container
    }

    private static func makeScoreboardLayer(match: Match, videoSize: CGSize, videoDuration: TimeInterval) -> CALayer {
        let style = match.scoreboardStyle
        let config = ScoreboardLayerBuilder.Config(
            homeTeamName: match.homeTeamName,
            awayTeamName: match.awayTeamName,
            events: match.sortedEvents,
            style: style,
            videoSize: videoSize,
            videoDuration: videoDuration,
            timerSegments: match.timerSegments,
            homeTeamColor: style.homeTeamColor.flatMap { UIColor($0).cgColor },
            awayTeamColor: style.awayTeamColor.flatMap { UIColor($0).cgColor },
            matchInfo: match.matchInfo,
            pkKicks: match.pkKicks,
            penaltyTimers: match.penaltyTimers,
            timeouts: match.timeouts
        )

        return ScoreboardLayerBuilder.buildOverlayLayer(config: config)
    }

    // MARK: - Background Task

    private func beginBackgroundTask() {
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "OverScoreExport") { [weak self] in
            // 期限切れ時はキャンセルせずバックグラウンドタスクのみ終了
            // AVAssetExportSessionはシステムレベルで継続される
            self?.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskID)
        backgroundTaskID = .invalid
    }

    private func startProgressMonitoring(session: AVAssetExportSession) {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            let currentProgress = session.progress
            Task { @MainActor in
                self?.progress = currentProgress
            }
        }
    }
}
