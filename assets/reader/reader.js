/* PullRead Web 阅读器：markdown-it + DOMPurify + highlight.js + KaTeX。
 *
 * 与 Flutter 的桥协议（JavaScriptChannel "Reader"，JSON 字符串）：
 *   -> {type:"ready", title, toc:[{level,text,id}]}
 *   -> {type:"toc", items:[...]}
 *   -> {type:"scroll", fraction, heading}
 *   -> {type:"link", href}
 *   -> {type:"findResult", total, index}
 *   -> {type:"error", message}
 * Flutter -> JS：
 *   window.reader.setTheme(bool) / setFontSize(px) / setLineHeight(倍数)
 *   window.reader.setPageMargin(px) / scrollToId(id)
 *   window.reader.scrollToFraction(f) / find(q) / findNext(±1) / clearFind()
 */
(function () {
  'use strict';

  var params = new URLSearchParams(location.search);
  var notePath = params.get('path') || '';
  var initialTheme = params.get('theme') === 'dark';
  var initialFont = parseFloat(params.get('font')) || 16;
  var initialLineHeight = parseFloat(params.get('lh')) || 0;
  var initialMargin = parseFloat(params.get('margin')) || 0;
  var initialFraction = parseFloat(params.get('progress')) || 0;
  var initialHeading = parseInt(params.get('heading') || '-1', 10);
  var initialAnchor = params.get('anchor') || '';

  var content = document.getElementById('content');
  var loading = document.getElementById('loading');
  var errorBox = document.getElementById('error');
  var toc = [];
  var headingTops = [];
  var findHits = [];
  var findIndex = -1;
  var lastPostAt = 0;
  var lastFraction = -1;
  var scrollTicking = false;
  var userInteracted = false;
  var restoreTimer = null;

  function post(payload) {
    try {
      if (window.Reader && typeof window.Reader.postMessage === 'function') {
        window.Reader.postMessage(JSON.stringify(payload));
      }
    } catch (e) {
      /* 桥不可用时保持静默：不因统计信息打断阅读 */
    }
  }

  function fail(message) {
    if (loading) loading.hidden = true;
    if (errorBox) {
      errorBox.hidden = false;
      errorBox.textContent = '渲染失败\n\n' + message;
    }
    post({ type: 'error', message: String(message) });
  }

  function escapeHtml(s) {
    return String(s)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
  }

  function slugify(text) {
    var s = String(text)
      .trim()
      .toLowerCase()
      .replace(/[^\w\u00c0-\uffff\s_-]/g, '')
      .replace(/\s+/g, '-')
      .replace(/-+/g, '-')
      .replace(/^[-_]+|[-_]+$/g, '');
    return s || 'section';
  }

  function applyTheme(dark) {
    document.documentElement.setAttribute('data-theme', dark ? 'dark' : 'light');
    document.documentElement.style.colorScheme = dark ? 'dark' : 'light';
    var light = document.getElementById('hljs-light');
    var darkCss = document.getElementById('hljs-dark');
    if (light) light.disabled = dark;
    if (darkCss) darkCss.disabled = !dark;
  }

  function applyFontSize(px) {
    var size = Math.max(12, Math.min(28, parseFloat(px) || 16));
    document.documentElement.style.setProperty('--reader-font-size', size + 'px');
  }

  /* 行距倍数与页边距来自 AppPrefs，范围与设置页一致；WebView 的 CSS px
   * 约等于 Flutter 的 dp，直接按 px 使用。 */
  function applyLineHeight(value) {
    var ratio = Math.max(1.4, Math.min(2.2, parseFloat(value) || 1.75));
    document.documentElement.style.setProperty('--reader-line-height', ratio.toFixed(2));
  }

  function applyPageMargin(px) {
    var margin = Math.max(8, Math.min(32, parseFloat(px) || 16));
    document.documentElement.style.setProperty('--reader-margin', margin + 'px');
  }

  applyTheme(initialTheme);
  applyFontSize(initialFont);
  if (initialLineHeight > 0) applyLineHeight(initialLineHeight);
  if (initialMargin > 0) applyPageMargin(initialMargin);

  var md = window.markdownit({
    html: true,
    linkify: true,
    typographer: false,
    breaks: false,
    highlight: function (str, lang) {
      var language = (lang || '').trim().split(/\s+/)[0];
      if (language === 'mermaid') {
        // 未打包 mermaid.js：保留源码并加标记，由后处理显示提示条。
        return '<pre class="hljs"><code class="hljs language-mermaid">' +
          escapeHtml(str) + '</code></pre>';
      }
      if (language && window.hljs && hljs.getLanguage(language)) {
        try {
          var value = hljs.highlight(str, {
            language: language,
            ignoreIllegals: true,
          }).value;
          return '<pre class="hljs"><code class="hljs language-' +
            escapeHtml(language) + '">' + value + '</code></pre>';
        } catch (e) {
          /* 落到纯文本 */
        }
      }
      return '<pre class="hljs"><code class="hljs">' +
        escapeHtml(str) + '</code></pre>';
    },
  });

  if (window.markdownitTaskLists) {
    md.use(window.markdownitTaskLists, { enabled: false, label: true, labelAfter: true });
  }
  if (window.markdownitFootnote) md.use(window.markdownitFootnote);
  if (window.markdownItAnchor) {
    md.use(window.markdownItAnchor, {
      slugify: slugify,
      level: [1, 2, 3, 4, 5, 6],
      permalink: false,
      uniqueSlugStartIndex: 1,
    });
  }

  /* ---------- 相对资源地址：仓库根 / 当前笔记目录 ---------- */

  var noteBaseUrl = '';
  var repoBaseUrl = '';

  function resolveResource(raw) {
    if (!raw) return raw;
    var value = String(raw).trim();
    if (!value) return value;
    if (/^(?:[a-z][a-z0-9+.-]*:|#|\/\/)/i.test(value)) return value;
    try {
      if (value.charAt(0) === '/') {
        return new URL(value.replace(/^\/+/, ''), repoBaseUrl).href;
      }
      return new URL(value, noteBaseUrl).href;
    } catch (e) {
      return value;
    }
  }

  function resolveSrcset(raw) {
    if (!raw) return raw;
    return raw
      .split(',')
      .map(function (part) {
        var item = part.trim();
        if (!item) return item;
        var bits = item.split(/\s+/);
        bits[0] = resolveResource(bits[0]);
        return bits.join(' ');
      })
      .join(', ');
  }

  function rewriteMediaUrls(root) {
    root.querySelectorAll('img[src]').forEach(function (el) {
      el.setAttribute('src', resolveResource(el.getAttribute('src')));
      el.setAttribute('loading', 'lazy');
    });
    root.querySelectorAll('source[src]').forEach(function (el) {
      el.setAttribute('src', resolveResource(el.getAttribute('src')));
    });
    root.querySelectorAll('source[srcset], img[srcset]').forEach(function (el) {
      el.setAttribute('srcset', resolveSrcset(el.getAttribute('srcset')));
    });
    root.querySelectorAll('video[src], audio[src], track[src]').forEach(function (el) {
      el.setAttribute('src', resolveResource(el.getAttribute('src')));
    });
    root.querySelectorAll('video[poster]').forEach(function (el) {
      el.setAttribute('poster', resolveResource(el.getAttribute('poster')));
    });
    root.querySelectorAll('image').forEach(function (el) {
      // SVG 的 xlink:href 是命名空间属性，CSS 的 [xlink\\:href] 选择器
      // 在 Chrome/WebView 里匹配不到，只能先取全部 <image> 再判断。
      if (el.hasAttribute('href')) {
        el.setAttribute('href', resolveResource(el.getAttribute('href')));
      }
      if (el.hasAttribute('xlink:href')) {
        el.setAttribute(
          'xlink:href',
          resolveResource(el.getAttribute('xlink:href'))
        );
      }
    });
  }

  /* <picture> 只有 <source> 没有 <img> 时浏览器不会显示，补一个 img。 */
  function fixPictureElements(root) {
    root.querySelectorAll('picture').forEach(function (picture) {
      if (picture.querySelector('img')) return;
      var source = picture.querySelector('source[srcset], source[src]');
      if (!source) return;
      var raw = source.getAttribute('srcset') || source.getAttribute('src') || '';
      var first = raw.split(',')[0].trim().split(/\s+/)[0];
      if (!first) return;
      var img = document.createElement('img');
      img.setAttribute('src', first);
      img.setAttribute('alt', '');
      picture.appendChild(img);
    });
  }

  /* 离线阅读不执行第三方嵌入；iframe 退化为可点击的链接卡片。 */
  function replaceIframes(root) {
    root.querySelectorAll('iframe').forEach(function (frame) {
      var src = frame.getAttribute('src') || '';
      var host = '';
      try {
        host = new URL(src).host;
      } catch (e) {
        host = src;
      }
      var placeholder = document.createElement('div');
      placeholder.className = 'embed-placeholder';
      if (src) {
        placeholder.innerHTML = '嵌入内容：<a href="' + escapeHtml(src) +
          '" rel="noopener noreferrer">' + escapeHtml(host || src) + '</a>';
      } else {
        placeholder.textContent = '嵌入内容';
      }
      frame.replaceWith(placeholder);
    });
  }

  function wrapTables(root) {
    root.querySelectorAll('table').forEach(function (table) {
      if (table.parentElement && table.parentElement.classList.contains('table-scroll')) {
        return;
      }
      var wrapper = document.createElement('div');
      wrapper.className = 'table-scroll';
      table.parentNode.insertBefore(wrapper, table);
      wrapper.appendChild(table);
    });
  }

  function markMermaidBlocks(root) {
    root.querySelectorAll('pre > code.language-mermaid').forEach(function (code) {
      var pre = code.parentElement;
      pre.classList.add('mermaid-source');
      pre.setAttribute(
        'data-tip',
        'Mermaid 图暂以源码显示（Web 渲染引擎尚未打包 mermaid.js）'
      );
    });
  }

  /* ---------- GFM 告警块 ---------- */

  /* 只从首个文本节点摘掉 [!NOTE] 标记，保留段内的代码/公式等行内结构。 */
  function stripAlertMarker(paragraph) {
    var node = paragraph.firstChild;
    var pattern = /^\s*\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*/i;
    while (node) {
      if (node.nodeType === Node.TEXT_NODE) {
        var m = (node.nodeValue || '').match(pattern);
        if (!m) return null;
        node.nodeValue = node.nodeValue.slice(m[0].length);
        return m[1].toUpperCase();
      }
      if (node.nodeType === Node.ELEMENT_NODE) {
        // 少数写法会把标记包进行内元素（如 <strong>[!NOTE]</strong>）。
        var text = node.textContent || '';
        var wrapped = text.match(pattern);
        if (!wrapped) return null;
        node.textContent = text.slice(wrapped[0].length);
        return wrapped[1].toUpperCase();
      }
      node = node.nextSibling;
    }
    return null;
  }

  function decorateAlerts(root) {
    var labels = {
      NOTE: '提示',
      TIP: '建议',
      IMPORTANT: '重要',
      WARNING: '警告',
      CAUTION: '注意',
    };
    root.querySelectorAll('blockquote').forEach(function (quote) {
      var first = quote.querySelector('p');
      if (!first) return;
      var type = stripAlertMarker(first);
      if (!type) return;
      quote.classList.add('alert', 'alert-' + type.toLowerCase());
      var title = document.createElement('p');
      title.className = 'alert-title';
      title.textContent = labels[type] || type;
      quote.insertBefore(title, first);
      if (!first.textContent.trim()) first.remove();
    });
  }

  /* ---------- 标题 id / 目录 ---------- */

  function collectHeadings(root) {
    var used = Object.create(null);
    var headings = root.querySelectorAll('h1, h2, h3, h4, h5, h6');
    headings.forEach(function (h, index) {
      var id = h.id || slugify(h.textContent || '');
      if (!id) id = 'section-' + (index + 1);
      var base = id;
      var n = 1;
      while (used[id]) {
        n += 1;
        id = base + '-' + n;
      }
      used[id] = true;
      h.id = id;
    });
    toc = [];
    headings.forEach(function (h) {
      toc.push({
        level: parseInt(h.tagName.substring(1), 10),
        text: (h.textContent || '').trim().replace(/\s+/g, ' ').slice(0, 200),
        id: h.id,
      });
    });
    return headings;
  }

  function updateHeadingTops() {
    var headings = content.querySelectorAll('h1, h2, h3, h4, h5, h6');
    var scrollY = window.scrollY || window.pageYOffset || 0;
    headingTops = [];
    headings.forEach(function (h) {
      headingTops.push(h.getBoundingClientRect().top + scrollY);
    });
  }

  function currentHeadingIndex() {
    if (!headingTops.length) return -1;
    var y = (window.scrollY || window.pageYOffset || 0) + 96;
    var index = -1;
    for (var i = 0; i < headingTops.length; i++) {
      if (headingTops[i] <= y) index = i;
      else break;
    }
    return index;
  }

  /* ---------- 滚动进度 ---------- */

  function sendScroll(force) {
    var doc = document.documentElement;
    var max = Math.max(0, doc.scrollHeight - window.innerHeight);
    var fraction = max > 0 ? Math.min(1, Math.max(0, window.scrollY / max)) : 0;
    var now = Date.now();
    if (!force && Math.abs(fraction - lastFraction) < 0.0008 && now - lastPostAt < 500) {
      return;
    }
    lastFraction = fraction;
    lastPostAt = now;
    post({ type: 'scroll', fraction: fraction, heading: currentHeadingIndex(), manual: userInteracted });
  }

  function onScroll() {
    if (scrollTicking) return;
    scrollTicking = true;
    requestAnimationFrame(function () {
      scrollTicking = false;
      sendScroll(false);
    });
  }

  /* ---------- 文内查找 ---------- */

  function clearFind() {
    findHits.forEach(function (mark) {
      var parent = mark.parentNode;
      if (!parent) return;
      parent.replaceChild(document.createTextNode(mark.textContent || ''), mark);
      parent.normalize();
    });
    findHits = [];
    findIndex = -1;
    post({ type: 'findResult', total: 0, index: 0 });
  }

  function textNodesForFind() {
    var walker = document.createTreeWalker(content, NodeFilter.SHOW_TEXT, {
      acceptNode: function (node) {
        var parent = node.parentElement;
        if (!parent) return NodeFilter.FILTER_REJECT;
        if (!node.nodeValue || !node.nodeValue.trim()) return NodeFilter.FILTER_REJECT;
        var tag = parent.tagName;
        if (tag === 'SCRIPT' || tag === 'STYLE' || tag === 'MARK' ||
            tag === 'TEXTAREA' || tag === 'OPTION' || tag === 'CODE') {
          return NodeFilter.FILTER_REJECT;
        }
        return NodeFilter.FILTER_ACCEPT;
      },
    });
    var nodes = [];
    var current;
    while ((current = walker.nextNode())) nodes.push(current);
    return nodes;
  }

  function highlightNode(node, query) {
    var text = node.nodeValue || '';
    var lower = text.toLowerCase();
    var needle = query.toLowerCase();
    var at = 0;
    var last = 0;
    var pieces = [];
    var found = false;
    while ((at = lower.indexOf(needle, last)) !== -1) {
      found = true;
      if (at > last) pieces.push(document.createTextNode(text.slice(last, at)));
      var mark = document.createElement('mark');
      mark.className = 'find-hit';
      mark.textContent = text.slice(at, at + needle.length);
      pieces.push(mark);
      last = at + needle.length;
    }
    if (!found) return false;
    if (last < text.length) pieces.push(document.createTextNode(text.slice(last)));
    var fragment = document.createDocumentFragment();
    pieces.forEach(function (piece) { fragment.appendChild(piece); });
    node.parentNode.replaceChild(fragment, node);
    return true;
  }

  function focusHit(index, scroll) {
    if (!findHits.length) return;
    findHits.forEach(function (mark) { mark.classList.remove('current'); });
    findIndex = ((index % findHits.length) + findHits.length) % findHits.length;
    var mark = findHits[findIndex];
    mark.classList.add('current');
    if (scroll) mark.scrollIntoView({ block: 'center', behavior: 'smooth' });
    post({ type: 'findResult', total: findHits.length, index: findIndex + 1 });
  }

  function find(query) {
    clearFind();
    var q = (query || '').trim();
    if (!q) return;
    textNodesForFind().forEach(function (node) {
      highlightNode(node, q);
    });
    findHits = Array.prototype.slice.call(content.querySelectorAll('mark.find-hit'));
    if (findHits.length) focusHit(0, true);
    else post({ type: 'findResult', total: 0, index: 0 });
  }

  function findNext(direction) {
    if (!findHits.length) return;
    focusHit(findIndex + (direction >= 0 ? 1 : -1), true);
  }

  /* ---------- 点击链接 ---------- */

  function decodeHash(hash) {
    try {
      return decodeURIComponent(hash);
    } catch (e) {
      return hash;
    }
  }

  function scrollToId(id) {
    if (!id) return false;
    var decoded = decodeHash(id);
    var target = document.getElementById(decoded) ||
      document.getElementsByName(decoded)[0];
    if (!target) return false;
    target.scrollIntoView({ block: 'start', behavior: 'smooth' });
    return true;
  }

  function onDocumentClick(event) {
    var anchor = event.target && event.target.closest
      ? event.target.closest('a[href]')
      : null;
    if (!anchor) return;
    var href = anchor.getAttribute('href') || '';
    if (!href) return;
    if (href.charAt(0) === '#') {
      event.preventDefault();
      scrollToId(href.slice(1));
      return;
    }
    event.preventDefault();
    post({ type: 'link', href: href });
  }

  function scrollToFraction(fraction) {
    var f = Math.max(0, Math.min(1, parseFloat(fraction) || 0));
    var max = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
    window.scrollTo({ top: f * max, behavior: 'auto' });
  }

  /** 音量键翻页：按屏滚动，正数向下。 */
  function scrollByScreens(screens) {
    var n = parseFloat(screens);
    if (!isFinite(n) || n === 0) return;
    window.scrollBy({
      top: n * window.innerHeight * 0.9,
      behavior: 'smooth',
    });
  }

  /* ---------- 表格中的数学管道（对齐原生 issue #2） ---------- */

  // GFM 在解析行内公式前就按 | 切分表格单元格，$|x|$ 会把公式截断。
  // 这里仅在“含 | 的普通行”里把公式内部的 | 换成私有区占位符，渲染后
  // 再换回 |，围栏代码块与普通正文不受影响。
  var MATH_PIPE_PLACEHOLDER = '\uE000';

  function protectTableMathPipes(source) {
    var lines = String(source || '').split('\n');
    var fence = '';
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i];
      var fenceMatch = line.match(/^\s*(`{3,}|~{3,})/);
      if (fenceMatch) {
        if (!fence) fence = fenceMatch[1].charAt(0);
        else if (fenceMatch[1].charAt(0) === fence) fence = '';
        continue;
      }
      if (fence) continue;
      if (line.indexOf('|') === -1) continue;
      if (line.indexOf('$') === -1 && line.indexOf('\\(') === -1) continue;
      lines[i] = line
        .replace(/\$([^$\n]+)\$/g, function (all, inner) {
          return '$' + inner.replace(/\|/g, MATH_PIPE_PLACEHOLDER) + '$';
        })
        .replace(/\\\(([^)\n]+)\\\)/g, function (all, inner) {
          return '\\(' + inner.replace(/\|/g, MATH_PIPE_PLACEHOLDER) + '\\)';
        });
    }
    return lines.join('\n');
  }

  /* ---------- 渲染 ---------- */

  function renderDoc(doc) {
    noteBaseUrl = doc.noteBaseUrl || doc.baseUrl || '';
    repoBaseUrl = doc.repoBaseUrl || doc.baseUrl || '';

    var rendered;
    try {
      rendered = md.render(protectTableMathPipes(doc.markdown || ''));
    } catch (e) {
      throw new Error('Markdown 解析失败：' + (e && e.message ? e.message : e));
    }

    var template = document.createElement('template');
    template.innerHTML = rendered;
    replaceIframes(template.content);
    fixPictureElements(template.content);

    var clean = window.DOMPurify.sanitize(template.innerHTML, {
      USE_PROFILES: { html: true, svg: true, svgFilters: true },
      ADD_ATTR: ['align', 'srcset', 'sizes', 'controls', 'poster', 'playsinline', 'open', 'target'],
      FORBID_TAGS: ['style', 'script', 'link', 'meta', 'base', 'form', 'object', 'embed', 'iframe'],
      FORBID_ATTR: ['srcdoc', 'formaction'],
      ALLOW_DATA_ATTR: false,
    });

    content.innerHTML = clean.split(MATH_PIPE_PLACEHOLDER).join('|');
    content.setAttribute('aria-busy', 'false');

    rewriteMediaUrls(content);
    wrapTables(content);
    markMermaidBlocks(content);
    decorateAlerts(content);
    content.querySelectorAll('input[type="checkbox"]').forEach(function (box) {
      box.disabled = true;
    });
    content.querySelectorAll('a[href]').forEach(function (a) {
      var href = a.getAttribute('href') || '';
      if (/^https?:\/\//i.test(href)) {
        a.setAttribute('rel', 'noopener noreferrer');
      }
    });

    collectHeadings(content);
    updateHeadingTops();

    if (window.renderMathInElement) {
      try {
        window.renderMathInElement(content, {
          delimiters: [
            { left: '$$', right: '$$', display: true },
            { left: '\\[', right: '\\]', display: true },
            { left: '$', right: '$', display: false },
            { left: '\\(', right: '\\)', display: false },
          ],
          throwOnError: false,
          strict: 'ignore',
          trust: false,
          ignoredTags: ['script', 'noscript', 'style', 'textarea', 'pre', 'code', 'option'],
        });
      } catch (e) {
        /* 公式失败不影响正文 */
      }
    }

    // 图片加载会改变文档高度，重新校准标题位置与进度锚点。
    content.querySelectorAll('img').forEach(function (img) {
      if (img.complete) return;
      img.addEventListener('load', function () {
        updateHeadingTops();
      });
      img.addEventListener('error', function () {
        img.classList.add('image-error');
        img.title = '图片加载失败';
      });
    });

    if (loading) loading.hidden = true;
    document.title = doc.title || 'PullRead';
    post({ type: 'ready', title: doc.title || '', toc: toc });
    setTimeout(function () { sendScroll(true); }, 200);
    scheduleRestore();
  }

  function reflowAfterMath() {
    updateHeadingTops();
  }

  function scheduleRestore() {
    if (restoreTimer) clearTimeout(restoreTimer);
    var restore = function () {
      if (userInteracted) return;
      if (initialAnchor && scrollToId(initialAnchor)) return;
      if (initialHeading >= 0 && toc.length) {
        var item = toc[Math.min(initialHeading, toc.length - 1)];
        if (item && scrollToId(item.id)) return;
      }
      if (initialFraction > 0.001) scrollToFraction(initialFraction);
    };
    // 首帧、图片/字体/公式布局稳定后各尝试一次；用户一旦滚动就不再打扰。
    setTimeout(restore, 120);
    setTimeout(restore, 600);
    restoreTimer = setTimeout(restore, 1400);
  }

  ['touchstart', 'wheel', 'keydown'].forEach(function (name) {
    window.addEventListener(name, function () { userInteracted = true; }, { passive: true });
  });

  document.addEventListener('click', onDocumentClick);
  window.addEventListener('scroll', onScroll, { passive: true });
  window.addEventListener('resize', function () {
    updateHeadingTops();
    sendScroll(false);
  });

  window.reader = {
    setTheme: applyTheme,
    setFontSize: applyFontSize,
    setLineHeight: applyLineHeight,
    setPageMargin: applyPageMargin,
    scrollToId: scrollToId,
    scrollToFraction: scrollToFraction,
    scrollByScreens: scrollByScreens,
    find: find,
    findNext: findNext,
    clearFind: clearFind,
    refresh: function () {
      updateHeadingTops();
      sendScroll(true);
    },
  };

  var apiUrl = new URL('../api/note', location.href);
  apiUrl.searchParams.set('path', notePath);

  fetch(apiUrl.toString(), { cache: 'no-store' })
    .then(function (response) {
      if (!response.ok) throw new Error('读取笔记失败（HTTP ' + response.status + '）');
      return response.json();
    })
    .then(function (doc) {
      renderDoc(doc);
      reflowAfterMath();
    })
    .catch(function (e) {
      fail(e && e.message ? e.message : e);
    });
})();
