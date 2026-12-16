#if os(macOS) || os(Linux)
import Foundation
#if os(Linux)
import Glibc
private func tcflag(_ v: Int32) -> UInt32 { UInt32(bitPattern: v) }
#else
import Darwin
private func tcflag(_ v: Int32) -> UInt { UInt(bitPattern: Int(v)) }
#endif

/// ANSI terminal backend - writes escape sequences to a terminal file handle
public final class ANSIBackend: TerminalBackend, @unchecked Sendable {
    private let output: FileHandle
    private var originalTermios: termios?
    private var outputBuffer = Data()
    private var rawModeEnabled = false
    private var reportsAppearance = false
    private var appearanceReplyDeadline: TimeInterval = 0
    static let backgroundQuery = "\u{1b}]11;?\u{1b}\\"
    private var presentationEnabled = false

    public var renderMode: RenderMode = .fullscreen

    /// Create a backend that renders to `output`.
    ///
    /// Defaults to stdout. Pass `.standardError` when the program's stdout is a
    /// contract another process reads — a CLI whose output is captured with
    /// `result=$(tool ...)` cannot also paint frames into it. Input is still read
    /// from stdin either way; only the drawing moves.
    public init(output: FileHandle = .standardOutput) {
        self.output = output
    }

    public var size: Size {
        var ws = winsize()
        // Ask the handle being drawn to, then stdin: when output is redirected, the
        // terminal is still on the descriptor the keystrokes arrive on.
        for fd in [output.fileDescriptor, STDIN_FILENO] {
            if ioctl(fd, UInt(TIOCGWINSZ), &ws) == 0 {
                return Size(width: Int(ws.ws_col), height: Int(ws.ws_row))
            }
        }
        return Size(width: 80, height: 24)  // Fallback
    }

    public func write(_ commands: [RenderCommand]) {
        let sorted = commands.sorted {
            ($0.position.y, $0.position.x) < ($1.position.y, $1.position.x)
        }

        var currentPos: Position?
        var currentStyle: Style?

        for cmd in sorted {
            if currentPos == nil || currentPos! != cmd.position {
                appendToBuffer(ANSI.moveTo(cmd.position))
            }

            if currentStyle == nil || currentStyle! != cmd.cell.style {
                appendToBuffer(ANSI.style(cmd.cell.style))
                currentStyle = cmd.cell.style
            }

            appendToBuffer(String(cmd.cell.char))
            currentPos = Position(
                x: cmd.position.x + terminalCellWidth(cmd.cell.char),
                y: cmd.position.y
            )
        }
    }

    public func flush() {
        guard !outputBuffer.isEmpty else { return }
        output.write(outputBuffer)
        outputBuffer.removeAll(keepingCapacity: true)
    }

    public func setup() throws {
        try setup(reportAppearance: false)
    }

    func setup(reportAppearance: Bool) throws {
        guard !presentationEnabled else { return }

        if !rawModeEnabled {
            var raw = termios()
            guard tcgetattr(STDIN_FILENO, &raw) == 0 else {
                throw TerminalSystemError(operation: "tcgetattr", code: errno)
            }

            if originalTermios == nil {
                originalTermios = raw
            }

            // Keep ISIG enabled so Ctrl-C and Ctrl-Z remain SIGINT and SIGTSTP.
            raw.c_lflag &= ~tcflag(ECHO | ICANON | IEXTEN)
            raw.c_iflag &= ~tcflag(IXON | ICRNL | BRKINT | INPCK | ISTRIP)
            raw.c_oflag &= ~tcflag(OPOST)
            raw.c_cflag |= tcflag(CS8)
            // Index c_cc by the platform's named constants: VMIN/VTIME live at
            // different offsets on Darwin vs. Linux.
            withUnsafeMutablePointer(to: &raw.c_cc) { ccPtr in
                ccPtr.withMemoryRebound(to: cc_t.self, capacity: Int(NCCS)) { cc in
                    cc[Int(VMIN)] = 0   // no minimum bytes for a read
                    cc[Int(VTIME)] = 1  // 1/10 second read timeout
                }
            }

            guard tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw) == 0 else {
                throw TerminalSystemError(operation: "enable raw terminal mode", code: errno)
            }
            rawModeEnabled = true
        }
        presentationEnabled = true

