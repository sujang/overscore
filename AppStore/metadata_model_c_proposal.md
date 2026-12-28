# ストア文言の修正案：書き出し3回まで無料 → 買い切り（案C）

状態: **案**（2026-12-28、ASO担当）。仕様は /mnt/project-files/marketing/model-c-spec.md。
公開中の文言は、案Cを入れた版の公開まで変えない。その版のメタデータ入力時に、下の「変更後」を貼る。名前・サブタイトル・キーワード・スクショは変えない（無料・料金に触れていない）。
価格は文言に書かない（App Store が課金アイテムの価格を表示する。米国の価格は未確定）。
12/28 追記: 買い切りは ¥2,000。2027-01-15 00:00 JST より前に買い切りを購入した人には追加デザイン4種を自動で無料付与（PR 41）、値下げはその後。デザインの1行はこの方針に合わせた。

## 方針

- 「無料」「基本機能は無料」の言い切りをやめ、「書き出しは3回まで無料でお試し」にする。
- 何が無料で何回でも使えるか（試合作成・スコア記録・プレビュー・ハイライト編集）と、4回目から Pro が必要なことを説明文に書く。制限を隠すと低評価とリジェクトの原因になる。
- Pro は買い切りが主。年額（1週間無料）は選択肢として残す。月額は購入画面に出さないが販売は続くので、サブスクリプションの規約文は今のまま。
- 有料時代の購入者・Pro の人はこれまでどおり、と書く。

---

## 日本語

### プロモーションテキスト（92/170）

- 変更前: …週末の試合動画を、家族やチームにそのまま共有できます。基本機能は無料。
- 変更後: 試合中は撮るだけ。得点はあとからタップで、テレビ中継風の動画とゴールハイライトが完成。週末の試合動画を、家族やチームにそのまま共有できます。書き出しは3回まで無料でお試しいただけます。

### 説明文

冒頭2段落目の末尾
- 変更前: 基本機能は無料です。
- 変更後: 書き出しは3回まで無料でお試しいただけます。

【OverScore Pro】の節を次に差し替え

```
【無料でできること・OverScore Pro】
試合の作成、スコアの記録、プレビュー、ハイライトの編集は、無料で何度でも使えます。動画の書き出しは3回まで無料でお試しいただけます（右下にロゴが入ります）。
4回目からの書き出しには OverScore Pro が必要です。Pro は一度の購入（買い切り）でずっと使えます。年額プラン（初回のみ1週間無料）もお選びいただけます。
Pro でできること
・書き出しが回数無制限に
・ロゴなしで書き出し
・ハイライトの切り出し時間を調整
・マーカーを無制限に追加（無料版は1試合3個まで）
・今後追加される Pro 機能
以前に有料版を購入された方、Pro をお持ちの方は、これまでどおりすべての機能をご利用いただけます。これまでに書き出した動画や試合のデータは、そのまま使えます。
```

追加デザイン（2.3.0）が公開済みなら、この節の最後に1行足す: `※スコアボードの追加デザイン（LED・Stadium・Neon・Chalk）は Pro とは別売りです。2027年1月15日より前に買い切りを購入された方には、4種すべてを追加料金なしでお付けしています。`

### 最新情報

```
• 動画の書き出しは、3回まで無料でお試しいただける形になりました。4回目からは OverScore Pro（買い切り）でご利用いただけます
• 試合の作成、スコアの記録、プレビュー、ハイライトの編集は、これまでどおり無料で何度でも使えます
• Pro をお持ちの方、以前に有料版を購入された方は変わりません。これまでに書き出した動画や試合のデータもそのまま使えます
```

仕様書5節の案「以前からご利用の方・Pro の方は変わりません」は使わない。無料で使ってきた人もこの版から3回の上限がかかる（仕様1節）ので、「以前からご利用の方は変わらない」と読めると誤解と低評価につながる。

---

## English

### Promotional Text (162/170)

- Before: Now free! Add broadcast-style scoreboards … (1-week free trial on yearly).
- After: Add broadcast-style scoreboards to game videos and auto-build highlight reels from every goal. Try 3 exports free, then go unlimited with a one-time Pro purchase.

### Description

End of the opening paragraph
- Before: All core features are free.
- After: Try your first 3 exports free.

Replace the OVERSCORE PRO section with:

```
FREE TO TRY, OVERSCORE PRO TO KEEP EXPORTING
Creating matches, recording scores, previewing, and editing highlights are free and unlimited. Your first 3 video exports are free (with a small logo in the bottom-right corner).
From the 4th export on, you need OverScore Pro. Pro is a one-time purchase that's yours forever. A yearly plan (with a 1-week free trial for new subscribers) is also available.
With Pro:
- Unlimited exports
- Export without the logo
- Adjust how much is clipped around each highlight
- Unlimited highlight markers (free version: 3 per match)
- Future Pro features
* If you bought the paid version of OverScore or already have Pro, nothing changes. Videos you've exported and your match data stay as they are.
```

