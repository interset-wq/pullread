# PullRead 开发计划与协作边界

> 本文件只记录当前状态、进行中任务、队列与真机验收。产品范围与工程红线见
> `AGENTS.md`；渲染与阅读细节见 `docs/rendering.md` 与 `docs/reading.md`。
>
> 更新规则：任务开始/结束时改「进行中」；接手队列任务前先在本文件登记任务与涉及
> 文件，再动代码。

## 1. 协作约定

- `main` 由维护者直接推进；其他协作者从最新 `origin/main` 拉分支，命名
  `feat/<topic>` / `fix/<topic>`，保持单一主题、原子提交（英文 Conventional Commits）。
- 「进行中」表里列出的文件视为有主：需要同时修改时先登记，或等对方合并。
- 不要对 `home_page.dart` / `repo_page.dart` / `markdown_viewer.dart` 等历史文件整体
  `dart format`，只格式化改动片段。
- 改 Git 层（`lib/src/git/`）或 `AGENTS.md` 硬约束前先登记，并写明数据安全分析。
- 本机无法构建 iOS：手势、SAF 写回、图标切换、分享面板等只能靠 analyze + 测试，
  真机项集中在第 4 节。
- 构建规则：一次只构建一个目标平台 + 一个 ABI（`--target-platform android-arm64`），
  禁止并行构建。

## 2. 当前状态（2026-12-17）

- **正文渲染默认走 WebView 引擎**（`WebReaderPage` + `assets/reader/` 离线前端），
  设置「阅读与显示 → 正文渲染」可切回原生。原生引擎保留为兼容回退，负责分屏与
  `.ipynb`；Mermaid 两套引擎都能渲染（Web 引擎懒加载随包的 `mermaid@10.9.8`，
  加载/语法失败保留源码提示）。
- **电子书 Pages 模式**：`BookReaderPage` 保留为 Flutter 书库入口（选书/切书根/
  章节目录/继续阅读），点开章节后整本书作为 Docsify 风格多页站点在 WebView 中打开
  （`BookPagesPage` + `BookSite`）；书根 `README.md`/`readme.md`/`index.md` 为 `#/`
  首页（不在书单时前置「首页」），`/api/site`、`/api/page`、`/api/search` 按章懒加载
  与全书检索，侧栏目录/搜索/上下章均在站内完成。原生电子书分支已删除。
- 设备上安装的是 `2.0.0-rc7`（versionCode 2041）的 arm64 debug 构建；网页渲染已
  通过 `note.md`、`heavy.md`（1200 行表格、嵌套列表、未知标签、300 行 JS 代码块）
  实测：TOC、文内查找、原文源码、收藏、书签、分享卡片、原生回退均正常。
- 排版设置已对齐：字号、行距、页边距都通过打开 URL（`font` / `lh` / `margin`）与
  `setFontSize` / `setLineHeight` / `setPageMargin` 下发到 Web 页，两套引擎共用
  `AppPrefs` 的同一份值与范围。
- 正文导航已对齐：Web 页底部常驻上一篇/下一篇（共用 `siblingsInDirectory()`），
  菜单「导航」有从头读与所在目录；翻页走 `pushReplacement`，返回仍直接回目录。
- 路线重置：桌面端已移除；原生优先的渲染层不再扩展。文档已按当前设计重写
  （删除 v1/v2 路线图、perf 基线、iOS 验收清单、UI 设计稿与操作日志）。
- 许可证：`THIRD_PARTY_NOTICES.md` + `LICENSES/` 覆盖 pub 包、libgit2
  （GPL-2.0 + linking exception）、JetBrains Mono（OFL-1.1）与 `assets/reader/vendor/`
  的前端库；升级依赖时必须同步清单。

## 3. 2.0.0 收尾清单

按价值排序；第 1、2、4 项与电子书 Pages 模式已完成，正文导航与 Mermaid 已与原生
对齐；队列中的搜索分页与 front matter 增强也已完成。

1. ~~行距 / 页边距下发到 Web 前端~~：已完成（URL `lh` / `margin` →
   `--reader-line-height` / `--reader-margin`，2026-12-15）。
