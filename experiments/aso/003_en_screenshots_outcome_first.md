# 003 英語スクショも「仕上がり先頭」に（案）

状態: 案。ユーザー承認前。001 の終了後に始める（PPO は同時に1つしか動かせないため）。

## 背景（12/21 マーケ担当の週次）
- 新規DL 30件のうち16件が、Facebook の XbotGo 利用者グループへの英語投稿から（ASC の「他アプリから」PV 72・DL 16）。
- SNS 担当は、撮影カメラの利用者コミュニティへの英語投稿を週1本に増やす。SNS から来た人はストアページで判断するので、閲覧→DL に効くのはスクショ。

## 変更案
- 001 と同じ6枚構成の英語版（ビフォー・アフター → タップ → ハイライト → 共有 → デザイン → ピリオド）。
- 素材は ko_sim / ja_sim と同じ撮り方で en_sim を撮影し、スクリプトに "en-ppo" を足す。
- 見出し案: Before/After「Your game, broadcast style.」／タップ「Just tap each goal」／ハイライト「Auto highlight reels」。XbotGo などの自動追尾カメラの利用者向けに「Works with footage from any camera」を補足に入れる案もある。

## 利用者の言葉（12/17 XbotGo Tips グループ投稿、12/20 時点 いいね4・コメント7）
- 効いた言い回し: "TV-style scoreboard"、"recorded / XbotGo footage"、"tap when a goal happens"、"highlight reel of just the goals"、"team group chat"
- 反応: スコアごとに画像を作って手で貼っていた人に、その作業がいらなくなる点が刺さった。PC で編集したい需要もあった（Mac で使える）。ハイライト書き出しが 0% から進まないという不具合報告あり（PR #22 で対応）。
- 見出し案（更新）: 1枚目「TV-style scoreboard on your game footage」／補足「Works with XbotGo or any camera」、2枚目「Just tap when a goal happens」、3枚目「A highlight reel of just the goals」、4枚目「Ready for the team group chat」。「No more pasting score images by hand」は1枚目の補足の候補。
- 実在するカメラ製品名をスクショに入れてよいかは、審査ガイドライン（他社の商標）を確認する。入れない場合は「any camera」だけにする。

## 検証方法
- PPO を英語ローカライズ（米・英・その他英語圏）で 50:50。主指標は PPO の転換率と信頼度。
- 001 の結果（日本語で1枚目が効いたか）を見てから、英語の見出しを決める。

## リスク
- 英語圏の流入は日本より少なく、結論が出るまで長くかかる。
- SNS 投稿の量が週ごとに変わり、流入の質が揺れる（PPO は同時に分けて比べるので、比較そのものは崩れない）。
