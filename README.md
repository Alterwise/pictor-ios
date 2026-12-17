<p align="center">
  <img src="Pictor/Assets.xcassets/AppIcon.appiconset/icon-1024.png" width="112" height="112" alt="Pictor 图标">
</p>

<h1 align="center">Pictor for iOS</h1>

<p align="center">截完图以后的那一半：标注、打码、识别文字、美化、拼长图，都在 iPhone 和 iPad 上做完。</p>

<p align="center"><a href="README.en.md">English ›</a></p>

Mac 版在 [Alterwise/pictor](https://github.com/Alterwise/pictor)。iOS 不允许 App 截别的 App 的屏，所以这里不管截图，只管截完之后的事。

还没上架 App Store，要用的话自己拿 Xcode 编译，步骤在下面。

## 功能

只用 Apple 自带的框架，没有第三方依赖。图片和识别出的文字只留在这台设备上。界面中英双语，跟随系统语言（快捷指令的动作标题目前只有中文）。

- **打开图片**：从相册选、打开最近一张截图、粘贴，或者在系统截图编辑器和「照片」里点分享 › Pictor。也有快捷指令动作，可以绑到「轻点背面」。
- **标注**：方框、椭圆、箭头、直线、画笔、高亮、文字、序号、马赛克、模糊、放大镜、聚光灯、裁剪、测量。双指缩放，能选中、拖动、改大小、撤销。
- **自动打码**：找出图里的手机号、邮箱等敏感信息，一次盖住。
- **识别**：取出文字和二维码，用系统翻译做中英互译。
- **取色**：点图上任意位置，复制颜色值。
- **美化**：背景、留白、圆角、阴影，可选 Mac 窗口、浏览器、笔记本、手机外壳。
- **拼长图**：几张有重叠的截图拼成一张，重复的顶栏和底栏只留一次。
- **对比**：两张图左右并排、叠加，或者把不同的像素标红。
- **录屏转 GIF**：选一段视频，剪掉头尾，转成 GIF 或存成新视频。
- **历史**：留一份处理过的图，能按图里的文字搜。主屏幕小组件显示最近几张。

## 编译

要求 iOS 18 或更新。目前用 Xcode 27.1 编译过。

**模拟器**：打开 `PictorIOS.xcodeproj`，选 scheme `PictorIOS` 和一台模拟器，运行。

**真机**：

1. 点工程，给 `PictorIOS`、`PictorShare`、`PictorWidget` 三个 target 都选上自己的签名团队。
2. 提示 Bundle ID 被占用时，在工程的 Build Settings 里改 `PICTOR_BUNDLE_ID`，三个 target 的 Bundle ID 和 App Group 会跟着变。
3. 选上手机，运行。

分享扩展和小组件靠 App Group 和 App 传文件，签名团队不支持 App Group 时这两项用不了，App 本身不受影响。

用启动参数可以直接打开示例：`-demo`（标注）、`-demo-stitch`（拼长图）、`-demo-compare`（对比）、`-demo-history`（历史）、`-demo-gif`（录屏转 GIF）。

## 目录

```text
PictorIOS.xcodeproj
Pictor/       App 界面
Share/        分享扩展
Widget/       小组件
Shared/       三个 target 共用：App Group、中英文案
Config/       Info.plist 和 entitlements
PictorKit/    Swift 包，不依赖 UIKit，单测在 Mac 上直接跑
  PictorCore    标注文档、拼图、敏感信息识别、文件和历史、出图排版
  PictorRender  画图和导出、标注交互、识别文字、处理视频
scripts/      隐私检查、生成图标
```

跑单测：

```bash
swift test --package-path PictorKit
```

PictorCore 拷自 Mac 版 v0.1.5，PictorRender 是按 Mac 版的画图代码改写的。之后两边各自维护。

提交前启用隐私检查，它会拦下本机路径、邮箱、签名团队这类内容：

```bash
git config core.hooksPath .githooks
```

## 许可证

[MIT](LICENSE)
