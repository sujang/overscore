import SwiftUI
import StoreKit

/// どこから購入画面を開いたか。見出しと、最初に見せる Pro 機能を変える。
enum PaywallTrigger {
    /// 設定・一覧画面など、特定の機能に紐づかない入口
    case general
    /// 書き出し（ウォーターマーク）
    case watermark
    /// ハイライトの切り出す長さ
    case highlightLength
    /// ハイライトのマーカー数の上限
    case markerLimit
    /// 無料の書き出し（FreeExportQuota.limit 回）を使い切った後に書き出そうとした
    case exportLimit

    var headline: String {
        switch self {
        case .exportLimit:
            return String(localized: "書き出しを続けるには Pro へ。一度の購入で、ロゴなしの書き出しがずっと使えます")
        case .general:
            return String(localized: "書き出した動画をそのまま共有できる仕上がりに")
        case .watermark:
            return String(localized: "ウォーターマークなしで、チームや家族に共有しよう")
        case .highlightLength:
            return String(localized: "ハイライトの切り出す長さを自由に調整できます")
        case .markerLimit:
            return String(localized: "無料版のマーカーは1試合\(HighlightSettings.freeMarkerLimit)個までです。Pro なら何個でも付けられます")
        }
    }

    /// 利用状況の集計で使う名前（翻訳しない）
    var analyticsName: String {
        switch self {
        case .general: return "general"
        case .watermark: return "watermark"
        case .highlightLength: return "highlightLength"
        case .markerLimit: return "markerLimit"
        case .exportLimit: return "exportLimit"
        }
    }

    fileprivate var highlightedFeature: ProFeature {
        switch self {
        case .general, .exportLimit: return .unlimitedExports
        case .watermark: return .noWatermark
        case .highlightLength, .markerLimit: return .highlights
        }
    }
}

private enum ProFeature: CaseIterable {
    case unlimitedExports
    case noWatermark
    case highlights
    case future

    var icon: String {
        switch self {
        case .unlimitedExports: return "infinity"
        case .noWatermark: return "drop.triangle"
        case .highlights: return "film.stack"
        case .future: return "sparkles"
        }
    }

    var title: String {
        switch self {
        case .unlimitedExports: return String(localized: "書き出しの回数が無制限に")
        case .noWatermark: return String(localized: "ウォーターマークなしで書き出し")
        case .highlights: return String(localized: "ハイライト作成をもっと自由に")
        case .future: return String(localized: "今後追加する Pro 機能")
        }
    }

    var detail: String {
        switch self {
        case .unlimitedExports: return String(localized: "無料版で書き出せるのは\(FreeExportQuota.limit)回までです")
        case .noWatermark: return String(localized: "右下の「OverScore」表示が入らなくなります")
        case .highlights: return String(localized: "切り出す長さを調整でき、マーカーを何個でも付けられます（無料版は1試合3個まで）")
        case .future: return String(localized: "これから追加する Pro 機能も追加料金なしで使えます")
        }
    }
}

/// OverScore Pro の購入画面
struct ProPaywallView: View {
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(\.dismiss) private var dismiss

    var trigger: PaywallTrigger = .general

