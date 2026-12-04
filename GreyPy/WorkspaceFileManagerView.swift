import SwiftUI
import Foundation

struct WorkspaceFileManagerView: View {
    let onOpen: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var directory: URL
    @State private var entries: [Entry] = []
    @State private var errorMessage: String?
    @State private var showError = false

    private struct Entry: Identifiable {
        let url: URL
        let isDirectory: Bool
        var id: String { url.path }
    }

    init(onOpen: @escaping (URL) -> Void) {
        self.onOpen = onOpen
        _directory = State(initialValue: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0])
    }

    private var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 23))
                            .foregroundStyle(Color(red: 0.43, green: 0.78, blue: 0.70))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(directory.lastPathComponent.isEmpty ? "Documents" : directory.lastPathComponent)
                                .font(.system(size: 16, weight: .semibold))
                            Text(directory.path.replacingOccurrences(of: documentsURL.path, with: "Documents"))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text("\(entries.count) items")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 5)
                }

                if entries.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "folder")
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("Folder is empty")
                            .font(.system(size: 15, weight: .semibold))
                        Text("Create a notebook or Python file using the + menu.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 34)
                    .listRowBackground(Color.clear)
                } else {
                    Section("FILES") {
                        ForEach(entries) { entry in
                            Button {
                                if entry.isDirectory {
                                    directory = entry.url
                                    loadEntries()
                                } else {
                                    onOpen(entry.url)
                                    dismiss()
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: icon(for: entry))
                                        .font(.system(size: 18, weight: .medium))
                                        .foregroundStyle(entry.isDirectory ? Color.orange : Color(red: 0.43, green: 0.78, blue: 0.70))
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(entry.url.lastPathComponent)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(entry.isDirectory ? "Folder" : fileDescription(entry.url))
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if entry.isDirectory {
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) {
                                    delete(entry)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(red: 0.055, green: 0.067, blue: 0.075))
            .navigationTitle("File manager")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if directory.standardizedFileURL != documentsURL.standardizedFileURL {
                            directory = directory.deletingLastPathComponent()
                            loadEntries()
                        }
                    } label: {
                        Image(systemName: "arrow.left")
                    }
                    .disabled(directory.standardizedFileURL == documentsURL.standardizedFileURL)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            createFile(extension: "txt", folder: "Notebooks", prefix: "Notebook")
                        } label: {
                            Label("New notebook", systemImage: "note.text")
                        }
                        Button {
                            createFile(extension: "py", folder: nil, prefix: "Untitled")
                        } label: {
                            Label("New Python file", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear(perform: loadEntries)
            .alert("File manager", isPresented: $showError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "An unknown error occurred.")
            }
        }
        .preferredColorScheme(.dark)
    }

    private func icon(for entry: Entry) -> String {
        if entry.isDirectory { return "folder.fill" }
        switch entry.url.pathExtension.lowercased() {
        case "py": return "chevron.left.forwardslash.chevron.right"
        case "txt", "md": return "note.text"
        case "json": return "curlybraces"
        case "csv": return "tablecells"
        case "log": return "doc.text.magnifyingglass"
        default: return "doc.text"
        }
    }

    private func fileDescription(_ url: URL) -> String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return "\(url.pathExtension.uppercased()) · \(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))"
    }

    private func loadEntries() {
        do {
            let urls = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )
            let supported = Set(["py", "txt", "md", "json", "csv", "log"])
            entries = urls.compactMap { url in
                let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                guard isDirectory || supported.contains(url.pathExtension.lowercased()) else { return nil }
                return Entry(url: url, isDirectory: isDirectory)
            }.sorted {
                if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
                return $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending
            }
        } catch {
            entries = []
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    private func createFile(extension fileExtension: String, folder: String?, prefix: String) {
        do {
            var target = directory
            if let folder {
                target = documentsURL.appendingPathComponent(folder, isDirectory: true)
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            }
            let url = uniqueURL(in: target, prefix: prefix, extension: fileExtension)
            let initial = fileExtension == "py" ? "# \(url.deletingPathExtension().lastPathComponent)\n\n" : "New notebook\n\n"
            try initial.write(to: url, atomically: true, encoding: .utf8)
            if target.standardizedFileURL == directory.standardizedFileURL {
                loadEntries()
            } else {
                directory = target
                loadEntries()
            }
            onOpen(url)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    private func uniqueURL(in folder: URL, prefix: String, extension fileExtension: String) -> URL {
        var index = 1
        while true {
            let name = "\(prefix) \(index).\(fileExtension)"
            let candidate = folder.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }

    private func delete(_ entry: Entry) {
        do {
            try FileManager.default.removeItem(at: entry.url)
            loadEntries()
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}
