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

    /// ウォーターマークありで書き出した回数。この回数目に Pro 案内を自動で出す
    static let autoPresentComparisonCounts: Set<Int> = [1, 3]
    private static let watermarkedExportCountKey = "export.watermarkedExportCount"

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
                Analytics.exportCompleted(
                    isHighlight: isHighlight,
                    watermark: addWatermark,
                    durationSeconds: duration,
                    fallback: exportService.completedFallback?.label,
                    firstError: exportService.diagnostics["firstError"]
                )
                if addWatermark {
                    await prepareWatermarkComparison(exportedURL: url, fadeTransitions: fadeTransitions)
                }
                // Pro 案内を自動で出す回は評価ダイアログを重ねない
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

    private func prepareWatermarkComparison(exportedURL: URL, fadeTransitions: Bool) async {
        let defaults = UserDefaults.standard
        let count = defaults.integer(forKey: Self.watermarkedExportCountKey) + 1
        defaults.set(count, forKey: Self.watermarkedExportCountKey)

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
/// 成功した書き出しの2回目・5回目、その後は15回目・25回目…と10回ごとに出す（キャンセル・失敗は数えない）。
/// 同じバージョンでは1回まで。10回ごとの分は、アップデート後にもう一度評価してもらうため。実際に表示するかどうか・年3回までの制限はシステムが決める。
/// 自前の「気に入りましたか？」などの前置きは出さない（レビュー誘導の規約対策）。
@MainActor
enum ReviewRequester {
    /// 完了画面が表示されてから出す
    static let delay: Duration = .seconds(1.5)

    private enum Keys {
        static let successCount = "review.exportSuccessCount"
        static let lastPromptedVersion = "review.lastPromptedVersion"
    }

    /// - Parameter canPrompt: false なら回数だけ数えて評価ダイアログは出さない
    static func exportDidSucceed(canPrompt: Bool = true) {
        let defaults = UserDefaults.standard
        let count = defaults.integer(forKey: Keys.successCount) + 1
        defaults.set(count, forKey: Keys.successCount)

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        guard canPrompt, shouldPrompt(successCount: count, currentVersion: version,
                           lastPromptedVersion: defaults.string(forKey: Keys.lastPromptedVersion)) else { return }

        Task {
            try? await Task.sleep(for: delay)
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) else { return }
            AppStore.requestReview(in: scene)
            UserDefaults.standard.set(version, forKey: Keys.lastPromptedVersion)
        }
    }

    nonisolated static func shouldPrompt(successCount: Int, currentVersion: String, lastPromptedVersion: String?) -> Bool {
        let isPromptCount = successCount == 2 || successCount == 5 || (successCount > 5 && successCount % 10 == 5)
        return isPromptCount && lastPromptedVersion != currentVersion
    }
}
