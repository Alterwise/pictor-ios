<p align="center">
  <img src="Pictor/Assets.xcassets/AppIcon.appiconset/icon-1024.png" width="112" height="112" alt="Pictor icon">
</p>

<h1 align="center">Pictor for iOS</h1>

<p align="center">Everything after the screenshot: annotate, redact, read text, beautify and stitch, on iPhone and iPad.</p>

<p align="center"><a href="README.md">中文 ›</a></p>

The Mac app lives in [Alterwise/pictor](https://github.com/Alterwise/pictor). iOS doesn't let an app capture other apps, so this one starts where the system screenshot ends.

It isn't on the App Store yet. To use it, build it with Xcode as described below.

## Features

Apple frameworks only, no third-party dependencies. Images and recognized text stay on the device. The interface is in English and Chinese and follows the system language (Shortcuts action titles are Chinese only for now).

- **Open an image**: pick from Photos, open the latest screenshot, paste, or use Share › Pictor from the screenshot editor or Photos. There are Shortcuts actions too, which you can bind to Back Tap.
- **Annotate**: rectangle, ellipse, arrow, line, pen, highlighter, text, number, mosaic, blur, magnifier, spotlight, crop, measure. Pinch to zoom; select, move, resize and undo.
- **Auto redact**: finds phone numbers, email addresses and other sensitive text and covers them in one go.
- **Recognize**: extracts text and QR codes, and translates between Chinese and English with the system translator.
- **Eyedropper**: tap anywhere on the image to copy its color.
- **Beautify**: background, padding, rounded corners and shadow, with optional Mac window, browser, laptop and phone frames.
- **Stitch**: joins overlapping screenshots into one long image and keeps repeated top and bottom bars only once.
- **Compare**: two images side by side, overlaid, or with differing pixels marked in red.
- **Video to GIF**: trim a video and turn it into a GIF or a shorter video.
- **History**: keeps a copy of what you've worked on, searchable by the text in the image. A Home Screen widget shows the latest ones.

## Build

Requires iOS 18 or later. Built with Xcode 27.1 so far.

**Simulator**: open `PictorIOS.xcodeproj`, choose the `PictorIOS` scheme and a simulator, and run.

**Device**:

1. Select the project and set your signing team on all three targets: `PictorIOS`, `PictorShare` and `PictorWidget`.
2. If the bundle ID is taken, change `PICTOR_BUNDLE_ID` in the project's build settings. The bundle IDs and App Group of all three targets follow it.
3. Choose your device and run.

The share extension and widget exchange files with the app through an App Group. If your signing team can't use App Groups, those two won't work; the app itself still does.

Launch arguments open sample content: `-demo` (annotate), `-demo-stitch`, `-demo-compare`, `-demo-history` and `-demo-gif`.

## Layout

```text
PictorIOS.xcodeproj
Pictor/       App UI
Share/        Share extension
Widget/       Home Screen widget
Shared/       Used by all three targets: App Group, localized strings
Config/       Info.plist files and entitlements
PictorKit/    Swift package without UIKit; its tests run on the Mac
  PictorCore    Annotation document, stitching, sensitive text, files and history, layout
  PictorRender  Drawing and export, annotation gestures, text recognition, video
scripts/      Privacy check, icon generator
```

Run the tests:

```bash
swift test --package-path PictorKit
```

PictorCore was copied from the Mac app at v0.1.5, and PictorRender was adapted from its drawing code. The two apps are maintained separately from here on.

Turn on the privacy check before you commit. It blocks local paths, email addresses, signing teams and the like:

```bash
git config core.hooksPath .githooks
```

## License

[MIT](LICENSE)
