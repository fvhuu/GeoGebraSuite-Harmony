/*
 * 返回键预处理（由 ArkTS 侧 runJavaScript 执行）：
 * 先尝试关闭已展开的主菜单、网页弹层（导出图片/打印预览等）、设置侧滑面板；
 * 若返回 "true" 表示已消费这次返回键。
 */
(function () {
  try {
    // 1) 已展开的主菜单
    var mb = document.querySelector('button[aria-label="主菜单"][aria-expanded="true"],button[aria-label="Main Menu"][aria-expanded="true"]');
    if (mb) { mb.click(); return true; }
    // 2) 网页对话框
    var dlg = document.querySelector('.dialogComponent');
    if (dlg) {
      var btns = dlg.querySelectorAll('button,[role=button]');
      for (var i = 0; i < btns.length; i++) {
        var bt = String(btns[i].textContent || '').replace(/\s+/g, '').trim();
        if (bt === '取消' || bt === 'Cancel' || bt === '关闭' || bt === 'Close') {
          btns[i].click();
          return true;
        }
      }
      var glass = document.querySelector('.gwt-PopupPanelGlass');
      if (glass) {
        try {
          var init = { bubbles: true, cancelable: true, clientX: 6, clientY: Math.round(window.innerHeight / 2), button: 0 };
          glass.dispatchEvent(new MouseEvent('mousedown', init));
          glass.dispatchEvent(new MouseEvent('mouseup', init));
          glass.dispatchEvent(new MouseEvent('click', init));
        } catch (e) {}
        return true;
      }
    }
    // 3) 设置侧滑面板
    var sheet = document.querySelector('.floatingSideSheet');
    if (sheet) {
      try {
        var kev = new KeyboardEvent('keydown', { key: 'Escape', code: 'Escape', keyCode: 27, which: 27, bubbles: true, cancelable: true });
        (document.activeElement || document.body).dispatchEvent(kev);
        sheet.dispatchEvent(kev);
        document.body.dispatchEvent(kev);
      } catch (e) {}
      return true;
    }
  } catch (e) {}
  return false;
})();