2. ~~Web 阅读页补齐导航~~：已完成。底部常驻上一篇/下一篇（两套引擎共用
   `siblingsInDirectory()` 的排序），菜单「导航」提供从头读与所在目录；续读提示
   带「从头读」撤销入口（2026-12-15）。
3. **电子书 Pages 模式真机验收**：书库进入、书根 README 首页、侧栏目录/全书搜索、
   上下章、章内链接与进度落盘（当前无真机，待验收）。
4. ~~mermaid~~：已完成（2026-12-18 真机验证）。打包 `mermaid@10.9.8`（`assets/reader/vendor/
   mermaid.min.js`，3.2 MB min / 约 973 KB gzip，兼容旧系统 WebView），仅在文档含
   mermaid 围栏时按需加载；加载前补齐 `structuredClone`/`Object.hasOwn`/`replaceAll`，
   先 `parse` 再 `render`；SVG 经 DOMPurify 清洗（strict 配置 + foreignObject 集成点，
   保留标签文本），失败/未加载回退源码与提示条；主题切换重绘；许可证注册进
   `main.dart` 与 `THIRD_PARTY_NOTICES.md`。
5. **iOS / iPadOS 真机验收**：WebView 回环服务、本地文件夹安全书签、分享面板、
   平板分屏布局。
6. **版本**：`pubspec.yaml` 直接 bump `2.0.0`，打完 tag 再跑一次真机回归。
7. **音量键翻页**：部分设备音量键不进入 Flutter（系统音量面板接管），Web 页的
   `scrollByScreens` 已就绪，但因设备限制无法验收；在能测的设备上补验。

## 4. 真机验收清单

### Android（DIO-AN00 / Android 12）

- [x] 网页渲染：`note.md` 标题、进度恢复、TOC、查找、原文、收藏（2026-12-14 通过）。
- [x] 网页渲染：`heavy.md` 大表格/嵌套 HTML/长代码块不丢内容（2026-12-14 通过）。
- [x] 分享卡片生成与系统分享面板（2026-12-14 通过）。
- [x] 书签添加/列表/跳转（2026-12-14 通过）。
- [x] 原生回退：同位置打开，内容与进度一致（2026-12-14 通过）。
- [x] 长图导出已移除：原生菜单与代码选区工具条不再出现（2026-12-15 通过）。
- [ ] 设置 → 阅读与显示 → 正文渲染：切原生/网页后打开同一篇笔记，进度一致。
- [x] Web 阅读页行距/页边距跟随设置（2026-12-15 实现，待真机复验）。
- [x] Web 阅读页上一篇/下一篇、从头读、所在目录（2026-12-15 实现，待真机复验）。
- [ ] 电子书 Pages 模式：书库进入、README 首页、书目录/全书搜索、上下章、章内链接、
  每章/书级进度（2026-12-16 实现，无真机待验收）。
- [ ] Mermaid（Web 引擎）：围栏图表在浅/深色主题下渲染、非法语法回退源码、主题
  切换重绘（2026-12-17 实现，无头 Chrome 验证通过，无真机待验收）。
- [ ] 本地文件夹：SAF 授权写权限、编辑保存回原文件夹、失败进待写回列表。
- [ ] 图标切换（仅 release 包）：五个 alias 切换后桌面图标与启动背景正确。
- [ ] 音量键翻页（设备依赖，见第 3 节第 7 项）。

### iOS / iPadOS

安装/重签、网页渲染（回环服务 + 本地字体）、本地文件夹持久授权、分屏与安全区、
分享面板、音量键。CI 产物为未签名 IPA，需用 Apple ID 重签后安装。

## 5. 进行中（主责占用文件）

