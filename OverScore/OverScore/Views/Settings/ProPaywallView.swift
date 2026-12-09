import SwiftUI
import StoreKit

/// OverScore Pro の購入画面
struct ProPaywallView: View {
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(\.dismiss) private var dismiss

    /// 無料トライアルを使えるサブスクの productID
    @State private var trialEligibleIDs: Set<String> = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    header
                    featureList
                    if entitlements.isPro {
                        alreadyProView
                    } else {
                        productButtons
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
                    Button("閉じる") { dismiss() }
                }
            }
            .task {
                await entitlements.loadProducts()
                await loadTrialEligibility()
            }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "star.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.yellow)
            Text("OverScore Pro")
                .font(.largeTitle.bold())
            Text("書き出した動画をそのまま共有できる仕上がりに")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    private var featureList: some View {
        VStack(alignment: .leading, spacing: 14) {
            featureRow(
                icon: "drop.triangle",
                title: String(localized: "ウォーターマークなしで書き出し"),
                detail: String(localized: "右下の「OverScore」表示が入らなくなります")
            )
            featureRow(
                icon: "film.stack",
                title: String(localized: "ハイライト作成をもっと自由に"),
                detail: String(localized: "切り出す長さを調整でき、マーカーを何個でも付けられます（無料版は1試合3個まで）")
            )
            featureRow(
                icon: "sparkles",
                title: String(localized: "今後追加する Pro 機能"),
                detail: String(localized: "これから追加する Pro 機能も追加料金なしで使えます")
            )
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
    }

    private func featureRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var productButtons: some View {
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
                    productButton(product)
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

    private func productButton(_ product: Product) -> some View {
        let isRecommended = product.id == EntitlementStore.ProductID.yearly
        return Button {
            Task {
                if await entitlements.purchase(product) {
                    dismiss()
                }
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(planTitle(for: product)).font(.headline)
                        if isRecommended {
                            Text("おすすめ")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.yellow))
                                .foregroundStyle(.black)
                        }
                    }
                    if let note = planNote(for: product) {
                        Text(note).font(.caption)
                    }
                }
                Spacer()
                Text(priceText(for: product))
                    .font(.headline)
                    .monospacedDigit()
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(isRecommended ? Color.accentColor : Color.gray.opacity(0.6))
        .disabled(entitlements.isPurchasing)
    }

    private func planTitle(for product: Product) -> String {
        switch product.id {
        case EntitlementStore.ProductID.yearly: return String(localized: "年額プラン")
        case EntitlementStore.ProductID.monthly: return String(localized: "月額プラン")
        case EntitlementStore.ProductID.lifetime: return String(localized: "買い切り")
        default: return product.displayName
        }
    }

    private func planNote(for product: Product) -> String? {
        switch product.id {
        case EntitlementStore.ProductID.lifetime:
            return String(localized: "一度の購入でずっと使えます")
        default:
            let notes = [trialNote(for: product), savingsNote(for: product)].compactMap { $0 }
            return notes.isEmpty ? nil : notes.joined(separator: " ・ ")
        }
    }

    private func trialNote(for product: Product) -> String? {
        guard trialEligibleIDs.contains(product.id),
              let offer = product.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else { return nil }
        return String(localized: "\(periodText(offer.period))の無料トライアル")
    }

    /// 年額プランが月額プランを12か月続けるよりどれだけ安いか
    private func savingsNote(for product: Product) -> String? {
        guard product.id == EntitlementStore.ProductID.yearly,
              let monthly = entitlements.product(for: EntitlementStore.ProductID.monthly),
              monthly.price > 0 else { return nil }
        let monthlyTotal = monthly.price * 12
        let ratio = (monthlyTotal - product.price) / monthlyTotal
        let percent = Int(truncating: (ratio * 100) as NSDecimalNumber)
        guard percent >= 5 else { return nil }
        let percentText = (Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)))
        return String(localized: "月額より\(percentText)お得")
    }

    private func priceText(for product: Product) -> String {
        switch product.id {
        case EntitlementStore.ProductID.yearly: return String(localized: "\(product.displayPrice)/年")
        case EntitlementStore.ProductID.monthly: return String(localized: "\(product.displayPrice)/月")
        default: return product.displayPrice
        }
    }

    private func periodText(_ period: Product.SubscriptionPeriod) -> String {
        switch period.unit {
        case .day: return String(localized: "\(period.value)日間")
        case .week: return String(localized: "\(period.value)週間")
        case .month: return String(localized: "\(period.value)か月")
        case .year: return String(localized: "\(period.value)年")
        @unknown default: return ""
        }
    }

    private func loadTrialEligibility() async {
        var ids: Set<String> = []
        for product in entitlements.products {
            if let subscription = product.subscription,
               subscription.introductoryOffer != nil,
               await subscription.isEligibleForIntroOffer {
                ids.insert(product.id)
            }
        }
        trialEligibleIDs = ids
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
