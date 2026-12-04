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
    @AppStorage("greypy.run.active") private var persistedRunActive = false

    @State private var showImporter = false
    @State private var showSettings = false
    @State private var animateAmbient = false
    @AppStorage("greypy.effects.glass") private var glassEnabled = true
    @AppStorage("greypy.effects.ambient") private var ambientEnabled = false
    @AppStorage("greypy.effects.haptics") private var hapticsEnabled = true
    @State private var showSaved = false
    @State private var savedMessage = "Saved to GreyPy/Documents."
    @State private var isRunning = false
    @State private var consoleInput = ""
    @State private var runStartedAt: Date?
    @StateObject private var liveActivity = LiveActivityManager()

    private let background = Color(red: 0.035, green: 0.047, blue: 0.055)
    private let surface = Color(red: 0.075, green: 0.090, blue: 0.100)
    private let elevated = Color(red: 0.115, green: 0.137, blue: 0.145)
    private let accent = Color(red: 0.43, green: 0.78, blue: 0.70)

    var body: some View {
        VStack(spacing: 0) {
            header
            workspacePicker
                .padding(.top, 22)
            if selectedTab == 0 {
                editor
                    .padding(.top, 14)
            } else {
                console
                    .padding(.top, 14)
            }
            runControls
                .padding(.top, 14)
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                background.ignoresSafeArea()
                if ambientEnabled {
                    Circle().fill(Color.purple.opacity(0.25)).frame(width: 260, height: 260)
                        .blur(radius: 90).offset(x: animateAmbient ? 145 : -135, y: animateAmbient ? -310 : -180)
                    Circle().fill(Color.blue.opacity(0.19)).frame(width: 230, height: 230)
                        .blur(radius: 95).offset(x: animateAmbient ? -150 : 130, y: animateAmbient ? 300 : 220)
                }
            }.ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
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
        .onChange(of: source) { newValue in
            scheduleAutosave(newValue)
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.plainText, UTType(filenameExtension: "py") ?? .plainText],
            allowsMultipleSelection: false
        ) { result in
            importFile(result)
        }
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
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(elevated)
                    .frame(width: 44, height: 44)
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("GreyPy")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .tracking(-0.5)
                    .foregroundStyle(.white)
                Text("PYTHON WORKSPACE")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .tracking(1.7)
                    .foregroundStyle(.white.opacity(0.42))
            }

            Spacer()

            Button {
                showSettings = true
                if hapticsEnabled { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.82))
                    .frame(width: 38, height: 38)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.15), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(.trailing, 3)

            HStack(spacing: 6) {
                Circle()
                    .fill(isRunning ? accent : Color.white.opacity(0.35))
                    .frame(width: 6, height: 6)
                Text(isRunning ? "RUNNING" : "READY")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(isRunning ? accent : .white.opacity(0.55))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))
        }
        .padding(.top, 6)
    }

    private var workspacePicker: some View {
        HStack(spacing: 7) {
            tabButton("Code", icon: "chevron.left.forwardslash.chevron.right", index: 0)
            tabButton("Console", icon: "terminal", index: 1)
            Spacer(minLength: 2)
            Text("PY 3.13")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.42))
                .padding(.trailing, 2)
            CircleActionButton(symbol: "folder", label: "Open file manager") {
                showFileManager = true
            }
            CircleActionButton(symbol: "square.and.arrow.down", label: "Save current file") {
                saveFile()
            }
            CircleActionButton(symbol: "square.and.arrow.up", label: "Import external file") {
                showImporter = true
            }
        }
        .padding(7)
        .background(surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(.white.opacity(0.065), lineWidth: 1))
    }

    private var editor: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "doc.text")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(accent)
                Text(fileName)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
                Spacer()
                Text("\(source.components(separatedBy: "\n").count) lines · \(source.count) chars")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.38))
                    .lineLimit(1)
                Button {
                    UIPasteboard.general.string = source
                    if hapticsEnabled { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(accent)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Copy Python code")
                Text("PY")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.38))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(elevated, in: RoundedRectangle(cornerRadius: 6))
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 13)

            Rectangle()
                .fill(.white.opacity(0.06))
                .frame(height: 1)

            PythonSyntaxEditor(text: $source)
                .accessibilityLabel("Python source editor")
                .padding(.horizontal, 7)
                .padding(.top, 5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(glassEnabled ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(surface))
        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .stroke(.white.opacity(glassEnabled ? 0.16 : 0.055), lineWidth: 1)
        }
        .shadow(color: Color.purple.opacity(glassEnabled ? 0.10 : 0), radius: 24, y: 9)
    }

    private var console: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "terminal")
                        .foregroundStyle(accent)
                    Text("OUTPUT")
                        .tracking(1.4)
                        .foregroundStyle(.white.opacity(0.62))
                    Text("\(output.count) chars")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.32))
                }
                .font(.system(size: 10, weight: .bold, design: .rounded))

                Spacer()

                Button {
                    UIPasteboard.general.string = selectedConsoleText
                    selectedConsoleText = ""
                } label: {
                    Label("Selection", systemImage: "text.quote")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(selectedConsoleText.isEmpty ? .white.opacity(0.28) : accent)
                }
                .disabled(selectedConsoleText.isEmpty)
                .accessibilityLabel("Copy selected log text")

                Button {
                    UIPasteboard.general.string = output + pendingConsoleOutput
                } label: {
                    Label("All", systemImage: "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.58))
                }
                .disabled(output.isEmpty)

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showConsoleSearch.toggle()
                        if !showConsoleSearch { consoleSearch = "" }
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(showConsoleSearch ? accent : .white.opacity(0.58))
                }

                Button(action: saveConsoleOutput) {
                    Label("Save", systemImage: "square.and.arrow.down")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.58))
                }
                .disabled(output.isEmpty)

                Button {
                    output = ""
                    visibleOutput = ""
                    pendingConsoleOutput = ""
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.58))
                        .padding(.leading, 10)
                }
                .accessibilityLabel("Clear console")
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 13)

            Rectangle()
                .fill(.white.opacity(0.06))
                .frame(height: 1)

            if showConsoleSearch {
                TextField("Find in log…", text: $consoleSearch)
                    .font(.system(size: 12, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(elevated.opacity(0.72), in: RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
            }

            ConsoleTextView(
                text: visibleOutput.isEmpty ? "Output will appear here when your script runs." : visibleOutput,
                isPlaceholder: visibleOutput.isEmpty,
                searchTerm: consoleSearch,
                selectedText: $selectedConsoleText
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(.white.opacity(0.06))
                .frame(height: 1)

            HStack(spacing: 9) {
                TextField("Enter input for running script…", text: $consoleInput)
                    .font(.system(size: 13, weight: .regular, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .onSubmit(sendConsoleInput)
                    .disabled(!isRunning)
                    .padding(.horizontal, 12)
                    .frame(height: 42)
                    .background(elevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button(action: sendConsoleInput) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(background)
                        .frame(width: 42, height: 42)
                        .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(!isRunning || consoleInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(!isRunning || consoleInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.4 : 1)
            }
            .padding(10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(surface)
        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .stroke(.white.opacity(0.055), lineWidth: 1)
        }
    }

    private var runControls: some View {
        HStack(spacing: 10) {
            Button(action: runScript) {
                HStack(spacing: 9) {
                    Image(systemName: isRunning ? "hourglass" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                    Text(isRunning ? "Running…" : (isNotebook ? "Notebook open" : "Run script"))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(background)
                .frame(maxWidth: .infinity)
                .frame(height: 51)
                .background(accent, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .disabled(isRunning || isNotebook)
            .opacity((isRunning || isNotebook) ? 0.58 : 1)

            Button {
                PythonRuntime.shared.stop()
                appendConsoleChunk("\n[GreyPy] Stop requested…\n")
                selectedTab = 1
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(isRunning ? Color.red.opacity(0.9) : .white.opacity(0.25))
                    .frame(width: 52, height: 51)
                    .background(surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(.white.opacity(0.055), lineWidth: 1)
                    }
            }
            .disabled(!isRunning)
            .accessibilityLabel("Stop Python script")
        }
    }

    private func tabButton(_ title: String, icon: String, index: Int) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                selectedTab = index
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(selectedTab == index ? .white : .white.opacity(0.48))
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background {
                if selectedTab == index {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(elevated)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var settingsSheet: some View {
        NavigationStack {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color.purple.opacity(0.95))
                        .frame(width: 48, height: 48)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("GreyPy appearance")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                        Text("Liquid glass · motion · feedback")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.48))
                    }
                    Spacer()
                }
                VStack(spacing: 0) {
                    Toggle(isOn: $glassEnabled.animation(.spring(response: 0.38, dampingFraction: 0.76))) {
                        settingLabel("Liquid glass", detail: "Translucent panels and glossy edges", icon: "drop.halffull")
                    }.padding(16)
                    Divider().overlay(.white.opacity(0.08)).padding(.leading, 58)
                    Toggle(isOn: $ambientEnabled.animation(.easeInOut(duration: 0.5))) {
                        settingLabel("Ambient motion", detail: "Slow moving violet light", icon: "sun.max.fill")
                    }.padding(16)
                    Divider().overlay(.white.opacity(0.08)).padding(.leading, 58)
                    Toggle(isOn: $hapticsEnabled) {
                        settingLabel("Haptic feedback", detail: "Soft touch response", icon: "waveform")
                    }.padding(16)
                }
                .toggleStyle(LiquidGlassToggleStyle(haptics: hapticsEnabled))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(.white.opacity(0.16), lineWidth: 1))
                .shadow(color: .purple.opacity(0.12), radius: 24, y: 8)
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("APPEARANCE").font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(1.8).foregroundStyle(.white.opacity(0.55))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showSettings = false }
                        .tint(Color.purple.opacity(0.95))
                }
            }
        }
    }

    private func settingLabel(_ title: String, detail: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(red: 0.77, green: 0.65, blue: 1))
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .semibold, design: .rounded))
                Text(detail).font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.44))
            }
        }
    }


    private func appendConsoleChunk(_ chunk: String) {
        guard !chunk.isEmpty else { return }
        pendingConsoleOutput = Self.lastCharacters(of: pendingConsoleOutput + chunk, limit: 100_000)
        guard !consoleFlushScheduled else { return }
        consoleFlushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100)) {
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
        output = "Starting CPython 3.13…\n\(backgroundStatus)\n"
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
            try? value.write(to: destination, atomically: true, encoding: .utf8)
        }
    }

    private func saveConsoleOutput() {
        do {
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let destination = documents.appendingPathComponent("greypy-console.txt")
            try (output + pendingConsoleOutput).write(to: destination, atomically: true, encoding: .utf8)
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
                        ? LinearGradient(colors: [Color(red: 0.68, green: 0.48, blue: 1), Color(red: 0.34, green: 0.30, blue: 0.92)], startPoint: .topLeading, endPoint: .bottomTrailing)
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
                    .shadow(color: configuration.isOn ? .purple.opacity(0.42) : .clear, radius: 12, y: 3)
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
