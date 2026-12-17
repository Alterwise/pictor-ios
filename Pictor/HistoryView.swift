import PictorCore
import PictorRender
import SwiftUI
import UniformTypeIdentifiers

/// 历史：缩略图网格，按天分组，新的在前；搜索框按图里的文字搜。点一张打开标注，长按出菜单，「选择」里能一次选几张。
struct HistoryView: View {
    let onOpen: (CGImage) -> Void
    let onCompare: (CGImage, CGImage) -> Void
    @ObservedObject private var store = HistoryStore.shared
    @State private var query = ""
    @State private var selecting = false
    @State private var selection: [String] = []
    @State private var share: [URL] = []
    @State private var deleting: [String] = []
    @State private var toast: String?

    private var results: [String] { query.trimmingCharacters(in: .whitespaces).isEmpty ? store.names : store.search(query) }

    /// 按天分组，保持新的在前。
    private var days: [(day: Date, names: [String])] {
        var groups: [(day: Date, names: [String])] = []
        for name in results {
            let day = Calendar.current.startOfDay(for: store.date(of: name))
            if groups.last?.day == day { groups[groups.count - 1].names.append(name) } else { groups.append((day, [name])) }
        }
        return groups
    }

    var body: some View {
        ScrollView {
            if store.pendingCount > 0 {
                Label(t("正在识别文字，还剩 \(store.pendingCount) 张", "Reading text, \(store.pendingCount) left"), systemImage: "text.viewfinder")
                    .font(.footnote).foregroundStyle(.secondary).padding(.top, 8)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 14) {
                ForEach(days, id: \.day) { group in
                    Section {
                        ForEach(group.names, id: \.self) { cell($0) }
                    } header: {
                        Text(title(of: group.day)).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(14)
        }
        .overlay { if results.isEmpty { emptyView } }
        .overlay(alignment: .top) {
            if let toast { Text(toast).font(.callout).padding(10).background(.regularMaterial, in: Capsule()).padding(.top, 8) }
        }
        .navigationTitle(t("历史", "History"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: t("搜图里的文字", "Search text in images"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(selecting ? t("取消", "Cancel") : t("选择", "Select")) { selecting.toggle(); selection = [] }
                    .disabled(store.names.isEmpty)
            }
            if selecting {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button(t("对比", "Compare")) { compare() }.disabled(selection.count != 2)
                    Spacer()
                    Button { share = selection.compactMap(store.folder.imageURL) } label: { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel(t("分享", "Share")).disabled(selection.isEmpty)
                    Spacer()
                    Button(role: .destructive) { deleting = selection } label: { Image(systemName: "trash") }
                        .accessibilityLabel(t("删除", "Delete")).disabled(selection.isEmpty)
                }
            }
        }
        .sheet(isPresented: Binding(get: { !share.isEmpty }, set: { if !$0 { share = [] } })) { ShareSheet(items: share) }
        .confirmationDialog(t("删除 \(deleting.count) 张图？删了不能恢复，相册里存过的不受影响。",
                              "Delete \(deleting.count) image(s)? This can't be undone. Copies in Photos stay."),
                            isPresented: Binding(get: { !deleting.isEmpty }, set: { if !$0 { deleting = [] } }), titleVisibility: .visible) {
            Button(t("删除", "Delete"), role: .destructive) {
                store.delete(deleting)
                deleting = []
                selecting = false
                selection = []
            }
        }
        .onAppear { store.refresh() }
    }

    @ViewBuilder private var emptyView: some View {
        if query.isEmpty {
            ContentUnavailableView(t("还没有历史", "No history yet"), systemImage: "clock.arrow.circlepath",
                                   description: Text(HistorySettings.enabled
                                       ? t("在 Pictor 里完成、分享过的图会留在这里，能按图里的文字搜。", "Images you finish or share in Pictor stay here, searchable by their text.")
                                       : t("历史在设置里关掉了。", "History is turned off in Settings.")))
        } else {
            ContentUnavailableView.search(text: query)
        }
    }

    private func title(of day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return t("今天", "Today") }
        if Calendar.current.isDateInYesterday(day) { return t("昨天", "Yesterday") }
        return day.formatted(.dateTime.year().month().day().weekday().locale(Locale(identifier: L10n.isChinese ? "zh-Hans" : "en")))
    }

    private func cell(_ name: String) -> some View {
        let picked = selection.firstIndex(of: name)
        return Button { tap(name) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HistoryThumbnail(image: store.thumbnail(name))
                    .overlay(alignment: .topTrailing) {
                        if selecting {
                            Image(systemName: picked == nil ? "circle" : "checkmark.circle.fill")
                                .font(.title3).symbolRenderingMode(.palette)
                                .foregroundStyle(.white, picked == nil ? Color.black.opacity(0.25) : Color.accentColor)
                                .shadow(radius: 1).padding(6)
                        }
                    }
                    .overlay { RoundedRectangle(cornerRadius: 10).stroke(Color.accentColor, lineWidth: picked == nil ? 0 : 3) }
                if let snippet = store.snippet(for: name, query: query) {
                    Text(snippet).font(.caption2).foregroundStyle(.primary).lineLimit(1)
                }
                Text(store.date(of: name), format: .dateTime.hour().minute()).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t("截图，\(store.date(of: name).formatted(date: .abbreviated, time: .shortened))",
                              "Screenshot, \(store.date(of: name).formatted(date: .abbreviated, time: .shortened))"))
        .accessibilityAddTraits(picked == nil ? [] : .isSelected)
        .contextMenu { if !selecting { menu(name) } }
        // iPad 分屏时可以把图直接拖进旁边的 App。
        .onDrag { store.folder.imageURL(name).flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider() }
    }

    @ViewBuilder private func menu(_ name: String) -> some View {
        Button { open(name) } label: { Label(t("标注", "Annotate"), systemImage: "pencil.tip.crop.circle") }
        Button {
            if let image = store.image(name) { Output.copy(image); show(t("已复制", "Copied")) }
        } label: { Label(t("复制", "Copy"), systemImage: "doc.on.doc") }
        Button { share = [store.folder.imageURL(name)].compactMap { $0 } } label: { Label(t("分享", "Share"), systemImage: "square.and.arrow.up") }
        Button {
            Task {
                guard let url = store.folder.imageURL(name), let data = try? Data(contentsOf: url) else { return }
                show(await Output.saveToPhotos(data) ? t("已存入相册", "Saved to Photos") : t("没存成：没有相册权限", "Not saved: no Photos access"))
            }
        } label: { Label(t("存相册", "Save to Photos"), systemImage: "photo.badge.plus") }
        Button(role: .destructive) { deleting = [name] } label: { Label(t("删除", "Delete"), systemImage: "trash") }
    }

    private func tap(_ name: String) {
        guard selecting else { open(name); return }
        if let i = selection.firstIndex(of: name) { selection.remove(at: i) } else { selection.append(name) }
    }

    private func open(_ name: String) {
        if let image = store.image(name) { onOpen(image) } else { show(t("这张图读不出来了", "Couldn't read that image")); store.refresh() }
    }

    private func compare() {
        guard selection.count == 2, let a = store.image(selection[0]), let b = store.image(selection[1]) else { return }
        selecting = false
        selection = []
        onCompare(a, b)
    }

    private func show(_ message: String) {
        toast = message
        Task { try? await Task.sleep(for: .seconds(2)); if toast == message { toast = nil } }
    }
}

/// 一张缩略图：固定竖长方形，图从顶上开始裁。
struct HistoryThumbnail: View {
    let image: UIImage?

    var body: some View {
        Color(.secondarySystemBackground)
            .aspectRatio(0.62, contentMode: .fit)
            .overlay(alignment: .top) {
                if let image { Image(uiImage: image).resizable().scaledToFill() } else { Image(systemName: "photo").foregroundStyle(.secondary).padding(.top, 40) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.1)) }
    }
}
