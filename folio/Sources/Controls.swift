import SwiftUI

struct Sidebar: View {
  @EnvironmentObject var model: Library
  @ViewState private var expanded = Set<String>()
  @ViewState private var find = false
  @FocusState private var focus: Bool
  private let symbols = [
    "Computer Systems": "cpu", "Data & AI": "chart.bar.xaxis", "Design": "paintpalette",
    "Humanities": "building.columns", "Infrastructure": "externaldrive.connected.to.line.below",
    "Personal Interests": "heart", "Professional Development": "briefcase",
    "Programming": "chevron.left.forwardslash.chevron.right", "Publication Type": "doc.on.doc",
    "Software Engineering": "square.3.layers.3d",
  ]
  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 2) {
          row("All Books", "books.vertical", .all, model.snapshot?.books.count ?? 0)
          section("Tags", model.tags)
          if let groups = model.snapshot?.groups {
            ForEach(groups.keys.sorted(), id: \.self) { name in
              section(
                name,
                groups[name, default: []].sorted {
                  $0.localizedStandardCompare($1) == .orderedAscending
                })
            }
          }
        }.padding(.horizontal, 8).padding(.top, 9)
      }
      Divider()
      HStack {
        if find {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField("Find a tag", text: $model.tagQuery).textFieldStyle(.plain).focused($focus)
            .onExitCommand {
              find = false
              model.tagQuery = ""
            }
          Button {
            find = false
            model.tagQuery = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
          }
        } else {
          Menu {
            Button("Expand Groups") {
              expanded = Set((model.snapshot?.groups.keys.map { $0 } ?? []) + ["Tags"])
            }
            Button("Collapse Groups") { expanded = [] }
            Divider()
            Button("Possible Duplicates (\(model.duplicateIDs.count))") {
              model.scope = .duplicates
            }
            Button("Missing Covers") { model.scope = .missingCover }
          } label: {
            Label("Organize", systemImage: "slider.horizontal.3")
          }
          .menuStyle(.borderlessButton).fixedSize()
          Spacer()
          Button {
            find = true
            focus = true
          } label: {
            Label("Find", systemImage: "magnifyingglass")
          }
        }
      }.buttonStyle(.plain).foregroundStyle(.secondary).font(.callout).padding(13)
    }.background(.regularMaterial)
  }
  @ViewBuilder func section(_ name: String, _ source: [String]) -> some View {
    let items = source.filter {
      model.tagQuery.isEmpty || $0.localizedCaseInsensitiveContains(model.tagQuery)
    }
    let open = expanded.contains(name) || !model.tagQuery.isEmpty
    if !items.isEmpty {
      HStack(spacing: 2) {
        Button {
          if open { expanded.remove(name) } else { expanded.insert(name) }
        } label: {
          Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
            .rotationEffect(.degrees(open ? 90 : 0)).frame(width: 17, height: 29)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Toggle \(name)")
        row(
          name, symbols[name] ?? "tag", name == "Tags" ? .all : .group(name), items.count,
          inset: false)
      }
      if open {
        ForEach(items, id: \.self) { tag in
          row(tag, "", .tag(tag), model.counts[tag] ?? 0, inset: false)
            .contextMenu { TagActions(tag: tag) }
            .padding(.leading, 32)
        }
      }
    }
  }
  func row(_ label: String, _ symbol: String, _ scope: Scope, _ count: Int, inset: Bool = true)
    -> some View
  {
    let isTagHeader = scope == .all && label == "Tags"
    let selected = model.scope == scope && !isTagHeader
    return Button {
      if isTagHeader {
        if expanded.contains(label) { expanded.remove(label) } else { expanded.insert(label) }
      } else {
        model.scope = scope
      }
    } label: {
      HStack(spacing: 7) {
        if !symbol.isEmpty {
          Image(systemName: symbol).font(.system(size: 16)).frame(width: 21).foregroundStyle(
            Color.accentColor)
        }
        Text(label).lineLimit(1).minimumScaleFactor(0.85).truncationMode(.tail)
        Spacer(minLength: 2)
        Text("\(count)").monospacedDigit().foregroundStyle(.secondary).font(.callout)
      }
      .padding(.leading, inset ? 23 : 4).padding(.trailing, 8)
      .frame(height: symbol.isEmpty ? 27 : 32).contentShape(Rectangle())
      .background(
        selected ? Color.accentColor.opacity(0.16) : Color.clear,
        in: RoundedRectangle(cornerRadius: 7))
    }.buttonStyle(.plain).help(label)
  }
}

struct TagActions: View {
  @EnvironmentObject var model: Library
  let tag: String

  var body: some View {
    Button("Rename Tag…", systemImage: "pencil") { model.panel = .renameTag(tag) }
      .disabled(model.working || model.counts[tag] == nil)
    Button("Copy Tag Name", systemImage: "doc.on.doc") {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(tag, forType: .string)
    }
  }
}

