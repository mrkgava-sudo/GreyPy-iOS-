import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct ContentView: View {
    @SceneStorage("greypy.editor.source") private var source = """
    print("Hello, GreyPy!")

    for index in range(5):
        print(index)
    """
    @State private var output = ""
    @State private var visibleOutput = ""
    @State private var pendingConsoleOutput = ""
    @State private var consoleFlushScheduled = false
    @State private var consoleSearch = ""
    @State private var showConsoleSearch = false
    @State private var selectedConsoleText = ""
    @SceneStorage("greypy.ui.selectedTab") private var selectedTab = 0
    @SceneStorage("greypy.fileName") private var fileName = "main.py"
    @SceneStorage("greypy.activeFilePath") private var activeFilePath = ""
    @State private var isNotebook = false
    @State private var showFileManager = false
    @State private var autosaveTask: Task<Void, Never>?
    private let fileWriteQueue = DispatchQueue(label: "dev.grey.greypy.file-writes", qos: .utility)
    @AppStorage("greypy.run.active") private var persistedRunActive = false

    @State private var showImporter = false
    @State private var showSettings = false
    @State private var showLocalAI = false
    @AppStorage("greypy.effects.haptics") private var hapticsEnabled = true
    @State private var showSaved = false
    @State private var savedMessage = "Saved to GreyPy/Documents."
    @State private var isRunning = false
    @State private var consoleInput = ""
    @State private var runStartedAt: Date?
    @StateObject private var liveActivity = LiveActivityManager()

    private let background = Color(red: 0.035, green: 0.043, blue: 0.059)
    private let surface = Color(red: 0.075, green: 0.090, blue: 0.118)
    private let elevated = Color(red: 0.115, green: 0.137, blue: 0.176)
    private let accent = Color(red: 0.67, green: 0.91, blue: 0.48)
    private let violet = Color(red: 0.62, green: 0.57, blue: 0.98)
    @AppStorage("greypy.runtime.keepAwake") private var keepAwake = true

    var body: some View {
        VStack(spacing: 12) {
            topBar
            fileBar
            workspaceTabs

            Group {
                if selectedTab == 0 {
                    editor
                } else {
                    console
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeInOut(duration: 0.16), value: selectedTab)

            bottomBar
        }
        .padding(.horizontal, 15)
        .padding(.top, 9)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showLocalAI) {
            LocalAIView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showSettings) {
            settingsSheet
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showFileManager) {
            WorkspaceFileManagerView(onOpen: openWorkspaceFile)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(.dark)
        }
        .onChange(of: source) { scheduleAutosave($0) }
        .onChange(of: isRunning) { running in
            UIApplication.shared.isIdleTimerDisabled = running && keepAwake
        }
        .onChange(of: keepAwake) { enabled in
            UIApplication.shared.isIdleTimerDisabled = isRunning && enabled
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.plainText, UTType(filenameExtension: "py") ?? .plainText],
            allowsMultipleSelection: false
        ) { importFile($0) }
        .alert("File saved", isPresented: $showSaved) {
            Button("Done", role: .cancel) { }
        } message: {
            Text(savedMessage)
        }
        .onAppear {
            if !activeFilePath.isEmpty,
               let restored = try? String(contentsOfFile: activeFilePath, encoding: .utf8) {
                source = restored
                fileName = URL(fileURLWithPath: activeFilePath).lastPathComponent
                isNotebook = URL(fileURLWithPath: activeFilePath).pathExtension.lowercased() != "py"
            }
            if persistedRunActive && !isRunning {
                setConsoleOutput("The previous Python session was interrupted by iOS.")
                persistedRunActive = false
            }
            UIApplication.shared.isIdleTimerDisabled = isRunning && keepAwake
        }
    }

    private var topBar: some View {
        HStack(spacing: 9) {
            HStack(spacing: 0) {
                Text("grey")
                    .foregroundStyle(.white)
                Text("py")
                    .foregroundStyle(accent)
            }
            .font(.system(size: 23, weight: .bold, design: .rounded))
            .tracking(-1.1)

            Text("3.13")
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.42))
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(.white.opacity(0.055), in: Capsule())

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(isRunning ? accent : Color(red: 0.35, green: 0.78, blue: 0.52))
                    .frame(width: 6, height: 6)
                Text(isRunning ? "RUNNING" : "READY")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.7))
            }

            Button {
                showLocalAI = true
                if hapticsEnabled { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
            } label: {
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(accent)
                    .frame(width: 34, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Local AI")

            Button {
                showSettings = true
                if hapticsEnabled { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.78))
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .frame(height: 39)
    }

    private var fileBar: some View {
        HStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 3) {
                Text(fileName)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(1)
                Text(isNotebook ? "NOTEBOOK" : "PYTHON SOURCE")
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .tracking(0.5)
                    .foregroundStyle(.white.opacity(0.38))
            }

            Spacer(minLength: 3)

            Menu {
                Button {
                    insertSnippet("print(\"Hello, GreyPy!\")")
                } label: {
                    Label("Print statement", systemImage: "text.quote")
                }
                Button {
                    insertSnippet("for item in range(10):\n    print(item)")
                } label: {
                    Label("For loop", systemImage: "repeat")
                }
                Button {
                    insertSnippet("def main():\n    print(\"Hello from GreyPy\")\n\nmain()")
                } label: {
                    Label("Function", systemImage: "function")
                }
                Button {
                    insertSnippet("class Example:\n    def __init__(self):\n        self.value = 0\n\n    def run(self):\n        return self.value")
                } label: {
                    Label("Class", systemImage: "square.stack.3d.up")
                }
                Button {
                    insertSnippet("value = input(\"Enter something: \")\nprint(value)")
                } label: {
                    Label("Input", systemImage: "keyboard")
                }
                Divider()
                Button(role: .destructive) {
                    source = ""
                } label: {
                    Label("Clear editor", systemImage: "trash")
                }
            } label: {
                compactIcon("plus.square")
            }
            .accessibilityLabel("Insert code snippet")

            Button { showFileManager = true } label: {
                compactIcon("folder")
            }
            .accessibilityLabel("File manager")

            Button { showImporter = true } label: {
                compactIcon("square.and.arrow.down")
            }
            .accessibilityLabel("Import file")

            Button { saveFile() } label: {
                compactIcon("square.and.arrow.up")
            }
            .accessibilityLabel("Save file")
        }
        .padding(.vertical, 3)
    }

    private var workspaceTabs: some View {
        HStack(spacing: 4) {
            tabButton("Editor", icon: "chevron.left.forwardslash.chevron.right", index: 0)
            tabButton("Terminal", icon: "terminal", index: 1)
            Spacer()
            if isRunning {
                Text(elapsedLabel)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(accent)
                    .monospacedDigit()
            }
        }
        .padding(4)
        .background(surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var editor: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Circle().fill(Color(red: 1, green: 0.36, blue: 0.38)).frame(width: 7, height: 7)
                Circle().fill(Color(red: 1, green: 0.72, blue: 0.31)).frame(width: 7, height: 7)
                Circle().fill(Color(red: 0.35, green: 0.78, blue: 0.51)).frame(width: 7, height: 7)
                Spacer()
                Text("SOURCE")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.32))
            }
            .padding(.horizontal, 13)
            .frame(height: 34)

            Rectangle().fill(.white.opacity(0.065)).frame(height: 1)

            PythonSyntaxEditor(text: $source)
                .accessibilityLabel("Python source editor")
                .padding(.horizontal, 5)
                .padding(.top, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(surface)
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(.white.opacity(0.075), lineWidth: 1))
    }

    private var console: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Terminal")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text("OUTPUT")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.35))
                Spacer()
                consoleIconButton("magnifyingglass", active: showConsoleSearch) {
                    showConsoleSearch.toggle()
                    if !showConsoleSearch { consoleSearch = "" }
                }
                consoleIconButton("doc.on.doc") {
                    UIPasteboard.general.string = Self.lastCharacters(of: output + pendingConsoleOutput, limit: 100_000)
                }
                consoleIconButton("square.and.arrow.down") { saveConsoleOutput() }
                consoleIconButton("trash") {
                    output = ""
                    visibleOutput = ""
                    pendingConsoleOutput = ""
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 42)

            if showConsoleSearch {
                TextField("Find in output", text: $consoleSearch)
                    .font(.system(size: 12, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(10)
                    .background(elevated, in: RoundedRectangle(cornerRadius: 9))
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
            }

            Rectangle().fill(.white.opacity(0.065)).frame(height: 1)

            ZStack {
                if visibleOutput.isEmpty {
                    VStack(spacing: 7) {
                        Image(systemName: "terminal")
                            .font(.system(size: 23, weight: .light))
                            .foregroundStyle(accent.opacity(0.8))
                        Text("Waiting for output")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.42))
                    }
                }
                ConsoleTextView(
                    text: visibleOutput.isEmpty ? "" : visibleOutput,
                    isPlaceholder: false,
                    searchTerm: consoleSearch,
                    selectedText: $selectedConsoleText
                )
                .opacity(visibleOutput.isEmpty ? 0.01 : 1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(.white.opacity(0.065)).frame(height: 1)

            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(accent)
                TextField("Input for running script", text: $consoleInput)
                    .font(.system(size: 12, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .onSubmit(sendConsoleInput)
                    .disabled(!isRunning)
                Button(action: sendConsoleInput) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(background)
                        .frame(width: 30, height: 30)
                        .background(accent, in: RoundedRectangle(cornerRadius: 8))
                }
                .disabled(!isRunning || consoleInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(isRunning ? 1 : 0.35)
            }
            .padding(.horizontal, 10)
            .frame(height: 48)
        }
        .background(surface)
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(.white.opacity(0.075), lineWidth: 1))
    }

    private var bottomBar: some View {
        HStack(spacing: 9) {
            Button(action: runScript) {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text(isRunning ? "Running" : "Run")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                    Spacer()
                    Text("PYTHON")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .tracking(0.8)
                        .opacity(0.65)
                }
                .foregroundStyle(background)
                .padding(.horizontal, 15)
                .frame(height: 47)
                .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(isRunning || isNotebook)
            .opacity(isRunning || isNotebook ? 0.5 : 1)

            Button {
                PythonRuntime.shared.stop()
                appendConsoleChunk("\n[GreyPy] Stop requested…\n")
                selectedTab = 1
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(isRunning ? Color.red : .white.opacity(0.35))
                    .frame(width: 47, height: 47)
                    .background(surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!isRunning)
            .accessibilityLabel("Stop script")
        }
    }

    private func compactIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white.opacity(0.72))
            .frame(width: 32, height: 32)
            .contentShape(Rectangle())
    }

    private func tabButton(_ title: String, icon: String, index: Int) -> some View {
        Button {
            selectedTab = index
            if hapticsEnabled { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 10, weight: .semibold))
                Text(title).font(.system(size: 11, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(selectedTab == index ? background : .white.opacity(0.55))
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background {
                if selectedTab == index {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(accent)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func consoleIconButton(_ symbol: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(active ? accent : .white.opacity(0.58))
                .frame(width: 29, height: 29)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var settingsSheet: some View {
        NavigationStack {
            List {
                Section("Editor") {
                    Toggle("Haptic feedback", isOn: $hapticsEnabled)
                }
                Section("Execution") {
                    Toggle("Keep screen awake while running", isOn: $keepAwake)
                    HStack {
                        Label("Python runtime", systemImage: "cpu")
                        Spacer()
                        Text("CPython 3.13")
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Label("Execution queue", systemImage: "speedometer")
                        Spacer()
                        Text("User initiated")
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    Text("GreyPy uses iOS background execution APIs when available. iOS may still suspend or end a background session.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Background")
                }
            }
            .scrollContentBackground(.hidden)
            .background(background)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showSettings = false }
                        .tint(accent)
                }
            }
        }
    }

    private func insertSnippet(_ snippet: String) {
        guard !isRunning else { return }
        if source.isEmpty {
            source = snippet + "\n"
        } else {
            let separator = source.hasSuffix("\n") ? "" : "\n"
            source += separator + "\n" + snippet + "\n"
        }
        selectedTab = 0
        if hapticsEnabled { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    }

    private func appendConsoleChunk(_ chunk: String) {
        guard !chunk.isEmpty else { return }
        pendingConsoleOutput = Self.lastCharacters(of: pendingConsoleOutput + chunk, limit: 100_000)
        guard !consoleFlushScheduled else { return }
        consoleFlushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250)) {
            flushConsoleBuffer()
        }
    }

    private func flushConsoleBuffer() {
        consoleFlushScheduled = false
        guard !pendingConsoleOutput.isEmpty else { return }
        output = Self.lastCharacters(of: output + pendingConsoleOutput, limit: 100_000)
        pendingConsoleOutput = ""
        visibleOutput = output
    }

    private func setConsoleOutput(_ text: String) {
        pendingConsoleOutput = ""
        output = Self.lastCharacters(of: text, limit: 100_000)
        visibleOutput = output
    }

    private static func lastCharacters(of text: String, limit: Int) -> String {
        guard limit > 0 else { return "" }
        guard text.count > limit else { return text }
        return String(text.suffix(limit))
    }

    private func sendConsoleInput() {
        let value = consoleInput
        guard isRunning, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        PythonRuntime.shared.sendInput(value)
        consoleInput = ""
        if hapticsEnabled { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    }

    private func runScript() {
        guard !isRunning, !isNotebook else { return }
        isRunning = true
        consoleInput = ""
        persistedRunActive = true
        selectedTab = 1
        runStartedAt = Date()

        let backgroundStatus = BackgroundExecutionManager.shared.begin(fileName: fileName) {
            PythonRuntime.shared.stop()
        }
        setConsoleOutput("Starting CPython 3.13…\n\(backgroundStatus)\n")
        Task { await liveActivity.start(fileName: fileName) }

        PythonRuntime.shared.run(source: source, fileName: fileName, onOutput: { chunk in
            // Ignore buffered stream callbacks arriving after completion.
            guard isRunning else { return }
            appendConsoleChunk(chunk)
        }) { result in
            let elapsed = elapsedLabel
            BackgroundExecutionManager.shared.endSession(success: result.succeeded)
            flushConsoleBuffer()
            output = Self.lastCharacters(of: result.output, limit: 100_000)
            visibleOutput = output
            isRunning = false
            persistedRunActive = false
            runStartedAt = nil
            Task {
                await liveActivity.finish(
                    fileName: fileName,
                    elapsed: elapsed,
                    success: result.succeeded
                )
            }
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

            var coordinationError: NSError?
            var readError: Error?
            var importedText: String?
            let coordinator = NSFileCoordinator()
            coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
                do {
                    importedText = try String(contentsOf: coordinatedURL, encoding: .utf8)
                } catch {
                    readError = error
                }
            }

            if let coordinationError { throw coordinationError }
            if let readError { throw readError }
            guard let importedText else {
                throw NSError(
                    domain: "GreyPy.FileImport",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "The selected file could not be read."]
                )
            }

            source = importedText
            activeFilePath = ""
            isNotebook = url.pathExtension.lowercased() != "py"
            fileName = url.lastPathComponent
            setConsoleOutput("Opened \(fileName) · \(source.utf8.count) bytes")
            selectedTab = 0
        } catch {
            setConsoleOutput("Could not open file: \(error.localizedDescription)")
            selectedTab = 1
        }
    }

    private func openWorkspaceFile(_ url: URL) {
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            source = text
            fileName = url.lastPathComponent
            activeFilePath = url.path
            isNotebook = url.pathExtension.lowercased() != "py"
            selectedTab = 0
            setConsoleOutput("Opened \(fileName) · \(text.utf8.count) bytes")
        } catch {
            setConsoleOutput("Could not open file: \(error.localizedDescription)")
            selectedTab = 1
        }
    }

    private func scheduleAutosave(_ value: String) {
        guard !activeFilePath.isEmpty else { return }
        let destination = URL(fileURLWithPath: activeFilePath)
        autosaveTask?.cancel()
        autosaveTask = Task {
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard !Task.isCancelled else { return }
            fileWriteQueue.async {
                try? value.write(to: destination, atomically: true, encoding: .utf8)
            }
        }
    }

    private func saveConsoleOutput() {
        do {
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let destination = documents.appendingPathComponent("greypy-console.txt")
            try Self.lastCharacters(of: output + pendingConsoleOutput, limit: 100_000).write(to: destination, atomically: true, encoding: .utf8)
            savedMessage = "Console output saved as Documents/greypy-console.txt."
            showSaved = true
        } catch {
            setConsoleOutput("Could not save console output: \(error.localizedDescription)")
            selectedTab = 1
        }
    }

    private func saveFile() {
        do {
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let destination: URL
            if !activeFilePath.isEmpty {
                destination = URL(fileURLWithPath: activeFilePath)
            } else {
                let baseName = URL(fileURLWithPath: fileName).lastPathComponent
                let fallback = isNotebook ? "Notebook.txt" : "main.py"
                let safeBaseName = baseName.isEmpty ? fallback : baseName
                let hasExtension = !URL(fileURLWithPath: safeBaseName).pathExtension.isEmpty
                let safeName = hasExtension ? safeBaseName : (isNotebook ? "\(safeBaseName).txt" : "\(safeBaseName).py")
                destination = documents.appendingPathComponent(safeName)
                activeFilePath = destination.path
            }
            try source.write(to: destination, atomically: true, encoding: .utf8)
            fileName = destination.lastPathComponent
            let relative = destination.path.replacingOccurrences(of: documents.path + "/", with: "")
            setConsoleOutput("Saved Documents/\(relative)")
            showSaved = true
        } catch {
            setConsoleOutput("Could not save file: \(error.localizedDescription)")
            selectedTab = 1
        }
    }
}

