(function () {
  'use strict';

  var ui = (typeof window !== 'undefined' && window.__PULLREAD_UI__) || {};
  var lang = (typeof window !== 'undefined' && window.__PULLREAD_LANG__) || 'en';
  document.documentElement.lang = lang;

  function uiLabel(key, fallback) {
    var value = ui[key];
    return typeof value === 'string' && value ? value : fallback;
  }

  function format(template, args) {
    var out = template;
    if (args) {
      Object.keys(args).forEach(function (key) {
        out = out.replace(new RegExp('\\{' + key + '\\}', 'g'), String(args[key]));
      });
    }
    return out;
  }

  var statusEl = document.getElementById('status');
  var contentEl = document.getElementById('content');

  function setStatus(message, isError) {
    statusEl.textContent = message || '';
    statusEl.classList.toggle('error', !!isError);
    statusEl.hidden = !message;
  }

  function loadScript(src) {
    return new Promise(function (resolve, reject) {
      var script = document.createElement('script');
      script.src = src;
      script.async = false;
      script.onload = function () { resolve(); };
      script.onerror = function () { reject(new Error('Failed to load ' + src)); };
      document.head.appendChild(script);
    });
  }

  function fetchArrayBuffer(url) {
    return fetch(url).then(function (response) {
      if (!response.ok) {
        throw new Error('HTTP ' + response.status);
      }
      return response.arrayBuffer();
    });
  }

  function queryParam(name) {
    return new URLSearchParams(window.location.search).get(name) || '';
  }

  function fileNameFromQuery() {
    var raw = queryParam('file');
    if (!raw) return '';
    return raw.split(/[\\/]/).pop() || '';
  }

  function extensionOf(name) {
    var dot = name.lastIndexOf('.');
    return dot >= 0 ? name.slice(dot).toLowerCase() : '';
  }

  function documentUrl(name) {
    return new URL('../../doc/' + encodeURIComponent(name), window.location.href).toString();
  }

  async function renderPdf(fileUrl) {
    await loadScript('vendor/pdf.min.js');
    var pdfjs = window.pdfjsLib;
    if (!pdfjs) throw new Error('PDF renderer is unavailable');
    pdfjs.GlobalWorkerOptions.workerSrc = new URL(
      'vendor/pdf.worker.min.js',
      window.location.href
    ).toString();
    var buffer = await fetchArrayBuffer(fileUrl);
    var pdf = await pdfjs.getDocument({
      data: new Uint8Array(buffer),
      cMapUrl: new URL('vendor/cmaps/', window.location.href).toString(),
      cMapPacked: true,
      standardFontDataUrl: new URL('vendor/standard_fonts/', window.location.href).toString(),
      isEvalSupported: false
    }).promise;
    var pageCount = pdf.numPages;
    var maxWidth = Math.max(280, Math.min(window.innerWidth - 24, 1080));
    for (var pageNumber = 1; pageNumber <= pageCount; pageNumber++) {
      setStatus(format(uiLabel('viewerPage', 'Page {page} / {pages}'), {
        page: pageNumber,
        pages: pageCount
      }), false);
      var page = await pdf.getPage(pageNumber);
      var base = page.getViewport({ scale: 1 });
      var scale = maxWidth / base.width;
      var dpr = Math.min(window.devicePixelRatio || 1, 2);
      var viewport = page.getViewport({ scale: scale * dpr });
      var canvas = document.createElement('canvas');
      canvas.className = 'pdf-page';
      canvas.width = Math.max(1, Math.floor(viewport.width));
      canvas.height = Math.max(1, Math.floor(viewport.height));
      canvas.style.width = Math.floor(base.width * scale) + 'px';
      contentEl.appendChild(canvas);
      await page.render({
        canvasContext: canvas.getContext('2d'),
        viewport: viewport
      }).promise;
    }
  }

  async function renderDocx(fileUrl) {
    await loadScript('vendor/jszip.min.js');
    await loadScript('vendor/docx-preview.min.js');
    if (!window.docx) throw new Error('DOCX renderer is unavailable');
    var buffer = await fetchArrayBuffer(fileUrl);
    await window.docx.renderAsync(buffer, contentEl, null, {
      className: 'docx',
      inWrapper: true,
      breakPages: true,
      ignoreLastRenderedPageBreak: false,
      renderAltChunks: false,
      useBase64URL: true
    });
  }

  async function renderSpreadsheet(fileUrl) {
    await loadScript('vendor/xlsx.full.min.js');
    if (!window.XLSX) throw new Error('Spreadsheet renderer is unavailable');
    var buffer = await fetchArrayBuffer(fileUrl);
    var workbook = window.XLSX.read(new Uint8Array(buffer), { type: 'array' });
    var sheetNames = workbook.SheetNames || [];
    if (!sheetNames.length) throw new Error('Workbook has no sheets');
    var tabs = document.createElement('div');
    tabs.className = 'sheet-tabs';
    tabs.setAttribute('role', 'tablist');
    var host = document.createElement('div');
    host.className = 'sheet-host';
    contentEl.appendChild(tabs);
    contentEl.appendChild(host);
    var buttons = [];
    function showSheet(name) {
      buttons.forEach(function (button) {
        button.classList.toggle('active', button.dataset.sheet === name);
        button.setAttribute('aria-selected', button.dataset.sheet === name ? 'true' : 'false');
      });
      var html = window.XLSX.utils.sheet_to_html(workbook.Sheets[name], {
        editable: false,
        header: '',
        footer: ''
      });
      var parsed = new DOMParser().parseFromString(html, 'text/html');
      var table = parsed.querySelector('table');
      host.replaceChildren();
      if (table) {
        table.classList.add('xlsx-table');
        host.appendChild(document.importNode(table, true));
      }
    }
    sheetNames.forEach(function (name) {
      var button = document.createElement('button');
      button.type = 'button';
      button.dataset.sheet = name;
      button.textContent = name;
      button.setAttribute('role', 'tab');
      button.addEventListener('click', function () { showSheet(name); });
      tabs.appendChild(button);
      buttons.push(button);
    });
    showSheet(sheetNames[0]);
  }

  async function renderPptx(fileUrl) {
    await loadScript('vendor/jszip.min.js');
    if (!window.JSZip) throw new Error('PPTX renderer is unavailable');
    var buffer = await fetchArrayBuffer(fileUrl);
    var zip = await window.JSZip.loadAsync(buffer);
    var slideNames = Object.keys(zip.files).filter(function (name) {
      return /^ppt\/slides\/slide\d+\.xml$/i.test(name);
    }).sort(function (a, b) {
      var na = parseInt((a.match(/slide(\d+)\.xml$/i) || [])[1] || '0', 10);
      var nb = parseInt((b.match(/slide(\d+)\.xml$/i) || [])[1] || '0', 10);
      return na - nb;
    });
    if (!slideNames.length) throw new Error('Presentation has no slides');
    var meta = document.createElement('p');
    meta.className = 'viewer-meta';
    meta.textContent = uiLabel('viewerTextOnly', 'Text preview');
    contentEl.appendChild(meta);
    for (var i = 0; i < slideNames.length; i++) {
      var xml = await zip.file(slideNames[i]).async('string');
      var parsed = new DOMParser().parseFromString(xml, 'application/xml');
      if (parsed.getElementsByTagName('parsererror').length) {
        throw new Error('Could not parse slide XML');
      }
      var nodes = Array.from(parsed.getElementsByTagName('*'));
      var paragraphs = nodes.filter(function (node) { return node.localName === 'p'; });
      var lines = [];
      paragraphs.forEach(function (paragraph) {
        var runs = Array.from(paragraph.getElementsByTagName('*'))
          .filter(function (node) { return node.localName === 't'; })
          .map(function (node) { return node.textContent || ''; })
          .join('')
          .trim();
        if (runs) lines.push(runs);
      });
      if (!lines.length) {
        var fallback = nodes
          .filter(function (node) { return node.localName === 't'; })
          .map(function (node) { return (node.textContent || '').trim(); })
          .filter(Boolean);
        if (fallback.length) lines.push(fallback.join(' '));
      }
      var card = document.createElement('section');
      card.className = 'slide-card';
      var label = document.createElement('div');
      label.className = 'slide-label';
      label.textContent = format(uiLabel('viewerSlide', 'Slide {number}'), { number: i + 1 });
      card.appendChild(label);
      lines.forEach(function (line) {
        var p = document.createElement('p');
        p.textContent = line;
        card.appendChild(p);
      });
      contentEl.appendChild(card);
    }
  }

  async function main() {
    var fileName = fileNameFromQuery();
    if (!fileName) {
      setStatus(uiLabel('viewerUnsupported', 'In-app preview is not available for this file.'), true);
      return;
    }
    var kind = extensionOf(fileName);
    var url = documentUrl(fileName);
    setStatus(uiLabel('viewerLoading', 'Loading document…'), false);
    contentEl.replaceChildren();
    if (kind === '.pdf') {
      await renderPdf(url);
    } else if (kind === '.docx') {
      await renderDocx(url);
    } else if (kind === '.xlsx' || kind === '.xls' || kind === '.ods') {
      await renderSpreadsheet(url);
    } else if (kind === '.pptx') {
      await renderPptx(url);
    } else {
      throw new Error(uiLabel('viewerUnsupported', 'In-app preview is not available for this file.'));
    }
    setStatus('', false);
  }

  main().catch(function (error) {
    var detail = error && error.message ? error.message : String(error);
    setStatus(format(uiLabel('viewerError', 'Could not preview this document: {message}'), {
      message: detail
    }), true);
  });
})();
