import PDFKit
import SwiftUI
import UIKit
import WebKit

struct PDFWorkspaceView: View {
    let pdfURL: URL
    @ObservedObject var workspace: WorkspaceDocument
    let api: MagicPDFAPI
    @State private var interactionMode: WorkspaceInteractionMode = .navigate
    @State private var penStyle = PenStyle.defaultValue
    @State private var undoInkRequestID = 0
    @State private var clearInkRequestID = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            PDFWorkspaceRepresentable(
                pdfURL: pdfURL,
                workspace: workspace,
                api: api,
                interactionMode: interactionMode,
                penStyle: penStyle,
                undoInkRequestID: undoInkRequestID,
                clearInkRequestID: clearInkRequestID
            )
            .ignoresSafeArea(edges: .bottom)

            if !workspace.readingMarks.isEmpty || workspace.lastError != nil {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(workspace.readingMarks) { mark in
                        ReadingMarkToast(mark: mark)
                    }

                    if let lastError = workspace.lastError {
                        HStack(alignment: .top, spacing: 10) {
                            Text(lastError)
                                .font(.footnote)
                                .foregroundStyle(.red)

                            Button {
                                workspace.lastError = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .frame(maxWidth: 380, alignment: .leading)
                    }
                }
                .padding()
                .zIndex(2)
            }

            VStack {
                Spacer()
                VStack(alignment: .trailing, spacing: 8) {
                    if interactionMode == .draw {
                        PenStyleControls(
                            penStyle: $penStyle,
                            undo: { undoInkRequestID += 1 },
                            clear: { clearInkRequestID += 1 }
                        )
                    }

                    HStack(spacing: 8) {
                        modeButton(.navigate, systemImage: "hand.draw")
                        modeButton(.draw, systemImage: "pencil.tip")
                    }
                    .padding(8)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func modeButton(_ mode: WorkspaceInteractionMode, systemImage: String) -> some View {
        Button {
            interactionMode = mode
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 38, height: 34)
        }
        .buttonStyle(.plain)
        .foregroundStyle(interactionMode == mode ? Color.white : Color.primary)
        .background(
            interactionMode == mode ? Color.blue : Color.clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
        .accessibilityLabel(mode.accessibilityLabel)
    }
}

struct PenStyle: Equatable {
    var color: PenColor
    var lineWidth: CGFloat

    static let defaultValue = PenStyle(color: .blue, lineWidth: 3)
}

enum PenColor: String, CaseIterable, Identifiable {
    case black
    case blue
    case red
    case green
    case yellow

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .black:
            return .black
        case .blue:
            return .blue
        case .red:
            return .red
        case .green:
            return .green
        case .yellow:
            return .yellow
        }
    }

    var uiColor: UIColor {
        switch self {
        case .black:
            return .label
        case .blue:
            return .systemBlue
        case .red:
            return .systemRed
        case .green:
            return .systemGreen
        case .yellow:
            return .systemYellow
        }
    }

    var accessibilityLabel: String {
        rawValue.capitalized
    }
}

private struct PenStyleControls: View {
    @Binding var penStyle: PenStyle
    let undo: () -> Void
    let clear: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(PenColor.allCases) { color in
                    Button {
                        penStyle.color = color
                    } label: {
                        Circle()
                            .fill(color.color)
                            .frame(width: 22, height: 22)
                            .overlay(
                                Circle()
                                    .stroke(penStyle.color == color ? Color.primary : Color.clear, lineWidth: 2)
                            )
                            .padding(3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(color.accessibilityLabel) pen")
                }
            }

            Slider(value: $penStyle.lineWidth, in: 1...12, step: 1)
                .frame(width: 120)
                .accessibilityLabel("Pen width")

            Button(action: undo) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 34, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Undo last pen stroke")

            Button(action: clear) {
                Image(systemName: "trash")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 34, height: 30)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.red)
            .accessibilityLabel("Clear pen strokes")
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct ReadingMarkToast: View {
    let mark: ReadingMark

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)

