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

PullRead 把任意 Git 知识仓库克隆到设备，离线阅读 Markdown、Jupyter Notebook、
文档、图表和源码。仓库是唯一数据源，`pull` 一下，内容继续增长，阅读体验不变。

它用同一套流程服务两种阅读习惯：长期维护的笔记与学习仓库，以及在用户离开工位
后由编程 Agent 持续写入代码、文档和实验产出的仓库。拉取最新提交、查看哪些文件
发生变化，在手机或平板上离线阅读代码与渲染后的文档，并对重点内容划线或批注。
PullRead 首先是阅读器：仓库内容保持只读，构建、Git 写操作、Issue/PR 管理与账号
工作流都不在范围内。

GitHub Mobile 等通用移动应用主要围绕多因素认证、Issue 和 PR 工作流设计，仓库
内容阅读只是附带功能，依赖网络且 Markdown 渲染能力有限。PullRead 专注把仓库
内容阅读做好：离线优先、浏览器级 Markdown 渲染与贴合仓库结构的导航。

界面默认跟随系统语言，可在「设置 → 语言」切换为英文或简体中文。

正文默认由**随包内置的 WebView 前端**渲染（markdown-it + DOMPurify + KaTeX +
highlight.js，无 CDN）：任意 HTML、复杂表格、公式与代码都按浏览器效果呈现。电子书
以 Docsify 风格的 Pages 多页站点在同一 WebView 中懒加载阅读，Flutter 书库负责选书、
切书根与章节目录。原有的 Flutter 原生渲染器仅用于尚在迁移的分屏与 `.ipynb`，计划在 3.0 前移除，
不再新增功能。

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

## ✨ 功能特性

### 📄 正文渲染（双引擎）

- **网页渲染（默认）**：离线 WebView 前端渲染 Markdown / GFM / 原始 HTML，浏览器
  怎么排就怎么显示；GFM 告警框、任务列表、脚注、折叠块、嵌套表格、`<picture>`、
  `<video>`、内联 SVG 都不需要一条条特判
- **电子书 Pages 模式**：书根 `README.md`（回退 `readme.md` / `index.md`）作为
  `#/` 首页；整本书在 WebView 内按章懒加载，常驻书页头显示书名、章节位置与总进度，
  侧栏书目录高亮并自动滚动到当前章，全书搜索支持跳转到命中位置，提供上一章/下一章
  翻页、按书过滤的书签/批注以及共享的阅读外观设置。章间链接与 Android 返回键留在
  书内，自动预加载下一章，还可整本缓存封面/远程图片离线阅读；每章滚动位置与书级
  「上次读到」进度写入 `.meta`，拉取更新或章节缺失时不会丢失位置
- **旧版原生渲染器（计划移除）**：旧版 Flutter 组件渲染器仍可在设置「阅读与显示
  → 正文渲染 → 原生」切换，仅用于分屏与 `.ipynb` 等尚在迁移的场景；计划在 3.0
  前移除，不再新增功能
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

- 只依赖仓库完整 URL：GitHub / Gitee / GitCode / GitLab 与自建 Gitea 等仓库都能
  加；平台枚举只用于来源展示和短地址拼接，不调用任何平台 REST API
- **私有仓库**：在「添加仓库」中开启「私有仓库」并填写仅授予只读权限的个人访问令牌
  （GitHub / GitLab 可使用默认用户名，自建服务填写实际用户名）。凭据保存在系统安全
  存储（Keychain / Keystore），不会写入 URL、`.git/config`、`.meta` 或备份；克隆、
  列出分支、拉取与检查更新都会自动认证。已保存凭据可在「设置 → 仓库与同步」查看
  域名与用户名（不回显 Token）并删除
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
- 阅读进度按文件保存并自动恢复；Web 引擎与旧版原生渲染器共享同一份进度
- 同目录上一篇/下一篇：两套引擎共用同一排序，底部常驻翻页条
- 文内查找：命中计数 + 上一处/下一处；从搜索结果进入直接定位第一处命中
- 段落书签：阅读页菜单添加，首页与书签页可跨仓库直达
- 原文源码、复制全文（Markdown / 纯文本）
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

### 💾 数据与存储

- 远程图片磁盘缓存：命中即出图（离线可读），总量上限 200MB 按最久未用淘汰
- 存储占用页：分别统计仓库 / 本地镜像 / 图片缓存 / 元数据体积，图片缓存可一键清理
- 阅读进度、收藏、最近阅读、更新标记存放在仓库旁的 `.meta/`，pull 不会触碰

## 🚀 从源码运行

```bash
git clone https://github.com/interset-wq/pullread.git
cd pullread
flutter pub get

flutter run                  # 连接设备/模拟器后运行
flutter analyze --fatal-infos
flutter test

flutter build apk --split-per-abi --target-platform android-arm64
```

## 🧱 技术架构

- **框架**：Flutter / Dart 3（Flutter 3.47+）；Android 与 iOS/iPadOS 共享同一套 UI
  与业务代码。
- **git 层**：libgit2 FFI（`git2dart`），只使用 clone / fetch / pull / checkout 等
  只读能力；Git 操作在后台 isolate 执行，原生错误跨 isolate 前转成普通异常。
- **正文渲染**：离线 WebView 前端，资源全部随包内置；笔记与仓库图片通过带随机
  token 的回环 HTTP 服务提供，仓库内容先用 DOMPurify 清洗。旧版原生渲染器
  （`markdown_widget` + `flutter_math_fork` + `mermaid_flutter`）计划在 3.0 前移除。
- **本地能力**：`saf`（Android SAF）、`path_provider`、`shared_preferences`、
  `flutter_secure_storage`（私有仓库 Token 的 Keychain / Keystore 安全存储）、
  `gal` / `share_plus`（图片保存与分享）、`webview_flutter`。
- **存储**：偏好设置走 `shared_preferences`；阅读进度、收藏、最近阅读和更新标记
  以 JSON 存于仓库旁 `.meta/`。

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
    │   ├── reader/         # WebReaderPage（默认 + Pages 模式）、ReaderPane（旧版，待移除）、
    │   │                   # BookReaderPage 书库、回环服务、常亮计数、分屏
    │   ├── books/          # 电子书 tab 与书单编辑器
    │   └── …               # 首页、仓库页、编辑器、代码查看、设置
    ├── theme/              # 主题与 AppPrefs
    └── utils/              # 排序、文本编码、目录体积等
assets/reader/              # 离线 Web 前端（index.html / reader.js / vendor/）
```

## 🤝 参与贡献

欢迎提交贡献、问题反馈和功能建议。在提交 Issue 或 Pull Request 前请先阅读
[`CONTRIBUTING.md`](CONTRIBUTING.md)，并遵守
[`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md)；安全问题请按
[`SECURITY.md`](SECURITY.md) 私下报告。

## 📄 许可证

[MIT](LICENSE)

- **pub 依赖**：以 BSD-3-Clause、MIT、Apache-2.0 为主；完整清单见
  [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。
- **前端库**：markdown-it（MIT）、DOMPurify（Apache-2.0）、
  highlight.js（BSD-3-Clause）、KaTeX（MIT），随包内置于 `assets/reader/vendor/`。
- **libgit2**：通过 `git2dart_binaries` 打包，GPL-2.0 + linking exception；全文见
  [`LICENSES/libgit2-COPYING.txt`](LICENSES/libgit2-COPYING.txt)。
- **JetBrains Mono**：SIL OFL-1.1，全文见
  [`LICENSES/JetBrainsMono-OFL.txt`](LICENSES/JetBrainsMono-OFL.txt)。

