# GeoGebra 计算器套件 · 离线移植版（HarmonyOS）

把官方桌面离线版 **GeoGebra Calculator Suite 6.0.940.0** 移植为 HarmonyOS 应用：Stage 模型 + ArkTS 原生容器（ArkWeb）+ 内置官方 3D 图形引擎（web3d）离线资源，**安装即用、完全离线**，并针对鸿蒙手机、平板与 2in1 设备做了适配。

> 非官方项目。GeoGebra 及其相关资源、商标归 GeoGebra GmbH 所有，本项目与官方无关。

## 功能与适配

- **100% 离线**：官方套件的 29 MB 网页资源全部打包在 `entry/src/main/resources/rawfile/suite/`。页面通过虚拟域名 `https://appassets.androidplatform.net/suite.html` 加载，由 ArkWeb `onInterceptRequest` 从 rawfile 本地响应；任何非内置域名的请求一律返回 404，页面导航由 `onLoadIntercept` 限制在内置域名内（应用虽按 Web 组件要求声明了 `ohos.permission.INTERNET`，但实际运行不访问互联网）。
- **桌面引擎原样移植**：使用官方桌面离线包的 web3d 引擎（图形、几何、CAS、表格、概率、3D 等），不是手机网页版。
- **手机 / 平板 / 2in1 适配**：
  - `deviceTypes` 同时声明 `phone`、`tablet`、`2in1`，支持横竖屏自动旋转；
  - WebView 禁用缩放、开启 `metaViewport`、关闭深色强制反色，跟随套件自带的响应式布局；
  - 返回键逐层处理：先关闭主菜单 / 网页对话框 / 设置侧滑面板 → 网页历史后退 → 2 秒内双击退出；
  - 注入触控优化样式：隐藏点击高亮、禁止过度滚动回弹、细化滚动条；
  - 顶部原生细进度条 + 加载失败时的原生错误页与「重新加载」。
- **本地文件读写**：
  - 套件主菜单「打开」被替换为 HarmonyOS 系统文件选择器（`DocumentViewPicker`），校验 ZIP 魔数后经 `ggbApplet.setBase64()` 载入 `.ggb/.ggs/.ggt`；
  - 「本地保存」与「导出图片 → 下载」通过 `window.ggbExportFile` 钩子把 Blob 分块经 JS 桥传回原生，再用 `DocumentViewPicker.save()` 写入用户选择的位置。
- **打印**：套件内「打印」走 ArkWeb `createPdf()` 生成 A4 PDF，再交给系统打印服务（可选真实打印机或另存 PDF）。部分无打印能力的设备会给出提示，可改用「导出图片」。
- **界面净化**：隐藏登录、分享、在线保存、分发等联网入口；帮助/版权等官方外链通过系统浏览器打开。
- **应用信息**：包名 `com.geogebra.suite.offline`，版本 `6.0.940.0`（versionCode `6000940`），编译 SDK API 18（HarmonyOS 5.1.0），最低兼容 API 12（HarmonyOS 5.0.0）。

## 仓库结构

```
AppScope/
  app.json5                              # 应用包名、版本、图标、名称
  resources/base/element/string.json     # 应用名「GeoGebra 计算器套件」
  resources/base/media/                  # 分层图标（background / foreground）
entry/
  build-profile.json5
  src/main/module.json5                  # deviceTypes、权限（PRINT）、Ability 配置
  src/main/ets/
    entryability/EntryAbility.ets        # 窗口入口、系统栏配色
    pages/Index.ets                      # ArkWeb 容器：离线拦截、JS 桥、文件、打印、返回键
    common/GeoGebraBridge.ets            # JS 桥对象（window.GeoGebraApp）
  src/main/resources/
    rawfile/suite/                       # 官方离线网页资源（由 Android 移植工程准备脚本生成）
    rawfile/ggb_suite_enhance.js         # 注入脚本：导出钩子、菜单净化、在线入口隐藏
    rawfile/close_popup.js               # 返回键关闭网页弹层的脚本
    base/media/                          # 应用图标与启动图标
tools/
  prepare_suite_assets.py                # 从官方 nupkg/asar 生成 rawfile/suite/ 与注入脚本
  android_platform.js                    # 离线版 platform.js（替换桌面 Electron 版本）
  ggb_suite_enhance.js / close_popup.js  # 注入脚本源文件（构建前复制到 rawfile/）
  make_harmony_icons.py                  # 程序化生成鸿蒙分层图标（需 Pillow）
docs/
  使用说明.md
```