struct ToolStrip: View {
  @EnvironmentObject var model: Library
  private var book: Book? { model.current }
  var body: some View {
    GlassEffectContainer(spacing: 7) {
      HStack(spacing: 10) {
        cluster {
          command("plus", "Add Books", enabled: model.snapshot != nil) {
            model.addBooks()
          } menu: {
            Button("Add Books…") { model.addBooks() }
            Button("Find Possible Duplicates") { model.scope = .duplicates }
          }
          command("tag", "Edit Metadata", enabled: book != nil) {
            edit()
          } menu: {
            Button("Edit Metadata and Tags…") { edit() }
            Button("Show Missing Covers") { model.scope = .missingCover }
            Button("Show Details") { model.inspector = true }
          }
        }
        cluster {
          command("arrow.triangle.2.circlepath", "Convert", enabled: book?.files.isEmpty == false) {
            convert()
          } menu: {
            Button("Convert Book…") { convert() }
            if let book { Text(book.formats.joined(separator: ", ")) }
          }
          command("book", "Open in Default Viewer", enabled: book?.files.isEmpty == false) {
            if let book { model.open(book) }
          } menu: {
            if let book {
              ForEach(book.formats, id: \.self) { fmt in
                Button("Open \(fmt)") { model.open(book, fmt) }
              }
              Divider()
              Button("Show in Finder") { model.reveal(book) }
            }
          }
        }
        cluster {
          command("books.vertical", "Choose Library", enabled: true) {
            model.chooseLibrary()
          } menu: {
            Button("Open Library…") { model.chooseLibrary() }
            Button("Refresh Library") { model.load() }
            Divider()
            ForEach(model.recent, id: \.self) { path in
              Button(URL(fileURLWithPath: path).lastPathComponent) { model.load(path) }
            }
          }
        }
        cluster {
          command("tray.and.arrow.down", "Save a Copy", enabled: book?.files.isEmpty == false) {
            if let book { model.export(book) }
          } menu: {
            if let book {
              ForEach(book.formats, id: \.self) { fmt in
                Button("Save \(fmt)…") { model.export(book, fmt) }
              }
            }
          }
          PullDown(gap: 10) {
            if let book {
              ForEach(book.formats, id: \.self) { fmt in
                if let path = book.files[fmt] {
                  ShareLink(item: URL(fileURLWithPath: path)) { Text("Share \(fmt)") }
                }
              }
              Button("Show in Finder") { model.reveal(book) }
            }
          } label: {
            HStack(spacing: 5) {
              Image(systemName: "square.and.arrow.up").font(.system(size: 16))
              arrow
            }
            .frame(width: 46, height: 31).contentShape(Rectangle())
          }.help("Share").accessibilityLabel("Share")
            .disabled(book?.files.isEmpty != false)
        }
        cluster {
          command("trash", "Move to Calibre Trash", enabled: model.snapshot != nil) {
            model.pendingTrash = book
          } menu: {
            Button("Move to Calibre Trash…", role: .destructive) { model.pendingTrash = book }
              .disabled(book == nil)
            Divider()
            Button("Restore Books…") { model.panel = .trash }
          }
          Button {
            if let book { model.editContents(book) }
          } label: {
            Image(systemName: "square.and.pencil").font(.system(size: 16))
              .frame(width: 34, height: 31).contentShape(Rectangle())
          }.buttonStyle(.plain).disabled(book?.editable == nil).help(
            "Edit EPUB or AZW3 in Calibre’s book editor")
        }
      }
    }.disabled(model.working)
  }
  func edit() { if let book { model.panel = .edit(book) } }
  func convert() { if let book { model.panel = .convert(book) } }
  private var arrow: some View {
    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(
      .secondary)
  }
  func cluster<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    HStack(spacing: 3, content: content).padding(.horizontal, 5).padding(.vertical, 2)
      .glassEffect(.regular.interactive(), in: Capsule())
  }
  func command<M: View>(
    _ symbol: String, _ title: String, enabled: Bool, action: @escaping () -> Void,
    @ViewBuilder menu: @escaping () -> M
  ) -> some View {
    HStack(spacing: 0) {
      Button(action: action) {
        Image(systemName: symbol).font(.system(size: 16)).frame(width: 30, height: 31).contentShape(
          Rectangle())
      }.buttonStyle(.plain).help(title).accessibilityLabel(title)
      PullDown(leadingInset: 30, gap: 10, content: menu) {
        arrow.frame(width: 16, height: 31).contentShape(Rectangle())
      }.help(title + " options").accessibilityLabel(title + " options")
    }.disabled(!enabled)
  }
}

extension Book {
  var editable: String? { files["EPUB"] ?? files["AZW3"] }
}
extension Library {
  func editContents(_ book: Book) {
    guard let path = book.editable else { return }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: Bridge.appPath + "/Contents/MacOS/ebook-edit")
    process.arguments = [path]
    do { try process.run() } catch { notice = error.localizedDescription }
  }
}
