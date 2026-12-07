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
    @State private var animateAmbient = false
    @AppStorage("greypy.effects.glass.v2") private var glassEnabled = false
    @AppStorage("greypy.effects.ambient.v2") private var ambientEnabled = true
    @AppStorage("greypy.effects.haptics") private var hapticsEnabled = true
    @State private var showSaved = false
    @State private var savedMessage = "Saved to GreyPy/Documents."
    @State private var isRunning = false
    @State private var consoleInput = ""
    @State private var runStartedAt: Date?
    @StateObject private var liveActivity = LiveActivityManager()

    private let background = Color(red: 0.035, green: 0.039, blue: 0.055)
    private let surface = Color(red: 0.075, green: 0.083, blue: 0.108)
    private let elevated = Color(red: 0.115, green: 0.126, blue: 0.158)
    private let accent = Color(red: 0.70, green: 0.91, blue: 0.43)
    private let violet = Color(red: 0.55, green: 0.48, blue: 0.94)

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.bottom, 22)

            workspaceBar
                .padding(.bottom, 14)

            Group {
                if selectedTab == 0 {
                    editor
                        .transition(.asymmetric(insertion: .move(edge: .leading).combined(with: .opacity), removal: .move(edge: .trailing).combined(with: .opacity)))
                } else {
                    console
                        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            runControls
                .padding(.top, 14)
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                background.ignoresSafeArea()
                Circle()
                    .fill(violet.opacity(ambientEnabled ? 0.17 : 0.035))
                    .frame(width: 290, height: 290)
                    .blur(radius: 105)
                    .offset(x: animateAmbient ? 160 : -145, y: -330)
                Circle()
                    .fill(accent.opacity(ambientEnabled ? 0.09 : 0.025))
                    .frame(width: 260, height: 260)
                    .blur(radius: 100)
                    .offset(x: animateAmbient ? -150 : 130, y: 350)
            }
            .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: selectedTab)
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
            if ambientEnabled {
                withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) {
                    animateAmbient = true
                }
            }
        }
        .onChange(of: ambientEnabled) { enabled in
            if enabled {
                withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) {
                    animateAmbient = true
                }
            } else {
                animateAmbient = false
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [accent.opacity(0.23), violet.opacity(0.19)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
            }
            .frame(width: 48, height: 48)
            .overlay(RoundedRectangle(cornerRadius: 17).stroke(.white.opacity(0.09), lineWidth: 1))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("GREYPY")
                        .font(.system(size: 19, weight: .black, design: .rounded))
                        .tracking(1.3)
                        .foregroundStyle(.white)
                    Text("STUDIO")
                        .font(.system(size: 8, weight: .heavy, design: .rounded))
                        .tracking(1.1)
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(accent.opacity(0.12), in: Capsule())
                }
                Text("Python workspace")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.42))
            }

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(isRunning ? accent : Color(red: 0.34, green: 0.78, blue: 0.55))
                    .frame(width: 6, height: 6)
                    .shadow(color: (isRunning ? accent : .green).opacity(0.65), radius: 5)
                Text(isRunning ? "ACTIVE" : "READY")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(isRunning ? accent : .white.opacity(0.58))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(surface, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.06), lineWidth: 1))

            Button {
                showSettings = true
                if hapticsEnabled { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.76))
                    .frame(width: 40, height: 40)
                    .background(surface, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.07), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
    }

    private var workspaceBar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("WORKSPACE")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(1.8)
                        .foregroundStyle(.white.opacity(0.35))
                    Text(selectedTab == 0 ? "Code editor" : "Live console")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .tracking(-0.5)
                        .foregroundStyle(.white)
                }
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "cpu")
                        .font(.system(size: 10, weight: .semibold))
                    Text("CPY 3.13")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                }
                .foregroundStyle(accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(accent.opacity(0.09), in: Capsule())
            }

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    tabButton("Code", icon: "chevron.left.forwardslash.chevron.right", index: 0)
                    tabButton("Console", icon: "terminal", index: 1)
                }
                .padding(4)
                .background(surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                Spacer(minLength: 4)

                actionButton("folder", label: "File manager", tint: violet) {
                    showFileManager = true
                }
                actionButton("square.and.arrow.down", label: "Save file", tint: accent) {
                    saveFile()
                }
                actionButton("square.and.arrow.up", label: "Import file", tint: .white) {
                    showImporter = true
                }
            }
        }
    }

    private var editor: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(accent.opacity(0.12))
                    Image(systemName: "doc.text")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                }
                .frame(width: 29, height: 29)

                VStack(alignment: .leading, spacing: 2) {
                    Text(fileName)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(1)
                    Text(isNotebook ? "NOTEBOOK" : "PYTHON SOURCE")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .tracking(1.1)
                        .foregroundStyle(.white.opacity(0.35))
                }

                Spacer()

                Text("\(source.components(separatedBy: "\n").count) LINES")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.38))

                Button {
                    UIPasteboard.general.string = source
                    if hapticsEnabled { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 32, height: 32)
                        .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Copy Python code")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Rectangle().fill(.white.opacity(0.065)).frame(height: 1)

            HStack(spacing: 5) {
                Circle().fill(Color(red: 0.98, green: 0.38, blue: 0.39)).frame(width: 6, height: 6)
                Circle().fill(Color(red: 0.98, green: 0.73, blue: 0.32)).frame(width: 6, height: 6)
                Circle().fill(Color(red: 0.36, green: 0.79, blue: 0.53)).frame(width: 6, height: 6)
                Spacer()
                Text("UTF-8")
                Text("·")
                Text("SPACES: 4")
            }
            .font(.system(size: 8, weight: .bold, design: .monospaced))
            .foregroundStyle(.white.opacity(0.28))
            .padding(.horizontal, 15)
            .padding(.top, 9)

            PythonSyntaxEditor(text: $source)
                .accessibilityLabel("Python source editor")
                .padding(.horizontal, 7)
                .padding(.top, 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(glassEnabled ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(surface))
        .overlay(alignment: .top) {
            LinearGradient(colors: [violet.opacity(0.055), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(.white.opacity(glassEnabled ? 0.15 : 0.075), lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
    }

    private var console: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(violet.opacity(0.15))
                    Image(systemName: "terminal.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(violet)
                }
                .frame(width: 29, height: 29)

                VStack(alignment: .leading, spacing: 2) {
                    Text("OUTPUT STREAM")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(.white.opacity(0.86))
                    Text("\(output.count) characters · max 100K")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.35))
                }
                Spacer()
                consoleIconButton("magnifyingglass", active: showConsoleSearch) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showConsoleSearch.toggle()
                        if !showConsoleSearch { consoleSearch = "" }
                    }
                }
                consoleIconButton("doc.on.doc") {
                    UIPasteboard.general.string = Self.lastCharacters(of: output + pendingConsoleOutput, limit: 100_000)
                }
                consoleIconButton("square.and.arrow.down") {
                    saveConsoleOutput()
                }
                consoleIconButton("trash", tint: Color(red: 1, green: 0.42, blue: 0.43)) {
                    output = ""
                    visibleOutput = ""
                    pendingConsoleOutput = ""
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Rectangle().fill(.white.opacity(0.065)).frame(height: 1)

            if showConsoleSearch {
                TextField("Search output…", text: $consoleSearch)
                    .font(.system(size: 12, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(elevated, in: RoundedRectangle(cornerRadius: 10))
                    .padding(10)
            }

            ZStack {
                if visibleOutput.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "terminal")
                            .font(.system(size: 25, weight: .light))
                            .foregroundStyle(violet.opacity(0.65))
                        Text("Waiting for execution")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.55))
                        Text("Run your Python script to see output here.")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.30))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                ConsoleTextView(
                    text: visibleOutput.isEmpty ? "Output will appear here when your script runs." : visibleOutput,
                    isPlaceholder: visibleOutput.isEmpty,
                    searchTerm: consoleSearch,
                    selectedText: $selectedConsoleText
                )
                .opacity(visibleOutput.isEmpty ? 0.01 : 1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(.white.opacity(0.065)).frame(height: 1)

            HStack(spacing: 9) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(accent)
                TextField("Send input to running script…", text: $consoleInput)
                    .font(.system(size: 12, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .onSubmit(sendConsoleInput)
                    .disabled(!isRunning)
                Button(action: sendConsoleInput) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(background)
                        .frame(width: 34, height: 34)
                        .background(accent, in: RoundedRectangle(cornerRadius: 10))
                }
                .disabled(!isRunning || consoleInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(!isRunning || consoleInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.4 : 1)
            }
            .padding(11)
            .background(.black.opacity(0.10))
        }
        .background(glassEnabled ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(surface))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(.white.opacity(0.075), lineWidth: 1))
    }

    private var runControls: some View {
        VStack(spacing: 9) {
            HStack(spacing: 9) {
                Button(action: runScript) {
                    HStack(spacing: 10) {
                        Image(systemName: isRunning ? "hourglass" : "play.fill")
                            .font(.system(size: 13, weight: .black))
                        Text(isRunning ? "Executing…" : (isNotebook ? "Notebook selected" : "Run Python"))
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                        Spacer()
                        if !isRunning && !isNotebook {
                            Text("⌘")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .opacity(0.45)
                        }
                    }
                    .foregroundStyle(background)
                    .padding(.horizontal, 17)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(
                        LinearGradient(colors: [accent, Color(red: 0.55, green: 0.82, blue: 0.35)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 17, style: .continuous)
                    )
                    .shadow(color: accent.opacity(0.17), radius: 13, y: 5)
                }
                .buttonStyle(.plain)
                .disabled(isRunning || isNotebook)
                .opacity((isRunning || isNotebook) ? 0.55 : 1)

                Button {
                    PythonRuntime.shared.stop()
                    appendConsoleChunk("\n[GreyPy] Stop requested…\n")
                    selectedTab = 1
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(isRunning ? Color.red : .white.opacity(0.3))
                        .frame(width: 54, height: 54)
                        .background(surface, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 17).stroke(.white.opacity(0.08), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(!isRunning)
                .accessibilityLabel("Stop Python script")
            }

            HStack(spacing: 6) {
                Circle().fill(isRunning ? accent : Color.green.opacity(0.8)).frame(width: 5, height: 5)
                Text(isRunning ? "PROCESS RUNNING" : "PYTHON 3.13 READY")
                Spacer()
                if let _ = runStartedAt {
                    Text(elapsedLabel)
                        .monospacedDigit()
                } else {
                    Text("LOCAL WORKSPACE")
                }
            }
            .font(.system(size: 8, weight: .bold, design: .monospaced))
            .tracking(0.9)
            .foregroundStyle(.white.opacity(0.34))
            .padding(.horizontal, 3)
        }
    }

    private func tabButton(_ title: String, icon: String, index: Int) -> some View {
        Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                selectedTab = index
            }
            if hapticsEnabled { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 10, weight: .bold))
                Text(title).font(.system(size: 11, weight: .bold, design: .rounded))
            }
            .foregroundStyle(selectedTab == index ? background : .white.opacity(0.52))
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background {
                if selectedTab == index {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(accent)
                        .shadow(color: accent.opacity(0.18), radius: 8, y: 3)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func actionButton(_ symbol: String, label: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint.opacity(0.88))
                .frame(width: 39, height: 39)
                .background(surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.065), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func consoleIconButton(_ symbol: String, active: Bool = false, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? accent : tint.opacity(0.62))
                .frame(width: 30, height: 30)
                .background(active ? accent.opacity(0.12) : .white.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }

    private var settingsSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 13) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 17).fill(accent.opacity(0.13))
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 21, weight: .semibold))
                                .foregroundStyle(accent)
                        }
                        .frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Personalize GreyPy")
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                            Text("Make the workspace yours")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.43))
                        }
                        Spacer()
                    }

                    VStack(spacing: 0) {
                        settingRow("Liquid glass", detail: "Translucent editor surfaces", icon: "drop.halffull") {
                            Toggle("", isOn: $glassEnabled.animation(.spring(response: 0.38, dampingFraction: 0.76)))
                                .labelsHidden()
                                .tint(accent)
                        }
                        Divider().overlay(.white.opacity(0.07)).padding(.leading, 54)
                        settingRow("Ambient lighting", detail: "Soft animated background glow", icon: "sun.max") {
                            Toggle("", isOn: $ambientEnabled.animation(.easeInOut(duration: 0.5)))
                                .labelsHidden()
                                .tint(accent)
                        }
                        Divider().overlay(.white.opacity(0.07)).padding(.leading, 54)
                        settingRow("Haptic feedback", detail: "Subtle touch response", icon: "waveform") {
                            Toggle("", isOn: $hapticsEnabled)
                                .labelsHidden()
                                .tint(accent)
                        }
                    }
                    .padding(.horizontal, 14)
                    .background(surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.07), lineWidth: 1))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("RUNTIME")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .tracking(1.6)
                            .foregroundStyle(.white.opacity(0.35))
                        HStack(spacing: 12) {
                            Image(systemName: "cpu").foregroundStyle(accent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Embedded CPython")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("Version 3.13 · iOS runtime")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.4))
                            }
                            Spacer()
                            Text("READY")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(accent)
                        }
                        .padding(15)
                        .background(surface, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .padding(20)
            }
            .background(background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("SETTINGS")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(1.8)
                        .foregroundStyle(.white.opacity(0.55))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showSettings = false }
                        .fontWeight(.semibold)
                        .tint(accent)
                }
            }
        }
    }

    private func settingRow<Accessory: View>(_ title: String, detail: String, icon: String, @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold, design: .rounded))
                Text(detail).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.42))
            }
            Spacer(minLength: 8)
            accessory()
        }
        .padding(.vertical, 14)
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