| 任务 | 状态 | 涉及文件 |
| --- | --- | --- |
| Web 渲染引擎（默认） | 收尾 | `lib/src/ui/reader/web_reader_page.dart`、`local_reader_server.dart`、`reader_controller.dart`、`reading_wakelock.dart`、`share_card.dart`、`lib/src/ui/markdown_viewer.dart`（引擎路由）、`lib/src/theme/app_prefs.dart`、`lib/src/ui/settings/reading_settings_page.dart`、`assets/reader/`、`test/web_reader_server_test.dart` |
| 电子书 Pages 模式 | 实现完成，待真机 | `lib/src/books/book_site.dart`、`lib/src/ui/reader/book_pages_page.dart`、`book_reader_page.dart`、`web_reader_page.dart`、`local_reader_server.dart`、`reader_pane.dart`、`assets/reader/`、`test/book_site_test.dart`、`test/book_reader_page_test.dart`、`test/web_reader_server_test.dart` |
| Mermaid（Web 引擎） | 完成（真机验证） | `assets/reader/reader.js`、`assets/reader/reader.css`、`assets/reader/vendor/mermaid.min.js`、`LICENSES/mermaid-MIT.txt`、`lib/main.dart`、`THIRD_PARTY_NOTICES.md`、`test/web_reader_server_test.dart` |
| 代码块/Mermaid 复制按钮（Web + 编辑器预览） | 完成（真机验证） | `assets/reader/reader.js`、`assets/reader/reader.css`、`lib/src/ui/reader/web_reader_page.dart`、`lib/src/ui/markdown_editor.dart`、`test/web_reader_server_test.dart`、`test/markdown_editor_test.dart`、`docs/rendering.md`、`README.md`、`PLAN.md` |
| Mermaid 旧 WebView 兼容 | 完成（真机验证） | `assets/reader/reader.js`、`assets/reader/vendor/mermaid.min.js`、`test/web_reader_server_test.dart`、`docs/rendering.md`、`README.md`、`THIRD_PARTY_NOTICES.md`、`PLAN.md` |
| 搜索分页 | 完成 | `lib/src/search/repo_search.dart`、`lib/src/ui/repo_page.dart`、`lib/src/ui/global_search_page.dart`、`test/repo_search_test.dart`、`test/repo_search_ui_test.dart`、`test/global_search_test.dart`、`docs/reading.md`、`README.md`、`PLAN.md` |
| Front matter 增强 | 完成 | `lib/src/notes/note_scanner.dart`、`lib/src/ui/reader/reader_controller.dart`、`reader_pane.dart`、`local_reader_server.dart`、`web_reader_page.dart`、`assets/reader/reader.js`、`assets/reader/reader.css`、`test/front_matter_test.dart`、`test/web_reader_server_test.dart`、`test/tag_index_test.dart`、`docs/rendering.md`、`docs/reading.md`、`README.md`、`PLAN.md` |
| Obsidian 兼容 | 完成 | `lib/src/notes/obsidian_syntax.dart`（新增）、`tag_index.dart`、`lib/src/theme/app_prefs.dart`、`lib/src/ui/settings/reading_settings_page.dart`、`settings_search.dart`、`lib/src/ui/reader/reader_controller.dart`、`reader_pane.dart`、`local_reader_server.dart`、`web_reader_page.dart`、`lib/src/ui/tag_page.dart`、`assets/reader/reader.js`、`assets/reader/reader.css`、`test/obsidian_syntax_test.dart`（新增）、`test/tag_index_test.dart`、`test/app_prefs_test.dart`、`test/web_reader_server_test.dart`、`docs/rendering.md`、`docs/reading.md`、`README.md`、`PLAN.md` |
| Notebook 输出 | 完成 | `lib/src/notes/ipynb.dart`、`test/ipynb_test.dart`、`docs/rendering.md`、`README.md`、`PLAN.md` |
| 断链检查增强 | 完成 | `lib/src/notes/link_check.dart`、`lib/src/ui/repo_page.dart`、`test/link_check_test.dart`、`docs/reading.md`、`README.md`、`PLAN.md` |
| 本地笔记工作流 | 完成 | `lib/src/local/local_folder_service.dart`、`lib/src/ui/markdown_editor.dart`、`lib/src/ui/repo_page.dart`、`test/local_mirror_sync_test.dart`、`test/markdown_editor_test.dart`、`test/local_notes_ui_test.dart`（新增）、`docs/local-folders.md`、`README.md`、`pubspec.yaml`、`pubspec.lock`、`THIRD_PARTY_NOTICES.md`、`PLAN.md` |
| 仓库能力说明 | 完成 | `lib/src/git/sync_service.dart`、`lib/src/git/repo_capabilities.dart`（新增）、`lib/src/notes/lfs_pointer.dart`（新增）、`lib/src/ui/home_page.dart`、`lib/src/ui/repo_page.dart`、`lib/src/ui/reader/reader_controller.dart`、`lib/src/ui/code_viewer.dart`、`test/clone_branch_test.dart`（新增）、`test/repo_capabilities_test.dart`（新增）、`test/lfs_pointer_test.dart`（新增）、`test/repo_capabilities_ui_test.dart`（新增）、`test/home_redesign_test.dart`、`docs/git-sync.md`、`AGENTS.md`、`README.md`、`PLAN.md` |
| 文档重写 | 完成 | `README.md`、`AGENTS.md`、`PLAN.md`、`docs/*.md` |
| `/repo/*` Range 支持 | 完成 | `lib/src/ui/reader/local_reader_server.dart`、`test/web_reader_server_test.dart`、`docs/rendering.md`、`PLAN.md` |
| 最近阅读移入设置 | 完成 | `lib/src/ui/home_page.dart`、`lib/src/ui/home_feed.dart`、`lib/src/ui/settings/settings_page.dart`、`lib/src/ui/settings/recent_settings_page.dart`（新增）、`lib/src/ui/settings/reading_settings_page.dart`、`lib/src/ui/settings/settings_search.dart`、`test/home_redesign_test.dart`、`test/settings_page_test.dart`、`test/recent_settings_page_test.dart`（新增）、`README.md`、`docs/reading.md`、`PLAN.md` |
| 最近阅读容量固定 30 | 完成 | `lib/src/ui/settings/recent_settings_page.dart`、`lib/src/ui/settings/settings_page.dart`、`lib/src/ui/settings/settings_search.dart`、`lib/src/ui/reader/reader_controller.dart`、`lib/src/git/repo_meta.dart`、`lib/src/theme/app_prefs.dart`、`test/app_prefs_test.dart`、`test/recent_settings_page_test.dart`、`test/settings_page_test.dart`、`test/repo_meta_recents_test.dart`、`docs/reading.md`、`PLAN.md` |
| 首页溢出菜单去设置与页标题 | 完成 | `lib/src/ui/home_page.dart`、`lib/src/ui/books/books_home_page.dart`、`lib/src/ui/reader/reader_tabs_page.dart`、`test/widget_test.dart`、`PLAN.md` |
| Web 代码块语言标签 | 完成 | `assets/reader/reader.js`、`assets/reader/reader.css`、`test/web_reader_server_test.dart`、`docs/rendering.md`、`README.md`、`PLAN.md` |
| 点击振动反馈（可开关） | 完成 | `lib/src/ui/tap_feedback.dart`（新增）、`lib/main.dart`、`lib/src/theme/app_prefs.dart`、`lib/src/ui/settings/appearance_settings_page.dart`、`lib/src/ui/settings/settings_page.dart`、`lib/src/ui/settings/settings_search.dart`、`test/tap_feedback_test.dart`（新增）、`test/app_prefs_test.dart`、`test/settings_page_test.dart`、`docs/style.md`、`README.md`、`PLAN.md` |
| 点击反馈：明显振动与提示音 | 完成 | `assets/sounds/feedback_tap.wav`（新增）、`android/app/src/main/res/raw/feedback_tap.wav`（新增）、`android/app/src/main/AndroidManifest.xml`、`android/app/src/main/kotlin/com/intersetwq/pullread/MainActivity.kt`、`ios/Runner/AppDelegate.swift`、`pubspec.yaml`、`lib/src/ui/tap_feedback.dart`、`lib/src/theme/app_prefs.dart`、`lib/src/ui/settings/appearance_settings_page.dart`、`lib/src/ui/settings/settings_search.dart`、`test/tap_feedback_test.dart`、`test/app_prefs_test.dart`、`test/settings_page_test.dart`、`docs/style.md`、`README.md`、`PLAN.md` |
| 点击反馈提示音改为低频沉闷音 | 完成 | `assets/sounds/feedback_tap.wav`、`android/app/src/main/res/raw/feedback_tap.wav`、`android/app/src/main/kotlin/com/intersetwq/pullread/MainActivity.kt`、`docs/style.md`、`README.md`、`PLAN.md` |
| 后台克隆与系统通知进度 | 进行中 | `lib/src/ui/clone_task.dart`（新增）、`lib/src/ui/home_page.dart`、`lib/src/ui/repo_page.dart`、`lib/src/git/sync_service.dart`（注释）、`android/app/src/main/kotlin/com/intersetwq/pullread/CloneNotificationService.kt`（新增）、`MainActivity.kt`、`android/app/src/main/AndroidManifest.xml`、`android/app/src/main/res/drawable/ic_stat_clone.xml`（新增）、`test/clone_notification_test.dart`（新增）、`docs/git-sync.md`、`docs/platform.md`、`docs/style.md`、`README.md`、`AGENTS.md`、`PLAN.md` |

