import SwiftUI
import LlamaSwift

private struct LocalAIMessage: Identifiable {
    let id = UUID()
    let role: Role
    let text: String

    enum Role {
        case user
        case assistant
    }
}

final class LocalAIEngine: ObservableObject {
    @Published private(set) var isDownloading = false
    @Published private(set) var isReady = false
    @Published private(set) var isGenerating = false
    @Published private(set) var progressText = "Model not downloaded"
    @Published private(set) var errorText: String?

    private let queue = DispatchQueue(label: "dev.grey.greypy.local-ai", qos: .userInitiated)
    private var model: OpaquePointer?
    private var isPreparing = false

    private let modelFile = "SmolLM2-135M-Instruct-Q3_K_M.gguf"
    private let modelURL = URL(string: "https://huggingface.co/tensorblock/SmolLM2-135M-Instruct-GGUF/resolve/main/SmolLM2-135M-Instruct-Q3_K_M.gguf?download=true")!

    private var localModelURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = documents.appendingPathComponent("GreyPy/Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(modelFile)
    }

    func prepare() {
        guard !isReady, !isPreparing else { return }
        isPreparing = true
        errorText = nil

        Task {
            do {
                let destination = localModelURL
                // Discard incomplete or non-GGUF files left by an interrupted/failed download.
                if FileManager.default.fileExists(atPath: destination.path) {
                    let attributes = try FileManager.default.attributesOfItem(atPath: destination.path)
                    let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
                    let handle = try FileHandle(forReadingFrom: destination)
                    let magic = try handle.read(upToCount: 4) ?? Data()
                    try? handle.close()
                    if size < 50_000_000 || magic != Data("GGUF".utf8) {
                        try? FileManager.default.removeItem(at: destination)
                    }
                }
                if !FileManager.default.fileExists(atPath: destination.path) {
                    await MainActor.run {
                        self.isDownloading = true
                        self.progressText = "Downloading model · about 105 MB"
                    }
                    let (temporaryURL, response) = try await URLSession.shared.download(from: modelURL)
                    guard let http = response as? HTTPURLResponse,
                          (200...299).contains(http.statusCode) else {
                        throw NSError(domain: "GreyPy.LocalAI", code: 1, userInfo: [
                            NSLocalizedDescriptionKey: "Model download failed: the server did not return a valid file."
                        ])
                    }
                    let downloadedAttributes = try FileManager.default.attributesOfItem(atPath: temporaryURL.path)
                    let downloadedSize = (downloadedAttributes[.size] as? NSNumber)?.int64Value ?? 0
                    let handle = try FileHandle(forReadingFrom: temporaryURL)
                    let magic = try handle.read(upToCount: 4) ?? Data()
                    try? handle.close()
                    guard downloadedSize >= 50_000_000, magic == Data("GGUF".utf8) else {
                        throw NSError(domain: "GreyPy.LocalAI", code: 2, userInfo: [
                            NSLocalizedDescriptionKey: "Downloaded file is not a valid GGUF model."
                        ])
                    }
                    try? FileManager.default.removeItem(at: destination)
                    try FileManager.default.moveItem(at: temporaryURL, to: destination)
                }

                await MainActor.run {
                    self.isDownloading = false
                    self.progressText = "Loading model into memory…"
                }

                queue.async {
                    llama_backend_init()
                    var params = llama_model_default_params()
                    params.n_gpu_layers = 99
                    let loaded = destination.path.withCString {
                        llama_model_load_from_file($0, params)
                    }

                    DispatchQueue.main.async {
                        self.isPreparing = false
                        if let loaded {
                            self.model = loaded
                            self.isReady = true
                            self.progressText = "Ready · SmolLM2 135M"
                        } else {
                            self.errorText = "llama.cpp could not open the downloaded GGUF model. Tap Retry to try again."
                            self.progressText = "Model load failed"
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    self.isPreparing = false
                    self.isDownloading = false
                    self.errorText = error.localizedDescription
                    self.progressText = "Download failed"
                }
            }
        }
    }

    func generate(_ userText: String, history: [String], completion: @escaping (String) -> Void) {
        guard isReady, !isGenerating else { return }
        isGenerating = true
        errorText = nil

        let transcript = history.suffix(6).map { line -> String in
            if line.hasPrefix("user: ") {
                return "<|im_start|>user\\n\\(line.dropFirst(6))<|im_end|>"
            }
            if line.hasPrefix("assistant: ") {
                return "<|im_start|>assistant\\n\\(line.dropFirst(10))<|im_end|>"
            }
            return line
        }.joined(separator: "\\n")
        let prompt = """
        <|im_start|>system
        You are a helpful assistant. Answer clearly and briefly. If you do not know something, say so.<|im_end|>
        \(transcript)
        <|im_start|>user
        \(userText)<|im_end|>
        <|im_start|>assistant
        """

        queue.async {
            guard let model = self.model else {
                DispatchQueue.main.async {
                    self.isGenerating = false
                    self.errorText = "Load the model first."
                }
                return
            }

            var contextParams = llama_context_default_params()
            contextParams.n_ctx = 1024
            contextParams.n_batch = 512
            guard let context = llama_init_from_model(model, contextParams) else {
                DispatchQueue.main.async {
                    self.isGenerating = false
                    self.errorText = "Could not create an inference context."
                }
                return
            }
            defer { llama_free(context) }

            let vocab = llama_model_get_vocab(model)
            let promptBytes = Int32(prompt.utf8.count)
            var tokens = [llama_token](repeating: 0, count: max(512, Int(promptBytes) + 8))
            var tokenCount = prompt.withCString {
                llama_tokenize(vocab, $0, promptBytes, &tokens, Int32(tokens.count), true, true)
            }
            if tokenCount < 0 {
                tokens = [llama_token](repeating: 0, count: Int(-tokenCount))
                tokenCount = prompt.withCString {
                    llama_tokenize(vocab, $0, promptBytes, &tokens, Int32(tokens.count), true, true)
                }
            }

            guard tokenCount > 0, tokenCount <= 512 else {
                DispatchQueue.main.async {
                    self.isGenerating = false
                    self.errorText = "The conversation is too long. Start a new chat."
                }
                return
            }

            let promptTokens = Array(tokens.prefix(Int(tokenCount)))
            var batch = llama_batch_init(512, 0, 1)
            defer { llama_batch_free(batch) }
            batch.n_tokens = Int32(promptTokens.count)

            for index in promptTokens.indices {
                batch.token[index] = promptTokens[index]
                batch.pos[index] = Int32(index)
                batch.n_seq_id[index] = 1
                if let seqIDs = batch.seq_id, let seqID = seqIDs[index] {
                    seqID[0] = 0
                }
                batch.logits[index] = 0
            }
            batch.logits[Int(batch.n_tokens) - 1] = 1

            guard llama_decode(context, batch) == 0 else {
                DispatchQueue.main.async {
                    self.isGenerating = false
                    self.errorText = "The model could not process this prompt."
                }
                return
            }

            var generatedBytes: [UInt8] = []
            var currentPosition = batch.n_tokens

            for _ in 0..<160 {
                guard let logits = llama_get_logits_ith(context, batch.n_tokens - 1) else { break }
                let vocabSize = Int(llama_vocab_n_tokens(vocab))
                var bestToken: llama_token = 0
                var bestLogit = logits[0]
                if vocabSize > 1 {
                    for index in 1..<vocabSize where logits[index] > bestLogit {
                        bestLogit = logits[index]
                        bestToken = llama_token(index)
                    }
                }

                if bestToken == llama_vocab_eos(vocab) { break }

                var piece = [CChar](repeating: 0, count: 64)
                var pieceLength = llama_token_to_piece(vocab, bestToken, &piece, Int32(piece.count), 0, false)
                if pieceLength < 0 {
                    piece = [CChar](repeating: 0, count: Int(-pieceLength))
                    pieceLength = llama_token_to_piece(vocab, bestToken, &piece, Int32(piece.count), 0, false)
                }
                if pieceLength > 0 {
                    generatedBytes += piece.prefix(Int(pieceLength)).map { UInt8(bitPattern: $0) }
                }

                batch.n_tokens = 1
                batch.token[0] = bestToken
                batch.pos[0] = currentPosition
                batch.n_seq_id[0] = 1
                if let seqIDs = batch.seq_id, let seqID = seqIDs[0] {
                    seqID[0] = 0
                }
                batch.logits[0] = 1
                currentPosition += 1

                if llama_decode(context, batch) != 0 { break }
            }

            let answer = String(decoding: generatedBytes, as: UTF8.self)
                .replacingOccurrences(of: "<|im_end|>", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            DispatchQueue.main.async {
                self.isGenerating = false
                completion(answer.isEmpty ? "I couldn't generate a response. Try a shorter prompt." : answer)
            }
        }
    }

    deinit {
        queue.sync {
            if let model = self.model {
                llama_model_free(model)
                self.model = nil
            }
            llama_backend_free()
        }
    }
}

struct LocalAIView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var engine = LocalAIEngine()
    @State private var messages: [LocalAIMessage] = []
    @State private var prompt = ""

    private let background = Color(red: 0.035, green: 0.043, blue: 0.059)
    private let surface = Color(red: 0.075, green: 0.090, blue: 0.118)
    private let accent = Color(red: 0.67, green: 0.91, blue: 0.48)

    var body: some View {
        VStack(spacing: 0) {
            header
            if !engine.isReady {
                setupPanel
            } else {
                chatPanel
            }
        }
        .background(background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear { engine.prepare() }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("Local AI")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("ON-DEVICE · OFFLINE")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(accent)
            }
            Spacer()
            Button("Done") { dismiss() }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accent)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
    }

    private var setupPanel: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "brain.head.profile")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(accent)
                .frame(width: 82, height: 82)
                .background(surface, in: RoundedRectangle(cornerRadius: 24))
            Text("SmolLM2 · 135M")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Text("A small language model running directly on your iPhone. The model is downloaded once; chat works offline afterwards.")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.58))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            ProgressView()
                .tint(accent)
                .padding(.top, 5)
            Text(engine.progressText)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.55))
            if let error = engine.errorText {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(.red.opacity(0.9))
                    .multilineTextAlignment(.center)
                Button("Retry") { engine.prepare() }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(background)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(accent, in: Capsule())
            }
            Spacer()
            Text("Model size · about 94 MB · Apache 2.0")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.35))
                .padding(.bottom, 24)
        }
        .padding(.horizontal, 20)
    }

    private var chatPanel: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if messages.isEmpty {
                            Text("Ask a question. Your messages stay on this device.")
                                .font(.system(size: 13))
                                .foregroundStyle(.white.opacity(0.48))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                        }
                        ForEach(messages) { message in
                            HStack {
                                if message.role == .assistant {
                                    messageBubble(message.text, isAssistant: true)
                                    Spacer(minLength: 30)
                                } else {
                                    Spacer(minLength: 30)
                                    messageBubble(message.text, isAssistant: false)
                                }
                            }
                            .id(message.id)
                        }
                        if engine.isGenerating {
                            HStack(spacing: 8) {
                                ProgressView().tint(accent)
                                Text("Generating…")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                            .padding(.horizontal, 12)
                        }
                    }
                    .padding(14)
                }
                .onChange(of: messages.count) { _ in
                    if let last = messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }

            if let error = engine.errorText {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)
            }

            HStack(spacing: 9) {
                TextField("Message local model…", text: $prompt, axis: .vertical)
                    .font(.system(size: 14))
                    .lineLimit(1...4)
                    .padding(12)
                    .background(surface, in: RoundedRectangle(cornerRadius: 13))
                    .disabled(engine.isGenerating)
                Button(action: send) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(background)
                        .frame(width: 42, height: 42)
                        .background(accent, in: RoundedRectangle(cornerRadius: 12))
                }
                .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || engine.isGenerating)
                .opacity(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || engine.isGenerating ? 0.45 : 1)
            }
            .padding(12)
        }
    }

    private func messageBubble(_ text: String, isAssistant: Bool) -> some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundStyle(.white.opacity(isAssistant ? 0.9 : 0.96))
            .padding(12)
            .background(isAssistant ? surface : Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
            .frame(maxWidth: 290, alignment: .leading)
    }

    private func send() {
        let value = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        prompt = ""
        messages.append(LocalAIMessage(role: .user, text: value))
        let history = messages.dropLast().map { message in
            "\(message.role == .user ? "user" : "assistant"): \(message.text)"
        }
        engine.generate(value, history: Array(history)) { answer in
            messages.append(LocalAIMessage(role: .assistant, text: answer))
        }
    }
}
