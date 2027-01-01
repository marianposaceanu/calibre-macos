import SwiftUI
import UniformTypeIdentifiers

struct Inspector: View {
  @EnvironmentObject var model: Library
  let book: Book
  var description: String {
    book.notes.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
      .replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&nbsp;", with: " ")
      .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmed
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        Cover(book: book, pixels: 720).frame(maxWidth: .infinity).frame(height: 218)
          .shadow(color: .black.opacity(0.19), radius: 5, y: 3).padding(.bottom, 5)
        Text(book.title).font(.title2.bold()).textSelection(.enabled)
        Text(book.author).foregroundStyle(.secondary).textSelection(.enabled)
        HStack {
          Button("Open") { model.open(book) }.buttonStyle(.borderedProminent).disabled(
            book.files.isEmpty)
          Button("Edit…") { model.panel = .edit(book) }
          Spacer()
          Menu {
            BookActions(book: book)
          } label: {
            Image(systemName: "ellipsis.circle")
          }
          .menuStyle(.borderlessButton).fixedSize()
        }
        Divider()
        if !book.formats.isEmpty {
          ForEach(book.formats, id: \.self) { fmt in
            Button {
              model.open(book, fmt)
            } label: {
              HStack {
                Image(systemName: "doc").foregroundStyle(Color.accentColor)
                Text(fmt)
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
              }.contentShape(Rectangle())
            }.buttonStyle(.plain)
          }
          Divider()
        }
        if book.rating > 0 {
          Text(String(repeating: "★", count: book.rating / 2)).foregroundStyle(.orange)
        }
        field("Publisher", book.publisher)
        field("Published", book.year)
        field("Series", book.series.isEmpty ? "" : book.series + " · " + book.index.formatted())
        field("ISBN", book.isbn)
        if !book.tags.isEmpty {
          Text("Tags").font(.headline)
          ForEach(book.tags, id: \.self) { tag in
            Button {
              model.scope = .tag(tag)
            } label: {
              Label(tag, systemImage: "tag").foregroundStyle(Color.accentColor)
            }.buttonStyle(.plain)
              .contextMenu { TagActions(tag: tag) }
          }
        }
        if !description.isEmpty {
          Divider()
          Text(description).textSelection(.enabled)
        }
      }.padding(18)
    }
  }
  @ViewBuilder func field(_ title: String, _ value: String) -> some View {
    if !value.isEmpty {
      VStack(alignment: .leading, spacing: 3) {
        Text(title).foregroundStyle(.secondary).font(.caption)
        Text(value).textSelection(.enabled)
      }
    }
  }
}

struct RenameTag: View {
  @EnvironmentObject var model: Library
  @Environment(\.dismiss) private var dismiss
  @ViewState private var name: String
  @FocusState private var focused: Bool
  let tag: String

  init(tag: String) {
    self.tag = tag
    _name = ViewState(initialValue: tag)
  }

  var body: some View {
    let count = model.counts[tag] ?? 0
    let new = name.trimmed
    let conflict = model.tags.contains { $0 != tag && $0.caseInsensitiveCompare(new) == .orderedSame }
    VStack(alignment: .leading, spacing: 12) {
      Text("Rename Tag").font(.title2.bold())
      Text("This changes “\(tag)” on \(count == 1 ? "1 book" : "\(count) books") and in every group that uses it.")
        .fixedSize(horizontal: false, vertical: true)
      TextField("Tag name", text: $name).textFieldStyle(.roundedBorder).focused($focused)
      if conflict || new.contains(",") {
        Text(conflict ? "That tag already exists." : "Tag names can’t contain commas.")
          .font(.callout).foregroundStyle(.red)
      }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Rename") {
          dismiss()
          model.renameTag(tag, to: new)
        }.keyboardShortcut(.defaultAction)
          .disabled(new.isEmpty || new == tag || new.contains(",") || conflict || count == 0 || model.working)
      }
    }.padding(24).frame(width: 420).onAppear { focused = true }
  }
}

struct EditBook: View {
  @EnvironmentObject var model: Library
  @Environment(\.dismiss) var dismiss
  let book: Book
  @ViewState var title: String
  @ViewState var author: String
  @ViewState var publisher: String
  @ViewState var series: String
  @ViewState var isbn: String
  @ViewState var tags: String
  @ViewState var index: Double
  @ViewState var rating: Int
  @ViewState var cover: String? = nil

