import SwiftUI
import AVFoundation

/// ハイライト作成画面。得点シーンとマーカーの前後をつないだ動画をプレビューし、書き出しへ進む。
struct HighlightEditorView: View {
    @Environment(Router.self) private var router
    @Environment(EntitlementStore.self) private var entitlements
    @Bindable var match: Match

    /// 画面の高さ。横向きや iPhone Duo の小さい外側画面でプレビューが場面一覧を押し出さないよう、プレビューの高さの上限に使う
    @State private var contentHeight: CGFloat = 0
    /// 試合全体のコンポジション（区間の切り出し元）
    @State private var source: VideoCompositionBuilder.Result?
    @State private var loadError: String?
    @State private var playerVM: PlayerViewModel?
    /// プレビュー中のハイライトの区間（playerVM はこれをつないだもの）
    @State private var previewClips: [HighlightClip] = []
    @State private var videoAspectRatio: CGFloat = 16.0 / 9.0
    @State private var showPaywall = false
    @State private var showTitleCardSheet = false

    private var sourceDuration: TimeInterval { source?.duration.seconds ?? 0 }

    private var clips: [HighlightClip] {
        match.highlightClips(videoDuration: sourceDuration, isPro: entitlements.isPro)
    }

    private var moments: [HighlightMoment] {
        HighlightPlanner.moments(for: match, includeScores: match.includesScoresInHighlight)
    }

    /// 書き出す長さ（オープニング・エンディングを含む）
    private var totalDuration: TimeInterval {
        guard let end = clips.last?.destEnd else { return 0 }
        return end + match.activeTitleCards.totalDuration
    }

