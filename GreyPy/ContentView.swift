import SwiftUI

struct ContentView: View {
    @State private var source = """
    print("Hello, GreyPy!")

    for index in range(5):
        print(index)
    """
    @State private var output = "Ready"
    @State private var selectedTab = 0

    private let background = Color(red: 0.075, green: 0.08, blue: 0.09)
    private let panel = Color(red: 0.13, green: 0.14, blue: 0.15)

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(spacing: 8) {
                tabButton("Editor", index: 0)
                tabButton("Console", index: 1)
                Spacer()
                Text("PYTHON")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(.gray)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            if selectedTab == 0 {
                editor
            } else {
                console
            }

            footer
        }
        .background(background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("GreyPy")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Python workspace")
                    .font(.system(size: 12))
                    .foregroundStyle(.gray)
            }
            Spacer()
            Circle()
                .fill(Color.gray.opacity(0.35))
                .frame(width: 34, height: 34)
                .overlay {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 16)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "doc.text")
                Text("main.py")
                Spacer()
                Text("UTF-8")
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.gray)
            .padding(12)

            Divider().overlay(.white.opacity(0.06))

            TextEditor(text: $source)
                .font(.system(size: 14, weight: .regular, design: .monospaced))
                .scrollContentBackground(.hidden)
                .foregroundStyle(Color(red: 0.83, green: 0.85, blue: 0.87))
                .padding(8)
                .accessibilityLabel("Python source editor")
        }
        .background(panel)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    private var console: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("OUTPUT")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.1)
                Spacer()
                Button("Clear") { output = "" }
                    .font(.system(size: 12))
                    .foregroundStyle(.gray)
            }
            .foregroundStyle(.gray)
            Text(output)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(panel)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button {
                output = "Python runtime is being integrated. Execution is not enabled yet."
                selectedTab = 1
            } label: {
                Label("Run", systemImage: "play.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Color.white)
                    .foregroundStyle(.black)
                    .clipShape(RoundedRectangle(cornerRadius: 11))
            }
            .disabled(true)
            .opacity(0.45)

            Button {
                output = "No active process"
                selectedTab = 1
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 48, height: 44)
                    .background(panel)
                    .foregroundStyle(.gray)
                    .clipShape(RoundedRectangle(cornerRadius: 11))
            }
            .disabled(true)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func tabButton(_ title: String, index: Int) -> some View {
        Button {
            selectedTab = index
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(selectedTab == index ? .white : .gray)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(selectedTab == index ? panel : .clear)
                .clipShape(Capsule())
        }
    }
}