private struct CircleActionButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.76))
                .frame(width: 34, height: 34)
                .background(Color.white.opacity(0.055), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}


private struct LiquidGlassToggleStyle: ToggleStyle {
    var haptics = true

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 12)
            Button {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) {
                    configuration.isOn.toggle()
                }
                if haptics { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
            } label: {
                Capsule()
                    .fill(configuration.isOn
                        ? LinearGradient(colors: [Color(red: 0.43, green: 0.78, blue: 0.70), Color(red: 0.25, green: 0.56, blue: 0.50)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        : LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.07)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 54, height: 32)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.ultraThinMaterial)
                            .overlay(Circle().fill(.white.opacity(0.82)))
                            .overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 1))
                            .frame(width: 26, height: 26).padding(3)
                            .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
                    }
                    .overlay(Capsule().stroke(.white.opacity(configuration.isOn ? 0.36 : 0.18), lineWidth: 1))
                    
            }
            .buttonStyle(.plain)
        }
        .contentShape(Rectangle())
    }
}


private struct ConsoleTextView: UIViewRepresentable {
    let text: String
    let isPlaceholder: Bool
    let searchTerm: String
    @Binding var selectedText: String

    func makeCoordinator() -> Coordinator { Coordinator(selectedText: $selectedText) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = true
        view.alwaysBounceVertical = true
        view.showsVerticalScrollIndicator = true
        view.textContainerInset = UIEdgeInsets(top: 15, left: 11, bottom: 15, right: 11)
        view.textContainer.lineFragmentPadding = 0
        view.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        view.textColor = UIColor.white.withAlphaComponent(0.82)
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.selectedText = $selectedText
        let color = isPlaceholder ? UIColor.white.withAlphaComponent(0.32) : UIColor.white.withAlphaComponent(0.82)
        if view.text != text || context.coordinator.lastSearchTerm != searchTerm {
            let wasAtBottom = view.contentOffset.y + view.bounds.height >= view.contentSize.height - 36
            let attributed = NSMutableAttributedString(string: text, attributes: [
                .font: UIFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                .foregroundColor: color
            ])
            if !searchTerm.isEmpty {
                let source = text as NSString
                var range = NSRange(location: 0, length: source.length)
                while range.location < source.length {
                    let match = source.range(of: searchTerm, options: [.caseInsensitive], range: range)
                    if match.location == NSNotFound { break }
                    attributed.addAttribute(.backgroundColor, value: UIColor.systemPurple.withAlphaComponent(0.42), range: match)
                    range.location = match.location + max(match.length, 1)
                    range.length = source.length - range.location
                }
            }
            view.attributedText = attributed
            context.coordinator.lastSearchTerm = searchTerm
            if wasAtBottom || isPlaceholder {
                let bottom = max(0, view.contentSize.height - view.bounds.height + view.contentInset.bottom)
                view.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
            }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var selectedText: Binding<String>
        var lastSearchTerm = ""
        init(selectedText: Binding<String>) { self.selectedText = selectedText }
        func textViewDidChangeSelection(_ textView: UITextView) {
            let range = textView.selectedRange
            guard range.length > 0 else { selectedText.wrappedValue = ""; return }
            selectedText.wrappedValue = (textView.text as NSString).substring(with: range)
        }
    }
}