            VStack(alignment: .leading, spacing: 2) {
                Text("Reading mark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(commandLabel(for: mark.commandText))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .shadow(color: Color.black.opacity(0.12), radius: 8, x: 0, y: 4)
        .frame(maxWidth: 220, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Reading mark, \(commandLabel(for: mark.commandText))")
    }

    private func commandLabel(for commandText: String) -> String {
        switch commandText {
        case "explain":
            return "Explain"
        case "why":
            return "Why"
        case "simplify":
            return "Simplify"
        case "summarize":
            return "Summarize"
        case "define":
            return "Define"
        case "diagram":
            return "Diagram"
        case "draw":
            return "Draw"
        case "image":
            return "Image"
        default:
            return commandText
                .replacingOccurrences(of: "_", with: " ")
                .capitalized
        }
    }
}

struct PDFWorkspaceRepresentable: UIViewRepresentable {
    let pdfURL: URL
    @ObservedObject var workspace: WorkspaceDocument
    let api: MagicPDFAPI
    let interactionMode: WorkspaceInteractionMode
    let penStyle: PenStyle
    let undoInkRequestID: Int
    let clearInkRequestID: Int

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PDFWorkspaceContainerView {
        let view = PDFWorkspaceContainerView()
        view.onCommand = { command, pdfView in
            Task { @MainActor in
                await handle(command: command, pdfView: pdfView)
            }
        }
        view.onNonCommandDrawing = {
            Task { @MainActor in
                if !workspace.isProcessingCommand {
                    workspace.lastError = nil
                }
            }
        }
        view.loadPDF(url: pdfURL)
        view.setInteractionMode(interactionMode)
        view.setPenStyle(penStyle)
        return view
    }

    func updateUIView(_ uiView: PDFWorkspaceContainerView, context: Context) {
        uiView.loadPDF(url: pdfURL)
        uiView.setInteractionMode(interactionMode)
        uiView.setPenStyle(penStyle)
        uiView.render(objects: workspace.objects)

        if context.coordinator.lastUndoInkRequestID != undoInkRequestID {
            context.coordinator.lastUndoInkRequestID = undoInkRequestID
            uiView.undoLastInkAnnotation()
        }

        if context.coordinator.lastClearInkRequestID != clearInkRequestID {
            context.coordinator.lastClearInkRequestID = clearInkRequestID
            uiView.clearInkAnnotations()
        }
    }

    @MainActor
    private func handle(command: PencilCommand, pdfView: PDFView) async {
        let readingMarkID = workspace.beginReadingMark(commandText: command.commandText)
        defer {
            workspace.endReadingMark(id: readingMarkID)
        }

        let extractor = PDFTextExtractor()
        guard let context = extractor.selectionContext(pdfView: pdfView, command: command) else {
            print("[MagicPDF] command \(command.gestureType.rawValue) could not be mapped to a PDF page")
            workspace.lastError = "Could not map the pencil mark to the PDF."
            return
        }

        print("[MagicPDF] command \(command.gestureType.rawValue) selectedTextLength=\(context.selectedText.count)")

        let trimmedSelectedText = context.selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasSelectionImage = !(context.selectionImageBase64?.isEmpty ?? true)
        guard !trimmedSelectedText.isEmpty || hasSelectionImage || command.commandText == "image" || command.commandText == "draw" else {
            print("[MagicPDF] command \(command.gestureType.rawValue) ignored because no PDF text was selected")
            if !workspace.isProcessingCommand {
                workspace.lastError = nil
            }
            return
        }

        workspace.beginCommandProcessing()
        defer {
            workspace.endCommandProcessing()
        }
        workspace.lastError = nil

        let requestSelectedText = trimmedSelectedText.isEmpty && (command.commandText == "image" || command.commandText == "draw")
            ? "Marked PDF section"
            : context.selectedText

        let request = AICommandRequest(
            gestureType: command.gestureType.rawValue,
            commandText: command.commandText,
            pageIndex: context.pageIndex,
            selectedText: requestSelectedText,
            pageText: context.pageText,
            selectionImageMimeType: context.selectionImageMimeType,
            selectionImageBase64: context.selectionImageBase64
        )

        let anchor = PDFAnchor(
            pageIndex: context.pageIndex,
            pageBounds: CodableCGRect(context.pageBounds),
            selectedText: requestSelectedText
        )

        do {
            if command.commandText == "image" || command.commandText == "draw" {
                let response = try await api.image(request)
                workspace.addObject(
                    WorkspaceObject(
                        kind: .image,
                        anchor: anchor,
                        title: response.title,
                        body: response.cardBody,
                        metadata: [
                            "description": response.description,
                            "palette": response.palette.joined(separator: ", "),
                            "styleTags": response.styleTags.joined(separator: ", "),
                            "imageMimeType": response.imageMimeType,
                            "imageDataURL": response.imageDataURL
                        ]
                    )
                )
            } else if command.commandText == "diagram" {
                let response = try await api.diagram(request)
                workspace.addObject(
                    WorkspaceObject(
                        kind: .diagram,
                        anchor: anchor,
                        title: response.title,
                        body: response.cardBody,
                        metadata: [
                            "diagramType": response.diagramType,
                            "imageMimeType": response.imageMimeType ?? "",
                            "imageAspectRatio": response.imageAspectRatio.map { String($0) } ?? "",
                            "imageDataURL": response.imageDataURL ?? ""
                        ]
                    )
                )
            } else {
                let response = try await api.explain(request)
                workspace.addObject(
                    WorkspaceObject(
                        kind: .explanationCard,
                        anchor: anchor,
                        title: response.title,
                        body: response.cardBody
                    )
                )
            }
        } catch {
            workspace.lastError = error.localizedDescription
        }

    }

    final class Coordinator {
        var lastUndoInkRequestID = 0
        var lastClearInkRequestID = 0
    }
}

enum WorkspaceInteractionMode {
    case navigate
    case draw

    var accessibilityLabel: String {
        switch self {
        case .navigate:
            return "Navigate PDF"
        case .draw:
            return "Draw on PDF"
        }
    }
}

final class PDFWorkspaceContainerView: UIView {
    let pdfView = PDFView()
    private let drawingOverlay = PDFDrawingOverlayView()
    private let commandInputView = ScribbleCommandInputView()
    private let pencilDrawingRecognizer = PencilDrawingGestureRecognizer()
    private let interpreter = GestureInterpreter()
    private var interactionMode: WorkspaceInteractionMode = .navigate
    private var loadedURL: URL?
    private var objectViews: [UUID: UIView] = [:]
    private var renderedObjects: [UUID: WorkspaceObject] = [:]
    private var objectPageRects: [UUID: CGRect] = [:]
    private var objectLogicalSizes: [UUID: CGSize] = [:]
    private weak var observedScrollView: UIScrollView?
    private var scrollViewContentOffsetObservation: NSKeyValueObservation?
    private var scrollViewBoundsObservation: NSKeyValueObservation?
    private var saveWorkItem: DispatchWorkItem?
    private var commandWorkItem: DispatchWorkItem?
    private var commandTask: Task<Void, Never>?
    private var pendingStrokeBatch: [[CGPoint]] = []
    private var recentTargetCommands: [CachedTargetCommand] = []
    private var pendingScribbleTarget: PencilCommand?
    private var scribbleSubmitWorkItem: DispatchWorkItem?
    private var penStyle = PenStyle.defaultValue
    private var addedInkAnnotations: [(page: PDFPage, annotation: PDFAnnotation)] = []

    var onCommand: ((PencilCommand, PDFView) -> Void)?
    var onNonCommandDrawing: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        pdfView.frame = bounds
        drawingOverlay.frame = bounds
        observePDFScrollViewIfNeeded()
        positionAllObjects()
        keepCommandInputVisible()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        scrollViewContentOffsetObservation?.invalidate()
        scrollViewBoundsObservation?.invalidate()
        scribbleSubmitWorkItem?.cancel()
    }

    func loadPDF(url: URL) {
        guard loadedURL != url else {
            return
        }

        loadedURL = url
        pdfView.document = PDFDocument(url: url)
        objectPageRects.removeAll()
        objectLogicalSizes.removeAll()
        saveWorkItem?.cancel()
        commandWorkItem?.cancel()
        commandTask?.cancel()
        scribbleSubmitWorkItem?.cancel()
        pendingStrokeBatch.removeAll()
        recentTargetCommands.removeAll()
        pendingScribbleTarget = nil
        addedInkAnnotations.removeAll()
        commandInputView.dismiss()
        observePDFScrollViewIfNeeded()
        positionAllObjects()
    }

    func setInteractionMode(_ mode: WorkspaceInteractionMode) {
        guard interactionMode != mode else {
            return
        }

        interactionMode = mode

        switch mode {
        case .navigate:
            drawingOverlay.isUserInteractionEnabled = false
            pencilDrawingRecognizer.isEnabled = true
        case .draw:
            drawingOverlay.isUserInteractionEnabled = true
            pencilDrawingRecognizer.isEnabled = false
        }
    }

    func setPenStyle(_ style: PenStyle) {
        guard penStyle != style else {
            return
        }

        penStyle = style
        drawingOverlay.penStyle = style
    }

    func undoLastInkAnnotation() {
        clearPendingStrokeInterpretation()

        if let lastAnnotation = addedInkAnnotations.popLast() {
            lastAnnotation.page.removeAnnotation(lastAnnotation.annotation)
            schedulePDFSave()
            return
        }

        guard let lastAnnotation = inkAnnotations().last else {
            return
        }

        lastAnnotation.page.removeAnnotation(lastAnnotation.annotation)
        schedulePDFSave()
    }

    func clearInkAnnotations() {
        clearPendingStrokeInterpretation()

        let annotations = inkAnnotations()
        guard !annotations.isEmpty else {
            return
        }

        for annotation in annotations {
            annotation.page.removeAnnotation(annotation.annotation)
        }
        addedInkAnnotations.removeAll()
        schedulePDFSave()
    }

    func render(objects: [WorkspaceObject]) {
        let existingIDs = Set(objectViews.keys)
        let incomingIDs = Set(objects.map(\.id))
        let previousRenderedObjects = renderedObjects
        renderedObjects = Dictionary(uniqueKeysWithValues: objects.map { ($0.id, $0) })

        for id in existingIDs.subtracting(incomingIDs) {
            objectViews[id]?.removeFromSuperview()
            objectViews[id] = nil
            objectPageRects[id] = nil
            objectLogicalSizes[id] = nil
        }

        for object in objects {
            if let renderedObject = previousRenderedObjects[object.id],
               renderedObject != object {
                objectViews[object.id]?.removeFromSuperview()
                objectViews[object.id] = nil
                objectPageRects[object.id] = nil
                objectLogicalSizes[object.id] = nil
            }

            if objectViews[object.id] == nil {
                let card = WorkspaceCardView(object: object)
                card.onDragDelta = { [weak self] delta in
                    self?.moveObject(id: object.id, byViewportDelta: delta)
                }
                card.onResizeDelta = { [weak self] delta in
                    self?.resizeObject(id: object.id, byViewportDelta: delta)
                }
                objectViews[object.id] = card
                addSubview(card)
            }

            if objectLogicalSizes[object.id] == nil {
                objectLogicalSizes[object.id] = WorkspaceCardView.baseSize(for: object)
            }

            bringSubviewToFront(objectViews[object.id]!)
        }

        positionAllObjects()
    }

    private func configure() {
        backgroundColor = .systemBackground

        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.usePageViewController(false)
        addSubview(pdfView)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(pdfViewLayoutDidChange),
            name: Notification.Name.PDFViewPageChanged,
            object: pdfView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(pdfViewLayoutDidChange),
            name: Notification.Name.PDFViewScaleChanged,
            object: pdfView
        )

        pencilDrawingRecognizer.cancelsTouchesInView = false
        pencilDrawingRecognizer.onStrokeBegan = { [weak self] location in
            self?.drawingOverlay.beginStroke(at: location)
        }
        pencilDrawingRecognizer.onStrokeMoved = { [weak self] locations in
            self?.drawingOverlay.appendStroke(locations: locations)
        }
        pencilDrawingRecognizer.onStrokeEnded = { [weak self] location in
            self?.drawingOverlay.endStroke(at: location)
        }
        pencilDrawingRecognizer.onStrokeCancelled = { [weak self] in
            self?.drawingOverlay.cancelStroke()
        }
        pdfView.addGestureRecognizer(pencilDrawingRecognizer)

        drawingOverlay.backgroundColor = .clear
        drawingOverlay.isOpaque = false
        drawingOverlay.isUserInteractionEnabled = false
        drawingOverlay.pdfView = pdfView
        drawingOverlay.penStyle = penStyle
        drawingOverlay.onStrokeStarted = { [weak self] in
            self?.saveWorkItem?.cancel()
            self?.commandWorkItem?.cancel()
            self?.commandTask?.cancel()
        }
        drawingOverlay.onStrokeFinished = { [weak self] strokePoints in
            guard let self else {
                return
            }

            schedulePDFSave()
            if let committedAnnotation = drawingOverlay.lastCommittedAnnotation {
                addedInkAnnotations.append(committedAnnotation)
            }
            pendingStrokeBatch.append(strokePoints)
            scheduleBatchInterpretation()
        }
        addSubview(drawingOverlay)

        commandInputView.onTextChanged = { [weak self] text in
            self?.scheduleScribbleCommandSubmit(text)
        }
        commandInputView.onSubmit = { [weak self] text in
            self?.submitScribbleCommand(text)
        }
        commandInputView.onDismiss = { [weak self] in
            self?.clearScribbleCommand()
        }
        addSubview(commandInputView)
        commandInputView.dismiss()
    }

