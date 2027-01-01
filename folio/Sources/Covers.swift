import ImageIO
import SwiftUI

private final class Thumbnails: @unchecked Sendable {
  static let shared = Thumbnails()
  private let cache = NSCache<NSString, NSImage>()
  private let workers = OperationQueue()
  init() {
    cache.totalCostLimit = 96 * 1024 * 1024
    workers.maxConcurrentOperationCount = 4
    workers.qualityOfService = .userInitiated
  }
  func image(_ path: String, key: String, pixels: Int) async -> NSImage? {
    if let hit = cache.object(forKey: key as NSString) { return hit }
    let operation = BlockOperation()
    return await withTaskCancellationHandler(
      operation: {
        await withCheckedContinuation { continuation in
          operation.addExecutionBlock { [weak operation] in
            guard operation?.isCancelled == false else { return }
            autoreleasepool {
              let options =
                [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceShouldCacheImmediately: true,
                  kCGImageSourceThumbnailMaxPixelSize: pixels,
                ] as CFDictionary
              guard
                let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
                let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
              else { return }
              let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
              self.cache.setObject(image, forKey: key as NSString, cost: cg.bytesPerRow * cg.height)
            }
          }
          operation.completionBlock = {
            continuation.resume(returning: self.cache.object(forKey: key as NSString))
          }
          self.workers.addOperation(operation)
        }
      }, onCancel: { operation.cancel() })
  }
}

struct Cover: View {
  let book: Book
  var pixels = 560
  var replacement: String?
  @ViewState private var image: NSImage?
  var body: some View {
    let path = replacement ?? book.cover
    let key = "\(path ?? ""):\(book.modified):\(pixels)"
    Group {
      if let image {
        Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
          .clipShape(RoundedRectangle(cornerRadius: 2))
          .overlay(alignment: .leading) {
            LinearGradient(
              colors: [.black.opacity(0.13), .white.opacity(0.18), .black.opacity(0.07), .clear],
              startPoint: .leading, endPoint: .trailing
            ).frame(width: 5)
          }
      } else {
        RoundedRectangle(cornerRadius: 4).fill(.quaternary).aspectRatio(0.68, contentMode: .fit)
          .overlay {
            if pixels > 140 {
              VStack(spacing: 10) {
                Image(systemName: "book.closed").foregroundStyle(.secondary)
                Text(book.title).font(.headline).multilineTextAlignment(.center).lineLimit(5)
                Text(book.author).font(.caption).foregroundStyle(.secondary).lineLimit(2)
              }.padding(10)
            }
          }
      }
    }
    .task(id: key) {
      guard let path else {
        image = nil
        return
      }
      let thumbnail = await Thumbnails.shared.image(path, key: key, pixels: pixels)
      if !Task.isCancelled { image = thumbnail }
    }
    .accessibilityLabel(book.title)
  }
}

struct BookActions: View {
  @EnvironmentObject var model: Library
  let book: Book
  var body: some View {
    Button("Open", systemImage: "book") { model.open(book) }.disabled(book.files.isEmpty)
    if book.files.count > 1 {
      Menu("Open Format") {
        ForEach(book.formats, id: \.self) { fmt in Button(fmt) { model.open(book, fmt) } }
      }
    }
    Button("Show in Finder", systemImage: "folder") { model.reveal(book) }
    Divider()
    Button("Edit Metadata…", systemImage: "tag") { model.panel = .edit(book) }
    Button("Convert…", systemImage: "arrow.triangle.2.circlepath") { model.panel = .convert(book) }
      .disabled(book.files.isEmpty)
    Menu("Save a Copy…", systemImage: "tray.and.arrow.down") {
      ForEach(book.formats, id: \.self) { fmt in Button(fmt) { model.export(book, fmt) } }
    }
    Divider()
    Button("Move to Calibre Trash…", systemImage: "trash", role: .destructive) {
      model.pendingTrash = book
    }
  }
}

