<p align="center">
  <img src="./assets/brand-e/readme/ja/hero.svg" width="100%" alt="AgentController は Bluetooth TV リモコンを Mac の片手コントローラーに変え、リモコンのマイクを音声入力へ接続します。">
</p>

<p align="center">
  <a href="./README.md">简体中文</a> ·
  <a href="./README.en.md">English</a> ·
  <strong>日本語</strong> ·
  <a href="./README.ko.md">한국어</a>
</p>

<p align="center">
  <a href="https://flamemida.github.io/AgentController/en/">公式サイト (EN)</a> ·
  <a href="https://flamemida.github.io/AgentController/">中国語サイト</a> ·
  <a href="https://github.com/FlameMida/AgentController/issues/new/choose">Issue を報告</a>
</p>

<p align="center">
  <a href="#01-概要">概要</a> ·
  <a href="#02-スクリーンショット">実機画面</a> ·
  <a href="#03-インストール">インストール</a> ·
  <a href="#04-機能と技術アーキテクチャ">機能と技術</a> ·
  <a href="#05-ライセンスと謝辞">ライセンス</a> ·
  <a href="#06-コントリビューションとフィードバック">フィードバック</a>
</p>

<p align="center">
  <code>v1.2.0</code> · <code>macOS 14+ (Apple Silicon)</code> · <code>ネイティブ Swift 6 · 外部依存ゼロ</code> · <a href="./LICENSE">GPL-3.0</a> · <a href="./DESIGN.md">DESIGN.md</a> · <a href="./Architecture.md">Architecture.md</a>
</p>

---

<a id="01-概要"></a>
<p align="center">
  <img src="./assets/brand-e/readme/ja/section-01.svg" width="100%" alt="01 プロジェクト概要：BLE HID と ATVV の独立 2 チャンネル構成。">
</p>

**AgentController** は、macOS 上で AI Agent を活用する開発者のためのネイティブ片手操作コンソールです（Bundle ID：`com.agentcontroller.app`）。2 本の独立した BLE チャンネルにより、市販の Bluetooth TV リモコンをデスク上のコマンド端末へ変えます：

- **キーチャンネル（BLE HID）**：方向パッド、OK、戻る、メニュー、ホーム、TV 専用キーが前面アプリとターミナル CLI プロセスに応じて自動切替。破壊的な HID Seize を使わないため、物理キーボード・マウス・メディア操作を妨げません。
- **音声チャンネル（BLE ATVV）**：リモコンの音声ボタンを押し続けるだけで `16 kHz IMA ADPCM` 音声をリアルタイム受信し、同梱の Apple 公証済み **BlackHole 2ch** 仮想オーディオドライバ経由で Tencent Chatterfly、Doubao IME、NetEase Bageshuo、または macOS 音声入力へ直結します。
- **ネイティブ・ゼロ依存設計**：Swift 6 / SwiftUI / AppKit / SceneKit / ScreenCaptureKit のみで構成。デフォルトではメニューバー常駐（Dock 非表示）の Accessory モードで動作し、4 種類のダークオブシディアン Liquid Glass オーバーレイにより片手操作を直感的に支援します。

---

<a id="02-スクリーンショット"></a>
<p align="center">
  <img src="./assets/brand-e/readme/ja/section-02.svg" width="100%" alt="02 実機画面：自動認識ハードウェア 4 機種と V1 ネイティブ画面キャプチャ。">
</p>

### 自動認識ハードウェア（Blender 正投影レンダリング）

Bluetooth 接続時に HID の `VID/PID` または BLE Device Information Service（DIS）を読み取り、該当する SceneKit 3D モデル・2D アートワーク・物理キー配列を自動ロードします：

<p align="center">
  <img src="./assets/brand-e/readme/hardware-lineup.png" width="100%" alt="自動認識に対応する4機種を同じ縮尺で並べた Blender の正投影図。左から RC003-MS、RC001-MS、G9N9N、GY3LE。">
</p>

