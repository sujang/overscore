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
    /// 書き出し後の Pro 案内（ロゴあり・なしの比較）
    @State private var showComparison = false
    /// 動画の切り替わりにブラックフェードを入れる（次回以降も同じ設定を使う）
    @AppStorage("exportFadeTransitions") private var fadeTransitions = true

    /// 無料版はウォーターマークを入れて書き出す
    private var addWatermark: Bool { !entitlements.isPro }

    /// 切り替わりがある書き出しか（複数の動画、またはハイライト）
    private var hasTransitions: Bool { isHighlight || match.videoURLs.count > 1 }

    private var outputOptions: ExportViewModel.OutputOptions {
        .init(addWatermark: addWatermark, fadeTransitions: hasTransitions && fadeTransitions)
    }

    private func startExport(vm: ExportViewModel, addWatermark: Bool) {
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
                    hasStarted = true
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
            Button {
                player?.pause()
                // 比較画像ができていれば、ロゴあり・なしを並べた案内を出す
                if vm.watermarkComparison != nil {
                    showComparison = true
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
        .sheet(isPresented: $showComparison) {
            if let comparison = vm.watermarkComparison {
                ProComparisonSheet(
                    comparison: comparison,
                    onSaveAsIs: { if !vm.savedToPhotos { vm.saveToPhotos() } },
                    onBecamePro: { reexportWithoutWatermark(vm: vm) }
                )
            }
        }
        // 無料版の書き出しの1回目・3回目は、完了後に比較つきの Pro 案内を自動で出す
        .onChange(of: vm.shouldAutoPresentComparison) { _, shouldPresent in
            guard shouldPresent else { return }
            vm.shouldAutoPresentComparison = false
            if !entitlements.isPro && vm.exportedURL != nil {
                showComparison = true
                ReviewRequester.upsellDidAutoPresent()
            }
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
                    vm.showShareSheet = true
                } label: {
                    Label("共有", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    vm.saveToPhotos()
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
