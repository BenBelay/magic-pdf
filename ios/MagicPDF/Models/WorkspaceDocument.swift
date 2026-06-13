import Foundation
import PDFKit

@MainActor
final class WorkspaceDocument: ObservableObject {
    @Published private(set) var pdfURL: URL?
    @Published var objects: [WorkspaceObject] = []
    @Published var readingMarks: [ReadingMark] = []
    @Published var isProcessingCommand = false
    @Published var lastError: String?
    private var processingCommandCount = 0

    func openPDF(at url: URL) {
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            pdfURL = try importPDF(from: url)
            objects = []
            readingMarks = []
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func addObject(_ object: WorkspaceObject) {
        objects.append(object)
    }

    func replaceObject(id: UUID, with object: WorkspaceObject) {
        guard let index = objects.firstIndex(where: { $0.id == id }) else {
            objects.append(object)
            return
        }

        objects[index] = object
    }

    func removeObject(id: UUID) {
        objects.removeAll { $0.id == id }
    }

    func beginReadingMark(commandText: String) -> UUID {
        let mark = ReadingMark(commandText: commandText)
        readingMarks.append(mark)
        return mark.id
    }

    func endReadingMark(id: UUID) {
        readingMarks.removeAll { $0.id == id }
    }

    func beginCommandProcessing() {
        processingCommandCount += 1
        isProcessingCommand = processingCommandCount > 0
    }

    func endCommandProcessing() {
        processingCommandCount = max(processingCommandCount - 1, 0)
        isProcessingCommand = processingCommandCount > 0
    }

    func objects(onPage pageIndex: Int) -> [WorkspaceObject] {
        objects.filter { $0.anchor.pageIndex == pageIndex }
    }

    private func importPDF(from sourceURL: URL) throws -> URL {
        let fileManager = FileManager.default
        let appSupport = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let importsDirectory = appSupport.appending(path: "ImportedPDFs", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: importsDirectory, withIntermediateDirectories: true)

        let sanitizedName = sourceURL.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "/", with: "-")
        let destinationURL = importsDirectory
            .appending(path: "\(UUID().uuidString)-\(sanitizedName)", directoryHint: .notDirectory)
            .appendingPathExtension("pdf")

        try fileManager.copyItem(at: sourceURL, to: destinationURL)
        return destinationURL
    }
}

struct ReadingMark: Identifiable, Hashable {
    let id: UUID
    var commandText: String
    var createdAt: Date

    init(id: UUID = UUID(), commandText: String, createdAt: Date = Date()) {
        self.id = id
        self.commandText = commandText
        self.createdAt = createdAt
    }
}
