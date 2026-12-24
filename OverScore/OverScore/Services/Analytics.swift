import Foundation
import StoreKit
import TelemetryDeck

/// 利用状況の匿名集計（TelemetryDeck）。
///
/// TelemetryDeck の無料プランは月あたりのシグナル数に上限がある（2026-07 以降に作ったアカウントは月5万）。
/// 上限を超えてもその月の受信が止まるだけで課金はされないが、なるべく月内に収まるよう、送るのは要所だけにする。
/// - 自動: セッション開始（起動・5分以上のバックグラウンドからの復帰）、初回起動（新規インストール）
/// - 手動: 新規試合の入力（スポーツ選択・最初の動画の取り込み）、試合作成、書き出し完了・失敗、写真への保存、共有のタップ・共有の完了、
///   評価のお願い、購入画面の表示・プラン選択・購入ボタンのタップ・購入せずに閉じた、比較シートで無料のまま続けた、購入完了、
///   別売りデザインのプレビュー・購入画面の表示・購入
/// - 全シグナルに Pro かどうかと、アプリ内 A/B 実験の割り当て（Experiment）を付ける
///
/// 再生・シーク・得点入力のように1回の利用で何度も起きる操作は送らないこと。
///
/// 送る内容に試合名・チーム名・動画などの個人の情報は含めない。
/// ユーザーIDは SDK がインストールごとに作る乱数をハッシュ化したものだけで、端末やユーザーの特定には使えない。
@MainActor
enum Analytics {
    /// TelemetryDeck の App ID（ダッシュボードの「Set Up App」に表示される UUID）。
    /// 空にすると何も送らない。
    static let appID = "9B3F1378-468E-4173-80B6-2776A6FC731F"
    /// TelemetryDeck の Namespace（ダッシュボードに App ID と並んで表示される）。
    /// 2026年後半以降に作ったアカウントは、これを指定しないとダッシュボードにデータが出ない
    static let namespace = "com.sujang"

    /// 設定画面の「匿名の利用データを送信」をオフにしたら true
    static let optOutKey = "analytics.optOut"
    /// 全シグナルに付ける Pro かどうか。defaultParameters は別スレッドから呼ばれるので UserDefaults 経由で渡す
    nonisolated private static let isProKey = "analytics.isPro"

    /// 初期化済みの設定。SDK と同じインスタンスなので、analyticsDisabled を変えればすぐ反映される
    private static var config: TelemetryDeck.Config?

    private static var isRunning: Bool {
        guard let config else { return false }
        return !config.analyticsDisabled
    }

    static var isOptedOut: Bool {
        UserDefaults.standard.bool(forKey: optOutKey)
    }

    /// アプリ起動時（App.init）に呼ぶ
    static func start() {
        // 実験の割り当ては計測のオン・オフに関係なく起動時に確定する（表示の切り替えに使うため）
        Experiment.assignAll()
        guard !appID.isEmpty, !isOptedOut else { return }
        if let config {
            config.analyticsDisabled = false
            return
        }
        let config = TelemetryDeck.Config(appID: appID, namespace: namespace)
        config.defaultSignalPrefix = "OverScore."
        // 開発中（Debug）と TestFlight の分はテストモードで送り、本番の集計に混ぜない。
        // ダッシュボードで Test Mode をオンにすると見られる
        config.testMode = isTestBuild
        config.defaultParameters = {
            var parameters = ["isPro": UserDefaults.standard.bool(forKey: isProKey) ? "true" : "false"]
            // A/B 実験の割り当て。これがないと実験の群を分けて集計できない
            for experiment in Experiment.allCases {
                parameters[experiment.rawValue] = experiment.storedVariant?.rawValue ?? "none"
            }
            return parameters
        }
        TelemetryDeck.initialize(config: config)
        self.config = config
    }

    /// Debug ビルドか TestFlight 配信のビルドなら true
    private static var isTestBuild: Bool {
        #if DEBUG
        return true
        #else
        // TestFlight（とサンドボックス）のビルドはレシートのファイル名が sandboxReceipt になる。
        // TelemetryDeck SDK の isTestFlight と同じ判定
        return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }

