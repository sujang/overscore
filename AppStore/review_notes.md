# App Review 提出時の備考

## レビューメモ（審査チーム向け）

App Store Connect の「App Review に関する情報 > メモ」に貼り付ける（英語）。

```
OverScore overlays a sports scoreboard onto recorded match videos and exports the result as an MP4. All video processing happens on the device. No account or sign-in is required.

How to test the core features:
1. Tap "+" to create a new match and choose a sport.
2. Enter the home and away team names.
3. Pick any video from the photo library (it does not need to be a sports video).
4. Tap "Save" on the scoreboard settings screen.
5. Play the video in the score editor and tap "+" to record goals.
6. Tap "Done", then "Export" to write the video.

In-App Purchases (OverScore Pro):
- The app is free. OverScore Pro is offered as an auto-renewing subscription (monthly / yearly, same subscription group) and as a non-consumable lifetime purchase.
  - com.sujang.overscore.pro.monthly
  - com.sujang.overscore.pro.yearly (1-week free trial for new subscribers)
  - com.sujang.overscore.pro.lifetime
- Pro removes the watermark from exported videos, lets users adjust the highlight clip length, and removes the limit of 3 highlight markers per match.
- Where to find the purchase screen:
  - Settings (gear icon on the match list) > "Upgrade to Pro"
  - Export confirmation screen > turn on "Remove logo (PRO)"
  - After an export finishes > "Remove watermark with Pro" (a comparison sheet is also shown automatically after the 1st and 3rd export)
- "Restore Purchases" is available on the purchase screen and in Settings.
- Users who bought the app while it was a paid app get Pro for free. This is determined from AppTransaction.originalAppVersion, so in the review/sandbox environment the app behaves as a new free user and the purchase screen is shown normally.

Network: the app only connects to the App Store for in-app purchases. Everything else works offline.
```

### 日本語訳（確認用）

- アプリは無料。OverScore Pro は自動更新サブスクリプション（月額・年額、同じサブスクリプショングループ）と、買い切り（非消耗型）で提供
- Pro の内容: 書き出し動画のウォーターマークなし、ハイライトの切り出す長さの調整、マーカーの上限（1試合3個）解除
- 購入画面の場所: 設定（試合一覧の歯車）>「Pro にアップグレード」、エクスポート確認画面 >「ロゴを入れない（PRO）」をオン、書き出し完了後 >「Pro でウォーターマークを消す」（1回目・3回目の書き出し後は比較シートを自動表示）
- 「購入を復元」は購入画面と設定画面にある
- 有料版の購入者は `AppTransaction.originalAppVersion` で判定して Pro を付与する。審査・サンドボックスでは originalAppVersion が "1.0" になるため、新規の無料ユーザーとして動く

## 提出前チェック（アプリ内課金）

- [ ] 課金アイテム3つ（monthly / yearly / lifetime）を App Store Connect に登録し、「審査に提出可能」の状態にする
- [ ] 初回はアプリのバージョンと一緒に課金アイテムを審査に出す（バージョンページの「App 内課金とサブスクリプション」に3つとも追加する）
- [ ] 課金アイテムごとに審査用スクリーンショット（購入画面）を登録する
- [ ] 年額プランの「お試しオファー」に1週間の無料トライアルを設定する
- [ ] アプリ説明文に利用規約（EULA）とプライバシーポリシーのリンクがあること（metadata_*.md に記載済み）
- [ ] App のプライバシー設定は「データを収集していません」のままでよい（購入処理は Apple が行い、開発者は情報を受け取らない）

### 有料版購入者の判定について

有料版の購入者の判定は「最初にダウンロードしたビルド番号が 98 未満か」で行う。v2.0.0（ビルド105）の公開から価格の無料化までに時間差があった場合、その間に有料で購入した人はビルド105で入るため Pro にならない。そうした問い合わせがあれば、`EntitlementStore.paidUntil` に無料化の日時を設定したビルドを出して救済する。

## App Storeプライバシー設定

App Store Connect > App のプライバシー で「データを収集していません」を選択。

プライバシーポリシー: https://sujang.github.io/overscore/privacy.html