  init(book: Book) {
    self.book = book
    _title = ViewState(initialValue: book.title)
    _author = ViewState(initialValue: book.author)
    _publisher = ViewState(initialValue: book.publisher)
    _series = ViewState(initialValue: book.series)
    _index = ViewState(initialValue: book.index)
    _rating = ViewState(initialValue: book.rating)
    _isbn = ViewState(initialValue: book.isbn)
    _tags = ViewState(initialValue: book.tags.joined(separator: ", "))
  }
  func split(_ value: String, _ sep: String) -> [String] {
    value.components(separatedBy: sep).map(\.trimmed).filter { !$0.isEmpty }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      Text("Edit Metadata").font(.title2.bold())
      HStack(alignment: .top, spacing: 24) {
        VStack(spacing: 16) {
          Cover(book: book, pixels: 520, replacement: cover)
            .frame(width: 150, height: 210).shadow(radius: 4, y: 2)
          Button("Change Cover…") {
            let dialog = NSOpenPanel()
            dialog.allowedContentTypes = [.jpeg, .png, .tiff, .webP]
            if dialog.runModal() == .OK { cover = dialog.url?.path }
          }
          if cover != nil { Button("Use Original") { cover = nil }.buttonStyle(.link) }
        }
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 13) {
          GridRow {
            Text("Title")
            TextField("Title", text: $title)
          }
          GridRow {
            Text("Authors")
            TextField("Separate with &", text: $author)
          }
          GridRow {
            Text("Publisher")
            TextField("Publisher", text: $publisher)
          }
          GridRow {
            Text("Series")
            HStack {
              TextField("Series", text: $series)
              TextField("Index", value: $index, format: .number).frame(width: 55).disabled(
                series.isEmpty)
            }
          }
          GridRow {
            Text("ISBN")
            TextField("ISBN", text: $isbn)
          }
          GridRow {
            Text("Tags")
            TextField("Separate with commas", text: $tags, axis: .vertical).lineLimit(2...5)
          }
          GridRow {
            Text("Rating")
            Picker("Rating", selection: $rating) {
              Text("Unrated").tag(0)
              ForEach(1...10, id: \.self) { v in Text("\(Double(v)/2,specifier:"%.1f") ★").tag(v) }
            }.labelsHidden().fixedSize()
          }
        }.textFieldStyle(.roundedBorder)
      }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          var fields = book.reference
          fields["title"] = title.trimmed
          fields["authors"] = author == book.author ? book.authors : split(author, " & ")
          fields["publisher"] = publisher.trimmed
          fields["series"] = series.trimmed
          fields["index"] = index
          fields["rating"] = rating
          fields["isbn"] = isbn.trimmed
          fields["tags"] = split(tags, ",")
          fields["newCover"] = cover
          dismiss()
          model.change("edit", fields, status: "Saving metadata…")
        }.keyboardShortcut(.defaultAction).disabled(title.trimmed.isEmpty || author.trimmed.isEmpty)
      }
    }.padding(24).frame(width: 680)
  }
}

struct ConvertBook: View {
  @EnvironmentObject var model: Library
  @Environment(\.dismiss) var dismiss
  let book: Book
  let outputs: [String]
  @ViewState var source: String
  @ViewState var target: String
  init(book: Book) {
    self.book = book
    let formats = ["EPUB", "PDF", "AZW3", "MOBI", "TXT", "DOCX"].filter { book.files[$0] == nil }
    outputs = formats
    _source = ViewState(initialValue: book.formats.first ?? "")
    _target = ViewState(initialValue: formats.first ?? "")
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Convert Book").font(.title2.bold())
      Text(book.title).lineLimit(2)
      Picker("From", selection: $source) { ForEach(book.formats, id: \.self) { Text($0) } }
      Picker("To", selection: $target) { ForEach(outputs, id: \.self) { Text($0) } }
      Text("The new format will be added to this book. Existing files are kept.").foregroundStyle(
        .secondary)
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Convert") {
          var req = book.reference
          req["source"] = source
          req["target"] = target
          dismiss()
          model.change("convert", req, status: "Converting to \(target)…")
        }.disabled(source.isEmpty || target.isEmpty).keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 420)
  }
}

struct Trash: View {
  @EnvironmentObject var model: Library
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Calibre Trash").font(.title2.bold())
      if let items = model.snapshot?.trash, !items.isEmpty {
        List(items) { item in
          HStack {
            VStack(alignment: .leading) {
              Text(item.title).fontWeight(.medium)
              Text(item.author).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Restore") {
              dismiss()
              model.change("restore", ["id": item.id], status: "Restoring book…")
            }
          }
        }.frame(height: 250)
      } else {
        Text("No books are available to restore.").foregroundStyle(.secondary)
      }
      HStack {
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 500)
  }
}
