<div align="center">

<img src="design/icons/splash_animated.svg" width="128" alt="PullRead logo"/>

# PullRead 拉读

**克隆一次，常读常新。**

*Clone once. Read, pull, repeat.*

移动端离线 Git 知识仓库阅读器 · Android / iPadOS

![Platform](https://img.shields.io/badge/platform-Android%20%7C%20iPadOS-4c8f56)
[![Flutter](https://img.shields.io/badge/Flutter-3.47%2B-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Release](https://img.shields.io/github/v/release/interset-wq/pullread?sort=semver&label=release&color=f5b301)](https://github.com/interset-wq/pullread/releases)
[![License](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[English](README.md) · 简体中文

</div>

---

PullRead 是一款面向 Git 知识仓库的移动端离线阅读器。把仓库克隆到设备后，
无需联网即可阅读 Markdown、Jupyter Notebook、文档、图表和源码。仓库仍是唯一
数据源：执行 `pull`，内容持续更新，阅读进度、书签和批注保持有效。

它服务两类互补的使用场景：长期维护的笔记与学习仓库，以及编程 Agent 在两次访问
之间持续提交代码、文档和实验产出的仓库。PullRead 首先是阅读器，而不是 Git 客户端
或 IDE：仓库内容保持只读，构建、Git 写操作、Issue/PR 管理和账号工作流都不在
范围内。

正文由**随包内置的 WebView 前端**渲染（已发布的 `markdown-reader-kit` 运行时，
内嵌 markdown-it、DOMPurify、KaTeX、highlight.js 与 Mermaid，无 CDN），任意 HTML、复杂表格、公式、图表和代码都按
浏览器效果呈现。Jupyter Notebook 转换为 Markdown 后在同一个 WebView 中渲染，
内嵌图片由带令牌的侧存储路由提供。这条 WebView 渲染管线是唯一的 Markdown
渲染器，不再保留 Flutter 原生渲染回退。

界面默认跟随系统语言，可在「设置 → 语言」切换为英文或简体中文。

## ✨ 功能亮点

- **离线书库**：完整克隆仓库并保留原目录结构；`pull` 增量更新，带变更标记和更新
  收件箱，支持搜索、按变更类型筛选、单条标记已读与审阅进度显示；如果不使用书架，
  可在外观设置中隐藏底部导航的书架标签页。
- **浏览器级渲染**：Markdown、GFM、原始 HTML、Jupyter Notebook、KaTeX 公式、
  代码高亮与 Mermaid 图表，以及 Docsify 风格的电子书 Pages 模式。Jupyter Notebook 的
  安全富 HTML 输出会清洗为 Markdown 表格、文本与格式，脚本与交互组件会被丢弃。
  独立 `.html`/`.svg` 文件支持安全的源码/预览切换，JavaScript 默认禁用，可按文件显式授权。
- **贴合仓库结构的导航**：原目录树、文章目录、标签管理（重命名/合并/删除并保存在
  本地覆盖规则）、front matter、支持短语、AND/OR、字段过滤、正则语法与保存搜索的
  仓库内与跨仓库搜索，支持大纲、查找/跳转行、编码与换行符状态的只读代码查看器，
  离线提交历史与单文件统一 diff，以及本地 `origin` 远端地址查看与修改。
- **文档与媒体**：PDF、DOCX、XLSX/XLS/ODS 与 PPTX（文本预览）可在内置离线查看器
  中打开（使用本地打包的 pdf.js、docx-preview、SheetJS 与 JSZip 渲染），并保留
  系统应用打开按钮；音视频、压缩包等二进制文件仍保持可见，可用系统查看器打开时
  优先调用，否则回退到分页十六进制预览，全程只读。
- **阅读工具**：滚动自动隐藏阅读栏（向上滚动、点按正文或系统返回恢复显示；
  可在设置中关闭以保持顶栏常驻）、书签、命名合集、可搜索的高亮与批注、阅读队列、
  阅读进度（页脚上一篇/下一篇可选按 `##` 章节在文章内跳转）、收藏、排版控制、
  支持后台播放与位置记忆的朗读、原文查看、复制/导出、
  通过系统分享面板分享原始笔记/代码文件，以及电子书 EPUB 与笔记/电子书 PDF 导出。
- **可选 AI 阅读助手（Lumi）**：默认关闭，使用自己的 API 密钥连接任意 OpenAI
  兼容接口。启用 AI 后会新增 **Lumi** 标签页，支持保存在本地的持久会话，可解答
  App 与设置问题、排查故障并起草 GitHub issue，以及在授权后执行本地操作（写入
  `.meta` 批注/书签、读写授权本地文件夹中的 Markdown 笔记、读取脱敏诊断日志）；
  所有权限开关默认关闭。可在阅读器中解释选中文本或总结当前笔记/章节，并在内存会话
  面板中继续追问；在代码查看器中可解释整个文件或选中代码行；还可根据主题和显式选择
  的来源笔记生成整本电子书（章节作为虚拟内容保存在 `.meta` 中，不修改仓库文件）。
  支持流式回答、停止、重试、复制，并可保存为批注；仅发送当次请求所需上下文，默认
  要求 HTTPS，只有显式确认后才会连接 localhost/局域网的明文 HTTP 服务。
- **系统集成**：Android 主屏幕小部件显示最近阅读的笔记或电子书进度并一键续读；
  Android/iOS 桌面图标长按菜单提供继续阅读、书架（显示该标签页时）、搜索与更新
  收件箱快捷入口。
- **单文件阅读**：从系统分享面板或「文件」App 打开单个 Markdown、纯文本、
  Jupyter Notebook 或独立 HTML 文件，无需克隆仓库；PullRead 会把文件保存在专门的
  「其他应用打开的文件」本地文件夹中，方便下次继续阅读，并保留进度与书签。
- **灵活的内容来源**：公开仓库、HTTPS Token 或 SSH 密钥私有仓库（在设置中
  粘贴/导入或生成一次 OpenSSH ed25519 密钥，主流平台内置 SSH 地址，随时复制
  公钥，固定服务器主机密钥）、克隆时选择分支与离线切换分支，以及通过 SAF
  读取 Android 本地文件夹。
- **离线数据安全**：远程图片缓存、`.meta/` 备份恢复，阅读所需资源全部随包内置。

## 🚀 快速开始

从 [GitHub Releases](https://github.com/interset-wq/pullread/releases) 下载构建，
或从源码运行：

```bash
git clone https://github.com/interset-wq/pullread.git
cd pullread
flutter pub get
flutter run
```

本地检查与平台构建规则见 [`CONTRIBUTING.md`](CONTRIBUTING.md)，常用命令：

```bash
flutter analyze --fatal-infos
flutter test
flutter build apk --release --target-platform android-arm64
```

## 📚 文档

详细文档以英文维护：

| 文档 | 内容 |
| --- | --- |
| [功能特性](docs/features.md) | 完整功能参考与阅读流程 |
| [技术架构](docs/architecture.md) | 渲染管线、源码结构、存储与第三方组件 |
| [备份流程](docs/backup.md) | 把阅读元数据和设置迁移到其他设备 |
| [开发计划](PLAN.md) | 路线图、阶段目标与发布节奏 |
| [工程约定](AGENTS.md) | 贡献者与编程 Agent 的开发规则 |
| [更新日志](CHANGELOG.md) | 面向用户的版本说明 |
| [参与贡献](CONTRIBUTING.md) | 开发环境、本地检查、编码指南与 PR 流程 |
| [安全策略](SECURITY.md) | 私下报告安全问题 |
| [第三方声明](THIRD_PARTY_NOTICES.md) | 依赖、字体与内置资源许可证 |

## 🤝 参与贡献

欢迎提交贡献、问题反馈和功能建议。请先阅读
[`CONTRIBUTING.md`](CONTRIBUTING.md)，遵守
[`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md)，并按照
[`SECURITY.md`](SECURITY.md) 私下报告安全问题。

## 📄 许可证

PullRead 以 [MIT License](LICENSE) 发布。第三方组件、内置前端库、libgit2
（GPL-2.0 + linking exception）与内置 JetBrains Mono 字体（SIL OFL-1.1）
的许可信息见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。
