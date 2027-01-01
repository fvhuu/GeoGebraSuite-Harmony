#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""从官方 GeoGebra Calculator Suite 桌面离线包提取 HarmonyOS 版所需的离线网页资源。

用法（三选一）：
    python3 tools/prepare_suite_assets.py --nupkg GeoGebra_Calculator-6.0.9400-full.nupkg
    python3 tools/prepare_suite_assets.py --asar  /path/to/app.asar
    python3 tools/prepare_suite_assets.py --html  /path/to/extracted/html

输出目录默认为 entry/src/main/resources/rawfile/suite/（与 HarmonyOS 工程结构对应）。
  同时在 rawfile/ 下放置 ggb_suite_enhance.js 与 close_popup.js（若 tools/ 下存在）。

做了什么：
  1. 从 .nupkg（本质是 zip，内含 lib/net45/resources/app.asar）或 app.asar 里，
     用纯 Python 解析 asar 头部并读取 html/ 下的文件（无需 Node / asar CLI）。
  2. 只取套件运行必需子集：suite.html、css/、webfonts/、web3d/（保留 5 个语言包）。
  3. 修补 suite.html：去掉外链 favicon、去掉 <!--INMOBITAG-->、去掉 Service Worker 注册。
  4. 用 tools/android_platform.js 替换桌面版 platform.js（去掉 Electron 的 window.ipc 依赖，沿用与 Android 版相同的 window.GeoGebraApp 桥协议）。
  5. 把 ggb.ico 复制为 favicon.ico。

官方安装包下载地址（示例）：
    https://download.geogebra.org/installers/6.0/suite/GeoGebra_Calculator-6.0.9400-full.nupkg
