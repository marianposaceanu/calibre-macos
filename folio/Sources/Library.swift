import Darwin
import SwiftUI
import UniformTypeIdentifiers

struct Book: Decodable, Identifiable {
  let id: Int
  let uuid, title: String
  let authors, tags: [String]
  let publisher, series, isbn, notes, added, modified, published: String
  let index: Double
  let rating: Int
  let cover: String?
  let files: [String: String]
  var author: String { authors.joined(separator: " & ") }
  var year: String { Int(published.prefix(4)) ?? 0 > 1000 ? String(published.prefix(4)) : "" }
  var formats: [String] {
    let rank = ["EPUB", "PDF", "AZW3", "MOBI", "TXT"]
    return files.keys.sorted {
      (rank.firstIndex(of: $0) ?? 99, $0) < (rank.firstIndex(of: $1) ?? 99, $1)
    }
  }
  var preferredOpenFormat: String? {
    ["PDF", "EPUB"].first { files[$0] != nil } ?? formats.first
  }
  var reference: [String: Any] { ["id": id, "uuid": uuid, "modified": modified] }
  var keywords: String {
    ([title, author, publisher, series, isbn, year] + tags + formats).joined(separator: " ")
      .normalized
  }
}

extension String {
  var normalized: String {
    folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
  }
  var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct TrashItem: Decodable, Identifiable {
  let id: Int
  let title, author: String
}
struct Snapshot: Decodable {
  let path, libraryID: String
  let books: [Book]
  let groups: [String: [String]]
  let trash: [TrashItem]
  let message: String?
}

final class Bridge: @unchecked Sendable {
  struct Failure: LocalizedError {
    var errorDescription: String?
    init(_ text: String) { errorDescription = text }
  }

  static var appPath: String {
    ProcessInfo.processInfo.environment["CALIBRE_APP"]
      ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: "net.kovidgoyal.calibre")?.path
      ?? "/Applications/calibre.app"
  }

  // The serial queue owns the worker and keeps blocking pipe I/O off the main actor.
  private let queue = DispatchQueue(label: "Folio.Calibre", qos: .userInitiated)
  private var worker: Worker?

  func run(_ input: Data, isRead: Bool) async throws -> Snapshot {
    try await withCheckedThrowingContinuation { continuation in
      queue.async {
        continuation.resume(with: Result { try self.request(input, retryRead: isRead) })
      }
    }
  }

  private func request(_ input: Data, retryRead: Bool) throws -> Snapshot {
    if worker?.process.isRunning != true { worker = try Worker() }
    guard let worker else { throw Failure("Could not start Calibre.") }
    do {
      let bytes = try worker.exchange(input)
      if let problem = try? JSONDecoder().decode([String: String].self, from: bytes)["error"] {
        throw Failure(problem)
      }
      return try JSONDecoder().decode(Snapshot.self, from: bytes)
    } catch let error as Failure {
      // A valid error reply (such as a locked library) leaves the worker usable.
      throw error
    } catch {
      self.worker = nil
      if retryRead { return try request(input, retryRead: false) }
      // A write may have succeeded before the reply was interrupted.
      throw Failure("Lost contact with Calibre. Refresh the library before trying again.")
    }
  }

  private final class Worker {
    let process = Process()
    private let input = Pipe()
    private let output = Pipe()

    init() throws {
      let program = URL(fileURLWithPath: Bridge.appPath).appendingPathComponent(
        "Contents/MacOS/calibre-debug")
      guard FileManager.default.isExecutableFile(atPath: program.path),
        let script = Bundle.main.path(forResource: "bridge", ofType: "py")
      else { throw Failure("Install Calibre in Applications, then reopen Folio.") }
      process.executableURL = program
      process.arguments = ["--run-without-debug", "-e", script]
      process.standardInput = input
      process.standardOutput = output
      // An unexpected worker exit must produce a write error, not terminate Folio.
      guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1
      else { throw Failure("Could not configure the Calibre pipe.") }
      try process.run()
    }

