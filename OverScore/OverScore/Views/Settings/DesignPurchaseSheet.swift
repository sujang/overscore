import StoreKit
import SwiftUI

/// 別売りデザインの購入画面。選んでいるデザインの単体を主役にし、その下に4種セットを出す
struct DesignPurchaseSheet: View {
    /// どこから開いたか（計測用）
    enum Trigger: String {
        case themePicker, export
    }

    let theme: ScoreboardStyle.Theme
    let trigger: Trigger
    /// 買わずに標準のデザインで続けるとき（書き出しから開いた場合だけ渡す）
    var onUseStandardTheme: (() -> Void)?

    @Environment(EntitlementStore.self) private var entitlements
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    header
                    purchaseSection
                    notes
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
        }
        .onAppear {
            entitlements.errorMessage = nil
            Analytics.designPaywallShown(trigger: trigger.rawValue, theme: theme.rawValue)
        }
        .task { await entitlements.loadProducts() }
        // 購入・復元・承認待ちの完了のどれでも、使えるようになったら閉じる
        .onChange(of: entitlements.canUse(theme)) { _, canUse in
            if canUse { dismiss() }
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            ScoreboardDesignSample(theme: theme, showTimer: true)
                .frame(height: 120)
                .frame(maxWidth: .infinity)
                .background(DesignSampleBackground())
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Text(theme.displayName)
                .font(.title.bold())
            Text(trigger == .export
                ? String(localized: "このデザインで書き出すには購入が必要です")
                : String(localized: "一度の購入で、すべての試合に使えます"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - 購入

    private var purchaseSection: some View {
        VStack(spacing: 12) {
            let single = entitlements.singleProduct(for: theme)
            let pack = offeredPack
            if single == nil && pack == nil {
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
            }
            if let single {
                Button {
                    Task { await entitlements.purchase(single) }
                } label: {
                    Group {
                        if entitlements.isPurchasing {
                            ProgressView()
                        } else {
                            Text("\(theme.displayName) を購入（\(single.displayPrice)）")
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .disabled(entitlements.isPurchasing)
            }
            if let pack {
                packButton(pack)
            }

            if let error = entitlements.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }

            if let onUseStandardTheme {
                Button("標準のデザイン（Dark）で書き出す") {
                    onUseStandardTheme()
                    dismiss()
                }
                .font(.subheadline)
                .disabled(entitlements.isPurchasing)
            }

            Button("購入を復元") {
                Task { await entitlements.restore() }
            }
            .font(.subheadline)
            .disabled(entitlements.isPurchasing)
        }
    }

    private func packButton(_ pack: Product) -> some View {
        Button {
            Task { await entitlements.purchase(pack) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("4種セット").font(.headline)
                        if let packSavings {
                            Text("\(packSavings.formatted(pack.priceFormatStyle))お得")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.yellow))
                                .foregroundStyle(.black)
                        }
                    }
                    Text(verbatim: ScoreboardStyle.Theme.paidDesigns.map(\.displayName).joined(separator: " / "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(pack.displayPrice)
                    .font(.headline)
                    .monospacedDigit()
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(entitlements.isPurchasing)
    }

    /// セットを勧めるか。すでに単体を持っていて、残りを単体でそろえるほうが安い・同じなら出さない
    private var offeredPack: Product? {
        guard let pack = entitlements.designPackProduct else { return nil }
        if entitlements.ownedDesigns.isEmpty { return pack }
        return packSavings == nil ? nil : pack
    }

    /// まだ持っていないデザインを単体でそろえた場合と比べて、セットがいくら安いか
    private var packSavings: Decimal? {
        guard let pack = entitlements.designPackProduct else { return nil }
        let missing = ScoreboardStyle.Theme.paidDesigns.filter { !entitlements.canUse($0) }
        let singles = missing.compactMap { entitlements.singleProduct(for: $0) }
        guard singles.count == missing.count else { return nil }
        let savings = singles.reduce(Decimal(0)) { $0 + $1.price } - pack.price
        return savings > 0 ? savings : nil
    }

    // MARK: - 注意書き

    private var notes: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("買い切りです。追加料金はかかりません。")
            Text("OverScore Pro とは別売りです。Pro をご利用中の方も購入が必要です。")
            if !entitlements.isPro {
                Text("無料版では、購入したデザインの動画にも右下に「OverScore」のロゴが入ります。")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        HStack(spacing: 16) {
            Link("利用規約", destination: EntitlementStore.termsURL)
            Link("プライバシーポリシー", destination: EntitlementStore.privacyURL)
        }
        .font(.caption)
    }
}

/// デザインの見本の背景（芝生に見立てた緑）
struct DesignSampleBackground: View {
    var body: some View {
        LinearGradient(
            colors: [Color(red: 0.24, green: 0.45, blue: 0.27), Color(red: 0.16, green: 0.33, blue: 0.2)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}
