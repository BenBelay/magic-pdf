import Foundation
import PDFKit
import UIKit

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
        let selectionImage = renderSelectionImage(on: page, pageBounds: expandedRect)

        return PDFSelectionContext(
            pageIndex: pageIndex,
            pageBounds: expandedRect,
            selectedText: selectedText,
            pageText: pageText,
            selectionImageMimeType: selectionImage?.mimeType,
            selectionImageBase64: selectionImage?.base64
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

    private func renderSelectionImage(on page: PDFPage, pageBounds: CGRect) -> (mimeType: String, base64: String)? {
        let pageBox = page.bounds(for: .cropBox)
        let initialCropBounds = pageBounds
            .intersection(pageBox)

        guard !initialCropBounds.isNull,
              !initialCropBounds.isEmpty else {
            return nil
        }

        let cropBounds = initialCropBounds
            .insetBy(dx: -8, dy: -8)
            .intersection(pageBox)

        guard !cropBounds.isNull,
              !cropBounds.isEmpty,
              cropBounds.width > 4,
              cropBounds.height > 4 else {
            return nil
        }

        let maximumDimension: CGFloat = 1400
        let scale = min(3, max(1, maximumDimension / max(cropBounds.width, cropBounds.height)))
        let imageSize = CGSize(width: cropBounds.width * scale, height: cropBounds.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: imageSize, format: format)
        let image = renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: imageSize))

            let cgContext = context.cgContext
            cgContext.saveGState()
            cgContext.translateBy(x: 0, y: imageSize.height)
            cgContext.scaleBy(x: scale, y: -scale)
            cgContext.translateBy(x: -cropBounds.minX, y: -cropBounds.minY)
            page.draw(with: .cropBox, to: cgContext)
            cgContext.restoreGState()
        }

        guard let data = image.jpegData(compressionQuality: 0.82) else {
            return nil
        }

        return ("image/jpeg", data.base64EncodedString())
    }
}

struct PDFSelectionContext: Hashable {
    var pageIndex: Int
    var pageBounds: CGRect
    var selectedText: String
    var pageText: String
    var selectionImageMimeType: String?
    var selectionImageBase64: String?
}
