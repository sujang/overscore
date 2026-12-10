import SwiftUI
import AVFoundation

/// ハイライト作成画面。得点シーンとマーカーの前後をつないだ動画をプレビューし、書き出しへ進む。
struct HighlightEditorView: View {
    @Environment(Router.self) private var router
    @Environment(EntitlementStore.self) private var entitlements
    @Bindable var match: Match

    /// 試合全体のコンポジション（区間の切り出し元）
    @State private var source: VideoCompositionBuilder.Result?
    @State private var loadError: String?
    @State private var playerVM: PlayerViewModel?
    /// プレビュー中のハイライトの区間（playerVM はこれをつないだもの）
    @State private var previewClips: [HighlightClip] = []
    @State private var videoAspectRatio: CGFloat = 16.0 / 9.0
    @State private var showPaywall = false

    private var sourceDuration: TimeInterval { source?.duration.seconds ?? 0 }

    private var clips: [HighlightClip] {
        match.highlightClips(videoDuration: sourceDuration, isPro: entitlements.isPro)
    }

    private var moments: [HighlightMoment] {
        HighlightPlanner.moments(for: match, includeScores: match.includesScoresInHighlight)
    }

    /// 書き出す長さ（タイトルカードを含む）
    private var totalDuration: TimeInterval {
        guard let end = clips.last?.destEnd else { return 0 }
        return end + (match.activeHighlightTitleCard == nil ? 0 : HighlightTitleCard.duration)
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
                .frame(maxHeight: 280)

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
            Toggle("最後にタイトルカードを入れる", isOn: titleCardBinding(\.isEnabled))
            if match.highlightTitleCard.isEnabled {
                HighlightTitleCardPreview(
                    card: match.highlightTitleCard,
                    accentColor: match.scoreboardStyle.homeTeamColor,
                    aspectRatio: videoAspectRatio
                )
                .frame(maxWidth: .infinity)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                TextField("一言（例: 祝 卒団）", text: titleCardBinding(\.message))
                TextField("表示するチーム名", text: titleCardBinding(\.teamName))
                TextField("年度など（例: 2026年度）", text: titleCardBinding(\.season))
            }
        } header: {
            Text("タイトルカード")
        } footer: {
            Text("ハイライトの最後に\(Int(HighlightTitleCard.duration))秒間、一言・チーム名・年度を表示します。卒団ムービーや振り返り動画に。")
        }
    }

    private func titleCardBinding<Value>(_ keyPath: WritableKeyPath<HighlightTitleCard, Value>) -> Binding<Value> {
        Binding(
            get: { match.highlightTitleCard[keyPath: keyPath] },
            set: { match.highlightTitleCard[keyPath: keyPath] = $0 }
        )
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

/// タイトルカードの見た目のプレビュー。書き出し（TitleCardLayerBuilder）と同じ比率で描く
struct HighlightTitleCardPreview: View {
    let card: HighlightTitleCard
    let accentColor: Color?
    let aspectRatio: CGFloat

    private typealias Layout = TitleCardLayerBuilder.Layout

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let shortSide = min(size.width, size.height)
            let maxWidth = size.width * Layout.maxTextWidthRatio
            let lines = card.lines
            ZStack {
                Color.black
                if !lines.message.isEmpty {
                    line(lines.message, preferredSize: shortSide * Layout.messageFontRatio, font: Layout.messageFont, maxWidth: maxWidth)
                        .foregroundStyle(.white)
                        .position(x: size.width / 2, y: size.height * Layout.messageCenterY)
                }
                Capsule()
                    .fill(accentColor ?? Color(uiColor: Layout.defaultAccent))
                    .frame(width: shortSide * Layout.accentWidthRatio, height: max(1, shortSide * Layout.accentHeightRatio))
                    .position(x: size.width / 2, y: size.height * Layout.accentCenterY)
                if !lines.teamName.isEmpty {
                    line(lines.teamName, preferredSize: shortSide * Layout.teamFontRatio, font: Layout.teamFont, maxWidth: maxWidth)
                        .foregroundStyle(.white)
                        .position(x: size.width / 2, y: size.height * Layout.teamCenterY)
                }
                if !lines.season.isEmpty {
                    line(lines.season, preferredSize: shortSide * Layout.seasonFontRatio, font: Layout.seasonFont, maxWidth: maxWidth)
                        .foregroundStyle(.white.opacity(Layout.seasonOpacity))
                        .position(x: size.width / 2, y: size.height * Layout.seasonCenterY)
                }
            }
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
        .frame(maxHeight: 200)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }

    private func line(_ text: String, preferredSize: CGFloat, font: (CGFloat) -> UIFont, maxWidth: CGFloat) -> some View {
        let size = Layout.fittedFontSize(text: text, preferredSize: preferredSize, maxWidth: maxWidth, font: font)
        return Text(verbatim: text)
            .font(Font(font(size) as CTFont))
            .lineLimit(1)
            .fixedSize()
    }
}
