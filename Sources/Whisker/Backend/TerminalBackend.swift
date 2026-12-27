import Foundation

/// Input events from the terminal
public enum TerminalEvent: Sendable {
    case key(KeyEvent)
    /// Printable UTF-8 input that may contain more than one character.
    case text(String)
    /// Text received while the terminal's bracketed-paste mode is active.
    case paste(String)
    case resize(Size)
    case mouse(MouseEvent)
}

/// A keyboard input event
public struct KeyEvent: Sendable {
    public let key: Key
    public let modifiers: KeyModifiers

    public init(key: Key, modifiers: KeyModifiers = []) {
        self.key = key
        self.modifiers = modifiers
    }
}

/// Key types
public enum Key: Equatable, Sendable {
    case char(Character)
    case enter
    case tab
    case backspace
    case delete
    case escape
    case up, down, left, right
    case home, end
    case pageUp, pageDown
    case f(Int)  // F1-F12
}

/// Keyboard modifiers
public struct KeyModifiers: OptionSet, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let shift = KeyModifiers(rawValue: 1 << 0)
    public static let control = KeyModifiers(rawValue: 1 << 1)
    public static let alt = KeyModifiers(rawValue: 1 << 2)
    public static let meta = KeyModifiers(rawValue: 1 << 3)
}

/// Mouse event
public struct MouseEvent: Sendable {
    public enum Kind: Sendable {
        case press(MouseButton)
        case release(MouseButton)
        case move
        case scroll(ScrollDelta)
    }

    public enum MouseButton: Sendable {
        case left, middle, right
    }

    /// How far and in which part of a gesture the pointer scrolled. Positive
    /// amounts move towards the end of the content.
    public struct ScrollDelta: Equatable, Sendable {
        public enum Amount: Equatable, Sendable {
            case rows(Double)
            case pixels(Double)
        }

        public enum Phase: Equatable, Sendable {
            /// The device or terminal doesn't report gestures.
            case none
            /// Fingers started moving, or came to rest and may start.
            case began
            /// Fingers are moving, or momentum carries on after they lifted.
            case continued
        }

        public let amount: Amount
        public let phase: Phase
    }

    public let kind: Kind
    public let position: Position
    public let modifiers: KeyModifiers
}

/// Render command - a single cell to draw
public struct RenderCommand: Sendable {
    public let position: Position
    public let cell: Cell

    public init(position: Position, cell: Cell) {
        self.position = position
        self.cell = cell
    }
}

/// Protocol for terminal I/O backends
public protocol TerminalBackend: AnyObject, Sendable {
    var renderMode: RenderMode { get set }
    var size: Size { get }

    func write(_ commands: [RenderCommand])
    func writeRaw(_ string: String)
    func flush()
    func setup() throws
    func teardown() throws
    func moveCursor(to position: Position)
    func setCursorVisible(_ visible: Bool)
    func clearScreen()
    func clearLines(_ count: Int)
}