| 型番 | 表示名 | 外形寸法（mm） | キー数 | 自動認識識別子 |
| --- | --- | --- | --- | --- |
| **RC003-MS** | Xiaomi Bluetooth Remote 2 Pro | `138.0 × 35.0 × 8.9` | 13 キー | `VID 0x2717 · PID 0x32B8` |
| **RC001-MS** | Xiaomi Bluetooth Remote 2 | `146.5 × 37.0 × 14.3` | 13 キー | `VID 0x2717 · PID 0x32B9` |
| **G9N9N** | Chromecast 音声リモコン | `122.0 × 38.0 × 18.0` | 15 キー（側面音量キー付） | `VID 0x18D1 · PID 0x9450` |
| **GY3LE** | Google TV Streamer リモコン | `137.0 × 38.0 × 16.0` | 15 キー（側面・スターキー付） | `BLE DIS · GY3LE` |

### V1 メイン設定ウィンドウと主要ワークフロー

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/mapping-wide-dark.png" width="100%" alt="ワイドウィンドウ 1160×744 のキーマッピング画面：フローティング Liquid Glass サイドバー、同一平面 3D コールアウト、固定 3 スロットインスペクタ。">
      <p align="center"><sub><strong>ワイド 3D キーマッピング画面（1160×744）</strong><br>ハードウェアパスポート、2 段シーンバナー、同一平面 3D callout、固定 3 スロット編集</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/mapping-narrow-dark.png" width="100%" alt="ナローウィンドウ 800×816 の独立レイアウト：左 172px 3D 台座と右 2 列ゼロスクロール全キー一覧。">
      <p align="center"><sub><strong>専用ナローレイアウト（960px 未満ブレークポイント）</strong><br>184px サイドバー、172px 3D 台座 + 2 列ゼロスクロール全キー配列 + 下部フル幅インスペクタ</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/fullscreen-3d-dark.png" width="100%" alt="フルスクリーン 3D インタラクティブプレビュー：ダークオブシディアン背景、4 カメラプリセット、3 スロットボトムバー。">
      <p align="center"><sub><strong>フルスクリーン 3D インタラクティブプレビュー</strong><br>暗色フロストガラス幕、178px ワイド注釈、4 視点プリセット、余白タップまたは Esc で終了</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/profiles-modal-dark.png" width="100%" alt="非アクティブシーン（Spotify）用の独立モーダル編集シート（970×642）。メイン画面の Claude Code に影響しません。">
      <p align="center"><sub><strong>非アクティブシーン独立モーダル編集（970×642）</strong><br>アクティブな前面シーンを乱さずに Spotify 等のプロファイルを独立シートで編集</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/voice-studio-dark.png" width="100%" alt="音声スタジオ画面：リアルタイム音声チェーン、同梱 BlackHole 2ch v0.7.1 ステータス、4 種類の音声入力ツール自動検出。">
      <p align="center"><sub><strong>音声スタジオとオーディオチェーン監視</strong><br>公式署名済み BlackHole 2ch v0.7.1 同梱管理と 4 種の音声入力ホットキー自動同期</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/general-permissions-dark.png" width="100%" alt="一般設定画面：ハードウェアパスポート、デフォルト有効の Dock 非表示設定、4 権限のリアルタイム状態・ワンクリック再確認カード。">
      <p align="center"><sub><strong>一般設定 · パスポートと 4 権限リアルタイム確認カード</strong><br>Dock 非表示時のメニューバー固定保護と、4 つのシステム権限を随時ワンクリック確認</sub></p>
    </td>
  </tr>
</table>

