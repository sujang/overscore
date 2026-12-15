# 無料 → 有料ファネルの数字

最終更新: 2026-12-15（JST）。出典: TelemetryDeck ダッシュボード「Marketing Weekly」（Mac担当が読み取り、Test Mode オフ）、App Store Connect。
更新方法: 毎週月曜に Mac担当からマーケ担当に届く数字（`/mnt/project-files/marketing/telemetry-playbook.md` の 1〜7）をこの表に追記する。

## 注意（データの薄さ）

- 計測は 2.0.3（ビルド110）から。本番の公開版 2.1.0 は 2026-12-14 公開。下の初回分は **12/12〜12/14 の3日分・ユーザー6人**で、開発・TestFlight 端末を含む可能性が高い。
- `Paywall.shown` の trigger=general が9回（ユーザー6人に対して）。一覧の「Pro」ボタン・設定から開いた回数で、開発者の確認操作が混じっていると見るのが自然。
- 書き出し12回のうち6回がロゴなし（Pro）。旧有料版の購入者（自動で Pro）か開発端末。無料ユーザーの母数はさらに小さい。
- 新規は1日1〜2人。**どの比率も1人で20〜50ポイント動く**。判断には最低でも新規30人分（2〜3週間）を待つ。

## 週次の記録

| 週（JST） | 新規 | 試合作成 | 書き出し完了（人） | 購入画面表示（人） | トライアル開始 | 購入 | 備考 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 12/12〜12/14（3日） | 5 | 2 | 2 | 1 | 0 | 0 | 開発端末を含む可能性。判断に使わない |

## 段階別の比率（直近の値と目安）

目安は `telemetry-playbook.md` の判断基準と同じ。

| 段階 | 12/12〜14 | 目安 | 次に見るシグナル |
| --- | --- | --- | --- |
| 新規 → 試合作成 | 40%（2/5） | 50%以上 | `Acquisition.newInstallDetected` → `OverScore.Match.created` |
| 試合作成 → 書き出し完了 | 100%（2/2） | 40%以上 | `OverScore.Export.completed` |
| 書き出し → 購入画面表示 | 50%（1/2） | 60%以上 | `OverScore.Paywall.shown` |
| 購入画面表示 → トライアル・購入 | 0%（0/1） | 3%以上 | `TelemetryDeck.Purchase.freeTrialStarted` / `.completed` |

## その他の内訳（12/12〜14）

- 書き出し 計12回: 試合全体 5（ロゴあり3・なし2）、ハイライト 7（ロゴあり3・なし4）。ハイライトが58%。
- 購入画面の入口: general 9、comparison（書き出し後の比較シート）4、watermark（確認画面のロゴトグル等）2、highlightLength 1、markerLimit 0。
- 競技: soccer / basketball / volleyball 各1。国: US 3、JP 2、SG 1。
- 書き出し失敗率 0%。
- ASC: 評価 累計2件（JP 星5、BGR 星3）。商品別売上は Vendor Number（94093639）で週次取得を開始予定。

## 今の計測で分からないこと

- 購入画面を開いた人が **プランを選んだか・購入ボタンを押したか・何もせず閉じたか**（`Paywall.shown` と購入完了しかない）。
- 新規ユーザーが **試合作成のどこで止まったか**（スポーツ選択・チーム名入力・動画取り込みの間にシグナルがない）。
- 比較シートで「今はこのまま保存」を選んだ件数。

→ [experiments/conversion/README.md](../experiments/conversion/README.md) の「共通の前提」で補う。
