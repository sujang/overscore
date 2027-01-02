import SwiftUI
import AVKit

struct ExportView: View {
    @Environment(Router.self) private var router
    @Environment(EntitlementStore.self) private var entitlements
    let match: Match
    /// ハイライトを書き出すか（false なら試合全体）
    var isHighlight: Bool = false
    @State private var viewModel: ExportViewModel?
    @State private var player: AVPlayer?
    @State private var videoAspectRatio: CGFloat = 16.0 / 9.0
    @State private var hasStarted = false
    @State private var showPaywall = false
    /// 書き出し後の Pro 案内（ロゴあり・なしの比較）。値は「今はこのまま◯◯」の操作。
    /// sheet(item:) で渡し、表示した時点の操作を確実に使う（isPresented だと前の値が残ることがある）
    @State private var comparisonSheetAction: ProComparisonSheet.ContinueAction?
    /// 比較シートで「今はこのまま◯◯」を選んだとき、シートを閉じた後に続ける操作
    @State private var actionAfterComparison: ProComparisonSheet.ContinueAction?
    /// 比較シートを自動で出す回で、まだ出していない（最初の共有・保存のタップで出す）
    @State private var comparisonPendingUntilShareOrSave = false
    /// 無料の書き出しを使い切ったときの購入画面
    @State private var showExportLimitPaywall = false
    /// 無料の書き出しの上限で止めた書き出し。Pro になったら購入画面を閉じた後に始める
    @State private var exportAfterLimitPaywall: ExportViewModel?
    /// 別売りデザインの購入画面
    @State private var showDesignPurchase = false
    /// 購入画面を閉じた後に始める書き出し
    @State private var exportAfterDesignPurchase: (vm: ExportViewModel, addWatermark: Bool)?
    /// 購入画面で「標準のデザインで書き出す」を選んだ
    @State private var useStandardTheme = false
    /// 動画の切り替わりにブラックフェードを入れる（次回以降も同じ設定を使う）
    @AppStorage("exportFadeTransitions") private var fadeTransitions = true

    /// 無料版はウォーターマークを入れて書き出す
    private var addWatermark: Bool { !entitlements.isPro }

    /// 切り替わりがある書き出しか（複数の動画、またはハイライト）
    private var hasTransitions: Bool { isHighlight || match.videoURLs.count > 1 }

    private var outputOptions: ExportViewModel.OutputOptions {
        .init(addWatermark: addWatermark, fadeTransitions: hasTransitions && fadeTransitions)
    }

    /// 購入していない別売りデザインが動画に入るか
    private var needsDesignPurchase: Bool {
        let style = match.scoreboardStyle
        guard !match.skipOverlay, !entitlements.canUse(style.theme) else { return false }
        return style.showTeamsSection || !(match.matchInfo ?? "").isEmpty
    }

    private func startExport(vm: ExportViewModel, addWatermark: Bool) {
        // 無料版は、成功した書き出しが FreeExportQuota.limit 回に達したら購入を求める
        if addWatermark && !entitlements.isPro && FreeExportQuota.isExhausted {
            Task {
                // 有料版の購入者特典を起動直後に判定しきれていない場合に備えて、止める前に確かめ直す
                await entitlements.refreshLegacyPurchase()
                if entitlements.isPro {
                    startExport(vm: vm, addWatermark: false)
                } else {
                    exportAfterLimitPaywall = vm
                    showExportLimitPaywall = true
                }
            }
            return
        }
        if needsDesignPurchase {
            exportAfterDesignPurchase = (vm, addWatermark)
            useStandardTheme = false
            showDesignPurchase = true
            return
        }
        hasStarted = true
        comparisonPendingUntilShareOrSave = false
        vm.startExport(addWatermark: addWatermark, fadeTransitions: hasTransitions && fadeTransitions)
    }