### ダークオブシディアン・メニューバーと 4 種のシステムオーバーレイ

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/menubar-obsidian-dark.png" width="100%" alt="ダークオブシディアン Liquid Glass メニューバーパネル（324pt）：リモコン実機サムネイル、バッテリー残量、現在の有効シーン直行ボタン。">
      <p align="center"><sub><strong>ダークオブシディアン・メニューバー（324pt）</strong><br>実機サムネイル、リアルタイム残量、独立した「現在の有効シーン」マッピング直行行</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/overlay-window-picker-dark.png" width="100%" alt="ウィンドウスイッチャーオーバーレイ：直前ウィンドウを事前選択し、青いフォーカスリングが滑らかに移動します。">
      <p align="center"><sub><strong>ウィンドウスイッチャー（全デスクトップ・最小化対応）</strong><br>直前ウィンドウを事前選択。画面収録許可時は ScreenCaptureKit ライブサムネイルへ自動切替</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/overlay-control-island-dark.png" width="100%" alt="App コントロールモードのトップ Dynamic Island（4 キー早見表）、右下バッジ、下部ダークヒントバー。">
      <p align="center"><sub><strong>App コントロールモード・ダイナミックアイランド 3 点セット</strong><br>上部 4 キー早見アイランド、クリックスルー右下バッジ、下部ダークヒントバー</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/overlay-system-menu-hold-dark.png" width="100%" alt="システム機能メニュー：3×3 SF Symbols グリッドと危険操作の 3.0 秒下から上への赤塗り確定 UI。">
      <p align="center"><sub><strong>システム機能メニュー（3.0 秒長押し確定セーフガード）</strong><br>アプリ終了・画面ロック・ディスプレイ休止は OK または左クリック 3 秒長押しで実行</sub></p>
    </td>
  </tr>
</table>

<p align="center">
  <img src="./assets/readme/screenshots/overlay-app-wheel-dark.png" width="76%" alt="8 ノード浮遊型 Liquid Glass アプリホイール：矩形枠なしの円環軌道、最短弧回転インジケータ、172px 中央フロストレンズ。">
  <br>
  <sub><strong>8 ノード浮遊型 Liquid Glass アプリホイール</strong> · 外枠なしの純粋な円環リング。方向キーの最短弧回転で直近 8 アプリを瞬時に切替</sub>
</p>

---

<a id="03-インストール"></a>
<p align="center">
  <img src="./assets/brand-e/readme/ja/section-03.svg" width="100%" alt="03 インストール手順：ペアリング、導入またはビルド、権限付与、任意で BlackHole 2ch を導入。">
</p>

<p align="center">
  <img src="./assets/brand-e/readme/ja/install-path.svg" width="100%" alt="Bluetooth ペアリングからアプリ署名、TCC 権限設定、BlackHole 2ch 仮想声カード導入までのフロー図。">
</p>

### 動作環境

- **OS**：macOS 14.0（Sonoma）以降（macOS 26/27 のネイティブ Liquid Glass に対応。旧バージョンおよび「透明度を下げる」有効時は高コントラスト表現へ自動切替）
- **対応リモコン**：Xiaomi Bluetooth Remote 2 Pro（`RC003-MS`）、Xiaomi Bluetooth Remote 2（`RC001-MS`）、Chromecast 音声リモコン（`G9N9N`）、Google TV Streamer リモコン（`GY3LE`）。その他の標準 HID Consumer リモコンは汎用プロファイルで動作
- **ビルド環境**：Apple Silicon（`arm64`）macOS と Xcode（Swift 6 SDK・`SwiftUIMacros` プラグイン）。外部パッケージマネージャ不要

### 方法 A：ビルド済みリリースを利用（推奨）

