import Whisker

struct LabelDemo: View {
    @State var title = "Night train"
    @State var station = "Tokyo"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("   WHISKER    /    Recording label").bold()
            Text("   ──────────────────────────────────────────────────────").foregroundColor(.brightBlack)
            Text(" ")
            HStack(spacing: 0) {
                Text("   Title       ").foregroundColor(.brightCyan)
                TextField("Untitled", text: $title)
            }
            HStack(spacing: 0) {
                Text("   Station     ").foregroundColor(.brightCyan)
                TextField("Unknown", text: $station)
            }
            Text(" ")
            Text("   PREVIEW").foregroundColor(.brightBlack)
            Text("   \(station)  /  \(title)").bold().foregroundColor(.brightGreen)
            Text(" ")
            Text("   Tab  Change field     ← →  Move cursor     Esc  Quit").foregroundColor(.brightBlack)
        }
        .onKeyPress { event in
            guard event.key == .escape else { return .ignored }
            Application.shared?.quit()
            return .handled
        }
    }
}