## 6. 队列（按价值排序）

1. ~~**搜索分页**~~：已完成（2026-12-17）。`RepoSearchPage` 返回 `results` /
   `totalHitFiles` / `offset` / `hasMore`，默认每页 60 个命中文件；仓库页正文搜索
   显示总数与「加载更多」，跨仓库搜索按来源分别分页追加；查询/模式/来源过滤变化
   时作废在途首页与分页请求。
2. ~~**Front matter 增强**~~：已完成（2026-12-17）。`FrontMatter` 支持 YAML 块状
   `tags`（含行内引号/中文逗号、CRLF、BOM、EOF 闭合），解析 `title` / `date` /
   `author` / `description` / `cover` 等标量字段；两套引擎与 Pages 模式的
   `/api/note`、`/api/page` 均携带 `meta` 并在正文顶部展示封面/署名/摘要/标签，
   元信息不参与文内查找与正文检索。
3. ~~**Obsidian 兼容**~~：已完成（2026-12-17）。设置「阅读与显示 → 阅读行为」
   新增可选的「Obsidian 兼容」开关（默认关）：`[[笔记]]` / `[[笔记|别名]]` /
   `[[笔记#标题]]` 转标准链接（缺扩展名补 `.md`，`/` 相对仓库根），`![[图片]]`
   转图片嵌入，行内 `#标签` 转可点击 `pullread-tag:` 标签片并打开标签页；两套
   引擎与 Pages 模式一致，围栏/行内代码与 `<pre>`、`\[[` 原样保留，Raw 源码不改写；
   开启后标签页额外聚合正文行内标签。
