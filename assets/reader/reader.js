/* PullRead Web 阅读器：markdown-it + DOMPurify + highlight.js + KaTeX。
 *
 * 与 Flutter 的桥协议（JavaScriptChannel "Reader"，JSON 字符串）：
 *   -> {type:"ready", mode:"note"|"book", title, toc:[{level,text,id}]}
 *      book 模式另带 path / route / index / chapterTitle / bookTitle / anchor
 *   -> {type:"toc", items:[...]}
 *   -> {type:"scroll", fraction, heading, manual, direction?: "down"|"up"}
 *      book 模式另带 path / route / index
 *   -> {type:"contentTap"}  点击正文空白（非链接/图片/批注）切换沉浸式
 *   -> {type:"link", href}
 *   -> {type:"findResult", total, index}
 *   -> {type:"copy", text}  代码块/Mermaid 源码/选区复制（由 Flutter 写系统剪贴板）
 *   -> {type:"imageTap", src, alt, sources:[...]}  点击正文图片打开图库
 *   -> {type:"selectionAction", action:"highlight"|"annotate"|"translate", selection}
 *      选区批注动作（含 blockPath/offsets/quote/prefix/suffix）；Android 由系统
 *      ActionMode 菜单触发，其他平台由停靠在选区远端的 WebView 工具条触发
 *   -> {type:"annotationTap", id, ids}  点击正文高亮
 *   -> {type:"annotationsAnchored", anchored, missing, total}
 *   -> {type:"bookmarkExcerpt", requestId, excerpt}
 *   -> {type:"error", message}
 *   -> book 模式按需返回 {type:"pageMarkdown", path, title, markdown}
 * Flutter -> JS：
 *   window.reader.setTheme(bool) / setFontSize(px) / setLineHeight(倍数)
 *   window.reader.setPageMargin(px) / setTypography({fontFamily, align,
 *     paragraphSpacing, paragraphIndent}) / scrollToId(id)
 *   window.reader.scrollToFraction(f) / find(q) / findNext(±1) / clearFind()
 *   window.reader.setAnnotations(list, path) / scrollToAnnotation(id)
 *   window.reader.setSelectionMenuMode('native'|'docked') /
 *     applySelectionAction('highlight'|'annotate'|'translate'|'copy')
 *   window.reader.setChromeInsets(topPx, bottomPx)  栏位避让 inset（不改变
 *     WebView 尺寸，内部补偿滚动位置）
 *   window.reader.requestBookmarkExcerpt(requestId)
 *   window.reader.speechSegments() / focusSpeechSegment(index) /
 *     clearSpeechHighlight()  朗读正文片段与高亮定位
 *   book 模式：openSidebar() / closeSidebar() / toggleSidebar() / openSearch()
 *   loadPath(path) / loadRoute(route, anchor) / nextPage() / prevPage()
 *   requestMarkdown() / restoreProgress(fraction, heading)
 */
