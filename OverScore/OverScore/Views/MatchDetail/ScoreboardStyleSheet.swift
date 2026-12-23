import SwiftUI

struct ScoreboardStyleSheet: View {
    @Bindable var match: Match
    @Environment(\.dismiss) private var dismiss
    @State private var style: ScoreboardStyle
    @State private var thumbnail: UIImage?
    @State private var videoAspectRatio: CGFloat
    @State private var homeTeamNameEdit: String
    @State private var awayTeamNameEdit: String
    /// 試合情報の編集値。他の項目と同様にステージングし「保存」時のみ match に反映する
    @State private var matchInfoEdit: String
    var onSave: (() -> Void)?

    // 編集対象
    enum EditTarget: CaseIterable {
        case scoreboard
        case matchInfo

        var displayName: LocalizedStringKey {
            switch self {
            case .scoreboard: return "スコアボード"
            case .matchInfo: return "試合情報"
            }
        }
    }
    @State private var editTarget: EditTarget = .scoreboard
    @State private var showDiscardConfirm = false
    @State private var teamPresets = TeamPresetStore.load()
    @State private var showPresetPicker = false
    @Environment(EntitlementStore.self) private var entitlements
    @State private var showDesignPurchase = false
    /// 計測済みのデザイン（同じ画面で何度選び直しても1度だけ数える）
    @State private var trackedDesigns: Set<ScoreboardStyle.Theme> = []

    // ジェスチャー用ベース値（スコアボード）
    @State private var baseScale: CGFloat = 1.0
    @State private var basePosition: CGPoint = .zero

    // ジェスチャー用ベース値（試合情報）
    @State private var baseMatchInfoScale: CGFloat = 1.0
    @State private var baseMatchInfoPosition: CGPoint = .zero