    deinit {
      try? input.fileHandleForWriting.close()
      try? output.fileHandleForReading.close()
    }

    func exchange(_ inputData: Data) throws -> Data {
      var line = inputData
      line.append(10)
      try input.fileHandleForWriting.write(contentsOf: line)
      var response = Data()
      let prefix = Data("FOLIO:".utf8)
      // FileHandle.read(upToCount:) can wait for a full buffer on macOS pipes.
      let fd = output.fileHandleForReading.fileDescriptor
      var buffer = [UInt8](repeating: 0, count: 65536)
      while true {
        let count = Darwin.read(fd, &buffer, buffer.count)
        if count < 0 && errno == EINTR { continue }
        guard count > 0 else { throw CocoaError(.fileReadUnknown) }
        response.append(contentsOf: buffer.prefix(count))
        // One request in flight. A snapshot can span many pipe buffers.
        guard response.last == 10 else { continue }
        guard response.starts(with: prefix) else { throw CocoaError(.fileReadCorruptFile) }
        return response.dropFirst(prefix.count).dropLast()
      }
    }
  }
}

enum Sort: String, CaseIterable {
  case modified = "Last modified"
  case added = "Date added"
  case title = "Title"
  case author = "Author"
  case year = "Publication date"
  case rating = "Rating"
  func earlier(_ a: Book, _ b: Book) -> Bool {
    switch self {
    case .modified:
      return (a.modified, a.published, a.added, a.id) > (b.modified, b.published, b.added, b.id)
    case .added: return (a.added, a.id) > (b.added, b.id)
    case .title: return a.title.localizedStandardCompare(b.title) == .orderedAscending
    case .author: return a.author.localizedStandardCompare(b.author) == .orderedAscending
    case .year: return (a.published, a.id) > (b.published, b.id)
    case .rating: return (a.rating, a.id) > (b.rating, b.id)
    }
  }
}
enum Scope: Hashable {
  case all
  case tag(String)
  case group(String)
  case format(String)
  case duplicates, missingCover
  var name: String {
    switch self {
    case .all: return "All Books"
    case .tag(let s), .group(let s), .format(let s): return s
    case .duplicates: return "Possible Duplicates"
    case .missingCover: return "Missing Covers"
    }
  }
}
enum Panel: Identifiable {
  case renameTag(String)
  case edit(Book)
  case convert(Book)
  case trash
  var id: String {
    switch self {
    case .renameTag(let tag): return "renameTag-" + tag
    case .edit: return "edit"
    case .convert: return "convert"
    case .trash: return "trash"
    }
  }
}

@MainActor final class Library: ObservableObject {
  @Published var snapshot: Snapshot?
  @Published var visible = [Book]()
  @Published var selected: Int? {
    didSet {
      if let selected { UserDefaults.standard.set(selected, forKey: "selected") }
    }
  }
  @Published var query = "" { didSet { filter() } }
  @Published var scope = Scope.all { didSet { filter() } }
  @Published var sorting =
    Sort(rawValue: UserDefaults.standard.string(forKey: "sort") ?? "") ?? .modified
  {
    didSet {
      UserDefaults.standard.set(sorting.rawValue, forKey: "sort")
      sort()
    }
  }
  @Published var reversed = UserDefaults.standard.bool(forKey: "reverse") {
    didSet {
      UserDefaults.standard.set(reversed, forKey: "reverse")
      sort()
    }
  }
  @Published var list = UserDefaults.standard.bool(forKey: "list") {
    didSet { UserDefaults.standard.set(list, forKey: "list") }
  }
  @Published var inspector = false
  @Published var panel: Panel?
  @Published var pendingTrash: Book?
  @Published var busy: String?
  @Published var notice: String?
  @Published var tagQuery = ""
  private let bridge = Bridge()
  private var keywords = [Int: String]()
  private var ordered = [Book]()
  private(set) var tags = [String]()
  private(set) var formats = [String]()
  private(set) var counts = [String: Int]()
  private(set) var duplicateIDs = Set<Int>()
  var current: Book? { visible.first { $0.id == selected } }
  var libraryName: String {
    snapshot.map { URL(fileURLWithPath: $0.path).lastPathComponent } ?? "Folio"
  }
  var working: Bool { busy != nil }
  var recent: [String] { UserDefaults.standard.stringArray(forKey: "libraries") ?? [] }
  let imports = [
    "pdf", "epub", "mobi", "azw3", "azw", "txt", "docx", "rtf", "cbz", "cbr", "fb2", "lit", "html",
    "md", "odt", "chm", "djvu",
  ]

