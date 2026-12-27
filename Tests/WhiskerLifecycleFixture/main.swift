import Foundation
import Whisker

let argument = CommandLine.arguments.dropFirst().first
if argument == "double-teardown" {
    do {
        let backend = ANSIBackend()
        try backend.setup()
        try backend.teardown()
        try backend.teardown()
        FileHandle.standardOutput.write(Data("double-teardown-complete".utf8))
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("fixture failed: \(error)\n".utf8))
        exit(1)
    }
}

if argument == "input" {
    final class InputState {
        var text = ""
    }

    let state = InputState()
    let app = Application(mode: .inline) {
        TextField(
            get: { state.text },
            set: { state.text = $0 }
        )
    }
    do {
        try app.run()
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("fixture failed: \(error)\n".utf8))
        exit(1)
    }
}

struct RemovableScrollView: View {
    @State var isShown = true

    var body: some View {
        VStack {
            Button("remove") { isShown = false }
            if isShown { ScrollView { Text("content") } }
        }
    }
}

struct AppearanceView: View {
    @Environment(\.colorScheme) var scheme

    var body: some View {
        Text(scheme == .light ? "DAY-ready" : "NIGHT-ready")
    }
}

let mode: RenderMode = argument == "inline" ? .inline : .fullscreen
let app: Application
if argument == "appearance" {
    app = Application(mode: .inline) { AppearanceView() }
} else if argument == "scroll" {
    app = Application { ScrollView { ForEach(0..<200) { Text("scroll-ready \($0)") } } }
} else if argument == "scroll-removed" {
    app = Application { RemovableScrollView() }
} else if argument == "mock" {
    app = Application(mode: mode, backend: TestBackend()) { Text("lifecycle-ready") }
} else {
    app = Application(mode: mode) { Text("lifecycle-ready") }
}

do {
    try app.run()
} catch {
    FileHandle.standardError.write(Data("fixture failed: \(error)\n".utf8))
    exit(1)
}
