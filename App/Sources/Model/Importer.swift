import AppKit
import UniformTypeIdentifiers

/// File > Import Text Files…: .txt and .md files, or folders of them, become notes. Each note
/// keeps its file's creation and modification dates.
@MainActor
enum Importer {
    static let extensions: Set<String> = ["txt", "md", "markdown", "text"]

    static func run(into model: AppModel) {
        let panel = NSOpenPanel()
        panel.title = "Import Text Files"
        panel.prompt = "Import"
        panel.message = "Choose .txt or .md files, or folders that contain them."
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.plainText, UTType(filenameExtension: "md") ?? .plainText, .folder]
        guard panel.runModal() == .OK else { return }

        var skipped: [String] = []
        let notes = files(in: panel.urls).compactMap { url -> Note? in
            guard let note = note(from: url) else { skipped.append(url.lastPathComponent); return nil }
            return note
        }
        model.importNotes(notes)

        let alert = NSAlert()
        alert.messageText = notes.count == 1 ? "Imported 1 note" : "Imported \(notes.count) notes"
        if !skipped.isEmpty {
            alert.informativeText = "Could not read: " + skipped.prefix(10).joined(separator: ", ")
                + (skipped.count > 10 ? " and \(skipped.count - 10) more" : "")
        }
        alert.runModal()
    }

    static func files(in urls: [URL]) -> [URL] {
        var result: [URL] = []
        for url in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                                            options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while let file = walker?.nextObject() as? URL {
                    if extensions.contains(file.pathExtension.lowercased()) { result.append(file) }
                }
            } else {
                result.append(url)
            }
        }
        return result
    }

    static func note(from url: URL) -> Note? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let body = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .utf16)
            ?? String(data: data, encoding: .isoLatin1)
        guard var body else { return nil }
        body = body.replacingOccurrences(of: "\r\n", with: "\n")
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        let modified = values?.contentModificationDate ?? Date()
        return Note(body: body, createdAt: values?.creationDate ?? modified, updatedAt: modified)
    }
}