  func load(_ path: String? = nil) {
    var req: [String: Any] = ["op": "list"]
    if let path = path ?? snapshot?.path ?? recent.first { req["path"] = path }
    request(req, status: "Opening library…")
  }
  func change(_ op: String, _ details: [String: Any], status: String) {
    guard let snapshot else { return }
    var req = details
    req["op"] = op
    req["path"] = snapshot.path
    req["libraryID"] = snapshot.libraryID
    request(req, status: status)
  }
  func renameTag(_ old: String, to new: String) {
    guard let snapshot else { return }
    let ids = snapshot.books.filter { $0.tags.contains(old) }.map(\.uuid)
    change("renameTag", ["old": old, "new": new, "bookUUIDs": ids], status: "Renaming tag…")
  }
  private func request(_ req: [String: Any], status: String) {
    guard !working else { return }
    busy = status
    Task {
      defer { busy = nil }
      do {
        let input = try JSONSerialization.data(withJSONObject: req)
        let data = try await bridge.run(input, isRead: req["op"] as? String == "list")
        let changed = data.path != snapshot?.path
        let first = snapshot == nil
        let oldIDs = Set(ordered.map(\.id))
        let prior = selected
        snapshot = data
        UserDefaults.standard.set(
          Array(([data.path] + recent.filter { $0 != data.path }).prefix(6)), forKey: "libraries")
        let allTags = data.books.flatMap(\.tags)
        counts = Dictionary(grouping: allTags, by: { $0 }).mapValues(\.count)
        tags = counts.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        formats = Set(data.books.flatMap { $0.files.keys }).sorted()
        keywords = Dictionary(uniqueKeysWithValues: data.books.map { ($0.id, $0.keywords) })
        let byTitle = Dictionary(grouping: data.books) {
          $0.title.normalized.filter { $0.isLetter || $0.isNumber }
        }
        let byISBN = Dictionary(grouping: data.books) {
          $0.isbn.filter { $0.isNumber || $0 == "X" }
        }
        duplicateIDs = Set(
          [byTitle, byISBN].flatMap { dict in
            dict.filter { !$0.key.isEmpty && $0.value.count > 1 }.values.flatMap { $0.map(\.id) }
          })
        if changed {
          query = ""
          scope = .all
          tagQuery = ""
        }
        if req["op"] as? String == "renameTag", let old = req["old"] as? String,
          let new = req["new"] as? String {
          if scope == .tag(old) { scope = .tag(new) }
          if !tagQuery.isEmpty && !new.localizedCaseInsensitiveContains(tagQuery) { tagQuery = "" }
        }
        sort()
        let added = data.books.first { !oldIDs.contains($0.id) }
        if !changed, let added, ["add", "restore"].contains(req["op"] as? String ?? "") {
          query = ""
          scope = .all
          selected = added.id
        } else if let id = first ? UserDefaults.standard.object(forKey: "selected") as? Int : prior,
          first || !changed, visible.contains(where: { $0.id == id })
        {
          selected = id
        }
        notice = data.message
      } catch {
        notice = error.localizedDescription
      }
    }
  }
  private func sort() {
    ordered = (snapshot?.books ?? []).sorted(by: sorting.earlier)
    if reversed { ordered.reverse() }
    filter()
  }
  private func filter() {
    let words = query.normalized.split(whereSeparator: \.isWhitespace).map(String.init)
    let group = Set(snapshot?.groups[scope.name] ?? [])
    visible = ordered.filter { book in
      switch scope {
      case .all: break
      case .tag(let tag): if !book.tags.contains(tag) { return false }
      case .group: if group.isDisjoint(with: book.tags) { return false }
      case .format(let format): if book.files[format] == nil { return false }
      case .duplicates: if !duplicateIDs.contains(book.id) { return false }
      case .missingCover: if book.cover != nil { return false }
      }
      return words.allSatisfy { keywords[book.id]?.contains($0) == true }
    }
    if !visible.contains(where: { $0.id == selected }) { selected = visible.first?.id }
  }
  func clear() {
    query = ""
    scope = .all
    tagQuery = ""
  }
  func chooseLibrary() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.prompt = "Open Library"
    if panel.runModal() == .OK, let url = panel.url { load(url.path) }
  }
  func addBooks() {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    panel.allowedContentTypes = imports.compactMap { UTType(filenameExtension: $0) }
    panel.prompt = "Add Books"
    if panel.runModal() == .OK { add(panel.urls) }
  }
  func add(_ urls: [URL]) {
    let paths = urls.filter { $0.isFileURL && imports.contains($0.pathExtension.lowercased()) }.map(
      \.path)
    guard !paths.isEmpty else {
      notice = "Choose supported book files such as EPUB or PDF."
      return
    }
    guard !working else { return }
    change("add", ["paths": paths], status: "Adding books…")
  }
  func file(_ book: Book, _ format: String?) -> URL? {
    guard let fmt = format ?? book.formats.first, let path = book.files[fmt] else {
      notice = "This book has no file."
      return nil
    }
    return URL(fileURLWithPath: path)
  }
  func open(_ book: Book, _ format: String? = nil) {
    guard let url = file(book, format ?? book.preferredOpenFormat) else { return }
    let workspace = NSWorkspace.shared
    guard let viewer = workspace.urlForApplication(toOpen: url), viewer != Bundle.main.bundleURL,
      !["app", "command", "workflow", "terminal", "sh", "scpt"].contains(
        url.pathExtension.lowercased()),
      !FileManager.default.isExecutableFile(atPath: url.path)
        || imports.contains(url.pathExtension.lowercased())
    else {
      notice = "Choose a default viewer in Finder for .\(url.pathExtension) files."
      return
    }
    workspace.open([url], withApplicationAt: viewer, configuration: .init()) { _, error in
      if let error { Task { @MainActor in self.notice = error.localizedDescription } }
    }
  }
  func reveal(_ book: Book) {
    if let url = file(book, nil) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
  }
  func export(_ book: Book, _ format: String? = nil) {
    guard let source = file(book, format) else { return }
    let panel = NSSavePanel()
    panel.nameFieldStringValue = source.lastPathComponent
    if let type = UTType(filenameExtension: source.pathExtension) {
      panel.allowedContentTypes = [type]
    }
    guard panel.runModal() == .OK, let dest = panel.url else { return }
    if let root = snapshot?.path, dest.resolvingSymlinksInPath().path.hasPrefix(root + "/") {
      notice = "Save your copy outside the Calibre library."
      return
    }
    Task {
      do {
        try await Task.detached {
          let fm = FileManager.default
          let tmp = dest.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
          try fm.copyItem(at: source, to: tmp)
          defer { try? fm.removeItem(at: tmp) }
          if fm.fileExists(atPath: dest.path) {
            _ = try fm.replaceItemAt(dest, withItemAt: tmp)
          } else {
            try fm.moveItem(at: tmp, to: dest)
          }
        }.value
      } catch { notice = error.localizedDescription }
    }
  }
}

// Use the State property wrapper with the standalone Command Line Tools.
typealias ViewState<Value> = SwiftUI.State<Value>
