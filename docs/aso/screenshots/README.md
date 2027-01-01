# Mac App Store スクリーンショット

Pulse は macOS 専用のメニューバーアプリ。Mac のウィンドウ枠とポップオーバーをそのまま使い、架空のデバイスや画面、実測値の加工は加えない。実画面が主役になるよう右側に配置し、左側にはアプリのアイコン、2行の見出し、操作とベネフィットを説明する短文を置く。オーバーレイは画面の外に限定する。

[Apple の画像仕様](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)に合わせた横長 2880×1800 px、8-bit RGB PNG。実際に使用中の状態を掲載する[審査ガイドライン 2.3.3](https://developer.apple.com/app-store/review/guidelines/#accurate-metadata)を前提にする。提出時は最終ストアビルドで再撮影し、内容と権利に問題がないか確認する。

## 6枚の流れ

| 順番・入力ファイル | 使う画面 | 伝える操作・価値 | 演出 |
|---|---|---|---|
| 01-overview.png | 概要 | クリックで Mac の状態を一覧する | アイコンと同系の青、履歴線を大きく |
| 02-cpu.png | CPU | コアごとの違いとユーザー・システムの内訳を見る | リングに合わせた琥珀色 |
| 03-memory.png | メモリ | 圧力、キャッシュ、圧縮、スワップを確認する | 青緑、内訳の色分けを見せる |
| 04-storage.png | ストレージ | 読み書きと空き容量を一緒に見る | 紫、実ボリューム名を公開前に点検 |
| 05-network.png | ネットワーク | 送受信の速度を見比べる | 水色、2系列の凡例とインターフェース名を確認 |
| 06-display.png | 設定の表示タブ | 1〜4項目の選択と順序変更 | 青に戻り、設定ウィンドウ全体を表示 |

全言語で同じ順番と構図を使う。[copy.json](copy.json) の言語ごとの配列が順番に見出しとサブコピーを持ち、対応する [scenes.json](scenes.json) の画面、アクセント色、演出を共有する。背景は Swift のグラデーションと装飾用の曲線で生成する。追加の生成画像、フォント、外部サービスは不要。

## 出力
標準の出力先は `generated/store/<locale>/`。生成 PNG は個々の Mac の情報を含むため Git 管理から外す。公開前はテスト用の数値、個人情報や未提供の機能が告知になっていないかを見直す。

## 使い方

リポジトリのルートで実行する。Xcode のある Mac を使用。撮影中はメニューバーに一時的に別の Pulse が現れる。実行元のアクセシビリティと画面収録許可が必要。撮影時は画面をロックせず、ほかの操作は控える。手動で撮影した場合は raw の各言語フォルダに上表の PNG を置き、合成から始める。

```sh
xcodebuild -scheme Pulse -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath build/aso/dd build
swift docs/aso/screenshots/capture.swift "$PWD/build/aso/dd/Build/Products/Release/Pulse.app" build/aso/raw
swift docs/aso/screenshots/render.swift build/aso/raw docs/aso/screenshots/generated/store
python3 docs/aso/validate.py docs/aso/screenshots/generated/store
```

- 撮影と合成の末尾に `ja en-US zh-Hant ko es-MX pt-BR` の一部を指定するとその言語だけ更新する。指定がなければ全言語。保存先が同じなら既存の同名画像を上書きするので、新旧比較には別のフォルダを使う。
- 撮影は各言語ごとに専用プロセスを起動し、既定で60秒間の実測履歴を蓄積する。短い動作確認は環境変数 `PULSE_WARMUP=8`、設定画面だけの撮り直しは `PULSE_SETTINGS_ONLY=1`。アプリ本体への撮影用コードやダミーデータはない。
- メニューバー項目を取得できない場合は `PULSE_COMPACT=1` で撮影プロセスのメニューバーを CPU のみにする。表示設定の選択状態にも反映される。既存の常駐アプリの設定は変更しない。
- 言語別に対象の見出しをアクセシビリティ経由で確認し、起動したプロセスのウィンドウだけを撮影する。撮影失敗時は当該言語を再実行する。入力が欠けている場合は合成を停止し、他言語の画面で埋めない。
- 最終撮影には高解像度の Retina 環境を推奨。出力ピクセル数と実画面の解像度は別なので、100%表示で数字のアニメーション、ぼけ、翻訳の切れ、文字化け、個人・組織を識別できる名前がないことを点検する。必要なら個人情報を含まない検証用 Mac で撮り直す。
