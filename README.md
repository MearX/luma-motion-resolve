# 映颜 Luma Motion 1.4.1

DaVinci Resolve 的人像美颜 OpenFX 插件，适用于 Apple Silicon Mac 和 macOS 14 及以上版本。使用 Metal 处理画面，在本机运行人脸检测和关键点模型。建议在显示色彩空间的 SDR 画面上使用。

[下载 1.4.1 安装包](https://github.com/MearX/luma-motion-resolve/releases/download/v1.4.1/LumaMotion-1.4.1-mac-arm64.zip) · [版本记录](https://github.com/MearX/luma-motion-resolve/releases/tag/v1.4.1)

## 安装与使用

1. 保存工程并退出 DaVinci Resolve，解压安装包。
2. 在访达中按 ⇧⌘G，前往 `/Library/OFX/Plugins/`，将整个 `LumaMotion141.ofx.bundle` 放入该目录。
3. 重启 DaVinci Resolve，搜索 **Luma Motion 1.4.1**。若片段已有旧版，请先停用旧版，避免叠加。
4. 调好参数后，在「一键风格 → 保存与改名」中选位置、填名称并保存。风格保存在当前用户的 Mac 上，支持四个位置。

安装包使用本地临时签名，未经 Apple 公证。下载后 macOS 可能会阻止加载，可使用以下方式从源码本地构建。

## 这个版本的变化

基于 1.4，仅调整发际线。按头部方向估计前发与皮肤的边界，让头顶保持稳定，拉伸额前的头发。发际线向右调低，向左调高。可在「查看 → 头发移动范围」检查作用区域，导出前切回「成片」。逆光、严重遮挡及头发与皮肤反差不足时，调整幅度可能减弱。

原有的脸型调整、面部跟踪、磨皮、肤色、法令纹和自定义风格逻辑均保留。

## 从源码构建

需要 Apple Silicon Mac、Xcode Command Line Tools 和随 DaVinci Resolve 安装的 OpenFX SDK。下载并解压整个仓库，在仓库根目录运行以下命令。

```sh
bash build.sh
```

脚本检查依赖包的 SHA-256，解压到独立的构建目录，编译并验证插件签名及 OFX 入口，生成 `dist/LumaMotion-1.4.1-mac-arm64.zip`。构建不会自动安装插件。

- `Plugin.cpp` 与 `Styles.*` 负责 OFX 接口和本地风格管理。
- `Mesh.*`、`Motion.hpp` 和 `Portrait.*` 负责人脸定位、跟踪和渲染调度。
- `Studio.metal` 与 `Fringe.metal` 分别实现原有画面处理和独立前发调整。
- `Dependencies-1.4.1.zip` 包含 ONNX Runtime 1.22.0、两个人脸模型、构建依赖及第三方许可。许可和说明位于压缩包的 `licenses/`、`runtime/` 与 `models/` 目录。

## 安装包校验

发布页 macOS arm64 安装包的 SHA-256 为 `a693bf0688bd645250d3d1d23fb05634737187a475f5a1ec73cc8c96a1549eaf`。