    @objc private func pdfViewLayoutDidChange() {
        observePDFScrollViewIfNeeded()
        positionAllObjects()
    }

    private func observePDFScrollViewIfNeeded() {
        guard let scrollView = findScrollView(in: pdfView),
              observedScrollView !== scrollView else {
            return
        }

        scrollViewContentOffsetObservation?.invalidate()
        scrollViewBoundsObservation?.invalidate()
        observedScrollView = scrollView

        scrollViewContentOffsetObservation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
            self?.positionAllObjects()
        }
        scrollViewBoundsObservation = scrollView.observe(\.bounds, options: [.new]) { [weak self] _, _ in
            self?.positionAllObjects()
        }
    }

    private func findScrollView(in view: UIView) -> UIScrollView? {
        if let scrollView = view as? UIScrollView {
            return scrollView
        }

        for subview in view.subviews {
            if let scrollView = findScrollView(in: subview) {
                return scrollView
            }
        }

        return nil
    }

    private func positionAllObjects() {
        for (id, object) in renderedObjects {
            position(view: objectViews[id], for: object)
        }
        bringSubviewToFront(commandInputView)
    }

    private func position(view: UIView?, for object: WorkspaceObject) {
        guard let view,
              let document = pdfView.document,
              let page = document.page(at: object.anchor.pageIndex) else {
            return
        }

        let pageCardRect = objectPageRects[object.id] ?? makePageCardRect(for: object, on: page)
        objectPageRects[object.id] = pageCardRect

        let viewCardRect = pdfView.convert(pageCardRect, from: page).standardized
        let logicalSize = objectLogicalSizes[object.id] ?? WorkspaceCardView.baseSize
        let scale = max(abs(viewCardRect.width) / max(logicalSize.width, 1), 0.01)
        if let card = view as? WorkspaceCardView {
            card.applyPrintedScale(scale)
        }

        view.transform = .identity
        view.bounds = CGRect(origin: .zero, size: logicalSize)
        view.center = CGPoint(x: viewCardRect.midX, y: viewCardRect.midY)
        view.transform = CGAffineTransform(scaleX: scale, y: scale)
    }

