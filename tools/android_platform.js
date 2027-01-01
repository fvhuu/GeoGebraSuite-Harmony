/*
 * GeoGebra Calculator Suite - Android 离线移植版 platform.js
 * 原桌面版(win-suite)的 platform.js 依赖 Electron 的 window.ipc / window.filePicked，
 * 在 Android WebView 中不存在；这里用等价的 Web 回退实现替代：
 *  - 不定义 window.showSaveFilePicker -> 导出走引擎自带的 blob 下载路径，
 *    由注入的 ggb_enhance.js 拦截并通过 GeoGebraApp 桥保存到系统“下载”目录
 *  - /sworker.js 服务端缓存已移除（离线 assets 无需 Service Worker）
 *  - 外部链接（帮助/分享等）通过 GeoGebraApp.openExternal 交给系统浏览器
 */
var defaultParams = window.defaultParams || {};
defaultParams.laf = "bundle";
defaultParams.showLogging = false;
startDelay = 500;

window.open = function (url) {
  try {
    if (window.GeoGebraApp && typeof window.GeoGebraApp.openExternal === "function") {
      window.GeoGebraApp.openExternal(String(url || ""));
    }
  } catch (e) { /* ignore */ }
  return null;
};