    init(match: Match, thumbnail: UIImage? = nil, videoAspectRatio: CGFloat = 16.0 / 9.0, onSave: (() -> Void)? = nil) {
        self.match = match
        self._thumbnail = State(initialValue: thumbnail)
        self._videoAspectRatio = State(initialValue: videoAspectRatio)
        self.onSave = onSave
        let s = match.scoreboardStyle
        self._style = State(initialValue: s)
        self._baseScale = State(initialValue: s.scale)
        self._basePosition = State(initialValue: CGPoint(x: s.positionX, y: s.positionY))
        self._baseMatchInfoScale = State(initialValue: s.matchInfoScale)
        self._baseMatchInfoPosition = State(initialValue: CGPoint(x: s.matchInfoPositionX, y: s.matchInfoPositionY))
        self._homeTeamNameEdit = State(initialValue: match.homeTeamName)
        self._awayTeamNameEdit = State(initialValue: match.awayTeamName)
        self._matchInfoEdit = State(initialValue: match.matchInfo ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    GeometryReader { geo in
                        ScoreboardPreviewView(
                            homeTeamName: homeTeamNameEdit.isEmpty ? match.homeTeamName : homeTeamNameEdit,
                            awayTeamName: awayTeamNameEdit.isEmpty ? match.awayTeamName : awayTeamNameEdit,
                            homeScore: match.homeScore,
                            awayScore: match.awayScore,
                            style: style,
                            currentPeriodLabel: match.timerSegments.first?.periodLabel,
                            matchInfo: matchInfoEdit.isEmpty ? nil : matchInfoEdit,
                            pkKicks: match.pkKicks,
                            thumbnail: thumbnail,
                            videoAspectRatio: videoAspectRatio,
                            homeSetCount: match.homeSetCount,
                            awaySetCount: match.awaySetCount,
                            maxScore: max(match.sortedEvents.totalPoints(for: .home), match.sortedEvents.totalPoints(for: .away))
                        )
                        .simultaneousGesture(dragGesture(in: geo.size))
                        .simultaneousGesture(magnificationGesture)
                    }
                    .aspectRatio(videoAspectRatio, contentMode: .fit)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                } header: {
                    Text("プレビュー")
                } footer: {
                    VStack(spacing: 8) {
                        Picker("編集対象", selection: $editTarget) {
                            ForEach(EditTarget.allCases, id: \.self) { target in
                                Text(target.displayName).tag(target)
                            }
                        }
                        .pickerStyle(.segmented)

                        HStack {
                            Text("ピンチでサイズ変更・ドラッグで位置調整")
                                .font(.caption)
                            Spacer()
                            Button("リセット") {
                                if editTarget == .scoreboard {
                                    style.positionX = 0.02
                                    style.positionY = 0.02
                                    style.scale = 0.5
                                    baseScale = 0.5
                                    basePosition = CGPoint(x: 0.02, y: 0.02)
                                } else {
                                    style.matchInfoPositionX = 0.70
                                    style.matchInfoPositionY = 0.02
                                    style.matchInfoScale = 1.0
                                    baseMatchInfoScale = 1.0
                                    baseMatchInfoPosition = CGPoint(x: 0.70, y: 0.02)
                                }
                            }
                            .font(.caption)
                        }
                    }
                }

                Section("テーマ") {
                    Picker("テーマ", selection: standardThemeBinding) {
                        ForEach(ScoreboardStyle.Theme.standard, id: \.self) { theme in
                            Text(theme.displayName).tag(ScoreboardStyle.Theme?.some(theme))
                        }
                    }
                    .pickerStyle(.segmented)
                }

                designSection

                Section("チーム名") {
                    TextField("ホームチーム名", text: $homeTeamNameEdit)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !teamPresets.isEmpty {
                        Button {
                            showPresetPicker = true
                        } label: {
                            Label("ホームを過去のチームから選ぶ", systemImage: "clock.arrow.circlepath")
                        }
                    }
                    TextField("アウェイチーム名", text: $awayTeamNameEdit)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section {
                    ColorPicker(
                        "ホーム: \(homeTeamNameEdit.isEmpty ? match.homeTeamName : homeTeamNameEdit)",
                        selection: homeColorBinding,
                        supportsOpacity: false
                    )
                    ColorPicker(
                        "アウェイ: \(awayTeamNameEdit.isEmpty ? match.awayTeamName : awayTeamNameEdit)",
                        selection: awayColorBinding,
                        supportsOpacity: false
                    )
                    if style.homeTeamColorHex != nil || style.awayTeamColorHex != nil {
                        Button("デフォルトに戻す") {
                            style.homeTeamColorHex = nil
                            style.awayTeamColorHex = nil
                        }
                    }
                    Toggle("セクションごとに変更する", isOn: $style.useSegmentTeamColors)
                } header: {
                    Text("チームカラー")
                } footer: {
                    if style.useSegmentTeamColors {
                        Text("セクションごとの色はスコア記録画面の各セグメント設定で変更できます。未設定のセクションはここの基本色を使用します。")
                    }
                }

                Section {
                    TextField("大会名・日程など", text: $matchInfoEdit)
                } header: {
                    Text("試合情報")
                } footer: {
                    Text("スコアボード下部に表示されます")
                }

                Section {
                    Toggle("スコアボードを表示", isOn: $style.showTeamsSection)
                } footer: {
                    Text("オフにすると、チーム名・スコア・タイマーなどは表示されず「試合情報」のみが表示されます。対戦相手が不明な場合や、複数チームと練習試合を行う場合などに利用できます。")
                }

                if style.showTeamsSection {
                    Section("オプション") {
                        Toggle("スコア表示", isOn: $style.showScore)
                        Toggle("タイマー表示", isOn: $style.showMatchTimer)
                        if style.showMatchTimer {
                            Picker("タイマー位置", selection: $style.timerPosition) {
                                ForEach(ScoreboardStyle.TimerPosition.allCases, id: \.self) { pos in
                                    Text(pos.displayName).tag(pos)
                                }
                            }
                            .pickerStyle(.segmented)

                            Toggle("タイマー詳細設定", isOn: $style.showTimerOptions)
                        }
                        Toggle("ペナルティタイマー", isOn: $style.showPenaltyTimer)
                        Toggle("タイムアウト", isOn: $style.showTimeouts)
                        Toggle("セットカウント表示", isOn: $style.showSetCount)
                    }
                }
            }
            .navigationTitle("スコアボード設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", systemImage: "xmark") {
                        if hasUnsavedChanges {
                            showDiscardConfirm = true
                        } else {
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", systemImage: "checkmark") {
                        match.scoreboardStyle = style
                        let trimmedHome = homeTeamNameEdit.trimmingCharacters(in: .whitespacesAndNewlines)
                        let trimmedAway = awayTeamNameEdit.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmedHome.isEmpty { match.homeTeamName = trimmedHome }
                        if !trimmedAway.isEmpty { match.awayTeamName = trimmedAway }
                        let trimmedInfo = matchInfoEdit.trimmingCharacters(in: .whitespacesAndNewlines)
                        match.matchInfo = trimmedInfo.isEmpty ? nil : trimmedInfo
                        TeamPresetStore.record(name: match.homeTeamName, colorHex: style.homeTeamColorHex)
                        dismiss()
                        onSave?()
                    }
                }
            }
        }
        .interactiveDismissDisabled(hasUnsavedChanges)
        .sheet(isPresented: $showDesignPurchase) {
            DesignPurchaseSheet(theme: style.theme, trigger: .themePicker)
        }
        .task { await entitlements.loadProducts() }
        .sheet(isPresented: $showPresetPicker) {
            TeamPresetPickerSheet(presets: $teamPresets) { preset in
                homeTeamNameEdit = preset.name
                if let hex = preset.colorHex {
                    style.homeTeamColorHex = hex
                }
            }
        }
        .confirmationDialog(
            "変更を破棄しますか？",
            isPresented: $showDiscardConfirm,
            titleVisibility: .visible
        ) {
            Button("変更を破棄", role: .destructive) { dismiss() }
            Button("編集を続ける", role: .cancel) {}
        } message: {
            Text("保存していない変更は失われます。")
        }
        .task {
            guard thumbnail == nil, let url = match.videoURLs.first else { return }
            thumbnail = await ThumbnailGenerator.generate(for: url)
            if let size = await ThumbnailGenerator.videoSize(for: url) {
                videoAspectRatio = size.width / size.height
            }
        }
    }

    // MARK: - 追加デザイン（別売り）

    /// 標準テーマの選択。別売りデザインを選んでいる間はどれも選ばれていない状態にする
    private var standardThemeBinding: Binding<ScoreboardStyle.Theme?> {
        Binding(
            get: { style.theme.isPaidDesign ? nil : style.theme },
            set: { if let theme = $0 { style.theme = theme } }
        )
    }

    private var designSection: some View {
        Section {
            VStack(spacing: 10) {
                ForEach(designRows, id: \.self) { row in
                    HStack(spacing: 10) {
                        ForEach(row, id: \.self) { designTile($0) }
                    }
                }
            }
            .padding(.vertical, 4)

            if !entitlements.canUse(style.theme) {
                Button {
                    showDesignPurchase = true
                } label: {
                    Label {
                        if let product = entitlements.singleProduct(for: style.theme) {
                            Text("\(style.theme.displayName) を購入（\(product.displayPrice)）")
                        } else {
                            Text("\(style.theme.displayName) を購入")
                        }
                    } icon: {
                        Image(systemName: "lock.open")
                    }
                }
            }
        } header: {
            Text("追加デザイン")
        } footer: {
            if entitlements.ownedDesigns.count < ScoreboardStyle.Theme.paidDesigns.count {
                Text("プレビューは無料で試せます。動画を書き出すときに購入が必要です。Pro とは別売りです。")
            }
        }
    }

    private var designRows: [[ScoreboardStyle.Theme]] {
        let designs = ScoreboardStyle.Theme.paidDesigns
        return stride(from: 0, to: designs.count, by: 2).map { Array(designs[$0..<min($0 + 2, designs.count)]) }
    }

    private func designTile(_ theme: ScoreboardStyle.Theme) -> some View {
        let isSelected = style.theme == theme
        let isLocked = !entitlements.canUse(theme)
        return Button {
            style.theme = theme
            if trackedDesigns.insert(theme).inserted {
                Analytics.themePreviewed(theme: theme.rawValue)
            }
        } label: {
            VStack(spacing: 6) {
                ScoreboardDesignSample(theme: theme)
                    .frame(height: 48)
                    .frame(maxWidth: .infinity)
                    .background(DesignSampleBackground())
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                HStack(spacing: 4) {
                    Text(theme.displayName)
                        .font(.caption.weight(isSelected ? .semibold : .regular))
                    if isLocked {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(6)
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isLocked ? Text("\(theme.displayName)（未購入）") : Text(verbatim: theme.displayName))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: - Unsaved changes detection

    private var hasUnsavedChanges: Bool {
        if style != match.scoreboardStyle { return true }
        let trimmedHome = homeTeamNameEdit.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAway = awayTeamNameEdit.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedHome.isEmpty && trimmedHome != match.homeTeamName { return true }
        if !trimmedAway.isEmpty && trimmedAway != match.awayTeamName { return true }
        let trimmedInfo = matchInfoEdit.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedInfo != (match.matchInfo ?? "") { return true }
        return false
    }

    // MARK: - Color Bindings

    private var homeColorBinding: Binding<Color> {
        Binding(
            get: { style.homeTeamColor ?? Color.scoreboardDefaultTeamColor(for: style.theme, team: .home) },
            set: { style.homeTeamColor = $0 }
        )
    }

    private var awayColorBinding: Binding<Color> {
        Binding(
            get: { style.awayTeamColor ?? Color.scoreboardDefaultTeamColor(for: style.theme, team: .away) },
            set: { style.awayTeamColor = $0 }
        )
    }

    // MARK: - Gestures

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                if editTarget == .scoreboard {
                    style.scale = clamp(baseScale * value, min: 0.5, max: 2.5)
                } else {
                    style.matchInfoScale = clamp(baseMatchInfoScale * value, min: 0.5, max: 2.5)
                }
            }
            .onEnded { _ in
                if editTarget == .scoreboard {
                    baseScale = style.scale
                } else {
                    baseMatchInfoScale = style.matchInfoScale
                }
            }
    }

    private func dragGesture(in size: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                guard size.width > 0, size.height > 0 else { return }
                let dx = value.translation.width / size.width
                let dy = value.translation.height / size.height
                if editTarget == .scoreboard {
                    style.positionX = clamp(basePosition.x + dx, min: 0, max: 0.95)
                    style.positionY = clamp(basePosition.y + dy, min: 0, max: 0.95)
                } else {
                    style.matchInfoPositionX = clamp(baseMatchInfoPosition.x + dx, min: 0, max: 0.95)
                    style.matchInfoPositionY = clamp(baseMatchInfoPosition.y + dy, min: 0, max: 0.95)
                }
            }
            .onEnded { _ in
                if editTarget == .scoreboard {
                    basePosition = CGPoint(x: style.positionX, y: style.positionY)
                } else {
                    baseMatchInfoPosition = CGPoint(x: style.matchInfoPositionX, y: style.matchInfoPositionY)
                }
            }
    }

    private func clamp(_ value: CGFloat, min minVal: CGFloat, max maxVal: CGFloat) -> CGFloat {
        Swift.min(Swift.max(value, minVal), maxVal)
    }
}