    private func makePageCardRect(for object: WorkspaceObject, on page: PDFPage) -> CGRect {
        let anchorRect = object.anchor.pageBounds.cgRect
        let pageBounds = page.bounds(for: pdfView.displayBox)
        let scale = currentPDFScale(on: page)
        let logicalSize = objectLogicalSizes[object.id] ?? WorkspaceCardView.baseSize
        let cardSize = CGSize(width: logicalSize.width / scale, height: logicalSize.height / scale)
        let inset = 16 / scale

        var x = anchorRect.maxX + inset
        if x + cardSize.width > pageBounds.maxX - inset {
            x = anchorRect.minX - cardSize.width - inset
        }

        let minimumX = pageBounds.minX + inset
        let maximumX = pageBounds.maxX - cardSize.width - inset
        if minimumX <= maximumX {
            x = min(max(x, minimumX), maximumX)
        }

        var y = anchorRect.minY
        let minimumY = pageBounds.minY + inset
        let maximumY = pageBounds.maxY - cardSize.height - inset
        if minimumY <= maximumY {
            y = min(max(y, minimumY), maximumY)
        }

        return CGRect(origin: CGPoint(x: x, y: y), size: cardSize)
    }

    private func moveObject(id: UUID, byViewportDelta delta: CGPoint) {
        guard delta != .zero,
              let object = renderedObjects[id],
              let document = pdfView.document,
              let page = document.page(at: object.anchor.pageIndex) else {
            return
        }

        let currentRect = objectPageRects[id] ?? makePageCardRect(for: object, on: page)
        let pageDelta = pageDelta(forViewportDelta: delta, on: page)
        objectPageRects[id] = clampedPageRect(
            currentRect.offsetBy(dx: pageDelta.x, dy: pageDelta.y),
            on: page
        )
        position(view: objectViews[id], for: object)
    }

    private func resizeObject(id: UUID, byViewportDelta delta: CGPoint) {
        guard delta != .zero,
              let object = renderedObjects[id],
              let document = pdfView.document,
              let page = document.page(at: object.anchor.pageIndex) else {
            return
        }

        let currentPageRect = objectPageRects[id] ?? makePageCardRect(for: object, on: page)
        let currentViewRect = pdfView.convert(currentPageRect, from: page).standardized
        let logicalSize = objectLogicalSizes[id] ?? WorkspaceCardView.baseSize
        let scale = max(abs(currentViewRect.width) / max(logicalSize.width, 1), 0.01)
        let minimumLogicalSize = CGSize(width: 220, height: 140)
        let maximumLogicalSize = CGSize(width: 760, height: 620)
        let nextLogicalSize = CGSize(
            width: min(max(logicalSize.width + delta.x / scale, minimumLogicalSize.width), maximumLogicalSize.width),
            height: min(max(logicalSize.height + delta.y / scale, minimumLogicalSize.height), maximumLogicalSize.height)
        )

        let nextViewSize = CGSize(width: nextLogicalSize.width * scale, height: nextLogicalSize.height * scale)
        let nextViewRect = CGRect(origin: currentViewRect.origin, size: nextViewSize)
        objectLogicalSizes[id] = nextLogicalSize
        objectPageRects[id] = clampedPageRect(pdfView.convert(nextViewRect, to: page).standardized, on: page)
        position(view: objectViews[id], for: object)
    }

    private func pageDelta(forViewportDelta delta: CGPoint, on page: PDFPage) -> CGPoint {
        let start = pdfView.convert(CGPoint.zero, to: page)
        let end = pdfView.convert(CGPoint(x: delta.x, y: delta.y), to: page)
        return CGPoint(x: end.x - start.x, y: end.y - start.y)
    }

    private func clampedPageRect(_ rect: CGRect, on page: PDFPage) -> CGRect {
        let pageBounds = page.bounds(for: pdfView.displayBox)
        var nextRect = rect.standardized

        if nextRect.width <= pageBounds.width {
            nextRect.origin.x = min(max(nextRect.minX, pageBounds.minX), pageBounds.maxX - nextRect.width)
        }
        if nextRect.height <= pageBounds.height {
            nextRect.origin.y = min(max(nextRect.minY, pageBounds.minY), pageBounds.maxY - nextRect.height)
        }

        return nextRect
    }

    private func currentPDFScale(on page: PDFPage) -> CGFloat {
        let pageBounds = page.bounds(for: pdfView.displayBox)
        let renderedPageRect = pdfView.convert(pageBounds, from: page)
        let measuredScale = abs(renderedPageRect.width) / max(abs(pageBounds.width), 1)

        guard measuredScale.isFinite, measuredScale > 0 else {
            return 1
        }

        return measuredScale
    }

    private func schedulePDFSave() {
        saveWorkItem?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            guard let self,
                  let loadedURL,
                  let document = pdfView.document else {
                return
            }

            document.write(to: loadedURL)
        }

        saveWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: workItem)
    }

    private func clearPendingStrokeInterpretation() {
        commandWorkItem?.cancel()
        commandTask?.cancel()
        scribbleSubmitWorkItem?.cancel()
        pendingStrokeBatch.removeAll()
        recentTargetCommands.removeAll()
        pendingScribbleTarget = nil
        commandInputView.dismiss()
    }

    private func inkAnnotations() -> [(page: PDFPage, annotation: PDFAnnotation)] {
        guard let document = pdfView.document else {
            return []
        }

        var annotations: [(page: PDFPage, annotation: PDFAnnotation)] = []
        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else {
                continue
            }

            annotations.append(contentsOf: page.annotations
                .filter(isInkAnnotation)
                .map { (page: page, annotation: $0) })
        }

        return annotations
    }

    private func isInkAnnotation(_ annotation: PDFAnnotation) -> Bool {
        annotation.type == PDFAnnotationSubtype.ink.rawValue || annotation.type == "Ink"
    }

    private func scheduleBatchInterpretation() {
        commandWorkItem?.cancel()
        commandTask?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else {
                return
            }

            let strokes = pendingStrokeBatch
            pendingStrokeBatch.removeAll()
            let canvasBounds = bounds
            let interpreter = interpreter
            let targetCommands = interpreter.interpretBatchCommands(strokes: strokes, canvasBounds: canvasBounds)
            cacheTargetCommands(targetCommands)
            pruneRecentTargetCommands()
            if let targetCommand = targetCommands.last {
                showScribbleCommandInput(for: targetCommand)
            }
            let additionalTargets = recentTargetCommands.map(\.command)

            commandTask = Task.detached { [weak self] in
                let commands = await interpreter.interpretIntentCommands(
                    strokes: strokes,
                    canvasBounds: canvasBounds,
                    additionalTargets: additionalTargets
                )

                await MainActor.run { [weak self] in
                    guard let self,
                          !Task.isCancelled else {
                        return
                    }

                    guard !commands.isEmpty else {
                        if targetCommands.isEmpty {
                            print("[MagicPDF] stroke batch ignored strokes=\(strokes.count) cachedTargets=\(recentTargetCommands.count)")
                        } else {
                            print("[MagicPDF] stroke batch cached targets=\(targetCommands.count) strokes=\(strokes.count) totalCachedTargets=\(recentTargetCommands.count)")
                        }
                        onNonCommandDrawing?()
                        return
                    }

                    print("[MagicPDF] stroke batch commands=\(commands.count) strokes=\(strokes.count)")
                    for command in commands {
                        print("[MagicPDF] stroke batch command=\(command.gestureType.rawValue) handwrittenCommand=\(command.commandText) bounds=\(command.viewBounds)")
                        onCommand?(command, pdfView)
                    }
                    removeUsedRecentTargets(for: commands)
                    clearScribbleCommand()
                }
            }
        }

        commandWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: workItem)
    }

    private func showScribbleCommandInput(for target: PencilCommand) {
        pendingScribbleTarget = target
        scribbleSubmitWorkItem?.cancel()
        commandInputView.present()
        positionCommandInput(near: target.viewBounds)
        bringSubviewToFront(commandInputView)
    }

    private func keepCommandInputVisible() {
        guard let target = pendingScribbleTarget,
              !commandInputView.isHidden else {
            return
        }

        positionCommandInput(near: target.viewBounds)
    }

    private func positionCommandInput(near targetBounds: CGRect) {
        let inputSize = CGSize(width: 300, height: 96)
        let margin: CGFloat = 12
        var origin = CGPoint(
            x: targetBounds.maxX + margin,
            y: targetBounds.minY - inputSize.height - 8
        )

        if origin.x + inputSize.width > bounds.maxX - margin {
            origin.x = targetBounds.minX - inputSize.width - margin
        }
        if origin.x < bounds.minX + margin {
            origin.x = min(max(targetBounds.midX - inputSize.width / 2, bounds.minX + margin), bounds.maxX - inputSize.width - margin)
        }
        if origin.y < bounds.minY + margin {
            origin.y = targetBounds.maxY + margin
        }
        if origin.y + inputSize.height > bounds.maxY - margin {
            origin.y = max(bounds.minY + margin, bounds.maxY - inputSize.height - margin)
        }

        commandInputView.frame = CGRect(origin: origin, size: inputSize)
    }

    private func scheduleScribbleCommandSubmit(_ text: String) {
        scribbleSubmitWorkItem?.cancel()

        guard interpreter.normalizedCommandText(from: text) != nil else {
            return
        }

        let workItem = DispatchWorkItem { [weak self] in
            self?.submitScribbleCommand(text)
        }
        scribbleSubmitWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: workItem)
    }

    private func submitScribbleCommand(_ text: String) {
        scribbleSubmitWorkItem?.cancel()

        guard let target = pendingScribbleTarget,
              let commandText = interpreter.normalizedCommandText(from: text) else {
            return
        }

        let command = PencilCommand(
            gestureType: target.gestureType,
            commandText: commandText,
            viewBounds: target.viewBounds
        )
        print("[MagicPDF] scribble command=\(command.commandText) raw=\(text) bounds=\(command.viewBounds)")
        onCommand?(command, pdfView)
        removeUsedRecentTargets(for: [command])
        clearScribbleCommand()
    }

    private func clearScribbleCommand() {
        scribbleSubmitWorkItem?.cancel()
        pendingScribbleTarget = nil
        commandInputView.dismiss()
    }

    private func cacheTargetCommands(_ commands: [PencilCommand]) {
        let targets = commands.filter { command in
            command.gestureType == .underline || command.gestureType == .circle
        }

        guard !targets.isEmpty else {
            return
        }

        let now = Date()
        for target in targets {
            let alreadyCached = recentTargetCommands.contains { cached in
                cached.command.gestureType == target.gestureType &&
                    rectsAreNear(cached.command.viewBounds, target.viewBounds, tolerance: 22)
            }

            if !alreadyCached {
                recentTargetCommands.append(CachedTargetCommand(command: target, createdAt: now))
            }
        }
    }

    private func pruneRecentTargetCommands() {
        let cutoff = Date().addingTimeInterval(-8)
        recentTargetCommands.removeAll { $0.createdAt < cutoff }
    }

    private func removeUsedRecentTargets(for commands: [PencilCommand]) {
        recentTargetCommands.removeAll { cached in
            commands.contains { command in
                command.gestureType == cached.command.gestureType &&
                    rectsAreNear(command.viewBounds, cached.command.viewBounds, tolerance: 30)
            }
        }
    }

    private func rectsAreNear(_ first: CGRect, _ second: CGRect, tolerance: CGFloat) -> Bool {
        if first.insetBy(dx: -tolerance, dy: -tolerance).intersects(second) {
            return true
        }

        return abs(first.midX - second.midX) <= tolerance &&
            abs(first.midY - second.midY) <= tolerance &&
            abs(first.width - second.width) <= tolerance * 2 &&
            abs(first.height - second.height) <= tolerance * 2
    }
}

