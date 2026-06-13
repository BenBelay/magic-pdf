import Foundation

struct MagicPDFAPI {
    var baseURL: URL

    func explain(_ request: AICommandRequest) async throws -> ExplanationResponse {
        try await post(path: "/api/ai/explain", body: request)
    }

    func diagram(_ request: AICommandRequest) async throws -> DiagramResponse {
        try await post(path: "/api/ai/diagram", body: request)
    }

    func image(_ request: AICommandRequest) async throws -> ImageResponse {
        do {
            return try await post(path: "/api/ai/image", body: request)
        } catch APIError.badResponse(let statusCode, let message)
            where statusCode == 404 || message.localizedCaseInsensitiveContains("not found") {
            print("[MagicPDF] image endpoint unavailable; using local flat icon fallback")
            return ImageResponse.localFallback(for: request)
        }
    }

    func interpret(_ request: InterpretRequest) async throws -> InterpretResponse {
        try await post(path: "/api/ai/interpret", body: request)
    }

    private func post<Request: Encodable, Response: Decodable>(path: String, body: Request) async throws -> Response {
        var url = baseURL
        url.append(path: path)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        print("[MagicPDF] request started url=\(url.absoluteString)")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            print("[MagicPDF] request failed url=\(url.absoluteString) error=\(error.localizedDescription)")
            throw error
        }

        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            print("[MagicPDF] request bad response url=\(url.absoluteString) body=\(String(data: data, encoding: .utf8) ?? "Unknown error")")
            throw APIError.badResponse(
                statusCode: (response as? HTTPURLResponse)?.statusCode ?? -1,
                message: String(data: data, encoding: .utf8) ?? "Unknown error"
            )
        }

        return try JSONDecoder().decode(Response.self, from: data)
    }
}

enum APIError: LocalizedError {
    case badResponse(statusCode: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .badResponse(let statusCode, let message):
            return "Backend request failed (\(statusCode)): \(message)"
        }
    }
}

struct AICommandRequest: Codable {
    var gestureType: String
    var commandText: String
    var pageIndex: Int
    var selectedText: String
    var pageText: String
    var selectionImageMimeType: String?
    var selectionImageBase64: String?
}

struct InterpretRequest: Codable {
    var gestureType: String
    var commandText: String
    var selectedText: String
}

struct InterpretResponse: Codable {
    var intent: String
    var confidence: Double
}

struct ExplanationResponse: Codable {
    var title: String
    var summary: String
    var explanation: String
    var keyPoints: [String]
    var examples: [String]
    var followUps: [String]

    var cardBody: String {
        var sections = [summary, explanation]

        if !keyPoints.isEmpty {
            sections.append("Key points:\n" + keyPoints.map { "- \($0)" }.joined(separator: "\n"))
        }

        if !examples.isEmpty {
            sections.append("Examples:\n" + examples.map { "- \($0)" }.joined(separator: "\n"))
        }

        if !followUps.isEmpty {
            sections.append("Try next:\n" + followUps.map { "- \($0)" }.joined(separator: "\n"))
        }

        return sections.joined(separator: "\n\n")
    }
}

struct DiagramResponse: Codable {
    var title: String
    var diagramType: String
    var nodes: [DiagramNode]
    var edges: [DiagramEdge]
    var imageMimeType: String?
    var imageAspectRatio: Double?
    var imageDataURL: String?

    var cardBody: String {
        let nodeText = nodes.map { "- \($0.label): \($0.detail)" }.joined(separator: "\n")
        let edgeText = edges.map { "- \($0.from) -> \($0.to): \($0.label)" }.joined(separator: "\n")
        return "Type: \(diagramType)\n\nNodes:\n\(nodeText)\n\nEdges:\n\(edgeText)"
    }
}

struct DiagramNode: Codable {
    var id: String
    var label: String
    var detail: String
}

struct DiagramEdge: Codable {
    var from: String
    var to: String
    var label: String
}

struct ImageResponse: Codable {
    var title: String
    var description: String
    var styleTags: [String]
    var palette: [String]
    var imageMimeType: String
    var imageDataURL: String

    var cardBody: String {
        var sections = [description]

        if !styleTags.isEmpty {
            sections.append("Style: " + styleTags.joined(separator: ", "))
        }

        if !palette.isEmpty {
            sections.append("Palette: " + palette.joined(separator: ", "))
        }

        return sections.joined(separator: "\n\n")
    }
}

private extension ImageResponse {
    static func localFallback(for request: AICommandRequest) -> ImageResponse {
        let sourceText = request.selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = sourceText.isEmpty || sourceText == "Marked PDF section"
            ? "Flat image"
            : truncated(sourceText, maximumLength: 42)
        let description = "A local flat vector icon for the marked PDF section. Update the backend to enable AI-specific image briefs."
        let svg = flatIconSVG(title: title, description: description)
        let encoded = Data(svg.utf8).base64EncodedString()

        return ImageResponse(
            title: title,
            description: description,
            styleTags: ["flat vector illustration", "minimal icon", "geometric shapes", "limited palette"],
            palette: ["blue", "gray", "orange", "yellow"],
            imageMimeType: "image/svg+xml",
            imageDataURL: "data:image/svg+xml;base64,\(encoded)"
        )
    }