    /// 設定画面のオン・オフ
    static func setOptedOut(_ optedOut: Bool) {
        UserDefaults.standard.set(optedOut, forKey: optOutKey)
        if optedOut {
            // 自動のセッション開始シグナルも止まる
            config?.analyticsDisabled = true
        } else {
            start()
        }
    }

    static func updateProStatus(_ isPro: Bool) {
        UserDefaults.standard.set(isPro, forKey: isProKey)
    }

    // MARK: - Signals

    private static func signal(_ name: String, _ parameters: [String: String] = [:]) {
        guard isRunning else { return }
        TelemetryDeck.signal(name, parameters: parameters)
    }

    /// 新規試合のスポーツを選んで「次へ」を押したとき
    static func setupSportSelected(sport: String) {
        signal("Setup.sportSelected", ["sport": sport])
    }

    /// 新規試合の入力中に、最初の動画を取り込めたとき（下書きの再開は除く）
    static func setupVideoImported(videoCount: Int) {
        signal("Setup.videoImported", ["videoCount": String(videoCount)])
    }

    static func matchCreated(sport: String, videoCount: Int, videoOnly: Bool) {
        signal("Match.created", [
            "sport": sport,
            "videoCount": String(videoCount),
            "videoOnly": videoOnly ? "true" : "false",
        ])
    }

    /// - Parameters:
    ///   - fallback: 元の条件で失敗し、条件を落として書き出せた場合のその条件（compatible / reduced / minimal）
    ///   - firstError: その場合の、元の条件での失敗の理由
    static func exportCompleted(
        isHighlight: Bool,
        watermark: Bool,
        durationSeconds: Double,
        fallback: String? = nil,
        firstError: String? = nil
    ) {
        var parameters = [
            "content": isHighlight ? "highlight" : "fullMatch",
            "watermark": watermark ? "true" : "false",
            // 細かい値はばらつくだけなので分単位に丸める
            "durationMinutes": String(Int((durationSeconds / 60).rounded())),
        ]
        if let fallback { parameters["fallback"] = fallback }
        if let firstError { parameters["firstError"] = firstError }
        signal("Export.completed", parameters)
    }

    /// - Parameter details: 書き出しの条件（VideoExportService.diagnostics）と、失敗の理由（error）
    static func exportFailed(isHighlight: Bool, details: [String: String] = [:]) {
        var parameters = details
        parameters["content"] = isHighlight ? "highlight" : "fullMatch"
        signal("Export.failed", parameters)
    }

    /// 書き出しを始めてもしばらく進捗が 0% のままのとき（端末や動画の条件を調べるため、1回の書き出しにつき1度だけ送る）
    static func exportStalled(isHighlight: Bool, details: [String: String]) {
        var parameters = details
        parameters["content"] = isHighlight ? "highlight" : "fullMatch"
        signal("Export.stalled", parameters)
    }

    static func exportSavedToPhotos(isHighlight: Bool) {
        signal("Export.savedToPhotos", ["content": isHighlight ? "highlight" : "fullMatch"])
    }

    /// 書き出した動画を共有し終えたとき（キャンセルは送らない）
    /// - Parameter activityType: 共有先の種類（例: jp.naver.line.Share、com.apple.UIKit.activity.Message）。共有した中身は含まない
    static func exportShared(isHighlight: Bool, activityType: String?) {
        signal("Export.shared", [
            "content": isHighlight ? "highlight" : "fullMatch",
            "activity": activityType ?? "unknown",
        ])
    }

    /// App Store の評価ダイアログを呼んだとき（実際に表示されたかはシステムが決めるので分からない）
    static func reviewRequested(exportCount: Int) {
        signal("Review.requested", ["exportCount": String(exportCount)])
    }

    /// - Parameter trigger: どこから開いたか（watermark / highlightLength / markerLimit / general / comparison）
    static func paywallShown(trigger: String) {
        signal("Paywall.shown", ["trigger": trigger])
    }

