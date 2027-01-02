(() => {
  const translations = {
    'nav.features': '功能',
    'nav.workflow': '使用流程',
    'nav.sources': '内容来源',
    'hero.eyebrow': '面向 Git 知识仓库的移动离线阅读器',
    'hero.title': '克隆一次，随时阅读、拉取、再读。',
    'hero.lead':
      '把 Git 仓库变成手机或平板上的安静阅读库。有更新时随时拉取，阅读进度、书签和批注都保存在本地。',
    'hero.download': '下载',
    'hero.source': '源代码',
    'hero.pill1': 'Android / iPadOS',
    'hero.pill2': '离线优先',
    'hero.pill3': '仓库只读',
    'features.eyebrow': '为阅读而生，而非编辑',
    'features.title': 'Git 阅读库所需的一切。',
    'f1.t': 'Git 优先的书库',
    'f1.d': '克隆仓库、拉取更新、切换分支，查看提交历史和差异。',
    'f2.t': '浏览器级渲染',
    'f2.d':
      'Markdown、GFM、HTML、Notebook、KaTeX、代码高亮与 Mermaid，全部内置于应用离线可用。',
    'f3.t': '真正的阅读工具',
    'f3.d': '目录、搜索、书签、批注、合集、阅读队列、朗读与导出。',
    'f4.t': '不止 Markdown',
    'f4.d':
      '支持 PDF 与 Office 文件、代码/文本预览，以及安全的独立 HTML/SVG 查看。',
    'f5.t': '可选 AI，自带密钥',
    'f5.d': '接入自己的 OpenAI 兼容端点，按需解释、总结或起草内容。',
    'f6.t': '离线且私密',
    'f6.d': '资源全部打包在应用内，元数据保存在本地，支持备份与恢复阅读数据。',
    'workflow.eyebrow': '简洁设计',
    'workflow.title': '三步从仓库到阅读。',
    's1.t': '添加来源',
    's1.d': '克隆 Git 仓库、打开本地文件夹，或导入单个文件。',
    's2.t': '离线阅读',
    's2.d': '按原始目录结构浏览，并使用浏览器级渲染器阅读。',
    's3.t': '拉取并继续',
    's3.d': '随时同步新提交，笔记、进度与书签保持不动。',
    'sources.eyebrow': '灵活的来源',
    'sources.title': '接入你已有的内容。',
    'sources.lead':
      '公开仓库、使用 HTTPS/SSH 凭据的私有仓库、本地文件夹，以及从其他应用分享的文件。',
    'sources.tag1': '自托管 Git',
    'sources.tag2': 'SSH 密钥',
    'sources.tag3': '本地文件夹 (SAF)',
    'sources.tag4': 'Markdown / Notebook / HTML',
    'sources.tag5': 'PDF / Office',
    'cta.title': '像逛图书馆一样阅读你的仓库。',
    'cta.lead': '免费、开源，专为离线阅读打造。',
  };

  const titleEn = 'PullRead — Offline Git Reader';
  const titleZh = 'PullRead — 离线 Git 阅读器';
  const descriptionEn =
    'PullRead clones Git knowledge repositories to your device and turns them into a calm offline reading library for Android and iPadOS.';
  const descriptionZh =
    'PullRead 将 Git 知识仓库克隆到设备上，把手机与 iPad 变成安静离线的阅读库。';

  const nodes = Array.from(document.querySelectorAll('[data-i18n]'));
  const originals = new Map(
    nodes.map((node) => [node, node.textContent ?? '']),
  );
  const buttons = Array.from(
    document.querySelectorAll('#langBtn, [data-lang-toggle]'),
  );
  const meta = document.querySelector('meta[name="description"]');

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
      meta.setAttribute('content', lang === 'zh' ? descriptionZh : descriptionEn);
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