    var body: some View {
        Group {
            if let vm = viewModel {
                if hasStarted {
                    exportContent(vm: vm)
                } else {
                    confirmationView(vm: vm)
                }
            } else {
                ProgressView("準備中...")
                    .task { prepareViewModel() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(isHighlight ? String(localized: "ハイライトのエクスポート") : String(localized: "エクスポート"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("一覧", systemImage: "chevron.left") {
                    viewModel?.cleanupExportedFile()
                    router.popToRoot()
                }
            }
        }
        .navigationBarBackButtonHidden(true)
        .task {
            if let url = match.videoURLs.first,
               let size = await ThumbnailGenerator.videoSize(for: url) {
                videoAspectRatio = size.width / size.height
            }
        }
        .onDisappear {
            player?.pause()
        }
        .sheet(isPresented: $showPaywall) {
            ProPaywallView(trigger: .watermark)
        }
        .sheet(isPresented: $showExportLimitPaywall, onDismiss: {
            // Pro になっていれば、止めていた書き出しをロゴなしで始める。何もせず閉じたら元の画面のまま
            guard let vm = exportAfterLimitPaywall else { return }
            exportAfterLimitPaywall = nil
            if entitlements.isPro {
                startExport(vm: vm, addWatermark: false)
            }
        }) {
            ProPaywallView(trigger: .exportLimit)
        }
        .sheet(isPresented: $showDesignPurchase, onDismiss: designPurchaseDidClose) {
            DesignPurchaseSheet(theme: match.scoreboardStyle.theme, trigger: .export) {
                useStandardTheme = true
            }
        }
    }

    /// 購入したか標準のデザインを選んでいたら、止めていた書き出しを始める。何もせず閉じたら元の画面のまま
    private func designPurchaseDidClose() {
        guard let pending = exportAfterDesignPurchase else { return }
        exportAfterDesignPurchase = nil
        if useStandardTheme {
            useStandardTheme = false
            var style = match.scoreboardStyle
            style.theme = .dark
            match.scoreboardStyle = style
        }
        guard !needsDesignPurchase else { return }
        startExport(vm: pending.vm, addWatermark: pending.addWatermark)
    }

    private func confirmationView(vm: ExportViewModel) -> some View {
        scrollableScreen { _ in
            VStack(spacing: 20) {
                Spacer()

                Image(systemName: "square.and.arrow.up.circle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(Color.accentColor)

                Text("この内容でエクスポートします")
                    .font(.headline)

                VStack(spacing: 10) {
                    summaryRow(label: String(localized: "対戦"), value: "\(match.homeTeamName) \(match.homeScore) - \(match.awayScore) \(match.awayTeamName)")
                    Divider()
                    summaryRow(label: String(localized: "動画"), value: String(localized: "\(match.videoURLs.count)本"))
                    Divider()
                    if isHighlight {
                        summaryRow(label: String(localized: "内容"), value: String(localized: "ハイライト"))
                        Divider()
                    }
                    summaryRow(label: String(localized: "スコアボード"), value: match.skipOverlay ? String(localized: "なし（動画のみ結合）") : String(localized: "あり"))
                    Divider()
                    noLogoToggleRow
                    Divider()
                    if !entitlements.isPro {
                        summaryRow(label: String(localized: "無料の書き出し"), value: freeExportsLeftText)
                        Divider()
                    }
                    if hasTransitions {
                        Toggle(isOn: $fadeTransitions) {
                            Text(isHighlight ? String(localized: "場面の切り替わりをフェード") : String(localized: "動画の切り替わりをフェード"))
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        Divider()
                    }
                    outputPreviewRows(vm: vm)
                }
                .padding()
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                .frame(maxWidth: 400)

                Button {
                    startExport(vm: vm, addWatermark: addWatermark)
                } label: {
                    Label("エクスポート開始", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: 400)

                Text("書き出しが終わるまでアプリを開いたままにしてください。ほかのアプリに切り替えたり画面をロックしたりすると、中断されることがあります。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 400)

                Spacer()
            }
            .padding()
        }
        // Pro になったら（購入・復元）、またはフェードを切り替えたら見積もり直す
        .task(id: outputOptions) { await vm.loadOutputPreview(options: outputOptions) }
    }

    /// 「あと2回」「使い切りました」
    private var freeExportsLeftText: String {
        let remaining = FreeExportQuota.remaining
        return remaining > 0
            ? String(localized: "あと\(remaining)回")
            : String(localized: "使い切りました（次は Pro が必要です）")
    }

    /// 「ロゴを入れない（Pro）」。無料版でオンにしようとすると購入画面を開く。
    /// Pro になれば addWatermark が変わるので、その場でオンに切り替わる
    private var noLogoToggleRow: some View {
        Toggle(isOn: Binding(
            get: { !addWatermark },
            set: { newValue in
                if newValue && !entitlements.isPro {
                    showPaywall = true
                }
            }
        )) {
            HStack(spacing: 6) {
                Text("ロゴを入れない")
                    .foregroundStyle(.secondary)
                Text("PRO")
                    .font(.caption2.bold())
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.yellow))
                    .foregroundStyle(.black)
            }
        }
        .font(.subheadline)
        // Pro はロゴなしで固定（ロゴを入れる理由がないため切り替えさせない）
        .disabled(entitlements.isPro)
    }

    /// 比較シートを出す。どの入口から出しても、B の「共有・保存のタップ時に出す」分はこれで済んだことにする
    private func presentComparison(continueAction: ProComparisonSheet.ContinueAction) {
        comparisonPendingUntilShareOrSave = false
        actionAfterComparison = nil
        comparisonSheetAction = continueAction
    }

    /// 比較シートを自動で出す（最初の共有・保存のタップ時）。出した日は評価のお願いを出さない
    private func autoPresentComparison(continueAction: ProComparisonSheet.ContinueAction) {
        presentComparison(continueAction: continueAction)
        ReviewRequester.upsellDidAutoPresent()
    }

    /// 共有・保存の前に比較シートを挟むか
    private func shouldPresentComparisonBeforeShareOrSave(vm: ExportViewModel) -> Bool {
        comparisonPendingUntilShareOrSave && !entitlements.isPro && vm.watermarkComparison != nil
    }

    /// Pro を購入した後、ロゴなしで書き出し直す
    private func reexportWithoutWatermark(vm: ExportViewModel) {
        player?.pause()
        player = nil
        startExport(vm: vm, addWatermark: false)
    }

    /// 書き出し完了後の案内。ウォーターマーク入りの仕上がりを見た直後がいちばん Pro の価値が伝わる
    private func watermarkUpsellCard(vm: ExportViewModel) -> some View {
        VStack(spacing: 10) {
            Label("右下に「OverScore」のロゴが入っています", systemImage: "drop.triangle")
                .font(.subheadline.weight(.semibold))
            Text("Pro にすると、この動画をロゴなしですぐに書き出し直せます。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            // 残りの無料の書き出し。3回目（最後）のときは、次から購入が必要なことをはっきり伝える
            if vm.usedLastFreeExport || FreeExportQuota.isExhausted {
                Text("無料で書き出せるのはここまでです。これからも書き出すには OverScore Pro をご利用ください")
                    .font(.caption.weight(.semibold))
                    .multilineTextAlignment(.center)
            } else {
                Text("無料の書き出し：あと\(FreeExportQuota.remaining)回")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button {
                player?.pause()
                // 比較画像ができていれば、ロゴあり・なしを並べた案内を出す
                if vm.watermarkComparison != nil {
                    presentComparison(continueAction: .save)
                } else {
                    showPaywall = true
                }
            } label: {
                Label("Pro でウォーターマークを消す", systemImage: "star.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.yellow)
            .foregroundStyle(.black)
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
        .frame(maxWidth: 400)
    }

    /// エクスポート後の動画の見込み（解像度・FPS・予想サイズ）
    @ViewBuilder
    private func outputPreviewRows(vm: ExportViewModel) -> some View {
        let preview = vm.outputPreview
        let placeholder = vm.isLoadingOutputPreview ? String(localized: "計算中...") : "—"

        summaryRow(
            label: String(localized: "長さ"),
            value: preview.map { TimeFormatting.format(seconds: $0.duration) } ?? placeholder
        )
        Divider()
        summaryRow(
            label: String(localized: "解像度"),
            value: preview.map { "\(Int($0.renderSize.width))×\(Int($0.renderSize.height))" } ?? placeholder
        )
        Divider()
        summaryRow(
            label: String(localized: "フレームレート"),
            value: preview.map { "\($0.frameRate.formatted(.number.precision(.fractionLength(0...2)))) fps" } ?? placeholder
        )
        Divider()
        summaryRow(
            label: String(localized: "ファイルサイズ（予想）"),
            value: preview.map { preview in
                preview.estimatedFileSize.map {
                    String(localized: "約 \(ByteCountFormatter.string(fromByteCount: $0, countStyle: .file))")
                } ?? "—"
            } ?? placeholder
        )
    }

    private func summaryRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    @ViewBuilder
    private func exportContent(vm: ExportViewModel) -> some View {
        scrollableScreen { viewportHeight in
            VStack(spacing: 16) {
                if vm.isExporting {
                    exportingView(vm: vm)
                } else if let url = vm.exportedURL {
                    completedView(vm: vm, url: url, maxVideoHeight: viewportHeight * 0.6)
                } else if vm.isCancelledByUser {
                    cancelledView()
                } else if let error = vm.exportError {
                    errorView(error: error)
                }
            }
            .padding()
        }
        .sheet(isPresented: Binding(
            get: { vm.showShareSheet },
            set: { vm.showShareSheet = $0 }
        )) {
            if let url = vm.exportedURL {
                ShareSheet(items: [url]) { activityType, completed in
                    vm.shareDidFinish(activityType: activityType, completed: completed)
                }
            }
        }
        .sheet(item: $comparisonSheetAction, onDismiss: {
            // 「今はこのまま保存／共有」を選んだら、シートを閉じてから元の操作を続ける
            guard let action = actionAfterComparison else { return }
            actionAfterComparison = nil
            switch action {
            case .save:
                if !vm.savedToPhotos { vm.saveToPhotos() }
            case .share:
                vm.showShareSheet = true
            }
        }) { continueAction in
            if let comparison = vm.watermarkComparison {
                ProComparisonSheet(
                    comparison: comparison,
                    continueAction: continueAction,
                    onContinueFree: { actionAfterComparison = $0 },
                    onBecamePro: { reexportWithoutWatermark(vm: vm) }
                )
            }
        }
        // 無料の書き出しの1回目・3回目は、比較つきの Pro 案内を、最初に「共有」か「写真に保存」を押したときに出す
        // （実験 paywallV3 の B を採用。experiments/conversion/2026-12-15_paywall_v3.md）
        .onChange(of: vm.shouldAutoPresentComparison) { _, shouldPresent in
            guard shouldPresent else { return }
            vm.shouldAutoPresentComparison = false
            guard !entitlements.isPro && vm.exportedURL != nil else { return }
            comparisonPendingUntilShareOrSave = true
        }
    }

    private func exportingView(vm: ExportViewModel) -> some View {
        VStack(spacing: 16) {
            Spacer()

            ProgressView(value: vm.progress) {
                // 進捗0%の間はコンポジション構築中（進捗を取得できない段階）
                Text(vm.progress == 0 ? String(localized: "エクスポートを準備中...") : String(localized: "エクスポート中..."))
                    .font(.headline)
            } currentValueLabel: {
                Text("\(Int(vm.progress * 100))%")
                    .monospacedDigit()
            }
            .progressViewStyle(.linear)
            .frame(maxWidth: 300)

            if vm.retryAttempt > 0 {
                Text("書き出せなかったため、設定を変えてやり直しています（\(vm.retryAttempt + 1)/\(vm.maxAttempts)回目）")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }

            Label("アプリを開いたままお待ちください。ほかのアプリに切り替えたり画面をロックしたりすると中断されることがあります。", systemImage: "iphone")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)

            if vm.isSlowToStart && vm.progress == 0 {
                Text("準備に時間がかかっています。アプリを開いたまましばらくお待ちください。進まない場合はキャンセルして、もう一度お試しください。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }

            Text("\(match.homeTeamName) \(match.homeScore) - \(match.awayScore) \(match.awayTeamName)")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Button("キャンセル", role: .destructive) {
                vm.cancelExport()
            }
            .buttonStyle(.bordered)

            Spacer()
        }
    }

    private func completedView(vm: ExportViewModel, url: URL, maxVideoHeight: CGFloat) -> some View {
        VStack(spacing: 16) {
            if let player {
                // 横向きでも共有・保存ボタンが画面内に残るよう、動画の高さは画面の6割までにする
                VideoPlayer(player: player)
                    .aspectRatio(videoAspectRatio, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .frame(maxHeight: maxVideoHeight)
            }

            Label("エクスポート完了", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(.green)

            if let shortSide = vm.fallbackShortSide {
                Text("元の画質では書き出せなかったため、画質を下げて書き出しました（\(shortSide)p）")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 400)
            }

            HStack(spacing: 16) {
                Button {
                    Analytics.exportShareTapped(isHighlight: isHighlight)
                    if shouldPresentComparisonBeforeShareOrSave(vm: vm) {
                        autoPresentComparison(continueAction: .share)
                    } else {
                        vm.showShareSheet = true
                    }
                } label: {
                    Label("共有", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    if shouldPresentComparisonBeforeShareOrSave(vm: vm) {
                        autoPresentComparison(continueAction: .save)
                    } else {
                        vm.saveToPhotos()
                    }
                } label: {
                    Label(
                        vm.savedToPhotos ? String(localized: "保存済み") : String(localized: "写真に保存"),
                        systemImage: vm.savedToPhotos ? "checkmark" : "photo.on.rectangle"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(vm.savedToPhotos)
            }
            .frame(maxWidth: 400)

            if let saveError = vm.saveError {
                Text(saveError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if vm.exportedWithWatermark {
                if entitlements.isPro {
                    // 書き出した後に Pro を購入した場合
                    Button {
                        reexportWithoutWatermark(vm: vm)
                    } label: {
                        Label("ウォーターマークなしで書き出し直す", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: 400)
                } else {
                    watermarkUpsellCard(vm: vm)
                }
            }

            Spacer(minLength: 0)
        }
        .onAppear {
            player = AVPlayer(url: url)
        }
    }

    /// ユーザーによるキャンセル後の表示（失敗ではないため警告表現を使わない）
    private func cancelledView() -> some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "xmark.circle")
                .font(.largeTitle)
                .foregroundStyle(.secondary)

            Text("エクスポートをキャンセルしました")
                .font(.headline)

            Button("再開する") {
                if let viewModel { startExport(vm: viewModel, addWatermark: addWatermark) }
            }
            .buttonStyle(.borderedProminent)

            Spacer()
        }
    }

    private func errorView(error: Error) -> some View {
        // アプリを離れたことによる中断は、素材の問題ではないことが分かるよう表示を分ける
        let interrupted: Bool = {
            if case VideoExportService.ExportError.interrupted? = error as? VideoExportService.ExportError { return true }
            return false
        }()
        return VStack(spacing: 16) {
            Spacer()

            Image(systemName: interrupted ? "pause.circle.fill" : "exclamationmark.triangle.fill")
                .font(.largeTitle)
                .foregroundStyle(interrupted ? .orange : .red)

            Text(interrupted ? String(localized: "書き出しが中断されました") : String(localized: "エクスポートに失敗しました"))
                .font(.headline)

            Text(error.localizedDescription)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("再試行") {
                if let viewModel { startExport(vm: viewModel, addWatermark: addWatermark) }
            }
            .buttonStyle(.borderedProminent)

            Spacer()
        }
    }

    /// 画面に収まるときは従来どおり中央寄せ、収まらないとき（横向き・iPhone Duo の外側画面など）は縦にスクロールできるようにする
    private func scrollableScreen<Content: View>(
        @ViewBuilder content: @escaping (_ viewportHeight: CGFloat) -> Content
    ) -> some View {
        GeometryReader { geo in
            ScrollView {
                content(geo.size.height)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func prepareViewModel() {
        guard viewModel == nil else { return }
        viewModel = ExportViewModel(match: match, isHighlight: isHighlight)
    }
}