4. ~~**Notebook 输出**~~：已完成（2026-12-17）。stdout/stderr 清理 CSI/OSC 等 ANSI
   控制序列（含错误输出里的转义）；`text/html` 非表格输出保留提示，其它不支持的
   富输出 MIME 与未知输出类型显示占位，不再静默丢失；纯图片输出在正文检索转换时
   仍跳过。
5. ~~**断链检查**~~：已完成（2026-12-17）。支持完整/折叠/快捷 reference-style
   链接与图片定义（大小写与空白归一、HTML 占位不影响正文偏移），保留并校验
   `#锚点`：同文件与跨 Markdown 文件的 ATX/setext 标题（兼容原生与 Web slug、
   重复标题 `-1` 后缀、显式 HTML `id`/`name`、百分号编码），缺失时以
   `目标#锚点` 展示与复制；非 Markdown 目标的锚点不误报。
6. ~~**本地笔记工作流**~~：已完成（2026-12-18）。本地镜像页「更多 → 新建笔记」
   与长按重命名 Markdown 笔记，镜像与原文件夹（SAF/路径/安全书签）同步；源侧改名
   失败回滚镜像改名，新建源侧失败记入待写回并可在重命名时落到新路径。编辑器源码
   加入 Markdown 语法高亮（`highlight` + GitHub/Atom One Dark，缓存、IME 组合/大文件/
   解析失败回退纯文本）与查找替换（命中计数、大小写切换、上一处/下一处、替换当前/
   全部替换，命中高亮，Ctrl+F/Ctrl+H）；补单测、Widget 测试与文档。
7. ~~**仓库能力说明**~~：已完成（2026-12-18）。添加仓库对话框新增可选分支字段与
   「选择远端分支」列表（临时 bare 仓库 `ls-remote`，30s 超时，不联网克隆）；
   克隆仍不传 `checkoutBranch`，先检出远端 HEAD 再按选择用 `switchBranch` 切换，
   切换失败保留默认分支并提示、meta 记录真实分支。仓库页顶部提示未初始化的子模块
   （`.gitmodules` 路径缺失/空目录）与 Git LFS 使用（`.gitattributes` `filter=lfs`）；
   打开 LFS 指针文件时阅读页正文显示明确提示（Raw 保留原文），代码查看器在原文上方
   显示横幅。不自动拉取子模块/LFS 内容。
