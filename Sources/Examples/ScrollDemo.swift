import Foundation
import Whisker

struct ScrollDemo: View {
    private let colors: [Color] = [.brightCyan, .brightGreen, .brightYellow, .brightMagenta]
    private let muted = Color.hex(0x95A4BF)
    private let count = 200

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(" Field notes").bold()
            Divider()
            HStack(alignment: .top, spacing: 2) {
                ScrollView {
                    ForEach(0..<count) { index in
                        note(index)
                    }
                }
                ScrollView {
                    ForEach(0..<60) { index in
                        Text(" 東京 / Studio \(index + 1) ")
                    }
                }
            }
            Divider()
            Text(" Scroll with the trackpad or wheel     Tab  Switch pane     q  Quit").foregroundColor(muted)
        }
        .onKeyPress { event in
            guard event.key == .char("q") else { return .ignored }
            Application.shared?.quit()
            return .handled
        }
    }

    private func note(_ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(" Note \(index + 1)").bold().foregroundColor(colors[index % colors.count])
            Text(" Recorded near the harbour at \(index % 24):00")
            Text(" ")
        }
    }
}