private struct CachedTargetCommand {
    var command: PencilCommand
    var createdAt: Date
}

private final class ScribbleCommandInputView: UIView, UITextFieldDelegate {
    var onTextChanged: ((String) -> Void)?
    var onSubmit: ((String) -> Void)?
    var onDismiss: (() -> Void)?

    private let textField = UITextField()

    override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    func present() {
        textField.text = nil
        isHidden = false
        alpha = 1
    }

    func dismiss() {
        textField.resignFirstResponder()
        textField.text = nil
        isHidden = true
        alpha = 0
    }

    private func configure() {
        isHidden = true
        alpha = 0
        backgroundColor = .clear

        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.borderStyle = .none
        textField.placeholder = nil
        textField.backgroundColor = .clear
        textField.font = .preferredFont(forTextStyle: .body)
        textField.adjustsFontForContentSizeCategory = true
        textField.autocorrectionType = .yes
        textField.autocapitalizationType = .none
        textField.returnKeyType = .done
        textField.clearButtonMode = .never
        textField.textColor = .clear
        textField.tintColor = .clear
        textField.inputView = UIView(frame: .zero)
        textField.inputAccessoryView = UIView(frame: .zero)
        textField.delegate = self
        textField.addTarget(self, action: #selector(textDidChange), for: .editingChanged)
        addSubview(textField)

        NSLayoutConstraint.activate([
            textField.leadingAnchor.constraint(equalTo: leadingAnchor),
            textField.trailingAnchor.constraint(equalTo: trailingAnchor),
            textField.topAnchor.constraint(equalTo: topAnchor),
            textField.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @objc private func textDidChange() {
        onTextChanged?(textField.text ?? "")
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        onSubmit?(textField.text ?? "")
        return true
    }
}

private final class PDFDrawingOverlayView: UIView {
    weak var pdfView: PDFView?
    var onStrokeStarted: (() -> Void)?
    var onStrokeFinished: (([CGPoint]) -> Void)?
    var penStyle = PenStyle.defaultValue {
        didSet {
            applyPenStyleToPreview()
        }
    }
    private(set) var lastCommittedAnnotation: (page: PDFPage, annotation: PDFAnnotation)?

    private let previewLayer = CAShapeLayer()
    private var activePage: PDFPage?
    private var pagePath = UIBezierPath()
    private var previewPath = UIBezierPath()
    private var viewportPoints: [CGPoint] = []
    private var previewClearWorkItem: DispatchWorkItem?
    private var straightenHoldWorkItem: DispatchWorkItem?
    private var isStraightenedStroke = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        configurePreviewLayer()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configurePreviewLayer()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first,
              touch.type == .pencil || isUserInteractionEnabled else {
            return
        }

        beginStroke(at: touch.location(in: self))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first,
              let event else {
            return
        }

        let locations = (event.coalescedTouches(for: touch) ?? [touch]).map { $0.location(in: self) }
        appendStroke(locations: locations)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        endStroke(at: touches.first?.location(in: self))
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        cancelStroke()
    }

    func beginStroke(at location: CGPoint) {
        guard let pdfView,
              let page = pdfView.page(for: location, nearest: true) else {
            return
        }

        previewClearWorkItem?.cancel()
        straightenHoldWorkItem?.cancel()
        onStrokeStarted?()
        activePage = page
        isStraightenedStroke = false
        viewportPoints = [location]
        rebuildStrokePaths()
        updatePreviewLayer()
    }

    func appendStroke(locations: [CGPoint]) {
        appendStroke(locations: locations, preservingStraightenedStroke: false)
    }

    private func appendStroke(locations: [CGPoint], preservingStraightenedStroke: Bool) {
        guard activePage != nil else {
            return
        }

        for location in locations {
            appendPointIfNeeded(location)
        }

        if !preservingStraightenedStroke {
            isStraightenedStroke = false
        }
        rebuildStrokePaths()
        updatePreviewLayer()
        scheduleStraightenHold()
    }

    func endStroke(at location: CGPoint?) {
        if let location {
            appendStroke(locations: [location], preservingStraightenedStroke: true)
        }

        finishStroke()
    }

    func cancelStroke() {
        straightenHoldWorkItem?.cancel()
        resetStrokeState(clearPreview: true)
    }

    private func configurePreviewLayer() {
        previewLayer.fillColor = UIColor.clear.cgColor
        previewLayer.lineCap = .round
        previewLayer.lineJoin = .round
        previewLayer.contentsScale = UIScreen.main.scale
        layer.addSublayer(previewLayer)
        applyPenStyleToPreview()
    }

    private func applyPenStyleToPreview() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.strokeColor = penStyle.color.uiColor.cgColor
        previewLayer.lineWidth = penStyle.lineWidth
        CATransaction.commit()
    }

    private func updatePreviewLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.path = previewPath.cgPath
        CATransaction.commit()
    }

    private func appendPointIfNeeded(_ point: CGPoint) {
        guard let lastPoint = viewportPoints.last else {
            viewportPoints.append(point)
            return
        }

        guard distance(from: lastPoint, to: point) > 0.5 else {
            return
        }

        viewportPoints.append(point)
    }

    private func scheduleStraightenHold() {
        straightenHoldWorkItem?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            guard let self,
                  activePage != nil,
                  isLineCandidate(viewportPoints) else {
                return
            }

            isStraightenedStroke = true
            rebuildStrokePaths()
            updatePreviewLayer()
        }

        straightenHoldWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: workItem)
    }

    private func rebuildStrokePaths() {
        guard let pdfView,
              let page = activePage else {
            pagePath = UIBezierPath()
            previewPath = UIBezierPath()
            return
        }

        let points = renderedStrokePoints()
        previewPath = smoothedPath(for: points)
        pagePath = smoothedPath(for: points.map { pdfView.convert($0, to: page) })
    }

    private func renderedStrokePoints() -> [CGPoint] {
        guard isStraightenedStroke,
              let first = viewportPoints.first,
              let last = viewportPoints.last else {
            return viewportPoints
        }

        return [first, last]
    }

    private func smoothedPath(for points: [CGPoint]) -> UIBezierPath {
        let path = UIBezierPath()
        path.lineCapStyle = .round
        path.lineJoinStyle = .round

        guard let first = points.first else {
            return path
        }

        path.move(to: first)

        guard points.count > 2 else {
            if let last = points.last, last != first {
                path.addLine(to: last)
            }
            return path
        }

        for index in 1..<(points.count - 1) {
            let midpoint = midpoint(between: points[index], and: points[index + 1])
            path.addQuadCurve(to: midpoint, controlPoint: points[index])
        }

        if let last = points.last {
            path.addLine(to: last)
        }

        return path
    }

    private func isLineCandidate(_ points: [CGPoint]) -> Bool {
        guard points.count > 3,
              let first = points.first,
              let last = points.last else {
            return false
        }

        let endpointDistance = distance(from: first, to: last)
        guard endpointDistance > 44 else {
            return false
        }

        let pathDistance = pathLength(points)
        guard pathDistance < endpointDistance * 1.35 else {
            return false
        }

        let maximumDeviation = points
            .map { perpendicularDistance(from: $0, lineStart: first, lineEnd: last) }
            .max() ?? 0

        return maximumDeviation < max(18, endpointDistance * 0.12)
    }

    private func pathLength(_ points: [CGPoint]) -> CGFloat {
        guard points.count > 1 else {
            return 0
        }

        return zip(points, points.dropFirst()).reduce(CGFloat(0)) { partial, pair in
            partial + distance(from: pair.0, to: pair.1)
        }
    }

    private func perpendicularDistance(from point: CGPoint, lineStart: CGPoint, lineEnd: CGPoint) -> CGFloat {
        let dx = lineEnd.x - lineStart.x
        let dy = lineEnd.y - lineStart.y
        let denominator = hypot(dx, dy)

        guard denominator > 0 else {
            return distance(from: point, to: lineStart)
        }

        return abs(dy * point.x - dx * point.y + lineEnd.x * lineStart.y - lineEnd.y * lineStart.x) / denominator
    }

    private func midpoint(between first: CGPoint, and second: CGPoint) -> CGPoint {
        CGPoint(x: (first.x + second.x) / 2, y: (first.y + second.y) / 2)
    }

    private func distance(from first: CGPoint, to second: CGPoint) -> CGFloat {
        hypot(first.x - second.x, first.y - second.y)
    }

    private func addFinalAnnotation() {
        guard let pdfView,
              let page = activePage else {
            return
        }

        let annotation = PDFAnnotation(
            bounds: page.bounds(for: pdfView.displayBox),
            forType: .ink,
            withProperties: nil
        )
        let border = PDFBorder()
        border.lineWidth = penStyle.lineWidth
        annotation.border = border
        annotation.color = penStyle.color.uiColor
        annotation.contents = "MagicPDFPenStroke"
        annotation.add(pagePath.copy() as! UIBezierPath)

        page.addAnnotation(annotation)
        lastCommittedAnnotation = (page: page, annotation: annotation)
    }

    private func finishStroke() {
        straightenHoldWorkItem?.cancel()

        guard viewportPoints.count > 1 else {
            resetStrokeState(clearPreview: true)
            return
        }

        rebuildStrokePaths()
        let completedStroke = renderedStrokePoints()
        lastCommittedAnnotation = nil
        addFinalAnnotation()
        resetStrokeState(clearPreview: false)
        clearPreviewAfterPDFCommit()
        onStrokeFinished?(completedStroke)
    }

    private func resetStrokeState(clearPreview: Bool) {
        straightenHoldWorkItem?.cancel()
        activePage = nil
        pagePath = UIBezierPath()
        isStraightenedStroke = false
        if clearPreview {
            previewPath = UIBezierPath()
            updatePreviewLayer()
        }
        viewportPoints = []
    }

    private func clearPreviewAfterPDFCommit() {
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else {
                return
            }

            previewPath = UIBezierPath()
            updatePreviewLayer()
        }
        previewClearWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: workItem)
    }
}

