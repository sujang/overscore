import SwiftUI
import SwiftData

struct ScoreEditorView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(Router.self) private var router
    @Environment(EntitlementStore.self) private var entitlements
    @Bindable var match: Match
    @State private var playerVM: PlayerViewModel?
    @State private var videoAspectRatio: CGFloat = 16.0 / 9.0

    /// 動画プレイヤーの読み込み状態。playerVM が非nilなら読み込み完了。
    private enum PlayerLoadState {
        case loading   // 動画あり・読み込み中
        case noVideo   // 動画未追加（ライブ記録モード）
        case failed    // 動画はあるが読み込みに失敗
    }
    @State private var loadState: PlayerLoadState = .loading

    // ライブストップウォッチ（動画なし時）
    @State private var liveElapsed: TimeInterval = 0
    @State private var liveIsRunning = false
    @State private var liveStartDate: Date? = nil
    @State private var liveDisplayTime: TimeInterval = 0
    /// ライブタイマーのリセット確認（計測中の経過時間を誤って失わないため）
    @State private var showResetConfirm = false

    /// ハイライト用マーカーを追加した直後の通知表示
    @State private var markerToastID: UUID?
    @State private var showPaywall = false

    private var currentTime: TimeInterval {
        playerVM?.currentTime ?? 0
    }

    private var liveCurrentTime: TimeInterval { liveDisplayTime }

    var body: some View {
        Group {
            if let playerVM {
                adaptiveLayout(playerVM: playerVM)
            } else {
                switch loadState {
                case .loading:
                    ProgressView("動画を準備中...")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .noVideo:
                    noVideoLayout()
                case .failed:
                    videoLoadErrorView()
                }
            }
        }
        .navigationTitle("スコア記録")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完了", systemImage: "checkmark") {
                    playerVM?.pause()
                    pauseLiveTimer()
                    router.popToRoot()
                    router.navigate(to: .matchDetail(match))
                }
            }
        }
        .overlay(alignment: .top) {
            if markerToastID != nil {
                Label(String(localized: "マーカーを付けました（\(match.highlightMarkers.count)）"), systemImage: "star.fill")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(.regularMaterial))
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showPaywall) {
            ProPaywallView(trigger: .markerLimit)
        }
        .onAppear {
            setupPlayer()
            ensureAtLeastOneSegment()
        }
        .onDisappear {
            playerVM?.pause()
            pauseLiveTimer()
        }
        .onReceive(Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()) { _ in
            if liveIsRunning, let start = liveStartDate {
                liveDisplayTime = liveElapsed + Date().timeIntervalSince(start)
            }
        }
    }

    // MARK: - レイアウト（画面の大きさ・向き・折り目に合わせて切り替え）

    /// 端末の種類や向き・サイズクラスではなく、実際に使える領域の大きさで配置を決める。
    /// iPhone Duo のように開閉・回転・半開きで表示領域が変わる端末でも、
    /// 動画とスコア操作が両方見える・押せる状態を保つ。
    private func adaptiveLayout(playerVM: PlayerViewModel) -> some View {
        GeometryReader { geo in
            let size = geo.size
            if let fold = Self.activeFold(in: geo) {
                if fold.height > fold.width {
                    // 本のように縦に折った: 折り目の左に動画、右にスコア操作
                    HStack(spacing: 0) {
                        playerColumn(playerVM: playerVM)
                            .frame(width: max(fold.minX, 0))
                        Color.clear
                            .frame(width: fold.width)
                        controlsColumn()
                            .frame(width: max(size.width - fold.maxX, 0))
                    }
                } else {
                    // ノートPCのように横に折った: 折り目の上に動画、下にスコア操作
                    VStack(spacing: 0) {
                        playerColumn(playerVM: playerVM)
                            .frame(height: max(fold.minY, 0))
                        Color.clear
                            .frame(height: fold.height)
                        controlsColumn()
                            .frame(height: max(size.height - fold.maxY, 0))
                    }
                }
            } else if Self.prefersSideBySide(size) {
                let controlsWidth = Self.sideControlsWidth(for: size.width)
                HStack(spacing: 0) {
                    playerColumn(playerVM: playerVM)
                        .frame(width: max(size.width - controlsWidth - 1, 0))
                    Divider()
                    controlsColumn()
                        .frame(width: controlsWidth)
                }
            } else {
                stackedLayout(playerVM: playerVM)
            }
        }
    }

    /// 横長の画面、または十分に幅のある画面では、動画とスコア操作を左右に並べる。
    /// 縦積みのまま横長画面に置くと動画だけで高さを使い切り、スコア操作が押せなくなるため。
    static func prefersSideBySide(_ size: CGSize) -> Bool {
        if size.width >= 700 { return true }
        return size.width > size.height && size.width >= 560
    }

    /// 左右配置時のスコア操作列の幅
    static func sideControlsWidth(for width: CGFloat) -> CGFloat {
        min(max(width * 0.38, 300), 400)
    }

    /// 画面を分ける折り目（iPhone Duo を半開きにしたときのヒンジ部分）の位置。
    /// 折り目が無い・完全に開いている・左右に十分な幅が取れない場合は nil。
    static func activeFold(in proxy: GeometryProxy) -> CGRect? {
        if #available(iOS 27.1, *) {
            guard let division = proxy.reservedRegions(kind: .division).first(where: \.isActive) else {
                return nil
            }
            let frame = division.frame
            let size = proxy.size
            let minPane: CGFloat = 200
            if frame.height > frame.width {
                guard frame.minX >= minPane, size.width - frame.maxX >= minPane else { return nil }
            } else {
                guard frame.minY >= minPane, size.height - frame.maxY >= minPane else { return nil }
            }
            return frame
        }
        return nil
    }

    /// 縦長の画面: 動画を上に置き、その下にスコア操作を縦積み（画面全体利用）
    private func stackedLayout(playerVM: PlayerViewModel) -> some View {
        VStack(spacing: 0) {
            videoWithOverlay(playerVM: playerVM)
                .aspectRatio(videoAspectRatio, contentMode: .fit)
                .clipped()

            PlaybackControlsView(playerVM: playerVM, onAddMarker: addHighlightMarker)
                .padding(.vertical, 6)

            goalTimeline(duration: playerVM.duration)
                .padding(.horizontal)

            ScrollView {
                scoreControls(currentTime: currentTime)
                    .padding(.vertical, 6)

                Divider()

                eventList()
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
    }

    /// 左右・上下に分けるときの動画側: 動画 + 再生コントロール + ゴールのタイムライン
    private func playerColumn(playerVM: PlayerViewModel) -> some View {
        VStack(spacing: 0) {
            videoWithOverlay(playerVM: playerVM)
                .aspectRatio(videoAspectRatio, contentMode: .fit)
                .clipped()

            PlaybackControlsView(playerVM: playerVM, onAddMarker: addHighlightMarker)
                .padding(.vertical, 8)
                .padding(.horizontal)

            goalTimeline(duration: playerVM.duration)
                .padding(.horizontal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// 左右・上下に分けるときの操作側: スコアコントロール + イベントリスト
    private func controlsColumn() -> some View {
        ScrollView {
            VStack(spacing: 0) {
                scoreControls(currentTime: currentTime)
                    .padding(.vertical, 12)

                Divider()

                eventList()
            }
        }
    }

    // MARK: - 動画なしレイアウト

    private func noVideoLayout() -> some View {
        ScrollView {
            liveStopwatchView()
                .padding(.horizontal)
                .padding(.vertical, 8)

            Divider()

            scoreControls(currentTime: liveCurrentTime)
                .padding(.vertical, 6)

            Divider()

            eventList()
        }
    }

    /// 観ながらタップで記録したゴールを動画全体に対する位置の点で可視化する
    @ViewBuilder
    private func goalTimeline(duration: TimeInterval) -> some View {
        let goals = match.scoreEvents.filter { $0.kind == .point }
        let markers = match.highlightMarkers
        let boundaries = playerVM?.videoBoundaries ?? []
        Group {
            if duration > 0 && (!goals.isEmpty || !markers.isEmpty || !boundaries.isEmpty) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(.quaternary)
                            .frame(height: 6)
                            .frame(maxHeight: .infinity, alignment: .center)

                        // 動画の切り替わり位置。タップでその位置へ移動する
                        // （ゴールやマーカーより下に描き、重なったときはそちらのタップを優先する）
                        ForEach(boundaries, id: \.self) { time in
                            let ratio = min(max(time / duration, 0), 1)
                            Capsule()
                                .fill(Color.secondary)
                                .frame(width: 2, height: 18)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                                .position(x: geo.size.width * ratio, y: geo.size.height / 2)
                                .onTapGesture {
                                    playerVM?.seek(to: time)
                                }
                                .accessibilityLabel("動画の切り替わり \(TimeFormatting.format(seconds: time)) へ移動")
                                .accessibilityAddTraits(.isButton)
                        }

                        // マーカーはゴールの下に描き、重なったときはゴールのタップを優先する
                        ForEach(markers) { marker in
                            let ratio = min(max(marker.timestamp / duration, 0), 1)
                            Image(systemName: "star.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.yellow)
                                .shadow(color: .black.opacity(0.4), radius: 0.5)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                                .position(x: geo.size.width * ratio, y: geo.size.height / 2)
                                .onTapGesture {
                                    playerVM?.seek(to: marker.timestamp)
                                }
                                .accessibilityLabel("マーカー \(TimeFormatting.format(seconds: marker.timestamp)) へ移動")
                        }

                        ForEach(goals, id: \.id) { goal in
                            let ratio = min(max(goal.timestamp / duration, 0), 1)
                            let color = match.editorTeamColor(at: goal.timestamp, for: goal.team)
                            Circle()
                                .fill(color)
                                .overlay {
                                    // 白など明るいチームカラーでもトラック上で見えるよう縁取り
                                    if color.prefersDarkForeground {
                                        Circle().strokeBorder(.secondary, lineWidth: 1)
                                    }
                                }
                                .frame(width: 12, height: 12)
                                .frame(width: 28, height: 28)
                                .contentShape(Circle())
                                .position(x: geo.size.width * ratio, y: geo.size.height / 2)
                                .onTapGesture {
                                    playerVM?.seek(to: goal.timestamp)
                                }
                                .accessibilityLabel("ゴール \(TimeFormatting.format(seconds: goal.timestamp)) へ移動")
                        }
                    }
                }
                .frame(height: 28)
            }
        }
    }

    private func eventList() -> some View {
        EventListView(
            events: match.scoreEvents,
            sportType: match.sportType,
            pkKicks: match.pkKicks,
            penaltyTimers: match.penaltyTimers,
            homeTeamName: match.homeTeamName,
            awayTeamName: match.awayTeamName,
            onDeleteGoal: { id in deleteGoal(id: id) },
            onEditGoalTimestamp: { id, time in updateGoalTimestamp(id: id, time: time) },
            onDeletePKKick: { id in deletePKKick(id: id) },
            onEditPKKickTimestamp: { id, time in updatePKKickTimestamp(id: id, time: time) },
            onDeletePenaltyTimer: { id in deletePenaltyTimer(id: id) },
            onEditPenaltyTimerTimestamp: { id, time in updatePenaltyTimerTimestamp(id: id, time: time) },
            timeouts: match.timeouts,
            onDeleteTimeout: { id in deleteTimeout(id: id) },
            onEditTimeoutTimestamp: { id, time in updateTimeoutTimestamp(id: id, time: time) },
            markers: match.highlightMarkers,
            onDeleteMarker: { id in deleteHighlightMarker(id: id) },
            onEditMarkerTimestamp: { id, time in updateHighlightMarkerTimestamp(id: id, time: time) },
            onSeek: playerVM != nil ? { time in playerVM?.seek(to: time) } : nil
        )
    }

    private func liveStopwatchView() -> some View {
        VStack(spacing: 8) {
            Text(TimeFormatting.format(seconds: liveCurrentTime))
                .font(.system(.title, design: .monospaced, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(liveIsRunning ? .primary : .secondary)

            HStack(spacing: 12) {
                Button {
                    if liveIsRunning {
                        pauseLiveTimer()
                    } else {
                        startLiveTimer()
                    }
                } label: {
                    Label(
                        liveIsRunning
                            ? String(localized: "一時停止")
                            : (liveElapsed > 0 ? String(localized: "再開") : String(localized: "開始")),
                        systemImage: liveIsRunning ? "pause.circle.fill" : "play.circle.fill"
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(liveIsRunning ? .orange : .green)

                Button {
                    showResetConfirm = true
                } label: {
                    Label("リセット", systemImage: "arrow.counterclockwise.circle")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .disabled(liveDisplayTime == 0)
                .confirmationDialog(
                    "タイマーをリセットしますか？",
                    isPresented: $showResetConfirm,
                    titleVisibility: .visible
                ) {
                    Button("リセット", role: .destructive) {
                        resetLiveTimer()
                    }
                    Button("キャンセル", role: .cancel) {}
                } message: {
                    Text("経過時間（\(TimeFormatting.format(seconds: liveDisplayTime))）が0に戻ります。")
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(.quaternary))
    }

    /// 再生位置にハイライト用のマーカーを付ける（無料版は試合ごとに上限あり）
    private func addHighlightMarker() {
        guard let playerVM else { return }
        if !entitlements.isPro && match.highlightMarkers.count >= HighlightSettings.freeMarkerLimit {
            showPaywall = true
            return
        }
        match.highlightMarkers.append(HighlightMarker(timestamp: playerVM.currentTime))

        let id = UUID()
        withAnimation { markerToastID = id }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if markerToastID == id {
                withAnimation { markerToastID = nil }
            }
        }
    }

    private func videoWithOverlay(playerVM: PlayerViewModel) -> some View {
        ZoomableView {
            videoFrame(playerVM: playerVM)
        }
    }

    /// 動画 + スコアボードプレビュー。ズーム時は合成結果ごと拡大される。
    private func videoFrame(playerVM: PlayerViewModel) -> some View {
        ZStack {
            VideoPlayerView(player: playerVM.player)
                .background(.black)

            MatchScoreboardOverlay(
                match: match,
                time: playerVM.currentTime,
                videoAspectRatio: videoAspectRatio
            )
        }
    }

    private func scoreControls(currentTime: TimeInterval) -> some View {
        ScoreControlsView(
            match: match,
            currentTime: currentTime,
            onGoal: { team, points in addGoal(team: team, points: points, at: currentTime) },
            onUndo: { undoLastGoal() },
            onSetWon: { team in addSetWon(team: team, at: currentTime) },
            onSetUndo: { undoLastSetWon() },
            onPKKick: { team, isGoal in addPKKick(team: team, isGoal: isGoal, at: currentTime) },
            onPKUndo: { undoLastPKKick() },
            onSegmentStart: { idx in setSegmentStart(at: idx, time: currentTime) },
            onSegmentTimerStart: { idx in setSegmentTimerStart(at: idx, time: currentTime) },
            onSegmentTimerStop: { idx in setSegmentTimerStop(at: idx, time: currentTime) },
            onSegmentTimerClear: { idx in clearSegmentTimer(at: idx) },
            onSegmentOffsetChange: { idx, secs in setSegmentOffset(at: idx, seconds: secs) },
            onSegmentPeriodLabel: { idx, label in setSegmentPeriodLabel(at: idx, label: label) },
            onSegmentShowPlusPrefix: { idx, value in setSegmentShowPlusPrefix(at: idx, value: value) },
            onSegmentTimerColor: { idx, hex in setSegmentTimerColor(at: idx, hex: hex) },
            onSegmentTeamColor: { idx, team, hex in setSegmentTeamColor(at: idx, team: team, hex: hex) },
            onAddSegment: { addTimerSegment() },
            onAddSegmentWithRestart: { addTimerSegmentWithRestart(at: currentTime) },
            onRemoveSegment: { idx in removeTimerSegment(at: idx) },
            onAddPenaltyTimer: { team, duration in addPenaltyTimer(team: team, duration: duration, at: currentTime) },
            onRemovePenaltyTimer: { id in deletePenaltyTimer(id: id) },
            onStartTimeout: { team in startTimeout(team: team, at: currentTime) },
            onEndTimeout: { id, time in endTimeout(id: id, at: time) },
            onRemoveTimeout: { id in deleteTimeout(id: id) }
        )
    }

    // MARK: - Actions

    private func setupPlayer() {
        let urls = match.videoURLs
        guard !urls.isEmpty else {
            // 動画未追加: ライブ記録モードとして扱う
            loadState = .noVideo
            return
        }
        loadState = .loading
        Task {
            if let url = urls.first, let size = await ThumbnailGenerator.videoSize(for: url) {
                videoAspectRatio = size.width / size.height
            }
            do {
                playerVM = try await PlayerViewModel.create(urls: urls)
            } catch {
                // 動画はあるが読み込みに失敗 → エラー表示（再試行可能）
                loadState = .failed
            }
        }
    }

    private func videoLoadErrorView() -> some View {
        ContentUnavailableView {
            Label("動画を読み込めませんでした", systemImage: "exclamationmark.triangle")
        } description: {
            Text("動画ファイルが見つからないか、破損している可能性があります。動画管理から追加し直してください。")
        } actions: {
            Button {
                setupPlayer()
            } label: {
                Text("再試行")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func ensureAtLeastOneSegment() {
        if match.timerSegments.isEmpty {
            match.timerSegments = [TimerSegment()]
        }
    }

    private func addGoal(team: Team, points: Int = 1, at timestamp: TimeInterval) {
        let event = ScoreEvent(team: team, timestamp: timestamp, kind: .point, points: points)
        event.match = match
        match.scoreEvents.append(event)
        modelContext.insert(event)
    }

    private func undoLastGoal() {
        guard let lastEvent = match.scoreEvents
            .filter({ $0.kind == .point })
            .sorted(by: { $0.createdAt < $1.createdAt })
            .last else {
            return
        }
        match.scoreEvents.removeAll { $0.id == lastEvent.id }
        modelContext.delete(lastEvent)
    }

    private func addSetWon(team: Team, at timestamp: TimeInterval) {
        let event = ScoreEvent(team: team, timestamp: timestamp, kind: .setWon)
        event.match = match
        match.scoreEvents.append(event)
        modelContext.insert(event)
    }

    private func undoLastSetWon() {
        guard let lastEvent = match.scoreEvents
            .filter({ $0.kind == .setWon })
            .sorted(by: { $0.createdAt < $1.createdAt })
            .last else {
            return
        }
        match.scoreEvents.removeAll { $0.id == lastEvent.id }
        modelContext.delete(lastEvent)
    }

    private func deleteGoal(id: UUID) {
        guard let event = match.scoreEvents.first(where: { $0.id == id }) else { return }
        match.scoreEvents.removeAll { $0.id == id }
        modelContext.delete(event)
    }

    private func updateGoalTimestamp(id: UUID, time: TimeInterval) {
        guard let event = match.scoreEvents.first(where: { $0.id == id }) else { return }
        event.timestamp = time
    }

    // MARK: - PK Actions

    private func addPKKick(team: Team, isGoal: Bool, at timestamp: TimeInterval) {
        var kicks = match.pkKicks
        let order = kicks.filter { $0.team == team }.count + 1
        kicks.append(PKKick(team: team, order: order, isGoal: isGoal, timestamp: timestamp))
        match.pkKicks = kicks
    }

    private func undoLastPKKick() {
        var kicks = match.pkKicks
        guard !kicks.isEmpty else { return }
        kicks.removeLast()
        match.pkKicks = kicks
    }

    private func deletePKKick(id: UUID) {
        match.pkKicks.removeAll { $0.id == id }
    }

    private func updatePKKickTimestamp(id: UUID, time: TimeInterval) {
        var kicks = match.pkKicks
        guard let idx = kicks.firstIndex(where: { $0.id == id }) else { return }
        kicks[idx].timestamp = time
        match.pkKicks = kicks
    }

    // MARK: - Penalty Timer Actions

    private func addPenaltyTimer(team: Team, duration: TimeInterval, at timestamp: TimeInterval) {
        var timers = match.penaltyTimers
        timers.append(PenaltyTimer(team: team, timestamp: timestamp, durationSeconds: duration))
        match.penaltyTimers = timers
    }

    private func deletePenaltyTimer(id: UUID) {
        match.penaltyTimers.removeAll { $0.id == id }
    }

    private func updatePenaltyTimerTimestamp(id: UUID, time: TimeInterval) {
        var timers = match.penaltyTimers
        guard let idx = timers.firstIndex(where: { $0.id == id }) else { return }
        timers[idx].timestamp = time
        match.penaltyTimers = timers
    }

    // MARK: - Timeout Actions

    private func startTimeout(team: Team, at timestamp: TimeInterval) {
        var list = match.timeouts
        list.append(TimeoutEvent(team: team, timestamp: timestamp))
        match.timeouts = list
    }

    private func endTimeout(id: UUID, at time: TimeInterval) {
        var list = match.timeouts
        guard let idx = list.firstIndex(where: { $0.id == id }) else { return }
        list[idx].endTimestamp = time
        match.timeouts = list
    }

    private func deleteTimeout(id: UUID) {
        match.timeouts.removeAll { $0.id == id }
    }

    private func updateTimeoutTimestamp(id: UUID, time: TimeInterval) {
        var list = match.timeouts
        guard let idx = list.firstIndex(where: { $0.id == id }) else { return }
        list[idx].timestamp = time
        match.timeouts = list
    }

    private func deleteHighlightMarker(id: UUID) {
        match.highlightMarkers.removeAll { $0.id == id }
        // ハイライト作成画面でオフにしていた場合の記録も消す
        var settings = match.highlightSettings
        if settings.excludedIDs.remove(id) != nil {
            match.highlightSettings = settings
        }
    }

    private func updateHighlightMarkerTimestamp(id: UUID, time: TimeInterval) {
        var list = match.highlightMarkers
        guard let idx = list.firstIndex(where: { $0.id == id }) else { return }
        list[idx].timestamp = time
        match.highlightMarkers = list
    }

    // MARK: - Segment Actions

    private func setSegmentStart(at index: Int, time: TimeInterval) {
        var segments = match.timerSegments
        guard index < segments.count else { return }
        segments[index].segmentStartTime = time
        // キックオフが区切り開始より前ならクリア
        if let kickoff = segments[index].timerStartTime, kickoff < time {
            segments[index].timerStartTime = nil
        }
        match.timerSegments = segments
    }

    private func setSegmentTimerStart(at index: Int, time: TimeInterval) {
        var segments = match.timerSegments
        guard index < segments.count else { return }
        segments[index].timerStartTime = time
        if let stop = segments[index].timerStopTime, stop <= time {
            segments[index].timerStopTime = nil
        }
        match.timerSegments = segments
    }

    private func setSegmentTimerStop(at index: Int, time: TimeInterval) {
        var segments = match.timerSegments
        guard index < segments.count else { return }
        guard let start = segments[index].timerStartTime, time > start else { return }
        segments[index].timerStopTime = time
        match.timerSegments = segments
    }

    private func clearSegmentTimer(at index: Int) {
        var segments = match.timerSegments
        guard index < segments.count else { return }
        segments[index].segmentStartTime = nil
        segments[index].timerStartTime = nil
        segments[index].timerStopTime = nil
        segments[index].timerStartOffset = nil
        match.timerSegments = segments
    }

    private func setSegmentOffset(at index: Int, seconds: TimeInterval) {
        var segments = match.timerSegments
        guard index < segments.count else { return }
        let clamped = max(0, seconds)
        segments[index].timerStartOffset = clamped > 0 ? clamped : nil
        match.timerSegments = segments
    }

    private func setSegmentPeriodLabel(at index: Int, label: String?) {
        var segments = match.timerSegments
        guard index < segments.count else { return }
        segments[index].periodLabel = label
        match.timerSegments = segments
    }

    private func setSegmentShowPlusPrefix(at index: Int, value: Bool) {
        var segments = match.timerSegments
        guard index < segments.count else { return }
        segments[index].showPlusPrefix = value
        match.timerSegments = segments
    }

    private func setSegmentTimerColor(at index: Int, hex: String?) {
        var segments = match.timerSegments
        guard index < segments.count else { return }
        segments[index].timerColorHex = hex
        match.timerSegments = segments
    }

    private func setSegmentTeamColor(at index: Int, team: Team, hex: String?) {
        var segments = match.timerSegments
        guard index < segments.count else { return }
        switch team {
        case .home: segments[index].homeTeamColorHex = hex
        case .away: segments[index].awayTeamColorHex = hex
        }
        match.timerSegments = segments
    }

    private func addTimerSegment() {
        var segments = match.timerSegments
        segments.append(TimerSegment())
        match.timerSegments = segments
    }

    private func addTimerSegmentWithRestart(at currentTime: TimeInterval) {
        var segments = match.timerSegments

        // 前のセグメントの最終タイマー値を計算し、試合終了を記録
        var lastTimerValue: TimeInterval = 0
        if let lastIdx = segments.indices.last {
            let prev = segments[lastIdx]
            let kickoff = prev.timerStartTime ?? prev.effectiveStartTime ?? 0
            let stop = prev.timerStopTime ?? currentTime
            let elapsed = max(0, stop - kickoff)
            let offset = prev.timerStartOffset ?? 0

            // タイムアウト分を差し引く
            var paused: TimeInterval = 0
            for timeout in match.timeouts {
                paused += timeout.pausedSeconds(from: kickoff, to: stop)
            }
            lastTimerValue = max(0, elapsed - paused) + offset

            // 前セクションの試合終了を記録
            segments[lastIdx].timerStopTime = currentTime
        }

        // 新セクション: 区切り開始 + 開始時間引き継ぎ + キックオフ開始
        var newSegment = TimerSegment()
        newSegment.segmentStartTime = currentTime  // 区切り開始
        newSegment.timerStartTime = currentTime     // キックオフ開始
        newSegment.timerStartOffset = lastTimerValue // 前セクション終了時のタイマー値
        segments.append(newSegment)
        match.timerSegments = segments
    }

    private func removeTimerSegment(at index: Int) {
        var segments = match.timerSegments
        guard segments.count > 1, index < segments.count else { return }
        segments.remove(at: index)
        match.timerSegments = segments
    }

    // MARK: - Live Stopwatch (動画なし時)

    private func startLiveTimer() {
        liveStartDate = Date()
        liveIsRunning = true
    }

    private func pauseLiveTimer() {
        guard liveIsRunning else { return }
        if let start = liveStartDate {
            liveElapsed += Date().timeIntervalSince(start)
        }
        liveStartDate = nil
        liveIsRunning = false
        liveDisplayTime = liveElapsed
    }

    private func resetLiveTimer() {
        liveIsRunning = false
        liveStartDate = nil
        liveElapsed = 0
        liveDisplayTime = 0
    }
}