8. ~~**`/repo/*` Range 支持**~~：已完成（2026-12-18）。`/repo/*` 媒体响应声明
   `Accept-Ranges: bytes`，支持单段 `Range: bytes=start-end` / `start-` /
   `-suffix`，返回 `206 Partial Content` 与 `Content-Range`；非法、多段或越界范围
   返回 `416` 与 `Content-Range: bytes */<size>`；空文件全量 `200`、任何 Range
   为 `416`。补服务器测试与文档，大音频/视频可在 WebView 内 seek。

## 7. 最近完成

- 2026-12-18：点击反馈提示音改为低频沉闷音：重新合成 75ms 随包 WAV，
  基频由约 300Hz 滑落到 190Hz、只保留少量二次泛音与低通噪声瞬态（主能量
  约 200–400Hz，去掉原先 1–4kHz 尖锐高频），SoundPool 播放音量提到 1.0。
  更新文档并在真机重装验证。
- 2026-12-18：点击反馈升级为原生振动 + 提示音：新增 `app_feedback`
  通道，Android 用 Vibrator 直接短振（32ms）并用 SoundPool 播放随包
  提示音，iOS 用 UIImpactFeedbackGenerator + AVAudioPlayer；不再依赖
  系统触感/点击音效开关，通道不可用时退回 Flutter 系统触感与点击音。
  设置项改为「点击反馈」，偏好键迁移为 `tapFeedback`（兼容旧
  `hapticFeedback`），补测试与文档。
- 2026-12-18：点击振动反馈：应用根部全局监听单指轻点，触发
  `HapticFeedback.lightImpact()`（位移超过 `kTouchSlop`、按住超过 500ms、
  多指手势不触发）；偏好 `hapticFeedback` 默认开启并持久化，设置
  「外观与图标 → 交互」新增「点击振动反馈」开关（开启时立即反馈预览，
  恢复默认恢复开启），设置搜索可搜「振动/触感/震动」直达；补单测、
  Widget 测试与文档。
- 2026-12-18：Web 阅读器代码块左上角显示语言标签（未声明语言显示 `text`，
  未收录语言保留围栏声明的名称；Mermaid 源码在提示条期间不重复显示，渲染成功
  后显示 `mermaid`）；补服务器测试与文档。
- 2026-12-18：首页「更多」菜单移除重复的「设置」入口（设置已有底部 tab）；
  「电子书」与「多开」tab 补上页面标题，并补充 Widget 测试。
- 2026-12-18：最近阅读页移除「显示」区与条数滑杆，容量固定为 30 条：
  记录（`RepoMeta.pushRecent`）与设置页列表统一按 30 条截断；移除
  `AppPrefs.recentsLimit` 偏好与对应搜索项，设置搜索改为直达「最近阅读」列表；
  更新测试与文档。
- 2026-12-18：最近阅读从首页移除，移入设置 tab：设置新增「最近阅读」分类页，
  按最近打开时间汇总仓库与本地文件夹记录、过滤已删除文件，条目可重新打开文章；
  「最近阅读条数」滑杆从阅读设置移入该页，设置搜索同步指向新页；首页保留
  「继续阅读」与仓库/本地切换；更新文档与 Widget 测试。
- 2026-12-18：`/repo/*` Range 支持：媒体响应声明 `Accept-Ranges: bytes`，
  `Range` 单段请求返回 `206` + `Content-Range`，非法/多段/越界返回 `416`，
  空文件边界已覆盖；补服务器测试，并从 `docs/rendering.md` 已知缺口中移除。
- 2026-12-18：正式发布 `v2.0.0-rc8`（prerelease，tag `v2.0.0-rc8` / commit
  `d17c6f1`，含队列 #7 仓库能力说明）：GitHub Release 与 CI 工作流均成功，
  资产 `app-arm64-v8a-release.apk`。
