/*
 * GeoGebra 计算器套件 离线移植版（Android）—— 注入到内置套件页面的增强脚本
 * 在 onPageFinished 时由原生端通过 evaluateJavascript 注入（页面内幂等执行）。
 *
 * 功能：
 *  1. 接管官方导出钩子 window.ggbExportFile(url, name)：
 *     WebView 中没有 showSaveFilePicker 时，套件的「本地保存」(.ggb) 和「导出图片 → 下载」(.png/.svg...)
 *     都会回调这个钩子，并给出 blob: 或 data: 链接。这里读取 Blob → Base64 分块，
 *     通过 window.GeoGebraApp 桥保存到系统「下载/GeoGebra」目录。
 *  2. 兜底拦截 <a download href="blob:/data:"> 点击（其它导出路径），逻辑同上。
 *  3. 将 window.print() 重定向到 Android 打印框架。
 *  4. 离线界面净化：隐藏「分发 / 登录 / 分享」按钮，并在主菜单中隐藏「在线保存 / 分享 / 下载 / 登录」等在线入口。
 *  5. 主菜单「打开」：拦截默认的在线资源搜索对话框，改为调用原生系统文件选择器。
 *  6. 注入移动端触控细节优化样式（去除点击高亮、禁止过度滚动回弹、细化滚动条）。
 */