If 2.3.0 is live, add: `* The extra scoreboard designs (LED, Stadium, Neon, Chalk) are sold separately from Pro. If you bought the one-time Pro before January 15, 2027, all four designs are included at no extra cost.`

### What's New

```
• You can now try your first 3 video exports free. From the 4th export, unlock unlimited exports with OverScore Pro (one-time purchase)
• Creating matches, recording scores, previewing, and editing highlights stay free and unlimited
• Nothing changes if you have Pro or bought the paid version. Your exported videos and match data stay as they are
```

---

## 한국어

### 프로모션 텍스트（105/170）

- 변경 전: 이제 무료! 촬영한 경기 영상에 … 로고 없는 내보내기는 Pro(연간 플랜 1주 무료 체험).
- 변경 후: 촬영한 경기 영상에 TV 중계 같은 스코어보드를 더하고, 득점 장면만 모은 하이라이트도 자동으로 만드세요. 내보내기 3회까지 무료로 체험하고, 이후에는 Pro 1회 구매로 무제한 내보내기.

### 설명

첫 단락 끝
- 변경 전: 기본 기능은 무료입니다.
- 변경 후: 내보내기는 3회까지 무료로 체험할 수 있습니다.

「OverScore Pro」 단락을 다음으로 교체

```
무료로 할 수 있는 것 · OverScore Pro
경기 만들기, 점수 기록, 미리보기, 하이라이트 편집은 무료로 횟수 제한 없이 이용할 수 있습니다. 영상 내보내기는 3회까지 무료로 체험할 수 있습니다(오른쪽 아래에 로고가 들어갑니다).
4회째부터 내보내려면 OverScore Pro가 필요합니다. Pro는 한 번 구매로 계속 이용할 수 있습니다(평생 이용권). 연간 플랜(최초 1회 1주 무료 체험)도 선택할 수 있습니다.
Pro로 할 수 있는 것
- 내보내기 횟수 무제한
- 로고(워터마크) 없이 내보내기
- 하이라이트 잘라내기 길이 조정
- 마커 무제한 (무료 버전은 경기당 3개)
- 앞으로 추가되는 Pro 기능
이전에 유료 버전을 구매하신 분, Pro를 이용 중인 분은 지금처럼 모든 기능을 이용하실 수 있습니다. 지금까지 내보낸 영상과 경기 데이터도 그대로 사용할 수 있습니다.
```

#추가 디자인(2.3.0)이 공개되어 있으면 이 단락 끝에 추가: `※ 스코어보드 추가 디자인(LED·Stadium·Neon·Chalk)은 Pro와 별도로 판매됩니다. 2027년 1월 15일 이전에 평생 이용권을 구매하신 분께는 4종 모두 추가 요금 없이 제공됩니다.`

## 이번 버전의 새로운 기능

```
• 영상 내보내기를 3회까지 무료로 체험할 수 있게 되었습니다. 4회째부터는 OverScore Pro(1회 구매)로 무제한 내보낼 수 있습니다
• 경기 만들기, 점수 기록, 미리보기, 하이라이트 편집은 지금처럼 무료로 횟수 제한 없이 이용할 수 있습니다
• Pro를 이용 중인 분, 이전에 유료 버전을 구매하신 분은 달라지는 점이 없습니다. 지금까지 내보낸 영상과 경기 데이터도 그대로입니다
```

---

## Español

### Promotional Text (157/170)

- Antes: ¡Ahora en español! … (prueba gratis 1 semana).
- Después: Añade un marcador como de TV a tus partidos y crea resúmenes con cada gol. Prueba 3 exportaciones gratis y luego exporta sin límite con un pago único de Pro.

### Description

Final del primer párrafo
- Antes: Las funciones básicas son gratis.
- Después: Tus primeras 3 exportaciones son gratis.

Sustituir la sección OVERSCORE PRO por:

```
PRUÉBALA GRATIS, SIGUE EXPORTANDO CON OVERSCORE PRO
Crear partidos, registrar el marcador, la vista previa y editar resúmenes son gratis y sin límite. Tus primeras 3 exportaciones de video son gratis (con un pequeño logo en la esquina inferior derecha).
A partir de la 4.ª exportación necesitas OverScore Pro. Pro es un pago único y es tuyo para siempre. También hay un plan anual (con 1 semana de prueba gratis para nuevos suscriptores).
Con Pro:
- Exportaciones ilimitadas
- Exportar sin logo
- Ajustar la duración de los clips de cada momento del resumen
- Marcas de resumen ilimitadas (versión gratuita: 3 por partido)
- Futuras funciones Pro
* Si compraste la versión de pago de OverScore o ya tienes Pro, no cambia nada. Los videos que ya exportaste y los datos de tus partidos se mantienen.
```

