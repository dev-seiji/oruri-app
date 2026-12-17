<p align="center"><img src="Icon/banner.png" width="100%" alt="Oruri: 枝の上でさえずる青いオオルリ"></p>

<p align="center"><b>話す。文字が出る。</b></p>

<p align="center">macOS 用の音声入力: キーを押したまま話すと、いま使っているアプリに文字が入ります。<br>ドラッグした音声や動画の文字起こしも、Mac の中でもクラウドでもできます。</p>

<p align="center"><a href="https://oruri-app.vercel.app"><b>oruri-app.vercel.app</b></a> · Oruri のウェブサイト（ポルトガル語）</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-1E50A2?style=flat-square&logo=apple&labelColor=0F2350" alt="macOS 14 以降">
  <img src="https://img.shields.io/badge/Swift-5.9-1E50A2?style=flat-square&logo=swift&logoColor=white&labelColor=0F2350" alt="Swift 5.9">
  <img src="https://img.shields.io/badge/license-GPL--3.0-1E50A2?style=flat-square&labelColor=0F2350" alt="GPL-3.0 ライセンス">
  <img src="https://img.shields.io/badge/built%20with-Claude%20Code-C99A1E?style=flat-square&labelColor=0F2350" alt="Claude Code で制作">
  <img src="https://img.shields.io/badge/project-portfolio-1E50A2?style=flat-square&labelColor=0F2350" alt="ポートフォリオ用のプロジェクト">
</p>

<p align="center"><a href="https://github.com/dev-seiji/oruri-app/actions/workflows/qa.yml"><img src="https://img.shields.io/github/actions/workflow/status/dev-seiji/oruri-app/qa.yml?branch=main&style=flat-square&logo=githubactions&logoColor=white&label=QA&labelColor=0F2350" alt="QA"></a></p>

<p align="center"><a href="README.md">🇺🇸 English</a> · <a href="README.es.md">🇪🇸 Español</a> · <a href="README.pt-BR.md">🇧🇷 Português</a> · 🇯🇵 日本語</p>

<p align="center"><b><a href="#機能">機能</a> &nbsp;|&nbsp; <a href="#はじめかた">はじめかた</a> &nbsp;|&nbsp; <a href="#プライバシー">プライバシー</a> &nbsp;|&nbsp; <a href="#作り方">作り方</a> &nbsp;|&nbsp; <a href="#ライセンス">ライセンス</a></b></p>

Oruri は SwiftUI で作った macOS 用の音声入力アプリです。キーを押したまま話すと、入力中のアプリに文字が入ります。
ドラッグした音声・動画ファイルも、1 本ずつ順番に文字起こしします。

<p align="center"><a href="video/oruri.mp4"><img src="video/capa.png" width="80%" alt="Oruri の動画を見る"></a></p>
<p align="center"><sub>40 秒でわかる Oruri（クリックで再生・音声あり）</sub></p>

<p align="center"><img src="screenshots/home-light.png" width="49%" alt="ライトモードのホーム"> <img src="screenshots/home-dark.png" width="49%" alt="ダークモードのホーム"></p>
<p align="center"><sub>ライトモードとダークモードの Oruri のホーム画面。さえずりの線が声に合わせて動きます。</sub></p>

