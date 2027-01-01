import Foundation

// Compile with Sources/Library.swift to exercise the opening policy without launching viewers.
@main
struct OpeningTests {
  @MainActor static func main() {
    let model = Library()
    for (available, expected) in [
      (["MOBI", "EPUB", "PDF"], "PDF"), (["TXT", "EPUB"], "EPUB"),
      (["MOBI", "AZW3", "TXT"], "AZW3"), (["TXT"], "TXT"), (["ZIP", "CBZ"], "CBZ"),
      ([], nil as String?),
    ] {
      let files = Dictionary(uniqueKeysWithValues: available.map { ($0, "/example.\($0)") })
      let book = Book(
        id: 1, uuid: "", title: "Test", authors: [], tags: [], publisher: "", series: "",
        isbn: "", notes: "", added: "", modified: "", published: "", index: 1, rating: 0,
        cover: nil, files: files)
      precondition(book.preferredOpenFormat == expected)
      for format in available {
        precondition(model.file(book, format)?.pathExtension == format)
      }
    }
    print("Default and explicit format checks passed.")
  }
}
