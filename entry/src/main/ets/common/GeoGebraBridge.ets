/**
 * 暴露给离线网页 JavaScript 的原生桥接对象（JS 侧名 window.GeoGebraApp）。
 *
 * 与 Android 版 WebBridge 保持同名同协议：
 *  - beginSave / appendChunk / finishSave：增强脚本把导出内容按 Base64 分块传过来
 *  - printPage：window.print() 被重定向到这里 -> ArkWeb createPdf + 系统打印
 *  - openFilePicker：主菜单「打开」-> 系统文件选择器
 *  - openExternal：帮助/版权等官方外链 -> 系统浏览器
 *  - toast：原生 Toast 提示
 */
class SaveSession {
  name: string;
  mime: string;
  chunks: string[] = [];

  constructor(name: string, mime: string) {
    this.name = name;
    this.mime = mime;
  }
}

export class GeoGebraBridge {
  onSaveFinish: (name: string, mime: string, base64: string) => void = () => {};
  onPrint: () => void = () => {};
  onOpenFile: () => void = () => {};
  onOpenExternal: (url: string) => void = () => {};
  onToast: (message: string) => void = () => {};

  private sessions: Map<string, SaveSession> = new Map();

  beginSave(id: string, name: string, mime: string): void {
    this.sessions.set(id, new SaveSession(name, mime));
  }

  appendChunk(id: string, chunk: string): void {
    const session: SaveSession | undefined = this.sessions.get(id);
    if (session) {
      session.chunks.push(chunk);
    }
  }

  finishSave(id: string): void {
    const session: SaveSession | undefined = this.sessions.get(id);
    if (!session) {
      return;
    }
    this.sessions.delete(id);
    this.onSaveFinish(session.name, session.mime, session.chunks.join(''));
  }

  printPage(): void {
    this.onPrint();
  }

  openFilePicker(): void {
    this.onOpenFile();
  }

  openExternal(url: string): void {
    this.onOpenExternal(url);
  }

  toast(message: string): void {
    this.onToast(message);
  }
}
