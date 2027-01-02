import Foundation
import Security
import StoreKit

/// Pro 機能の利用権を管理する。
///
/// Pro になる条件は次のどちらか。
/// - 有料配信時代にアプリを購入したユーザー（`isLegacyPurchaser`）
/// - アプリ内課金で Pro（月額・年額・買い切り）を購入したユーザー
///
/// スコアボードの追加デザインは Pro とは別売りで、互いに影響しない。
@MainActor
@Observable
final class EntitlementStore {
    enum ProductID {
        static let monthly = "com.sujang.overscore.pro.monthly"
        static let yearly = "com.sujang.overscore.pro.yearly"
        static let lifetime = "com.sujang.overscore.pro.lifetime"

        // スコアボードの追加デザイン（買い切り、Pro とは別売り）
        static let designLED = "com.sujang.overscore.design.led"
        static let designStadium = "com.sujang.overscore.design.stadium"
        static let designNeon = "com.sujang.overscore.design.neon"
        static let designChalk = "com.sujang.overscore.design.chalk"
        /// 上の4種のセット。あとから出すデザインは含まない
        static let designPack1 = "com.sujang.overscore.designpack.vol1"

        /// Pro が有効になる商品。月額は購入画面に出さないが、契約中の人の利用は続くよう判定には含める
        static let pro: [String] = [lifetime, yearly, monthly]
        /// 購入画面に出す商品（表示順）。買い切りを主役にし、年額は「まず安く始めたい人」向けに2番手
        static let offered: [String] = [lifetime, yearly]
        static let all: [String] = pro + DesignCatalog.productIDs
    }

    /// どの商品を買うとどのデザインが使えるか。単体かセットのどちらかを持っていれば使える。
    /// 商品を増やすときは ProductID とこの表に足す。
    enum DesignCatalog {
        static let unlocks: [(productID: String, designs: Set<ScoreboardStyle.Theme>)] = [
            (ProductID.designLED, [.led]),
            (ProductID.designStadium, [.stadium]),
            (ProductID.designNeon, [.neon]),
            (ProductID.designChalk, [.chalk]),
            (ProductID.designPack1, [.led, .stadium, .neon, .chalk]),
        ]

        static var productIDs: [String] { unlocks.map(\.productID) }

        static func contains(_ productID: String) -> Bool {
            productIDs.contains(productID)
        }

        /// 購入済みの商品で使えるデザイン
        static func designs(unlockedBy purchased: Set<String>) -> Set<ScoreboardStyle.Theme> {
            unlocks.reduce(into: []) { result, entry in
                if purchased.contains(entry.productID) { result.formUnion(entry.designs) }
            }
        }
    }

    /// 無料配信に切り替えた最初のリリースのビルド番号（CFBundleVersion）。
    /// これより前のビルドを最初にダウンロードしたユーザーは、有料でアプリを購入しているので Pro を付与する。
    /// 有料のまま別のビルドを公開した場合は、この値も引き上げること。
    nonisolated static let firstFreeBuild = 98

    /// 無料化の日時（App Store Connect で価格を無料にする予定の日時）。
    /// 無料化ビルドの公開から価格変更が反映されるまでの間に、有料で購入したユーザーを救うための補助判定。
    /// 決まったら設定する。nil の間はビルド番号だけで判定する。
    nonisolated static let paidUntil: Date? = nil

    /// 買い切りを旧価格（¥4,800 / $29.99）で販売していた期限。
    /// これより前に買い切りを購入した人には、値下げのお詫びとして別売りデザインをすべて付ける。
    /// App Store Connect で買い切りを値下げするのは、この日時以降にすること（前倒しすると値下げ後の購入者にも付いてしまう）。
    /// 2027-01-15 00:00 JST。値下げが遅れた場合は、その間の購入者も対象にするため実際の値下げ日時に合わせて引き上げる。
    nonisolated static let lifetimeOldPriceUntil = Date(timeIntervalSince1970: 1_799_938_800)

    /// 利用規約（Apple 標準 EULA）とプライバシーポリシー
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let privacyURL = URL(string: "https://sujang.github.io/overscore/privacy.html")!

    /// 購入画面に出す Pro の商品（表示順）。別売りのデザインと月額は含めない
    private(set) var products: [Product] = []
    /// 別売りデザインの商品（表示順は DesignCatalog の順）
    private(set) var designProducts: [Product] = []
    private(set) var purchasedProductIDs: Set<String> = []
    /// 旧価格の期限より前に買い切りを購入した（デザインをすべて付ける対象）
    private(set) var boughtLifetimeAtOldPrice = false
    private(set) var isLegacyPurchaser = false
    private(set) var isLoadingProducts = false
    /// すべての商品情報を読み込めたか
    @ObservationIgnored private var hasLoadedAllProducts = false
    private(set) var isPurchasing = false
    var errorMessage: String?

    #if DEBUG
    /// デバッグ用: 有料配信時代の購入者として扱う
    var debugForceLegacy = false {
        didSet { UserDefaults.standard.set(debugForceLegacy, forKey: Keys.debugForceLegacy) }
    }
    #endif