struct Books: View {
  @EnvironmentObject var model: Library
  @AppStorage("coverWidth") var target = 176.0
  @FocusState private var focused: Bool
  var body: some View {
    GeometryReader { geo in
      let count = max(1, Int((geo.size.width - 16) / target))
      let width = max(60, (geo.size.width - 16) / CGFloat(count))
      let height = (width * 1.21).rounded(.down)
      let columns = Array(repeating: GridItem(.flexible(minimum: 1), spacing: 0), count: count)
      if model.visible.isEmpty {
        if model.working {
          ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.snapshot == nil {
          ContentUnavailableView {
            Label("Open a Calibre Library", systemImage: "books.vertical")
          } actions: {
            Button("Choose Folder…") { model.chooseLibrary() }
          }
        } else {
          ContentUnavailableView {
            Label("No Books", systemImage: "books.vertical")
          } actions: {
            Button("Show All Books") { model.clear() }
            Button("Add Books…") { model.addBooks() }
          }
        }
      } else if model.list {
        List(model.visible, selection: $model.selected) { book in
          HStack(spacing: 14) {
            Cover(book: book, pixels: 130).frame(width: 37, height: 51)
            VStack(alignment: .leading, spacing: 4) {
              Text(book.title).fontWeight(.medium)
              Text(book.author).foregroundStyle(.secondary)
            }.lineLimit(1)
            Spacer()
            Text(book.year).foregroundStyle(.secondary)
            Text(book.formats.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
          }.padding(.vertical, 4).tag(book.id)
            .contextMenu { BookActions(book: book) }
        }
        .contextMenu(forSelectionType: Int.self) { _ in
        } primaryAction: { ids in
          if let b = model.visible.first(where: { ids.contains($0.id) }) { model.open(b) }
        }
        .onKeyPress(.return) {
          if let b = model.current { model.open(b) }
          return .handled
        }
      } else {
        ScrollViewReader { reader in
          ScrollView {
            LazyVGrid(columns: columns, spacing: 4) {
              ForEach(model.visible) { book in
                let chosen = model.selected == book.id
                Cover(book: book, pixels: target > 215 ? 800 : 560)
                  .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
                  .padding(.horizontal, 12).padding(.vertical, 13)
                  .frame(maxWidth: .infinity).frame(height: height)
                  .background(
                    RoundedRectangle(cornerRadius: 10)
                      .fill(chosen ? Color.accentColor.opacity(0.18) : Color.clear)
                  )
                  .overlay(
                    RoundedRectangle(cornerRadius: 10)
                      .strokeBorder(chosen ? Color.accentColor : .clear, lineWidth: 2)
                  )
                  .padding(.horizontal, 3)
                  .contentShape(Rectangle())
                  // Select on press independently of the double-click recognizer.
                  .onTapGesture(count: 2) { model.open(book) }
                  .simultaneousGesture(
                    DragGesture(minimumDistance: 0).onChanged { _ in
                      if !focused { focused = true }
                      if !chosen { model.selected = book.id }
                    }
                  )
                  .contextMenu { BookActions(book: book) }
                  .help(book.title + "\n" + book.author)
                  .accessibilityAddTraits(chosen ? [.isSelected, .isButton] : .isButton)
                  .accessibilityAction { model.open(book) }
                  .id(book.id)
              }
            }.padding(8)
          }
          .focusable().focusEffectDisabled().focused($focused)
          .onAppear {
            focused = true
            if let id = model.selected { reader.scrollTo(id) }
          }
          .onChange(of: model.selected) { _, id in if let id { reader.scrollTo(id) } }
          .onChange(of: model.scope) {
            if let first = model.visible.first { reader.scrollTo(first.id, anchor: .top) }
          }
          .onKeyPress(.return) {
            if let b = model.current { model.open(b) }
            return .handled
          }
          .onKeyPress(.space) {
            model.inspector.toggle()
            return .handled
          }
          .onMoveCommand { direction in
            var i = model.visible.firstIndex { $0.id == model.selected } ?? 0
            switch direction {
            case .up: i -= count
            case .down: i += count
            case .left: i -= 1
            case .right: i += 1
            default: return
            }
            if model.visible.indices.contains(i) { model.selected = model.visible[i].id }
          }
        }
      }
    }
  }
}
