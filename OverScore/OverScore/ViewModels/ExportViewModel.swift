import AVFoundation
import Photos
import StoreKit
import UIKit

@MainActor
@Observable
final class ExportViewModel {
    let match: Match
    /// ハイライトを書き出すか（false なら試合全体）
    let isHighlight: Bool
    let exportService = VideoExportService()

    var showShareSheet = false
    var savedToPhotos = false
    var saveError: String?

    /// 確認画面に表示する出力の見込み
    struct OutputPreview {
        let renderSize: CGSize
        let frameRate: Double
        /// 見積もれなかった場合は nil
        let estimatedFileSize: Int64?
        /// 書き出す動画の長さ（秒）
        let duration: TimeInterval
    }

    private(set) var outputPreview: OutputPreview?
    private(set) var isLoadingOutputPreview = false
    /// 見積もりの条件（Pro になった・フェードを切り替えたら見積もり直す）
    struct OutputOptions: Equatable, Hashable {
        let addWatermark: Bool
        let fadeTransitions: Bool
    }

    /// outputPreview をどの条件で見積もったか
    private var outputPreviewOptions: OutputOptions?

    /// 最後に開始した書き出しにウォーターマークを入れたか
    private(set) var exportedWithWatermark = false

    /// Pro 案内で並べる、書き出した動画の右下（ロゴあり・なし）の比較画像
    struct WatermarkComparison {
        let withLogo: UIImage
        let withoutLogo: UIImage
    }

    /// 最後の書き出し（ウォーターマークあり）から作った比較画像。作れなかった場合は nil
    private(set) var watermarkComparison: WatermarkComparison?
    /// 比較画像つきの Pro 案内を自動で出すタイミングになったら true（表示したら呼び出し元が false に戻す）
    var shouldAutoPresentComparison = false

    /// 無料の書き出し（FreeExportQuota）の何回目に、Pro 案内を自動で出すか。3回目は無料で書き出せる最後の回
    static let autoPresentComparisonCounts: Set<Int> = [1, FreeExportQuota.limit]

    /// 最後の書き出しが、無料で書き出せる最後の回だったか
    private(set) var usedLastFreeExport = false

    init(match: Match, isHighlight: Bool = false) {
        self.match = match
        self.isHighlight = isHighlight
    }

    /// 無料版（ウォーターマークあり）はハイライトの切り出す長さを既定値に固定する
    private func content(addWatermark: Bool) -> VideoExportService.Content {
        isHighlight ? .highlight(isPro: !addWatermark) : .fullMatch
    }

    func loadOutputPreview(options: OutputOptions) async {
        guard outputPreviewOptions != options else { return }
        let addWatermark = options.addWatermark
        // 見積もり中に条件が変わった場合（Pro を購入した等）は、呼び出し元の .task(id:) がキャンセルして呼び直す
        isLoadingOutputPreview = true
        outputPreview = nil

        guard let plan = try? await VideoExportService.makePlan(
            urls: match.videoURLs,
            skipOverlay: match.skipOverlay,
            addWatermark: addWatermark,
            fadeTransitions: options.fadeTransitions,
            highlightClips: VideoExportService.highlightClipsProvider(
                match: match,
                content: content(addWatermark: addWatermark)
            ),
            titleCards: match.activeTitleCards
        ) else {
            if !Task.isCancelled { isLoadingOutputPreview = false }
            return
        }
        let fileSize = await VideoExportService.estimatedFileSize(for: plan)
        guard !Task.isCancelled else { return }
        isLoadingOutputPreview = false
        outputPreviewOptions = options
        outputPreview = OutputPreview(
            renderSize: plan.renderSize,
            frameRate: plan.frameRate,
            estimatedFileSize: fileSize,
            duration: plan.result.duration.seconds
        )
    }

