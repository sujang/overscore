import SwiftUI
import SwiftData

struct MatchListView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(Router.self) private var router
    @Environment(EntitlementStore.self) private var entitlements
    /// 有料版の購入者へ Pro 付与のお知らせを表示済みか
    @AppStorage("legacyProNoticeShown") private var legacyProNoticeShown = false
    @State private var showLegacyProNotice = false
    /// 旧価格で買い切りを購入した人へ、デザイン付与のお知らせを表示済みか
    @AppStorage("lifetimeDesignBonusNoticeShown") private var lifetimeDesignBonusNoticeShown = false
    @State private var showLifetimeDesignBonusNotice = false
    @Query(sort: \Match.createdAt, order: .reverse) private var matches: [Match]
    @State private var showDeleteConfirmation = false
    @State private var matchToDelete: Match?
    @State private var showSettings = false
    @State private var showPaywall = false
    /// 入力途中の新規試合（動画の取り込み中にアプリが終了した場合などに残る）
    @State private var draft: MatchDraft?
    @State private var showDiscardDraftConfirmation = false

    var body: some View {
        Group {
            if matches.isEmpty {
                emptyStateView
            } else {
                matchList
            }
        }
        .safeAreaInset(edge: .top) {
            if let draft {
                draftBanner(draft)
            }
        }
        .onAppear {
            draft = MatchDraftStore.load()
        }
        .navigationTitle("OverScore")
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("設定", systemImage: "gearshape") {
                    showSettings = true
                }
            }
            if !entitlements.isPro {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showPaywall = true
                    } label: {
                        Label("Pro", systemImage: "star.circle.fill")
                            .labelStyle(.titleAndIcon)
                            .font(.subheadline.bold())
                            .foregroundStyle(.yellow)
                    }
                    .accessibilityLabel("OverScore Pro")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("新しい試合", systemImage: "plus") {
                    router.navigate(to: .sportSelect)
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showPaywall) {
            ProPaywallView()
        }
        .onChange(of: entitlements.effectiveLegacyPurchaser, initial: true) { _, isLegacy in
            if isLegacy && !legacyProNoticeShown {
                showLegacyProNotice = true
            }
        }
        .onChange(of: entitlements.boughtLifetimeAtOldPrice, initial: true) { _, bought in
            if bought && !lifetimeDesignBonusNoticeShown && !showLegacyProNotice {
                showLifetimeDesignBonusNotice = true
            }
        }
        .alert("買い切りをご購入いただいた方へ", isPresented: $showLifetimeDesignBonusNotice) {
            Button("OK") { lifetimeDesignBonusNoticeShown = true }
        } message: {
            Text("買い切りの価格を見直しました。以前の価格でご購入いただいたお礼として、別売りのスコアボードデザイン（LED・Stadium・Neon・Chalk）をすべて無料でお使いいただけます。")
        }
        .alert("ご購入ありがとうございます", isPresented: $showLegacyProNotice) {
            Button("OK") { legacyProNoticeShown = true }
        } message: {
            Text("有料版をご購入いただいた方は、OverScore Pro の機能（ウォーターマークなしの書き出し、今後追加する Pro 機能）をすべて無料でご利用いただけます。")
        }
        .alert("試合を削除", isPresented: $showDeleteConfirmation) {
            Button("削除", role: .destructive) {
                if let match = matchToDelete {
                    deleteMatch(match)
                }
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("この試合データを削除しますか？元に戻すことはできません。")
        }
        .alert("入力途中の試合を破棄", isPresented: $showDiscardDraftConfirmation) {
            Button("破棄", role: .destructive) {
                MatchDraftStore.discard()
                draft = nil
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("入力した内容と読み込み済みの動画を削除します。元に戻すことはできません。")
        }
    }

    private func draftBanner(_ draft: MatchDraft) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("入力途中の試合があります", systemImage: "square.and.pencil")
                .font(.subheadline.weight(.semibold))
            Text(draftSummary(draft))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            HStack {
                Button {
                    router.navigate(to: .resumeMatchSetup)
                } label: {
                    Text("続きから")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button(role: .destructive) {
                    showDiscardDraftConfirmation = true
                } label: {
                    Text("破棄")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
        .padding(.horizontal)
        .padding(.top, 8)
        .background(.bar)
    }

    /// 例: "⚽️ FC東京 vs FC大阪 · 動画 2本"
    private func draftSummary(_ draft: MatchDraft) -> String {
        let unnamed = String(localized: "未入力")
        let home = draft.homeTeamName.trimmingCharacters(in: .whitespaces)
        let away = draft.awayTeamName.trimmingCharacters(in: .whitespaces)
        var parts = ["\(draft.sportType.emoji) \(home.isEmpty ? unnamed : home) vs \(away.isEmpty ? unnamed : away)"]
        if !draft.videos.isEmpty {
            parts.append(String(localized: "動画 \(draft.videos.count)本"))
        }
        return parts.joined(separator: " · ")
    }

    private var emptyStateView: some View {
        VStack(spacing: 0) {
            // 仕上がりの見本と3ステップ（実験 onboardingV1 の B を採用。experiments/conversion/2026-12-15_onboarding_v1.md）
            FirstRunGuideView()
                .frame(maxHeight: .infinity)

            Button {
                router.navigate(to: .sportSelect)
            } label: {
                Label("新しい試合", systemImage: "plus")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .padding()
        }
    }

    private var matchList: some View {
        List {
            ForEach(matches) { match in
                Button {
                    router.navigate(to: .matchDetail(match))
                } label: {
                    MatchRowView(match: match)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        matchToDelete = match
                        showDeleteConfirmation = true
                    } label: {
                        Label("削除", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.plain)
        .safeAreaInset(edge: .bottom) {
            Button {
                router.navigate(to: .sportSelect)
            } label: {
                Label("新しい試合", systemImage: "plus")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .padding()
            .background(.bar)
        }
    }

    private func deleteMatch(_ match: Match) {
        for url in match.videoURLs {
            VideoImportService.deleteVideo(at: url)
        }
        modelContext.delete(match)
        matchToDelete = nil
    }
}

/// 試合が0件のときの使い方の案内。
/// 何ができるか（中継風のスコアボード）と、最初に試合の動画が要ること、無料で書き出せる回数を伝える
private struct FirstRunGuideView: View {
    @Environment(EntitlementStore.self) private var entitlements

    private static let sampleStyle: ScoreboardStyle = {
        var style = ScoreboardStyle()
        SportType.soccer.applyPreset(to: &style)
        return style
    }()

    /// 見本の背景（芝のピッチ）。動画のサムネイルの代わりに描く
    private static let samplePitch: UIImage = {
        let size = CGSize(width: 640, height: 360)
        return UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            let stripeWidth = size.width / 8
            for i in 0..<8 {
                UIColor(red: 0.16, green: i.isMultiple(of: 2) ? 0.52 : 0.47, blue: 0.22, alpha: 1).setFill()
                cg.fill(CGRect(x: CGFloat(i) * stripeWidth, y: 0, width: stripeWidth, height: size.height))
            }
            UIColor.white.withAlphaComponent(0.8).setStroke()
            cg.setLineWidth(3)
            cg.stroke(CGRect(x: 24, y: 24, width: size.width - 48, height: size.height - 48))
            cg.move(to: CGPoint(x: size.width / 2, y: 24))
            cg.addLine(to: CGPoint(x: size.width / 2, y: size.height - 24))
            cg.strokePath()
            cg.strokeEllipse(in: CGRect(x: size.width / 2 - 50, y: size.height / 2 - 50, width: 100, height: 100))
        }
    }()

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("撮った試合が、中継風の動画に")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)

                ScoreboardPreviewView(
                    homeTeamName: "FC BLUE",
                    awayTeamName: "FC RED",
                    homeScore: 2,
                    awayScore: 1,
                    style: Self.sampleStyle,
                    thumbnail: Self.samplePitch
                )
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: 420)
                .accessibilityLabel(Text("仕上がりの見本"))

                VStack(alignment: .leading, spacing: 14) {
                    stepRow(1, systemImage: "photo.on.rectangle", text: String(localized: "カメラロールの試合動画を選ぶ"))
                    stepRow(2, systemImage: "hand.tap", text: String(localized: "ゴールの場面で得点をタップ"))
                    stepRow(3, systemImage: "square.and.arrow.up", text: String(localized: "スコアボード入りで書き出し"))
                }
                .padding()
                .frame(maxWidth: 420, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))

                Text("撮影した試合の動画（カメラロール）を使います")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if !entitlements.isPro {
                    Text("書き出しは\(FreeExportQuota.limit)回まで無料でお試しいただけます。その後は OverScore Pro（買い切り）で書き出せます")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func stepRow(_ number: Int, systemImage: String, text: String) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: "\(number)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.accentColor))
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)
            Text(text)
                .font(.subheadline)
            Spacer(minLength: 0)
        }
    }
}