    var body: some View {
        Group {
            if let loadError {
                ContentUnavailableView("動画を読み込めませんでした", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else if source == nil {
                ProgressView("動画を準備中...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                content
            }
        }
        .navigationTitle("ハイライト作成")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadSource() }
        // 区間が変わったらプレビューを作り直す
        .task(id: source == nil ? nil : clips) { await rebuildPreview() }
        .onDisappear { playerVM?.pause() }
        .sheet(isPresented: $showPaywall) {
            ProPaywallView(trigger: .highlightLength)
        }
        .sheet(isPresented: $showTitleCardSheet) {
            TitleCardSheet(match: match, videoAspectRatio: videoAspectRatio)
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            preview
            List {
                clipLengthSection
                momentsSection
                titleCardSection
            }
            .listStyle(.insetGrouped)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                Text("ハイライトの長さ: \(TimeFormatting.format(seconds: totalDuration))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    playerVM?.pause()
                    router.navigate(to: .highlightExport(match))
                } label: {
                    Label("ハイライトを書き出す", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .disabled(clips.isEmpty)
            }
            .padding()
            .background(.bar)
        }
    }

    // MARK: - Preview

    @ViewBuilder
    private var preview: some View {
        if let playerVM, !previewClips.isEmpty {
            VStack(spacing: 8) {
                ZStack {
                    VideoPlayerView(player: playerVM.player)
                        .background(.black)
                    if !match.skipOverlay {
                        MatchScoreboardOverlay(
                            match: match,
                            time: HighlightPlanner.sourceTime(forHighlightTime: playerVM.currentTime, clips: previewClips),
                            videoAspectRatio: videoAspectRatio
                        )
                    }
                }
                .aspectRatio(videoAspectRatio, contentMode: .fit)
                .frame(maxHeight: contentHeight > 0 ? min(280, contentHeight * 0.4) : 280)

                HStack(spacing: 16) {
                    Button {
                        playerVM.togglePlayback()
                    } label: {
                        Image(systemName: playerVM.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title2)
                    }
                    .accessibilityLabel(playerVM.isPlaying ? "一時停止" : "再生")
                    Slider(
                        value: Binding(
                            get: { playerVM.currentTime },
                            set: { playerVM.seek(to: $0) }
                        ),
                        in: 0...max(playerVM.duration, 0.1)
                    )
                    Text("\(TimeFormatting.format(seconds: playerVM.currentTime)) / \(TimeFormatting.format(seconds: playerVM.duration))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal)
            }
            .padding(.vertical, 8)
        } else {
            ContentUnavailableView {
                Label("ハイライトにする場面がありません", systemImage: "sparkles")
            } description: {
                Text("スコア編集画面の ⭐️ ボタンで、ハイライトにしたい場面にマーカーを付けられます。")
            }
            .frame(maxHeight: 220)
        }
    }

    // MARK: - Settings

    private var clipLengthSection: some View {
        Section {
            if entitlements.isPro {
                Stepper(value: preRollBinding, in: 2...30, step: 1) {
                    LabeledContent("場面の前", value: String(localized: "\(Int(match.highlightSettings.preRoll))秒"))
                }
                Stepper(value: postRollBinding, in: 1...30, step: 1) {
                    LabeledContent("場面の後", value: String(localized: "\(Int(match.highlightSettings.postRoll))秒"))
                }
            } else {
                LabeledContent(
                    "切り出す長さ",
                    value: String(localized: "前\(Int(HighlightSettings.defaultPreRoll))秒・後\(Int(HighlightSettings.defaultPostRoll))秒")
                )
                Button {
                    showPaywall = true
                } label: {
                    Label("Pro で長さを変更", systemImage: "star.circle")
                }
            }
            Toggle("得点シーンを含める", isOn: includeScoresBinding)
        } header: {
            Text("切り出し")
        } footer: {
            Text("得点やマーカーの前後を切り出してつなぎます。近い場面は1つにまとめます。")
        }
    }

    private var preRollBinding: Binding<Double> {
        Binding(
            get: { match.highlightSettings.preRoll },
            set: { match.highlightSettings.preRoll = $0 }
        )
    }

    private var postRollBinding: Binding<Double> {
        Binding(
            get: { match.highlightSettings.postRoll },
            set: { match.highlightSettings.postRoll = $0 }
        )
    }

    private var includeScoresBinding: Binding<Bool> {
        Binding(
            get: { match.includesScoresInHighlight },
            set: { match.highlightSettings.includeScores = $0 }
        )
    }

    // MARK: - Title Card

    private var titleCardSection: some View {
        Section {
            Button {
                showTitleCardSheet = true
            } label: {
                LabeledContent {
                    Text(titleCardStatus)
                } label: {
                    Label("オープニング・エンディング", systemImage: "rectangle.on.rectangle")
                }
            }
        } footer: {
            Text("動画の前後に、対戦カードや最終スコアなどを数秒表示します。")
        }
    }

    private var titleCardStatus: LocalizedStringKey {
        let settings = match.titleCardSettings
        switch (settings.opening.isEnabled, settings.ending.isEnabled) {
        case (true, true): return "前後"
        case (true, false): return "前のみ"
        case (false, true): return "後のみ"
        case (false, false): return "オフ"
        }
    }

    // MARK: - Moments

    private var momentsSection: some View {
        Section {
            if moments.isEmpty {
                Text("得点もマーカーもまだありません")
                    .foregroundStyle(.secondary)
            }
            ForEach(moments) { moment in
                momentRow(moment)
                    .swipeActions {
                        if moment.kind == .marker {
                            Button("削除", role: .destructive) {
                                deleteMarker(id: moment.id)
                            }
                        }
                    }
            }
        } header: {
            Text("場面")
        } footer: {
            Text("オフにした場面はハイライトに含めません。マーカーは左にスワイプで削除できます。")
        }
    }

    private func momentRow(_ moment: HighlightMoment) -> some View {
        let isIncluded = !match.highlightSettings.excludedIDs.contains(moment.id)
        return HStack(spacing: 12) {
            Button {
                seekPreview(to: moment)
            } label: {
                HStack(spacing: 12) {
                    momentIcon(moment)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(momentTitle(moment))
                            .foregroundStyle(.primary)
                        Text(TimeFormatting.format(seconds: moment.timestamp))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isIncluded)

            Toggle("", isOn: Binding(
                get: { isIncluded },
                set: { setIncluded($0, id: moment.id) }
            ))
            .labelsHidden()
        }
        .opacity(isIncluded ? 1 : 0.5)
    }

    @ViewBuilder
    private func momentIcon(_ moment: HighlightMoment) -> some View {
        switch moment.kind {
        case .score(let team):
            let style = match.scoreboardStyle
            let color = (team == .home ? style.homeTeamColor : style.awayTeamColor) ?? Color.accentColor
            Image(systemName: match.sportType.goalSystemImage)
                .foregroundStyle(color)
                .frame(width: 24)
        case .marker:
            Image(systemName: "star.fill")
                .foregroundStyle(.yellow)
                .frame(width: 24)
        }
    }

    private func momentTitle(_ moment: HighlightMoment) -> String {
        switch moment.kind {
        case .score(let team):
            let teamName = team == .home ? match.homeTeamName : match.awayTeamName
            let score = match.scoreAt(time: moment.timestamp)
            return String(localized: "\(teamName) 得点（\(score.home)-\(score.away)）")
        case .marker:
            return String(localized: "マーカー")
        }
    }

    // MARK: - Actions

    private func setIncluded(_ included: Bool, id: UUID) {
        var settings = match.highlightSettings
        if included {
            settings.excludedIDs.remove(id)
        } else {
            settings.excludedIDs.insert(id)
        }
        match.highlightSettings = settings
    }

    private func deleteMarker(id: UUID) {
        match.highlightMarkers.removeAll { $0.id == id }
        var settings = match.highlightSettings
        settings.excludedIDs.remove(id)
        match.highlightSettings = settings
    }

    private func seekPreview(to moment: HighlightMoment) {
        guard let playerVM,
              let clip = previewClips.first(where: { $0.momentIDs.contains(moment.id) }) else { return }
        // 場面の少し前から再生する
        let offset = max(0, moment.timestamp - clip.sourceStart - 3)
        playerVM.seek(to: clip.destStart + offset)
        playerVM.play()
    }

    private func loadSource() async {
        guard source == nil else { return }
        let urls = match.videoURLs
        guard !urls.isEmpty else {
            loadError = String(localized: "動画が追加されていません")
            return
        }
        do {
            source = try await VideoCompositionBuilder.build(from: urls)
            if let url = urls.first, let size = await ThumbnailGenerator.videoSize(for: url) {
                videoAspectRatio = size.width / size.height
            }
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func rebuildPreview() async {
        guard let source else { return }
        let newClips = clips
        guard newClips != previewClips || playerVM == nil else { return }

        playerVM?.pause()
        guard !newClips.isEmpty else {
            playerVM = nil
            previewClips = []
            return
        }
        guard let result = try? VideoCompositionBuilder.buildHighlight(from: source, clips: newClips),
              !Task.isCancelled else { return }
        playerVM = PlayerViewModel.create(composition: result.composition)
        previewClips = newClips
    }
}