    var progress: Float { exportService.progress }
    var isExporting: Bool { exportService.isExporting }
    var exportedURL: URL? { exportService.exportedURL }
    var exportError: Error? { exportService.error }
    /// 失敗して条件を落としてやり直している場合、何回目のやり直しか（0 なら最初の書き出し）
    var retryAttempt: Int { exportService.retryAttempt }
    /// やり直しを含めた書き出しの最大回数
    var maxAttempts: Int { exportService.maxAttempts }
    /// 条件を落として書き出せた場合、その出力の短辺（元の条件で書き出せた場合は nil）
    var fallbackShortSide: Int? { exportService.completedFallback?.shortSide }
    /// 書き出しを始めてから stallThreshold 秒たっても進捗が 0% のまま
    private(set) var isSlowToStart = false
    private var stallWatchTask: Task<Void, Never>?
    static let stallThreshold: Duration = .seconds(60)

    /// エラーがユーザーによるキャンセルかどうか（失敗表示と区別するため）
    var isCancelledByUser: Bool {
        if case VideoExportService.ExportError.cancelled? = exportError as? VideoExportService.ExportError {
            return true
        }
        return false
    }

    func startExport(addWatermark: Bool, fadeTransitions: Bool) {
        cleanupExportedFile()
        savedToPhotos = false
        saveError = nil
        exportedWithWatermark = addWatermark
        watermarkComparison = nil
        shouldAutoPresentComparison = false
        usedLastFreeExport = false
        ReviewRequester.cancelPendingPrompt()
        startStallWatch()
        Task {
            defer { stopStallWatch() }
            do {
                let url = try await exportService.export(
                    match: match,
                    content: content(addWatermark: addWatermark),
                    addWatermark: addWatermark,
                    fadeTransitions: fadeTransitions
                )
                let duration = (try? await AVURLAsset(url: url).load(.duration))?.seconds ?? 0
                // 無料（ロゴ入り）の書き出しは、成功したときだけ回数に数える
                let freeExportCount = addWatermark ? FreeExportQuota.recordCompletedExport() : nil
                Analytics.exportCompleted(
                    isHighlight: isHighlight,
                    watermark: addWatermark,
                    durationSeconds: duration,
                    freeExportsUsed: freeExportCount.map(String.init) ?? "pro",
                    fallback: exportService.completedFallback?.label,
                    firstError: exportService.diagnostics["firstError"]
                )
                if let freeExportCount {
                    if freeExportCount == FreeExportQuota.limit {
                        usedLastFreeExport = true
                        Analytics.exportLimitReached()
                    }
                    await prepareWatermarkComparison(
                        exportedURL: url,
                        fadeTransitions: fadeTransitions,
                        freeExportCount: freeExportCount
                    )
                }
                // Pro 案内を自動で出す回は評価ダイアログを重ねない。
                // 評価ダイアログは、この動画を共有し終えたか写真に保存した後に出す（shareDidFinish・saveToPhotos）
                ReviewRequester.exportDidSucceed(canPrompt: !shouldAutoPresentComparison)
            } catch {
                // Error is captured in exportService.error
                if !isCancelledByUser {
                    var details = exportService.diagnostics
                    details["error"] = errorSummary(error)
                    Analytics.exportFailed(isHighlight: isHighlight, details: details)
                }
            }
        }
    }

    // MARK: - Pro 案内の比較画像

    private func prepareWatermarkComparison(exportedURL: URL, fadeTransitions: Bool, freeExportCount count: Int) async {
        guard let comparison = await makeWatermarkComparison(exportedURL: exportedURL, fadeTransitions: fadeTransitions),
              exportedURL == exportService.exportedURL else { return }
        watermarkComparison = comparison
        if Self.autoPresentComparisonCounts.contains(count) {
            shouldAutoPresentComparison = true
        }
    }