private final class PencilDrawingGestureRecognizer: UIGestureRecognizer {
    var onStrokeBegan: ((CGPoint) -> Void)?
    var onStrokeMoved: (([CGPoint]) -> Void)?
    var onStrokeEnded: ((CGPoint?) -> Void)?
    var onStrokeCancelled: (() -> Void)?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first,
              let view else {
            state = .failed
            return
        }

        state = .began
        onStrokeBegan?(touch.location(in: view))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first,
              let view else {
            return
        }

        state = .changed
        let locations = (event.coalescedTouches(for: touch) ?? [touch]).map { $0.location(in: view) }
        onStrokeMoved?(locations)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .ended
        onStrokeEnded?(touches.first?.location(in: view))
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .cancelled
        onStrokeCancelled?()
    }
}

private final class WorkspaceCardView: UIView {
    static let baseSize = CGSize(width: 320, height: 196)
    static func baseSize(for object: WorkspaceObject) -> CGSize {
        switch object.kind {
        case .image:
            return CGSize(width: 380, height: 300)
        case .diagram:
            return CGSize(width: 360, height: 280)
        case .loading:
            return CGSize(width: 260, height: 126)
        case .explanationCard, .widget:
            return baseSize
        }
    }

    private let titleLabel = UILabel()
    private let bodyScrollView = UIScrollView()
    private let bodyStack = UIStackView()
    private let bodyLabel = UILabel()
    private let loadingIndicator = UIActivityIndicatorView(style: .medium)
    private let dragHandle = UIImageView(image: UIImage(systemName: "arrow.up.and.down.and.arrow.left.and.right"))
    private let resizeHandle = UIImageView(image: UIImage(systemName: "arrow.down.right.and.arrow.up.left"))
    private var stackLeadingConstraint: NSLayoutConstraint?
    private var stackTrailingConstraint: NSLayoutConstraint?
    private var stackTopConstraint: NSLayoutConstraint?
    private var stackBottomConstraint: NSLayoutConstraint?
    var onDragDelta: ((CGPoint) -> Void)?
    var onResizeDelta: ((CGPoint) -> Void)?

