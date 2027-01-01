import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { print } from '@kit.BasicServicesKit';
import { i18n } from '@kit.LocalizationKit';
import { GeoGebraBridge } from '../common/GeoGebraBridge';

const ASSET_HOST: string = 'appassets.androidplatform.net';
const ASSET_DIR: string = 'suite';
const MAX_OPEN_FILE_BYTES: number = 40 * 1024 * 1024;
const EXIT_CONFIRM_INTERVAL_MS: number = 2000;

function resolveSuiteLang(): string {
  try {
    const locale: string = i18n.System.getSystemLocale();
    const lower: string = locale.toLowerCase();
    if (lower.indexOf('zh') === 0) {
      if (lower.indexOf('hant') >= 0 || lower.indexOf('-tw') >= 0 ||
        lower.indexOf('-hk') >= 0 || lower.indexOf('-mo') >= 0) {
        return 'zh_TW';
      }
      return 'zh_CN';
    }
  } catch (e) {
    // 读取系统语言失败时退回简体中文
  }
  return 'zh_CN';
}

function mimeTypeFor(path: string): string {
  const dot: number = path.lastIndexOf('.');
  const ext: string = dot >= 0 ? path.substring(dot + 1).toLowerCase() : '';
  if (ext === 'html' || ext === 'htm') {
    return 'text/html';
  }
  if (ext === 'js' || ext === 'mjs') {
    return 'application/javascript';
  }
  if (ext === 'css') {
    return 'text/css';
  }
  if (ext === 'json') {
    return 'application/json';
  }
  if (ext === 'xml') {
    return 'application/xml';
  }
  if (ext === 'txt') {
    return 'text/plain';
  }
  if (ext === 'csv') {
    return 'text/csv';
  }
  if (ext === 'svg') {
    return 'image/svg+xml';
  }
  if (ext === 'png') {
    return 'image/png';
  }
  if (ext === 'jpg' || ext === 'jpeg') {
    return 'image/jpeg';
  }
  if (ext === 'gif') {
    return 'image/gif';
  }
  if (ext === 'webp') {
    return 'image/webp';
  }
  if (ext === 'ico') {
    return 'image/x-icon';
  }
  if (ext === 'woff') {
    return 'font/woff';
  }
  if (ext === 'woff2') {
    return 'font/woff2';
  }
  if (ext === 'ttf') {
    return 'font/ttf';
  }
  if (ext === 'otf') {
    return 'font/otf';
  }
  if (ext === 'wasm') {
    return 'application/wasm';
  }
  if (ext === 'mp3') {
    return 'audio/mpeg';
  }
  if (ext === 'mp4') {
    return 'video/mp4';
  }
  if (ext === 'pdf') {
    return 'application/pdf';
  }
  return 'application/octet-stream';
}

function isTextMime(mime: string): boolean {
  return mime.indexOf('text/') === 0 || mime.indexOf('javascript') >= 0 ||
    mime.indexOf('json') >= 0 || mime.indexOf('xml') >= 0 || mime.indexOf('svg') >= 0;
}