1. [GitHub Releases](https://github.com/FlameMida/AgentController/releases) から最新の `AgentController-1.2.0.zip` または `.dmg` をダウンロードし、`AgentController.app` を `/Applications` へコピーします。
2. macOS の「システム設定 → Bluetooth」でリモコンをペアリングします（Xiaomi は「ホーム + 戻る」約 3 秒長押し、Google は「戻る + ホーム」長押し）。
3. `AgentController` を起動し、初回ガイドに従って **Bluetooth**・**入力監視**・**アクセシビリティ** を許可します（後から「一般 → システム権限と認証」で状態確認と再設定が可能）。
4. リモコンのマイクで音声入力を使う場合は、初回ガイドまたは「音声」ページから同梱の公式署名済み **BlackHole 2ch v0.7.1** をワンクリックで導入します。

### 方法 B：ソースコードからビルド＆固定証明書署名

> **最初に `scripts/setup-signing.sh` を実行する理由**
> macOS の TCC 権限（アクセシビリティ / 入力監視）はコード署名の Designated Requirement に紐づきます。固定のローカル証明書 `AgentController Dev` で署名することで再ビルド時も権限が維持されます（`scripts/package.sh` は ad-hoc 署名への暗黙フォールバックを禁止しています）。

```bash
# 1. リポジトリをクローン
git clone https://github.com/FlameMida/AgentController.git
cd AgentController

# 2. デバッグビルドと組み込みセルフテスト全実行（swift build は使用しません）
./build.sh
.build/AgentController --self-test

# 3. 固定署名証明書「AgentController Dev」を初回のみ作成
./scripts/setup-signing.sh

# 4. Release ビルド・署名・検証（dist/AgentController.app を生成）
./scripts/package.sh
./scripts/package-lint.sh

# 5. アプリケーションフォルダへコピーして起動
cp -R dist/AgentController.app /Applications/
open /Applications/AgentController.app
```

<details>
<summary>開発・診断用 CLI オプション</summary>

```bash
.build/AgentController --ui-preview                                   # Bluetooth/HID を起動せず設定 UI のみ表示
.build/AgentController --doctor                                       # 環境診断レポートを出力
.build/AgentController --self-test mapping                            # 特定スイートのみテスト実行
.build/AgentController --snapshot /tmp/snaps --snapshot-preset readme # README 用の暗色実機スクリーンショットを生成
```

</details>

---

<a id="04-機能と技術アーキテクチャ"></a>
<p align="center">
  <img src="./assets/brand-e/readme/ja/section-04.svg" width="100%" alt="04 機能と技術アーキテクチャ：独立した BLE 2 チャンネル、自動追従シーン、音声スタジオ。">
</p>

### 4.1 物理分離されたデュアル BLE チャンネル

<p align="center">
  <img src="./assets/brand-e/readme/ja/ble-channels.svg" width="100%" alt="HID キー再マッピング経路と ATVV 16 kHz IMA ADPCM 音声ストリーミング経路を完全分離したアーキテクチャ図。">
</p>

- **キー入力**：BLE HID（`0x07` + `0x0C`）→ `hidutil` 再マッピング → `CGEventTap` / セキュア入力保護 → `MappingEngine` → 前面アプリの操作。
- **音声入力**：ATVV GATT（`AB5E000x`）→ `16 kHz IMA ADPCM` デコード → `AudioBridge` → `BlackHole 2ch v0.7.1` → 音声入力ツール。`AudioBridge` は `BlackHole2ch_UID` に厳密バインドし、利用不可時は即座に転送を停止（Mac スピーカーへは決してフォールバックしません）。

### 4.2 自動追従シーンと独立音声スタジオ

<p align="center">
  <img src="./assets/brand-e/readme/ja/scene-voice-map.svg" width="100%" alt="上段に 7 種の AI Agent と 4 種の音楽プレイヤー、下段にシーン独立の 4 種の音声入力ツールを配置した構成図。">
</p>

| 機能領域 | V1 実装内容 |
| --- | --- |
| **14 種の組み込みスマートシーン** | 7 種の AI Agent（Claude Code、Codex CLI、Antigravity、Antigravity CLI、Claude Desktop、ChatGPT、Pi Agent）+ 4 種の音楽アプリ（Spotify、YouTube Music、QQ Music、NetEase Cloud Music）+ Chrome / Feishu + グローバル標準。ターミナル内 CLI プロセス（`claude`、`codex` 等）も自動判定。 |
| **3 スロット片手誤操作防止モデル** | 全キーに「通常タップ / 長押し / TV 専用モード」の固定 3 スロットを提供し、シーン固有の上書きのみ 6px アンバードットで明示。継承スロットの明示的無効化とグローバル編集へのショートカットを備え、非アクティブシーンは `970×642` の独立モーダルで安全に編集可能。 |
| **Secure Input 誤操作保護** | パスワード欄や `sudo` で macOS のセキュア入力が有効な間は、方向キー・OK・音量±（Google リモコンはミュート含む）をネイティブのまま維持し、その他の中継キーと音声キーを自動で無音化して漏洩を防ぎつつ、フォーカスを奪わない画面下部ヒントに使用可能キーを表示します。 |
| **ATVV `MIC_EXTEND` 自動延長** | 10 秒ごとにリモコンへ延長信号を送り、15–30 秒の強制マイク切断を防止（最大 5 分で安全自動停止）。Tencent Chatterfly、Doubao IME、NetEase Bageshuo、macOS 音声入力のローカル設定からホットキーを自動検出します。 |
| **AI Agent Hooks（`events.sock`）** | ローカル Unix ソケットで待機し、任意で `~/.claude/settings.json` へ Hooks を書き込むことで承認待ち通知と単一インスタンス前面表示を実現。起動時に外部設定を無断改変することはありません。 |
| **4 種の同方向モーションオーバーレイ** | ウィンドウスイッチャー（画面収録許可時は `ScreenCaptureKit` でライブサムネイルへ自動昇格）、App コントロールモードのダイナミックアイランド 3 点セット、システム機能メニュー（3.0 秒長押し確定・BLE 切断時即キャンセル）、8 ノード浮遊型 Liquid Glass アプリホイール。 |
| **孤立防止常駐と権限リアルタイム確認** | `LSUIElement=true` を標準有効化し、Dock 非表示時はメニューバーアイコンを自動ロック。一般設定の「システム権限と認証」カードから全 4 権限をいつでも確認・再誘導できます。 |

詳細な設計仕様とモジュール構成は [Architecture.md](./Architecture.md) および [DESIGN.md](./DESIGN.md) を参照してください。

---

<a id="05-ライセンスと謝辞"></a>
<p align="center">
  <img src="./assets/brand-e/readme/ja/section-05.svg" width="100%" alt="05 オープンソースライセンスと謝辞：AgentController GPL-3.0、MiRemote MIT、BlackHole 2ch GPL-3.0。">
</p>

| プロジェクト / コンポーネント | ライセンス | 帰属と補足 |
| --- | --- | --- |
| **AgentController** | [GNU GPL v3.0](./LICENSE) | すべてのソースコード、3D アセット定義、ビルド・パッケージスクリプトおよび UI 実装を GPL-3.0 で公開しています。 |
| **MiRemote** | [MIT License](./THIRD_PARTY_LICENSES.md) | 初期アーキテクチャおよび BLE HID / ATVV プロトタイプの一部は MiRemote に由来します。完全な MIT 著作権表示と許諾条項は [THIRD_PARTY_LICENSES.md](./THIRD_PARTY_LICENSES.md) に保持しています。 |
| **BlackHole 2ch (`v0.7.1`)** | [GNU GPL v3.0](https://github.com/ExistentialAudio/BlackHole) | Existential Audio Inc. 開発の macOS ゼロレイテンシ仮想オーディオループバックドライバ。未改変かつ Apple Developer ID 署名・公証済みの公式 `.pkg` を同梱し、`pkgutil --check-signature` と SHA-256 で検証します。 |

> 本プロジェクトに記載される第三者の製品名、ハードウェア型番およびブランドロゴは各権利者に帰属し、ハードウェア自動認識とアプリ連携の識別にのみ使用しています。

---

<a id="06-コントリビューションとフィードバック"></a>
<p align="center">
  <img src="./assets/brand-e/readme/ja/section-06.svg" width="100%" alt="06 コントリビューションとフィードバック：Issue、Pull Request、セキュリティ報告窓口。">
</p>

新しい Bluetooth リモコンの対応（`.usdz` モデル・2D アートワーク・キー配列）、AI Agent シーンプリセット、音声入力ツールの検出対応や不具合修正のコントリビューションを歓迎します：

- **バグ報告・機能要望**：macOS バージョン、リモコン型番、および `.build/AgentController --doctor` の出力を添えて [GitHub Issues](https://github.com/FlameMida/AgentController/issues) までお寄せください。
- **Pull Request**：[CONTRIBUTING.md](./CONTRIBUTING.md) と [CODE_OF_CONDUCT.md](./CODE_OF_CONDUCT.md) を確認のうえ、`./build.sh && .build/AgentController --self-test`、`bash -n scripts/*.sh`、`bash scripts/check-readme-assets.sh` がすべて通ることを確認してから提出してください。
- **セキュリティ報告**：未修正の脆弱性は公開 Issue に記載せず、[SECURITY.md](./SECURITY.md) に記載の非公開 Security Advisories からご報告ください。
