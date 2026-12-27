/// Internal protocol so NodeViewBuilder can detect any ScrollView regardless of Content type
protocol _ScrollViewProtocol {
    var _content: any View { get }
    var _maxHeight: Int? { get }
    var _showsIndicators: Bool { get }
}

/// A vertically scrolling window onto content taller than the space available.
///
/// In a fullscreen app the scroll view takes the height its container has left
/// over and follows the trackpad or wheel. Terminals that support kitty's
/// smooth scrolling protocol move the content pixel by pixel, momentum
/// included. Other terminals move it by whole rows.
///
/// Page Up, Page Down, Home and End scroll whenever focus is on the scroll view
/// or inside it, unless the focused control uses the key itself, as text fields
/// do with Home and End. A scroll view with nothing focusable inside joins the focus
/// ring itself, so the arrow keys scroll it too. Moving focus to a control that
/// is out of sight scrolls it into view.
///
/// Inline apps leave the mouse to the terminal and have no height limit of
/// their own, so pass `maxHeight` there and scroll with the keyboard.
///
///     ScrollView {
///         ForEach(0..<messages.count) { index in
///             Text(messages[index])
///         }
///     }
public struct ScrollView<Content: View>: View, _ScrollViewProtocol {
    public typealias Body = Never

    let content: Content
    let maxHeight: Int?
    let showsIndicators: Bool

    var _content: any View { content }
    var _maxHeight: Int? { maxHeight }
    var _showsIndicators: Bool { showsIndicators }

    /// Create a scroll view.
    ///
    /// - Parameters:
    ///   - maxHeight: The most rows to occupy. `nil` takes whatever the
    ///     container offers.
    ///   - showsIndicators: Whether to reserve the last column for a scroll bar.
    ///   - content: The views to scroll. Several views stack vertically.
    public init(
        maxHeight: Int? = nil,
        showsIndicators: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        self.content = content()
        self.maxHeight = maxHeight.map { max(1, $0) }
        self.showsIndicators = showsIndicators
    }

    public var body: Never {
        fatalError("ScrollView has no body")
    }
}
