<div align="center">

<img src="design/icons/splash_animated.svg" width="112" alt="PullRead logo"/>

# PullRead 拉读

**克隆一次，常读常新。**

*Clone once. Read, pull, repeat.*

移动端离线 Git 知识仓库阅读器 · Android / iPadOS

![Platform](https://img.shields.io/badge/platform-Android%20%7C%20iPadOS-4c8f56)
[![Flutter](https://img.shields.io/badge/Flutter-3.47%2B-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Release](https://img.shields.io/github/v/release/interset-wq/pullread?sort=semver&label=release&color=f5b301)](https://github.com/interset-wq/pullread/releases)
[![Website](https://img.shields.io/badge/website-pullread-1F6F54)](https://interset-wq.github.io/pullread/)
[![License](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[English](README.md) · 简体中文 · [官网](https://interset-wq.github.io/pullread/)

</div>

---

PullRead 把 Git 仓库变成手机或平板上的安静离线书库。克隆一次文档或笔记仓库，就能在
没有网络时阅读 Markdown、Notebook 和附件；需要更新时再 `pull` 拉取新提交。仓库文件始终
保持只读，阅读进度、书签和批注保存在本地 `.meta/` 中。

<p align="center">
  <img src="website/screenshots/home.png" width="31%" alt="PullRead 首页：已克隆的著名仓库"/>
  <img src="website/screenshots/reader.png" width="31%" alt="PullRead 离线阅读 Markdown 书籍"/>
  <img src="website/screenshots/bookshelf.png" width="31%" alt="PullRead 书架：自动识别的电子书"/>
</p>

支持 `sindresorhus/awesome`、`rust-lang/book`、`docsifyjs/docsify`、
`jwasham/coding-interview-university` 这样的真实仓库，也支持你自己的公开或私有仓库。

## 为什么选择 PullRead

GitHub 很适合处理 issue、pull request 和代码审查，但不适合在手机上阅读长篇仓库文档。
PullRead 专注把“阅读”这部分做好：

- **保留原始结构** — 按仓库原始目录树、文件和书籍浏览，不被拍平，也不重新托管。
- **离线优先** — 克隆一次后，在飞机、地铁或弱网环境都能读。内置 WebView
  渲染资源全部打包在应用内，不请求 CDN。
- **更新不丢进度** — `pull` 只拉取增量提交；阅读进度、书签和笔记按文件路径保留。
- **仓库只读** — PullRead 不会修改或推送仓库文件；个人数据保存在每个来源旁的
  `.meta/` 中。
- **无账号、无云端锁定** — 直接使用任意 Git 托管平台；随时导出备份迁移到新设备。

## 功能特性

### 阅读

- **浏览器级离线渲染**：Markdown/GFM、原始 HTML、Jupyter Notebook、KaTeX 数学公式、
  代码高亮和 Mermaid 图表全部内置离线渲染，无 CDN，也不回退到原生 Markdown。
- **完整阅读工具**：文章目录、章节翻页、书签、批注、标签、合集、阅读队列、支持 Android
  后台播放的朗读、排版控制，以及浅色/深色/暖纸模式。
- **不止 Markdown**：内置离线查看器支持 PDF 与 Office 预览、安全代码/文本视图，以及
  可切换源码/预览的独立 HTML/SVG。
- **书架与 Pages 模式**：docsify、mdBook、GitBook、MkDocs、Docusaurus、VuePress
  仓库会自动成为书架电子书，支持封面、章节进度、书内搜索以及 PDF/EPUB 导出。

### 整理与同步

- **Git 优先的书库**：用 HTTPS Token 或 SSH 密钥克隆公开/私有仓库；选择分支；拉取
  更新；离线查看提交历史与 diff；本地修改远端地址；也可把克隆转换为托管本地文件夹。
- **全局搜索**：仓库内与跨仓库全文搜索、保存搜索、标签本地覆盖、最近阅读，以及带
  变更文件 diff 的更新收件箱。
- **本地与外部文件**：Android SAF 本地文件夹镜像，以及持久保存其他应用分享的
  Markdown、文本、Notebook 和 HTML 的“其他应用打开的文件”文件夹。
- **手机、平板与系统集成**：宽屏自动切换侧边导航栏与分栏；Android 桌面小组件和
  Android/iOS 应用快捷方式。

### 可选 AI，由你掌控

- **Lumi 助手**（启用 AI 后显示 Lumi 标签页）：本地持久会话、离线 App/设置问答、基于
  脱敏诊断日志排查问题并起草 issue。
- **用你的文档生成电子书索引**：让 Lumi 阅读仓库或本地文件夹中的文档，把校验通过的
  docsify 风格 `_sidebar.md` 保存为用户电子书，不修改仓库原有文件。
- **自带密钥**：支持 OpenAI 兼容端点，默认强制 HTTPS，也可显式允许 localhost/HTTP 用于
  本地服务；密钥保存在系统安全存储中。AI 默认关闭、请求显式发起，写入 `.meta`、
  读写本地文件夹笔记、读取脱敏诊断日志等权限默认全关。

## 快速开始

从 [GitHub Releases](https://github.com/interset-wq/pullread/releases) 下载最新版本：

- **Android**：`app-arm64-v8a-release.apk`（主包名 `com.intersetwq.pullread`），或
  `app-universal-release.apk`（独立包名 `com.intersetwq.pullread.universal`，供非
  arm64 设备使用）。
- **iPadOS / iOS**：可选的 macOS CI 任务成功时会附带未签名 IPA。

也可以从源码运行：

```bash
git clone https://github.com/interset-wq/pullread.git
cd pullread
flutter pub get
flutter run
```

常用检查：

```bash
flutter analyze --fatal-infos
flutter test
flutter build apk --release --target-platform android-arm64
```

## 文档

| 文档 | 内容 |
| --- | --- |
| [官网](https://interset-wq.github.io/pullread/) | 截图、下载与功能导览 |
| [功能特性](docs/features.md) | 完整功能参考 |
| [技术架构](docs/architecture.md) | 渲染、存储与源码结构 |
| [备份流程](docs/backup.md) | 迁移元数据/设置到新设备 |
| [开发计划](PLAN.md) | 当前基线、路线图与非目标 |
| [安全策略](SECURITY.md) | 漏洞报告与安全模型 |
| [参与贡献](CONTRIBUTING.md) | 环境与贡献流程 |
| [更新日志](CHANGELOG.md) | 版本说明 |
| [第三方声明](THIRD_PARTY_NOTICES.md) | 依赖与资源许可证 |

## 许可证

[MIT](LICENSE)。第三方声明见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。
