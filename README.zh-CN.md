
![Starfall — Voice and text for your Mac](assets/starfall-banner.svg)

<p align="center">
  <a href="README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14+">
  <a href="https://github.com/walidboulanouar/freefall/tree/v0.3.1"><img src="https://img.shields.io/badge/based%20on-Freefall%200.3.1-6b5bff" alt="Based on Freefall 0.3.1"></a>
</p>

<p align="center"><b>用你已经订阅的 AI，一开口就能帮你操作 Mac 的助手。</b></p>

> 中文版只整理了使用者需要的内容。验证范围和开发方法请看[英文版](README.md)。

<img align="right" src="assets/starfall-icon.png" width="108" alt="Starfall 应用图标">

**Starfall** 是一款免费的开源测试版应用，可以用语音或文字操作 Mac 应用。它基于开源的屏幕与语音智能体 [Freefall](https://github.com/walidboulanouar/freefall) 0.3.1。对小组件说“帮我找 Mac 键盘快捷键列表”，它就会找到 Apple 官方说明页面，在浏览器中打开，并用屏幕底部的字幕告诉你结果。需要点击时，一个单独的指针会显示点击的位置。

目标是让每个人都能**用已经订阅的方案或本地 LLM**，轻松、快速地操作电脑。Windows 和 Linux 的代码来自原项目，Starfall 只在 Mac 上做过验证。

## 安装

需要 **Apple 芯片（M1 或更新）和 macOS 14 或更高版本**，不能在 Intel Mac 上运行。

1. 从 [Releases](https://github.com/jinquell/Starfall/releases) 下载 `Starfall-…-arm64.dmg`。
2. 打开 DMG，把 **Starfall** 拖到 **Applications** 文件夹。
3. 打开 Starfall。第一次打开时，macOS 会因为无法验证开发者而阻止它。关闭警告，前往**系统设置 → 隐私与安全性**，在靠近底部的位置点按**仍要打开**，然后再次确认。

出现警告，是因为这个应用没有使用 Apple 的付费开发者证书签名，也没有经过 Apple 公证。请只打开从上面的 Releases 下载的文件。想确认文件是否为原版，可以在终端运行 `shasum -a 256 文件名`，再与发布页上的值对比。

应用不会自动更新。新版本请用同样的方法下载并替换。

### 首次设置

应用界面只有韩语和英语，在中文系统的 Mac 上会显示英语。

1. 右键点按菜单栏的星形图标，在 **Settings → General** 中选择界面语言和小组件位置。
2. 在 **Settings → Voice** 中准备语音识别模型，并把说话的语言设为中文。默认的 Parakeet 只支持 25 种欧洲语言，中文请选择 **Whisper**，或 macOS 26 及更高版本自带的 Apple 语音识别。
3. 在 **Settings → Models** 中选择处理请求的模型，也可以点按小组件上的模型图标更换。
4. 点按小组件输入文字，或按麦克风说话。语音快捷键可以在 **Settings → Shortcuts** 中查看。

| 权限 | 用途 |
| --- | --- |
| 屏幕录制 | 发送给模型的画面 |
| 辅助功能 | 按按钮、选择输入框、输入文字 |
| 麦克风 | 语音请求 |

请把权限授予 **Starfall**，而不是终端。允许屏幕录制后，请退出应用再重新打开。

## 主要功能

- **小组件和字幕。** 用语音或文字提出请求，在字幕中查看结果。
- **不打扰你的操作。** 在 Background 模式下，它操作目标应用时不会移动你的指针。
- **自选模型。** 可以使用 ChatGPT 或 Claude 订阅、需要 API 密钥的服务，或在自己电脑上运行的模型。
- **在 Mac 上完成语音识别。** 使用本地语音模型时，声音不会离开你的 Mac。
- **MCP 服务器。** 其他智能体也可以通过同样的安全检查查看屏幕、请求操作。

只要所选模型能理解，你可以用任何语言提出请求。不过，在它工作时插话用的“stop”“no,”等词，只支持韩语和英语。

| 模式 | 作用 | 你的指针 |
| --- | --- | --- |
| Dry-run | 只显示计划和位置，不会按任何按钮。 | 不动 |
| Background（推荐） | 只操作目标应用，你可以继续使用其他应用。 | 不动 |
| Drive | 使用真实的鼠标和键盘，需要在设置中允许。 | 会移动 |
| Guide | 只指出位置并说明。 | 不动 |

## 选择模型

- **ChatGPT 订阅：** 通过 OpenAI 官方的“Sign in with ChatGPT”连接。
- **Claude 订阅：** 原样运行你自己安装并登录的官方 Claude Code。需要 Pro、Max 或 Ultra，并且只能在 Background 模式下使用。
- **API 密钥和本地模型：** 支持 OpenAI、Anthropic、Gemini、OpenRouter、DeepSeek、Ollama、LM Studio 等。[原项目的模型指南（英文）](README-Freefall.md#use-any-model)

Starfall 不提供 Claude 登录，也不会读取你的登录信息。Anthropic 不允许其他应用提供 Claude 登录，也不允许代表用户用订阅发送请求。像本应用这样在后台运行是否属于这种情况，文档中没有明确说明。请自行查看条款，并且只使用自己的账户。[官方说明](https://code.claude.com/docs/en/legal-and-compliance)

## 隐私与安全

- 屏幕画面、你说的话转成的文字，以及任务需要的应用信息，可能会发送给你选择的模型服务。请先关闭包含敏感内容的窗口。
- 不会读取或发送密码框中的内容。
- **使用 ChatGPT 或 Claude 订阅的请求不会征求确认。** 发送和删除也会直接执行，所以请把要求说清楚。它不会付款、签名或输入密码，而是提示你自己完成。
- **使用 API 密钥或本地模型时，** 在发送、删除、付款和输入登录信息之前会先询问。
- **随时可以停止。** 在 1 秒内按两次 Esc，或点按小组件。

在某些应用中可能无法点击。安全问题请看 [SECURITY.md](SECURITY.md)。

## 致谢与许可

Starfall 是基于 [Freefall 0.3.1](https://github.com/walidboulanouar/freefall/tree/v0.3.1) 的独立项目，不是 Freefall 的官方版本。它保留了原项目的版权声明和 [MIT 许可证](LICENSE)。

这是一个与 OpenAI、Anthropic、Google 无关的个人项目，未获得这些公司的认可或赞助。ChatGPT、Claude、Gemini 等名称是各公司的商标，仅用于说明应用连接的服务。