function sanitizeFileName(raw: string, mime: string): string {
  let name: string = raw;
  const slash: number = name.lastIndexOf('/');
  if (slash >= 0) {
    name = name.substring(slash + 1);
  }
  const backslash: number = name.lastIndexOf('\\');
  if (backslash >= 0) {
    name = name.substring(backslash + 1);
  }
  name = name.replace(/[\\/:*?"<>|]/g, '_').trim();
  if (name.length === 0) {
    name = 'GeoGebra-' + Date.now();
  }
  if (name.indexOf('.') < 0) {
    name = name + '.' + extensionForMime(mime);
  }
  return name;
}

function extensionForMime(mime: string): string {
  const m: string = mime.toLowerCase();
  if (m.indexOf('png') >= 0) {
    return 'png';
  }
  if (m.indexOf('pdf') >= 0) {
    return 'pdf';
  }
  if (m.indexOf('svg') >= 0) {
    return 'svg';
  }
  if (m.indexOf('jpeg') >= 0 || m.indexOf('jpg') >= 0) {
    return 'jpg';
  }
  if (m.indexOf('geogebra') >= 0 || m.indexOf('zip') >= 0) {
    return 'ggb';
  }
  if (m.indexOf('plain') >= 0) {
    return 'txt';
  }
  return 'bin';
}

@Entry
@Component
struct Index {
  private controller: webview.WebviewController = new webview.WebviewController();
  private bridge: GeoGebraBridge = new GeoGebraBridge();
  private hostContext: common.UIAbilityContext | null = null;
  private startUrl: string = 'https://' + ASSET_HOST + '/suite.html?lang=zh_CN';
  private enhanceJs: string = '';
  private closePopupJs: string = '';
  private pageReady: boolean = false;
  private pendingOpenBase64: string = '';
  private pendingOpenName: string = '';
  private handlingBack: boolean = false;
  private lastBackPressTime: number = 0;
  @State isLoading: boolean = true;
  @State progress: number = 0;
  @State showError: boolean = false;
  @State errorMessage: string = '';

  aboutToAppear(): void {
    this.hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.startUrl = 'https://' + ASSET_HOST + '/suite.html?lang=' + resolveSuiteLang();

    this.bridge.onSaveFinish = (name: string, mime: string, base64: string): void => {
      this.saveBase64File(name, mime, base64);
    };
    this.bridge.onPrint = (): void => {
      this.printCurrentPage();
    };
    this.bridge.onOpenFile = (): void => {
      this.pickAndOpen();
    };
    this.bridge.onOpenExternal = (url: string): void => {
      this.handleExternalUrl(url);
    };
    this.bridge.onToast = (message: string): void => {
      this.toast(message);
    };

    try {
      const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
      const rm = this.hostContext.resourceManager;
      this.enhanceJs = decoder.decodeToString(rm.getRawFileContentSync('ggb_suite_enhance.js'));
      this.closePopupJs = decoder.decodeToString(rm.getRawFileContentSync('close_popup.js'));
    } catch (e) {
      this.enhanceJs = '';
      this.closePopupJs = '';
    }
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Web({ src: this.startUrl, controller: this.controller })
        .width('100%')
        .height('100%')
        .backgroundColor('#FFFFFF')
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .databaseAccess(true)
        .fileAccess(false)
        .mixedMode(MixedMode.None)
        .zoomAccess(false)
        .metaViewport(true)
        .overviewModeAccess(false)
        .multiWindowAccess(false)
        .darkMode(WebDarkMode.Off)
        .forceDarkAccess(false)
        .javaScriptProxy({
          object: this.bridge,
          name: 'GeoGebraApp',
          methodList: ['beginSave', 'appendChunk', 'finishSave', 'printPage', 'openFilePicker', 'openExternal', 'toast'],
          controller: this.controller
        })
        .onInterceptRequest((event: OnInterceptRequestEvent): WebResourceResponse => {
          return this.interceptRequest(event);
        })
        .onPageBegin((event: OnPageBeginEvent): void => {
          if (event.url.indexOf('https://' + ASSET_HOST) === 0) {
            this.pageReady = false;
            this.showError = false;
            this.isLoading = true;
            this.progress = 0;
          }
        })
        .onProgressChange((event: OnProgressChangeEvent): void => {
          this.progress = event.newProgress;
        })
        .onPageEnd((event: OnPageEndEvent): void => {
          if (event.url.indexOf('https://' + ASSET_HOST) === 0) {
            this.isLoading = false;
            this.pageReady = true;
            if (this.enhanceJs.length > 0) {
              this.controller.runJavaScript(this.enhanceJs).catch(() => {});
            }
            this.applyPendingOpenFile();
          }
        })
        .onErrorReceive((event: OnErrorReceiveEvent): void => {
          if (event.request.isMainFrame()) {
            this.isLoading = false;
            this.errorMessage = event.error.getErrorInfo() + '（' + event.error.getErrorCode() + '）';
            this.showError = true;
          }
        })
        .onHttpErrorReceive((event: OnHttpErrorReceiveEvent): void => {
          if (event.request.isMainFrame() && event.response.getResponseCode() >= 400) {
            this.isLoading = false;
            this.errorMessage = '内置资源读取失败（HTTP ' + event.response.getResponseCode() + '）';
            this.showError = true;
          }
        })
        .onLoadIntercept((event: OnLoadInterceptEvent): boolean => {
          return this.shouldBlockNavigation(event.data.getRequestUrl());
        })
        .onShowFileSelector((event: OnShowFileSelectorEvent): boolean => {
          this.pickForWeb(event.result);
          return true;
        })
        .onRenderExited((event: OnRenderExitedEvent): void => {
          this.pageReady = false;
          this.toast('页面渲染进程异常，正在重新加载…');
          this.controller.loadUrl(this.startUrl);
        })

      // 顶部细进度条
      if (this.isLoading && !this.showError) {
        Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(3)
          .color('#6557D2')
          .backgroundColor('#00000000')
      }

      // 原生错误页
      if (this.showError) {
        Column() {
          Text('页面加载失败')
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor('#1F1F27')
          Text(this.errorMessage.length > 0 ? this.errorMessage : '内置资源加载异常，请重试')
            .fontSize(14)
            .fontColor('#6B6B7B')
            .margin({ top: 12 })
            .textAlign(TextAlign.Center)
          Button('重新加载')
            .margin({ top: 28 })
            .width(180)
            .height(44)
            .backgroundColor('#6557D2')
            .onClick(() => {
              this.showError = false;
              this.isLoading = true;
              this.pageReady = false;
              this.controller.loadUrl(this.startUrl);
            })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ left: 32, right: 32 })
        .backgroundColor('#F7F7FB')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#FFFFFF')
  }

  onBackPress(): boolean {
    this.handleBackPress();
    return true;
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
    } catch (e) {
      // ignore
    }
  }

  // ---------------------------------------------------------------------
  // 离线资源拦截：虚拟域名 https://appassets.androidplatform.net -> rawfile/suite
  // ---------------------------------------------------------------------

  private notFoundResponse(): WebResourceResponse {
    const response: WebResourceResponse = new WebResourceResponse();
    response.setResponseCode(404);
    response.setReasonMessage('Not Found');
    response.setResponseEncoding('utf-8');
    response.setResponseMimeType('text/plain');
    response.setResponseData('Offline: resource not found');
    response.setResponseIsReady(true);
    return response;
  }

  private interceptRequest(event: OnInterceptRequestEvent): WebResourceResponse {
    const requestUrl: string = event.request.getRequestUrl();
    const schemeEnd: number = requestUrl.indexOf('://');
    if (schemeEnd < 0) {
      return this.notFoundResponse();
    }
    const scheme: string = requestUrl.substring(0, schemeEnd).toLowerCase();
    if (scheme !== 'https' && scheme !== 'http') {
      return this.notFoundResponse();
    }
    const rest: string = requestUrl.substring(schemeEnd + 3);
    const slash: number = rest.indexOf('/');
    const host: string = (slash < 0 ? rest : rest.substring(0, slash)).toLowerCase();
    if (host !== ASSET_HOST) {
      // 离线移植版：任何非内置域名的请求一律拒绝，不发起网络访问
      return this.notFoundResponse();
    }
    let path: string = slash < 0 ? '/' : rest.substring(slash);
    const queryAt: number = path.indexOf('?');
    if (queryAt >= 0) {
      path = path.substring(0, queryAt);
    }
    const hashAt: number = path.indexOf('#');
    if (hashAt >= 0) {
      path = path.substring(0, hashAt);
    }
    if (path.length === 0 || path === '/') {
      path = '/suite.html';
    }
    let decoded: string = path;
    try {
      decoded = decodeURIComponent(path);
    } catch (e) {
      decoded = path;
    }
    if (decoded.indexOf('..') >= 0) {
      return this.notFoundResponse();
    }
    if (this.hostContext === null) {
      return this.notFoundResponse();
    }
    const rawPath: string = ASSET_DIR + decoded;
    try {
      const content: Uint8Array = this.hostContext.resourceManager.getRawFileContentSync(rawPath);
      const copy: Uint8Array = new Uint8Array(content.length);
      copy.set(content);
      const mime: string = mimeTypeFor(decoded);
      const response: WebResourceResponse = new WebResourceResponse();
      response.setResponseCode(200);
      response.setReasonMessage('OK');
      response.setResponseMimeType(mime);
      if (isTextMime(mime)) {
        response.setResponseEncoding('utf-8');
      }
      response.setResponseHeader([{ headerKey: 'Cache-Control', headerValue: 'no-cache' }]);
      response.setResponseData(copy.buffer as ArrayBuffer);
      response.setResponseIsReady(true);
      return response;
    } catch (e) {
      return this.notFoundResponse();
    }
  }

  // ---------------------------------------------------------------------
  // 页面导航限制：仅允许内置虚拟域名；官方外链交给系统浏览器
  // ---------------------------------------------------------------------

  private shouldBlockNavigation(url: string): boolean {
    const lower: string = url.toLowerCase();
    if (lower.indexOf('https://' + ASSET_HOST) === 0 || lower.indexOf('http://' + ASSET_HOST) === 0) {
      return false;
    }
    if (lower.indexOf('http://') === 0 || lower.indexOf('https://') === 0) {
      this.handleExternalUrl(url);
      return true;
    }
    if (lower.indexOf('about:') === 0 || lower.indexOf('blob:') === 0 ||
      lower.indexOf('data:') === 0 || lower.indexOf('javascript:') === 0) {
      return false;
    }
    return true;
  }

  private handleExternalUrl(raw: string): void {
    const url: string = raw.trim();
    if (url.length === 0) {
      return;
    }
    const lower: string = url.toLowerCase();
    const schemeEnd: number = lower.indexOf('://');
    if (schemeEnd < 0) {
      return;
    }
    const rest: string = lower.substring(schemeEnd + 3);
    const slash: number = rest.indexOf('/');
    let host: string = slash >= 0 ? rest.substring(0, slash) : rest;
    const at: number = host.lastIndexOf('@');
    if (at >= 0) {
      host = host.substring(at + 1);
    }
    const colon: number = host.indexOf(':');
    if (colon >= 0) {
      host = host.substring(0, colon);
    }
    if (host !== 'geogebra.org' && !host.endsWith('.geogebra.org')) {
      return;
    }
    if (this.hostContext === null) {
      return;
    }
    try {
      this.hostContext.openLink(url).catch(() => {
        this.toast('没有可以打开该链接的应用');
      });
    } catch (e) {
      this.toast('没有可以打开该链接的应用');
    }
  }

  // ---------------------------------------------------------------------
  // 保存导出文件：文件选择器 -> 写入用户选定位置
  // ---------------------------------------------------------------------

  private saveBase64File(rawName: string, mime: string, base64: string): void {
    if (this.hostContext === null) {
      return;
    }
    try {
      const name: string = sanitizeFileName(rawName, mime);
      const bytes: Uint8Array = new util.Base64Helper().decodeSync(base64);
      const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      options.newFileNames = [name];
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(this.hostContext);
      documentPicker.save(options).then((uris: Array<string>) => {
        if (uris.length === 0) {
          this.toast('已取消保存');
          return;
        }
        try {
          const file = fileIo.openSync(uris[0],
            fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
          fileIo.writeSync(file.fd, bytes.buffer as ArrayBuffer);
          fileIo.closeSync(file);
          this.toast('已保存：' + name);
        } catch (e) {
          this.toast('文件保存失败，请重试');
        }
      }).catch(() => {
        this.toast('已取消保存');
      });
    } catch (e) {
      this.toast('文件保存失败，请重试');
    }
  }

  // ---------------------------------------------------------------------
  // 打开本地 .ggb/.ggs/.ggt
  // ---------------------------------------------------------------------

  private pickAndOpen(): void {
    if (this.hostContext === null) {
      return;
    }
    try {
      const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(this.hostContext);
      documentPicker.select(options).then((uris: Array<string>) => {
        if (uris.length > 0) {
          this.openLocalFile(uris[0]);
        }
      }).catch(() => {
        this.toast('读取文件失败');
      });
    } catch (e) {
      this.toast('读取文件失败');
    }
  }

  private pickForWeb(result: FileSelectorResult): void {
    if (this.hostContext === null) {
      result.handleFileList([]);
      return;
    }
    try {
      const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(this.hostContext);
      documentPicker.select(options).then((uris: Array<string>) => {
        if (uris.length > 0) {
          result.handleFileList([uris[0]]);
        } else {
          result.handleFileList([]);
        }
      }).catch(() => {
        result.handleFileList([]);
      });
    } catch (e) {
      result.handleFileList([]);
    }
  }

  private openLocalFile(uri: string): void {
    try {
      const file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      const stat = fileIo.statSync(file.fd);
      if (stat.size > MAX_OPEN_FILE_BYTES) {
        fileIo.closeSync(file);
        this.toast('文件过大，无法打开（上限 40 MB）');
        return;
      }
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      fileIo.readSync(file.fd, buffer);
      fileIo.closeSync(file);
      const bytes: Uint8Array = new Uint8Array(buffer);
      if (bytes.length < 4 || bytes[0] !== 0x50 || bytes[1] !== 0x4B) {
        this.toast('无法打开该文件：不是有效的 GeoGebra 文件');
        return;
      }
      this.pendingOpenBase64 = new util.Base64Helper().encodeToStringSync(bytes);
      let name: string = uri.substring(uri.lastIndexOf('/') + 1);
      try {
        name = decodeURIComponent(name);
      } catch (e) {
        // 保留原始文件名
      }
      this.pendingOpenName = name.length > 0 ? name : 'GeoGebra.ggb';
      if (this.pageReady) {
        this.applyPendingOpenFile();
      }
    } catch (e) {
      this.toast('读取文件失败');
    }
  }

  private applyPendingOpenFile(): void {
    if (this.pendingOpenBase64.length === 0) {
      return;
    }
    const base64: string = this.pendingOpenBase64;
    const name: string = this.pendingOpenName.length > 0 ? this.pendingOpenName : 'GeoGebra.ggb';
    this.pendingOpenBase64 = '';
    this.pendingOpenName = '';
    const quoted: string = JSON.stringify(base64);
    const js: string = '(function(){var b64=' + quoted + ';var tries=0;function tick(){' +
      'if(window.ggbApplet&&window.ggbApplet.setBase64){try{window.ggbApplet.setBase64(b64);}catch(e){}return;}' +
      'if(tries++<240){setTimeout(tick,500);}}tick();})();';
    this.controller.runJavaScript(js).then(() => {
      this.toast('已打开：' + name);
    }).catch(() => {
      this.toast('无法打开该文件');
    });
  }

  // ---------------------------------------------------------------------
  // 打印：ArkWeb createPdf -> 系统打印服务
  // ---------------------------------------------------------------------

  private printCurrentPage(): void {
    if (this.hostContext === null) {
      return;
    }
    const config: webview.PdfConfiguration = {
      width: 595,
      height: 842,
      marginTop: 24,
      marginBottom: 24,
      marginLeft: 24,
      marginRight: 24,
      shouldPrintBackground: true
    };
    this.controller.createPdf(config).then((pdf: webview.PdfData) => {
      try {
        const data: Uint8Array = pdf.pdfArrayBuffer();
        const copy: Uint8Array = new Uint8Array(data.length);
        copy.set(data);
        const path: string = this.hostContext!.cacheDir + '/geogebra-print.pdf';
        const file = fileIo.openSync(path,
          fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
        fileIo.writeSync(file.fd, copy.buffer as ArrayBuffer);
        fileIo.closeSync(file);
        const uri: string = fileUri.getUriFromPath(path);
        print.print([uri], this.hostContext!).catch(() => {
          this.toast('当前设备不支持打印');
        });
      } catch (e) {
        this.toast('当前设备不支持打印');
      }
    }).catch(() => {
      this.toast('当前系统版本暂不支持打印，请使用“导出图片”');
    });
  }

  // ---------------------------------------------------------------------
  // 返回键：先关闭网页弹层/主菜单 -> 网页后退 -> 双击退出
  // ---------------------------------------------------------------------

  private handleBackPress(): void {
    if (this.showError) {
      if (this.controller.accessBackward()) {
        this.showError = false;
        this.controller.backward();
      } else {
        this.exitApp();
      }
      return;
    }
    if (this.handlingBack) {
      return;
    }
    if (!this.pageReady) {
      this.exitApp();
      return;
    }
    this.handlingBack = true;
    this.controller.runJavaScript(this.closePopupJs).then((result: string) => {
      this.handlingBack = false;
      if (result === 'true' || result === '"true"') {
        return;
      }
      if (this.controller.accessBackward()) {
        this.controller.backward();
        return;
      }
      const now: number = Date.now();
      if (now - this.lastBackPressTime <= EXIT_CONFIRM_INTERVAL_MS) {
        this.exitApp();
      } else {
        this.lastBackPressTime = now;
        this.toast('再按一次退出');
      }
    }).catch(() => {
      this.handlingBack = false;
      this.exitApp();
    });
  }

  private exitApp(): void {
    if (this.hostContext !== null) {
      try {
        this.hostContext.terminateSelf();
      } catch (e) {
        // ignore
      }
    }
  }
}
