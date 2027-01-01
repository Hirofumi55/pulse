# Pulse の Mac App Store 配信前チェック

この資料は作業手順。App Store Connect の登録・変更・審査提出は未実施。配信設定は Apple Account のストアフロントに対して働く。Mac の言語、居住地や IP による地理制限とは異なる。GitHub や Homebrew での配布範囲も別管理。

## 最初に確認する提出条件

現在は Apple シリコン搭載 Mac 専用、macOS 14 以降の直接配布版。**このままストアへ提出しない。**

- [ ] 配布方針を決定し、直接配布版と分けてストア用の構成、App ID、署名・プロビジョニングを用意する。現在の Bundle ID は `com.hirofumi.pulse`。既存登録、名前の利用可否、設定移行と重複起動も確認する。
- [ ] `Pulse/Resources/Pulse.entitlements` で無効の App Sandbox をストア版で有効にする。必要な権限だけを使い、CPU、メモリ、ボリューム空き容量、I/O、インターフェースの取得を実機で検証する。取得できない項目は訴求も再検討する。
- [ ] ストア版から Sparkle 本体、更新確認、設定 UI と Info.plist の SU 系項目を除き、更新は Mac App Store に統一する。現行版で公開鍵未設定のため停止中でも、組み込みのまま提出しない。[Apple 審査ガイドライン 2.4.5](https://developer.apple.com/app-store/review/guidelines/#hardware-compatibility)
- [ ] 無効な GPU 項目や将来機能の表示を提出前に見直す。ストア版で全画面を再撮影し、特に「表示」設定は最終版の内容と照合する。起動後は Dock ではなくメニューバーの Pulse をクリックする手順を審査メモに書く。

## 除外する28ストアフロント

[EU公式加盟国一覧](https://european-union.europa.eu/principles-countries-history/eu-countries_en)を設定当日に再確認する。ユーロ圏やシェンゲン圏の一覧は使わない。括弧内は ISO 3166-1 alpha-2。

| EU 27 | | |
|---|---|---|
| オーストリア (AT) | ベルギー (BE) | ブルガリア (BG) |
| クロアチア (HR) | キプロス (CY) | チェコ (CZ) |
| デンマーク (DK) | エストニア (EE) | フィンランド (FI) |
| フランス (FR) | ドイツ (DE) | ギリシャ (GR) |
| ハンガリー (HU) | アイルランド (IE) | イタリア (IT) |
| ラトビア (LV) | リトアニア (LT) | ルクセンブルク (LU) |
| マルタ (MT) | オランダ (NL) | ポーランド (PL) |
| ポルトガル (PT) | ルーマニア (RO) | スロバキア (SK) |
| スロベニア (SI) | スペイン (ES) | スウェーデン (SE) |

追加除外は **中国本土 (CN / China mainland)**。台湾 (TW)、香港 (HK)、マカオ (MO) は残す。英国、スイス、ノルウェー、メキシコ、ブラジルも対象。スペインとポルトガルの除外後も、米州向けの es-MX、pt-BR は維持する。中国本土の要件は[Apple の中国本土向け情報](https://developer.apple.com/help/app-store-connect/manage-compliance-information/view-china-mainland-compliance-information)を参照。

## App Store Connect での設定

1. Account Holder、Admin または App Manager が「マイApp」から該当する macOS アプリを開く。既存アプリは変更前の一覧を記録する。
2. 「価格および配信状況」→「アプリの配信状況」で、初回は Set Up Availability → Specific Countries or Regions を選ぶ。既存設定は Manage → Manage Availability で編集する。
3. 選択可能な地域を選んで上の28地域を外す。新規追加地域を自動で含めるチェックは外す。未評価のストアフロントは追加前に確認する。
4. 確認画面で除外一覧の差分を照合し、TW、HK、JP、US、KR、MX、BR を個別確認する。国数だけで判断しない。確認・保存は配信承認を得てから行う。公開中のアプリでは販売地域が変わる。
5. 保存後は管理画面で各国の状態を再取得し、変更日時と結果を記録する。配信対象外にしても既存利用者への影響は新規購入と異なる。[Apple の設定手順](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/manage-availability-for-your-app-on-the-app-store/)

**EUを除外しても、Apple は事業者ステータスの申告を求める。** 実態に沿って Business の契約・コンプライアンス欄を確認する。除外だけで DSA、DMA やその他の法的義務の免除を保証できない。[Apple の DSA 案内](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/)

## 公開前の最終確認

- [ ] アプリ情報に各言語の名称・サブタイトル、macOS バージョン情報に概要・キーワード・プロモーション・画像を反映する。日本語を主言語とし、英語（米国）、繁体字中国語、韓国語、スペイン語（メキシコ）、ポルトガル語（ブラジル）でプレビューする。価格、年齢区分、著作権、サポート URL、問い合わせ先を確認する。
- [ ] 現状は IAP・サブスクリプションなし。将来課金する場合は有料契約、税務・銀行情報、商品別地域、現地価格表示、購入の復元、審査情報を確認する。
- [ ] [App Privacy](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/) は実装と同梱 SDK の通信・保存・共有を確認して回答する。計測データの扱いを説明し、プライバシーポリシーを公開してストアとアプリから参照できるようにする。ストア用ビルドのプライバシーレポートで UserDefaults やディスク空き容量 API の利用理由、[Required Reason API](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api) と PrivacyInfo.xcprivacy の対象範囲を点検する。現行リポジトリにアプリ独自のマニフェストはない。
- [ ] [輸出コンプライアンス](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) は提出バイナリの暗号機能と SDK を棚卸しして回答する。非免除暗号の有無を確認する前に ITSAppUsesNonExemptEncryption を固定しない。
- [ ] 素材と機能の一致、ボリューム名・インターフェース名の映り込み、アクセシビリティ、ログイン項目の説明、macOS 14 と現行 OS の挙動を確認する。ローカル撮影に必要な画面収録とアクセシビリティの許可は撮影ツール用で、Pulse 本体の利用条件に含めない。