    /// 別売りデザインを選んでプレビューしたとき（同じ画面で同じデザインは1度だけ送る）
    static func themePreviewed(theme: String) {
        signal("Theme.previewed", ["theme": theme])
    }

    /// 別売りデザインの購入画面を開いたとき
    /// - Parameters:
    ///   - trigger: どこから開いたか（export / themePicker）
    ///   - theme: そのとき選んでいたデザイン
    static func designPaywallShown(trigger: String, theme: String) {
        signal("Design.paywallShown", ["trigger": trigger, "theme": theme])
    }

    /// - Parameter productID: 買った商品（単体かセットかを見分ける）
    static func designPurchased(productID: String) {
        signal("Design.purchased", ["product": productID])
    }

    /// 購入画面でプランを選び直したとき
    static func paywallPlanSelected(productID: String) {
        signal("Paywall.planSelected", ["plan": planName(productID)])
    }

    /// 購入ボタンを押したとき（App Store の確認画面で止めた人も含む）
    static func paywallPurchaseTapped(productID: String, trigger: String) {
        signal("Paywall.purchaseTapped", ["plan": planName(productID), "trigger": trigger])
    }

    /// 購入せずに購入画面・比較シートを閉じたとき
    static func paywallDismissed(trigger: String) {
        signal("Paywall.dismissed", ["trigger": trigger])
    }

    /// 比較シートで「今はこのまま保存／共有」を選んだとき
    static func comparisonContinuedFree(action: String) {
        signal("Comparison.continuedFree", ["action": action])
    }

    /// 書き出し完了画面で「共有」を押したとき
    static func exportShareTapped(isHighlight: Bool) {
        signal("Export.shareTapped", ["content": isHighlight ? "highlight" : "fullMatch"])
    }

    private static func planName(_ productID: String) -> String {
        switch productID {
        case EntitlementStore.ProductID.yearly: return "yearly"
        case EntitlementStore.ProductID.monthly: return "monthly"
        case EntitlementStore.ProductID.lifetime: return "lifetime"
        default: return productID
        }
    }

    /// 購入（無料トライアル開始を含む）が完了したとき。
    /// SDK の定型シグナル（TelemetryDeck.Purchase.completed / freeTrialStarted）で送り、
    /// ダッシュボードの売上・トライアル転換の集計に載せる
    static func purchaseCompleted(_ transaction: StoreKit.Transaction) {
        guard isRunning else { return }
        TelemetryDeck.purchaseCompleted(transaction: transaction)
    }
}

// MARK: - アプリ内の A/B 実験

/// アプリ内の A/B 実験。インストールごとに A・B を乱数で決めて保存し、全シグナルに載せる。
/// 計画と判定基準はリポジトリの experiments/conversion/ を参照。
/// 計測をオフにしたユーザーにも割り当てる（表示の切り替えは計測と関係なく行う）。
enum Experiment: String, CaseIterable {
    /// 書き出し後の比較シートを、完了直後ではなく最初の共有・保存のタップ時に出す（B）
    case paywallV3 = "expPaywallV3"
    /// 試合が0件の一覧に、仕上がりの見本と3ステップを出す（B）
    case onboardingV1 = "expOnboardingV1"

    enum Variant: String {
        case a = "A"
        case b = "B"
    }

    private var storageKey: String { "experiment.\(rawValue)" }

    /// 保存済みの割り当て。defaultParameters（別スレッド）からも読むので UserDefaults だけを使う
    var storedVariant: Variant? {
        UserDefaults.standard.string(forKey: storageKey).flatMap(Variant.init(rawValue:))
    }

    /// 割り当て（まだなければ決める）
    var variant: Variant {
        if let storedVariant { return storedVariant }
        let assigned: Variant = Bool.random() ? .a : .b
        UserDefaults.standard.set(assigned.rawValue, forKey: storageKey)
        return assigned
    }

    var isB: Bool { variant == .b }

    /// 起動時に全実験の割り当てを確定する
    static func assignAll() {
        for experiment in allCases { _ = experiment.variant }
    }
}
