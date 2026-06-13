import Foundation
import PDFKit

struct PDFTextExtractor {
    func selectionContext(pdfView: PDFView, command: PencilCommand) -> PDFSelectionContext? {
        let center = CGPoint(x: command.viewBounds.midX, y: command.viewBounds.midY)
        guard let page = pdfView.page(for: center, nearest: true),
              let document = pdfView.document else {
            return nil
        }

        let pageIndex = document.index(for: page)
        let pageRect = pdfView.convert(command.viewBounds, to: page)
        let selection = bestSelection(on: page, for: command, pageRect: pageRect)
        let expandedRect = selection.bounds
        let selectedText = selection.text
        let pageText = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        return PDFSelectionContext(
            pageIndex: pageIndex,
            pageBounds: expandedRect,
            selectedText: selectedText,
            pageText: pageText
        )
    }

    private func bestSelection(on page: PDFPage, for command: PencilCommand, pageRect: CGRect) -> (bounds: CGRect, text: String) {
        let candidates = selectionCandidates(for: command, pageRect: pageRect)

        for candidate in candidates {
            let text = page.selection(for: candidate)?
                .string?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            if !text.isEmpty {
                return (candidate, text)
            }
        }

        return (candidates.first ?? pageRect, "")
    }

    private func selectionCandidates(for command: PencilCommand, pageRect: CGRect) -> [CGRect] {
        switch command.gestureType {
        case .underline:
            let minimumHeight: CGFloat = 76
            let lineHeight = max(pageRect.height, 1)
            return [
                CGRect(
                    x: pageRect.minX - 16,
                    y: pageRect.minY - 10,
                    width: pageRect.width + 32,
                    height: max(minimumHeight, lineHeight + 66)
                ),
                CGRect(
                    x: pageRect.minX - 16,
                    y: pageRect.minY - 66,
                    width: pageRect.width + 32,
                    height: max(minimumHeight, lineHeight + 66)
                ),
                pageRect.insetBy(dx: -18, dy: -36)
            ]
        case .circle:
            return [
                pageRect.insetBy(dx: -14, dy: -14),
                pageRect.insetBy(dx: -24, dy: -24)
            ]
        case .box, .arrow, .handwriting, .unknown:
            return [pageRect.insetBy(dx: -12, dy: -10)]
        }
    }
}

struct PDFSelectionContext: Hashable {
    var pageIndex: Int
    var pageBounds: CGRect
    var selectedText: String
    var pageText: String
}
