import Foundation
import StoreKit
import TelemetryDeck

/// 利用状況の匿名集計（TelemetryDeck）。
///
/// TelemetryDeck の無料プランは月あたりのシグナル数に上限がある（2026-07 以降に作ったアカウントは月5万）。
/// 上限を超えてもその月の受信が止まるだけで課金はされないが、なるべく月内に収まるよう、送るのは要所だけにする。
/// - 自動: セッション開始（起動・5分以上のバックグラウンドからの復帰）、初回起動（新規インストール）
/// - 手動: 試合作成、書き出し完了・失敗、写真への保存・共有、評価のお願い、購入画面の表示、購入完了、デザインパックのプレビュー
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
            ["isPro": UserDefaults.standard.bool(forKey: isProKey) ? "true" : "false"]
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

    /// デザインパックのテーマを選んでプレビューしたとき（同じ画面で同じテーマは1度だけ送る）
    static func themePreviewed(theme: String) {
        signal("Theme.previewed", ["theme": theme])
    }

    /// デザインパックの購入画面を開いたとき
    /// - Parameters:
    ///   - trigger: どこから開いたか（export / themePicker）
    ///   - theme: そのとき選んでいたテーマ
    static func designPackPaywallShown(trigger: String, theme: String) {
        signal("DesignPack.paywallShown", ["trigger": trigger, "theme": theme])
    }

    /// - Parameter productID: 買った商品（パックか単体かを見分ける）
    static func designPackPurchased(productID: String) {
        signal("DesignPack.purchased", ["product": productID])
    }

    /// 購入（無料トライアル開始を含む）が完了したとき。
    /// SDK の定型シグナル（TelemetryDeck.Purchase.completed / freeTrialStarted）で送り、
    /// ダッシュボードの売上・トライアル転換の集計に載せる
    static func purchaseCompleted(_ transaction: StoreKit.Transaction) {
        guard isRunning else { return }
        TelemetryDeck.purchaseCompleted(transaction: transaction)
    }
}
