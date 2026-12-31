import SwiftUI
import SwiftData

@main
struct OverScoreApp: App {
    let container: ModelContainer
    @State private var entitlements = EntitlementStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        do {
            container = try ModelContainer(for: Match.self, ScoreEvent.self)
        } catch {
            fatalError("Failed to create ModelContainer: \(error)")
        }

        cleanupOnLaunch()
        Analytics.start()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(entitlements)
        }
        .modelContainer(container)
        .onChange(of: scenePhase) { _, phase in
            // サブスクリプションの期限切れ・更新は Transaction.updates に流れてこないので、
            // アプリに戻ってきたときに購入状況を確かめ直す
            if phase == .active {
                Task { await entitlements.refreshPurchasedProducts() }
            }
        }
    }

    private func cleanupOnLaunch() {
        // エクスポート一時ファイルを削除
        VideoImportService.cleanupTempExportFiles()

        // 孤立した動画ファイルを削除。
        // 使用中の動画を1つでも特定できないときは、使用中の動画を消さないよう何も削除しない
        let context = ModelContext(container)
        if let referencedNames = collectReferencedVideoFileNames(context: context) {
            VideoImportService.cleanupOrphanedVideos(referencedFileNames: referencedNames)
        }

        // 既存の試合からチームプリセットを作成（初回のみ）
        TeamPresetStore.backfillIfNeeded(from: (try? context.fetch(FetchDescriptor<Match>())) ?? [])
    }

    /// 試合と下書きが使っている動画のファイル名。すべてを特定できなければ nil。
    private func collectReferencedVideoFileNames(context: ModelContext) -> Set<String>? {
        guard let matches = try? context.fetch(FetchDescriptor<Match>()),
              // 入力途中の新規試合（下書き）が取り込んだ動画も残す
              var names = MatchDraftStore.referencedVideoFileNames() else { return nil }
        for match in matches {
            guard let matchNames = match.referencedVideoFileNames else { return nil }
            names.formUnion(matchNames)
        }
        return names
    }
}
