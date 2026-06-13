import PDFKit
import SwiftUI
import WebKit

struct PDFWorkspaceView: View {
    let pdfURL: URL
    @ObservedObject var workspace: WorkspaceDocument
    let api: MagicPDFAPI
    @State private var interactionMode: WorkspaceInteractionMode = .navigate

    var body: some View {
        ZStack(alignment: .topLeading) {
            PDFWorkspaceRepresentable(
                pdfURL: pdfURL,
                workspace: workspace,
                api: api,
                interactionMode: interactionMode
            )
            .ignoresSafeArea(edges: .bottom)

            if workspace.isProcessingCommand {
                ProgressView("Reading mark")
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .padding()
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
                .padding()
                .frame(maxWidth: 380, alignment: .leading)
            }

            VStack {
                Spacer()
                HStack(spacing: 8) {
                    modeButton(.navigate, systemImage: "hand.draw")
                    modeButton(.draw, systemImage: "pencil.tip")
                    modeButton(.image, systemImage: "photo.badge.plus")
                }
                .padding(8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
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

struct PDFWorkspaceRepresentable: UIViewRepresentable {
    let pdfURL: URL
    @ObservedObject var workspace: WorkspaceDocument
    let api: MagicPDFAPI
    let interactionMode: WorkspaceInteractionMode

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
        return view
    }

    func updateUIView(_ uiView: PDFWorkspaceContainerView, context: Context) {
        uiView.loadPDF(url: pdfURL)
        uiView.setInteractionMode(interactionMode)
        uiView.render(objects: workspace.objects)
    }

    @MainActor
    private func handle(command: PencilCommand, pdfView: PDFView) async {
        let extractor = PDFTextExtractor()
        guard let context = extractor.selectionContext(pdfView: pdfView, command: command) else {
            print("[MagicPDF] command \(command.gestureType.rawValue) could not be mapped to a PDF page")
            workspace.lastError = "Could not map the pencil mark to the PDF."
            return
        }

        print("[MagicPDF] command \(command.gestureType.rawValue) selectedTextLength=\(context.selectedText.count)")

        let trimmedSelectedText = context.selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSelectedText.isEmpty || command.commandText == "image" else {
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

        let requestSelectedText = trimmedSelectedText.isEmpty && command.commandText == "image"
            ? "Marked PDF section"
            : context.selectedText

        let request = AICommandRequest(
            gestureType: command.gestureType.rawValue,
            commandText: command.commandText,
            pageIndex: context.pageIndex,
            selectedText: requestSelectedText,
            pageText: context.pageText
        )

        do {
            let anchor = PDFAnchor(
                pageIndex: context.pageIndex,
                pageBounds: CodableCGRect(context.pageBounds),
                selectedText: requestSelectedText
            )

            if command.commandText == "image" {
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
}

enum WorkspaceInteractionMode {
    case navigate
    case draw
    case image

    var accessibilityLabel: String {
        switch self {
        case .navigate:
            return "Navigate PDF"
        case .draw:
            return "Draw on PDF"
        case .image:
            return "Create image from circled PDF section"
        }
    }
}

final class PDFWorkspaceContainerView: UIView {
    let pdfView = PDFView()
    private let drawingOverlay = PDFDrawingOverlayView()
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
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        scrollViewContentOffsetObservation?.invalidate()
        scrollViewBoundsObservation?.invalidate()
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
        pendingStrokeBatch.removeAll()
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
        case .draw, .image:
            drawingOverlay.isUserInteractionEnabled = true
            pencilDrawingRecognizer.isEnabled = false
        }
    }

    func render(objects: [WorkspaceObject]) {
        let existingIDs = Set(objectViews.keys)
        let incomingIDs = Set(objects.map(\.id))
        renderedObjects = Dictionary(uniqueKeysWithValues: objects.map { ($0.id, $0) })

        for id in existingIDs.subtracting(incomingIDs) {
            objectViews[id]?.removeFromSuperview()
            objectViews[id] = nil
            objectPageRects[id] = nil
            objectLogicalSizes[id] = nil
        }

        for object in objects {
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
            pendingStrokeBatch.append(strokePoints)
            scheduleBatchInterpretation()
        }
        addSubview(drawingOverlay)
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

            commandTask = Task.detached { [weak self] in
                let commands = await interpreter.interpretIntentCommands(strokes: strokes, canvasBounds: canvasBounds)

                await MainActor.run { [weak self] in
                    guard let self,
                          !Task.isCancelled else {
                        return
                    }

                    guard !commands.isEmpty else {
                        print("[MagicPDF] stroke batch ignored strokes=\(strokes.count)")
                        onNonCommandDrawing?()
                        return
                    }

                    print("[MagicPDF] stroke batch commands=\(commands.count) strokes=\(strokes.count)")
                    for command in commands {
                        let routedCommand = command.routed(for: interactionMode)
                        print("[MagicPDF] stroke batch command=\(routedCommand.gestureType.rawValue) handwrittenCommand=\(routedCommand.commandText) bounds=\(routedCommand.viewBounds)")
                        onCommand?(routedCommand, pdfView)
                    }
                }
            }
        }

        commandWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: workItem)
    }
}

private final class PDFDrawingOverlayView: UIView {
    weak var pdfView: PDFView?
    var onStrokeStarted: (() -> Void)?
    var onStrokeFinished: (([CGPoint]) -> Void)?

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
        previewLayer.strokeColor = UIColor.systemBlue.cgColor
        previewLayer.lineWidth = 3
        previewLayer.lineCap = .round
        previewLayer.lineJoin = .round
        previewLayer.contentsScale = UIScreen.main.scale
        layer.addSublayer(previewLayer)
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
        border.lineWidth = 3
        annotation.border = border
        annotation.color = .systemBlue
        annotation.add(pagePath.copy() as! UIBezierPath)

        page.addAnnotation(annotation)
    }

    private func finishStroke() {
        straightenHoldWorkItem?.cancel()

        guard viewportPoints.count > 1 else {
            resetStrokeState(clearPreview: true)
            return
        }

        rebuildStrokePaths()
        let completedStroke = renderedStrokePoints()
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
        case .explanationCard, .widget:
            return baseSize
        }
    }

    private let titleLabel = UILabel()
    private let bodyScrollView = UIScrollView()
    private let bodyStack = UIStackView()
    private let bodyLabel = UILabel()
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

private extension PencilCommand {
    func routed(for mode: WorkspaceInteractionMode) -> PencilCommand {
        guard mode == .image, gestureType == .circle else {
            return self
        }

        return PencilCommand(
            gestureType: gestureType,
            commandText: "image",
            viewBounds: viewBounds
        )
    }
}
