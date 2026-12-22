# ImageForge · 图片与矢量格式工坊

一个**双击即用、完全离线**的格式转换工具：图片格式互转 + 压缩/缩放/水印，以及基于开源引擎 TraceDraw 的 **CDR 高版本转低版本** 与 **SVG / PDF / AI / EPS / DXF 等矢量格式互转**。

图片全程在本机浏览器处理，矢量文件由本地回环服务调用 TraceDraw 处理，**不上传任何文件**。

## 功能

### 图片（纯浏览器，单文件离线）
- 输出：PNG / JPG / WebP / GIF / BMP / ICO / AVIF（依浏览器能力）
- 拖拽批量导入、`Ctrl+V` 粘贴截图、缩略图队列与实时预览
- 质量压缩、7 种缩放/裁剪模式、旋转、水平/垂直翻转
- 透明背景填充、九宫格文字水印（字号/透明度/颜色/倾斜）
- 文件名前后缀、单张下载、批量 ZIP 打包（中文文件名正常）

### 矢量格式（本地 TraceDraw 引擎）
- **输入 17 种**：CDR / SVG / PDF / AI / EPS / DXF / CMX / TDraw / PS / PRN / PSD / EMF / WMF / PLT / TXT / RTF / DOCX
- **输出 14 种**：CDR（v7~v27 共 21 个版本）/ SVG / PDF / EPS / DXF / PNG / PSD / EMF / WMF / HTML / TDraw / PS / PRN / PLT
- CDR 原生写低版本：CorelDRAW 7 / 8 / 9 / 10 / 11 / 12 / X3 / X4 / X5 / X6 / X7 / X8 / 2019~2027
- PNG 输出可设 DPI，多页文件可指定页码
- 批量转换、单张下载、ZIP 打包；输出做魔数与版本头校验，同名文件自动编号

## 三种使用方式

### 1. 网页版（最简单）
双击 `ImageForge.html`，用 Chrome / Edge 打开即可。**图片转换全部功能可用，无需安装任何东西、无需联网**。
若需要矢量格式转换，请点顶栏「矢量格式转换」，按提示启动本地引擎。

### 2. 便携包（矢量功能完整，免 Python）
解压 `ImageForge-Portable.zip`，双击 **`start_cdr_bridge.bat`**：
- 自动启动本地引擎（仅 Windows 自带 PowerShell，不依赖 Python / Node）
- 自动打开 `http://127.0.0.1:17865/`，即完整工具界面
- 如果端口被占用，会自动向后寻找可用端口并在浏览器地址栏带上 `?api=...`

### 3. 便携 EXE（单文件）
双击 `ImageForge-Portable.exe`：自解压后自动启动本地引擎并打开浏览器。
首次运行 Windows SmartScreen 可能提示"未知发布者"，选择"更多信息 → 仍要运行"即可（未签名程序常见提示）。

### 4. 源码运行（开发）
```bat
:: 免 Python 依赖（推荐）
start_cdr_bridge.bat

:: 或使用 Python 版引擎
python cdr_bridge.py
```
Python 版引擎监听 `127.0.0.1:17865`，接口与 PowerShell 版一致。

## 目录结构

```
ImageForge.html           单文件网页版（含全部界面与图片编码引擎）
ImageForge.Server.ps1     零依赖本地矢量引擎（Windows PowerShell）
cdr_bridge.py             Python 版本地矢量引擎（开发/备用）
start_cdr_bridge.bat       一键启动器（零依赖）
tracedraw/
  tracedraw-cli.exe       开源矢量引擎 CLI（Apache-2.0 / MIT）
  tracedraw.exe           开源矢量引擎 GUI（可选）
dist/                     发布产物（便携 EXE / ZIP / 网页版）
README.md                 本文档
```

## 技术实现

- 图片编码全部内联在单个 HTML 中：GIF（中位切分量化 + LZW）、多尺寸 ICO、24/32 位 BMP、UTF-8 Store 模式 ZIP 均为原生 JavaScript 实现，零外部依赖。预留 `state.avifEncoder` 扩展点可接入 `@jsquash/avif` WASM。
- 矢量转换使用 GitHub 开源项目 [`tracedraw/tracedraw`](https://github.com/tracedraw/tracedraw) 的 `tracedraw-cli.exe`：读取 v1~v27、写出 v7~v27，不依赖 CorelDRAW 安装。
- 本地服务只监听 `127.0.0.1`，文件以 base64 经本地 HTTP 传给引擎，转换在临时目录完成并立即删除，不产生网络外发。

## 二次开发

- 新增图片输出格式：在 `FORMATS` 数组加一项，并在 `renderOne()` 的编码分支中实现编码。
- 新增矢量输出格式：在 `ImageForge.Server.ps1` 与 `cdr_bridge.py` 的 `OUTPUT_FORMATS` 加一项（`tracedraw-cli` 支持的扩展名见其 README）。
- 自定义端口：设置环境变量 `IMAGEFORGE_PORT`；前端可用 `?api=http://127.0.0.1:<端口>` 指定引擎地址。

## 许可与致谢

- 本项目源码：MIT License。
- `tracedraw/tracedraw`：Apache-2.0 / MIT，版权归其作者所有；便携包内附其原始许可证文件。
- CorelDRAW 是 Corel Corporation 的商标；本项目与 Corel 无关联。

## 已知限制

- AVIF 输出依赖浏览器原生编码支持；本机 Chrome 不支持时按钮会禁用，可改用 WebP（压缩率接近）。
- HEIC 输入依赖浏览器解码能力，Chrome 原生不支持。
- 矢量转换引擎为 Windows x64 程序；网页版本身跨平台可用，但矢量功能需 Windows 本地引擎。
- 端口 17865~17874 均被占用时会提示无法启动，可关闭占用程序或设置 `IMAGEFORGE_PORT`。

## GitHub 仓库与下载

- 仓库：<https://github.com/mrzhaolx/imageforge>
- 最新 Release：<https://github.com/mrzhaolx/imageforge/releases/latest>
- 直接下载：
  - [ImageForge-Portable.exe](https://github.com/mrzhaolx/imageforge/releases/download/v1.0.0/ImageForge-Portable.exe)（6.5 MB，双击即用）
  - [ImageForge-Portable.zip](https://github.com/mrzhaolx/imageforge/releases/download/v1.0.0/ImageForge-Portable.zip)（10.7 MB，完整便携包）
  - [ImageForge-Web.zip](https://github.com/mrzhaolx/imageforge/releases/download/v1.0.0/ImageForge-Web.zip)（25 KB，单文件网页版）

`publish_github.bat` 保留作为本地重新发布/更新 Release 的脚本（需本机安装并登录 GitHub CLI）。