Si la 2.3.0 ya está publicada, añadir al final: `* Los diseños de marcador adicionales (LED, Stadium, Neon, Chalk) se venden por separado de Pro. Si compraste Pro de pago único antes del 15 de enero de 2027, los cuatro diseños están incluidos sin coste adicional.`

### Novedades

```
• Ahora puedes probar gratis tus primeras 3 exportaciones de video. A partir de la 4.ª, exporta sin límite con OverScore Pro (pago único)
• Crear partidos, registrar el marcador, la vista previa y editar resúmenes siguen siendo gratis y sin límite
• Si tienes Pro o compraste la versión de pago, no cambia nada. Tus videos exportados y los datos de tus partidos se mantienen
```

---

## Deutsch

### Promotional Text (149/170)

- Vorher: Jetzt auf Deutsch! … (1 Woche gratis).
- Nachher: Spielvideos mit Anzeigetafel wie im TV und automatischen Highlights aus jedem Tor. 3 Exporte gratis testen, danach unbegrenzt mit Pro als Einmalkauf.

### Description

Ende des ersten Absatzes
- Vorher: Alle Grundfunktionen sind kostenlos.
- Nachher: Ihre ersten 3 Exporte sind kostenlos.

Abschnitt OVERSCORE PRO ersetzen durch:

```
KOSTENLOS TESTEN, MIT OVERSCORE PRO WEITER EXPORTIEREN
Spiele anlegen, Spielstand erfassen, Vorschau und Highlights bearbeiten sind kostenlos und unbegrenzt. Ihre ersten 3 Videoexporte sind kostenlos (mit kleinem Logo unten rechts).
Ab dem 4. Export benötigen Sie OverScore Pro. Pro ist ein Einmalkauf und gehört Ihnen dauerhaft. Alternativ gibt es ein Jahresabo (mit kostenloser Testwoche für Neukunden).
Mit Pro:
- Unbegrenzte Exporte
- Export ohne Logo
- Cliplänge rund um jeden Highlight-Moment anpassen
- Unbegrenzte Highlight-Markierungen (Gratisversion: 3 pro Spiel)
- Künftige Pro-Funktionen
* Wenn Sie die frühere Bezahlversion gekauft haben oder Pro bereits besitzen, ändert sich nichts. Bereits exportierte Videos und Ihre Spieldaten bleiben erhalten.
```

Falls 2.3.0 veröffentlicht ist, am Ende ergänzen: `* Die zusätzlichen Anzeigetafel-Designs (LED, Stadium, Neon, Chalk) sind separat von Pro erhältlich. Wenn Sie Pro als Einmalkauf vor dem 15. Januar 2027 gekauft haben, sind alle vier Designs ohne Aufpreis enthalten.`

### Neuerungen

```
• Sie können jetzt Ihre ersten 3 Videoexporte kostenlos testen. Ab dem 4. Export exportieren Sie unbegrenzt mit OverScore Pro (Einmalkauf)
• Spiele anlegen, Spielstand erfassen, Vorschau und Highlights bearbeiten bleiben kostenlos und unbegrenzt
• Wenn Sie Pro haben oder die Bezahlversion gekauft haben, ändert sich nichts. Exportierte Videos und Spieldaten bleiben erhalten
```

---

## ほかに直すもの

| 対象 | 今の文言 | 変更後 | 反映の時期 |
| --- | --- | --- | --- |
| バスケ CPP のプロモーションテキスト（日本語） | …タイムアウトの表示にも対応。基本機能は無料です。 | …タイムアウトの表示にも対応。書き出しは3回まで無料でお試しいただけます。 | 案Cの版の公開日（CPP は版と別に審査に出せるので、承認後に公開日に合わせて差し替え） |
| バスケ CPP のプロモーションテキスト（英語） | …with quarters, OT and timeouts. Core features are free. | …with quarters, OT and timeouts. Try 3 exports free. | 同上 |
| PPO 001・CPP のスクショ | 「無料」の訴求なし（確認済み） | 変更なし | — |
| 既定のスクショ（日韓ほか） | 「無料」の訴求なし | 変更なし | — |
| 実験003（英語スクショ案） | 「無料」の見出しなし | 変更なし | — |
| 審査メモ（review_notes.md） | — | 上限の確認方法（3回書き出し → 4回目で購入画面）を書く。実装担当が版の提出時に追加 | 案Cの版の提出時 |