(function () {
  if (window.__ggbSuiteEnhanceInstalled) return;
  window.__ggbSuiteEnhanceInstalled = true;

  var CHUNK_SIZE = 512 * 1024; // 每次跨桥 512K 字符（Base64）
  var seq = 0;

  function hasBridge() {
    return !!(window.GeoGebraApp && window.GeoGebraApp.beginSave);
  }

  function pad2(n) { return (n < 10 ? '0' : '') + n; }

  function defaultFileName(mime) {
    var ext = 'bin';
    if (mime) {
      if (mime.indexOf('png') >= 0) ext = 'png';
      else if (mime.indexOf('pdf') >= 0) ext = 'pdf';
      else if (mime.indexOf('svg') >= 0) ext = 'svg';
      else if (mime.indexOf('jpeg') >= 0 || mime.indexOf('jpg') >= 0) ext = 'jpg';
      else if (mime.indexOf('gif') >= 0) ext = 'gif';
      else if (mime.indexOf('plain') >= 0) ext = 'txt';
      else if (mime.indexOf('geogebra') >= 0 || mime.indexOf('zip') >= 0) ext = 'ggb';
    }
    var d = new Date();
    var ts = d.getFullYear() + pad2(d.getMonth() + 1) + pad2(d.getDate()) + '-' +
      pad2(d.getHours()) + pad2(d.getMinutes()) + pad2(d.getSeconds());
    return 'GeoGebra-' + ts + '.' + ext;
  }

  // 有些导出是 data URL、有些是 blob URL，统一读取为 Blob 再交给原生保存
  function sendUrlToAndroid(url, name) {
    if (!hasBridge()) return false;
    if (!url || (url.indexOf('blob:') !== 0 && url.indexOf('data:') !== 0)) return false;
    try {
      fetch(url).then(function (r) { return r.blob(); }).then(function (blob) {
        var reader = new FileReader();
        reader.onload = function () {
          try {
            var dataUrl = String(reader.result || '');
            var comma = dataUrl.indexOf(',');
            if (comma < 0) return;
            var base64 = dataUrl.substring(comma + 1);
            var mime = blob.type || 'application/octet-stream';
            var id = 's' + (++seq) + '_' + Date.now();
            window.GeoGebraApp.beginSave(id, name || defaultFileName(mime), mime);
            for (var i = 0; i < base64.length; i += CHUNK_SIZE) {
              window.GeoGebraApp.appendChunk(id, base64.substring(i, i + CHUNK_SIZE));
            }
            window.GeoGebraApp.finishSave(id);
          } catch (e) { /* 忽略：极端情况下放弃本次保存 */ }
        };
        reader.onerror = function () { };
        reader.readAsDataURL(blob);
      }).catch(function () { });
      return true;
    } catch (e) {
      return false;
    }
  }

  // ---- 1) 官方导出钩子：没有 showSaveFilePicker 时「本地保存」「导出图片→下载」都会走这里 ----
  if (hasBridge()) {
    window.ggbExportFile = function (url, name) {
      try {
        sendUrlToAndroid(String(url || ''), String(name || ''));
      } catch (e) { }
    };
  }

  // ---- 2) 兜底：拦截程序化/用户点击 <a download href="blob:/data:"> ----
  var originalClick = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () {
    try {
      var href = this.getAttribute('href') || this.href || '';
      if (this.hasAttribute('download') && (href.indexOf('blob:') === 0 || href.indexOf('data:') === 0)) {
        if (sendUrlToAndroid(href, this.getAttribute('download') || '')) return;
      }
    } catch (e) { }
    return originalClick.apply(this, arguments);
  };

  document.addEventListener('click', function (ev) {
    try {
      var a = ev.target && ev.target.closest ? ev.target.closest('a[download]') : null;
      if (!a) return;
      var href = a.getAttribute('href') || '';
      if (href.indexOf('blob:') === 0 || href.indexOf('data:') === 0) {
        if (sendUrlToAndroid(href, a.getAttribute('download') || '')) {
          ev.preventDefault();
          ev.stopPropagation();
        }
      }
    } catch (e) { }
  }, true);

  // ---- 3) window.print() -> Android 打印框架 ----
  window.print = function () {
    try {
      if (window.GeoGebraApp && window.GeoGebraApp.printPage) window.GeoGebraApp.printPage();
    } catch (e) { }
  };

  // ---- 4) 离线界面净化：隐藏在线专属入口 ----
  try {
    var style = document.createElement('style');
    style.id = 'ggb-app-enhance-style';
    style.textContent = [
      'html, body { overscroll-behavior: none !important; }',
      '* { -webkit-tap-highlight-color: transparent !important; }',
      '::-webkit-scrollbar { width: 4px; height: 4px; }',
      '::-webkit-scrollbar-thumb { background: rgba(0, 0, 0, 0.22); border-radius: 4px; }',
      '::-webkit-scrollbar-track { background: transparent; }',
      /* 在线专属按钮：分发(Assign)、登录(Sign in)、顶栏分享 */
      '#assignButton, #signInTextID, #signInIconID, #shareButton { display: none !important; }'
    ].join('\n');
    (document.head || document.documentElement).appendChild(style);
  } catch (e) { }

  // ---- 5) 主菜单处理：隐藏在线菜单项；「打开」改为系统文件选择器 ----
  var HIDE_MENU_TEXT = {
    '在线保存': 1, '分享': 1, '下载': 1, '登录': 1,
    'Save online': 1, 'Save Online': 1, 'Share': 1, 'Download': 1, 'Download as': 1, 'Download as...': 1, 'Sign in': 1, 'Sign in...': 1, 'Sign In': 1
  };
  var OPEN_MENU_TEXT = { '打开': 1, 'Open': 1, 'Open...': 1 };

  function menuText(el) {
    return String(el.textContent || '').replace(/\s+/g, ' ').trim();
  }

  function sweepMenu() {
    try {
      var items = document.querySelectorAll('li.gwt-MenuItem');
      for (var i = 0; i < items.length; i++) {
        var t = menuText(items[i]);
        if (HIDE_MENU_TEXT[t]) {
          items[i].style.display = 'none';
        }
      }
    } catch (e) { }
  }

  // 点击捕获阶段：先于 GWT 自己的处理
  document.addEventListener('click', function (ev) {
    try {
      var li = ev.target && ev.target.closest ? ev.target.closest('li.gwt-MenuItem') : null;
      if (!li) return;
      var t = menuText(li);
      if (OPEN_MENU_TEXT[t] && window.GeoGebraApp && window.GeoGebraApp.openFilePicker) {
        ev.preventDefault();
        ev.stopPropagation();
        try { window.GeoGebraApp.openFilePicker(); } catch (e) { }
        // 收起已展开的主菜单
        try {
          var mb = document.querySelector('button[aria-label="主菜单"][aria-expanded="true"],button[aria-label="Main Menu"][aria-expanded="true"]');
          if (mb) mb.click();
        } catch (e) { }
        return;
      }
      if (HIDE_MENU_TEXT[t]) {
        ev.preventDefault();
        ev.stopPropagation();
      }
    } catch (e) { }
  }, true);

  try {
    if (document.body) {
      sweepMenu();
      var mo = new MutationObserver(function () { sweepMenu(); });
      mo.observe(document.body, { childList: true, subtree: true });
    }
  } catch (e) { }
})();