"""
import argparse
import io
import json
import os
import re
import shutil
import struct
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
DEFAULT_OUT = os.path.join(ROOT, "entry", "src", "main", "resources", "rawfile", "suite")
KEEP_LANG_PACKS = {"en", "en-GB", "en-AU", "zh-CN", "zh-TW"}

FAVICON_LINKS = (
    '<link rel="shortcut icon" href="https://www.geogebra.org/apps/icons/suite.ico" type="image/x-icon">',
    '<link rel="icon" href="https://www.geogebra.org/apps/icons/suite.ico" type="image/x-icon">',
    "<!--INMOBITAG-->",
)
SW_RE = re.compile(r'if \(location\.protocol === "https:"\) \{\n(?:.*\n)*?\}\n')


class AsarArchive(object):
    """极简 asar 读取器（Electron asar：16 字节头 + JSON 目录 + 连续文件数据）。"""

    def __init__(self, fileobj):
        self.f = fileobj
        self.f.seek(0)
        head = self.f.read(16)
        if len(head) < 16:
            raise ValueError("不是有效的 asar 文件（头部过短）")
        a, b, c, d = struct.unpack("<4I", head)
        self.header = json.loads(self.f.read(d).decode("utf-8"))
        self.base = 8 + b  # 文件数据区起始偏移

    def list_files(self, prefix=""):
        """返回 [(相对路径, 元数据)]，路径形如 html/suite.html。"""
        out = []

        def walk(node, path):
            for name, meta in node.get("files", {}).items():
                p = path + "/" + name if path else name
                if "files" in meta:
                    walk(meta, p)
                else:
                    if not meta.get("link"):
                        out.append((p, meta))

        walk(self.header, prefix)
        return out


def _open_asar_from_nupkg(nupkg_path):
    """从 .nupkg（zip）里读出 app.asar 的字节。"""
    z = zipfile.ZipFile(nupkg_path)
    names = [n for n in z.namelist() if n.lower().endswith("app.asar")]
    if not names:
        raise SystemExit("nupkg 内找不到 app.asar：%s" % nupkg_path)
    # 优先 lib/net45/resources/app.asar
    names.sort(key=lambda n: (0 if "net45/resources/app.asar" in n else 1, len(n)))
    data = z.read(names[0])
    print("nupkg -> %s (%.1f MB)" % (names[0], len(data) / 1e6))
    return io.BytesIO(data)


def _patch_suite_html(html):
    for frag in FAVICON_LINKS:
        html = html.replace(frag, "")
    html2, n = SW_RE.subn("/* android-offline: service worker 注册已移除 */\n", html, count=1)
    if n != 1:
        print("警告: 未匹配到 service worker 注册代码块（官方页面结构可能已变化）", file=sys.stderr)
    return html2


def _is_wanted(path):
    """path 为 asar 内相对路径，如 html/suite.html。"""
    if not path.startswith("html/"):
        return False
    rel = path[len("html/"):]
    if rel in ("suite.html", "ggb.ico"):
        return True
    if rel.startswith("platform.js"):
        return False  # 由 android_platform.js 替换
    if rel.startswith("css/") or rel.startswith("webfonts/") or rel.startswith("web3d/"):
        base = os.path.basename(rel)
        if base.startswith("properties_keys_") and base.endswith(".js"):
            lang = base[len("properties_keys_"):-len(".js")]
            return lang in KEEP_LANG_PACKS
        return True
    return False


def _write_file(dst, data):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    with open(dst, "wb") as f:
        f.write(data)


def _install_extras(out_dir):
    """把注入脚本放到 rawfile 根目录（与 suite/ 同级）。"""
    raw_dir = os.path.dirname(out_dir)
    for fn in ("ggb_suite_enhance.js", "close_popup.js"):
        src = os.path.join(HERE, fn)
        if os.path.exists(src):
            shutil.copyfile(src, os.path.join(raw_dir, fn))


def main():
    ap = argparse.ArgumentParser(description="Prepare offline GeoGebra Suite web assets for HarmonyOS")
    src = ap.add_mutually_exclusive_group(required=True)
    src.add_argument("--nupkg", help="官方 GeoGebra_Calculator-*-full.nupkg 路径")
    src.add_argument("--asar", help="已解包的 app.asar 路径")
    src.add_argument("--html", help="已解包的 html/ 目录（例如 asar 解包后的 html 文件夹）")
    ap.add_argument("--out", default=DEFAULT_OUT, help="输出目录（默认 entry/src/main/resources/rawfile/suite）")
    args = ap.parse_args()

    out_dir = os.path.abspath(args.out)
    platform_js = os.path.join(HERE, "android_platform.js")
    if not os.path.exists(platform_js):
        raise SystemExit("缺少 tools/android_platform.js")

    if args.html:
        html_dir = os.path.abspath(args.html)
        if os.path.basename(html_dir) == "html":
            html_root = os.path.dirname(html_dir)
        else:
            html_root = None
            html_dir = html_dir  # 直接给定 html 目录
        if not os.path.exists(os.path.join(html_dir, "suite.html")):
            raise SystemExit("在 %s 下找不到 suite.html" % html_dir)
        if os.path.exists(out_dir):
            shutil.rmtree(out_dir)
        os.makedirs(out_dir)
        n = 0
        for dirpath, _dirs, files in os.walk(html_dir):
            for fn in files:
                fp = os.path.join(dirpath, fn)
                rel = os.path.relpath(fp, html_dir).replace(os.sep, "/")
                if not _is_wanted("html/" + rel):
                    continue
                dst = os.path.join(out_dir, rel)
                if rel == "suite.html":
                    with open(fp, "r", encoding="utf-8") as f:
                        html = f.read()
                    _write_file(dst, _patch_suite_html(html).encode("utf-8"))
                else:
                    _write_file(dst, open(fp, "rb").read())
                n += 1
        ico = os.path.join(html_dir, "ggb.ico")
        shutil.copyfile(ico, os.path.join(out_dir, "favicon.ico"))
        shutil.copyfile(platform_js, os.path.join(out_dir, "platform.js"))
        _install_extras(out_dir)
        _summary(out_dir, n + 2)
        return

    if args.nupkg:
        stream = _open_asar_from_nupkg(args.nupkg)
        label = args.nupkg
    else:
        stream = open(args.asar, "rb")
        label = args.asar

    ar = AsarArchive(stream)
    if os.path.exists(out_dir):
        shutil.rmtree(out_dir)
    os.makedirs(out_dir)
    n = 0
    total = 0
    for path, meta in ar.list_files():
        if not _is_wanted(path):
            continue
        rel = path[len("html/"):]
        if rel == "ggb.ico":
            data = ar.read(meta)
            _write_file(os.path.join(out_dir, "favicon.ico"), data)
            continue
        data = ar.read(meta)
        if rel == "suite.html":
            data = _patch_suite_html(data.decode("utf-8")).encode("utf-8")
        _write_file(os.path.join(out_dir, rel), data)
        n += 1
        total += len(data)
    shutil.copyfile(platform_js, os.path.join(out_dir, "platform.js"))
    _install_extras(out_dir)
    _summary(out_dir, n + 2)


def _summary(out_dir, n):
    total = 0
    count = 0
    for dirpath, _d, files in os.walk(out_dir):
        for fn in files:
            count += 1
            total += os.path.getsize(os.path.join(dirpath, fn))
    print("已生成 %s：%d 个文件，共 %.1f MB（来源：%s）" % (out_dir, count, total / 1e6, "ok"))
    for need in ("suite.html", "platform.js", "favicon.ico", "web3d/web3d.nocache.js"):
        if not os.path.exists(os.path.join(out_dir, need)):
            raise SystemExit("生成结果缺少 %s，请检查输入包是否完整" % need)


# 给 AsarArchive 增加按元数据读取文件内容的便捷方法
def _asar_read(self, meta):
    self.f.seek(self.base + int(meta["offset"]))
    return self.f.read(meta["size"])


AsarArchive.read = _asar_read


if __name__ == "__main__":
    main()