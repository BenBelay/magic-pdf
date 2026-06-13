import Foundation
import PDFKit

@MainActor
final class WorkspaceDocument: ObservableObject {
    @Published private(set) var pdfURL: URL?
    @Published var objects: [WorkspaceObject] = []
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
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func addObject(_ object: WorkspaceObject) {
        objects.append(object)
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
