import Foundation
import Whisker

struct TransferDemo: View {
    @State var tick = 0
    @State var paused = false
    @State var details = true

    private let files = ["Aurora.wav", "Ocean.wav", "Forest.wav", "Rain.wav"]
    private let mint = Color.hex(0x69E5C1)
    private let muted = Color.hex(0x95A4BF)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(" ")
            HStack(spacing: 0) {
                Text("   WHISKER    /    Field recordings                  ").bold()
                if paused {
                    Text("Ⅱ  Paused").foregroundColor(.yellow)
                } else {
                    HStack(spacing: 0) {
                        ActivityIndicator().foregroundColor(mint)
                        Text("  Syncing").foregroundColor(mint)
                    }
                }
            }
            Text("   " + String(repeating: "─", count: 60)).foregroundColor(muted)
            Text(" ")
            ForEach(0..<files.count) { index in
                self.transfer(index)
            }
            Text(" ")
            Text("   Space  Pause / resume     d  Details     q  Quit").foregroundColor(muted)
            if details {
                Text(" ")
                Text("   Destination    東京 / Studio B").foregroundColor(.brightCyan)
                Text("   Format         48 kHz stereo WAV")
                Text("   Verification   Checksum after each transfer")
            }
        }
        .focusable()
        .onKeyPress { event in
            switch event.key {
            case .char(" "): paused.toggle()
            case .char("d"): details.toggle()
            case .char("q"): Application.shared?.quit()
            default: return .ignored
            }
            return .handled
        }
        .task(id: paused) {
            guard !paused else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
                tick = (tick + 1) % 120
            }
        }
    }

    private func transfer(_ index: Int) -> some View {
        let percent = min(100, (tick + index * 27) % 120)
        let filled = percent / 4
        return HStack(spacing: 0) {
            Text("   " + files[index].padding(toLength: 17, withPad: " ", startingAt: 0))
            Text(String(repeating: "━", count: filled)).foregroundColor(mint)
            Text(String(repeating: "─", count: 25 - filled)).foregroundColor(muted)
            Text(percent == 100 ? "    ✓ Verified" : "    \(percent)%").foregroundColor(percent == 100 ? mint : .default)
        }
    }
}