    var isPro: Bool {
        effectiveLegacyPurchaser || !purchasedProductIDs.isDisjoint(with: ProductID.pro)
    }

    /// 購入済みのデザイン。Pro や有料版の購入者特典には含まれない。
    /// 例外として、旧価格で買い切りを購入した人にはすべて付ける
    var ownedDesigns: Set<ScoreboardStyle.Theme> {
        if boughtLifetimeAtOldPrice { return Set(ScoreboardStyle.Theme.paidDesigns) }
        return DesignCatalog.designs(unlockedBy: purchasedProductIDs)
    }

    /// そのテーマで書き出せるか（標準のテーマはいつでも使える）
    func canUse(_ theme: ScoreboardStyle.Theme) -> Bool {
        !theme.isPaidDesign || ownedDesigns.contains(theme)
    }

    /// そのデザインだけの商品（読み込み済みのとき）
    func singleProduct(for design: ScoreboardStyle.Theme) -> Product? {
        guard let id = DesignCatalog.unlocks.first(where: { $0.designs == [design] })?.productID else { return nil }
        return designProducts.first { $0.id == id }
    }

    /// 4種セット（読み込み済みのとき）
    var designPackProduct: Product? {
        designProducts.first { $0.id == ProductID.designPack1 }
    }

    var effectiveLegacyPurchaser: Bool {
        #if DEBUG
        if debugForceLegacy { return true }
        #endif
        return isLegacyPurchaser
    }

    /// 現在有効なプランの表示名（設定画面用）
    var activePlanName: String? {
        if purchasedProductIDs.contains(ProductID.lifetime) { return String(localized: "買い切り") }
        if purchasedProductIDs.contains(ProductID.yearly) { return String(localized: "年額プラン") }
        if purchasedProductIDs.contains(ProductID.monthly) { return String(localized: "月額プラン") }
        if effectiveLegacyPurchaser { return String(localized: "購入者特典") }
        return nil
    }

    var hasActiveSubscription: Bool {
        purchasedProductIDs.contains(ProductID.yearly) || purchasedProductIDs.contains(ProductID.monthly)
    }

    func product(for id: String) -> Product? {
        products.first { $0.id == id }
    }

    private enum Keys {
        static let legacyPurchaser = "entitlement.legacyPurchaser"
        static let debugForceLegacy = "entitlement.debugForceLegacy"
    }

    /// アプリ起動中ずっと購入の更新（他端末での購入・返金・更新）を監視する
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    /// App Store のアプリページ（プロモーション表示）から始まった購入を受け取る
    @ObservationIgnored private var purchaseIntentsTask: Task<Void, Never>?