## 构建

环境：HarmonyOS Command Line Tools 5.1.0.840（内置 SDK API 18、hvigor 5.18.5、ohpm）与 JDK 17。

```bash
export DEVECO_SDK_HOME=<command-line-tools>/sdk
export JAVA_HOME=<jdk-17>
export PATH=<command-line-tools>/bin:$JAVA_HOME/bin:$PATH

cd GeoGebraSuite-Harmony
# 可选：从官方离线包重新生成 rawfile/suite/（仓库已包含生成好的资源）
# python3 tools/prepare_suite_assets.py --nupkg /path/GeoGebra_Calculator-6.0.9400-full.nupkg
hvigorw assembleHap --mode module -p product=default -p buildMode=release --no-daemon
# 产物：entry/build/default/outputs/default/entry-default-unsigned.hap
```

也可用 DevEco Studio 打开本目录，连接华为账号后使用「自动签名」并直接运行到真机或模拟器。

### 关于签名

- 命令行直接构建出的 HAP 为 **unsigned（未签名）**，这是因为签名需要开发者证书与 Profile，仓库中不包含任何华为账号签名材料。
- 未签名 HAP 不能直接安装到零售 HarmonyOS 设备；请在 DevEco Studio 中打开工程，使用 *File → Project Structure → Signing Configs → Automatically generate signature* 生成调试签名后再 `Run`，或购买/申请发布证书后配置 `build-profile.json5` 的 `signingConfigs` 再执行 `hvigorw assembleHap`。
- 源码与离线资源完整包含在工程内，可离线复现构建。

## 实现要点

| 能力 | HarmonyOS 实现 |
| --- | --- |
| 离线资源映射 | `Web.onInterceptRequest` 读取 `resourceManager.getRawFileContentSync('suite' + path)`，按扩展名设置 MIME，返回 `WebResourceResponse`；主域之外的请求返回 404 |
| JS 原生桥 | `Web.javaScriptProxy` 注入 `GeoGebraApp`，方法：`beginSave` / `appendChunk` / `finishSave` / `printPage` / `openFilePicker` / `openExternal` / `toast` |
| 页面启动 | `onPageEnd` 注入 `ggb_suite_enhance.js`，随后应用待打开的 `.ggb` 文件 |
| 保存文件 | Base64 解码 → `DocumentViewPicker.save()` → `fileIo.writeSync` |
| 打开文件 | `DocumentViewPicker.select()` → 读取并校验 `PK` 魔数（上限 40 MB）→ Base64 → `window.ggbApplet.setBase64()` |
| 打印 | `WebviewController.createPdf()` → 缓存为 `geogebra-print.pdf` → `print.print()` |
| 返回键 | `onBackPress()` → `runJavaScript(close_popup.js)` → `accessBackward/backward` → 双击退出 |
| 外链 | `onLoadIntercept` 拦截主框架导航，仅放行 `*.geogebra.org` 交给 `UIAbilityContext.openLink()` |
| 网页文件选择 | `onShowFileSelector` 调用系统文件选择器回填 `FileSelectorResult` |

## 许可与声明

- 本项目仅为个人学习与技术研究用途的第三方移植，**非 GeoGebra 官方发布**；GeoGebra 名称、商标、软件及网页资源版权归 GeoGebra GmbH 所有。
- 本工程代码采用 [MIT License](LICENSE)；该许可不涵盖随工程打包的 GeoGebra 官方资源，使用这些资源请遵守 GeoGebra 的许可条款（非商业使用等）。
- 未上架任何应用商店，请勿用于商业分发。
