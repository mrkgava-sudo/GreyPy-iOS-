import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @SceneStorage("greypy.editor.source") private var source = """
    print("Hello, GreyPy!")

    for index in range(5):
        print(index)
    """
    @SceneStorage("greypy.console.output") private var output = PythonRuntime.shared.previousDiagnostic ?? "Ready"
    @SceneStorage("greypy.ui.selectedTab") private var selectedTab = 0
    @SceneStorage("greypy.fileName") private var fileName = "main.py"
    @AppStorage("greypy.run.active") private var persistedRunActive = false

    @State private var showImporter = false
    @State private var showSaved = false
    @State private var isRunning = false
    @StateObject private var liveActivity = LiveActivityManager()
    @State private var runStartedAt: Date?

    private let background = Color(red: 0.075, green: 0.08, blue: 0.09)
    private let panel = Color(red: 0.13, green: 0.14, blue: 0.15)

    var body: some View {
        VStack(spacing: 0) {
            header
            tabBar
            if selectedTab == 0 {
                editor
            } else {
                console
            }
            footer
        }
        .background(background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.plainText, UTType(filenameExtension: "py") ?? .plainText],
            allowsMultipleSelection: false
        ) { result in
            importFile(result)
        }
        .alert("Saved", isPresented: $showSaved) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("The file was saved in GreyPy's Documents folder.")
        }
        .onAppear {
            // A persisted flag means iOS terminated the previous Python session.
            if persistedRunActive && !isRunning {
                output += "\nPrevious Python session was interrupted by iOS."
                persistedRunActive = false
            }
        }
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

    private var tabBar: some View {
        HStack(spacing: 8) {
            tabButton("Editor", index: 0)
            tabButton("Console", index: 1)
            Spacer()
            Text("PYTHON 3.13")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .tracking(1.0)
                .foregroundStyle(.gray)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text")
                Text(fileName)
                    .lineLimit(1)
                Spacer()
                Button {
                    showImporter = true
                } label: {
                    Image(systemName: "folder")
                }
                .accessibilityLabel("Open Python file")
                Button(action: saveFile) {
                    Image(systemName: "square.and.arrow.down")
                }
                .accessibilityLabel("Save Python file")
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.gray)
            .padding(12)

            Divider().overlay(.white.opacity(0.06))

            PythonSyntaxEditor(text: $source)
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
            ScrollViewReader { proxy in
                ScrollView {
                    Text(output)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .id("console-bottom")
                }
                .onChange(of: output) { _ in
                    proxy.scrollTo("console-bottom", anchor: .bottom)
                }
            }
            Spacer(minLength: 0)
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
            Button(action: runScript) {
                Label(isRunning ? "Running…" : "Run", systemImage: "play.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Color.white)
                    .foregroundStyle(.black)
                    .clipShape(RoundedRectangle(cornerRadius: 11))
            }
            .disabled(isRunning)

            Button {
                PythonRuntime.shared.stop()
                output += "\nStopping Python…"
                selectedTab = 1
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 48, height: 44)
                    .background(panel)
                    .foregroundStyle(.gray)
                    .clipShape(RoundedRectangle(cornerRadius: 11))
            }
            .disabled(!isRunning)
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

    private func runScript() {
        guard !isRunning else { return }
        isRunning = true
        persistedRunActive = true
        selectedTab = 1
        runStartedAt = Date()

        let backgroundStatus = BackgroundExecutionManager.shared.begin(fileName: fileName) {
            PythonRuntime.shared.stop()
        }
        output = "Starting CPython 3.13…\n\(backgroundStatus)"
        Task { await liveActivity.start(fileName: fileName) }

        PythonRuntime.shared.run(source: source, fileName: fileName, onOutput: { chunk in
            output += chunk
        }) { result in
            let elapsed = elapsedLabel
            BackgroundExecutionManager.shared.endSession(success: result.succeeded)
            output = result.output
            isRunning = false
            persistedRunActive = false
            runStartedAt = nil
            Task { await liveActivity.finish(fileName: fileName, elapsed: elapsed, success: result.succeeded) }
        }
    }

    private var elapsedLabel: String {
        guard let start = runStartedAt else { return "00:00" }
        let seconds = max(0, Int(Date().timeIntervalSince(start)))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func importFile(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            source = try String(contentsOf: url, encoding: .utf8)
            fileName = url.lastPathComponent
            output = "Opened \(fileName)"
        } catch {
            output = "Could not open file: \(error.localizedDescription)"
            selectedTab = 1
        }
    }

    private func saveFile() {
        do {
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let safeName = fileName.hasSuffix(".py") ? fileName : "\(fileName).py"
            let destination = documents.appendingPathComponent(safeName)
            try source.write(to: destination, atomically: true, encoding: .utf8)
            output = "Saved to Documents/\(safeName)"
            showSaved = true
        } catch {
            output = "Could not save file: \(error.localizedDescription)"
            selectedTab = 1
        }
    }
}
