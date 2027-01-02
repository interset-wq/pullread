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

PullRead 把 Git 知识仓库克隆到设备上，变成可离线阅读的移动书库。仓库内容保持只读；
`pull` 拉取新提交时，阅读进度、书签和批注仍保留在本地 `.meta/` 中。

## 特性

- **Git 优先的书库**：克隆公开/私有仓库（HTTPS Token 或 SSH 密钥），选择/切换分支，
  拉取更新，查看提交历史与 diff，在本地修改 `origin` 远端地址，也可把仓库转换为
  托管本地文件夹。
- **浏览器级阅读器**：内置离线 WebView 渲染 Markdown/GFM、原始 HTML、Jupyter
  Notebook、KaTeX、代码高亮和 Mermaid。无 CDN，无原生 Markdown 回退。
- **为阅读而设计**：文件树、多标签仓库会话、文章目录、搜索（仓库内/跨仓库、保存搜索）、
  标签、书签、批注、合集、阅读队列、进度、朗读、排版控制，以及 EPUB/PDF/分享导出。
- **手机与平板**：平板宽度下底部导航切换为侧边导航栏，宽屏支持仓库列表与预览分栏、
  侧边目录面板和限宽阅读弹窗。
- **不止 Markdown**：用内置离线查看器打开 PDF/Office 文件，安全预览代码/文本，
  并以源码/预览方式打开独立 HTML/SVG。
- **本地与外部文件**：读取 Android SAF 本地文件夹，并把其他应用打开的文件保存在
  持久的“其他应用打开的文件”文件夹中，自动限制保留数量/体积并支持一键清理。
- **可选 AI（自带密钥）**：使用你自己的 OpenAI 兼容接口进行解释/总结，或让 Lumi
  阅读仓库目录与现有笔记生成 docsify 风格的电子书索引。启用 AI 后会新增 **Lumi**
  标签页，支持本地持久会话、App/设置问答、基于脱敏诊断日志排查问题并起草 issue，
  以及显式权限开关（默认全关）：写入 `.meta`、读写授权本地文件夹中的笔记、读取脱敏
  诊断日志。请求显式发起，密钥保存在系统安全存储中。
- **系统集成**：Android 小组件与 Android/iOS 应用快捷方式，支持继续阅读、书架、
  搜索和更新收件箱。

## 快速开始

从 [GitHub Releases](https://github.com/interset-wq/pullread/releases) 下载，
或从源码运行：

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
