<div align="center">

<img src="design/icons/appicon-page-outline.svg" width="128" alt="PullRead logo"/>

# PullRead 拉读

**克隆一次，常读常新。**

*Clone once. Read, pull, repeat.*

移动端离线笔记仓库阅读器 · Android / iPadOS

[![Platform](https://img.shields.io/badge/platform-Android%20%7C%20iPadOS-4c8f56)](#-平台支持)
[![Flutter](https://img.shields.io/badge/Flutter-3.47%2B-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Release](https://img.shields.io/github/v/release/interset-wq/pullread?include_prereleases&sort=semver&label=release&color=f5b301)](https://github.com/interset-wq/pullread/releases)
[![License](https://img.shields.io/badge/license-AGPL--3.0-blue)](LICENSE)

</div>

---

PullRead 把任意公开 Git 笔记仓库克隆到设备，离线阅读 Markdown、Jupyter Notebook
和代码。没有后端、没有账号、没有构建步骤；仓库是唯一数据源，`pull` 一下，内容继续
生长，阅读体验不变。

正文默认由**随包内置的 WebView 前端**渲染（markdown-it + DOMPurify + KaTeX +
highlight.js，无 CDN）：任意 HTML、复杂表格、公式与代码都按浏览器效果呈现。电子书
以 Docsify 风格的 Pages 多页站点在同一 WebView 中懒加载阅读，Flutter 书库负责选书、
切书根与章节目录。原生 Flutter 渲染器保留为回退，负责分屏与 `.ipynb`。

## 🔁 核心工作流

```text
clone ──▶ read ──▶ pull ──▶ read ──▶ pull ──▶ …
```

- **clone**：把一个完整仓库放到本机，目录结构原样保留。
- **read**：离线阅读，渲染、搜索、书签、进度、图片导出都在本地完成。
- **pull**：只拉取增量提交，新文件/更新文件在列表中打标。
- **repeat**：仓库继续更新，阅读进度与收藏继续有效。

这是 PullRead 和「把文章复制到阅读器」的区别：你维护的仍然是 Git 仓库，PullRead
只是给它一个舒服的阅读界面。

| | 传统在线阅读 | PullRead |
| --- | --- | --- |
| 内容组织 | 复制、导出、再排版 | 仓库原目录结构，不扁平化 |
| 更新方式 | 手动搬运 | `pull` 增量更新，更新有标记 |
| 网络依赖 | 每次打开都要联网 | 克隆后离线可读 |
| 数据归属 | 平台账号 | 仓库与 `.meta` 都在本机 |
| 阅读体验 | 通用网页排版 | 浏览器级 HTML + 原生结构导航 |

## 💻 平台支持

| 平台 | 状态 | 获取方式 |
| --- | --- | --- |
| **Android** | 主要发布平台，arm64 APK | [GitHub Releases](https://github.com/interset-wq/pullread/releases) |
| **iPadOS / iOS** | 同一代码库，源码构建；真机验收进行中 | 在 macOS + Xcode 上 `flutter build ios`（暂无签名安装包） |

> 每个设备的克隆副本、阅读进度和收藏都保存在本机（`<应用文档目录>/repos` 与
> `.meta/`），**不提供跨设备同步**。同一仓库可以在多台设备分别 clone。

## ✨ 功能特性

### 📄 正文渲染（双引擎）

- **网页渲染（默认）**：离线 WebView 前端渲染 Markdown / GFM / 原始 HTML，浏览器
  怎么排就怎么显示；GFM 告警框、任务列表、脚注、折叠块、嵌套表格、`<picture>`、
  `<video>`、内联 SVG 都不需要一条条特判
- **电子书 Pages 模式**：书根 `README.md`（回退 `readme.md` / `index.md`）作为
  `#/` 首页；整本书在 WebView 内按章懒加载，侧栏书目录、全书搜索、上一章/下一章与
  章间链接都在站内完成；每章进度与书级「上次读到」写入 `.meta`
- **原生回退**：设置「阅读与显示 → 正文渲染 → 原生」即可切回；分屏与 `.ipynb`
  仍走原生
- **公式**：KaTeX 行内 `$...$` 与块级 `$$...$$`，表格单元格里的 `|` 不切断公式，
  金额（`$100`）不误判
- **代码高亮**：highlight.js，190+ 语言（含 Dart、Dockerfile、Nginx、PowerShell、
  Groovy、CMake、protobuf、Elixir、Scala、Haskell、Julia 等常见 CDN 版本缺失的语言），
  代码块左上角显示语言、一键复制
- **Mermaid**：随包内置 `mermaid@10.9.8`，遇到围栏按需懒加载并渲染（深/浅色主题
  自动切换、切换主题重绘）；加载或语法失败时保留源码并给出提示，不依赖 CDN；
  代码块与图表右上角均可一键复制源码（Web 引擎经 Flutter 剪贴板桥）
- **Obsidian 兼容（可选）**：设置「阅读与显示 → 阅读行为」开启后，`[[笔记]]` /
  `[[笔记|别名]]` / `[[笔记#标题]]` 双链、`![[图片]]` 嵌入与行内 `#标签` 在两套
  引擎和 Pages 模式中渲染，行内标签可点击进标签页；代码块与原文源码保持原样
- **Jupyter Notebook**：`.ipynb` 转 Markdown 渲染，清理 stdout/stderr 的 ANSI 转义，
  不支持的富输出/输出类型显示占位；图片存于本地 side store

### 📡 克隆、分支与同步

- 只依赖仓库完整 URL：GitHub / Gitee / GitCode / GitLab 与自建 Gitea 等公开仓库都能
  加；平台枚举只用于来源展示和短地址拼接，不调用任何平台 REST API
- 整仓克隆；启动时可选择后台自动拉取（默认关闭），仓库页支持下拉刷新与按钮同步
- **克隆时选择分支**：添加仓库对话框可留空跟随远端默认分支，或联网列出远端分支
  后指定；克隆先检出远端 HEAD 再切换到所选分支，切换失败保留默认分支并提示
- **仓库能力提示**：仓库页顶部提示未初始化的子模块（`.gitmodules` 路径为空或缺失）
  与 Git LFS 使用情况（`.gitattributes`）；打开 LFS 指针文件时显示提示而不是把指针
  当正文，代码查看器在指针原文上方显示横幅（离线不自动拉取子模块或 LFS 内容）
- **后台克隆与系统通知**：克隆不阻塞应用，确认后弹窗关闭，可继续浏览或切到其他
  应用；Android 通过前台服务在状态栏常驻进度通知（通知栏进度条 + 取消按钮），
  完成/失败后改为可点击返回应用的普通通知；应用内首页/仓库页顶部同步显示进度
  横幅；无通知通道平台（iOS）退化为应用内横幅
- 克隆有对象数/体积进度且可取消；取消或超时会清理半成品目录
- **切换分支**：仓库页「更多 → 切换分支」列出本地 `origin/*` 引用，离线可用；只读
  检出，不做 commit/push；阅读进度和收藏按路径保留
- **同步可感知**：仓库卡显示上次同步时间；拉取后新增/更新的文件打角标；「更新收件箱」
  把未读更新聚到一页
- 远端改写历史导致无法 fast-forward 时提示重新克隆，不覆盖本地进度与收藏

### 🗂 目录浏览与检索

- 按原目录结构浏览（目录树不扁平化），文件列表可按名称/修改时间排序，显示阅读状态
- 非 Markdown 文件用语法高亮只读查看：行号同步滚动、大纲跳转、文内查找、自动换行
- **仓库内搜索**：文件名 / 正文双模式；正文按文件分组，显示命中次数与高亮摘要，
  命中文件超过 60 个时分页「加载更多」
- **跨仓库搜索**：一次检索所有仓库与本地来源，支持搜索历史、来源多选、仅标题模式
  与按来源分页加载更多
- **标签**：聚合 front-matter `tags`（支持 YAML 块状列表），开启 Obsidian 兼容时
  也聚合正文行内 `#标签`；多标签 AND 跨仓库筛选，可开启目录名隐式标签
- **Front matter 元信息**：正文顶部展示 `cover` 封面、`author` / `date` 署名日期、
  `description` 摘要与标签，两套渲染引擎与电子书 Pages 模式一致
- **断链检查**：列出失效的相对链接/图片，支持 reference-style 引用与 Markdown
  页内锚点校验（标题 slug、重复标题、显式 HTML id/name），可复制清单

### 🧭 阅读体验

- 文章目录（TOC）浮动按钮/弹层，支持关键词筛选与层级编号
- 阅读进度按文件保存并自动恢复；网页与原生引擎共享同一份进度
- 同目录上一篇/下一篇：两套引擎共用同一排序，底部常驻翻页条
- 文内查找：命中计数 + 上一处/下一处；从搜索结果进入直接定位第一处命中
- 段落书签：阅读页菜单添加，首页与书签页可跨仓库直达
- 原文源码、复制全文（Markdown / 纯文本）、分享卡片（系统分享面板）
- 收藏 / 继续阅读：首页聚合展示；最近阅读在设置页查看
- 图片操作：长按保存到相册、分享、复制地址；网络图复用磁盘缓存
- 屏幕常亮：设置内开关，阅读页内生效，离开自动释放

### 📁 本地文件夹

- 不经过 git 也能读：Android 使用 SAF 授权任意文件夹（一次授权持久生效）
- 授权后**增量镜像**到应用私有目录，复用与仓库相同的浏览、渲染、搜索、进度和导出管线
- 支持 md / ipynb / 代码 / 图片；`.txt` 自动识别 UTF-8（含 BOM）、UTF-16 LE/BE
  与 GBK 编码，编辑保存时保留原编码
- 本地 Markdown 可直接编辑：源码 + 预览切换、手动保存、未保存离开提醒；源码编辑
  支持 Markdown 语法高亮与查找替换（查找/下一处/上一处、区分大小写、替换当前/
  全部替换）；保存时同时写回镜像与原文件夹
- 镜像内可新建笔记（「更多 → 新建笔记」）与长按重命名 Markdown 笔记，镜像与原
  文件夹同步变更；源文件夹写入/改名失败会回滚或记账待写回
- 写回失败会记账并在下次同步时自动重试（「设置 → 存储与数据 → 未写回的修改」）

### 🎨 外观与设置

- 深色模式：跟随系统 + 手动切换；阅读纸色支持白纸 / sepia / 柔和暗 / OLED 纯黑
- 阅读排版可调：正文行距、页边距、字号五档，网页与原生引擎共用同一份设置；
  正文渲染引擎可选
- 代码字体可选（JetBrains Mono / Consolas），默认关闭连字
- Android 应用图标五选一（应用内切换）
- 两级设置页 + 设置搜索；滑杆松手才写盘；危险操作独立分组并二次确认
- 点击反馈：轻点按钮、列表项等控件触发短振与低频沉闷短提示音，不依赖系统触感/点击音效开关；默认开启，可在「外观与图标 → 交互」关闭

### 💾 数据与存储

- 远程图片磁盘缓存：命中即出图（离线可读），总量上限 200MB 按最久未用淘汰
- 存储占用页：分别统计仓库 / 本地镜像 / 图片缓存 / 元数据体积，图片缓存可一键清理
- 阅读进度、收藏、最近阅读、更新标记存放在仓库旁的 `.meta/`，pull 不会触碰

## 📸 截图预览

| | |
|---|---|
| ![首页](docs/screenshots/01_home.png) | ![目录树](docs/screenshots/02_tree.png) |
| *首页：继续阅读与仓库管理* | *目录树：按原结构浏览* |
| ![阅读页](docs/screenshots/03_reading.png) | ![折叠块](docs/screenshots/04_details.png) |
| *阅读页：表格与 TOC* | *折叠块：点击展开答案* |
| ![Mermaid 流程图](docs/screenshots/06_mermaid_flowchart.png) | ![Mermaid 时序图](docs/screenshots/07_mermaid_sequence.png) |
| *Mermaid 流程图（原生引擎）* | *Mermaid 时序图（原生引擎）* |

## 📥 下载与安装

### Android

前往 [Releases](https://github.com/interset-wq/pullread/releases) 下载
`app-arm64-v8a-release.apk`（arm64-v8a，约 32 MB）。
带 `-rc*` 后缀的版本是预发布版，表示尚未完成真机验收；稳定版没有后缀。

官方 APK 与本地构建使用不同签名；本地安装出现
`INSTALL_FAILED_UPDATE_INCOMPATIBLE` 时，先卸载旧包或使用临时
`applicationIdSuffix`，不要提交签名改动。

### iPadOS / iOS

需要 macOS 与 Xcode：

```bash
flutter pub get
flutter build ios --release
```

也可以在 GitHub Actions 手动运行 **iOS build** 工作流，下载未签名 IPA
`PullRead-unsigned.ipa`，再用 Sideloadly、AltStore 或 Xcode 以个人 Apple ID /
开发者证书重签（免费 Apple ID 有效期 7 天）。最低系统 iOS 15.0，Bundle id 为
`com.intersetwq.pullread`。

## 🚀 从源码运行

```bash
git clone https://github.com/interset-wq/pullread.git
cd pullread
flutter pub get

flutter run                  # 连接设备/模拟器后运行
flutter analyze --fatal-infos
flutter test

# Android release APK（仅 arm64；一次只构建一个 ABI）
flutter build apk --split-per-abi --target-platform android-arm64
```

- Android 真机/模拟器：`flutter devices` 查看设备 id，必要时 `flutter run -d <id>`。
- x86_64 模拟器装不了 arm64 release APK，请使用 debug 构建。
- **不要同时跑多个 Gradle/Flutter 构建，也不要构建 fat APK**，会耗尽内存。
- 测试只触碰临时目录或 mock 的 `PathProvider`，不会读写真实用户数据目录。

## 🧱 技术架构

- **框架**：Flutter / Dart 3（Flutter 3.47+）；Android 与 iOS/iPadOS 共享同一套 UI
  与业务代码。
- **git 层**：libgit2 FFI（`git2dart`），只使用 clone / fetch / pull / checkout 等
  只读能力；Git 操作在后台 isolate 执行，原生错误跨 isolate 前转成普通异常。
- **正文渲染**：离线 WebView 前端，资源全部随包内置；笔记与仓库图片通过带随机
  token 的回环 HTTP 服务提供，仓库内容先用 DOMPurify 清洗。原生渲染器
  （`markdown_widget` + `flutter_math_fork` + `mermaid_flutter`）作为回退。
- **本地能力**：`saf`（Android SAF）、`path_provider`、`shared_preferences`、
  `gal` / `share_plus`（图片保存与分享）、`webview_flutter`。
- **存储**：偏好设置走 `shared_preferences`；阅读进度、收藏、最近阅读和更新标记
  以 JSON 存于仓库旁 `.meta/`，无数据库、无后端。

```text
lib/
├── main.dart               # 入口（libgit2 / CA 初始化顺序见 AGENTS.md）
└── src/
    ├── git/                # clone / pull / 分支切换、仓库元数据（.meta/）
    ├── platforms/          # 平台识别与仓库来源展示
    ├── notes/              # 扫描、TOC、GFM、ipynb、数学、标签、断链
    ├── local/              # SAF / 安全书签授权、增量镜像、写回待办
    ├── search/             # 仓库内与跨仓库正文检索
    ├── books/              # 书单大纲解析与用户书单
    ├── ui/
    │   ├── reader/         # WebReaderPage（默认 + Pages 模式）、ReaderPane（回退）、
    │   │                   # BookReaderPage 书库、回环服务、分享卡片、常亮计数、分屏
    │   ├── books/          # 电子书 tab 与书单编辑器
    │   └── …               # 首页、仓库页、编辑器、代码查看、设置
    ├── theme/              # 主题与 AppPrefs
    └── utils/              # 排序、文本编码、目录体积等
assets/reader/              # 离线 Web 前端（index.html / reader.js / vendor/）
```

## 🧭 设计约束

- **本地优先**：没有账号系统、没有服务端，仓库和元数据都在设备上。
- **仓库只读**：clone / pull / 切换分支可以，commit / push / 改写历史永远不做。
- **渲染优先**：复杂 HTML 以浏览器为准；原生回退只在网页引擎未覆盖处使用。
- **内容不执行**：仓库 HTML 经 DOMPurify 清洗，脚本、iframe、事件属性被剥离；
  前端资源同源加载且有 CSP；Notebook 图片不写回 Markdown 源码。
- **每台设备独立**：不做跨设备同步；换设备是重新 clone，而不是「续读接力」。

## 🗺 路线图

**2.0.0 收尾**（详见 [`PLAN.md`](PLAN.md)）：

- [x] Web 阅读页补齐上一篇/下一篇与从头读（2026-12-15）
- [x] 电子书改为 WebView Pages 多页站点，原生电子书路径已删除（2026-12-16）
- [x] 网页引擎打包 mermaid.js 并按需渲染（2026-12-17）
- [ ] iOS / iPadOS 真机验收
- [ ] bump `2.0.0` 并发布

明确不做：私有仓库鉴权、协作、双链/图谱、TTS、PDF、阅读统计、静态站点生成、
平台 REST API 依赖、桌面端。

## 📚 文档与协作

| 文档 | 内容 |
| --- | --- |
| [`AGENTS.md`](AGENTS.md) | 工程契约、红线规则、开发与发布流程 |
| [`PLAN.md`](PLAN.md) | 当前状态、2.0.0 收尾清单与真机验收 |
| [`docs/rendering.md`](docs/rendering.md) | Web 引擎、安全边界、桥接协议、原生回退、已知缺口 |
| [`docs/reading.md`](docs/reading.md) | 阅读流程、电子书、分屏、书签、搜索、标签、存储、设置 |
| [`docs/git-sync.md`](docs/git-sync.md) | Git 层、路径安全、分支切换、同步标记 |
| [`docs/local-folders.md`](docs/local-folders.md) | SAF / 安全书签、增量镜像与写回 |
| [`docs/platform.md`](docs/platform.md) | 平台适配、启动链、图标与 Android 构建 |
| [`docs/style.md`](docs/style.md) | UI token、布局断点与新页面检查清单 |
| [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) | 第三方依赖与原生组件许可证清单 |

参与开发前请先读 `AGENTS.md` 和 `PLAN.md`。

## 📦 发布流程

1. 更新 `pubspec.yaml` 的 `version`（例如 `2.0.0+2040`）。
2. 提交后打同名 tag（`v2.0.0`）并推送。
3. GitHub Actions 校验 tag 与 pubspec 版本一致，构建 arm64 APK 并创建 Release。
4. 带 SemVer 预发布后缀的 tag（`v2.0.0-rc1`）会标记为 prerelease。

官方 Release 只包含 Android APK；iOS/iPadOS 由源码构建，不提供手动上传的二进制。

## 📄 许可证

PullRead 本体以 [AGPL-3.0](LICENSE) 发布，Copyright © 2026 interset-wq。

- **pub 依赖**：以 BSD-3-Clause、MIT、Apache-2.0 为主；完整清单见
  [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。
- **前端库**：markdown-it（MIT）、DOMPurify（Apache-2.0）、
  highlight.js（BSD-3-Clause）、KaTeX（MIT），随包内置于 `assets/reader/vendor/`。
- **libgit2**：通过 `git2dart_binaries` 打包，GPL-2.0 + linking exception；全文见
  [`LICENSES/libgit2-COPYING.txt`](LICENSES/libgit2-COPYING.txt)。
- **JetBrains Mono**：SIL OFL-1.1，全文见
  [`LICENSES/JetBrainsMono-OFL.txt`](LICENSES/JetBrainsMono-OFL.txt)。

应用内「设置 → 关于 PullRead → 开源许可证」可查看所有包与手动注册的许可证原文。
