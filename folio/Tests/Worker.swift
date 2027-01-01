import Foundation

@main
struct WorkerTests {
  static func main() async throws {
    let bridge = Bridge()
    func request(_ action: String) async throws -> Snapshot {
      let input = try JSONSerialization.data(withJSONObject: ["op": action])
      return try await bridge.run(input, isRead: action != "writeCrash")
    }
    let initial = try await request("list")
    precondition(initial.message == "normal", "Calibre debug mode is enabled")
    let large = try await request("large")
    precondition(large.libraryID == initial.libraryID && large.message?.count == 250000)
    do {
      _ = try await request("error")
      fatalError("Expected a library error")
    } catch let error as Bridge.Failure {
      precondition(error.errorDescription == "Locked")
    }
    let afterError = try await request("list")
    precondition(afterError.libraryID == initial.libraryID)
    let recovered = try await request("readCrash")
    precondition(recovered.libraryID != initial.libraryID)
    do {
      _ = try await request("writeCrash")
      fatalError("A write was replayed after the worker exited")
    } catch let error as Bridge.Failure {
      precondition(error.localizedDescription.contains("Refresh"))
    }
    let next = try await request("list")
    precondition(next.libraryID != recovered.libraryID)
    print("Debug off, process reuse, large replies, read recovery and no write replay passed.")
  }
}