    /// 書き出した動画の1フレームから、ロゴあり・なしの比較画像を作る。
    /// ロゴなしの方は、同じ時刻のオーバーレイなしのフレームでロゴの部分だけを差し替えて作る
    private func makeWatermarkComparison(exportedURL: URL, fadeTransitions: Bool) async -> WatermarkComparison? {
        let exportedAsset = AVURLAsset(url: exportedURL)
        guard let duration = try? await exportedAsset.load(.duration), duration.seconds > 0 else { return nil }
        // 冒頭・切り替わりのフェードを避けて、1/3 あたりの場面を使う
        let time = CMTime(seconds: duration.seconds / 3, preferredTimescale: 600)

        let exportedGenerator = AVAssetImageGenerator(asset: exportedAsset)
        exportedGenerator.appliesPreferredTrackTransform = true
        guard let withLogo = await Self.frame(from: exportedGenerator, at: time) else { return nil }

        guard let plan = try? await VideoExportService.makePlan(
            urls: match.videoURLs,
            skipOverlay: match.skipOverlay,
            addWatermark: false,
            fadeTransitions: fadeTransitions,
            highlightClips: VideoExportService.highlightClipsProvider(
                match: match,
                content: content(addWatermark: true)
            ),
            titleCards: match.activeTitleCards
        ) else { return nil }
        let cleanGenerator = AVAssetImageGenerator(asset: plan.result.composition)
        cleanGenerator.videoComposition = VideoCompositionBuilder.makeVideoCompositionWithoutOverlay(result: plan.result)
        guard let clean = await Self.frame(from: cleanGenerator, at: time) else { return nil }

        return Self.makeComparison(withLogo: withLogo, clean: clean)
    }

    private static func frame(from generator: AVAssetImageGenerator, at time: CMTime) async -> UIImage? {
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return await withCheckedContinuation { continuation in
            generator.generateCGImageAsynchronously(for: time) { cgImage, _, _ in
                continuation.resume(returning: cgImage.map { UIImage(cgImage: $0) })
            }
        }
    }

    private static func makeComparison(withLogo: UIImage, clean: UIImage) -> WatermarkComparison? {
        guard let logoImage = withLogo.cgImage, let cleanImage = clean.cgImage,
              logoImage.width == cleanImage.width, logoImage.height == cleanImage.height else { return nil }
        let size = CGSize(width: logoImage.width, height: logoImage.height)
        let badge = WatermarkLayerBuilder.metrics(videoSize: size).badgeFrame

        // ロゴが見分けられるよう、右下を動画と同じ縦横比で切り出す
        let cropWidth = min(size.width, max(badge.width * 2.2, size.width * 0.45))
        let cropHeight = cropWidth * size.height / size.width
        let cropRect = CGRect(
            x: size.width - cropWidth,
            y: size.height - cropHeight,
            width: cropWidth,
            height: cropHeight
        ).integral
        guard let logoCrop = logoImage.cropping(to: cropRect) else { return nil }

        let patchRect = badge.insetBy(dx: -2, dy: -2).integral
        guard let cleanPatch = cleanImage.cropping(to: patchRect) else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: cropRect.size, format: format)
        let withoutLogo = renderer.image { _ in
            UIImage(cgImage: logoCrop).draw(at: .zero)
            UIImage(cgImage: cleanPatch).draw(in: patchRect.offsetBy(dx: -cropRect.minX, dy: -cropRect.minY))
        }
        return WatermarkComparison(withLogo: UIImage(cgImage: logoCrop), withoutLogo: withoutLogo)
    }

    // MARK: - 進捗が 0% のまま進まないとき

    /// 一定時間 0% のままなら案内を出し、条件を Analytics に1度だけ送る
    private func startStallWatch() {
        stopStallWatch()
        stallWatchTask = Task { [weak self] in
            try? await Task.sleep(for: Self.stallThreshold)
            guard !Task.isCancelled, let self, self.isExporting, self.progress == 0 else { return }
            self.isSlowToStart = true
            Analytics.exportStalled(isHighlight: self.isHighlight, details: self.exportService.diagnostics)
        }
    }

    private func stopStallWatch() {
        stallWatchTask?.cancel()
        stallWatchTask = nil
        isSlowToStart = false
    }

    /// 失敗の理由を集計しやすい短い形にする（書き出しの失敗は VideoExportService が残したドメインとコード）
    private func errorSummary(_ error: Error) -> String {
        if let recorded = exportService.diagnostics["error"] { return recorded }
        guard let exportError = error as? VideoExportService.ExportError else {
            let nsError = error as NSError
            return "\(nsError.domain):\(nsError.code)"
        }
        switch exportError {
        case .noVideoTrack: return "noVideoTrack"
        case .exportSessionCreationFailed: return "sessionCreationFailed"
        case .exportFailed: return "exportFailed"
        case .cancelled: return "cancelled"
        case .noHighlightClips: return "noHighlightClips"
        case .interrupted: return "interrupted"
        }
    }

    /// 共有シートを閉じたとき。共有し終えた場合だけ評価のお願いに進む
    /// - Parameter activityType: 共有先（LINE・メッセージなど）。どこに共有されているかの集計用
    func shareDidFinish(activityType: UIActivity.ActivityType?, completed: Bool) {
        guard completed else { return }
        Analytics.exportShared(isHighlight: isHighlight, activityType: activityType?.rawValue)
        ReviewRequester.userFinishedWithVideo()
    }

    func cancelExport() {
        exportService.cancel()
    }

    func cleanupExportedFile() {
        exportService.cleanupExportedFile()
    }

    func saveToPhotos() {
        guard let url = exportedURL else { return }
        saveError = nil

        Task {
            do {
                try await PhotoLibrarySaver.save(videoAt: url)
                savedToPhotos = true
                Analytics.exportSavedToPhotos(isHighlight: isHighlight)
                ReviewRequester.userFinishedWithVideo()
            } catch PhotoLibrarySaver.SaveError.notAuthorized {
                saveError = String(localized: "写真ライブラリへのアクセスが許可されていません。設定アプリから許可してください。")
            } catch {
                saveError = error.localizedDescription
            }
        }
    }
}

