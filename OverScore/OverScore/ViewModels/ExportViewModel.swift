import Foundation
import Photos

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
            )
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
        Task {
            do {
                _ = try await exportService.export(
                    match: match,
                    content: content(addWatermark: addWatermark),
                    addWatermark: addWatermark,
                    fadeTransitions: fadeTransitions
                )
            } catch {
                // Error is captured in exportService.error
            }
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
