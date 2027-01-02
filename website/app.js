(() => {
  const translations = {
    'nav.screenshots': '界面',
    'nav.features': '功能',
    'nav.workflow': '使用流程',
    'nav.privacy': '隐私',
    'nav.faq': '常见问题',

    'hero.eyebrow': '面向 Git 知识仓库的移动离线阅读器',
    'hero.title': '克隆一次，随时阅读、拉取、再读。',
    'hero.lead':
      '把任意 Git 仓库变成手机或平板上的安静离线书库。像读书一样阅读 Markdown、Notebook 和文档，需要时再拉取新提交，阅读位置始终保留。',
    'hero.download': '下载',
    'hero.source': '源代码',
    'hero.pill1': 'Android / iPadOS',
    'hero.pill2': '离线优先',
    'hero.pill3': '仓库只读',
    'hero.pill4': 'MIT 开源',
    'hero.note': '支持 GitHub、GitLab、Gitee、GitCode 与自托管 Git',

    'shots.eyebrow': '应用内实拍',
    'shots.title': '为仓库而生的阅读体验。',
    'shots.lead': '真实手机截图，直接阅读你熟悉的仓库原始结构。',
    'shot1.tag': '阅读器',
    'shot1.title': '浏览器级离线阅读',
    'shot1.desc':
      'Markdown、表格、数学公式、代码和 Mermaid 全部在离线 WebView 中渲染，不需要 CDN；目录、书签和阅读工具都触手可及。',
    'shot1.meta': 'rust-lang/book · Pages 模式',
    'shot2.tag': '书架',
    'shot2.title': '书架与 Pages 模式',
    'shot2.desc':
      'docsify、mdBook、GitBook、MkDocs、Docusaurus、VuePress 仓库会自动变成书架电子书，支持封面、章节进度和书内搜索。',
    'shot2.meta': '仓库自动识别 · rust-lang/book',
    'shot3.tag': '搜索',
    'shot3.title': '离线全局搜索',
    'shot3.desc': '在仓库与本地文件夹中查找短语，直接跳到命中位置，也可以保存搜索。',
    'shot3.meta': '全文搜索 · rust-lang/book',

    'features.eyebrow': '为阅读而生，而非编辑',
    'features.title': 'Git 阅读库所需的一切。',
    'f1.t': 'Git 原生书库',
    'f1.d':
      '用 HTTPS 或 SSH 克隆公开/私有仓库，切换分支、拉取更新，查看提交历史和 diff；支持 GitHub、GitLab、Gitee、GitCode 与自托管 Git。',
    'f2.t': '浏览器级离线渲染',
    'f2.d':
      'Markdown、GFM、原始 HTML、Jupyter Notebook、KaTeX 数学公式、代码高亮和 Mermaid 图表全部内置离线，不依赖 CDN。',
    'f3.t': '不丢阅读位置的阅读工具',
    'f3.d':
      '文章目录、章节翻页、书签、批注、标签、合集、阅读队列、支持后台播放的朗读、排版控制，以及 EPUB/PDF 导出。',
    'f4.t': '不止 Markdown',
    'f4.d':
      '内置离线查看器支持 PDF 与 Office 文件，安全查看代码与文本，并可切换源码/预览阅读独立 HTML/SVG。',
    'f5.t': '可选 AI，自带密钥',
    'f5.d':
      '按需解释或总结，也可以让 Lumi 根据现有仓库文档生成 docsify 风格的电子书索引。默认关闭，密钥保存在系统安全存储中。',
    'f6.t': '私密且可迁移',
    'f6.d':
      '无账号、无托管服务；仓库只读，进度与笔记保存在本地 .meta/，支持导出备份并迁移到新设备。',

    'repos.eyebrow': '为真实仓库打磨',
    'repos.title': '阅读你已经在关注的仓库。',
    'repos.lead': '保留原始目录树，支持任意 Git 地址。这些是本页截图实际克隆的真实仓库。',
    'repo1.name': 'sindresorhus/awesome',
    'repo1.desc': '精选清单 — 搜索快，离线阅读也舒服。',
    'repo2.name': 'rust-lang/book',
    'repo2.desc': 'mdBook — 自动识别为 108 章电子书并记录阅读进度。',
    'repo3.name': 'docsifyjs/docsify',
    'repo3.desc': 'Docsify 文档 — 多页面参考资料直接上书架。',
    'repo4.name': 'jwasham/coding-interview-university',
    'repo4.desc': '长篇学习笔记 — 支持书签、进度和全文搜索。',
    'repos.note': '示例仓库与 PullRead 无关联，仅用于展示可阅读的仓库类型。',

    'workflow.eyebrow': '简洁设计',
    'workflow.title': '三步从仓库到阅读。',
    's1.t': '添加来源',
    's1.d': '克隆 Git 仓库、打开 Android SAF 本地文件夹，或打开其他应用分享的单个文件。',
    's2.t': '离线阅读',
    's2.d': '按原始目录树浏览，享受浏览器级渲染、书籍工具和舒适排版。',
    's3.t': '拉取并继续',
    's3.d': '随时拉取新提交，变更文件会被标记，你的阅读位置始终保持不变。',

    'privacy.eyebrow': '默认私密',
    'privacy.title': '数据只属于你的设备。',
    'privacy.lead': 'PullRead 是本地书库，不是云服务：无账号、无追踪、无后台索引。',
    'p1.t': '无需账号',
    'p1.d': '直接连接任意 Git 托管平台，不需要注册 PullRead，也没有云端同步服务。',
    'p2.t': '仓库只读',
    'p2.d': 'PullRead 不会修改或推送仓库文件，你的仓库始终保持干净、可迁移。',
    'p3.t': '本地 .meta/',
    'p3.d': '阅读进度、书签和批注保存在每个来源旁，并随备份一起迁移。',
    'p4.t': 'AI 仅在你发起时工作',
    'p4.d': '可选的 Lumi 使用你自己的端点和密钥；各工具权限默认关闭，每次请求都显式发起。',

    'sources.eyebrow': '灵活的来源',
    'sources.title': '接入你已有的内容。',
    'sources.lead':
      '公开或带 HTTPS/SSH 凭据的私有仓库、本地文件夹、分享的文件与文档，统一变成一个离线书库。',
    'sources.tag1': '自托管 Git',
    'sources.tag2': 'SSH 密钥',
    'sources.tag3': '本地文件夹 (SAF)',
    'sources.tag4': '分享 / 外部文件',
    'sources.tag5': 'Markdown / Notebook / HTML',
    'sources.tag6': 'PDF / Office',

    'faq.eyebrow': '常见问题',
    'faq.title': '克隆之前值得了解的事。',
    'q1': 'PullRead 免费且开源吗？',
    'a1': '是的。PullRead 使用 MIT 许可证，源代码和发布文件都在 GitHub 上。',
    'q2': 'PullRead 会修改我的仓库吗？',
    'a2':
      '不会。仓库文件保持只读；进度、书签、批注和笔记保存在每个来源旁的本地 .meta/ 文件夹中，不会进入 Git 历史。',
    'q3': '需要 GitHub 账号吗？',
    'a3':
      '不需要 PullRead 账号。可以克隆 GitHub、GitLab、Gitee、GitCode 或自托管服务器上的任意 Git 地址；私有仓库使用保存在平台安全存储中的 HTTPS Token 或 SSH 密钥。',
    'q4': '更新是如何工作的？',
    'a4':
      'Pull 会拉取增量提交并标记新增或变更的文件；阅读进度和书签按文件路径保存，不会被重置。后台同步是可选功能。',
    'q5': '必须使用 AI 吗？',
    'a5':
      '不需要。不使用 AI 也能使用全部阅读功能。Lumi 是可选项，使用你自己的 OpenAI 兼容端点，并在读取诊断日志或写入元数据/笔记前请求明确权限。',
    'q6': '支持哪些设备？',
    'a6':
      '使用 Flutter 构建，支持 Android 与 iPadOS/iOS。发布包含 arm64-v8a 与通用 Android APK；可选的 macOS CI 任务成功时会附带未签名 iOS IPA。',
    'q7': '如何备份或换到新手机？',
    'a7':
      '设置 → 存储与数据中提供导出/导入备份以及每周本地自动备份；备份指南详细说明了包含的内容和恢复方式。',
    'faq.backup': '查看备份指南',

    'cta.title': '像逛图书馆一样阅读你的仓库。',
    'cta.lead': '免费、开源，专为离线阅读打造。',

    'footer.features': '功能',
    'footer.backup': '备份',
    'footer.security': '安全',
    'footer.contributing': '参与贡献',
    'footer.changelog': '更新日志',
    'footer.license': 'MIT 许可证',
  };

  const titleEn = 'PullRead — Offline reader for Git repositories';
  const titleZh = 'PullRead — 离线 Git 仓库阅读器';
  const descriptionEn =
    'PullRead turns Git knowledge repositories into a calm, offline reading library on Android and iPadOS. Clone once, read Markdown and books offline, pull updates without losing your place.';
  const descriptionZh =
    'PullRead 把 Git 知识仓库变成手机与平板上的离线书库：克隆一次，离线阅读 Markdown 与电子书，拉取更新也不丢阅读进度。';

  const nodes = Array.from(document.querySelectorAll('[data-i18n]'));
  const originals = new Map(
    nodes.map((node) => [node, node.textContent ?? '']),
  );
  const buttons = Array.from(
    document.querySelectorAll('#langBtn, [data-lang-toggle]'),
  );
  const meta = document.querySelector('meta[name="description"]');
  const ogTitle = document.querySelector('meta[property="og:title"]');
  const ogDescription = document.querySelector(
    'meta[property="og:description"]',
  );

  let lang = 'en';
  try {
    lang = localStorage.getItem('pullread-site-lang') === 'zh' ? 'zh' : 'en';
  } catch (_) {
    lang = 'en';
  }

  function apply(nextLang) {
    lang = nextLang === 'zh' ? 'zh' : 'en';
    document.documentElement.lang = lang === 'zh' ? 'zh-CN' : 'en';
    for (const node of nodes) {
      const key = node.dataset.i18n;
      const text = lang === 'zh' ? translations[key] : originals.get(node);
      if (typeof text === 'string') node.textContent = text;
    }
    document.title = lang === 'zh' ? titleZh : titleEn;
    if (meta) {
      meta.setAttribute(
        'content',
        lang === 'zh' ? descriptionZh : descriptionEn,
      );
    }
    if (ogTitle) ogTitle.setAttribute('content', titleEn);
    if (ogDescription) {
      ogDescription.setAttribute(
        'content',
        lang === 'zh' ? descriptionZh : descriptionEn,
      );
    }
    for (const button of buttons) {
      button.textContent = lang === 'zh' ? 'English' : '中文';
      button.setAttribute(
        'aria-label',
        lang === 'zh' ? 'Switch to English' : 'Switch to Chinese',
      );
    }
    try {
      localStorage.setItem('pullread-site-lang', lang);
    } catch (_) {
      // Storage may be unavailable in private browsing; keep in-memory state.
    }
  }

  apply(lang);
  for (const button of buttons) {
    button.addEventListener('click', () => apply(lang === 'zh' ? 'en' : 'zh'));
  }
})();
