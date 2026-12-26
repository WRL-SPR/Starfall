
![Starfall — Voice and text for your Mac](assets/starfall-banner.svg)

<p align="center">
  <a href="README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14+">
  <a href="https://github.com/walidboulanouar/freefall/tree/v0.3.1"><img src="https://img.shields.io/badge/based%20on-Freefall%200.3.1-6b5bff" alt="Based on Freefall 0.3.1"></a>
</p>

<p align="center"><b>すでに契約しているAIプランで、頼めばすぐに動くMacアシスタントです。</b></p>

> この日本語版は、使う人向けの内容をまとめたものです。検証範囲と開発方法は[英語版](README.md)をご覧ください。

<img align="right" src="assets/starfall-icon.png" width="108" alt="Starfallのアプリアイコン">

**Starfall**は、声や文字でMacのアプリを操作する無料のオープンソースベータ版です。オープンソースの画面・音声エージェント[Freefall](https://github.com/walidboulanouar/freefall) 0.3.1をもとにしています。ウィジェットに「Macのキーボードショートカット一覧を探して」と頼むと、Apple公式の案内ページを探してブラウザで開き、結果を画面下の字幕で知らせます。クリックが必要な作業では、専用のポインタが押す位置を示します。

**すでに契約しているプランやローカルLLMで**、誰でも簡単にすばやくコンピュータを操作できるようにすることが目標です。WindowsとLinux用のコードは元のプロジェクトのもので、StarfallはMacでのみ確認しています。

## インストール

**Appleシリコン（M1以降）とmacOS 14以降**が必要です。Intel Macでは動きません。

1. [Releases](https://github.com/jinquell/Starfall/releases)から`Starfall-…-arm64.dmg`をダウンロードします。
2. DMGを開き、**Starfall**を**Applications**フォルダにドラッグします。
3. Starfallを開きます。初回は、開発元を確認できないアプリとしてmacOSにブロックされます。警告を閉じ、**システム設定 → プライバシーとセキュリティ**の下のほうにある**このまま開く**を押して、もう一度確認します。

警告が出るのは、Appleの有料の開発者証明書による署名も、Appleによる公証も受けていないためです。必ず上のReleasesからダウンロードしたファイルだけを開いてください。ファイルが本物かどうかは、ターミナルで`shasum -a 256 ファイル名`を実行し、リリースに書かれた値と比べて確認できます。

自動アップデートはありません。新しい版も同じ方法でダウンロードし、アプリを置き換えてください。

### 最初の設定

アプリの画面は韓国語と英語だけに対応しており、日本語のMacでは英語で表示されます。

1. メニューバーの星を右クリックし、**Settings → General**で画面の言語とウィジェットの位置を選びます。
2. **Settings → Voice**で音声認識モデルを用意し、話す言語を日本語にします。標準のParakeetはヨーロッパの25言語だけに対応しているため、日本語には**Whisper**か、macOS 26以降のAppleの音声認識を選んでください。
3. **Settings → Models**で使うモデルを選びます。ウィジェットのモデルアイコンからも変更できます。
4. ウィジェットをクリックして入力するか、マイクを押して話します。音声のショートカットは**Settings → Shortcuts**で確認できます。

| 権限 | 用途 |
| --- | --- |
| 画面収録 | モデルに送る画面 |
| アクセシビリティ | ボタンを押す、入力欄を選ぶ、文字を入力する |
| マイク | 声での依頼 |

権限はターミナルではなく**Starfall**に与えてください。画面収録を許可したあとは、アプリを終了して開き直します。

## 主な機能

- **ウィジェットと字幕。** 声や文字で頼み、結果を字幕で確認します。
- **作業のじゃまをしない操作。** Backgroundモードでは、自分のポインタを動かさずに対象のアプリを操作します。
- **モデルを選べます。** ChatGPTやClaudeのプラン、APIキーを使うサービス、自分のコンピュータで動くモデルに対応しています。
- **Macの中での音声認識。** ローカルの音声モデルを使えば、声がMacの外に出ることはありません。
- **MCPサーバー。** ほかのエージェントも、同じ安全確認を通して画面を見たり操作を頼んだりできます。

依頼は、選んだモデルが理解できる言語であれば何語でもかまいません。ただし、作業中に割り込む「stop」や「no,」などの言葉は、韓国語と英語だけに対応しています。

| モード | 動作 | 自分のポインタ |
| --- | --- | --- |
| Dry-run | 計画と位置を示すだけで、何も押しません。 | 動かない |
| Background（推奨） | 対象のアプリだけを操作します。ほかのアプリを使い続けられます。 | 動かない |
| Drive | 実際のマウスとキーボードを使います。設定で許可が必要です。 | 動く |
| Guide | 場所を指して説明するだけです。 | 動かない |

## モデルの選択

- **ChatGPTプラン:** OpenAI公式の「Sign in with ChatGPT」で接続します。
- **Claudeプラン:** 自分でインストールしてログインした公式のClaude Codeを、変更せずにそのまま実行します。Pro、Max、Ultraのいずれかが必要で、Backgroundモードでのみ動きます。
- **APIキー・ローカルモデル:** OpenAI、Anthropic、Gemini、OpenRouter、DeepSeek、Ollama、LM Studioなどに対応しています。[元のモデルガイド（英語）](README-Freefall.md#use-any-model)

StarfallはClaudeのログインを提供せず、ログイン情報も読み取りません。Anthropicは、ほかのアプリがClaudeのログインを提供することや、利用者に代わってプランでリクエストを送ることを認めていません。このアプリのようにバックグラウンドで実行する方法がこれに当たるかどうかは、文書に明確に書かれていません。各自で規約を確認し、自分のアカウントだけで使ってください。[公式の案内](https://code.claude.com/docs/en/legal-and-compliance)

## プライバシーと安全

- 画面、話した内容の文字、作業に必要なアプリの情報が、選んだモデルのサービスに送られることがあります。見られたくないウインドウは先に閉じてください。
- パスワード欄の値は読み取らず、送信もしません。
- **ChatGPTやClaudeのプランでの依頼は、確認を求めません。** 送信や削除もそのまま実行するため、はっきりと頼んでください。支払い、署名、パスワードの入力は行わず、自分でするように案内します。
- **APIキーやローカルモデルでは、** 送信、削除、支払い、ログイン情報の入力の前に確認します。
- **いつでも止められます。** Escを1秒以内に2回押すか、ウィジェットをクリックします。

アプリによってはクリックできないことがあります。セキュリティの問題は[SECURITY.md](SECURITY.md)をご覧ください。

## クレジットとライセンス

Starfallは[Freefall 0.3.1](https://github.com/walidboulanouar/freefall/tree/v0.3.1)をもとにした独立したプロジェクトで、Freefallの公式版ではありません。元の著作権表示と[MITライセンス](LICENSE)を引き継いでいます。

OpenAI、Anthropic、Googleとは関係のない個人のプロジェクトで、各社の保証や後援は受けていません。ChatGPT、Claude、Geminiなどの名前は各社の商標で、接続先のサービスを示すためだけに使っています。