- 2026-12-18：仓库能力说明：clone 分支选择（远端分支列表 + 克隆后切换，校验分支名、
  切换失败保留默认分支并提示）；仓库页提示未初始化子模块与 Git LFS；LFS 指针文件在
  阅读页显示说明、代码查看器显示横幅（离线不拉取子模块/LFS）；补服务层、解析与
  Widget 测试。
- 2026-12-18：本地笔记工作流：本地镜像页支持「更多 → 新建笔记」与长按重命名
  Markdown 笔记，镜像与原文件夹同步（源侧改名失败回滚、源侧新建失败进待写回队列）；
  Markdown 编辑器加入源码语法高亮（`highlight`，缓存与 IME/大文件回退）与查找替换
  （命中高亮、大小写开关、上一处/下一处、替换当前/全部，Ctrl+F/Ctrl+H）；补服务层、
  编辑器与页面 Widget 测试。
- 2026-12-18：代码块/Mermaid 复制按钮：Web 阅读器为代码块与图表生成右上角复制按钮
  （经 JS 桥写入 Flutter 剪贴板），编辑器预览加入原生复制按钮与语言标签；真机验证
  Mermaid 源码复制成功。Mermaid 旧 WebView 兼容：换用 ES2020 兼容的 `mermaid@10.9.8`
  并在加载前补齐 `structuredClone`/`Object.hasOwn`/`replaceAll`；先 `parse` 再
  `render`；DOMPurify 声明 `foreignObject` 为 HTML 集成点以保留标签文本。华为
  WebView 12 真机验证流程图与中文标签、边标签均正常渲染。
- 2026-12-17：断链检查增强：支持 reference-style 链接/图片与页内锚点校验（同文件/
  跨 Markdown 文件、重复标题后缀、HTML id/name、百分号编码），断链清单展示
  `path#anchor`；补单元测试与文档。
- 2026-12-17：Notebook 输出清理：stdout/stderr 与 `text/plain`/错误摘要去除 ANSI
  控制序列；不支持的富输出 MIME 与未知输出类型渲染为占位文本，补充单元测试与文档。
- 2026-12-17：Obsidian 兼容（可选开关）：新增 `obsidian_syntax.dart` 处理
  `[[笔记]]` / `[[笔记|别名]]` / `[[笔记#标题]]`、`![[图片]]` 与行内 `#标签`，
  接入原生/Web 阅读器与 Pages 模式；标签页聚合行内标签；双引擎处理标签链接点击；
  Web 端放开 DOMPurify 的 `pullread-tag:` URI 白名单并添加标签片样式；补单测、偏好
  与服务器测试及文档。
- 2026-12-17：Front matter 增强：解析 YAML 块状 `tags` 与
  `date`/`author`/`description`/`cover` 字段，修复 CRLF 与 EOF 闭合时正文切片；
  Web（单篇 + Pages 模式）与原生阅读页展示元信息头，元信息不参与查找与正文检索。
- 2026-12-17：搜索分页：仓库内正文搜索与跨仓库搜索按 60 个命中文件分页并显示总数，
  支持「加载更多」；查询/模式/过滤变化作废旧请求；补充单测与 Widget 测试。
- 2026-12-17：Web 引擎接入 Mermaid（随包 `mermaid@10.9.8` 懒加载、DOMPurify 清洗
  SVG、失败保留源码、主题切换重绘）；Pages 模式加固（搜索竞态作废、「从第一章」
  跳过书根首页、渲染未落定前不上报滚动）。
- 2026-12：电子书改为 WebView Pages 多页站点（`BookSite` + `/api/site`、`/api/page`、
  `/api/search`，侧栏目录/搜索/上下章，书根 README 首页），删除原生电子书阅读分支
  与旧测试；Web 阅读页接上行距/页边距（CSS 变量 + URL 参数，rc5）；
  WebView 渲染引擎成为默认阅读面；分享卡片与 wakelock 抽成渲染器无关
  模块；设置新增「正文渲染」；文档按新设计整体重写。
- 2026-11：电子书模式（书单/书根/章间衔接/书级进度）、多开阅读（双栏 + 窄屏切换器）、
  纸感阅读主题、文内查找按标题槽位精确跳转、TOC 筛选与层级编号、更新收件箱。
- 2026-10：包名迁移到 `com.intersetwq.pullread`；移除桌面平台目录。