        switch renderMode {
        case .fullscreen:
            appendToBuffer(ANSI.alternateScreenOn)
        case .inline:
            break
        }

        appendToBuffer(ANSI.bracketedPasteOn)
        appendToBuffer(ANSI.cursorHide)
        reportsAppearance = reportAppearance && isatty(output.fileDescriptor) == 1
        if reportsAppearance {
            appendToBuffer("\u{1b}[?2031h\u{1b}[?996n")
            queryBackground()
        } else {
            flush()
        }
    }

    func queryBackground() {
        guard reportsAppearance else { return }
        appendToBuffer(Self.backgroundQuery)
        flush()
        appearanceReplyDeadline = ProcessInfo.processInfo.systemUptime + 0.05
    }

    public func teardown() throws {
        var firstError: Error?

        if presentationEnabled {
            if reportsAppearance {
                appendToBuffer("\u{1b}[?2031l")
                reportsAppearance = false
            }
            appendToBuffer(ANSI.bracketedPasteOff)
            appendToBuffer(ANSI.cursorShow)

            switch renderMode {
            case .fullscreen:
                appendToBuffer(ANSI.alternateScreenOff)
            case .inline:
                appendToBuffer("\r\n")
            }

            appendToBuffer(ANSI.reset)
            flush()
            presentationEnabled = false
        }

        if rawModeEnabled, var original = originalTermios {
            // Let TCSAFLUSH discard late replies while input is still raw. Unsupported
            // queries never answer, so only allow the remainder of the reply window.
            let remaining = appearanceReplyDeadline - ProcessInfo.processInfo.systemUptime
            if remaining > 0 { Thread.sleep(forTimeInterval: remaining) }
            if tcsetattr(STDIN_FILENO, TCSAFLUSH, &original) == 0 {
                rawModeEnabled = false
            } else {
                firstError = TerminalSystemError(operation: "restore terminal mode", code: errno)
            }
        }

        if let firstError {
            throw firstError
        }
    }

    public func moveCursor(to position: Position) {
        appendToBuffer(ANSI.moveTo(position))
    }

    public func setCursorVisible(_ visible: Bool) {
        appendToBuffer(visible ? ANSI.cursorShow : ANSI.cursorHide)
    }

    public func clearScreen() {
        // Erase uses the current background on terminals with BCE.
        appendToBuffer(ANSI.reset)
        appendToBuffer(ANSI.clearScreen)
        appendToBuffer(ANSI.moveTo(.zero))
    }

    public func clearLines(_ count: Int) {
        if count > 0 {
            appendToBuffer("\u{1b}[\(count)A")
        }
        appendToBuffer("\r")
        appendToBuffer("\u{1b}[J")
    }

    public func writeRaw(_ string: String) {
        appendToBuffer(string)
    }

    private func appendToBuffer(_ string: String) {
        outputBuffer.append(contentsOf: string.utf8)
    }
}

internal enum ANSI {
    static let reset = "\u{1b}[0m"
    static let clearScreen = "\u{1b}[2J"
    static let cursorHide = "\u{1b}[?25l"
    static let cursorShow = "\u{1b}[?25h"
    static let alternateScreenOn = "\u{1b}[?1049h"
    static let alternateScreenOff = "\u{1b}[?1049l"
    static let bracketedPasteOn = "\u{1b}[?2004h"
    static let bracketedPasteOff = "\u{1b}[?2004l"

    static func moveTo(_ pos: Position) -> String {
        "\u{1b}[\(pos.y + 1);\(pos.x + 1)H"
    }

    static func style(_ style: Style) -> String {
        var seq = "\u{1b}[0"  // Reset first

        if style.attributes.contains(.bold) { seq += ";1" }
        if style.attributes.contains(.dim) { seq += ";2" }
        if style.attributes.contains(.italic) { seq += ";3" }
        if style.attributes.contains(.underline) { seq += ";4" }
        if style.attributes.contains(.blink) { seq += ";5" }
        if style.attributes.contains(.reverse) { seq += ";7" }
        if style.attributes.contains(.strikethrough) { seq += ";9" }

        seq += "m"

        seq += style.foreground.foregroundSequence

        if style.background != .default {
            seq += style.background.backgroundSequence
        }

        return seq
    }
}

#endif