(function () {
  'use strict';

  var params = new URLSearchParams(location.search);
  var appUi = window.__PULLREAD_UI__ || {};
  var siteMode = params.get('site') === '1';
  var notePath = params.get('path') || '';
  var initialRoute = params.get('page') || '';
  var initialTheme = params.get('theme') === 'dark';
  var initialFont = parseFloat(params.get('font')) || 16;
  var initialLineHeight = parseFloat(params.get('lh')) || 0;
  var initialMargin = parseFloat(params.get('margin')) || 0;
  var initialFraction = parseFloat(params.get('progress')) || 0;
  var initialHeading = parseInt(params.get('heading') || '-1', 10);
  var initialAnchor = params.get('anchor') || '';
  var initialFontFamily = params.get('ff') || 'system';
  var initialAlign = params.get('align') || 'left';
  var initialParagraphSpacing = parseFloat(params.get('ps')) || 0;
  var initialParagraphIndent = parseFloat(params.get('pi'));
  if (isNaN(initialParagraphIndent)) initialParagraphIndent = -1;
  var chromeInsetTop = parseFloat(params.get('insetTop')) || 0;
  var chromeInsetBottom = parseFloat(params.get('insetBottom')) || 0;
  if (chromeInsetTop < 0) chromeInsetTop = 0;
  if (chromeInsetBottom < 0) chromeInsetBottom = 0;

  function applyChromeInsetVariables() {
    var root = document.documentElement;
    root.style.setProperty('--reader-inset-top', chromeInsetTop + 'px');
    root.style.setProperty('--reader-inset-bottom', chromeInsetBottom + 'px');
  }

  applyChromeInsetVariables();

  var content = document.getElementById('content');
  var loading = document.getElementById('loading');
  var errorBox = document.getElementById('error');
  var toc = [];
  var headingTops = [];
  var findHits = [];
  var findIndex = -1;
  var lastPostAt = 0;
  var lastFraction = -1;
  var lastScrollY = 0;
  var lastScrollDirection = '';
  var lastViewportHeight = 0;
  var lastDocHeight = 0;
  var layoutMetricsInitialized = false;
  var chromeDirectionSuppressedUntil = 0;
  var scrollTicking = false;
  var userInteracted = false;
  var restoreTimer = null;
  /* 朗读：当前提取的片段对应的正文块，用于滚动定位与高亮。 */
  var speechTargets = [];

  /* 批注：选区工具条、高亮标记与正文重排后的重锚定。 */
  var annotations = [];
  var annotationsPath = '';
  var selectionInfo = null;
  var selectionToolbar = null;
  var selectionTimer = null;
  var lastToolbarTouch = 0;
  var selectionMenuMode = 'docked';
  var footnoteReturnId = '';
  var footnoteReturnButton = null;
  var footnoteTarget = null;

  /* Pages 模式（整本书站点）状态 */
  var site = null;
  var bookPages = [];
  var pageByPath = Object.create(null);
  var pageByRoute = Object.create(null);
  var currentDoc = null;
  var pendingAnchor = '';
  var siteLoadSeq = 0;
  var siteLoading = false;
  var navigatingHash = '';
  var sidebarOpen = false;
  var searchTimer = null;
  var searchSeq = 0;
  var swipeStartX = null;
  var swipeStartY = null;
  var firstBookPage = true;
  var pageCache = Object.create(null);
  var pendingFindQuery = '';

  /* Mermaid：按需加载 vendor/mermaid.min.js，渲染失败或未加载时保留源码。 */
  var docRenderSeq = 0;
  var renderSettled = false;
  var mermaidSeq = 0;
  var mermaidLoad = null;
  var mermaidReadyTheme = null;
  /* 大图保护：超大源码跳过解析/渲染并保留源码，避免主线程卡顿与内存峰值。 */
  var MERMAID_MAX_SOURCE_CHARS = 20000;
  var MERMAID_MAX_SOURCE_LINES = 500;

  function post(payload) {
    try {
      if (window.Reader && typeof window.Reader.postMessage === 'function') {
        window.Reader.postMessage(JSON.stringify(payload));
      }
    } catch (e) {
      /* 桥不可用时保持静默：不因统计信息打断阅读 */
    }
  }

  function uiLabel(key, fallback) {
    if (appUi && Object.prototype.hasOwnProperty.call(appUi, key)) {
      var value = appUi[key];
      if (typeof value === 'string' && value) return value;
    }
    try {
      if (site && site.ui && typeof site.ui[key] === 'string' && site.ui[key]) {
        return site.ui[key];
      }
    } catch (e) {
      /* ignore unavailable site labels */
    }
    return fallback;
  }

  function uiFormat(key, fallback, params) {
    var text = uiLabel(key, fallback);
    if (params) {
      Object.keys(params).forEach(function (name) {
        text = text.split('{' + name + '}').join(String(params[name]));
      });
    }
    return text;
  }

  function applyStaticUi() {
    if (window.__PULLREAD_LANG__) {
      document.documentElement.lang = String(window.__PULLREAD_LANG__);
    }
    document.documentElement.style.setProperty(
      '--footnote-label',
      JSON.stringify(uiLabel('footnoteLabel', 'Footnotes'))
    );
    if (loading) loading.textContent = uiLabel('loading', 'Rendering…');
    var pager = document.getElementById('book-pager');
    if (pager) {
      pager.setAttribute(
        'aria-label',
        uiLabel('bookPagerLabel', 'Chapter navigation')
      );
    }
    var sidebar = document.getElementById('book-sidebar');
    if (sidebar) {
      sidebar.setAttribute('aria-label', uiLabel('tocLabel', 'Book contents'));
    }
    var edge = document.getElementById('book-edge');
    if (edge) {
      edge.setAttribute(
        'aria-label',
        uiLabel('openContents', 'Open contents')
      );
    }
  }

  function fail(message) {
    if (loading) loading.hidden = true;
    if (errorBox) {
      errorBox.hidden = false;
      errorBox.textContent =
        uiLabel('renderFailed', 'Render failed') + '\n\n' + message;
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
    var next = dark ? 'dark' : 'light';
    var changed =
      document.documentElement.getAttribute('data-theme') !== next;
    document.documentElement.setAttribute('data-theme', next);
    document.documentElement.style.colorScheme = next;
    var light = document.getElementById('hljs-light');
    var darkCss = document.getElementById('hljs-dark');
    if (light) light.disabled = dark;
    if (darkCss) darkCss.disabled = !dark;
    if (changed) rerenderMermaid();
  }

  function applyFontSize(px) {
    // 允许系统字号缩放与用户倍率叠加；最终限幅在 12–48px，避免极小/失控。
    var size = Math.max(12, Math.min(48, parseFloat(px) || 16));
    document.documentElement.style.setProperty('--reader-font-size', size + 'px');
  }

  var BODY_FONTS = {
    system:
      '-apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang SC", ' +
      '"Hiragino Sans GB", "Microsoft YaHei", "Noto Sans CJK SC", ' +
      '"Source Han Sans SC", Roboto, Helvetica, Arial, sans-serif',
    serif:
      'Georgia, "Noto Serif CJK SC", "Source Han Serif SC", "Songti SC", ' +
      '"STSong", SimSun, "Times New Roman", serif',
    sans:
      '"Helvetica Neue", Arial, "PingFang SC", "Microsoft YaHei", ' +
      '"Noto Sans CJK SC", "Source Han Sans SC", Roboto, sans-serif',
  };

  function applyFontFamily(key) {
    var family = BODY_FONTS[key] || BODY_FONTS.system;
    document.documentElement.style.setProperty('--reader-font-family', family);
  }

  function applyTextAlign(value) {
    var align = value === 'justify' ? 'justify' : 'left';
    document.documentElement.style.setProperty('--reader-text-align', align);
  }

  function applyParagraphSpacing(value) {
    var spacing = Math.max(0.4, Math.min(1.8, parseFloat(value) || 0.9));
    document.documentElement.style.setProperty(
      '--reader-paragraph-spacing',
      spacing.toFixed(2) + 'em'
    );
  }

  function applyParagraphIndent(value) {
    var indent = Math.max(0, Math.min(2.5, parseFloat(value) || 0));
    document.documentElement.style.setProperty(
      '--reader-paragraph-indent',
      indent.toFixed(2) + 'em'
    );
  }

  function applyTypography(options) {
    if (!options || typeof options !== 'object') return;
    if (options.fontFamily != null) applyFontFamily(options.fontFamily);
    if (options.align != null) applyTextAlign(options.align);
    if (options.paragraphSpacing != null) {
      applyParagraphSpacing(options.paragraphSpacing);
    }
    if (options.paragraphIndent != null) {
      applyParagraphIndent(options.paragraphIndent);
    }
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
  applyFontFamily(initialFontFamily);
  applyTextAlign(initialAlign);
  if (initialParagraphSpacing > 0) {
    applyParagraphSpacing(initialParagraphSpacing);
  }
  if (initialParagraphIndent >= 0) {
    applyParagraphIndent(initialParagraphIndent);
  }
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
        // 保留原始围栏源码；渲染成功前/失败后都显示源码，成功后由后处理替换。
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
      // 未收录语言同样保留围栏声明的语言 class，供左上角语言标签展示。
      return '<pre class="hljs"><code class="hljs' +
        (language ? ' language-' + escapeHtml(language) : '') + '">' +
        escapeHtml(str) + '</code></pre>';
    },
  });

  if (window.markdownitTaskLists) {
    // Do not enable `labelAfter`: markdown-it-task-lists 2.1.0 duplicates the
    // raw Markdown into an unparsed label for multi-line list items. Keeping
    // the default rendering leaves the inline tokens intact; CSS hangs the
    // checkbox in the margin.
    md.use(window.markdownitTaskLists, { enabled: false });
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

  // 远程图片统一走本地只读服务代理：服务端按 URL 读写离线图片缓存，
  // 离线时回放已缓存图片，缺失/失败返回 502 触发可重试占位。
  function remoteImageUrl(raw) {
    try {
      var base = repoBaseUrl || noteBaseUrl || location.href;
      var proxy = new URL('../img', base);
      proxy.searchParams.set('url', raw);
      return proxy.href;
    } catch (e) {
      return raw;
    }
  }

  function isProxyImageUrl(value) {
    try {
      var parsed = new URL(value);
      var base = new URL(repoBaseUrl || noteBaseUrl || location.href);
      return (
        parsed.origin === base.origin &&
        parsed.pathname.slice(-4) === '/img' &&
        parsed.searchParams.has('url')
      );
    } catch (e) {
      return false;
    }
  }

  function resolveResource(raw, proxyRemoteImage) {
    if (!raw) return raw;
    var value = String(raw).trim();
    if (!value) return value;
    if (/^https?:\/\//i.test(value)) {
      if (isProxyImageUrl(value)) return value;
      return proxyRemoteImage ? remoteImageUrl(value) : value;
    }
    if (/^(?:data:|blob:|[a-z][a-z0-9+.-]*:|#|\/\/)/i.test(value)) return value;
    try {
      if (value.charAt(0) === '/') {
        return new URL(value.replace(/^\/+/, ''), repoBaseUrl).href;
      }
      return new URL(value, noteBaseUrl).href;
    } catch (e) {
      return value;
    }
  }

  function resolveImageResource(raw) {
    return resolveResource(raw, true);
  }

  function resolveSrcset(raw) {
    if (!raw) return raw;
    return raw
      .split(',')
      .map(function (part) {
        var item = part.trim();
        if (!item) return item;
        var bits = item.split(/\s+/);
        bits[0] = resolveImageResource(bits[0]);
        return bits.join(' ');
      })
      .join(', ');
  }

  function rewriteMediaUrls(root) {
    root.querySelectorAll('img[src]').forEach(function (el) {
      el.setAttribute('src', resolveImageResource(el.getAttribute('src')));
      el.setAttribute('loading', 'lazy');
    });
    root.querySelectorAll('picture source[src]').forEach(function (el) {
      el.setAttribute('src', resolveImageResource(el.getAttribute('src')));
    });
    root.querySelectorAll('source[src]:not(picture source)').forEach(function (el) {
      el.setAttribute('src', resolveResource(el.getAttribute('src')));
    });
    root.querySelectorAll('source[srcset], img[srcset]').forEach(function (el) {
      el.setAttribute('srcset', resolveSrcset(el.getAttribute('srcset')));
    });
    root.querySelectorAll('video[src], audio[src], track[src]').forEach(function (el) {
      el.setAttribute('src', resolveResource(el.getAttribute('src')));
    });
    root.querySelectorAll('video[poster]').forEach(function (el) {
      el.setAttribute('poster', resolveImageResource(el.getAttribute('poster')));
    });
    root.querySelectorAll('image').forEach(function (el) {
      // SVG 的 xlink:href 是命名空间属性，CSS 的 [xlink\\:href] 选择器
      // 在 Chrome/WebView 里匹配不到，只能先取全部 <image> 再判断。
      if (el.hasAttribute('href')) {
        el.setAttribute('href', resolveImageResource(el.getAttribute('href')));
      }
      if (el.hasAttribute('xlink:href')) {
        el.setAttribute(
          'xlink:href',
          resolveImageResource(el.getAttribute('xlink:href'))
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
        placeholder.appendChild(
          document.createTextNode(
            uiLabel('embedContentPrefix', 'Embedded content: ')
          )
        );
        var link = document.createElement('a');
        link.href = src;
        link.rel = 'noopener noreferrer';
        link.textContent = host || src;
        placeholder.appendChild(link);
      } else {
        placeholder.textContent = uiLabel('embedContent', 'Embedded content');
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

  function mermaidSourceTooLarge(source) {
    if (source.length > MERMAID_MAX_SOURCE_CHARS) return true;
    var lines = 1;
    for (var i = 0; i < source.length; i++) {
      if (source.charCodeAt(i) === 10) {
        lines++;
        if (lines > MERMAID_MAX_SOURCE_LINES) return true;
      }
    }
    return false;
  }

  function markMermaidBlocks(root) {
    root.querySelectorAll('pre > code.language-mermaid').forEach(function (code) {
      var pre = code.parentElement;
      pre.classList.add('mermaid-source');
      if (mermaidSourceTooLarge(code.textContent || '')) {
        pre.classList.add('mermaid-too-large');
        pre.setAttribute(
          'data-tip',
          uiLabel(
            'mermaidTooLarge',
            'Mermaid diagram is too large to render; showing source'
          )
        );
      } else {
        pre.classList.remove('mermaid-too-large');
        pre.setAttribute(
          'data-tip',
          uiLabel('mermaidRendering', 'Rendering Mermaid diagram…')
        );
      }
    });
  }

  /* 代码块与 Mermaid 源码右上角的复制按钮：用包裹层定位，按钮不随
   * 代码横滚移动；点击经 Flutter 桥写系统剪贴板（WebView 内直接调用
   * navigator.clipboard 在部分系统 WebView 上不可用）。 */
  function decorateCodeCopy(root) {
    root.querySelectorAll('pre.hljs').forEach(function (pre) {
      var parent = pre.parentElement;
      if (parent && parent.classList.contains('code-copy-wrap')) return;
      var code = pre.querySelector('code');
      if (!code) return;
      var source = code.textContent || '';
      if (!source.trim()) return;
      var isMermaid = code.classList.contains('language-mermaid');
      var language = 'text';
      for (var i = 0; i < code.classList.length; i++) {
        var cls = code.classList[i];
        if (cls.indexOf('language-') === 0 && cls.length > 9) {
          language = cls.slice(9);
          break;
        }
      }
      var wrap = document.createElement('div');
      wrap.className = 'code-copy-wrap';
      pre.parentNode.insertBefore(wrap, pre);
      wrap.appendChild(pre);

      var lang = document.createElement('span');
      lang.className = 'code-lang';
      lang.textContent = language;
      wrap.appendChild(lang);

      var label = isMermaid
        ? uiLabel('copySource', 'Copy source')
        : uiLabel('copy', 'Copy');
      var button = document.createElement('button');
      button.type = 'button';
      button.className = 'code-copy';
      button.textContent = label;
      button.setAttribute(
        'aria-label',
        isMermaid
          ? uiLabel('copyMermaidSource', 'Copy Mermaid source')
          : uiLabel('copyCode', 'Copy code')
      );
      var resetTimer = null;
      button.addEventListener('click', function (event) {
        event.preventDefault();
        event.stopPropagation();
        post({ type: 'copy', text: source });
        button.textContent = uiLabel('copied', 'Copied');
        button.classList.add('copied');
        if (resetTimer) clearTimeout(resetTimer);
        resetTimer = setTimeout(function () {
          button.textContent = label;
          button.classList.remove('copied');
        }, 1600);
      });
      wrap.appendChild(button);
    });
  }

  /* 旧系统 WebView（如华为 WebView 12）没有 structuredClone / Object.hasOwn，
   * Mermaid 10 运行时会直接调用；在加载脚本前补齐，避免整包加载后报错。 */
  var mermaidPolyfillsReady = false;
  function ensureMermaidPolyfills() {
    if (mermaidPolyfillsReady) return;
    mermaidPolyfillsReady = true;
    if (!Object.hasOwn) {
      Object.hasOwn = function (obj, key) {
        return Object.prototype.hasOwnProperty.call(obj, key);
      };
    }
    var root = typeof globalThis !== 'undefined' ? globalThis : window;
    if (typeof root.structuredClone !== 'function') {
      root.structuredClone = function (value) {
        var seen = [];
        var copies = [];
        function clone(item) {
          if (item === null || typeof item !== 'object') return item;
          var index = seen.indexOf(item);
          if (index !== -1) return copies[index];
          var out;
          if (item instanceof Date) return new Date(item.getTime());
          if (item instanceof RegExp) {
            return new RegExp(item.source, item.flags);
          }
          if (Array.isArray(item)) {
            out = [];
          } else if (typeof Map !== 'undefined' && item instanceof Map) {
            out = new Map();
            seen.push(item);
            copies.push(out);
            item.forEach(function (v, k) {
              out.set(clone(k), clone(v));
            });
            return out;
          } else if (typeof Set !== 'undefined' && item instanceof Set) {
            out = new Set();
            seen.push(item);
            copies.push(out);
            item.forEach(function (v) {
              out.add(clone(v));
            });
            return out;
          } else {
            out = {};
          }
          seen.push(item);
          copies.push(out);
          if (Array.isArray(item)) {
            item.forEach(function (v, i) {
              out[i] = clone(v);
            });
          } else {
            Object.keys(item).forEach(function (key) {
              out[key] = clone(item[key]);
            });
          }
          return out;
        }
        return clone(value);
      };
    }
    if (!String.prototype.replaceAll) {
      String.prototype.replaceAll = function (search, replacement) {
        if (search instanceof RegExp) {
          if (!search.global) {
            throw new TypeError(
              'replaceAll must be called with a global RegExp'
            );
          }
          return this.replace(search, replacement);
        }
        return this.split(String(search)).join(String(replacement));
      };
    }
  }

  function ensureMermaid() {
    if (window.mermaid && typeof window.mermaid.render === 'function') {
      return Promise.resolve(window.mermaid);
    }
    if (mermaidLoad) return mermaidLoad;
    ensureMermaidPolyfills();
    mermaidLoad = new Promise(function (resolve, reject) {
      var script = document.createElement('script');
      script.src = new URL('vendor/mermaid.min.js', location.href).href;
      script.async = true;
      script.onload = function () {
        if (window.mermaid && typeof window.mermaid.render === 'function') {
          resolve(window.mermaid);
        } else {
          mermaidLoad = null;
          reject(
            new Error(
              uiLabel('mermaidNoRender', 'mermaid.js did not export render')
            )
          );
        }
      };
      script.onerror = function () {
        mermaidLoad = null;
        reject(
          new Error(
            uiLabel('mermaidLoadError', 'Could not load mermaid.js')
          )
        );
      };
      document.head.appendChild(script);
    });
    return mermaidLoad;
  }

  function configureMermaid(mermaid) {
    var dark = document.documentElement.getAttribute('data-theme') === 'dark';
    if (mermaidReadyTheme === dark) return;
    mermaid.initialize({
      startOnLoad: false,
      securityLevel: 'strict',
      suppressErrorRendering: true,
      theme: dark ? 'dark' : 'default',
    });
    mermaidReadyTheme = dark;
  }

  /* Mermaid 输出是 SVG + foreignObject（htmlLabels），需要 style 才能保留配色；
   * 这里仍经过 DOMPurify，并禁止脚本、表单与嵌入内容。
   * DOMPurify 3.5 的默认 HTML_INTEGRATION_POINTS 只有 annotation-xml，不把
   * SVG foreignObject 当作 HTML 集成点，会清空其中的标签文本；显式声明后
   * 内部 HTML 仍按 HTML 规则清洗，标签文字可正常保留。 */
  function mermaidSvgConfig() {
    return {
      USE_PROFILES: { html: true, svg: true, svgFilters: true },
      HTML_INTEGRATION_POINTS: { foreignobject: true },
      ADD_TAGS: ['style', 'foreignObject'],
      ADD_ATTR: [
        'dominant-baseline',
        'text-anchor',
        'xmlns',
        'xmlns:xlink',
        'xlink:href',
      ],
      FORBID_TAGS: [
        'script',
        'link',
        'meta',
        'base',
        'form',
        'object',
        'embed',
        'iframe',
        'input',
        'textarea',
        'button',
      ],
      FORBID_ATTR: ['srcdoc', 'formaction'],
      ALLOW_DATA_ATTR: false,
    };
  }

  function cleanupMermaidTemp(id) {
    ['d' + id, id].forEach(function (nodeId) {
      var node = document.getElementById(nodeId);
      if (node && !content.contains(node)) node.remove();
    });
  }

  function renderMermaidBlocks() {
    var allBlocks = content.querySelectorAll('pre.mermaid-source');
    if (!allBlocks.length) return Promise.resolve();
    content.querySelectorAll('.mermaid-diagram').forEach(function (node) {
      node.remove();
    });
    var preBlocks = [];
    allBlocks.forEach(function (pre) {
      pre.classList.remove('mermaid-rendered');
      if (pre.classList.contains('mermaid-too-large')) {
        pre.setAttribute(
          'data-tip',
          uiLabel(
            'mermaidTooLarge',
            'Mermaid diagram is too large to render; showing source'
          )
        );
        return;
      }
      preBlocks.push(pre);
      pre.setAttribute(
        'data-tip',
        uiLabel('mermaidRendering', 'Rendering Mermaid diagram…')
      );
    });
    if (!preBlocks.length) return Promise.resolve();
    var seq = ++mermaidSeq;
    return ensureMermaid()
      .then(function (mermaid) {
        if (seq !== mermaidSeq) return;
        configureMermaid(mermaid);
        var chain = Promise.resolve();
        preBlocks.forEach(function (pre, index) {
          chain = chain.then(function () {
            if (seq !== mermaidSeq || !pre.isConnected) return;
            var code = pre.querySelector('code.language-mermaid');
            if (!code) return;
            var source = code.textContent || '';
            var id = 'pullread-mermaid-' + seq + '-' + index;
            return Promise.resolve()
              .then(function () {
                // 先 parse 再 render：Mermaid 10 的 render 在语法错误时可能
                // 仍返回一张错误图；parse 抛错后走源码回退分支。
                if (typeof mermaid.parse === 'function') {
                  return mermaid.parse(source);
                }
              })
              .then(function () {
                return mermaid.render(id, source);
              })
              .then(function (result) {
                cleanupMermaidTemp(id);
                if (seq !== mermaidSeq || !pre.isConnected) return;
                var svg = result && result.svg ? String(result.svg) : '';
                if (!svg) throw new Error('empty mermaid svg');
                var clean = window.DOMPurify.sanitize(
                  svg,
                  mermaidSvgConfig()
                );
                var box = document.createElement('div');
                box.className = 'mermaid-diagram';
                box.setAttribute('role', 'img');
                box.setAttribute(
                  'aria-label',
                  uiLabel('mermaidDiagram', 'Mermaid diagram')
                );
                box.innerHTML = clean;
                pre.parentNode.insertBefore(box, pre);
                pre.classList.add('mermaid-rendered');
                pre.setAttribute('data-tip', '');
                if (result && typeof result.bindFunctions === 'function') {
                  try {
                    result.bindFunctions(box);
                  } catch (e) {
                    /* 交互绑定失败不影响静态图表 */
                  }
                }
                updateHeadingTops();
              })
              .catch(function () {
                cleanupMermaidTemp(id);
                if (seq !== mermaidSeq || !pre.isConnected) return;
                pre.classList.remove('mermaid-rendered');
                pre.setAttribute(
                  'data-tip',
                  uiLabel(
                    'mermaidRenderFailed',
                    'Mermaid diagram failed to render; showing source'
                  )
                );
              });
          });
        });
        return chain;
      })
      .catch(function () {
        if (seq !== mermaidSeq) return;
        content.querySelectorAll('pre.mermaid-source').forEach(function (pre) {
          pre.classList.remove('mermaid-rendered');
          pre.setAttribute(
            'data-tip',
            uiLabel(
              'mermaidLoadFailed',
              'Mermaid diagram failed to load; showing source'
            )
          );
        });
      });
  }

  function rerenderMermaid() {
    if (!window.mermaid || !content.querySelector('pre.mermaid-source')) {
      return;
    }
    renderMermaidBlocks().then(function () {
      updateHeadingTops();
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
      NOTE: uiLabel('alertNote', 'Note'),
      TIP: uiLabel('alertTip', 'Tip'),
      IMPORTANT: uiLabel('alertImportant', 'Important'),
      WARNING: uiLabel('alertWarning', 'Warning'),
      CAUTION: uiLabel('alertCaution', 'Caution'),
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

  /// 更新顶部/底部栏位在 WebView 内需要避让的高度。WebView 本身尺寸保持
  /// 不变，页面只调整内部 padding 并同步补偿 scrollY，避免 Android WebView
  /// 在尺寸变化时自动反向校正滚动位置。
  function setChromeInsets(top, bottom) {
    top = Number(top);
    bottom = Number(bottom);
    if (!isFinite(top) || top < 0) top = 0;
    if (!isFinite(bottom) || bottom < 0) bottom = 0;
    if (
      Math.abs(top - chromeInsetTop) < 0.5 &&
      Math.abs(bottom - chromeInsetBottom) < 0.5
    ) {
      return;
    }
    var oldTop = chromeInsetTop;
    var y = window.scrollY || window.pageYOffset || 0;
    chromeInsetTop = top;
    chromeInsetBottom = bottom;
    applyChromeInsetVariables();
    var deltaTop = top - oldTop;
    if (Math.abs(deltaTop) > 0.5) {
      window.scrollTo(0, Math.max(0, y + deltaTop));
    }
    lastViewportHeight = window.innerHeight || 0;
    lastDocHeight = document.documentElement.scrollHeight || 0;
    layoutMetricsInitialized = true;
    chromeDirectionSuppressedUntil = Date.now() + 180;
    lastScrollDirection = '';
    lastScrollY = window.scrollY || window.pageYOffset || 0;
    updateHeadingTops();
    hideSelectionToolbar();
  }

  function sendScroll(force) {
    if (!renderSettled) return;
    var doc = document.documentElement;
    var y = window.scrollY || window.pageYOffset || 0;
    var viewportHeight = window.innerHeight || 0;
    var docHeight = doc.scrollHeight || 0;
    var now = Date.now();
    if (!layoutMetricsInitialized) {
      layoutMetricsInitialized = true;
      lastViewportHeight = viewportHeight;
      lastDocHeight = docHeight;
    }
    var layoutChanged =
      viewportHeight !== lastViewportHeight || docHeight !== lastDocHeight;
    if (layoutChanged) {
      // 隐藏/显示栏位或内容重排会改变视口/文档高度，浏览器可能顺带调整
      // scrollY；这不是用户滚动，不能反过来切换栏位，否则会形成来回抖动
      // 的无限循环。先重置基准并在短时间内禁止上报方向。
      lastViewportHeight = viewportHeight;
      lastDocHeight = docHeight;
      chromeDirectionSuppressedUntil = now + 250;
      lastScrollDirection = '';
      lastScrollY = y;
    }
    var allowDirection = now >= chromeDirectionSuppressedUntil;
    var max = Math.max(0, docHeight - viewportHeight);
    var fraction = max > 0 ? Math.min(1, Math.max(0, y / max)) : 0;
    var direction = '';
    if (allowDirection) {
      direction = y > lastScrollY + 1
        ? 'down'
        : (y < lastScrollY - 1 ? 'up' : '');
    }
    var directionChanged = !!direction && direction !== lastScrollDirection;
    lastScrollY = y;
    if (!force && !directionChanged &&
        Math.abs(fraction - lastFraction) < 0.0008 && now - lastPostAt < 500) {
      return;
    }
    if (direction) lastScrollDirection = direction;
    lastFraction = fraction;
    lastPostAt = now;
    var payload = {
      type: 'scroll',
      fraction: fraction,
      heading: currentHeadingIndex(),
      manual: userInteracted && allowDirection,
      atBottom: max <= 1 || max - y <= 4,
    };
    if (direction) payload.direction = direction;
    if (siteMode && currentDoc) {
      payload.path = currentDoc.path || '';
      payload.route = currentDoc.route || '';
      payload.index = currentDoc.index;
    }
    post(payload);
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
        if (tag === 'SCRIPT' || tag === 'STYLE' ||
            tag === 'TEXTAREA' || tag === 'OPTION' || tag === 'CODE' ||
            tag === 'BUTTON') {
          return NodeFilter.FILTER_REJECT;
        }
        // front-matter 元信息与批注工具条不属于正文，文内查找不命中。
        if (parent.closest && parent.closest('.doc-meta, .annotation-toolbar')) {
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

  function isFindWordChar(ch) {
    return !!ch && /[A-Za-z0-9_]/.test(ch);
  }

  function findOccurrences(text, query, wholeWord) {
    var lower = text.toLowerCase();
    var needle = query.toLowerCase();
    if (!needle) return [];
    var out = [];
    var from = 0;
    var checkStart = isFindWordChar(needle.charAt(0));
    var checkEnd = isFindWordChar(needle.charAt(needle.length - 1));
    while (from <= lower.length - needle.length) {
      var at = lower.indexOf(needle, from);
      if (at === -1) break;
      var ok = true;
      if (wholeWord) {
        if (checkStart && at > 0 && isFindWordChar(text.charAt(at - 1))) {
          ok = false;
        }
        var next = at + needle.length;
        if (ok && checkEnd && next < text.length &&
            isFindWordChar(text.charAt(next))) {
          ok = false;
        }
      }
      if (ok) {
        out.push(at);
        from = at + needle.length;
      } else {
        from = at + 1;
      }
    }
    return out;
  }

  function highlightNode(node, query, wholeWord) {
    var text = node.nodeValue || '';
    var hits = findOccurrences(text, query, wholeWord);
    if (!hits.length) return false;
    var needleLength = query.length;
    var last = 0;
    var pieces = [];
    hits.forEach(function (at) {
      if (at > last) pieces.push(document.createTextNode(text.slice(last, at)));
      var mark = document.createElement('mark');
      mark.className = 'find-hit';
      mark.textContent = text.slice(at, at + needleLength);
      pieces.push(mark);
      last = at + needleLength;
    });
    if (last < text.length) pieces.push(document.createTextNode(text.slice(last)));
    var fragment = document.createDocumentFragment();
    pieces.forEach(function (piece) { fragment.appendChild(piece); });
    node.parentNode.replaceChild(fragment, node);
    return true;
  }

  function focusHit(index, scroll, wrap) {
    if (!findHits.length) return;
    if (index < 0 || index >= findHits.length) {
      if (wrap === false) return;
      index = ((index % findHits.length) + findHits.length) % findHits.length;
    }
    findHits.forEach(function (mark) { mark.classList.remove('current'); });
    findIndex = index;
    var mark = findHits[findIndex];
    mark.classList.add('current');
    if (scroll) mark.scrollIntoView({ block: 'center', behavior: 'smooth' });
    post({ type: 'findResult', total: findHits.length, index: findIndex + 1 });
  }

  function find(query, options) {
    clearFind();
    var q = (query || '').trim();
    if (!q) return;
    var opts = options || {};
    textNodesForFind().forEach(function (node) {
      highlightNode(node, q, opts.wholeWord === true);
    });
    findHits = Array.prototype.slice.call(content.querySelectorAll('mark.find-hit'));
    if (findHits.length) focusHit(0, true);
    else post({ type: 'findResult', total: 0, index: 0 });
  }

  function findNext(direction, wrap) {
    if (!findHits.length) return;
    focusHit(findIndex + (direction >= 0 ? 1 : -1), true, wrap);
  }

  /* ---------- 批注：选区捕获、工具条、高亮与重锚定 ---------- */

  var ANNOTATION_EXCLUDE_SELECTOR = [
    'script',
    'style',
    'textarea',
    'button',
    'input',
    'select',
    '.doc-meta',
    '.katex-mathml',
    '.code-copy',
    '.code-lang',
    '#book-sidebar',
    '#book-pager',
    '#book-backdrop',
    '.annotation-toolbar',
  ].join(',');

  var ANNOTATION_BLOCK_TAGS = {
    P: true,
    LI: true,
    H1: true,
    H2: true,
    H3: true,
    H4: true,
    H5: true,
    H6: true,
    BLOCKQUOTE: true,
    PRE: true,
    TD: true,
    TH: true,
    DT: true,
    DD: true,
    FIGCAPTION: true,
    SUMMARY: true,
    DIV: true,
  };

  function isAnnotationTextNode(node) {
    if (!node || node.nodeType !== 3 || !node.nodeValue) return false;
    var parent = node.parentElement;
    if (!parent || !content.contains(parent)) return false;
    if (parent.closest && parent.closest(ANNOTATION_EXCLUDE_SELECTOR)) {
      return false;
    }
    return true;
  }

  function annotationBlockOf(node) {
    var el = node && node.nodeType === 3 ? node.parentElement : node;
    var fallback = el;
    while (el && el !== content) {
      var tag = (el.tagName || '').toUpperCase();
      // 行内元素继续向上找块级容器；DIV 只在直接位于 content 下时才作为块，
      // 避免表格/代码包裹层里的 div 把正文切碎。
      if (
        ANNOTATION_BLOCK_TAGS[tag] &&
        (tag !== 'DIV' || el.parentElement === content)
      ) {
        return el;
      }
      el = el.parentElement;
    }
    var block = fallback || content;
    while (block && block.parentElement && block.parentElement !== content) {
      block = block.parentElement;
    }
    return block;
  }

  function annotationBlockPath(el) {
    var path = [];
    var node = el;
    while (node && node !== content) {
      var parent = node.parentElement;
      if (!parent) break;
      var index = 0;
      var sibling = node.previousElementSibling;
      while (sibling) {
        index += 1;
        sibling = sibling.previousElementSibling;
      }
      path.unshift(index);
      node = parent;
    }
    return path;
  }

  function buildAnnotationTextMap() {
    var walker = document.createTreeWalker(content, NodeFilter.SHOW_TEXT, null);
    var items = [];
    var parts = [];
    var offset = 0;
    var current;
    while ((current = walker.nextNode())) {
      if (!isAnnotationTextNode(current)) continue;
      var text = current.nodeValue || '';
      if (!text.length) continue;
      var block = annotationBlockOf(current);
      var blockPath = annotationBlockPath(block);
      var blockKey = blockPath.join('.');
      items.push({
        node: current,
        start: offset,
        end: offset + text.length,
        blockPath: blockPath,
        blockKey: blockKey,
        blockStart: 0,
      });
      parts.push(text);
      offset += text.length;
    }
    var blockStarts = Object.create(null);
    items.forEach(function (item) {
      if (blockStarts[item.blockKey] === undefined) {
        blockStarts[item.blockKey] = item.start;
      }
      item.blockStart = blockStarts[item.blockKey];
    });
    return { text: parts.join(''), items: items };
  }

  function collapsedRangeAt(container, offset) {
    try {
      var range = document.createRange();
      range.setStart(container, offset);
      range.collapse(true);
      return range;
    } catch (e) {
      return null;
    }
  }

  function annotationOffsetAt(map, container, offset) {
    if (container && container.nodeType === 3) {
      for (var i = 0; i < map.items.length; i++) {
        var item = map.items[i];
        if (item.node === container) {
          var len = item.node.nodeValue ? item.node.nodeValue.length : 0;
          return item.start + Math.max(0, Math.min(offset, len));
        }
      }
    }
    var boundary = collapsedRangeAt(container, offset);
    if (!boundary) return 0;
    var total = 0;
    for (var j = 0; j < map.items.length; j++) {
      var entry = map.items[j];
      var startRange = collapsedRangeAt(entry.node, 0);
      if (!startRange) continue;
      var cmpStart = boundary.compareBoundaryPoints(
        Range.START_TO_START,
        startRange
      );
      if (cmpStart <= 0) return total;
      var textLength = entry.node.nodeValue ? entry.node.nodeValue.length : 0;
      var endRange = collapsedRangeAt(entry.node, textLength);
      if (!endRange) continue;
      var cmpEnd = boundary.compareBoundaryPoints(
        Range.START_TO_START,
        endRange
      );
      if (cmpEnd >= 0) {
        total += textLength;
        continue;
      }
      return total;
    }
    return total;
  }

  function currentScrollFraction() {
    var doc = document.documentElement;
    var max = Math.max(0, doc.scrollHeight - window.innerHeight);
    var y = window.scrollY || window.pageYOffset || 0;
    return max > 0 ? Math.min(1, Math.max(0, y / max)) : 0;
  }

  function annotationSelectionInfo() {
    var selection = window.getSelection ? window.getSelection() : null;
    if (!selection || selection.rangeCount === 0 || selection.isCollapsed) {
      return null;
    }
    var range = selection.getRangeAt(0);
    if (!range || range.collapsed) return null;
    if (
      !content.contains(range.startContainer) ||
      !content.contains(range.endContainer)
    ) {
      return null;
    }
    var ancestor = range.commonAncestorContainer;
    if (
      ancestor &&
      ancestor.nodeType === 1 &&
      ancestor.closest &&
      ancestor.closest('.annotation-toolbar, #book-sidebar, #book-pager')
    ) {
      return null;
    }
    var map = buildAnnotationTextMap();
    if (!map.items.length) return null;
    var start = annotationOffsetAt(map, range.startContainer, range.startOffset);
    var end = annotationOffsetAt(map, range.endContainer, range.endOffset);
    if (end <= start || end - start > 4000) return null;
    var quote = map.text.slice(start, end);
    if (!quote.trim()) return null;
    var startItem = null;
    var endItem = null;
    for (var i = 0; i < map.items.length; i++) {
      var item = map.items[i];
      if (!startItem && item.end > start) startItem = item;
      if (item.end >= end) {
        endItem = item;
        break;
      }
    }
    if (!startItem) startItem = map.items[map.items.length - 1];
    if (!endItem) endItem = map.items[map.items.length - 1];
    if (!startItem || !endItem) return null;
    var headingIndex = currentHeadingIndex();
    var heading =
      headingIndex >= 0 && toc[headingIndex] ? toc[headingIndex].text || '' : '';
    return {
      quote: quote,
      prefix: map.text.slice(Math.max(0, start - 32), start),
      suffix: map.text.slice(end, Math.min(map.text.length, end + 32)),
      blockPath: startItem.blockPath,
      startOffset: start - startItem.blockStart,
      endOffset: end - endItem.blockStart,
      endBlockPath: endItem.blockPath,
      endBlockOffset: end - endItem.blockStart,
      heading: heading,
      headingIndex: headingIndex,
      fraction: currentScrollFraction(),
      start: start,
      end: end,
    };
  }

  function ensureSelectionToolbar() {
    if (selectionToolbar) return selectionToolbar;
    var bar = document.createElement('div');
    bar.id = 'annotation-toolbar';
    bar.className = 'annotation-toolbar';
    bar.hidden = true;
    bar.setAttribute('role', 'toolbar');
    bar.setAttribute(
      'aria-label',
      uiLabel('selectionActions', 'Selection actions')
    );
    var actions = [
      ['highlight', uiLabel('highlight', 'Highlight')],
      ['copy', uiLabel('copy', 'Copy')],
      ['annotate', uiLabel('note', 'Note')],
      ['translate', uiLabel('translate', 'Translate')],
    ];
    actions.forEach(function (pair) {
      var button = document.createElement('button');
      button.type = 'button';
      button.className = 'annotation-action';
      button.setAttribute('data-action', pair[0]);
      button.setAttribute(
        'aria-label',
        uiFormat('selectionActionLabel', '{action} selection', {
          action: pair[1],
        })
      );
      button.textContent = pair[1];
      button.addEventListener('mousedown', function (event) {
        event.preventDefault();
      });
      button.addEventListener(
        'touchstart',
        function (event) {
          event.preventDefault();
          lastToolbarTouch = Date.now();
          runSelectionAction(pair[0]);
        },
        { passive: false }
      );
      button.addEventListener('click', function (event) {
        event.preventDefault();
        if (Date.now() - lastToolbarTouch < 600) return;
        runSelectionAction(pair[0]);
      });
      bar.appendChild(button);
    });
    document.body.appendChild(bar);
    selectionToolbar = bar;
    return bar;
  }

  function hideSelectionToolbar() {
    if (selectionToolbar) selectionToolbar.hidden = true;
  }

  function clearSelectionState() {
    selectionInfo = null;
    hideSelectionToolbar();
  }

  function clearWindowSelection() {
    try {
      var selection = window.getSelection ? window.getSelection() : null;
      if (selection && selection.removeAllRanges) selection.removeAllRanges();
    } catch (e) {
      /* 选区清理失败不影响批注创建 */
    }
    clearSelectionState();
  }

  function setSelectionMenuMode(mode) {
    selectionMenuMode = mode === 'native' ? 'native' : 'docked';
    if (selectionMenuMode === 'native') {
      hideSelectionToolbar();
      return;
    }
    var selection = window.getSelection ? window.getSelection() : null;
    if (
      selection &&
      selection.rangeCount > 0 &&
      !selection.isCollapsed &&
      selectionInfo
    ) {
      showSelectionToolbarFor(selection.getRangeAt(0));
    }
  }

  function showSelectionToolbarFor(range) {
    if (selectionMenuMode === 'native') {
      hideSelectionToolbar();
      return;
    }
    var rect = range.getBoundingClientRect();
    if (!rect || (rect.width === 0 && rect.height === 0)) {
      hideSelectionToolbar();
      return;
    }
    var bar = ensureSelectionToolbar();
    bar.hidden = false;
    // 系统选区菜单会贴着选区弹出（Android ActionMode / iOS edit menu），
    // 这里把应用工具条停靠到选区的远端边缘，避免两个菜单重叠。
    var dockTop = rect.top + rect.height / 2 >= window.innerHeight / 2;
    bar.classList.toggle('annotation-toolbar-dock-top', dockTop);
    bar.classList.toggle('annotation-toolbar-dock-bottom', !dockTop);
    bar.style.left = '';
    bar.style.top = '';
    bar.style.bottom = '';
  }

  function scheduleSelectionUpdate(delay) {
    if (selectionTimer) clearTimeout(selectionTimer);
    selectionTimer = setTimeout(function () {
      selectionTimer = null;
      var selection = window.getSelection ? window.getSelection() : null;
      if (
        !selection ||
        selection.rangeCount === 0 ||
        selection.isCollapsed ||
        !String(selection).trim()
      ) {
        clearSelectionState();
        return;
      }
      var info = annotationSelectionInfo();
      if (!info) {
        clearSelectionState();
        return;
      }
      selectionInfo = info;
      if (selectionMenuMode === 'native') {
        hideSelectionToolbar();
      } else {
        showSelectionToolbarFor(selection.getRangeAt(0));
      }
    }, delay == null ? 120 : delay);
  }

  function runCurrentSelectionAction(action) {
    if (
      action !== 'highlight' &&
      action !== 'annotate' &&
      action !== 'translate' &&
      action !== 'copy'
    ) {
      return false;
    }
    var selection = window.getSelection ? window.getSelection() : null;
    if (
      !selection ||
      selection.rangeCount === 0 ||
      selection.isCollapsed ||
      !String(selection).trim()
    ) {
      return false;
    }
    var info = annotationSelectionInfo();
    if (!info) return false;
    selectionInfo = info;
    runSelectionAction(action);
    return true;
  }

  function runSelectionAction(action) {
    var info = selectionInfo;
    if (!info) return;
    hideSelectionToolbar();
    if (action === 'copy') {
      post({ type: 'copy', text: info.quote });
      clearWindowSelection();
      return;
    }
    post({
      type: 'selectionAction',
      action: action,
      selection: {
        quote: info.quote,
        prefix: info.prefix,
        suffix: info.suffix,
        blockPath: info.blockPath,
        startOffset: info.startOffset,
        endOffset: info.endOffset,
        endBlockPath: info.endBlockPath,
        endBlockOffset: info.endBlockOffset,
        heading: info.heading,
        headingIndex: info.headingIndex,
        fraction: info.fraction,
      },
    });
    clearWindowSelection();
  }

  function clearAnnotationHighlights() {
    var marks = content.querySelectorAll('mark.annotation-hit');
    var parents = [];
    Array.prototype.forEach.call(marks, function (mark) {
      var parent = mark.parentNode;
      if (!parent) return;
      while (mark.firstChild) {
        parent.insertBefore(mark.firstChild, mark);
      }
      parent.removeChild(mark);
      parents.push(parent);
    });
    parents.forEach(function (parent) {
      try {
        parent.normalize();
      } catch (e) {
        /* 忽略结构异常节点 */
      }
    });
  }

  function validAnnotationColor(value) {
    return value === 'green' ||
      value === 'blue' ||
      value === 'pink' ||
      value === 'yellow'
      ? value
      : 'yellow';
  }

  function resolveAnnotationBlock(map, blockPath) {
    if (!Array.isArray(blockPath) || !blockPath.length) return null;
    var el = content;
    for (var i = 0; i < blockPath.length; i++) {
      var index = parseInt(blockPath[i], 10);
      if (!(index >= 0) || !el.children || index >= el.children.length) {
        return null;
      }
      el = el.children[index];
    }
    if (!el || el === content) return null;
    var key = blockPath.join('.');
    var items = [];
    for (var j = 0; j < map.items.length; j++) {
      if (map.items[j].blockKey === key) items.push(map.items[j]);
    }
    if (!items.length) return null;
    return {
      start: items[0].start,
      end: items[items.length - 1].end,
      items: items,
    };
  }

  function locateAnnotation(annotation, map) {
    var quote = typeof annotation.quote === 'string' ? annotation.quote : '';
    var text = map.text;
    if (!quote || !text) return null;
    var length = quote.length;

    // 1. 原块路径 + 偏移仍精确命中（正文未变时最稳定）。
    var hintBlock = resolveAnnotationBlock(map, annotation.blockPath);
    var hintStart = -1;
    if (hintBlock) {
      hintStart = hintBlock.start + (parseInt(annotation.startOffset, 10) || 0);
      if (
        hintStart >= 0 &&
        hintStart + length <= text.length &&
        text.slice(hintStart, hintStart + length) === quote
      ) {
        return { start: hintStart, end: hintStart + length };
      }
    }

    // 2. 精确引文全局搜索，用前后缀、块位置与偏移邻近度打分。
    var prefix = typeof annotation.prefix === 'string' ? annotation.prefix : '';
    var suffix = typeof annotation.suffix === 'string' ? annotation.suffix : '';
    var preferred = hintBlock
      ? hintBlock.start + (parseInt(annotation.startOffset, 10) || 0)
      : parseInt(annotation.start, 10);
    if (!isFinite(preferred) || preferred < 0) preferred = -1;
    var best = null;
    var bestScore = -1;
    var at = text.indexOf(quote);
    while (at !== -1) {
      var score = 0;
      if (prefix) {
        var head = prefix.slice(-Math.min(12, prefix.length));
        if (at >= head.length && text.slice(at - head.length, at) === head) {
          score += head.length === prefix.length ? 4 : 2;
        }
      }
      if (suffix) {
        var tail = suffix.slice(0, Math.min(12, suffix.length));
        if (
          tail &&
          text.slice(at + length, at + length + tail.length) === tail
        ) {
          score += tail.length === suffix.length ? 4 : 2;
        }
      }
      if (
        hintBlock &&
        at >= hintBlock.start &&
        at + length <= hintBlock.end
      ) {
        score += 1;
      }
      if (preferred >= 0) {
        var delta = Math.abs(at - preferred);
        if (delta <= 24) score += 2;
        else if (delta <= 200) score += 1;
      }
      if (score > bestScore) {
        bestScore = score;
        best = { start: at, end: at + length };
      }
      at = text.indexOf(quote, at + Math.max(1, length));
    }
    if (best) return best;

    // 3. 正文有轻微改动：用前后缀夹出中间变化段。
    if (prefix.length >= 6) {
      var pAt = text.lastIndexOf(prefix);
      while (pAt !== -1) {
        var afterPrefix = pAt + prefix.length;
        if (suffix.length >= 4) {
          var sAt = text.indexOf(suffix, afterPrefix);
          if (sAt !== -1 && sAt - afterPrefix <= Math.max(80, length * 2)) {
            if (sAt > afterPrefix) {
              return { start: afterPrefix, end: sAt };
            }
            break;
          }
        }
        pAt = pAt > 0 ? text.lastIndexOf(prefix, pAt - 1) : -1;
      }
    }
    if (suffix.length >= 6) {
      var suffixAt = text.indexOf(suffix);
      if (suffixAt >= 1) {
        var start = Math.max(0, suffixAt - Math.min(length, suffixAt));
        if (suffixAt > start) return { start: start, end: suffixAt };
      }
    }
    return null;
  }

  function wrapAnnotatedTextNode(node, intervals) {
    var text = node.nodeValue || '';
    if (!text) return;
    intervals.sort(function (a, b) {
      return a.start - b.start || b.end - a.end;
    });
    var points = [0, text.length];
    intervals.forEach(function (interval) {
      points.push(Math.max(0, Math.min(text.length, interval.start)));
      points.push(Math.max(0, Math.min(text.length, interval.end)));
    });
    points.sort(function (a, b) {
      return a - b;
    });
    var unique = [];
    points.forEach(function (point) {
      if (!unique.length || unique[unique.length - 1] !== point) {
        unique.push(point);
      }
    });
    var fragment = document.createDocumentFragment();
    for (var i = 0; i + 1 < unique.length; i++) {
      var from = unique[i];
      var to = unique[i + 1];
      if (to <= from) continue;
      var segment = text.slice(from, to);
      var owners = intervals.filter(function (interval) {
        return interval.start <= from && interval.end >= to;
      });
      if (!owners.length) {
        fragment.appendChild(document.createTextNode(segment));
        continue;
      }
      var mark = document.createElement('mark');
      mark.className =
        'annotation-hit color-' + validAnnotationColor(owners[0].color);
      mark.setAttribute(
        'data-annotation-ids',
        owners
          .map(function (owner) {
            return owner.id;
          })
          .join(' ')
      );
      mark.setAttribute('data-annotation-id', owners[0].id);
      mark.textContent = segment;
      fragment.appendChild(mark);
    }
    if (node.parentNode) node.parentNode.replaceChild(fragment, node);
  }

  function currentAnnotationPath() {
    if (currentDoc) {
      return currentDoc.path || currentDoc.notePath || '';
    }
    return siteMode ? '' : notePath;
  }

  function applyAnnotations(report) {
    clearAnnotationHighlights();
    if (!annotations.length) {
      if (report) {
        post({
          type: 'annotationsAnchored',
          anchored: [],
          missing: [],
          total: 0,
        });
      }
      return;
    }
    var path = currentAnnotationPath();
    if (annotationsPath && path && annotationsPath !== path) {
      // 当前 WebView 还在展示上一章/过渡态，等 Flutter 下发对应批注。
      return;
    }
    var map = buildAnnotationTextMap();
    var located = [];
    var missing = [];
    annotations.forEach(function (annotation) {
      var range = locateAnnotation(annotation, map);
      if (range) located.push({ ann: annotation, start: range.start, end: range.end });
      else missing.push(annotation.id);
    });
    var intervalsByNode = new Map();
    located.forEach(function (entry) {
      for (var i = 0; i < map.items.length; i++) {
        var item = map.items[i];
        if (item.end <= entry.start) continue;
        if (item.start >= entry.end) break;
        var localStart = Math.max(entry.start, item.start) - item.start;
        var localEnd = Math.min(entry.end, item.end) - item.start;
        if (localEnd <= localStart) continue;
        var list = intervalsByNode.get(item.node);
        if (!list) {
          list = [];
          intervalsByNode.set(item.node, list);
        }
        list.push({
          start: localStart,
          end: localEnd,
          id: entry.ann.id,
          color: validAnnotationColor(entry.ann.color),
        });
      }
    });
    intervalsByNode.forEach(function (intervals, node) {
      wrapAnnotatedTextNode(node, intervals);
    });
    if (report) {
      post({
        type: 'annotationsAnchored',
        anchored: located.map(function (entry) {
          return entry.ann.id;
        }),
        missing: missing,
        total: annotations.length,
      });
    }
  }

  function setAnnotations(list, path) {
    annotations = [];
    if (Array.isArray(list)) {
      list.forEach(function (raw) {
        if (!raw || typeof raw !== 'object') return;
        if (typeof raw.id !== 'string' || !raw.id) return;
        if (typeof raw.quote !== 'string' || !raw.quote) return;
        annotations.push(raw);
      });
    }
    annotationsPath = typeof path === 'string' ? path : '';
    applyAnnotations(true);
  }

  function scrollToAnnotation(id) {
    if (!id) return false;
    var marks = content.querySelectorAll('mark.annotation-hit');
    var target = String(id);
    for (var i = 0; i < marks.length; i++) {
      var ids = (marks[i].getAttribute('data-annotation-ids') || '')
        .split(/\s+/);
      if (ids.indexOf(target) !== -1) {
        // 批注定位是明确目标，取消首屏自动恢复，避免稍后被冲回旧位置。
        if (restoreTimer) {
          clearTimeout(restoreTimer);
          restoreTimer = null;
        }
        userInteracted = true;
        marks[i].scrollIntoView({ block: 'center', behavior: 'smooth' });
        return true;
      }
    }
    return false;
  }

  function currentVisibleExcerpt(maxLength) {
    var limit = parseInt(maxLength, 10) || 100;
    var map = buildAnnotationTextMap();
    if (!map.items.length) return '';
    var probeY = Math.min(window.innerHeight * 0.35, 240);
    var chosen = map.items[map.items.length - 1];
    for (var i = 0; i < map.items.length; i++) {
      var item = map.items[i];
      var range = document.createRange();
      try {
        range.selectNodeContents(item.node);
      } catch (e) {
        continue;
      }
      var rect = range.getBoundingClientRect();
      if (rect.bottom >= probeY) {
        chosen = item;
        break;
      }
    }
    var text = map.text
      .slice(chosen.start, chosen.start + limit + 24)
      .replace(/\s+/g, ' ')
      .trim();
    if (text.length > limit) {
      text = text.slice(0, limit).trim() + '…';
    }
    return text;
  }

  function requestBookmarkExcerpt(requestId) {
    post({
      type: 'bookmarkExcerpt',
      requestId: requestId == null ? '' : String(requestId),
      excerpt: currentVisibleExcerpt(100),
    });
  }

  function onAnnotationSelectionChange() {
    scheduleSelectionUpdate(120);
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

  function clearFootnoteHighlight() {
    if (footnoteTarget && footnoteTarget.classList) {
      footnoteTarget.classList.remove('footnote-target');
    }
    footnoteTarget = null;
  }

  function hideFootnoteReturn() {
    footnoteReturnId = '';
    if (footnoteReturnButton) footnoteReturnButton.hidden = true;
  }

  function ensureFootnoteReturnButton() {
    if (footnoteReturnButton) return footnoteReturnButton;
    var button = document.createElement('button');
    button.type = 'button';
    button.className = 'footnote-return';
    button.textContent = uiLabel('returnToReference', '↩ Back to reference');
    button.setAttribute(
      'aria-label',
      uiLabel('returnToReferenceLabel', 'Return to footnote reference')
    );
    button.hidden = true;
    button.addEventListener('mousedown', function (event) {
      event.preventDefault();
    });
    button.addEventListener('click', function (event) {
      event.preventDefault();
      if (!footnoteReturnId) return;
      var origin =
        document.getElementById(footnoteReturnId) ||
        document.getElementsByName(footnoteReturnId)[0];
      clearFootnoteHighlight();
      hideFootnoteReturn();
      if (origin) {
        origin.scrollIntoView({ block: 'center', behavior: 'smooth' });
        origin.classList.add('footnote-target');
        footnoteTarget = origin;
        setTimeout(clearFootnoteHighlight, 1800);
      }
    });
    document.body.appendChild(button);
    footnoteReturnButton = button;
    return button;
  }

  function handleFootnoteLink(anchor, href) {
    var targetId = decodeHash(href.slice(1));
    var target =
      document.getElementById(targetId) ||
      document.getElementsByName(targetId)[0];
    if (!target) {
      scrollToId(targetId);
      return;
    }
    clearFootnoteHighlight();
    target.scrollIntoView({ block: 'center', behavior: 'smooth' });
    target.classList.add('footnote-target');
    footnoteTarget = target;
    var isBack =
      anchor.classList &&
      anchor.classList.contains('footnote-backref');
    if (isBack) {
      hideFootnoteReturn();
      return;
    }
    var ref = anchor.closest ? anchor.closest('.footnote-ref') : null;
    if (!ref) ref = anchor;
    if (!ref.id) {
      ref.id = 'fnref-origin-' + Date.now() + '-' + Math.floor(Math.random() * 1000);
    }
    footnoteReturnId = ref.id;
    var button = ensureFootnoteReturnButton();
    button.hidden = false;
  }

  function isContentTapTarget(event, target) {
    if (event.defaultPrevented || sidebarOpen) return false;
    if (event.button !== undefined && event.button !== 0) return false;
    if (!target || !target.closest) return false;
    if (
      target.closest(
        'a, button, input, textarea, select, label, summary, video, ' +
          'audio, iframe, [role="button"], [contenteditable="true"], ' +
          '.annotation-toolbar, #book-sidebar, #book-pager, #book-edge, ' +
          '#book-backdrop, #loading, #error'
      )
    ) {
      return false;
    }
    if (selectionToolbar && !selectionToolbar.hidden) return false;
    try {
      if (window.getSelection && window.getSelection().toString().trim()) {
        return false;
      }
    } catch (e) {
      /* ignore selection API failures */
    }
    return true;
  }

  function onDocumentClick(event) {
    var hit = event.target && event.target.closest
      ? event.target.closest('mark.annotation-hit')
      : null;
    if (hit) {
      event.preventDefault();
      event.stopPropagation();
      var primary = hit.getAttribute('data-annotation-id') || '';
      var idList = (hit.getAttribute('data-annotation-ids') || primary)
        .split(/\s+/)
        .filter(function (id) {
          return !!id;
        });
      if (!primary && idList.length) primary = idList[0];
      if (primary) {
        post({ type: 'annotationTap', id: primary, ids: idList });
      }
      return;
    }
    var image = event.target && event.target.closest
      ? event.target.closest('img')
      : null;
    if (
      image &&
      content.contains(image) &&
      !image.classList.contains('image-error')
    ) {
      var imageSrc = image.currentSrc || image.src || '';
      if (imageSrc) {
        event.preventDefault();
        event.stopPropagation();
        var imageSources = [];
        content.querySelectorAll('img').forEach(function (el) {
          if (el.classList.contains('image-error')) return;
          var s = el.currentSrc || el.src || '';
          if (s && imageSources.indexOf(s) === -1) imageSources.push(s);
        });
        if (imageSources.length === 0) imageSources.push(imageSrc);
        post({
          type: 'imageTap',
          src: imageSrc,
          alt: image.alt || '',
          sources: imageSources,
        });
      }
      return;
    }
    var target = event.target;
    var anchor = target && target.closest
      ? target.closest('a[href]')
      : null;
    if (!anchor) {
      if (isContentTapTarget(event, target)) {
        post({ type: 'contentTap' });
      }
      return;
    }
    if (anchor.closest && anchor.closest('#book-sidebar, #book-pager')) {
      return;
    }
    var href = anchor.getAttribute('href') || '';
    if (!href) return;
    if (href.charAt(0) === '#') {
      event.preventDefault();
      if (
        anchor.closest &&
        anchor.closest('.footnote-ref, .footnotes')
      ) {
        handleFootnoteLink(anchor, href);
        return;
      }
      if (siteMode && href.indexOf('#/') === 0) {
        var parsed = parseBookHash(href);
        if (parsed) navigateTo(parsed.route, parsed.anchor || '');
      } else {
        scrollToId(href.slice(1));
      }
      return;
    }
    if (siteMode) {
      if (/^(?:[a-z][a-z0-9+.-]*:|\/\/)/i.test(href)) {
        event.preventDefault();
        post({ type: 'link', href: href });
        return;
      }
      event.preventDefault();
      var basePath = currentDoc ? currentDoc.path || '' : '';
      var repoPath = resolveRepoPath(href, basePath);
      var page = findLinkedPage(repoPath, href);
      if (page) {
        var hashIndex = href.indexOf('#');
        var anchorId = hashIndex >= 0
          ? decodeHash(href.slice(hashIndex + 1))
          : '';
        navigateTo(page.route || '', anchorId);
        return;
      }
      var rawHashIndex = href.indexOf('#');
      var hashPart = rawHashIndex >= 0 ? href.slice(rawHashIndex) : '';
      post({
        type: 'link',
        href: '/' + repoPath + hashPart,
      });
      return;
    }
    event.preventDefault();
    post({ type: 'link', href: href });
  }

  /* ---------- 朗读正文提取 ---------- */

  function splitSpeechChunks(text) {
    var maxLen = 600;
    var clean = String(text || '').replace(/\s+/g, ' ').trim();
    if (!clean) return [];
    if (clean.length <= maxLen) return [clean];
    var sentences = [];
    var start = 0;
    var breaks = '。！？；.!?;';
    var closers = '”’"\')）】」』';
    for (var i = 0; i < clean.length; i++) {
      if (breaks.indexOf(clean.charAt(i)) === -1) continue;
      var end = i + 1;
      while (end < clean.length && closers.indexOf(clean.charAt(end)) !== -1) {
        end += 1;
      }
      var sentence = clean.slice(start, end).trim();
      if (sentence) sentences.push(sentence);
      start = end;
      i = end - 1;
    }
    if (start < clean.length) {
      var tail = clean.slice(start).trim();
      if (tail) sentences.push(tail);
    }
    var chunks = [];
    var buffer = '';
    function flush() {
      if (!buffer) return;
      chunks.push(buffer);
      buffer = '';
    }
    function pushLong(sentence) {
      var rest = sentence;
      while (rest.length > maxLen) {
        var cut = rest.lastIndexOf(' ', maxLen);
        if (cut < Math.floor(maxLen * 0.4)) cut = maxLen;
        chunks.push(rest.slice(0, cut).trim());
        rest = rest.slice(cut).trim();
      }
      if (rest) buffer = buffer ? buffer + ' ' + rest : rest;
    }
    sentences.forEach(function (sentence) {
      if (!sentence) return;
      if (sentence.length > maxLen) {
        flush();
        pushLong(sentence);
        flush();
        return;
      }
      if (buffer && buffer.length + 1 + sentence.length > maxLen) flush();
      buffer = buffer ? buffer + ' ' + sentence : sentence;
    });
    flush();
    return chunks;
  }

  function collectSpeechSegments() {
    speechTargets = [];
    var out = [];
    if (!content) return out;
    var skipSelector =
      'pre, .code-copy-wrap, .mermaid-diagram, .mermaid-source, ' +
      '.doc-meta, button, script, style, svg, .footnotes, .image-offline';
    var blockSelector = 'h1,h2,h3,h4,h5,h6,p,li,td,th,figcaption,dt';
    function emit(el, text) {
      var clean = String(text || '').replace(/\s+/g, ' ').trim();
      if (!clean) return;
      splitSpeechChunks(clean).forEach(function (chunk) {
        out.push(chunk);
        speechTargets.push(el);
      });
    }
    function walk(container) {
      var buffer = '';
      function flush() {
        var text = buffer;
        buffer = '';
        emit(container, text);
      }
      Array.prototype.forEach.call(container.childNodes, function (node) {
        if (node.nodeType === 3) {
          buffer += ' ' + node.nodeValue;
          return;
        }
        if (node.nodeType !== 1) return;
        var el = node;
        if (el.matches && el.matches(skipSelector)) return;
        if (el.matches && el.matches(blockSelector)) {
          flush();
          if (el.querySelector(blockSelector)) {
            walk(el);
          } else if (!el.getClientRects || el.getClientRects().length > 0) {
            emit(el, el.innerText || el.textContent || '');
          }
          return;
        }
        if (el.querySelector && el.querySelector(blockSelector)) {
          flush();
          walk(el);
          return;
        }
        buffer += ' ' + (el.innerText || el.textContent || '');
      });
      flush();
    }
    walk(content);
    return out;
  }

  function focusSpeechSegment(index) {
    var i = parseInt(index, 10);
    if (isNaN(i) || i < 0) return false;
    var target = speechTargets[i];
    if (!target) return false;
    var previous = content ? content.querySelector('.tts-active') : null;
    if (previous && previous !== target) previous.classList.remove('tts-active');
    target.classList.add('tts-active');
    try {
      target.scrollIntoView({ block: 'center', behavior: 'smooth' });
    } catch (e) {
      target.scrollIntoView();
    }
    return true;
  }

  function clearSpeechHighlight() {
    if (!content) return;
    content.querySelectorAll('.tts-active').forEach(function (el) {
      el.classList.remove('tts-active');
    });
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

  /* ---------- Pages 模式：书站路由、侧栏、搜索、上下章 ---------- */

  function el(tag, className, text) {
    var node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined && text !== null) node.textContent = text;
    return node;
  }

  function encodeRoute(route) {
    if (!route) return '';
    return String(route)
      .split('/')
      .map(function (segment) {
        return encodeURIComponent(segment);
      })
      .join('/');
  }

  function routeHash(route, anchor) {
    return '#/' + encodeRoute(route || '') +
      (anchor ? '?id=' + encodeURIComponent(anchor) : '');
  }

  function parseBookHash(hash) {
    if (!hash || hash.indexOf('#/') !== 0) return null;
    var rest = hash.slice(2);
    var queryIndex = rest.indexOf('?');
    var routePart = queryIndex >= 0 ? rest.slice(0, queryIndex) : rest;
    var query = new URLSearchParams(
      queryIndex >= 0 ? rest.slice(queryIndex + 1) : ''
    );
    var route = routePart
      .split('/')
      .map(function (segment) {
        try {
          return decodeURIComponent(segment);
        } catch (e) {
          return segment;
        }
      })
      .join('/');
    while (route.charAt(0) === '/') route = route.slice(1);
    while (route.length && route.charAt(route.length - 1) === '/') {
      route = route.slice(0, -1);
    }
    return { route: route, anchor: query.get('id') || '' };
  }

  function applyBookAlias(route) {
    var raw = route == null ? '' : String(route);
    while (raw.charAt(0) === '/') raw = raw.slice(1);
    while (raw.length && raw.charAt(raw.length - 1) === '/') {
      raw = raw.slice(0, -1);
    }
    var aliases = site && site.aliases;
    if (!aliases || typeof aliases !== 'object') return raw;
    var probe = raw ? '/' + raw : '/';
    var hit = null;
    if (Object.prototype.hasOwnProperty.call(aliases, probe)) {
      hit = aliases[probe];
    } else if (Object.prototype.hasOwnProperty.call(aliases, raw)) {
      hit = aliases[raw];
    } else {
      var keys = Object.keys(aliases);
      for (var i = 0; i < keys.length; i++) {
        var key = keys[i];
        if (key.indexOf('*') < 0) continue;
        var pattern = '^' + key.replace(/[.+?^${}()|[\]\\]/g, '\\$&')
          .replace(/\*/g, '(.*)') + '$';
        var match = new RegExp(pattern).exec(probe) ||
          new RegExp(pattern).exec(raw);
        if (!match) continue;
        hit = String(aliases[key] || '');
        for (var g = 1; g < match.length; g++) {
          hit = hit.split('$' + g).join(match[g] || '');
        }
        break;
      }
    }
    if (hit === null || hit === undefined) return raw;
    hit = String(hit);
    while (hit.charAt(0) === '/') hit = hit.slice(1);
    while (hit.length && hit.charAt(hit.length - 1) === '/') {
      hit = hit.slice(0, -1);
    }
    return hit;
  }

  function findPageByRoute(route) {
    var raw = applyBookAlias(route);
    if (raw === '') {
      if (pageByRoute['']) return pageByRoute[''];
      return bookPages.length ? bookPages[0] : null;
    }
    if (pageByRoute[raw]) return pageByRoute[raw];
    var withoutExt = raw.replace(/\.(?:md|markdown|mdx)$/i, '');
    if (withoutExt !== raw && pageByRoute[withoutExt]) {
      return pageByRoute[withoutExt];
    }
    var lower = withoutExt.toLowerCase();
    if (lower === 'readme' || lower === 'index') {
      if (pageByRoute['']) return pageByRoute[''];
    }
    for (var i = 0; i < bookPages.length; i++) {
      var page = bookPages[i];
      if (String(page.route || '').toLowerCase() === lower) return page;
    }
    // 自定义 docsify homepage 占用空路由 `#/`，其原路径路由仍应可访问。
    var base = site && site.contentBasePath
      ? String(site.contentBasePath).replace(/\\/g, '/').replace(/^\/+|\/+$/g, '')
      : '';
    var root = site && site.rootPath
      ? String(site.rootPath).replace(/\\/g, '/').replace(/^\/+|\/+$/g, '')
      : '';
    for (var k = 0; k < bookPages.length; k++) {
      var candidate = bookPages[k];
      var path = String(candidate.path || '').replace(/\\/g, '/');
      if (base && path.indexOf(base + '/') === 0) {
        path = path.slice(base.length + 1);
      } else if (root && path.indexOf(root + '/') === 0) {
        path = path.slice(root.length + 1);
      }
      path = path
        .replace(/^\/+/, '')
        .replace(/\.(?:md|markdown|mdx)$/i, '')
        .toLowerCase();
      if (path && path === lower) return candidate;
    }
    return null;
  }

  function resolveRepoPath(href, basePath) {
    var pathPart = String(href || '').split('#')[0].split('?')[0];
    if (!pathPart) return '';
    var decoded;
    try {
      decoded = decodeURIComponent(pathPart);
    } catch (e) {
      decoded = pathPart;
    }
    decoded = decoded.replace(/\\/g, '/');
    var segments = [];
    if (decoded.charAt(0) !== '/') {
      var base = String(basePath || '');
      var slash = base.lastIndexOf('/');
      if (slash > 0) segments = base.slice(0, slash).split('/');
    }
    decoded.replace(/^\/+/, '').split('/').forEach(function (part) {
      if (!part || part === '.') return;
      if (part === '..') {
        if (segments.length) segments.pop();
        return;
      }
      segments.push(part);
    });
    return segments.join('/');
  }

  function findLinkedPage(repoPath, rawHref) {
    if (!repoPath) return null;
    var pathOnly = String(rawHref || '').split('#')[0].split('?')[0];
    var hadTrailingSlash = /\/$/.test(pathOnly);
    var keys = [repoPath];
    if (!/\.(?:md|markdown|mdx)$/i.test(repoPath)) {
      keys.push(repoPath + '.md', repoPath + '.markdown', repoPath + '.mdx');
      if (hadTrailingSlash || !/\.[a-z0-9]+$/i.test(repoPath)) {
        keys.push(
          repoPath + '/README.md',
          repoPath + '/index.md',
          repoPath + '/readme.md'
        );
      }
    }
    for (var i = 0; i < keys.length; i++) {
      if (pageByPath[keys[i]]) return pageByPath[keys[i]];
    }
    var lowered = Object.create(null);
    keys.forEach(function (key) {
      lowered[key.toLowerCase()] = true;
    });
    for (var j = 0; j < bookPages.length; j++) {
      var page = bookPages[j];
      if (lowered[String(page.path || '').toLowerCase()]) return page;
    }
    return null;
  }

  function buildBookSidebar() {
    var sidebar = document.getElementById('book-sidebar');
    if (!sidebar || !site) return;
    sidebar.innerHTML = '';

    var head = el('div', 'book-sidebar-head');
    var titleBox = el('div', 'book-sidebar-title');
    titleBox.appendChild(el('div', 'book-sidebar-name', site.title || ''));
    titleBox.appendChild(
      el(
        'div',
        'book-sidebar-meta',
        uiFormat('bookPages', '{count} pages', { count: bookPages.length })
      )
    );
    head.appendChild(titleBox);
    var close = el('button', 'book-sidebar-close', '×');
    close.type = 'button';
    close.setAttribute('aria-label', uiLabel('closeContents', 'Close contents'));
    close.addEventListener('click', closeSidebar);
    head.appendChild(close);
    sidebar.appendChild(head);

    var searchBox = el('div', 'book-search');
    var input = document.createElement('input');
    input.type = 'search';
    input.placeholder = uiLabel('searchPlaceholder', 'Search book');
    input.setAttribute('aria-label', uiLabel('searchPlaceholder', 'Search book'));
    input.autocomplete = 'off';
    var status = el('div', 'book-search-status');
    status.hidden = true;
    var results = el('nav', 'book-search-results');
    results.setAttribute(
      'aria-label',
      uiLabel('searchResultsLabel', 'Search results')
    );
    results.hidden = true;
    searchBox.appendChild(input);
    searchBox.appendChild(status);
    searchBox.appendChild(results);
    sidebar.appendChild(searchBox);

    var toc = el('nav', 'book-toc');
    toc.setAttribute('aria-label', uiLabel('tocLabel', 'Book contents'));
    bookPages.forEach(function (page) {
      var link = el('a', 'book-toc-item');
      link.href = routeHash(page.route || '', '');
      link.setAttribute('data-path', page.path || '');
      if (page.isHome) link.classList.add('book-toc-home');
      link.style.paddingLeft =
        14 + Math.max(0, parseInt(page.depth, 10) || 0) * 14 + 'px';
      if (page.number !== undefined && page.number !== null) {
        link.appendChild(el('span', 'book-toc-num', String(page.number)));
      } else if (!page.isHome) {
        link.appendChild(el('span', 'book-toc-num book-toc-num-empty', ''));
      }
      link.appendChild(el('span', 'book-toc-text', page.title || page.path || ''));
      link.addEventListener('click', function (event) {
        event.preventDefault();
        event.stopPropagation();
        closeSidebar();
        navigateTo(page.route || '', '');
      });
      toc.appendChild(link);
    });
    sidebar.appendChild(toc);

    input.addEventListener('input', function () {
      var query = input.value.trim();
      if (searchTimer) clearTimeout(searchTimer);
      // 输入一变就让仍在飞行中的旧请求失效，避免短暂显示过期结果。
      searchSeq += 1;
      if (!query) {
        results.hidden = true;
        results.innerHTML = '';
        toc.hidden = false;
        status.hidden = true;
        return;
      }
      searchTimer = setTimeout(function () {
        runBookSearch(query, results, status, toc);
      }, 220);
    });
  }

  function runBookSearch(query, results, status, toc) {
    var seq = ++searchSeq;
    toc.hidden = true;
    results.hidden = false;
    results.innerHTML = '';
    status.hidden = false;
    status.textContent = uiLabel('searching', 'Searching…');
    var url = new URL('../api/search', location.href);
    url.searchParams.set('q', query);
    fetch(url.toString(), { cache: 'no-store' })
      .then(function (response) {
        if (!response.ok) throw new Error('HTTP ' + response.status);
        return response.json();
      })
      .then(function (data) {
        if (seq !== searchSeq) return;
        var items = Array.isArray(data.results) ? data.results : [];
        status.textContent = items.length
          ? uiFormat('searchFound', '{count} pages found', {
              count: items.length,
            })
          : uiLabel('searchNoResults', 'No matching chapters');
        items.forEach(function (item) {
          var link = el('a', 'book-search-hit');
          link.href = routeHash(item.route || '', '');
          link.setAttribute('data-path', item.path || '');
          link.appendChild(
            el('span', 'book-search-hit-title', item.title || item.path || '')
          );
          link.appendChild(
            el(
              'span',
              'book-search-hit-meta',
              item.count
                ? uiFormat('searchHits', '{count} hits', {
                    count: item.count,
                  })
                : uiLabel('searchTitleMatch', 'Title match')
            )
          );
          if (item.snippet) {
            link.appendChild(
              el('span', 'book-search-hit-snippet', item.snippet)
            );
          }
          if (currentDoc && item.path === currentDoc.path) {
            link.classList.add('active');
          }
          link.addEventListener('click', function (event) {
            event.preventDefault();
            event.stopPropagation();
            closeSidebar();
            if (currentDoc && item.path === currentDoc.path) {
              if (item.count && query) find(query);
              else scrollToFraction(0);
              return;
            }
            navigateTo(
              item.route || '',
              '',
              false,
              item.count ? query : ''
            );
          });
          results.appendChild(link);
        });
      })
      .catch(function () {
        if (seq !== searchSeq) return;
        status.textContent = uiLabel('searchFailed', 'Search failed');
      });
  }

  function openSidebar(focusSearch) {
    var sidebar = document.getElementById('book-sidebar');
    if (!sidebar) return;
    sidebarOpen = true;
    sidebar.classList.add('open');
    sidebar.setAttribute('aria-hidden', 'false');
    var backdrop = document.getElementById('book-backdrop');
    if (backdrop) {
      backdrop.hidden = false;
      backdrop.classList.add('open');
    }
    document.body.classList.add('book-sidebar-open');
    ensureActiveTocVisible();
    if (focusSearch) {
      var input = sidebar.querySelector('input[type="search"]');
      if (input) {
        setTimeout(function () {
          input.focus();
        }, 180);
      }
    }
  }

  function closeSidebar() {
    sidebarOpen = false;
    var sidebar = document.getElementById('book-sidebar');
    if (sidebar) {
      sidebar.classList.remove('open');
      sidebar.setAttribute('aria-hidden', 'true');
    }
    var backdrop = document.getElementById('book-backdrop');
    if (backdrop) {
      backdrop.classList.remove('open');
      backdrop.hidden = true;
    }
    document.body.classList.remove('book-sidebar-open');
  }

  function renderBookPager(doc) {
    var pager = document.getElementById('book-pager');
    if (!pager) return;
    pager.innerHTML = '';
    if (!doc || (!doc.prev && !doc.next)) {
      pager.hidden = true;
      return;
    }
    pager.hidden = false;
    function linkFor(entry, direction) {
      if (!entry) return el('span', 'book-pager-spacer');
      var link = el('a', 'book-pager-link book-pager-' + direction);
      link.href = routeHash(entry.route || '', '');
      var dirLabel =
        direction === 'prev'
          ? uiLabel('previousChapter', 'Previous chapter')
          : uiLabel('nextChapter', 'Next chapter');
      var titleLabel = entry.title || entry.path || '';
      link.setAttribute(
        'aria-label',
        titleLabel
          ? uiFormat('chapterNavLabel', '{direction}: {title}', {
              direction: dirLabel,
              title: titleLabel,
            })
          : dirLabel
      );
      link.appendChild(el('span', 'book-pager-dir', dirLabel));
      link.appendChild(el('span', 'book-pager-title', titleLabel));
      link.addEventListener('click', function (event) {
        event.preventDefault();
        event.stopPropagation();
        navigateTo(entry.route || '', '');
      });
      return link;
    }
    pager.appendChild(linkFor(doc.prev, 'prev'));
    pager.appendChild(linkFor(doc.next, 'next'));
  }

  function ensureActiveTocVisible() {
    var tocEl = document.querySelector('#book-sidebar .book-toc');
    if (!tocEl) return;
    var active = tocEl.querySelector('.book-toc-item.active');
    if (!active) return;
    var top = active.offsetTop - tocEl.offsetTop;
    var bottom = top + active.offsetHeight;
    if (
      top < tocEl.scrollTop + 8 ||
      bottom > tocEl.scrollTop + tocEl.clientHeight - 8
    ) {
      tocEl.scrollTop = Math.max(
        0,
        top - Math.max(0, (tocEl.clientHeight - active.offsetHeight) / 3)
      );
    }
  }

  function updateBookUi() {
    if (!siteMode) return;
    document.body.classList.add('book-mode');
    var path = currentDoc ? currentDoc.path || '' : '';
    document
      .querySelectorAll('.book-toc-item, .book-search-hit')
      .forEach(function (link) {
        var isActive = link.getAttribute('data-path') === path;
        link.classList.toggle('active', isActive);
        if (isActive) {
          link.setAttribute('aria-current', 'page');
        } else {
          link.removeAttribute('aria-current');
        }
      });
    renderBookPager(currentDoc);
    ensureActiveTocVisible();
  }

  function scheduleAnchor(anchor) {
    if (!anchor) return;
    var restore = function () {
      if (userInteracted) return;
      scrollToId(anchor);
    };
    setTimeout(restore, 120);
    setTimeout(restore, 600);
    setTimeout(restore, 1200);
  }

  function scheduleBookInitialRestore() {
    var restore = function () {
      if (userInteracted) return;
      if (initialHeading >= 0 && toc.length) {
        var item = toc[Math.min(initialHeading, toc.length - 1)];
        if (item && scrollToId(item.id)) return;
      }
      if (initialFraction > 0.001) scrollToFraction(initialFraction);
    };
    setTimeout(restore, 120);
    setTimeout(restore, 600);
    setTimeout(restore, 1200);
  }

  function fetchBookPage(page) {
    var key = String(page.path || '');
    if (pageCache[key]) return Promise.resolve(pageCache[key]);
    var url = new URL('../api/page', location.href);
    url.searchParams.set('path', page.path || '');
    return fetch(url.toString(), { cache: 'no-store' })
      .then(function (response) {
        if (!response.ok) {
          throw new Error(
            uiFormat('loadChapterFailed', 'Could not load chapter (HTTP {status})', {
              status: response.status,
            })
          );
        }
        return response.json();
      })
      .then(function (doc) {
        if (doc && !doc.missing) pageCache[key] = doc;
        return doc;
      });
  }

  function preloadNextChapter(doc) {
    if (!siteMode || !doc || !doc.next) return;
    var nextPage = findPageByRoute(doc.next.route || '');
    if (!nextPage) return;
    var key = String(nextPage.path || '');
    if (pageCache[key]) return;
    fetchBookPage(nextPage).catch(function () {
      /* Preloading is best-effort; reading continues on demand. */
    });
  }

  function makeMissingRouteDoc(route) {
    return {
      mode: 'book',
      missing: true,
      missingRoute: true,
      markdown: '',
      title: uiLabel('missingRouteTitle', 'Chapter not found'),
      chapterTitle: route || '',
      path: '',
      route: route || '',
      index: -1,
      prev: null,
      next: null,
    };
  }

  function loadPage(route, options) {
    if (!siteMode || !site) return;
    options = options || {};
    var page = findPageByRoute(route);
    if (!page) {
      ++siteLoadSeq;
      siteLoading = false;
      pendingAnchor = '';
      pendingFindQuery = '';
      userInteracted = false;
      lastFraction = -1;
      if (loading) loading.hidden = true;
      renderDoc(makeMissingRouteDoc(route));
      reflowAfterMath();
      return;
    }
    var targetRoute = page.route || '';
    if (options.replace) {
      history.replaceState(
        null,
        '',
        routeHash(targetRoute, options.anchor || '')
      );
    }
    var seq = ++siteLoadSeq;
    siteLoading = true;
    pendingAnchor = options.anchor || '';
    pendingFindQuery = options.find || '';
    userInteracted = false;
    lastFraction = -1;
    if (loading) {
      loading.hidden = false;
      loading.textContent = siteMode
        ? uiLabel('loadingChapter', 'Loading chapter…')
        : uiLabel('loading', 'Rendering…');
    }
    content.setAttribute('aria-busy', 'true');
    content.classList.add('book-page-loading');
    fetchBookPage(page)
      .then(function (doc) {
        if (seq !== siteLoadSeq) return;
        siteLoading = false;
        renderDoc(doc);
        reflowAfterMath();
      })
      .catch(function (e) {
        if (seq !== siteLoadSeq) return;
        siteLoading = false;
        content.classList.remove('book-page-loading');
        if (loading) loading.hidden = true;
        content.setAttribute('aria-busy', 'false');
        fail(e && e.message ? e.message : e);
      });
  }

  function navigateTo(route, anchor, replace, findQuery) {
    if (!siteMode) return;
    var page = findPageByRoute(route);
    var targetRoute = page ? page.route || '' : route || '';
    anchor = anchor || '';
    var hash = routeHash(targetRoute, anchor);
    if (location.hash !== hash) {
      if (replace) {
        history.replaceState(null, '', hash);
      } else {
        navigatingHash = hash;
        location.hash = hash;
      }
    }
    loadPage(targetRoute, { anchor: anchor, find: findQuery || '' });
  }

  function initBookGestures() {
    var backdrop = document.getElementById('book-backdrop');
    if (backdrop) {
      backdrop.addEventListener('click', closeSidebar);
    }
    var edge = document.getElementById('book-edge');
    if (edge) {
      edge.addEventListener('click', function () {
        openSidebar(false);
      });
    }
    document.addEventListener(
      'touchstart',
      function (event) {
        if (!event.touches || event.touches.length !== 1) {
          swipeStartX = null;
          return;
        }
        swipeStartX = event.touches[0].clientX;
        swipeStartY = event.touches[0].clientY;
      },
      { passive: true }
    );
    document.addEventListener(
      'touchend',
      function (event) {
        if (swipeStartX === null || !event.changedTouches || !event.changedTouches.length) {
          return;
        }
        var touch = event.changedTouches[0];
        var dx = touch.clientX - swipeStartX;
        var dy = touch.clientY - swipeStartY;
        var startX = swipeStartX;
        swipeStartX = null;
        if (Math.abs(dx) < 50 || Math.abs(dy) > 70) return;
        if (!sidebarOpen && startX <= 32 && dx > 0) {
          openSidebar(false);
        } else if (sidebarOpen && dx < 0) {
          closeSidebar();
        }
      },
      { passive: true }
    );
  }

  function bootBook() {
    var siteUrl = new URL('../api/site', location.href);
    fetch(siteUrl.toString(), { cache: 'no-store' })
      .then(function (response) {
        if (!response.ok) {
          throw new Error(
            uiFormat('loadBookFailed', 'Could not load book contents (HTTP {status})', {
              status: response.status,
            })
          );
        }
        return response.json();
      })
      .then(function (data) {
        site = data || {};
        bookPages = Array.isArray(site.pages) ? site.pages : [];
        pageByPath = Object.create(null);
        pageByRoute = Object.create(null);
        bookPages.forEach(function (page) {
          if (page.path !== undefined && page.path !== null) {
            pageByPath[String(page.path)] = page;
          }
          if (page.route !== undefined && page.route !== null) {
            pageByRoute[String(page.route)] = page;
          }
        });
        document.body.classList.add('book-mode');
        buildBookSidebar();
        initBookGestures();
        var parsed = parseBookHash(location.hash);
        var startPage = null;
        var anchor = '';
        if (parsed) {
          startPage = findPageByRoute(parsed.route);
          anchor = parsed.anchor || '';
        }
        if (!anchor && initialAnchor) anchor = initialAnchor;
        if (!startPage && parsed && parsed.route) {
          loadPage(parsed.route, { anchor: anchor });
          return;
        }
        if (!startPage) startPage = findPageByRoute(initialRoute);
        if (!startPage && site.initialPath) {
          startPage = pageByPath[String(site.initialPath)] || null;
        }
        if (!startPage) startPage = bookPages.length ? bookPages[0] : null;
        if (!startPage) {
          fail(uiLabel('noChapters', 'No readable chapters in this book'));
          return;
        }
        var targetRoute = startPage.route || '';
        if (!parsed || parsed.route !== targetRoute) {
          history.replaceState(null, '', routeHash(targetRoute, anchor));
        }
        loadPage(targetRoute, { anchor: anchor });
      })
      .catch(function (e) {
        fail(e && e.message ? e.message : e);
      });
  }

  window.addEventListener('hashchange', function () {
    if (!siteMode) return;
    if (navigatingHash && location.hash === navigatingHash) {
      navigatingHash = '';
      return;
    }
    var parsed = parseBookHash(location.hash);
    if (!parsed) return;
    var page = findPageByRoute(parsed.route);
    if (page && currentDoc && currentDoc.path === page.path) {
      if (parsed.anchor) scrollToId(parsed.anchor);
      else window.scrollTo(0, 0);
      return;
    }
    loadPage(page ? page.route || '' : parsed.route, {
      anchor: parsed.anchor || '',
    });
  });

  /* ---------- 渲染 ---------- */

  // front-matter 元信息头：封面 / 作者·日期 / 描述 / 标签（全部用
  // textContent 构建，不把字段当 HTML 解析）。没有字段时返回 null。
  function buildDocMeta(meta) {
    if (!meta || typeof meta !== 'object') return null;
    var cover = typeof meta.cover === 'string' ? meta.cover.trim() : '';
    var date = typeof meta.date === 'string' ? meta.date.trim() : '';
    var author = typeof meta.author === 'string' ? meta.author.trim() : '';
    var description = typeof meta.description === 'string'
      ? meta.description.trim()
      : '';
    var tags = Array.isArray(meta.tags)
      ? meta.tags
          .map(function (t) {
            return String(t == null ? '' : t).trim();
          })
          .filter(function (t) {
            return !!t;
          })
      : [];
    if (!cover && !date && !author && !description && !tags.length) return null;

    var box = document.createElement('header');
    box.className = 'doc-meta';
    if (cover) {
      var img = document.createElement('img');
      img.className = 'doc-meta-cover';
      img.src = resolveImageResource(cover);
      img.loading = 'lazy';
      img.alt = uiLabel('coverAlt', 'Cover');
      box.appendChild(img);
    }
    var byline = [author, date].filter(Boolean).join(' · ');
    if (byline) {
      var line = document.createElement('div');
      line.className = 'doc-meta-byline';
      line.textContent = byline;
      box.appendChild(line);
    }
    if (description) {
      var desc = document.createElement('p');
      desc.className = 'doc-meta-description';
      desc.textContent = description;
      box.appendChild(desc);
    }
    if (tags.length) {
      var tagBox = document.createElement('div');
      tagBox.className = 'doc-meta-tags';
      tags.forEach(function (tag) {
        var chip = document.createElement('span');
        chip.className = 'doc-meta-tag';
        chip.textContent = '#' + tag;
        tagBox.appendChild(chip);
      });
      box.appendChild(tagBox);
    }
    return box;
  }

  function imageRetryUrl(img) {
    var original =
      img.getAttribute('data-retry-src') || img.getAttribute('src') || '';
    if (!original) return '';
    try {
      var url = new URL(original, location.href);
      if (isProxyImageUrl(url.href)) {
        url.searchParams.set('refresh', '1');
        url.searchParams.set('_t', String(Date.now()));
      } else {
        url.searchParams.set('_t', String(Date.now()));
      }
      return url.href;
    } catch (e) {
      return original;
    }
  }

  function showImagePlaceholder(img) {
    if (!img || img.dataset.placeholder === '1') return;
    img.dataset.placeholder = '1';
    img.classList.add('image-error');
    if (!img.getAttribute('data-retry-src')) {
      var retrySrc = img.getAttribute('src') || img.currentSrc || '';
      if (retrySrc) img.setAttribute('data-retry-src', retrySrc);
    }
    img.title = uiLabel(
      'imageLoadFailedTitle',
      'Image failed to load (may be offline or link expired)'
    );
    var alt = img.getAttribute('alt') || '';
    var holder = document.createElement('span');
    holder.className = 'image-offline';
    holder.setAttribute('role', 'group');
    holder.setAttribute(
      'aria-label',
      alt
        ? uiFormat('imageUnavailableNamed', 'Image unavailable: {alt}', {
            alt: alt,
          })
        : uiLabel('imageUnavailable', 'Image unavailable')
    );
    var label = document.createElement('span');
    label.className = 'image-offline-label';
    label.textContent = alt
      ? uiFormat('imageUnavailableNamed', 'Image unavailable: {alt}', {
          alt: alt,
        })
      : uiLabel(
          'imageUnavailableHint',
          'Image unavailable (offline or link expired)'
        );
    var retry = document.createElement('button');
    retry.type = 'button';
    retry.className = 'image-retry';
    retry.textContent = uiLabel('retry', 'Retry');
    retry.addEventListener('click', function (event) {
      event.preventDefault();
      event.stopPropagation();
      if (retry.disabled) return;
      var next = imageRetryUrl(img);
      if (!next) return;
      retry.disabled = true;
      retry.textContent = uiLabel('retrying', 'Retrying…');
      label.textContent = uiLabel('reloading', 'Reloading…');
      holder.classList.add('image-offline-loading');
      var done = false;
      function finish(ok) {
        if (done) return;
        done = true;
        holder.classList.remove('image-offline-loading');
        if (ok) {
          img.hidden = false;
          img.removeAttribute('aria-hidden');
          img.classList.remove('image-error');
          img.title = '';
          img.dataset.placeholder = '0';
          if (holder.parentNode) holder.parentNode.removeChild(holder);
          updateHeadingTops();
        } else {
          retry.disabled = false;
          retry.textContent = uiLabel('retry', 'Retry');
          label.textContent = uiLabel(
            'imageStillFailed',
            'Still could not load; check your network and retry'
          );
        }
      }
      img.addEventListener('load', function () { finish(true); }, { once: true });
      img.addEventListener('error', function () { finish(false); }, { once: true });
      img.setAttribute('src', next);
    });
    holder.appendChild(label);
    holder.appendChild(retry);
    img.insertAdjacentElement('afterend', holder);
    img.hidden = true;
    img.setAttribute('aria-hidden', 'true');
    updateHeadingTops();
  }

  function renderMissingChapter(doc) {
    var box = el('section', 'book-missing');
    box.setAttribute('role', 'alert');
    var title = doc.missingRoute
      ? uiLabel('missingRouteTitle', 'Chapter not found')
      : uiLabel('missingChapterTitle', 'Chapter file missing');
    box.appendChild(el('h2', 'book-missing-title', title));
    var body = doc.missingRoute
      ? uiLabel(
          'missingRouteBody',
          'This route does not match any chapter in the book.'
        )
      : uiLabel(
          'missingChapterBody',
          'This chapter file is missing or was moved. Refresh the book list or choose another chapter.'
        );
    box.appendChild(el('p', 'book-missing-body', body));
    if (doc.path) {
      box.appendChild(
        el(
          'p',
          'book-missing-path',
          uiFormat('missingPathLabel', 'Missing file: {path}', {
            path: doc.path,
          })
        )
      );
    }
    var actions = el('div', 'book-missing-actions');
    function actionButton(label, handler) {
      var button = el('button', 'book-missing-action', label);
      button.type = 'button';
      button.addEventListener('click', handler);
      actions.appendChild(button);
      return button;
    }
    actionButton(uiLabel('openContents', 'Open contents'), function () {
      openSidebar(false);
    });
    if (!doc.missingRoute) {
      actionButton(uiLabel('retry', 'Retry'), function () {
        if (doc.path) delete pageCache[String(doc.path)];
        loadPage(doc.route || '', { replace: true });
      });
    }
    if (doc.prev) {
      actionButton(uiLabel('previousChapter', 'Previous chapter'), function () {
        navigateTo(doc.prev.route || '', '');
      });
    }
    if (doc.next) {
      actionButton(uiLabel('nextChapter', 'Next chapter'), function () {
        navigateTo(doc.next.route || '', '');
      });
    }
    box.appendChild(actions);
    content.appendChild(box);
  }

  function renderDoc(doc) {
    var renderSeq = ++docRenderSeq;
    renderSettled = false;
    currentDoc = doc;
    noteBaseUrl = doc.noteBaseUrl || doc.baseUrl || '';
    repoBaseUrl = doc.repoBaseUrl || doc.baseUrl || '';
    var hadFindHits = findHits.length > 0;
    findHits = [];
    findIndex = -1;
    var searchQuery = pendingFindQuery;
    pendingFindQuery = '';
    if (errorBox) errorBox.hidden = true;
    clearFootnoteHighlight();
    hideFootnoteReturn();

    if (doc.missing) {
      content.innerHTML = '';
      content.classList.remove('book-page-loading');
      content.setAttribute('aria-busy', 'false');
      toc = [];
      headingTops = [];
      renderMissingChapter(doc);
      renderSettled = true;
      finishRender(doc, hadFindHits, searchQuery);
      return;
    }

    var rendered;
    try {
      rendered = md.render(protectTableMathPipes(doc.markdown || ''));
    } catch (e) {
      throw new Error(
        uiFormat('markdownParseFailed', 'Markdown parse failed: {message}', {
          message: e && e.message ? e.message : e,
        })
      );
    }

    var template = document.createElement('template');
    template.innerHTML = rendered;
    replaceIframes(template.content);
    fixPictureElements(template.content);

    var clean = window.DOMPurify.sanitize(template.innerHTML, {
      USE_PROFILES: { html: true, svg: true, svgFilters: true },
      ADD_ATTR: ['align', 'srcset', 'sizes', 'controls', 'poster', 'playsinline', 'open', 'target'],
      // 默认 URI 白名单外加 Obsidian 兼容用的 pullread-tag: 站内链接。
      ALLOWED_URI_REGEXP: /^(?:(?:(?:f|ht)tps?|mailto|tel|callto|sms|cid|xmpp|pullread-tag):|[^a-z]|[a-z+.\-]+(?:[^a-z+.\-:]|$))/i,
      FORBID_TAGS: ['style', 'script', 'link', 'meta', 'base', 'form', 'object', 'embed', 'iframe'],
      FORBID_ATTR: ['srcdoc', 'formaction'],
      ALLOW_DATA_ATTR: false,
    });

    content.innerHTML = clean.split(MATH_PIPE_PLACEHOLDER).join('|');
    content.classList.remove('book-page-loading');
    content.setAttribute('aria-busy', 'false');

    var metaBox = buildDocMeta(doc.meta);
    if (metaBox) content.insertBefore(metaBox, content.firstChild);
    rewriteMediaUrls(content);
    wrapTables(content);
    markMermaidBlocks(content);
    decorateCodeCopy(content);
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

    // 图片加载会改变文档高度，重新校准标题位置与进度锚点；
    // 失败的远程图片显示可重试的离线占位，不把破图直接留给读者。
    content.querySelectorAll('img').forEach(function (img) {
      if (!img.complete) {
        img.addEventListener('load', function () {
          updateHeadingTops();
        });
      }
      img.addEventListener('error', function () {
        showImagePlaceholder(img);
      });
      if (img.complete && img.naturalWidth === 0 && img.getAttribute('src')) {
        showImagePlaceholder(img);
      }
    });

    // Mermaid 会异步改变文档高度；等图表/失败回退落定后再发 ready 与恢复进度，
    // 避免恢复位置被后来的布局变化冲偏。没有 mermaid 时只是一个微任务。
    renderMermaidBlocks().then(function () {
      if (renderSeq !== docRenderSeq) return;
      reflowAfterMath();
      renderSettled = true;
      finishRender(doc, hadFindHits, searchQuery);
    });
  }

  function finishRender(doc, hadFindHits, searchQuery) {
    if (loading) loading.hidden = true;
    content.classList.remove('book-page-loading');
    if (hadFindHits) post({ type: 'findResult', total: 0, index: 0 });

    var ready = { type: 'ready', title: doc.title || '', toc: toc };
    if (siteMode) {
      ready.mode = 'book';
      ready.path = doc.path || '';
      ready.route = doc.route || '';
      ready.index = doc.index;
      ready.chapterTitle = doc.chapterTitle || '';
      ready.bookTitle = site ? site.title || '' : '';
      ready.total = bookPages.length;
      ready.anchor = pendingAnchor || '';
      if (doc.missing) ready.missing = true;
      if (searchQuery) ready.search = searchQuery;
      document.title = (doc.title || doc.chapterTitle || '') +
        (site && site.title ? ' · ' + site.title : ' · PullRead');
      updateBookUi();
      var anchor = pendingAnchor;
      pendingAnchor = '';
      var isFirstBookPage = firstBookPage;
      firstBookPage = false;
      if (anchor) {
        scheduleAnchor(anchor);
      } else if (searchQuery) {
        window.scrollTo(0, 0);
      } else if (isFirstBookPage &&
          (initialHeading >= 0 || initialFraction > 0.001)) {
        scheduleBookInitialRestore();
      } else {
        window.scrollTo(0, 0);
      }
      post(ready);
      if (searchQuery) {
        setTimeout(function () {
          if (siteMode) find(searchQuery);
        }, 60);
      }
      preloadNextChapter(doc);
      setTimeout(function () { sendScroll(true); }, 200);
      return;
    }

    ready.mode = 'note';
    document.title = doc.title || 'PullRead';
    post(ready);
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
  document.addEventListener('selectionchange', onAnnotationSelectionChange);
  document.addEventListener(
    'touchend',
    function () {
      scheduleSelectionUpdate(180);
    },
    { passive: true }
  );
  document.addEventListener('mouseup', function () {
    scheduleSelectionUpdate(60);
  });
  window.addEventListener('scroll', onScroll, { passive: true });
  window.addEventListener(
    'scroll',
    function () {
      hideSelectionToolbar();
    },
    { passive: true }
  );
  window.addEventListener('resize', function () {
    // Flutter 栏位显隐会改变 WebView 视口高度；先重置滚动基准并抑制方向上报，
    // 避免 resize 引发的 scrollY 调整把栏位再次切回去形成无限抖动。
    lastViewportHeight = window.innerHeight || 0;
    lastDocHeight = document.documentElement.scrollHeight || 0;
    layoutMetricsInitialized = true;
    chromeDirectionSuppressedUntil = Date.now() + 250;
    lastScrollDirection = '';
    lastScrollY = window.scrollY || window.pageYOffset || 0;
    updateHeadingTops();
    hideSelectionToolbar();
    sendScroll(false);
  });

  window.reader = {
    setTheme: applyTheme,
    setFontSize: applyFontSize,
    setLineHeight: applyLineHeight,
    setPageMargin: applyPageMargin,
    setTypography: applyTypography,
    scrollToId: scrollToId,
    scrollToFraction: scrollToFraction,
    scrollByScreens: scrollByScreens,
    find: find,
    findNext: findNext,
    clearFind: clearFind,
    setAnnotations: setAnnotations,
    scrollToAnnotation: scrollToAnnotation,
    setSelectionMenuMode: setSelectionMenuMode,
    applySelectionAction: runCurrentSelectionAction,
    setChromeInsets: setChromeInsets,
    requestBookmarkExcerpt: requestBookmarkExcerpt,
    speechSegments: collectSpeechSegments,
    focusSpeechSegment: focusSpeechSegment,
    clearSpeechHighlight: clearSpeechHighlight,
    refresh: function () {
      updateHeadingTops();
      sendScroll(true);
    },
    openSidebar: function () { openSidebar(false); },
    closeSidebar: closeSidebar,
    toggleSidebar: function () { sidebarOpen ? closeSidebar() : openSidebar(false); },
    openSearch: function () { openSidebar(true); },
    loadPath: function (path) {
      var page = findLinkedPage(String(path || ''), String(path || ''));
      if (page) navigateTo(page.route || '', '');
    },
    loadRoute: function (route, anchor) {
      navigateTo(route == null ? '' : String(route), anchor || '');
    },
    nextPage: function () {
      if (currentDoc && currentDoc.next) navigateTo(currentDoc.next.route || '', '');
    },
    prevPage: function () {
      if (currentDoc && currentDoc.prev) navigateTo(currentDoc.prev.route || '', '');
    },
    restoreProgress: function (fraction, heading) {
      var h = parseInt(heading, 10);
      if (!isNaN(h) && h >= 0 && toc.length) {
        var item = toc[Math.min(h, toc.length - 1)];
        if (item && scrollToId(item.id)) return;
      }
      var f = parseFloat(fraction);
      if (isFinite(f) && f > 0.001) scrollToFraction(f);
    },
    requestMarkdown: function () {
      if (!currentDoc) return;
      post({
        type: 'pageMarkdown',
        markdown: currentDoc.markdown || '',
        title: currentDoc.title || '',
        path: currentDoc.path || '',
      });
    },
  };

  applyStaticUi();
  if (siteMode) {
    bootBook();
  } else {
    var apiUrl = new URL('../api/note', location.href);
    apiUrl.searchParams.set('path', notePath);

    fetch(apiUrl.toString(), { cache: 'no-store' })
      .then(function (response) {
        if (!response.ok) {
          throw new Error(
            uiFormat('noteLoadFailed', 'Could not load note (HTTP {status})', {
              status: response.status,
            })
          );
        }
        return response.json();
      })
      .then(function (doc) {
        renderDoc(doc);
        reflowAfterMath();
      })
      .catch(function (e) {
        fail(e && e.message ? e.message : e);
      });
  }
})();
