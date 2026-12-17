// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PictorKit",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "PictorCore", targets: ["PictorCore"]),
        .library(name: "PictorRender", targets: ["PictorRender"]),
    ],
    targets: [
        // 纯逻辑：标注文档、长图拼接、敏感信息识别、文件和历史、出图排版。不依赖 UIKit，可单测。
        .target(name: "PictorCore"),
        // 画底图和标注、导出图片、标注交互、识别文字、处理视频。不依赖 UIKit，单测能在 Mac 上直接跑。
        .target(
            name: "PictorRender",
            dependencies: ["PictorCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "PictorCoreTests", dependencies: ["PictorCore"]),
        .testTarget(name: "PictorRenderTests", dependencies: ["PictorCore", "PictorRender"]),
    ]
)
