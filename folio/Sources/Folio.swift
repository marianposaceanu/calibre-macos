import SwiftUI

@main
struct FolioApp: App {
  @StateObject private var model = Library()
  var body: some Scene {
    Window("Folio", id: "library") {
      LibraryWindow().environmentObject(model)
        .frame(minWidth: 890, minHeight: 520)
        .task { if model.snapshot == nil { model.load() } }
    }
    .defaultSize(width: 1360, height: 840)
    .windowToolbarStyle(.unified(showsTitle: false))
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("Open Library…") { model.chooseLibrary() }.keyboardShortcut(
          "o", modifiers: [.command, .shift])
        Button("Add Books…") { model.addBooks() }.keyboardShortcut("n").disabled(
          model.snapshot == nil || model.working)
        Divider()
        Button("Open Book") { if let b = model.current { model.open(b) } }.keyboardShortcut("o")
          .disabled(model.current == nil)
        Button("Save a Copy…") { if let b = model.current { model.export(b) } }.keyboardShortcut(
          "s"
        ).disabled(model.current == nil)
        Button("Show in Finder") { if let b = model.current { model.reveal(b) } }.keyboardShortcut(
          "r", modifiers: [.command, .shift])
        Divider()
        Button("Refresh Library") { model.load() }.keyboardShortcut("r")
        Button("Restore Books…") { model.panel = .trash }.disabled(model.working)
      }
      CommandGroup(after: .pasteboard) {
        Divider()
        Button("Edit Metadata…") { if let book = model.current { model.panel = .edit(book) } }
          .keyboardShortcut("e").disabled(model.current == nil || model.working)
        Button("Move to Calibre Trash…") { model.pendingTrash = model.current }
          .keyboardShortcut(.delete, modifiers: .command).disabled(
            model.current == nil || model.working)
      }
      CommandGroup(after: .toolbar) {
        Button("Show All Books") { model.clear() }.keyboardShortcut("0")
        Button("Cover Grid") { model.list = false }.keyboardShortcut("1")
        Button("List") { model.list = true }.keyboardShortcut("2")
        Button("Toggle Inspector") { model.inspector.toggle() }.keyboardShortcut("i")
      }
    }
  }
}

struct LibraryWindow: View {
  @EnvironmentObject var model: Library
  @Environment(\.colorScheme) var appearance
  @AppStorage("showSidebar") private var showSidebar = true
  @AppStorage("coverWidth") private var coverWidth = 176.0
  @ViewState private var viewOptions = false
  @ViewState private var drop = false
  @FocusState private var searching: Bool