    init(object: WorkspaceObject) {
        super.init(frame: .zero)
        configure()
        configureContent(for: object)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.96)
        layer.cornerRadius = 8
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.16
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 6)
        isUserInteractionEnabled = true

        titleLabel.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        titleLabel.numberOfLines = 2

        bodyLabel.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        bodyLabel.numberOfLines = 0
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false

        bodyStack.axis = .vertical
        bodyStack.spacing = 8
        bodyStack.translatesAutoresizingMaskIntoConstraints = false
        bodyStack.addArrangedSubview(bodyLabel)

        bodyScrollView.translatesAutoresizingMaskIntoConstraints = false
        bodyScrollView.showsVerticalScrollIndicator = true
        bodyScrollView.alwaysBounceVertical = true
        bodyScrollView.isDirectionalLockEnabled = true
        bodyScrollView.panGestureRecognizer.minimumNumberOfTouches = 2
        bodyScrollView.panGestureRecognizer.maximumNumberOfTouches = 2
        bodyScrollView.addSubview(bodyStack)

        configureHandle(dragHandle)
        configureHandle(resizeHandle)

        let stack = UIStackView(arrangedSubviews: [titleLabel, bodyScrollView])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        bodyScrollView.setContentHuggingPriority(.defaultLow, for: .vertical)
        bodyScrollView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        addSubview(stack)
        addSubview(dragHandle)
        addSubview(resizeHandle)

        stackLeadingConstraint = stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12)
        stackTrailingConstraint = stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12)
        stackTopConstraint = stack.topAnchor.constraint(equalTo: topAnchor, constant: 12)
        stackBottomConstraint = stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12)

        NSLayoutConstraint.activate([
            stackLeadingConstraint,
            stackTrailingConstraint,
            stackTopConstraint,
            stackBottomConstraint,
            bodyStack.leadingAnchor.constraint(equalTo: bodyScrollView.contentLayoutGuide.leadingAnchor),
            bodyStack.trailingAnchor.constraint(equalTo: bodyScrollView.contentLayoutGuide.trailingAnchor),
            bodyStack.topAnchor.constraint(equalTo: bodyScrollView.contentLayoutGuide.topAnchor),
            bodyStack.bottomAnchor.constraint(equalTo: bodyScrollView.contentLayoutGuide.bottomAnchor),
            bodyStack.widthAnchor.constraint(equalTo: bodyScrollView.frameLayoutGuide.widthAnchor),
            dragHandle.widthAnchor.constraint(equalToConstant: 24),
            dragHandle.heightAnchor.constraint(equalToConstant: 24),
            dragHandle.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            dragHandle.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            resizeHandle.widthAnchor.constraint(equalToConstant: 24),
            resizeHandle.heightAnchor.constraint(equalToConstant: 24),
            resizeHandle.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            resizeHandle.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6)
        ].compactMap { $0 })

        dragHandle.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(handleDragPan(_:))))
        resizeHandle.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(handleResizePan(_:))))
    }

    private func configureContent(for object: WorkspaceObject) {
        titleLabel.text = object.title
        bodyLabel.text = object.body
        bodyLabel.isHidden = false

        if object.kind == .loading {
            loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
            loadingIndicator.hidesWhenStopped = true
            loadingIndicator.startAnimating()
            bodyStack.insertArrangedSubview(loadingIndicator, at: 0)
            bodyStack.alignment = .leading
            dragHandle.isHidden = true
            resizeHandle.isHidden = true
            return
        }

        guard (object.kind == .diagram || object.kind == .image),
              let imageDataURL = object.metadata["imageDataURL"],
              !imageDataURL.isEmpty else {
            return
        }

        bodyLabel.text = nil
        bodyLabel.isHidden = true

        let webView = WKWebView(frame: .zero)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.isUserInteractionEnabled = false
        bodyStack.insertArrangedSubview(webView, at: 0)
        let aspectRatio = Double(object.metadata["imageAspectRatio"] ?? "")
            .map { CGFloat(max(0.4, min($0, 2.2))) } ?? 0.72

        NSLayoutConstraint.activate([
            webView.heightAnchor.constraint(equalTo: webView.widthAnchor, multiplier: aspectRatio)
        ])

        let html = """
        <!doctype html>
        <html>
        <head>
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <style>
            html, body { margin: 0; padding: 0; background: transparent; overflow: hidden; }
            img { display: block; width: 100%; height: auto; }
          </style>
        </head>
        <body><img src="\(imageDataURL)" alt="Generated image"></body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    func applyPrintedScale(_ scale: CGFloat) {
        layer.cornerRadius = 8
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 6)
        layer.rasterizationScale = UIScreen.main.scale * max(scale, 0.01)
    }

    private func configureHandle(_ handle: UIImageView) {
        handle.translatesAutoresizingMaskIntoConstraints = false
        handle.isUserInteractionEnabled = true
        handle.contentMode = .center
        handle.tintColor = .secondaryLabel
        handle.backgroundColor = UIColor.tertiarySystemBackground.withAlphaComponent(0.68)
        handle.alpha = 0.72
        handle.layer.cornerRadius = 6
        handle.layer.masksToBounds = true
    }

    @objc private func handleDragPan(_ recognizer: UIPanGestureRecognizer) {
        guard let superview else {
            return
        }

        let delta = recognizer.translation(in: superview)
        recognizer.setTranslation(.zero, in: superview)
        onDragDelta?(delta)
    }

    @objc private func handleResizePan(_ recognizer: UIPanGestureRecognizer) {
        guard let superview else {
            return
        }

        let delta = recognizer.translation(in: superview)
        recognizer.setTranslation(.zero, in: superview)
        onResizeDelta?(delta)
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        bounds = CGRect(origin: .zero, size: Self.baseSize)
        applyPrintedScale(1)
    }
}
