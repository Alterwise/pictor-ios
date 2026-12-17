import PictorCore
import PictorRender
import SwiftUI

/// 要对比的两张图。
struct CompareJob {
    let a: CGImage
    let b: CGImage
}

/// 两张图对比，和 Mac 版一样三种看法：左右并排、叠在一起调上面那张的透明度、不同的像素标红。
/// 尺寸不同时按左上角对齐。双指缩放、拖动时两边一起动，双击复位。
struct CompareView: View {
    let job: CompareJob
    @Environment(\.dismiss) private var dismiss
    private enum Mode: Hashable { case side, overlay, difference }
    @State private var mode = Mode.side
    @State private var opacity = 0.5
    @State private var diff: ImageDiff.Result?
    @State private var diffFailed = false
    @State private var zoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero

    private var canvas: CGSize {
        CGSize(width: max(job.a.width, job.b.width), height: max(job.a.height, job.b.height))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $mode) {
                    Text(t("并排", "Side by side")).tag(Mode.side)
                    Text(t("叠加", "Overlay")).tag(Mode.overlay)
                    Text(t("差异", "Difference")).tag(Mode.difference)
                }
                .pickerStyle(.segmented).padding(.horizontal, 14).padding(.vertical, 8)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.secondarySystemBackground))
                    .contentShape(Rectangle())
                    .gesture(gestures)
                    .onTapGesture(count: 2) { withAnimation { zoom = 1; offset = .zero } }
                footer.frame(minHeight: 44).padding(.horizontal, 14)
            }
            .navigationTitle(t("对比", "Compare"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("关闭", "Close")) { dismiss() } } }
        }
        .task {
            let a = job.a, b = job.b
            diff = await Task.detached(priority: .userInitiated) { ImageDiff.compare(a, b) }.value
            diffFailed = diff == nil
        }
    }

    @ViewBuilder private var content: some View {
        switch mode {
        case .side:
            HStack(spacing: 2) {
                pane { k in picture(job.a, k) }
                pane { k in picture(job.b, k) }
            }
        case .overlay:
            pane { k in
                picture(job.a, k)
                picture(job.b, k).opacity(opacity)
            }
        case .difference:
            pane { k in
                picture(job.a, k).opacity(0.3)
                if let diff { picture(diff.mask, k) }
            }
            .overlay { if diff == nil, !diffFailed { ProgressView().controlSize(.large) } }
        }
    }

    @ViewBuilder private var footer: some View {
        switch mode {
        case .side:
            HStack {
                Text("\(job.a.width) × \(job.a.height)")
                Spacer()
                Text("\(job.b.width) × \(job.b.height)")
            }
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        case .overlay:
            HStack(spacing: 10) {
                Text(t("第 1 张", "First")).font(.caption)
                Slider(value: $opacity, in: 0...1).accessibilityLabel(t("第 2 张的不透明度", "Opacity of the second image"))
                Text(t("第 2 张", "Second")).font(.caption)
            }
        case .difference:
            if let diff {
                Text(diff.ratio == 0 ? t("两张一模一样", "The images are identical")
                                     : t("不同的像素占 \(percent(diff.ratio))（标红）", "\(percent(diff.ratio)) of pixels differ (in red)"))
                    .font(.callout.monospacedDigit())
            } else {
                Text(diffFailed ? t("比不了：图读不出来", "Couldn't compare these images") : t("正在逐像素比较…", "Comparing pixels…"))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    /// 很小的差异也别显示成 0%。
    private func percent(_ ratio: Double) -> String { ratio < 0.0001 ? "< 0.01%" : String(format: "%.2f%%", ratio * 100) }

    /// 一格画面：两张图共用一个「画布」（两张里较大的宽和高），整个放进格子，再按手势缩放。k 是每个像素多少点。
    private func pane<Content: View>(@ViewBuilder _ content: @escaping (CGFloat) -> Content) -> some View {
        GeometryReader { geometry in
            let k = min((geometry.size.width - 16) / canvas.width, (geometry.size.height - 16) / canvas.height)
            ZStack(alignment: .topLeading) { content(max(k, 0.0001)) }
                .frame(width: canvas.width * max(k, 0.0001), height: canvas.height * max(k, 0.0001), alignment: .topLeading)
                .scaleEffect(min(max(zoom * pinch, 1), 12))
                .offset(x: offset.width + drag.width, y: offset.height + drag.height)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .clipped()
    }

    private func picture(_ image: CGImage, _ k: CGFloat) -> some View {
        Image(decorative: image, scale: 1).resizable()
            .frame(width: CGFloat(image.width) * k, height: CGFloat(image.height) * k)
    }

    private var gestures: some Gesture {
        SimultaneousGesture(
            MagnifyGesture().updating($pinch) { value, state, _ in state = value.magnification }
                .onEnded { value in
                    zoom = min(max(zoom * value.magnification, 1), 12)
                    if zoom == 1 { withAnimation { offset = .zero } }
                },
            DragGesture().updating($drag) { value, state, _ in if zoom > 1 { state = value.translation } }
                .onEnded { value in
                    guard zoom > 1 else { return }
                    offset.width += value.translation.width
                    offset.height += value.translation.height
                }
        )
    }
}