  var body: some View {
    VStack(spacing: 0) {
      searchRow
      Divider()
      HSplitView {
        if showSidebar {
          Sidebar().frame(minWidth: 190, idealWidth: 244, maxWidth: 255)
        }
        Books().frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
          .background(
            appearance == .dark
              ? Color(red: 0.114, green: 0.114, blue: 0.122)
              : Color(red: 0.961, green: 0.961, blue: 0.969))
      }
    }
    .inspector(isPresented: $model.inspector) {
      Group {
        if let book = model.current {
          Inspector(book: book).id(book.uuid)
        } else {
          Text("Select a book").foregroundStyle(.secondary)
        }
      }.inspectorColumnWidth(min: 240, ideal: 274, max: 350)
    }
    .toolbar {
      ToolbarItem(placement: .navigation) { ToolStrip() }.sharedBackgroundVisibility(.hidden)
      ToolbarSpacer(.flexible, placement: .primaryAction)
      ToolbarItemGroup(placement: .primaryAction) {
        Button {
          showSidebar.toggle()
        } label: {
          Image(systemName: "sidebar.left")
        }.help("Toggle Sidebar")
        Button {
          viewOptions.toggle()
        } label: {
          Image(systemName: model.list ? "list.bullet" : "square.grid.2x2")
        }
        .help("View Options").popover(isPresented: $viewOptions) { options }
        Button {
          model.inspector.toggle()
        } label: {
          Image(systemName: "sidebar.right")
        }.help("Toggle Inspector  ⌘I")
      }
    }
    .background(Button("Find") { searching = true }.keyboardShortcut("f").hidden())
    .sheet(item: $model.panel) { panel in
      switch panel {
      case .renameTag(let tag): RenameTag(tag: tag)
      case .edit(let book): EditBook(book: book)
      case .convert(let book): ConvertBook(book: book)
      case .trash: Trash()
      }
    }
    .alert(
      "Folio",
      isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })
    ) {
      Button("OK") { model.notice = nil }
    } message: {
      Text(model.notice ?? "")
    }
    .alert(
      "Move to Calibre Trash?",
      isPresented: Binding(
        get: { model.pendingTrash != nil }, set: { if !$0 { model.pendingTrash = nil } }),
      presenting: model.pendingTrash
    ) { book in
      Button("Cancel", role: .cancel) {}
      Button("Move to Trash", role: .destructive) {
        model.change("trash", book.reference, status: "Moving to trash…")
      }
    } message: { book in
      Text("“\(book.title)” and all its formats will move to Calibre’s temporary trash.")
    }
    .overlay {
      if drop {
        RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.12))
          .strokeBorder(Color.accentColor, lineWidth: 3).padding(5).allowsHitTesting(false)
      }
    }
    .dropDestination(for: URL.self) { urls, _ in
      guard model.snapshot != nil, !model.working else { return false }
      model.add(urls)
      return true
    } isTargeted: {
      drop = $0
    }
  }

  private func menuLabel(_ title: String, symbol: String) -> some View {
    HStack(spacing: 5) {
      Image(systemName: symbol)
      Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
    }.frame(height: 27).contentShape(Rectangle()).accessibilityLabel(title)
  }

  var searchRow: some View {
    HStack(spacing: 14) {
      PullDown {
        Button("All Books") { model.clear() }
        Button("Possible Duplicates (\(model.duplicateIDs.count))") { model.scope = .duplicates }
        Button("Missing Covers") { model.scope = .missingCover }
        Divider()
        ForEach(model.formats, id: \.self) { fmt in Button(fmt) { model.scope = .format(fmt) } }
      } label: {
        menuLabel("Filter", symbol: "square.stack.3d.up")
      }.help("Filter by Format or Collection")
      PullDown {
        Picker("Sort By", selection: $model.sorting) {
          ForEach(Sort.allCases, id: \.self) { Text($0.rawValue) }
        }.pickerStyle(.inline)
        Divider()
        Toggle("Reverse Order", isOn: $model.reversed)
      } label: {
        menuLabel("Sort", symbol: "arrow.up.arrow.down")
      }.help("Sort by " + model.sorting.rawValue)
      if model.scope != .all {
        Button {
          model.scope = .all
        } label: {
          HStack {
            Text(model.scope.name).lineLimit(1)
            Image(systemName: "xmark.circle.fill")
          }
        }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
      }
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("Search library", text: $model.query).textFieldStyle(.plain).focused($searching)
          .onExitCommand {
            model.query = ""
            searching = false
          }
          .onSubmit { if let book = model.current { model.open(book) } }
        if let busy = model.busy {
          ProgressView().controlSize(.small)
          Text(busy).font(.caption).foregroundStyle(.secondary)
        } else if !model.query.isEmpty || model.scope != .all {
          Text("\(model.visible.count)").monospacedDigit().foregroundStyle(.secondary)
        }
        if !model.query.isEmpty {
          Button {
            model.query = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
          }.buttonStyle(.plain)
        }
      }.padding(.horizontal, 9).frame(height: 27)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
          RoundedRectangle(cornerRadius: 8).strokeBorder(
            searching ? Color.accentColor : Color.secondary.opacity(0.22),
            lineWidth: searching ? 2 : 1))
    }
    .padding(.horizontal, 14).padding(.vertical, 8)
  }
  var options: some View {
    VStack(alignment: .leading, spacing: 14) {
      Picker("View", selection: $model.list) {
        Label("Grid", systemImage: "square.grid.2x2").tag(false)
        Label("List", systemImage: "list.bullet").tag(true)
      }.labelsHidden().pickerStyle(.segmented)
      HStack {
        Image(systemName: "square.grid.3x3")
        Slider(value: $coverWidth, in: 112...280, step: 8)
        Image(systemName: "square.grid.2x2")
      }.disabled(model.list)
      Divider()
      Text(model.libraryName).font(.headline)
      Text("\(model.visible.count) of \(model.snapshot?.books.count ?? 0) books").foregroundStyle(
        .secondary)
    }.padding(16).frame(width: 240)
  }
}