    static func flatIconSVG(title: String, description: String) -> String {
        let escapedTitle = xmlEscaped(title)
        let escapedDescription = xmlEscaped(description)

        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" width="900" height="640" viewBox="0 0 900 640" role="img" aria-labelledby="title desc">
          <title id="title">\(escapedTitle)</title>
          <desc id="desc">\(escapedDescription)</desc>
          <defs>
            <filter id="shadow" x="-20%" y="-20%" width="140%" height="140%">
              <feDropShadow dx="0" dy="10" stdDeviation="8" flood-color="#0f172a" flood-opacity="0.14" />
            </filter>
          </defs>
          <rect width="900" height="640" fill="#f8fafc" />
          <circle cx="724" cy="124" r="54" fill="#facc15" />
          <circle cx="154" cy="136" r="34" fill="#dbeafe" />
          <circle cx="198" cy="132" r="44" fill="#e0f2fe" />
          <rect x="118" y="136" width="150" height="34" rx="17" fill="#dbeafe" />
          <path d="M0 488 L190 338 L354 488 Z" fill="#cbd5e1" />
          <path d="M126 488 L344 278 L570 488 Z" fill="#94a3b8" />
          <path d="M344 278 L410 356 L292 356 Z" fill="#f8fafc" opacity="0.92" />
          <path d="M0 510 C130 468 250 470 374 508 C508 550 666 548 900 492 L900 640 L0 640 Z" fill="#bfdbfe" />
          <path d="M0 552 C168 522 310 526 440 558 C586 594 726 578 900 542 L900 640 L0 640 Z" fill="#2563eb" opacity="0.28" />
          <g filter="url(#shadow)">
            <rect x="250" y="142" width="400" height="322" rx="32" fill="#ffffff" />
            <rect x="282" y="174" width="336" height="258" rx="24" fill="#ffffff" />
            <circle cx="390" cy="284" r="72" fill="#2563eb" />
            <rect x="450" y="224" width="112" height="112" rx="28" fill="#f97316" />
            <path d="M340 388 H560 L508 314 H392 Z" fill="#facc15" />
            <circle cx="506" cy="278" r="34" fill="#ffffff" opacity="0.82" />
            <rect x="372" y="252" width="96" height="18" rx="9" fill="#bfdbfe" />
          </g>
        </svg>
        """
    }

    static func truncated(_ text: String, maximumLength: Int) -> String {
        guard text.count > maximumLength else {
            return text
        }

        return String(text.prefix(maximumLength - 3)) + "..."
    }

    static func xmlEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

// Future integration skeletons only.
//
// These types are intentionally not called by the current UI or API layer. They
// document the planned client-side boundaries for CopilotKit AG-UI, A2UI, and
// Linkup without implying those services are active.
enum FutureAgentIntegrationSkeleton {
    static let runtimeEnabled = false

    struct CopilotKitAGUIEvent: Codable, Hashable {
        var type: String
        var runID: String
        var timestamp: Date
        var payload: [String: String]

        static func runStarted(commandText: String, selectedText: String) -> Self {
            CopilotKitAGUIEvent(
                type: "run_started",
                runID: "pending-run",
                timestamp: Date(),
                payload: [
                    "commandText": commandText,
                    "selectedTextLength": String(selectedText.count)
                ]
            )
        }

        static func runFinished(objectKind: WorkspaceObject.Kind, title: String) -> Self {
            CopilotKitAGUIEvent(
                type: "run_finished",
                runID: "pending-run",
                timestamp: Date(),
                payload: [
                    "objectKind": objectKind.rawValue,
                    "title": title
                ]
            )
        }
    }

    struct A2UIComponent: Codable, Hashable {
        var name: String
        var version: String
        var enabled: Bool
        var controls: [Control]

        struct Control: Codable, Hashable {
            var type: String
            var id: String
            var options: [String]
        }

        static let flatImageControls = A2UIComponent(
            name: "FlatImageControls",
            version: "0.0-skeleton",
            enabled: false,
            controls: [
                Control(type: "segmented", id: "style", options: ["flat", "icon", "infographic"]),
                Control(type: "select", id: "palette", options: ["blue", "gray", "orange", "yellow"]),
                Control(type: "button", id: "regenerate", options: [])
            ]
        )
    }

    struct LinkupRetrievalRequest: Codable, Hashable {
        var query: String
        var selectedText: String
        var enabled: Bool = false
    }

    struct LinkupRetrievalResponse: Codable, Hashable {
        var provider = "linkup"
        var enabled = false
        var results: [String] = []
        var note = "Skeleton only. Linkup retrieval is not active in this client."
    }
}
