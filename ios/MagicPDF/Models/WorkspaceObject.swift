import Foundation
import CoreGraphics

struct WorkspaceObject: Identifiable, Codable, Hashable {
    enum Kind: String, Codable {
        case explanationCard
        case diagram
        case image
        case loading
        case widget
    }

    let id: UUID
    var kind: Kind
    var anchor: PDFAnchor
    var title: String
    var body: String
    var metadata: [String: String]

    init(
        id: UUID = UUID(),
        kind: Kind,
        anchor: PDFAnchor,
        title: String,
        body: String,
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.kind = kind
        self.anchor = anchor
        self.title = title
        self.body = body
        self.metadata = metadata
    }
}

struct PDFAnchor: Codable, Hashable {
    var pageIndex: Int
    var pageBounds: CodableCGRect
    var selectedText: String
}

struct CodableCGRect: Codable, Hashable {
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat

    init(_ rect: CGRect) {
        x = rect.origin.x
        y = rect.origin.y
        width = rect.width
        height = rect.height
    }

    var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

struct PencilCommand: Hashable {
    enum GestureType: String {
        case underline
        case circle
        case box
        case arrow
        case handwriting
        case unknown
    }

    var gestureType: GestureType
    var commandText: String
    var viewBounds: CGRect
}
