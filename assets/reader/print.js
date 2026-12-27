/* PullRead fixed-layout print document.
 *
 * Served through the same tokenised loopback server as the reader. It reuses
 * the bundled markdown-it / DOMPurify / highlight.js / KaTeX / Mermaid assets,
 * renders a note or all chapters of a book into one continuous document, then
 * exposes window.__pullreadPdfReady (or __pullreadPdfError) for the native
 * WebView print exporter to poll.
 */
(function () {
  'use strict';

  var params = new URLSearchParams(location.search);
  var appUi = window.__PULLREAD_UI__ || {};
  var bookMode = params.get('mode') === 'book';
  var isIOS =
    params.get('platform') === 'ios' ||
    /iPad|iPhone|iPod/.test(navigator.userAgent || '');
  if (isIOS) {
    var iosPageStyle = document.createElement('style');
    iosPageStyle.textContent = '@page { size: A4; margin: 0; }';
    document.head.appendChild(iosPageStyle);
  }
  var root = document.getElementById('print-content');
  var noteBaseUrl = '';
  var repoBaseUrl = '';
  var mermaidSeq = 0;
  var mermaidLoad = null;
  var mermaidConfigured = false;
  var MERMAID_MAX_SOURCE_CHARS = 20000;
  var MERMAID_MAX_SOURCE_LINES = 500;
  var MATH_PIPE_PLACEHOLDER = '\uE000';
  var MAX_BOOK_PAGES = 500;

  function setPdfProgress(stage, done, total) {
    window.__pullreadPdfProgress = {
      stage: stage || '',
      done: done || 0,
      total: total || 0,
    };
  }

  // Yield through a MessageChannel task instead of setTimeout so long book
  // exports keep the renderer responsive even when timers are throttled in the
  // background.
  function yieldToBrowser() {
    return new Promise(function (resolve) {
      if (typeof MessageChannel === 'function') {
        var channel = new MessageChannel();
        channel.port1.onmessage = function () {
          channel.port1.close();
          resolve();
        };
        channel.port2.postMessage(0);
      } else {
        setTimeout(resolve, 0);
      }
    });
  }

  function uiLabel(key, fallback) {
    if (appUi && Object.prototype.hasOwnProperty.call(appUi, key)) {
      var value = appUi[key];
      if (typeof value === 'string' && value) return value;
    }
    return fallback;
  }

  function uiFormat(key, fallback, values) {
    var text = uiLabel(key, fallback);
    if (values) {
      Object.keys(values).forEach(function (name) {
        text = text.split('{' + name + '}').join(String(values[name]));
      });
    }
    return text;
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

  var md = window.markdownit({
    html: true,
    linkify: true,
    typographer: false,
    breaks: false,
    highlight: function (str, lang) {
      var language = (lang || '').trim().split(/\s+/)[0];
      if (language === 'mermaid') {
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
          /* fall through to plain source */
        }
      }
      return '<pre class="hljs"><code class="hljs' +
        (language ? ' language-' + escapeHtml(language) : '') + '">' +
        escapeHtml(str) + '</code></pre>';
    },
  });
  if (window.markdownitTaskLists) {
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

  /* ---------- Relative resources and remote image proxy ---------- */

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

  function rewriteMediaUrls(target) {
    target.querySelectorAll('img[src]').forEach(function (el) {
      el.setAttribute('src', resolveImageResource(el.getAttribute('src')));
      el.setAttribute('loading', 'eager');
    });
    target.querySelectorAll('picture source[src]').forEach(function (el) {
      el.setAttribute('src', resolveImageResource(el.getAttribute('src')));
    });
    target.querySelectorAll('source[src]:not(picture source)').forEach(function (el) {
      el.setAttribute('src', resolveResource(el.getAttribute('src')));
    });
    target.querySelectorAll('source[srcset], img[srcset]').forEach(function (el) {
      el.setAttribute('srcset', resolveSrcset(el.getAttribute('srcset')));
    });
    target.querySelectorAll('video[src], audio[src], track[src]').forEach(function (el) {
      el.setAttribute('src', resolveResource(el.getAttribute('src')));
    });
    target.querySelectorAll('video[poster]').forEach(function (el) {
      el.setAttribute('poster', resolveImageResource(el.getAttribute('poster')));
    });
    target.querySelectorAll('image').forEach(function (el) {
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

  function fixPictureElements(target) {
    target.querySelectorAll('picture').forEach(function (picture) {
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

  function replaceIframes(target) {
    target.querySelectorAll('iframe').forEach(function (frame) {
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

  function wrapTables(target) {
    target.querySelectorAll('table').forEach(function (table) {
      if (table.parentElement && table.parentElement.classList.contains('table-scroll')) {
        return;
      }
      var wrapper = document.createElement('div');
      wrapper.className = 'table-scroll';
      table.parentNode.insertBefore(wrapper, table);
      wrapper.appendChild(table);
    });
  }

  /* ---------- GFM alerts ---------- */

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

  function decorateAlerts(target) {
    var labels = {
      NOTE: uiLabel('alertNote', 'Note'),
      TIP: uiLabel('alertTip', 'Tip'),
      IMPORTANT: uiLabel('alertImportant', 'Important'),
      WARNING: uiLabel('alertWarning', 'Warning'),
      CAUTION: uiLabel('alertCaution', 'Caution'),
    };
    target.querySelectorAll('blockquote').forEach(function (quote) {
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

  /* ---------- Mermaid ---------- */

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

  function markMermaidBlocks(target) {
    target.querySelectorAll('pre > code.language-mermaid').forEach(function (code) {
      var pre = code.parentElement;
      pre.classList.add('mermaid-source');
      if (mermaidSourceTooLarge(code.textContent || '')) {
        pre.classList.add('mermaid-too-large');
      }
    });
  }

  function ensureMermaidPolyfills() {
    if (!Object.hasOwn) {
      Object.hasOwn = function (obj, key) {
        return Object.prototype.hasOwnProperty.call(obj, key);
      };
    }
    var globalScope = typeof globalThis !== 'undefined' ? globalThis : window;
    if (typeof globalScope.structuredClone !== 'function') {
      globalScope.structuredClone = function (value) {
        var seen = [];
        var copies = [];
        function clone(item) {
          if (item === null || typeof item !== 'object') return item;
          var index = seen.indexOf(item);
          if (index !== -1) return copies[index];
          var out;
          if (item instanceof Date) return new Date(item.getTime());
          if (item instanceof RegExp) return new RegExp(item.source, item.flags);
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
              'replaceAll must be used with a global RegExp'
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
          reject(new Error(uiLabel('mermaidNoRender', 'mermaid.js did not export render')));
        }
      };
      script.onerror = function () {
        mermaidLoad = null;
        reject(new Error(uiLabel('mermaidLoadError', 'Could not load mermaid.js')));
      };
      document.head.appendChild(script);
    });
    return mermaidLoad;
  }

  function configureMermaid(mermaid) {
    if (mermaidConfigured) return;
    mermaid.initialize({
      startOnLoad: false,
      securityLevel: 'strict',
      suppressErrorRendering: true,
      theme: 'default',
    });
    mermaidConfigured = true;
  }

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
      if (node && !root.contains(node)) node.remove();
    });
  }

  function renderMermaidBlocks(target) {
    var blocks = Array.prototype.slice.call(
      target.querySelectorAll('pre.mermaid-source')
    );
    var preBlocks = [];
    blocks.forEach(function (pre) {
      pre.classList.remove('mermaid-rendered');
      if (!pre.classList.contains('mermaid-too-large')) preBlocks.push(pre);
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
            var id = 'pullread-print-mermaid-' + seq + '-' + index;
            return Promise.resolve()
              .then(function () {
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
                var clean = window.DOMPurify.sanitize(svg, mermaidSvgConfig());
                var box = document.createElement('div');
                box.className = 'mermaid-diagram';
                box.setAttribute('role', 'img');
                box.setAttribute('aria-label', uiLabel('mermaidDiagram', 'Mermaid diagram'));
                box.innerHTML = clean;
                pre.parentNode.insertBefore(box, pre);
                pre.classList.add('mermaid-rendered');
              })
              .catch(function () {
                cleanupMermaidTemp(id);
                if (seq !== mermaidSeq || !pre.isConnected) return;
                pre.classList.remove('mermaid-rendered');
              });
          });
        });
        return chain;
      })
      .catch(function () {
        /* Keep the source block when mermaid cannot be loaded. */
      });
  }

  /* ---------- Document metadata ---------- */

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
      img.loading = 'eager';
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

  function leadingHeadingMatches(container, title) {
    var wanted = String(title || '').trim().replace(/\s+/g, ' ').toLowerCase();
    if (!wanted) return false;
    for (var child = container.firstElementChild; child; child = child.nextElementSibling) {
      if (child.classList && child.classList.contains('doc-meta')) continue;
      if (child.tagName === 'H1') {
        var actual = (child.textContent || '').trim().replace(/\s+/g, ' ').toLowerCase();
        return actual === wanted;
      }
      return false;
    }
    return false;
  }

  function insertDocumentHeader(container, title, meta) {
    var metaBox = meta ? buildDocMeta(meta) : null;
    var hasTitle = typeof title === 'string' && title.trim().length > 0;
    if (hasTitle && !leadingHeadingMatches(container, title)) {
      var heading = document.createElement('h1');
      heading.className = 'print-doc-title';
      heading.textContent = title.trim();
      container.insertBefore(heading, container.firstChild);
    }
    if (metaBox) {
      var anchor = container.firstElementChild;
      if (anchor && anchor.classList && anchor.classList.contains('print-doc-title')) {
        container.insertBefore(metaBox, anchor.nextSibling);
      } else {
        container.insertBefore(metaBox, container.firstChild);
      }
    }
  }

  function showImageFallback(img) {
    if (!img || !img.parentNode || img.dataset.printFailed === '1') return;
    img.dataset.printFailed = '1';
    var alt = (img.getAttribute('alt') || '').trim();
    var span = document.createElement('span');
    span.className = 'image-offline';
    span.textContent = alt || uiLabel('imageUnavailable', 'Image unavailable');
    img.replaceWith(span);
  }

  function waitForImages(target, timeoutMs) {
    var images = Array.prototype.slice.call(target.querySelectorAll('img'));
    if (!images.length) return Promise.resolve();
    var pending = images.map(function (img) {
      img.loading = 'eager';
      return new Promise(function (resolve) {
        var done = false;
        function finish() {
          if (done) return;
          done = true;
          resolve();
        }
        img.addEventListener('load', finish, { once: true });
        img.addEventListener(
          'error',
          function () {
            showImageFallback(img);
            finish();
          },
          { once: true }
        );
        if (img.complete) {
          if (img.naturalWidth === 0 && img.getAttribute('src')) {
            showImageFallback(img);
          }
          finish();
        }
      });
    });
    return Promise.race([
      Promise.all(pending),
      new Promise(function (resolve) {
        setTimeout(resolve, timeoutMs || 15000);
      }),
    ]);
  }

  function renderMath(target) {
    if (!window.renderMathInElement) return;
    try {
      window.renderMathInElement(target, {
        delimiters: [
          { left: '$$', right: '$$', display: true },
          { left: '\\[', right: '\\]', display: true },
          { left: '$', right: '$', display: false },
          { left: '\\(', right: '\\)', display: false },
        ],
        throwOnError: false,
        strict: 'ignore',
        trust: false,
        ignoredTags: [
          'script',
          'noscript',
          'style',
          'textarea',
          'pre',
          'code',
          'option',
        ],
      });
    } catch (e) {
      /* Keep TeX source if KaTeX fails on one expression. */
    }
  }

  async function renderDocumentInto(container, doc, options) {
    noteBaseUrl = doc.noteBaseUrl || doc.baseUrl || '';
    repoBaseUrl = doc.repoBaseUrl || doc.baseUrl || '';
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
      ADD_ATTR: [
        'align',
        'srcset',
        'sizes',
        'controls',
        'poster',
        'playsinline',
        'open',
        'target',
      ],
      ALLOWED_URI_REGEXP:
        /^(?:(?:(?:f|ht)tps?|mailto|tel|callto|sms|cid|xmpp|pullread-tag):|[^a-z]|[a-z+.\-]+(?:[^a-z+.\-:]|$))/i,
      FORBID_TAGS: [
        'style',
        'script',
        'link',
        'meta',
        'base',
        'form',
        'object',
        'embed',
        'iframe',
      ],
      FORBID_ATTR: ['srcdoc', 'formaction'],
      ALLOW_DATA_ATTR: false,
    });
    container.innerHTML = clean.split(MATH_PIPE_PLACEHOLDER).join('|');
    rewriteMediaUrls(container);
    wrapTables(container);
    markMermaidBlocks(container);
    decorateAlerts(container);
    container.querySelectorAll('input[type="checkbox"]').forEach(function (box) {
      box.disabled = true;
    });
    container.querySelectorAll('a[href]').forEach(function (a) {
      var href = a.getAttribute('href') || '';
      if (/^https?:\/\//i.test(href)) {
        a.setAttribute('rel', 'noopener noreferrer');
      }
    });
    if (options && options.showHeader) {
      insertDocumentHeader(container, options.title || doc.title || '', options.meta ? doc.meta : null);
    }
    renderMath(container);
    await renderMermaidBlocks(container);
  }

  async function fetchJson(url) {
    var response = await fetch(url, { cache: 'no-store' });
    if (!response.ok) {
      throw new Error(
        uiFormat('noteLoadFailed', 'Could not load note (HTTP {status})', {
          status: response.status,
        })
      );
    }
    return response.json();
  }

  function safeCssColor(value, fallback) {
    return typeof value === 'string' && /^#[0-9a-fA-F]{6}$/.test(value.trim())
      ? value.trim()
      : fallback;
  }

  function generatedCoverStyle(source, title) {
    var raw = source && typeof source === 'object' ? source : {};
    var fallbackInitial = String(title || '?').trim().charAt(0).toUpperCase() || '?';
    return {
      base: safeCssColor(raw.base, '#1f6f54'),
      second: safeCssColor(raw.second, '#15523e'),
      accent: safeCssColor(raw.accent, '#f5b301'),
      initial:
        typeof raw.initial === 'string' && raw.initial.trim()
          ? raw.initial.trim().slice(0, 2)
          : fallbackInitial,
    };
  }

  function buildGeneratedCover(title, author, source) {
    var style = generatedCoverStyle(source, title);
    var cover = document.createElement('div');
    cover.className = 'print-cover-art';
    cover.style.background =
      'linear-gradient(135deg, ' + style.base + ', ' + style.second + ')';
    var circle = document.createElement('span');
    circle.className = 'print-cover-circle';
    cover.appendChild(circle);
    var initial = document.createElement('span');
    initial.className = 'print-cover-initial';
    initial.textContent = style.initial;
    cover.appendChild(initial);
    var accent = document.createElement('span');
    accent.className = 'print-cover-accent';
    accent.style.backgroundColor = style.accent;
    cover.appendChild(accent);
    var titleEl = document.createElement('div');
    titleEl.className = 'print-cover-title';
    titleEl.textContent =
      typeof title === 'string' && title.trim() ? title.trim() : 'Untitled';
    cover.appendChild(titleEl);
    var authorText = typeof author === 'string' ? author.trim() : '';
    if (authorText) {
      cover.classList.add('has-author');
      var authorEl = document.createElement('div');
      authorEl.className = 'print-cover-author';
      authorEl.textContent = authorText;
      cover.appendChild(authorEl);
    }
    return cover;
  }

  function buildCoverBlock(options) {
    var wrap = document.createElement('div');
    wrap.className = 'print-cover-wrap';
    function useGeneratedCover() {
      wrap.textContent = '';
      wrap.appendChild(
        buildGeneratedCover(options.title, options.author, options.generatedCover)
      );
    }
    var coverUrl = typeof options.coverUrl === 'string' ? options.coverUrl.trim() : '';
    if (coverUrl) {
      var img = document.createElement('img');
      img.className = 'print-cover';
      img.alt = uiLabel('coverAlt', 'Cover');
      img.src = coverUrl;
      img.addEventListener('error', useGeneratedCover, { once: true });
      wrap.appendChild(img);
    } else {
      useGeneratedCover();
    }
    return wrap;
  }

  function buildPullreadFooter() {
    var footer = document.createElement('footer');
    footer.className = 'print-pullread';
    var brand = document.createElement('div');
    brand.className = 'print-pullread-brand';
    brand.textContent = uiLabel('pullreadName', 'PullRead');
    footer.appendChild(brand);
    var tagline = document.createElement('div');
    tagline.className = 'print-pullread-tagline';
    tagline.textContent = uiLabel(
      'pullreadTagline',
      'Clone once. Read, pull, repeat.'
    );
    footer.appendChild(tagline);
    var meta = document.createElement('div');
    meta.className = 'print-pullread-meta';
    meta.textContent =
      uiLabel('pullreadGeneratedBy', 'Generated with PullRead') +
      ' · ' +
      uiLabel('pullreadProject', 'github.com/interset-wq/pullread');
    footer.appendChild(meta);
    return footer;
  }

  function buildCoverPage(options) {
    var section = document.createElement('section');
    section.className = 'print-title-page';
    var main = document.createElement('div');
    main.className = 'print-title-page-main';
    main.appendChild(buildCoverBlock(options));

    var title = document.createElement('h1');
    title.className = 'print-title';
    title.textContent =
      typeof options.title === 'string' && options.title.trim()
        ? options.title.trim()
        : 'Untitled';
    main.appendChild(title);

    var byline = [options.author, options.date]
      .filter(function (value) {
        return typeof value === 'string' && value.trim();
      })
      .map(function (value) {
        return value.trim();
      })
      .join(' · ');
    if (byline) {
      var authorLine = document.createElement('p');
      authorLine.className = 'print-author';
      authorLine.textContent = byline;
      main.appendChild(authorLine);
    }

    var description =
      typeof options.description === 'string' ? options.description.trim() : '';
    if (description) {
      var desc = document.createElement('p');
      desc.className = 'print-description';
      desc.textContent = description;
      main.appendChild(desc);
    }

    var tags = Array.isArray(options.tags)
      ? options.tags
          .map(function (tag) {
            return String(tag == null ? '' : tag).trim();
          })
          .filter(function (tag) {
            return !!tag;
          })
      : [];
    if (tags.length) {
      var tagBox = document.createElement('div');
      tagBox.className = 'print-tags';
      tags.forEach(function (tag) {
        var chip = document.createElement('span');
        chip.className = 'print-tag';
        chip.textContent = '#' + tag;
        tagBox.appendChild(chip);
      });
      main.appendChild(tagBox);
    }
    section.appendChild(main);
    section.appendChild(buildPullreadFooter());
    return section;
  }

  function buildTitlePage(site) {
    return buildCoverPage({
      title: typeof site.title === 'string' ? site.title : 'Untitled',
      author: typeof site.author === 'string' ? site.author : '',
      description:
        typeof site.description === 'string' ? site.description : '',
      coverUrl: typeof site.coverUrl === 'string' ? site.coverUrl : '',
      generatedCover: site.generatedCover,
    });
  }

  function noteCoverOptions(doc) {
    var meta =
      doc && doc.meta && typeof doc.meta === 'object' ? doc.meta : {};
    var metaCover = typeof meta.cover === 'string' ? meta.cover.trim() : '';
    return {
      title:
        typeof doc.title === 'string' && doc.title.trim()
          ? doc.title.trim()
          : 'Untitled',
      author: typeof meta.author === 'string' ? meta.author.trim() : '',
      date: typeof meta.date === 'string' ? meta.date.trim() : '',
      description:
        typeof meta.description === 'string' ? meta.description.trim() : '',
      tags: Array.isArray(meta.tags) ? meta.tags : [],
      coverUrl: metaCover ? resolveImageResource(metaCover) : '',
      generatedCover: doc.generatedCover,
    };
  }

  async function renderNote() {
    setPdfProgress('note', 0, 0);
    var base = new URL('../api/note', location.href).toString();
    var doc = await fetchJson(base);
    noteBaseUrl = doc.noteBaseUrl || doc.baseUrl || '';
    repoBaseUrl = doc.repoBaseUrl || doc.baseUrl || '';
    var coverPage = buildCoverPage(noteCoverOptions(doc));
    root.appendChild(coverPage);
    await waitForImages(coverPage, 8000);
    var article = document.createElement('article');
    article.className = 'print-chapter print-note';
    root.appendChild(article);
    await renderDocumentInto(article, doc, {
      showHeader: false,
      meta: false,
    });
    if (!article.textContent.trim() && !article.querySelector('img, svg')) {
      throw new Error(uiLabel('noChapters', 'No readable content to export'));
    }
    await waitForImages(article);
  }

  async function renderBook() {
    var site = await fetchJson(new URL('../api/site', location.href).toString());
    var titlePage = buildTitlePage(site);
    root.appendChild(titlePage);
    await waitForImages(titlePage, 8000);
    var pages = Array.isArray(site.pages) ? site.pages : [];
    var totalPages = Math.min(pages.length, MAX_BOOK_PAGES);
    var rendered = 0;
    setPdfProgress('book', 0, totalPages);
    for (var i = 0; i < totalPages; i++) {
      var page = pages[i] || {};
      var pageUrl = new URL('../api/page', location.href);
      pageUrl.searchParams.set('path', page.path || '');
      var doc = await fetchJson(pageUrl.toString());
      if (doc && doc.missing) {
        setPdfProgress('book', i + 1, totalPages);
        await yieldToBrowser();
        continue;
      }
      var article = document.createElement('article');
      article.className = 'print-chapter';
      root.appendChild(article);
      await renderDocumentInto(article, doc, {
        showHeader: true,
        title: page.title || doc.chapterTitle || doc.title || '',
        meta: false,
      });
      await waitForImages(article);
      rendered++;
      setPdfProgress('book', i + 1, totalPages);
      await yieldToBrowser();
    }
    if (!rendered) {
      throw new Error(uiLabel('noChapters', 'No readable chapters in this book'));
    }
  }

  async function main() {
    try {
      setPdfProgress('prepare', 0, 0);
      if (bookMode) {
        await renderBook();
      } else {
        await renderNote();
      }
      if (document.fonts && document.fonts.ready) {
        try {
          await document.fonts.ready;
        } catch (e) {
          /* font loading API is best-effort */
        }
      }
      await new Promise(function (resolve) {
        var settled = false;
        function finish() {
          if (settled) return;
          settled = true;
          resolve();
        }
        var frames = 0;
        function tick() {
          frames++;
          if (frames >= 2) {
            finish();
            return;
          }
          requestAnimationFrame(tick);
        }
        if (typeof requestAnimationFrame === 'function') {
          requestAnimationFrame(tick);
        }
        setTimeout(finish, 150);
      });
      setPdfProgress('print', 0, 0);
      window.__pullreadPdfReady = true;
    } catch (e) {
      window.__pullreadPdfError = String(e && e.message ? e.message : e);
    }
  }

  main();
})();
