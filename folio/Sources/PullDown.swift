import SwiftUI

/// A pull-down menu starts below its control, even when an item is checked.
struct PullDown<Content: View, Label: View>: View {
  var leadingInset: CGFloat = 0
  var gap: CGFloat = 5
  @ViewBuilder var content: () -> Content
  @ViewBuilder var label: () -> Label
  @ViewState private var anchor = NSView()

  var body: some View {
    Button {
      guard anchor.window != nil else { return }
      let menu = NSHostingMenu(rootView: content())
      let point = NSPoint(x: -leadingInset, y: anchor.bounds.minY - gap)
      menu.popUp(positioning: nil, at: point, in: anchor)
    } label: {
      label()
    }
    .buttonStyle(.plain)
    .background(MenuOrigin(view: anchor))
  }
}

private struct MenuOrigin: NSViewRepresentable {
  let view: NSView
  func makeNSView(context: Context) -> NSView { view }
  func updateNSView(_ nsView: NSView, context: Context) {}
}
