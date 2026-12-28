# 2.3.0 審査提出メモ

## 提出するもの
- 版: 2.3.0（ビルド122、コミット e013b12）。承認後に自動公開
- 課金アイテム5つ（すべて非消耗型、ファミリー共有オン）
  - `com.sujang.overscore.design.led` / `.stadium` / `.neon` / `.chalk`（¥200）
  - `com.sujang.overscore.designpack.vol1`（¥600）
- リリースノート: `release_notes_v2.3.0_{ja,en,ko,es,de}.md`

ビルド122の作成後にリポジトリへ加えたのは、リリースノートとこのメモだけです。アプリの中身は変わらないため、作り直しは不要です。

## 提出時の注意
1. 5商品を版と**同じ提出**に入れる。版だけが公開されると、購入画面に「商品情報を取得できませんでした」と出て、追加デザインで書き出せない。
2. 提出前に、5商品とも「提出準備完了」で、価格（日本 ¥200 / ¥600）と配信地域が設定されていることを確認する。
3. 5商品のどれかが却下されたら、残りだけで公開せず、いったん止めて知らせる。4種セットの表示は、単体4つの価格がそろっていることを前提にしている。
4. 公開後、App Store 版で購入画面を開き、単体と4種セットの価格が出ることを確認する。

## 審査メモ（App Review Information の Notes に追記する。既存の内容は消さない）

```
New in 2.3.0: four optional scoreboard designs (LED, Stadium, Neon, Chalk), sold as non-consumable in-app purchases. Each design can be bought individually, or all four together as a set. They are separate from the OverScore Pro subscription / lifetime purchase, and the app says so on the purchase screen.

How to find the purchases:
1. On the match list, create a new match and pick any video from the photo library.
2. Open the match and tap "Scoreboard Settings".
3. In "Extra Designs", tap LED, Stadium, Neon or Chalk. The preview updates for free.
4. Tap the "Buy" button below the designs. The purchase screen shows the single design, the set of four, and "Restore Purchases".

The same purchase screen also appears when you tap "Start Export" for a match that uses a design you have not bought. You can also continue without buying by choosing "Export with the standard design (Dark)".

No account or sign-in is required.
```

## 説明文への追記案（任意）
追加デザインが別売りであることを、説明文の OverScore Pro の項目の後に1行足すと、購入が必要なことが事前に伝わる。

- ja: 追加のスコアボードデザイン（LED・Stadium・Neon・Chalk）は、Pro とは別売りの買い切りです。プレビューは無料です。
- en: Extra scoreboard designs (LED, Stadium, Neon, Chalk) are one-time purchases sold separately from Pro. Previewing is free.
- ko: 추가 스코어보드 디자인(LED·Stadium·Neon·Chalk)은 Pro와 별도로 판매되는 일회성 구매 상품입니다. 미리보기는 무료입니다.
- es: Los diseños de marcador adicionales (LED, Stadium, Neon y Chalk) son pagos únicos y se venden por separado de Pro. La vista previa es gratis.
- de: Zusätzliche Anzeigetafel-Designs (LED, Stadium, Neon, Chalk) sind einmalige Käufe und nicht in Pro enthalten. Die Vorschau ist kostenlos.