// Nonisolated helper to avoid @MainActor leaking into PHPhotoLibrary's @Sendable closure
private enum PhotoLibrarySaver {
    enum SaveError: LocalizedError {
        case notAuthorized

        var errorDescription: String? {
            String(localized: "写真ライブラリへのアクセスが許可されていません")
        }
    }

    static func save(videoAt url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw SaveError.notAuthorized
        }

        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }
}

/// 書き出しに成功した回数に応じて、App Store の評価ダイアログを出す。
///
/// 成功した書き出しが2回・5回、その後は15回・25回…と10回ごとに達したら、評価をお願いできる状態にする（キャンセル・失敗は数えない）。
/// 実際に出すのは、その動画を共有し終えたか写真に保存した後（`userFinishedWithVideo()`）。
/// 書き出し完了の直後に出すと、共有シートと重なったり、動画を見る前に聞いてしまうため。
///
/// ほかに次の場合は出さない。
/// - 同じバージョンで一度出した（10回ごとの分は、アップデート後にもう一度評価してもらうため）
/// - 前に出してから14日たっていない（HIG: 評価のお願いは少なくとも1〜2週間あける）
/// - 同じ日に比較つきの Pro 案内を自動で出した（お願いが続かないように）
///
/// 実際に表示するかどうか・年3回までの制限はシステムが決める。表示されたかはアプリから分からないので、呼んだ記録で判断する。
/// 自前の「気に入りましたか？」などの前置きは出さない（レビュー誘導の規約対策）。
@MainActor
enum ReviewRequester {
    /// 共有シートや写真の保存が終わってから出す
    static let delay: Duration = .seconds(1.5)
    /// 前回のお願いから最低限あける日数
    nonisolated static let minimumDaysBetweenPrompts = 14

