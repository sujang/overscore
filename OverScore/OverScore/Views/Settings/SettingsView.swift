import SwiftUI
import StoreKit

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(EntitlementStore.self) private var entitlements

    @State private var showPaywall = false
    @State private var showManageSubscriptions = false
    @State private var showOfferCodeRedemption = false
    @State private var shareUsageData = !Analytics.isOptedOut

    var body: some View {
        NavigationStack {
            List {
                proSection

                Section("アプリ情報") {
                    HStack {
                        Text("バージョン")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-")
                            .foregroundStyle(.secondary)
                    }
                    Link("利用規約", destination: EntitlementStore.termsURL)
                    Link("プライバシーポリシー", destination: EntitlementStore.privacyURL)
                }

                Section {
                    Toggle("匿名の利用データを送信", isOn: $shareUsageData)
                        .onChange(of: shareUsageData) { _, newValue in
                            Analytics.setOptedOut(!newValue)
                        }
                } footer: {
                    Text("アプリの改善のため、使われた機能の回数などを匿名で集計します。試合名・チーム名・動画が送られることはありません。")
                }

                #if DEBUG
                debugSection
                #endif
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .sheet(isPresented: $showPaywall) {
                ProPaywallView()
            }
            .manageSubscriptionsSheet(isPresented: $showManageSubscriptions)
            .offerCodeRedemption(isPresented: $showOfferCodeRedemption) { _ in
                Task { await entitlements.refreshPurchasedProducts() }
            }
        }
    }

    private var proSection: some View {
        Section {
            if entitlements.isPro {
                HStack {
                    Label("OverScore Pro", systemImage: "star.circle.fill")
                    Spacer()
                    Text(entitlements.activePlanName ?? "")
                        .foregroundStyle(.secondary)
                }
                if entitlements.effectiveLegacyPurchaser && !entitlements.hasActiveSubscription {
                    Text("有料版をご購入いただいた方は、Pro 機能をすべて無料でご利用いただけます。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if entitlements.hasActiveSubscription {
                    Button("サブスクリプションを管理") {
                        showManageSubscriptions = true
                    }
                }
            } else {
                Button {
                    showPaywall = true
                } label: {
                    Label("Pro にアップグレード", systemImage: "star.circle")
                }
                Button("購入を復元") {
                    Task { await entitlements.restore() }
                }
                .disabled(entitlements.isPurchasing)
                Button("オファーコードを使う") {
                    showOfferCodeRedemption = true
                }
            }
        } header: {
            Text("OverScore Pro")
        } footer: {
            if !entitlements.isPro, let error = entitlements.errorMessage {
                Text(error).foregroundStyle(.red)
            }
        }
    }

    #if DEBUG
    private var debugSection: some View {
        Section("デバッグ") {
            Toggle("有料版の購入者として扱う", isOn: Binding(
                get: { entitlements.debugForceLegacy },
                set: { entitlements.debugForceLegacy = $0 }
            ))
            LabeledContent("無料の書き出し（使用済み）", value: "\(FreeExportQuota.usedCount) / \(FreeExportQuota.limit)")
            Button("無料の書き出し回数を0に戻す") {
                FreeExportQuota.reset()
            }
        }
    }
    #endif
}
