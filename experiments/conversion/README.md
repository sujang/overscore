# コンバージョン実験（無料 → 有料）

担当: コンバージョン担当スレッド。評価: 実験評価担当（基準は `state/evaluation_template.md`、PR #20）。
現状のデータ: [funnel_metrics](../../data/funnel_metrics.md)、[onboarding_flow](../../data/onboarding_flow.md)、[paywall_variants](../../data/paywall_variants.md)

| ID | 内容 | 段階 | 比較方法 | 状態 | 開始 | 判定予定 |
| --- | --- | --- | --- | --- | --- | --- |
| [paywall_v3](2026-12-15_paywall_v3.md) | 比較シートを「完了直後」ではなく「最初の共有・保存のタップ時」に出す | 書き出し → 購入 | アプリ内 A/B（インストールごとに50:50） | 打ち切り予定（課金方法の見直し） | 2026-12-24（2.2.2） | 次の版で終了。B を採用 |
| [onboarding_v1](2026-12-15_onboarding_v1.md) | 空の一覧に「仕上がり見本＋3ステップ＋動画の準備」を出す | 新規 → 試合作成 | アプリ内 A/B（インストールごとに50:50、paywall_v3 とは別に割り当て） | 打ち切り予定（課金方法の見直し） | 2026-12-24（2.2.2） | 次の版で終了。B を採用 |

## 課金方法の見直し（2026-12-28）

ユーザーが「書き出し3回まで無料、その後は買い切り ¥3,000（2026-12-31 に ¥2,000 から変更。年額は2番手、月額は購入画面から外す）」に決めた。仕様は `/mnt/project-files/marketing/model-c-spec.md`、根拠はマーケ担当のレポート。上の2実験はこの変更を入れる版で終える。新しい形の判定（公開から4週）はマーケ担当の週次レビューで行う。

## 日程の前提

- 2.2.2（ビルド121）が 2026-12-24 に公開され、両実験を開始した。
- 2〜3月の卒団シーズン（App内イベント 2/1〜3/3）と期間が重なる。A/B なので両群に同じく効く前提だが、「期間中に重なった変更」に必ず記録する。

## 2つの実験に共通の前提（同じ版で入れる）

今の計測では、購入画面で「何もせず閉じたのか、ボタンを押して App Store の確認で止まったのか」も、新規ユーザーが「どの画面で止まったか」も分からない（[funnel_metrics](../../data/funnel_metrics.md) の末尾）。両実験の主要指標を測るために、次を同じ版で入れる。

- 実験の割り当て: 初回起動時にインストールごとに `A` / `B` を乱数で決めて UserDefaults に保存。実験ごとに独立。全シグナルの共通パラメータ（`defaultParameters`）に `expPaywallV3`・`expOnboardingV1` として載せる
- 追加シグナル（マーケ担当の追加シグナル案 `Paywall.*` と同じもの。重複実装しない）
  - `Paywall.planSelected`（plan）
  - `Paywall.purchaseTapped`（plan, trigger）… 購入ボタンを押した。App Store の確認画面で止まった人も含む
  - `Paywall.dismissed`（trigger）… 購入せずに閉じた
  - `Comparison.continuedFree`（action: save / share）… 比較シートで「今はこのまま」を選んだ
  - `Export.shareTapped`（content）… 書き出し完了画面の「共有」
  - `Setup.sportSelected`、`Setup.videoImported`（videoCount）… 新規 → 試合作成の途中
- いずれも個人の情報は含まない。App Privacy の申告（製品の操作・購入履歴）の範囲内で、申告の変更は不要
- シグナル数の見込み: 1ユーザー1日あたり10件未満。月5万の無料枠に十分収まる

## 確認用（Mac担当）

割り当ては UserDefaults のキー `experiment.expPaywallV3` / `experiment.expOnboardingV1`（値 `A` / `B`）。
Xcode のスキームの起動引数に `-experiment.expPaywallV3 B` のように渡すと、その起動だけ割り当てを上書きできる（UserDefaults の引数ドメイン）。

## ルール

- 開始前に「仮説・主要指標1つ・比較方法・最低母数か期間・判定基準」を各ファイルに書く。結果を見てから基準を変えない。
- 同じ段階に効く変更を、実験中に重ねない（例: 実験中に比較シートの文言を変えない）。重なった変更（ストア文言・スクショ・価格・SNS・新バージョン）は各ファイルの「期間中に重なった変更」に記録する。
- 価格・トライアル期間・ASC の設定を変える実験はユーザー承認のあと。コードの変更もマージと App Store 提出にユーザー承認が要る。
- 母数が小さいので、判定は「事前に決めた最低母数に届いたか」「方向が一貫しているか」で行い、確信度を明記する。
- 結果は各ファイルの「結果・評価」に、評価担当が `evaluation_template.md` の型で追記する。学びは `state/knowledge_base.md` へ。
