# Pulse 表現ガイド

ビルド、動画編集、ゲーム、普段の作業中に「いま何が忙しいか」を確認したい Apple シリコン搭載 Mac の利用者が対象。メニューバーの小さな指標から、クリックひとつで直近の状況を読み取れる。黒い半透明のパネル、琥珀色の CPU、青緑のメモリ、紫のストレージ、アイコンの白い波形を軸にする。

操作を表す動詞と短い名詞を使う。負荷を「危険」と決めつけず、計測した量を説明する。高速化、クリーニング、通信品質診断、温度・GPU計測は訴求しない。「ウィジェット」はメニューバーから開く詳細パネルを指し、WidgetKit の提供を意味しない。

| ja | en-US | zh-Hant | ko | es-MX | pt-BR |
|---|---|---|---|---|---|
| Pulse | Pulse | Pulse | Pulse | Pulse | Pulse |
| メニューバー | Menu bar | 選單列 | 메뉴 막대 | Barra de menús | Barra de menus |
| 概要 | Overview | 總覽 | 개요 | Resumen | Resumo |
| CPUの履歴 | CPU history | CPU 使用記錄 | CPU 기록 | Historial de CPU | Histórico da CPU |
| コア別使用率 | Usage by core | 各核心使用率 | 코어별 사용률 | Uso por núcleo | Uso por núcleo |
| メモリ | Memory | 記憶體 | 메모리 | Memoria | Memória |
| 圧力 | Pressure | 壓力 | 압력 | Presión | Pressão |
| 確保 | Wired | 固定 | 와이어드 | Fija | Fixa |
| ストレージ | Storage | 儲存空間 | 저장 공간 | Disco | Disco |
| 読込 / 書込 | Read / Write | 讀取 / 寫入 | 읽기 / 쓰기 | Lectura / Escritura | Leitura / Gravação |
| ネットワーク | Network | 網路 | 네트워크 | Red | Rede |
| 受信 / 送信 | Download / Upload | 下載 / 上傳 | 수신 / 송신 | Descarga / Subida | Download / Upload |
| 計測を一時停止 | Pause monitoring | 暫停監測 | 모니터링 일시 정지 | Pausar monitoreo | Pausar monitoramento |
| 表示項目 | Metrics | 顯示項目 | 표시 항목 | Indicadores | Indicadores |

CPU、MEM、NET、DSK、I/O、SI、IEC と B/KB/MB/GB/TB、/s は省スペースの共通記号。SI は1000、IEC は1024で換算し従来のラベルを保つ。数値の小数記号と時刻はシステムの地域設定に従う。タブの Disco は容量と入出力両方を含む。圧力は Pulse の推計値。OS の診断結果との一致は保証しない。

日本語が開発言語。英語は共通の en をストアの en-US に対応させる。繁体字は台湾と香港で共有。韓国向け、メキシコを中心とする米州スペイン語向け、ブラジル向けを個別に用意する。画面言語と配信ストアフロントは別に管理し、簡体字版は作らない。