    /// 無料トライアルを使えるサブスクの productID
    @State private var trialEligibleIDs: Set<String> = []
    /// 選択中のプラン（既定は買い切り）
    @State private var selectedID: String = EntitlementStore.ProductID.lifetime

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    header
                    featureList
                    if entitlements.isPro {
                        alreadyProView
                    } else {
                        productSection
                    }
                    footer
                }
                .padding()
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .onAppear {
                Analytics.paywallShown(trigger: trigger.analyticsName)
            }
            .onDisappear {
                // 購入・復元せずに閉じた
                if !entitlements.isPro {
                    Analytics.paywallDismissed(trigger: trigger.analyticsName)
                }
            }
            .task {
                await entitlements.loadProducts()
                await loadTrialEligibility()
                if entitlements.product(for: selectedID) == nil, let first = entitlements.products.first {
                    selectedID = first.id
                }
            }
        }
    }

    // MARK: - Header / Features

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "star.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.yellow)
            Text("OverScore Pro")
                .font(.largeTitle.bold())
            Text(trigger.headline)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    /// 開いた理由に関係する機能を先頭に出す
    private var orderedFeatures: [ProFeature] {
        let first = trigger.highlightedFeature
        return [first] + ProFeature.allCases.filter { $0 != first }
    }

    private var featureList: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(orderedFeatures, id: \.self) { feature in
                featureRow(feature, emphasized: feature == trigger.highlightedFeature && trigger != .general)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
    }

    private func featureRow(_ feature: ProFeature, emphasized: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: feature.icon)
                .font(.title3)
                .foregroundStyle(emphasized ? Color.yellow : Color.accentColor)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.title).font(.headline)
                Text(feature.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "checkmark")
                .font(.subheadline.bold())
                .foregroundStyle(.green)
        }
    }

    // MARK: - Plans

    @ViewBuilder
    private var productSection: some View {
        VStack(spacing: 12) {
            if entitlements.products.isEmpty {
                if entitlements.isLoadingProducts {
                    ProgressView("読み込み中...")
                } else {
                    Text("商品情報を取得できませんでした。通信環境を確認してください。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("再読み込み") {
                        Task { await entitlements.loadProducts() }
                    }
                }
            } else {
                ForEach(entitlements.products, id: \.id) { product in
                    planCard(product)
                }
                if let selected = entitlements.product(for: selectedID) {
                    purchaseButton(selected)
                }
            }

            if let error = entitlements.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }

            Button("購入を復元") {
                Task { await entitlements.restore() }
            }
            .font(.subheadline)
            .disabled(entitlements.isPurchasing)
        }
    }

    private func planCard(_ product: Product) -> some View {
        let isSelected = product.id == selectedID
        let badge = planBadge(for: product)
        return Button {
            if selectedID != product.id {
                selectedID = product.id
                Analytics.paywallPlanSelected(productID: product.id)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(planTitle(for: product)).font(.headline)
                        if let badge {
                            Text(badge)
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.yellow))
                                .foregroundStyle(.black)
                        }
                    }
                    if let note = planNote(for: product) {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(priceText(for: product))
                    .font(.headline)
                    .monospacedDigit()
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color(.secondarySystemBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(entitlements.isPurchasing)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func purchaseButton(_ product: Product) -> some View {
        VStack(spacing: 6) {
            Button {
                Analytics.paywallPurchaseTapped(productID: product.id, trigger: trigger.analyticsName)
                Task {
                    if await entitlements.purchase(product) {
                        dismiss()
                    }
                }
            } label: {
                Group {
                    if entitlements.isPurchasing {
                        ProgressView()
                    } else {
                        Text(purchaseButtonTitle(for: product))
                    }
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .disabled(entitlements.isPurchasing)

            Text(purchaseCaption(for: product))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 4)
    }

    private func planTitle(for product: Product) -> String {
        switch product.id {
        case EntitlementStore.ProductID.yearly: return String(localized: "年額プラン")
        case EntitlementStore.ProductID.monthly: return String(localized: "月額プラン")
        case EntitlementStore.ProductID.lifetime: return String(localized: "買い切り")
        default: return product.displayName
        }
    }

    /// 買い切りに「おすすめ」（購入画面の主役）
    private func planBadge(for product: Product) -> String? {
        product.id == EntitlementStore.ProductID.lifetime ? String(localized: "おすすめ") : nil
    }

    private func planNote(for product: Product) -> String? {
        switch product.id {
        case EntitlementStore.ProductID.lifetime:
            return String(localized: "一度の購入でずっと使えます")
        case EntitlementStore.ProductID.yearly:
            let monthly = String(localized: "月あたり\(monthlyEquivalent(of: product))")
            if let trial = trialText(for: product) {
                return "\(trial)・\(monthly)"
            }
            return monthly
        default:
            return trialText(for: product)
        }
    }

    private func trialText(for product: Product) -> String? {
        guard let period = trialPeriod(for: product) else { return nil }
        return String(localized: "\(periodText(period))の無料トライアル")
    }

    private func trialPeriod(for product: Product) -> Product.SubscriptionPeriod? {
        ProPricing.trialPeriod(for: product, eligibleIDs: trialEligibleIDs)
    }

    private func priceText(for product: Product) -> String {
        ProPricing.priceText(for: product)
    }

    private func purchaseButtonTitle(for product: Product) -> String {
        ProPricing.purchaseButtonTitle(for: product, eligibleIDs: trialEligibleIDs)
    }

    private func purchaseCaption(for product: Product) -> String {
        ProPricing.purchaseCaption(for: product, eligibleIDs: trialEligibleIDs)
    }

    /// 年額の月あたりの金額（通貨の書式は App Store の価格に合わせる）
    private func monthlyEquivalent(of product: Product) -> String {
        (product.price / 12).formatted(product.priceFormatStyle)
    }

    private func periodText(_ period: Product.SubscriptionPeriod) -> String {
        ProPricing.periodText(period)
    }

    private func loadTrialEligibility() async {
        trialEligibleIDs = await ProPricing.trialEligibleIDs(in: entitlements.products)
    }

    private var alreadyProView: some View {
        VStack(spacing: 8) {
            Label("Pro をご利用中です", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(.green)
            if let plan = entitlements.activePlanName {
                Text(plan)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Text("サブスクリプションは、期間終了の24時間前までに解約しない限り自動で更新されます。解約は App Store のアカウント設定から行えます。無料トライアル中に解約した場合、料金はかかりません。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 16) {
                Link("利用規約", destination: EntitlementStore.termsURL)
                Link("プライバシーポリシー", destination: EntitlementStore.privacyURL)
            }
            .font(.caption)
        }
    }
}

// MARK: - 価格表示の共通処理

/// 購入画面と書き出し後の Pro 案内で、価格・トライアルの表示をそろえる
enum ProPricing {
    static func priceText(for product: Product) -> String {
        switch product.id {
        case EntitlementStore.ProductID.yearly: return String(localized: "\(product.displayPrice)/年")
        case EntitlementStore.ProductID.monthly: return String(localized: "\(product.displayPrice)/月")
        default: return product.displayPrice
        }
    }

    static func periodText(_ period: Product.SubscriptionPeriod) -> String {
        switch period.unit {
        case .day: return String(localized: "\(period.value)日間")
        case .week: return String(localized: "\(period.value)週間")
        case .month: return String(localized: "\(period.value)か月")
        case .year: return String(localized: "\(period.value)年")
        @unknown default: return ""
        }
    }

    /// 無料トライアルを使えるサブスクの productID
    static func trialEligibleIDs(in products: [Product]) async -> Set<String> {
        var ids: Set<String> = []
        for product in products {
            if let subscription = product.subscription,
               subscription.introductoryOffer != nil,
               await subscription.isEligibleForIntroOffer {
                ids.insert(product.id)
            }
        }
        return ids
    }

    static func trialPeriod(for product: Product, eligibleIDs: Set<String>) -> Product.SubscriptionPeriod? {
        guard eligibleIDs.contains(product.id),
              let offer = product.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else { return nil }
        return offer.period
    }

    static func purchaseButtonTitle(for product: Product, eligibleIDs: Set<String>) -> String {
        if let period = trialPeriod(for: product, eligibleIDs: eligibleIDs) {
            return String(localized: "\(periodText(period))無料で試す")
        }
        if product.id == EntitlementStore.ProductID.lifetime {
            return String(localized: "\(product.displayPrice)で購入")
        }
        return String(localized: "Pro を始める")
    }

    /// 購入ボタンの下に、支払いの条件を短く出す
    static func purchaseCaption(for product: Product, eligibleIDs: Set<String>) -> String {
        switch product.id {
        case EntitlementStore.ProductID.lifetime:
            return String(localized: "追加料金や自動更新はありません")
        default:
            if let period = trialPeriod(for: product, eligibleIDs: eligibleIDs) {
                return String(localized: "\(periodText(period))後に\(priceText(for: product))。期間中はいつでも解約できます")
            }
            return String(localized: "\(priceText(for: product))。いつでも解約できます")
        }
    }
}

// MARK: - 書き出し後の Pro 案内

/// 書き出し完了後に出すハーフシート。書き出した動画の右下をロゴあり・なしで並べて見せ、年額プランへ誘導する
struct ProComparisonSheet: View {
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(\.dismiss) private var dismiss

    /// 「今はこのまま◯◯」で続ける操作
    enum ContinueAction: String, Identifiable {
        case save
        case share

        var id: String { rawValue }
    }

    let comparison: ExportViewModel.WatermarkComparison
    /// 「今はこのまま保存／共有」のどちらを出すか。共有・保存を押したときに出す場合はその操作に合わせる
    var continueAction: ContinueAction = .save
    /// 「今はこのまま保存／共有」
    let onContinueFree: (ContinueAction) -> Void
    /// Pro になった後（購入・復元）。ロゴなしで書き出し直す
    let onBecamePro: () -> Void

    @State private var trialEligibleIDs: Set<String> = []
    @State private var showPaywall = false

    /// 比較シートで直接買えるのは買い切り（購入画面の主役）
    private var lifetime: Product? {
        entitlements.product(for: EntitlementStore.ProductID.lifetime)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Text("ロゴなしで仕上げませんか？")
                        .font(.title3.bold())
                        .multilineTextAlignment(.center)

                    HStack(alignment: .top, spacing: 10) {
                        comparisonImage(comparison.withLogo, label: String(localized: "ロゴあり（無料版）"), isPro: false)
                        comparisonImage(comparison.withoutLogo, label: String(localized: "ロゴなし（Pro）"), isPro: true)
                    }

                    Text("Pro にすると、この動画をそのままロゴなしで書き出し直します。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    // 無料で書き出せるのが今回で最後なら、次から購入が必要なことを伝える
                    if FreeExportQuota.isExhausted {
                        Text("無料で書き出せるのはここまでです。これからも書き出すには OverScore Pro をご利用ください")
                            .font(.subheadline.weight(.semibold))
                            .multilineTextAlignment(.center)
                    }

                    purchaseSection

                    Button(continueAction == .share ? String(localized: "今はこのまま共有") : String(localized: "今はこのまま保存")) {
                        Analytics.comparisonContinuedFree(action: continueAction.rawValue)
                        onContinueFree(continueAction)
                        dismiss()
                    }
                    .font(.subheadline)
                    .disabled(entitlements.isPurchasing)
                }
                .padding()
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .onAppear {
                Analytics.paywallShown(trigger: "comparison")
            }
            .onDisappear {
                if !entitlements.isPro {
                    Analytics.paywallDismissed(trigger: "comparison")
                }
            }
            .task {
                await entitlements.loadProducts()
                trialEligibleIDs = await ProPricing.trialEligibleIDs(in: entitlements.products)
            }
            .sheet(isPresented: $showPaywall, onDismiss: finishIfPro) {
                ProPaywallView(trigger: .watermark)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func comparisonImage(_ image: UIImage, label: String, isPro: Bool) -> some View {
        VStack(spacing: 6) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(isPro ? Color.yellow : Color.clear, lineWidth: 2)
                )
            Label(label, systemImage: isPro ? "star.circle.fill" : "drop.triangle")
                .font(.caption.weight(isPro ? .bold : .regular))
                .foregroundStyle(isPro ? Color.primary : Color.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var purchaseSection: some View {
        VStack(spacing: 6) {
            if let lifetime {
                Button {
                    Analytics.paywallPurchaseTapped(productID: lifetime.id, trigger: "comparison")
                    Task {
                        if await entitlements.purchase(lifetime) {
                            finishIfPro()
                        }
                    }
                } label: {
                    Group {
                        if entitlements.isPurchasing {
                            ProgressView()
                        } else {
                            Text(ProPricing.purchaseButtonTitle(for: lifetime, eligibleIDs: trialEligibleIDs))
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .disabled(entitlements.isPurchasing)

                Text(String(localized: "買い切り") + "・" + ProPricing.purchaseCaption(for: lifetime, eligibleIDs: trialEligibleIDs))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if let error = entitlements.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                Button("年額プラン（1週間無料）など、ほかのプランを見る") { showPaywall = true }
                    .font(.subheadline)
                    .disabled(entitlements.isPurchasing)
            } else if entitlements.isLoadingProducts {
                ProgressView()
            } else {
                Button {
                    showPaywall = true
                } label: {
                    Text("Pro について見る")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func finishIfPro() {
        guard entitlements.isPro else { return }
        dismiss()
        onBecamePro()
    }
}
