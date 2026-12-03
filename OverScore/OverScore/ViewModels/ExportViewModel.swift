import Foundation
import Photos

@MainActor
@Observable
final class ExportViewModel {
    let match: Match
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
    }

    private(set) var outputPreview: OutputPreview?
    private(set) var isLoadingOutputPreview = false
    /// outputPreview をどちらの条件で見積もったか（Pro になったら見積もり直す）
    private var outputPreviewHasWatermark: Bool?

    /// 最後に開始した書き出しにウォーターマークを入れたか
    private(set) var exportedWithWatermark = false

    init(match: Match) {
        self.match = match
    }

    func loadOutputPreview(addWatermark: Bool) async {
        guard outputPreviewHasWatermark != addWatermark else { return }
        // 見積もり中に条件が変わった場合（Pro を購入した等）は、呼び出し元の .task(id:) がキャンセルして呼び直す
        isLoadingOutputPreview = true
        outputPreview = nil

        guard let plan = try? await VideoExportService.makePlan(
            urls: match.videoURLs,
            skipOverlay: match.skipOverlay,
            addWatermark: addWatermark
        ) else {
            if !Task.isCancelled { isLoadingOutputPreview = false }
            return
        }
        let fileSize = await VideoExportService.estimatedFileSize(for: plan)
        guard !Task.isCancelled else { return }
        isLoadingOutputPreview = false
        outputPreviewHasWatermark = addWatermark
        outputPreview = OutputPreview(
            renderSize: plan.renderSize,
            frameRate: plan.frameRate,
            estimatedFileSize: fileSize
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

    func startExport(addWatermark: Bool) {
        cleanupExportedFile()
        savedToPhotos = false
        saveError = nil
        exportedWithWatermark = addWatermark
        Task {
            do {
                _ = try await exportService.export(match: match, addWatermark: addWatermark)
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