> [!NOTE]
> Claude Code とのバイブコーディングで作ったポートフォリオ用のプロジェクトです。ダウンロードできる完成版はないので、ソースからビルドしてください（[はじめかた](#はじめかた)を参照）。

**現在のバージョン: 0.7.4** — すべての変更履歴は [CHANGELOG.md](CHANGELOG.md)（英語）と、アプリの Settings › Updates にあります。

名前は日本の青い鳥・オオルリから。「大きな瑠璃」という意味です。

## 作り方

Oruri は個人のポートフォリオ用プロジェクトで、AI ツールが実際のアプリの中でどう動くかを学ぶために、Claude（[Claude Code](https://claude.com/claude-code)）と
バイブコーディングで作りました。私がやりたいことを普通の言葉で伝え、各バージョンを自分の Mac で試して、変更をひとつずつ承認し、
コードは Claude が書きました。その過程で:

- 29 項目のロードマップを、アイデアから完成まで 1 つずつ進めました（0.1.0 から 0.7.1 まで。[CHANGELOG.md](CHANGELOG.md) を参照）。
- すべての変更は `./qa.sh` を通します: 95 個の自動テスト（数字の読み、話し言葉での言い直し、AI の安全チェック、無音の検出など）、
  4 つの表示言語の翻訳チェック、ビルド、アプリの起動確認。
- Claude Security のスキャンを 2 回行い、確認された問題はすべて修正しました（0.5.7 と 0.7.1）。
- Groq のレート制限ヘッダーや、8 GB の Mac での Ollama の速度など、実際の計測をもとに判断しました。

GPL-3.0 のオープンソースで、無料のエンジンで動きます: Mac 上での文字起こし、自分の API キーを使う Groq、そして AI 整形（任意）には
Groq かローカルの Ollama。署名済みのダウンロードも有料版もないので、ソースからビルドしてください（「はじめかた」を参照）。

## 機能

### 音声入力

- **キーを押したまま、どのアプリでも話せる。** 離すとカーソルの位置に文字が入ります。キーは自由に選べます（Fn、Command、Option、Control、Shift、左右どちらでも）。⌃⇧D のような組み合わせショートカットも使えます（Esc、F1–F12、Backspace、Enter 以外）。2 回すばやく押すとハンズフリー、Esc で取り消し。
- **話しながら言い直せる。** 間違えた部分、言い直しのことば、正しい部分を続けて言うと（"pro Pedro, errei, pro Paulo"、"na quinta, quer dizer, na sexta"）、直したほうだけが残ります。何度続けて言い直しても大丈夫（最後のものが有効）。簡単なものは AI を使わず決まったルールで処理します。
- **どこにでも入力できる。** ⌘V で貼り付けるか直接入力し、Electron や Chromium のアプリ（Claude、ChatGPT、Chrome、Slack）でも使えます。クリップボードは保持または復元します。貼り付け先がないときやアクセシビリティがオフのときは、録音バブルに「Copied · ⌘V」と表示。とても長い録音はコピーだけ行い、AI アプリやターミナルではそのままの文字を入れます。
- **声のない音声は無視する。** 無音の録音やファイルは音量で見分けて、文字起こしせずに捨てます。

### 文字起こし

- **Mac の中でも、クラウドでも。** Mac では Apple の認識（macOS 26 以降は `SpeechAnalyzer` + `SpeechTranscriber`、それより前は `SFSpeechRecognizer`）を使い、句読点つきで、キー不要、音声はコンピューターの外に出ません。クラウドでは Groq（Whisper large v3 / turbo）を使い、自分のキーはキーチェーンに保存されます。
- **音声や動画をドラッグして文字起こし。** WAV、MP3、M4A、MP4、MOV などを Home、フォルダのボタン、または *このアプリケーションで開く › Oruri* からキューに入れると、変換して順番に文字起こしします。
- **話した句読点がわかる。** 「comma」「new line」「vírgula」などは記号に。フィラーは消え、数字は数字表記に（英語とポルトガル語。0.2.1 のようなバージョンや小数も）。自分の辞書で似た音のことばも直します。
- **AI での整え（使うかは自由）。** Groq（速い、クラウド、文字起こしと同じキー）またはローカルの Ollama モデルが、句読点・大文字・つづりを整え、言い直しを反映します。AI が数字・名前・否定・単語を変えたり、文の一部を消したり書き換えたりしたら、元の文字起こしを使います。

### アプリ

- **メニューバーだけで動かせる。** 任意: ウィンドウを開かずに起動し、Dock とメニューバーに置いておけます。
- **ノートのような、落ち着いた画面。** サイドバー（ホーム、履歴、使用量、ヘルプ）はマウスを乗せると開き、メニューのボタンで開いたままにできます。ホームには声に合わせて動く「さえずりの線」（クリックで録音）、マイクとモデルの選択、最近の音声入力がセリフ体で並びます。Settings は引き出しの中で、セクションごとに開けます。Dictionary、Pro、外観（System、Light、Dark）、Settings は上のバーに。使用量には上限のバーと費用、ヘルプには よくある質問、各画面のガイド、検索、問い合わせがあります。
- **4 つの言語。** 画面は English、Español、Português、日本語（Settings › Advanced › Language）で、すぐに切り替わります。標準は英語。翻訳は `Localization/translations.txt` にあります。
- **履歴は Mac に保存。** 最終的な文字と違うときは、認識が聞き取った内容（「Heard: …」）も表示。検索、失敗した文字起こしの再試行、保存期間の上限、録音後に実行するシェルコマンドもあります。

### エンジンの比較

| | Mac の中（Apple） | Groq | Ollama |
|---|---|---|---|
| **できること** | 文字起こし | 文字起こしと文章の整え | 文章の整えだけ |
| **速さ** | 速い | いちばん速い | Mac の性能しだい |
| **プライバシー** | Mac の外に出ない | 音声と文字が Groq に送られる | Mac の外に出ない |
| **費用** | 無料 | 1 日の上限までは無料 | 無料 |
| **キー** | 不要 | 必要（無料） | 不要 |
| **インターネット** | 不要 | 必要 | モデルのダウンロード時だけ |

**どれを選ぶ？** プライバシー重視なら Mac の中 + Ollama。速さ重視なら両方 Groq。組み合わせも自由で、たとえば Mac の中で文字起こしして Groq で整えることもできます。

## プライバシー

- Mac 上のエンジンと Ollama を使う場合、何も Mac の外に出ません。
- Groq を使う場合、録音した音声（AI 整形では文章も）を、あなた自身の API キーで Groq に送ります。
- API キーは macOS のキーチェーンに保存し、ファイルやコードには入れません。履歴と録音は
  `~/Library/Application Support/Oruri` に保存され、保存期間の上限とすべて削除するボタンがあります。

## はじめかた

### 必要な環境

- macOS 14 以降（Apple シリコン推奨）
- Swift 5.9 以降（Xcode または Command Line Tools）

### ビルドして起動

1. リポジトリをクローンしてアプリをビルドします:

   ```bash
   git clone https://github.com/dev-seiji/oruri-app.git
   cd oruri-app
   ./build-app.sh && open build/Oruri.app
   ```

2. 最初の案内に従って、マイク、アクセシビリティ（Oruri が貼り付けるため）、音声認識を許可し、音声入力のキーを選びます。
3. 任意: 高速なクラウドの文字起こしと AI 整形には、Settings › Models に[無料の Groq API キー](https://console.groq.com/keys)を入れます。
   Mac の中だけで AI 整形をするなら [Ollama](https://ollama.com) をインストールします。
4. fn を押したまま話します。

> [!TIP]
> 設定なしで試したいときは、Mac の中のエンジンを使えばキーもインターネットも不要です。アプリを開いて許可を出し、fn を押したまま話すだけ。

> [!IMPORTANT]
> アクセシビリティの許可がないと Oruri は貼り付けできません。文字はコピーされたままになり、録音バブルに「Copied · ⌘V」と表示されます。

変更後にすべて確認するには `./qa.sh` を実行します: テスト、翻訳チェック、ビルド、アプリの起動確認。

> [!WARNING]
> macOS はマイク、音声認識、アクセシビリティの許可をアプリの署名に結びつけます。`build-app.sh` は、キーチェーンに名前が **Local Signing** で終わる
> ローカルのコード署名証明書（例: *Oruri Local Signing*）があれば最初のものを使って署名するので、ビルドし直しても許可は残ります。
> なければアドホック署名になり、ビルドのたびに macOS が許可を求めます。

開発中は `swift run` も使えます。

> Xcode をすべて入れていないと SwiftUI の `@State` マクロを展開できないため、このプロジェクトは `@LocalState`
> （`Sources/Oruri/LocalState.swift`）という、`StateObject` で作った同等の代わりを使っています。

## プロジェクトの構成

| パス | 内容 |
|---|---|
| `Sources/Oruri/OruriApp.swift` | アプリの起動、ウインドウ、メニューバー |
| `Sources/Oruri/AppState.swift` | アプリの状態と `Settings` |
| `Sources/Oruri/Store.swift` | 設定・履歴・辞書の保存、API キーはキーチェーン |
| `Sources/Oruri/AudioRecorder.swift` | マイクから 16 kHz モノラル WAV への録音、マイクの選択 |
| `Sources/Oruri/Usage.swift` | Mac で数えた Groq の使用量、無料プランの上限と料金 |
| `Sources/Oruri/Transcription.swift` | Mac 上とクラウドの文字起こし、音声・動画ファイルの変換 |
| `Sources/Oruri/TextPipeline.swift` | 話した句読点、つなぎ言葉、辞書、数字 |
| `Sources/Oruri/LLMCleanup.swift` | Groq か Ollama による任意の整形と安全チェック |
| `Sources/Oruri/Delivery.swift` | 入力中のアプリへの貼り付け・入力、メディアキー、ログイン時に開く、録音後のコマンド |
| `Sources/Oruri/HotkeyMonitor.swift` | 全体で使える音声入力キー（押したまま話す / 2 回押し） |
| `Sources/Oruri/DictationController.swift` | 録音 → 文字起こし → 整形 → 入力 → 履歴の流れをまとめる |
| `Sources/Oruri/ContentView.swift` | メインウインドウ、サイドバー、上部バー、外観ボタン、Pro ウインドウ |
| `Sources/Oruri/HomeView.swift` | ホーム: さえずりの線、数字、最近の入力、履歴の一覧 |
| `Sources/Oruri/DictionaryView.swift` | 自分用の辞書 |
| `Sources/Oruri/SettingsView.swift` | 設定の引き出しと各セクション、使用状況、ヘルプ |
| `Sources/Oruri/OnboardingView.swift` | 最初の案内 |
| `Sources/Oruri/RecordingIndicator.swift` | Dock の上に出る録音バブル: アプリのアイコンと声の線 |
| `Sources/Oruri/OllamaService.swift` | Ollama が動いているか確認し、ターミナルなしで起動 |
| `Sources/Oruri/Theme.swift` | 配色 |
| `Sources/Oruri/Localization.swift` | 画面の言語: `T("…")` が翻訳を探し、英語がキー |
| `Tests/OruriTests/` | 自動テスト（Swift Testing）。`./qa.sh` で実行 |
| `qa.sh` | 変更ごとの QA: テスト、翻訳、ビルド、起動 |
| `Localization/` | `translations.txt`（es、pt、ja の全テキスト）と、JSON を生成・確認する `build.py` |
| `Icon/` | アイコンの元データ（`oruri.svg` と 16–32 px 用の `oruri-small.svg`）、メニューバーのシルエット、生成された `AppIcon.icns` |

## 配色

オオルリの名前の由来である、日本の伝統色・瑠璃色がもとです。値はライト / ダーク。

| 役割 | トークン | Hex |
|---|---|---|
| メイン（瑠璃色） | `brand` | `#1E50A2` / `#6E95E0` |
| 紺、強調する文字 | `brandDeep` | `#0F2350` / `#BCD0F5` |
| 淡い青、選択中の項目 | `brandSoft` | `#E6EDF8` / `#17233D` |
| 金、Pro と細部 | `highlight` | `#C99A1E` / `#E3B94A` |
| 背景 | `contentBackground` | `#FFFFFF` / `#0D1220` |
| 面 | `statsBackground` | `#F4F6FA` / `#161D2E` |
| 本文 | `primaryText` | `#1A1F2B` / `#E8ECF4` |
| 補足の文字 | `secondaryText` | `#5D6573` / `#A2ABBC` |
| 録音中 | `recording` | `#D94A3D` / `#E5675B` |

## 謝辞

- Mac 上での文字起こしに使った Apple の Speech フレームワーク（`SpeechAnalyzer` と `SFSpeechRecognizer`）
- Whisper による高速な文字起こしとテキストモデルを提供する [Groq](https://groq.com)
- AI 整形をローカルで動かすための [Ollama](https://ollama.com)
- このアプリをバイブコーディングで一緒に作った AI プログラミングパートナー、[Claude Code](https://claude.com/claude-code)

## 貢献について

バグ報告や提案は issue で歓迎します。コードの pull request は今のところ受け付けていません。[CONTRIBUTING.md](CONTRIBUTING.md) を参照してください。
セキュリティの問題は [SECURITY.md](SECURITY.md) を参照してください。

## ライセンス

[GPL-3.0](LICENSE)。

---

<p align="center"><img src="Icon/banner.png" width="420" alt="Oruri"></p>

<p align="center"><b><a href="#機能">機能</a> · <a href="#はじめかた">はじめかた</a> · <a href="CHANGELOG.md">CHANGELOG</a> · <a href="LICENSE">GPL-3.0 ライセンス</a></b></p>

<p align="center"><sub>♥ と Claude Code で制作 · <a href="#readme">↑ トップへ戻る</a></sub></p>