    init() {
        // 一度判定できた購入者特典は保存しておき、オフラインでも Pro として扱う
        isLegacyPurchaser = UserDefaults.standard.bool(forKey: Keys.legacyPurchaser)
        #if DEBUG
        debugForceLegacy = UserDefaults.standard.bool(forKey: Keys.debugForceLegacy)
        #endif

        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await self?.refreshPurchasedProducts()
            }
        }

        purchaseIntentsTask = Task { [weak self] in
            for await intent in PurchaseIntent.intents {
                await self?.purchase(intent.product)
            }
        }

        Task {
            await refreshLegacyPurchase()
            await refreshPurchasedProducts()
            await loadProducts()
        }
    }

    // MARK: - Products

    /// 商品情報を読み込む。一部の商品しか返ってこなかったとき（公開直後など）は、次に呼ばれたときに取り直す
    func loadProducts() async {
        guard !hasLoadedAllProducts, !isLoadingProducts else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }

        do {
            let loaded = try await Product.products(for: ProductID.all)
            hasLoadedAllProducts = Set(loaded.map(\.id)).isSuperset(of: ProductID.all)
            // 購入画面に出す商品だけを、ProductID.offered の順に並べる
            products = ProductID.offered.compactMap { id in loaded.first { $0.id == id } }
            designProducts = DesignCatalog.productIDs.compactMap { id in loaded.first { $0.id == id } }
            // 前回の読み込み失敗のメッセージが残らないようにする
            if !products.isEmpty { errorMessage = nil }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Purchase

    /// 購入する。購入が完了したら true を返す。
    @discardableResult
    func purchase(_ product: Product) async -> Bool {
        guard !isPurchasing else { return false }
        isPurchasing = true
        errorMessage = nil
        defer { isPurchasing = false }

        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    errorMessage = String(localized: "購入の検証に失敗しました")
                    return false
                }
                await transaction.finish()
                Analytics.purchaseCompleted(transaction)
                if DesignCatalog.contains(transaction.productID) {
                    Analytics.designPurchased(productID: transaction.productID)
                }
                await refreshPurchasedProducts()
                return true
            case .pending:
                errorMessage = DesignCatalog.contains(product.id)
                    ? String(localized: "購入の承認待ちです。承認されるとデザインが使えます。")
                    : String(localized: "購入の承認待ちです。承認されると Pro が有効になります。")
                return false
            case .userCancelled:
                return false
            @unknown default:
                return false
            }
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func restore() async {
        isPurchasing = true
        errorMessage = nil
        defer { isPurchasing = false }

        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            // Apple ID のサインインをキャンセルした場合は何も表示しない
            return
        } catch {
            errorMessage = error.localizedDescription
        }
        // 購入者特典は App Store から最新のアプリ購入情報を取り直して判定する
        // （初回起動時にオフラインなどで判定できなかった有料版購入者を救う）
        await refreshLegacyPurchase(forceRefresh: true)
        await refreshPurchasedProducts()

        if isPro || !ownedDesigns.isEmpty {
            errorMessage = nil
        } else if errorMessage == nil {
            errorMessage = String(localized: "復元できる購入が見つかりませんでした")
        }
    }

    // MARK: - Entitlements

    func refreshPurchasedProducts() async {
        var ids: Set<String> = []
        var oldPriceLifetime = false
        for await result in Transaction.currentEntitlements {
            // 返金・取り消し済みのものは currentEntitlements に含まれない
            if case .verified(let transaction) = result,
               ProductID.all.contains(transaction.productID) {
                ids.insert(transaction.productID)
                if transaction.productID == ProductID.lifetime,
                   transaction.originalPurchaseDate < Self.lifetimeOldPriceUntil {
                    oldPriceLifetime = true
                }
            }
        }
        purchasedProductIDs = ids
        boughtLifetimeAtOldPrice = oldPriceLifetime
        Analytics.updateProStatus(isPro)
    }

    /// 有料配信時代にアプリを購入したかどうかを判定する
    /// - Parameter forceRefresh: true なら端末のキャッシュを使わず App Store から取り直す（サインインを求められる場合がある）
    func refreshLegacyPurchase(forceRefresh: Bool = false) async {
        guard !isLegacyPurchaser else { return }
        let result: VerificationResult<AppTransaction>?
        if forceRefresh {
            result = try? await AppTransaction.refresh()
        } else {
            result = try? await AppTransaction.shared
        }
        guard case .verified(let appTransaction)? = result else { return }

        if Self.isLegacy(
            originalAppVersion: appTransaction.originalAppVersion,
            originalPurchaseDate: appTransaction.originalPurchaseDate
        ) {
            isLegacyPurchaser = true
            UserDefaults.standard.set(true, forKey: Keys.legacyPurchaser)
            Analytics.updateProStatus(isPro)
        }
    }

    /// - Parameter originalAppVersion: iOS では最初にダウンロードしたビルドの CFBundleVersion（ビルド番号）。
    ///   サンドボックス・TestFlight では常に "1.0" になり、整数として読めないので購入者扱いにはならない。
    nonisolated static func isLegacy(originalAppVersion: String, originalPurchaseDate: Date) -> Bool {
        if let build = Int(originalAppVersion), build < firstFreeBuild {
            return true
        }
        if let paidUntil, originalPurchaseDate < paidUntil {
            return true
        }
        return false
    }
}

// MARK: - 無料で書き出せる回数

/// 無料版で書き出せる回数（成功した書き出しだけを数える）。
///
/// - Pro（有料版の購入者・無料配信期の利用者の購入者特典、Pro の購入者、サブスク契約中）は対象外。呼び出し側で isPro を確かめる
/// - 試合全体・ハイライト・動画のみ結合のどれも1回。キャンセル・失敗は数えない
/// - 回数はキーチェーンに保存し、アプリを入れ直しても戻らないようにする。読めないときに備えて UserDefaults にも書き、多い方を使う
/// - この仕組みを入れた版に上げた時点から0回で数え始める（それまでの書き出しは数えない）
@MainActor
enum FreeExportQuota {
    nonisolated static let limit = 3

    private static let account = "freeExport.completedCount"
    private static let service = "com.sujang.overscore.freeExport"

    /// 無料で書き出した回数（0〜）
    static var usedCount: Int {
        max(readKeychain() ?? 0, UserDefaults.standard.integer(forKey: account))
    }

    static var remaining: Int { max(0, limit - usedCount) }

    /// 無料の書き出しを使い切ったか
    static var isExhausted: Bool { remaining == 0 }

    /// 無料（ロゴ入り）の書き出しが成功したときに呼ぶ。数えた後の回数を返す
    @discardableResult
    static func recordCompletedExport() -> Int {
        let count = usedCount + 1
        UserDefaults.standard.set(count, forKey: account)
        writeKeychain(count)
        return count
    }

    #if DEBUG
    /// デバッグ用: 回数を戻す
    static func reset() {
        UserDefaults.standard.removeObject(forKey: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
    #endif

    private static func readKeychain() -> Int? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let text = String(data: data, encoding: .utf8) else { return nil }
        return Int(text)
    }

    private static func writeKeychain(_ count: Int) {
        let data = Data(String(count).utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            // 端末のロック中も読めるように（バックグラウンドからの復帰直後など）。端末の外には移さない
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}