    private enum Keys {
        static let successCount = "review.exportSuccessCount"
        static let lastPromptedVersion = "review.lastPromptedVersion"
        static let lastPromptedCount = "review.lastPromptedCount"
        static let lastPromptedDate = "review.lastPromptedDate"
        static let lastUpsellAutoPresentedDate = "review.lastUpsellAutoPresentedDate"
    }

    /// 書き出しに成功し、評価をお願いできる状態になっている（まだ共有・保存していない）
    private static var isPromptPending = false

    /// 書き出しに成功したときに呼ぶ。回数を数え、条件を満たせば評価をお願いできる状態にする
    /// - Parameter canPrompt: false なら回数だけ数えて評価ダイアログは出さない
    static func exportDidSucceed(canPrompt: Bool = true) {
        let defaults = UserDefaults.standard
        let count = defaults.integer(forKey: Keys.successCount) + 1
        defaults.set(count, forKey: Keys.successCount)

        let lastDate = defaults.object(forKey: Keys.lastPromptedDate) as? Date
        let upsellDate = defaults.object(forKey: Keys.lastUpsellAutoPresentedDate) as? Date
        isPromptPending = canPrompt && shouldPrompt(
            successCount: count,
            lastPromptedCount: defaults.integer(forKey: Keys.lastPromptedCount),
            currentVersion: currentVersion,
            lastPromptedVersion: defaults.string(forKey: Keys.lastPromptedVersion),
            lastPromptedDate: lastDate,
            lastUpsellAutoPresentedDate: upsellDate,
            now: Date()
        )
    }

    /// 書き出しを始め直したときに呼ぶ（前の動画のお願いを持ち越さない）
    static func cancelPendingPrompt() {
        isPromptPending = false
    }

    /// 比較つきの Pro 案内を自動で出したときに呼ぶ。同じ日は評価のお願いを出さない
    static func upsellDidAutoPresent() {
        UserDefaults.standard.set(Date(), forKey: Keys.lastUpsellAutoPresentedDate)
        isPromptPending = false
    }

    /// 書き出した動画を共有し終えた・写真に保存したときに呼ぶ。お願いできる状態なら評価ダイアログを出す
    static func userFinishedWithVideo() {
        guard isPromptPending else { return }
        isPromptPending = false

        let version = currentVersion
        let count = UserDefaults.standard.integer(forKey: Keys.successCount)
        Task {
            try? await Task.sleep(for: delay)
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) else { return }
            AppStore.requestReview(in: scene)
            let defaults = UserDefaults.standard
            defaults.set(version, forKey: Keys.lastPromptedVersion)
            defaults.set(count, forKey: Keys.lastPromptedCount)
            defaults.set(Date(), forKey: Keys.lastPromptedDate)
            Analytics.reviewRequested(exportCount: count)
        }
    }

    private static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    /// 前回お願いした回数の次に、お願いする回数（2 → 5 → 15 → 25 …）
    nonisolated static func nextPromptCount(after lastPromptedCount: Int) -> Int {
        if lastPromptedCount < 2 { return 2 }
        if lastPromptedCount < 5 { return 5 }
        // 15, 25, 35 … のうち lastPromptedCount より大きい最小の値
        return (lastPromptedCount + 5) / 10 * 10 + 5
    }

    nonisolated static func shouldPrompt(
        successCount: Int,
        lastPromptedCount: Int,
        currentVersion: String,
        lastPromptedVersion: String?,
        lastPromptedDate: Date?,
        lastUpsellAutoPresentedDate: Date?,
        now: Date,
        calendar: Calendar = .current
    ) -> Bool {
        guard successCount >= nextPromptCount(after: lastPromptedCount),
              lastPromptedVersion != currentVersion else { return false }
        if let lastPromptedDate,
           now.timeIntervalSince(lastPromptedDate) < TimeInterval(minimumDaysBetweenPrompts * 24 * 60 * 60) {
            return false
        }
        if let lastUpsellAutoPresentedDate, calendar.isDate(lastUpsellAutoPresentedDate, inSameDayAs: now) {
            return false
        }
        return true
    }
}
