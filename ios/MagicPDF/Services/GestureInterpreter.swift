import CoreGraphics
import PencilKit
import UIKit
import Vision

struct GestureInterpreter {
    private let maximumCommandDistance: CGFloat = 220

    func normalizedCommandText(from text: String) -> String? {
        normalizeCommand(text)
    }

    func interpret(drawing: PKDrawing, canvasBounds: CGRect) -> PencilCommand? {
        guard let stroke = drawing.strokes.last else {
            return nil
        }

        let points = stroke.path.map { $0.location }
        return interpret(points: points, canvasBounds: canvasBounds)
    }

    func interpret(points: [CGPoint], canvasBounds: CGRect) -> PencilCommand? {
        guard points.count > 1 else {
            return nil
        }

        let strokeBounds = bounds(for: points).insetBy(dx: -8, dy: -8)
        guard strokeBounds.width > 12 || strokeBounds.height > 12 else {
            return nil
        }

        if isUnderline(points: points, bounds: strokeBounds) {
            return PencilCommand(
                gestureType: .underline,
                commandText: "explain",
                viewBounds: strokeBounds.intersection(canvasBounds)
            )
        }

        if isCircle(points: points, bounds: strokeBounds) {
            return PencilCommand(
                gestureType: .circle,
                commandText: "diagram",
                viewBounds: strokeBounds.intersection(canvasBounds)
            )
        }

        return nil
    }

    func interpretBatch(strokes: [[CGPoint]], canvasBounds: CGRect) -> PencilCommand? {
        interpretBatchCommands(strokes: strokes, canvasBounds: canvasBounds).first
    }

    func interpretBatchCommands(strokes: [[CGPoint]], canvasBounds: CGRect) -> [PencilCommand] {
        let targetCommands = strokes.compactMap { stroke -> PencilCommand? in
            interpret(points: stroke, canvasBounds: canvasBounds)
        }
        return targetCommands
    }

    func interpretIntentCommands(
        strokes: [[CGPoint]],
        canvasBounds: CGRect,
        additionalTargets: [PencilCommand] = []
    ) async -> [PencilCommand] {
        let classified = classifyBatch(strokes: strokes, canvasBounds: canvasBounds)
        let targets = uniqueTargets(
            classified.targets + additionalTargets.map {
                TargetCandidate(gestureType: $0.gestureType, bounds: $0.viewBounds.intersection(canvasBounds))
            }
        )

        guard !targets.isEmpty,
              !classified.handwritingGroups.isEmpty else {
            return []
        }

        var commandCandidates: [HandwrittenCommandCandidate] = []
        for group in classified.handwritingGroups {
            if let command = await recognizeCommand(in: group) {
                commandCandidates.append(command)
            }
        }

        guard !commandCandidates.isEmpty else {
            return []
        }

        return match(commandCandidates: commandCandidates, to: targets, canvasBounds: canvasBounds)
    }

    private func classifyBatch(strokes: [[CGPoint]], canvasBounds: CGRect) -> BatchClassification {
        var targets: [TargetCandidate] = []
        var handwritingStrokes: [[CGPoint]] = []
        var underlineLikeStrokes: [(stroke: [CGPoint], bounds: CGRect)] = []

        for stroke in strokes where stroke.count > 1 {
            let strokeBounds = bounds(for: stroke).insetBy(dx: -8, dy: -8)
            guard strokeBounds.width > 12 || strokeBounds.height > 12 else {
                continue
            }

            if isUnderline(points: stroke, bounds: strokeBounds) {
                underlineLikeStrokes.append((stroke: stroke, bounds: strokeBounds.intersection(canvasBounds)))
                targets.append(
                    TargetCandidate(
                        gestureType: .underline,
                        bounds: strokeBounds.intersection(canvasBounds)
                    )
                )
            } else if isCircle(points: stroke, bounds: strokeBounds) {
                targets.append(
                    TargetCandidate(
                        gestureType: .circle,
                        bounds: strokeBounds.intersection(canvasBounds)
                    )
                )
            } else {
                handwritingStrokes.append(stroke)
            }
        }

        handwritingStrokes.append(contentsOf: underlineLikeStrokes.map(\.stroke))
        let handwritingGroups = groupHandwritingStrokes(handwritingStrokes)
        targets = targets.filter { target in
            guard target.gestureType == .underline else {
                return true
            }

            return !isEmbeddedInHandwriting(target.bounds, handwritingGroups: handwritingGroups)
        }

        return BatchClassification(
            targets: targets,
            handwritingGroups: handwritingGroups
        )
    }

    private func isEmbeddedInHandwriting(_ targetBounds: CGRect, handwritingGroups: [HandwritingGroup]) -> Bool {
        handwritingGroups.contains { group in
            guard group.strokes.count > 2,
                  group.bounds.intersects(targetBounds),
                  group.bounds.height > targetBounds.height * 1.8 else {
                return false
            }

            let targetCenterY = targetBounds.midY
            let groupVerticalPadding = max(16, group.bounds.height * 0.2)
            return targetCenterY > group.bounds.minY + groupVerticalPadding &&
                targetCenterY < group.bounds.maxY - groupVerticalPadding
        }
    }

    private func uniqueTargets(_ targets: [TargetCandidate]) -> [TargetCandidate] {
        var result: [TargetCandidate] = []

        for target in targets where !target.bounds.isNull && !target.bounds.isEmpty {
            let alreadyIncluded = result.contains { existing in
                existing.gestureType == target.gestureType &&
                    distanceBetweenRects(existing.bounds, target.bounds) < 18 &&
                    abs(existing.bounds.width - target.bounds.width) < 22 &&
                    abs(existing.bounds.height - target.bounds.height) < 22
            }

            if !alreadyIncluded {
                result.append(target)
            }
        }

        return result
    }

    private func groupHandwritingStrokes(_ strokes: [[CGPoint]]) -> [HandwritingGroup] {
        var groups: [HandwritingGroup] = []

        for stroke in strokes {
            let strokeBounds = bounds(for: stroke)
            guard strokeBounds.width > 2 || strokeBounds.height > 2 else {
                continue
            }

            var mergedIndex: Int?
            for index in groups.indices {
                if shouldMergeHandwritingBounds(groups[index].bounds, strokeBounds) {
                    mergedIndex = index
                    break
                }
            }

            if let mergedIndex {
                groups[mergedIndex].strokes.append(stroke)
                groups[mergedIndex].bounds = groups[mergedIndex].bounds.union(strokeBounds)
            } else {
                groups.append(HandwritingGroup(strokes: [stroke], bounds: strokeBounds))
            }
        }

        var didMerge = true
        while didMerge {
            didMerge = false
            outer: for firstIndex in groups.indices {
                for secondIndex in groups.indices where secondIndex > firstIndex {
                    if shouldMergeHandwritingBounds(groups[firstIndex].bounds, groups[secondIndex].bounds) {
                        groups[firstIndex].strokes.append(contentsOf: groups[secondIndex].strokes)
                        groups[firstIndex].bounds = groups[firstIndex].bounds.union(groups[secondIndex].bounds)
                        groups.remove(at: secondIndex)
                        didMerge = true
                        break outer
                    }
                }
            }
        }

        return groups
    }

    private func shouldMergeHandwritingBounds(_ first: CGRect, _ second: CGRect) -> Bool {
        if first.insetBy(dx: -52, dy: -34).intersects(second) {
            return true
        }

        let horizontalGap = max(0, max(first.minX, second.minX) - min(first.maxX, second.maxX))
        let verticalOverlap = max(0, min(first.maxY, second.maxY) - max(first.minY, second.minY))
        let minimumHeight = max(min(first.height, second.height), 1)
        let centerYDistance = abs(first.midY - second.midY)
        let maximumHeight = max(first.height, second.height)

        let sameWritingLine = verticalOverlap / minimumHeight > 0.25 ||
            centerYDistance < max(36, maximumHeight * 0.8)
        let allowedGap = max(120, maximumHeight * 4.5)

        return sameWritingLine && horizontalGap < allowedGap
    }

    private func recognizeCommand(in group: HandwritingGroup) async -> HandwrittenCommandCandidate? {
        let commandGroups = commandCandidateGroups(from: group)

        var recognizedCandidates: [(group: HandwritingGroup, text: String, confidence: Float)] = []
        for commandGroup in commandGroups {
            let groupCandidates = handwritingRenderVariants(for: commandGroup)
                .flatMap { recognizeTextCandidates(in: $0) }

            recognizedCandidates.append(contentsOf: groupCandidates.map {
                (group: commandGroup, text: $0.text, confidence: $0.confidence)
            })
        }

        let candidates = recognizedCandidates
            .sorted { first, second in
                if first.confidence == second.confidence {
                    return first.text.count > second.text.count
                }
                return first.confidence > second.confidence
            }

        for candidate in candidates {
            if let normalized = normalizeCommand(candidate.text),
               candidate.confidence >= minimumConfidence(for: normalized, rawText: candidate.text) {
                print("[MagicPDF] handwriting command recognized command=\(normalized) raw=\(candidate.text) confidence=\(candidate.confidence) bounds=\(candidate.group.bounds)")
                return HandwrittenCommandCandidate(
                    commandText: normalized,
                    rawText: candidate.text,
                    bounds: candidate.group.bounds,
                    confidence: candidate.confidence
                )
            }
        }

        if let fallback = bestVocabularyCommand(from: candidates.map { (text: $0.text, confidence: $0.confidence) }) {
            let matchedGroup = candidates.first { $0.text == fallback.rawText }?.group ?? commandGroups[0]
            print("[MagicPDF] handwriting command recognized command=\(fallback.command) raw=\(fallback.rawText) confidence=\(fallback.confidence) bounds=\(matchedGroup.bounds)")
            return HandwrittenCommandCandidate(
                commandText: fallback.command,
                rawText: fallback.rawText,
                bounds: matchedGroup.bounds,
                confidence: fallback.confidence
            )
        }

        for commandGroup in commandGroups where isQuestionMarkCandidate(commandGroup) {
            print("[MagicPDF] handwriting command recognized command=explain raw=? confidence=0.86 bounds=\(commandGroup.bounds)")
            return HandwrittenCommandCandidate(commandText: "explain", rawText: "?", bounds: commandGroup.bounds, confidence: 0.86)
        }

        if !candidates.isEmpty {
            let debugCandidates = candidates
                .prefix(4)
                .map { "\($0.text)(\($0.confidence))" }
                .joined(separator: ", ")
            print("[MagicPDF] handwriting command ignored candidates=\(debugCandidates)")
        }

        return nil
    }

    private func commandCandidateGroups(from group: HandwritingGroup) -> [HandwritingGroup] {
        let commandGroup = commandOnlyGroup(from: group)
        let filteredGroup = removeOversizedTargetStrokes(from: commandGroup)
        let tightGroups = tightHandwritingGroups(filteredGroup.strokes)
            .filter { isPlausibleCommandGroup($0) }
        let windowGroups = strokeWindowGroups(from: filteredGroup.strokes) +
            strokeWindowGroups(from: commandGroup.strokes)

        var groups = [filteredGroup, commandGroup] + tightGroups + windowGroups

        if let largestTextLikeGroup = tightGroups.max(by: { $0.bounds.area < $1.bounds.area }) {
            groups.insert(largestTextLikeGroup, at: 0)
        }

        return uniqueHandwritingGroups(groups)
            .filter { !$0.strokes.isEmpty && $0.bounds.width > 2 && $0.bounds.height > 2 }
    }

    private func commandOnlyGroup(from group: HandwritingGroup) -> HandwritingGroup {
        let commandStrokes = group.strokes.filter { stroke in
            let strokeBounds = bounds(for: stroke).insetBy(dx: -8, dy: -8)
            return !isUnderline(points: stroke, bounds: strokeBounds) &&
                !isCircle(points: stroke, bounds: strokeBounds)
        }

        guard !commandStrokes.isEmpty else {
            return group
        }

        return HandwritingGroup(
            strokes: commandStrokes,
            bounds: commandStrokes
                .map { bounds(for: $0) }
                .reduce(CGRect.null) { $0.union($1) }
        )
    }

    private func removeOversizedTargetStrokes(from group: HandwritingGroup) -> HandwritingGroup {
        guard group.strokes.count > 2 else {
            return group
        }

        let keptStrokes = group.strokes.filter { stroke in
            let strokeBounds = bounds(for: stroke)
            guard !strokeBounds.isNull else {
                return false
            }

            let isLargeBothWays = strokeBounds.width > max(120, group.bounds.width * 0.45) &&
                strokeBounds.height > max(70, group.bounds.height * 0.38)
            let isVeryLongCurve = pathLength(stroke) > max(220, group.bounds.perimeter * 0.45) &&
                strokeBounds.width > 80 &&
                strokeBounds.height > 55
            let isDominantSweep = strokeBounds.width > max(180, group.bounds.width * 0.62) &&
                strokeBounds.height > max(36, group.bounds.height * 0.22) &&
                pathLength(stroke) > max(220, strokeBounds.perimeter * 1.4)

            return !isLargeBothWays && !isVeryLongCurve && !isDominantSweep
        }

        guard !keptStrokes.isEmpty else {
            return group
        }

        return HandwritingGroup(
            strokes: keptStrokes,
            bounds: keptStrokes
                .map { bounds(for: $0) }
                .reduce(CGRect.null) { $0.union($1) }
        )
    }

    private func tightHandwritingGroups(_ strokes: [[CGPoint]]) -> [HandwritingGroup] {
        var groups: [HandwritingGroup] = []

        for stroke in strokes {
            let strokeBounds = bounds(for: stroke)
            guard strokeBounds.width > 2 || strokeBounds.height > 2 else {
                continue
            }

            var mergedIndex: Int?
            for index in groups.indices {
                if shouldMergeTightHandwritingBounds(groups[index].bounds, strokeBounds) {
                    mergedIndex = index
                    break
                }
            }

            if let mergedIndex {
                groups[mergedIndex].strokes.append(stroke)
                groups[mergedIndex].bounds = groups[mergedIndex].bounds.union(strokeBounds)
            } else {
                groups.append(HandwritingGroup(strokes: [stroke], bounds: strokeBounds))
            }
        }

        var didMerge = true
        while didMerge {
            didMerge = false
            outer: for firstIndex in groups.indices {
                for secondIndex in groups.indices where secondIndex > firstIndex {
                    if shouldMergeTightHandwritingBounds(groups[firstIndex].bounds, groups[secondIndex].bounds) {
                        groups[firstIndex].strokes.append(contentsOf: groups[secondIndex].strokes)
                        groups[firstIndex].bounds = groups[firstIndex].bounds.union(groups[secondIndex].bounds)
                        groups.remove(at: secondIndex)
                        didMerge = true
                        break outer
                    }
                }
            }
        }

        return groups
    }

    private func strokeWindowGroups(from strokes: [[CGPoint]]) -> [HandwritingGroup] {
        guard strokes.count > 2 else {
            return []
        }

        var groups: [HandwritingGroup] = []
        let orderedVariants = [
            strokes,
            strokes.sorted { first, second in
                let firstBounds = bounds(for: first)
                let secondBounds = bounds(for: second)
                if abs(firstBounds.minX - secondBounds.minX) < 12 {
                    return firstBounds.minY < secondBounds.minY
                }
                return firstBounds.minX < secondBounds.minX
            }
        ]

        for orderedStrokes in orderedVariants {
            let maxWindowSize = min(orderedStrokes.count, 9)
            guard maxWindowSize >= 2 else {
                continue
            }

            for windowSize in 2...maxWindowSize {
                guard orderedStrokes.count >= windowSize else {
                    continue
                }

                for startIndex in 0...(orderedStrokes.count - windowSize) {
                    let window = Array(orderedStrokes[startIndex..<(startIndex + windowSize)])
                    let group = handwritingGroup(from: window)
                    guard isPlausibleCommandGroup(group),
                          isTextLikeCommandGroup(group) else {
                        continue
                    }
                    groups.append(group)
                }
            }
        }

        return Array(
            uniqueHandwritingGroups(groups)
                .sorted { first, second in
                    if first.strokes.count == second.strokes.count {
                        return first.bounds.area > second.bounds.area
                    }
                    return first.strokes.count > second.strokes.count
                }
                .prefix(24)
        )
    }

    private func handwritingGroup(from strokes: [[CGPoint]]) -> HandwritingGroup {
        HandwritingGroup(
            strokes: strokes,
            bounds: strokes
                .map { bounds(for: $0) }
                .reduce(CGRect.null) { $0.union($1) }
        )
    }

    private func isTextLikeCommandGroup(_ group: HandwritingGroup) -> Bool {
        let aspectRatio = group.bounds.width / max(group.bounds.height, 1)
        guard group.bounds.width >= 12,
              group.bounds.height >= 10,
              aspectRatio >= 0.18,
              aspectRatio <= 9 else {
            return false
        }

        let totalStrokeArea = group.strokes
            .map { bounds(for: $0).area }
            .reduce(CGFloat(0), +)
        let fillRatio = totalStrokeArea / max(group.bounds.area, 1)

        return fillRatio < 1.35
    }

    private func shouldMergeTightHandwritingBounds(_ first: CGRect, _ second: CGRect) -> Bool {
        if first.insetBy(dx: -32, dy: -28).intersects(second) {
            return true
        }

        let horizontalGap = max(0, max(first.minX, second.minX) - min(first.maxX, second.maxX))
        let verticalOverlap = max(0, min(first.maxY, second.maxY) - max(first.minY, second.minY))
        let minimumHeight = max(min(first.height, second.height), 1)
        let centerYDistance = abs(first.midY - second.midY)
        let maximumHeight = max(first.height, second.height)

        return horizontalGap < max(56, maximumHeight * 2.2) &&
            (verticalOverlap / minimumHeight > 0.18 || centerYDistance < max(30, maximumHeight * 0.95))
    }

    private func isPlausibleCommandGroup(_ group: HandwritingGroup) -> Bool {
        guard group.strokes.count >= 1,
              group.bounds.width <= 420,
              group.bounds.height <= 260 else {
            return false
        }

        return group.bounds.width > 8 || group.bounds.height > 8
    }

    private func uniqueHandwritingGroups(_ groups: [HandwritingGroup]) -> [HandwritingGroup] {
        var result: [HandwritingGroup] = []
        var seenKeys = Set<String>()

        for group in groups {
            let key = [
                Int(group.bounds.minX.rounded()),
                Int(group.bounds.minY.rounded()),
                Int(group.bounds.width.rounded()),
                Int(group.bounds.height.rounded()),
                group.strokes.count
            ]
                .map(String.init)
                .joined(separator: ":")

            guard !seenKeys.contains(key) else {
                continue
            }

            seenKeys.insert(key)
            result.append(group)
        }

        return result
    }

    private func handwritingRenderVariants(for group: HandwritingGroup) -> [UIImage] {
        [
            renderHandwriting(group, scale: 4, lineWidth: 5, targetHeight: nil),
            renderHandwriting(group, scale: 5, lineWidth: 7, targetHeight: nil),
            renderHandwriting(group, scale: 5, lineWidth: 9, targetHeight: nil),
            renderHandwriting(group, scale: 1, lineWidth: 8, targetHeight: 180),
            renderHandwriting(group, scale: 1, lineWidth: 11, targetHeight: 220),
            renderHandwriting(group, scale: 1, lineWidth: 14, targetHeight: 260)
        ].compactMap { $0 }
    }

    private func recognizeTextCandidates(in image: UIImage) -> [(text: String, confidence: Float)] {
        guard let cgImage = image.cgImage else {
            return []
        }

        let observations = [
            performTextRecognition(cgImage: cgImage, level: .accurate, minimumTextHeight: 0.01),
            performTextRecognition(cgImage: cgImage, level: .fast, minimumTextHeight: 0.01),
            performTextRecognition(cgImage: cgImage, level: .accurate, minimumTextHeight: 0)
        ].flatMap { $0 }
        var candidates: [(text: String, confidence: Float)] = []

        for observation in observations {
            candidates.append(contentsOf: observation.topCandidates(3).map {
                (text: $0.string, confidence: $0.confidence)
            })
        }

        let joinedText = observations
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: " ")
        let joinedConfidence = observations
            .compactMap { $0.topCandidates(1).first?.confidence }
            .min() ?? 0
        if !joinedText.isEmpty {
            candidates.append((text: joinedText, confidence: joinedConfidence))
        }

        let compactJoinedText = observations
            .compactMap { $0.topCandidates(1).first?.string }
            .joined()
        if !compactJoinedText.isEmpty {
            candidates.append((text: compactJoinedText, confidence: joinedConfidence))
        }

        return uniqueCandidates(candidates)
    }

    private func performTextRecognition(
        cgImage: CGImage,
        level: VNRequestTextRecognitionLevel,
        minimumTextHeight: Float
    ) -> [VNRecognizedTextObservation] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.usesLanguageCorrection = true
        request.minimumTextHeight = minimumTextHeight
        request.recognitionLanguages = ["en-US"]
        request.customWords = commandVocabularyWords()

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

        do {
            try handler.perform([request])
        } catch {
            print("[MagicPDF] handwriting recognition failed error=\(error.localizedDescription)")
            return []
        }

        return request.results ?? []
    }

    private func uniqueCandidates(_ candidates: [(text: String, confidence: Float)]) -> [(text: String, confidence: Float)] {
        var bestByText: [String: (text: String, confidence: Float)] = [:]

        for candidate in candidates {
            let key = candidate.text
                .lowercased()
                .filter { $0.isLetter || $0.isNumber || $0 == "?" }
            guard !key.isEmpty else {
                continue
            }

            if bestByText[key]?.confidence ?? -1 < candidate.confidence {
                bestByText[key] = candidate
            }
        }

        return Array(bestByText.values)
    }

    private func renderHandwriting(
        _ group: HandwritingGroup,
        scale: CGFloat,
        lineWidth: CGFloat,
        targetHeight: CGFloat?
    ) -> UIImage? {
        let padding: CGFloat = 28
        let renderBounds = group.bounds.insetBy(dx: -padding, dy: -padding)
        guard renderBounds.width > 4,
              renderBounds.height > 4 else {
            return nil
        }

        let effectiveScale = targetHeight.map { $0 / max(renderBounds.height, 1) } ?? scale
        let size = CGSize(width: renderBounds.width * effectiveScale, height: renderBounds.height * effectiveScale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))

            let cgContext = context.cgContext
            cgContext.setStrokeColor(UIColor.black.cgColor)
            cgContext.setLineWidth(lineWidth)
            cgContext.setLineCap(.round)
            cgContext.setLineJoin(.round)
            cgContext.scaleBy(x: effectiveScale, y: effectiveScale)
            cgContext.translateBy(x: -renderBounds.minX, y: -renderBounds.minY)

            for stroke in group.strokes {
                let path = smoothedPath(for: stroke)
                cgContext.addPath(path.cgPath)
                cgContext.strokePath()
            }
        }
    }

    private func match(
        commandCandidates: [HandwrittenCommandCandidate],
        to targets: [TargetCandidate],
        canvasBounds: CGRect
    ) -> [PencilCommand] {
        var commands: [PencilCommand] = []
        var usedTargetIndices = Set<Int>()

        let sortedCommandCandidates = commandCandidates.sorted { first, second in
            if first.confidence == second.confidence {
                return first.bounds.minX < second.bounds.minX
            }
            return first.confidence > second.confidence
        }

        for commandCandidate in sortedCommandCandidates {
            var bestMatch: (index: Int, distance: CGFloat)?

            for (index, target) in targets.enumerated() where !usedTargetIndices.contains(index) {
                let distance = distanceBetweenRects(commandCandidate.bounds, target.bounds)
                guard distance <= maximumCommandDistance else {
                    continue
                }

                if bestMatch == nil || distance < bestMatch!.distance {
                    bestMatch = (index, distance)
                }
            }

            guard let bestMatch else {
                continue
            }

            let target = targets[bestMatch.index]
            usedTargetIndices.insert(bestMatch.index)
            commands.append(
                PencilCommand(
                    gestureType: target.gestureType,
                    commandText: commandCandidate.commandText,
                    viewBounds: target.bounds.intersection(canvasBounds)
                )
            )
        }

        return commands
    }

    private func normalizeCommand(_ text: String) -> String? {
        let normalized = text
            .lowercased()
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "!", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let compact = normalized
            .replacingOccurrences(of: " ", with: "")
            .filter { $0.isLetter || $0.isNumber || $0 == "?" }

        if compact.contains("?") {
            return "explain"
        }

        if let singleLetterMatch = singleLetterCommand(compact) {
            return singleLetterMatch
        }

        if let directNoisyMatch = noisyShortCommandMatch(compact) {
            return directNoisyMatch
        }

        let aliases = commandAliases()

        for alias in aliases {
            if alias.words.contains(compact) {
                return alias.command
            }
        }

        let closeMatches = aliases.compactMap { alias -> (command: String, distance: Int, wordLength: Int, similarity: CGFloat)? in
            guard let bestMatch = alias.words
                .map({ (word: $0, distance: editDistance(between: compact, and: $0)) })
                .min(by: { $0.distance < $1.distance }) else {
                return nil
            }

            let maxLength = max(compact.count, bestMatch.word.count)
            let similarity = maxLength > 0 ? 1 - (CGFloat(bestMatch.distance) / CGFloat(maxLength)) : 0
            return (alias.command, bestMatch.distance, bestMatch.word.count, similarity)
        }

        guard let bestMatch = closeMatches.max(by: { first, second in
            if first.similarity == second.similarity {
                return first.distance > second.distance
            }
            return first.similarity < second.similarity
        }) else {
            return nil
        }

        let allowedDistance: Int
        switch max(compact.count, bestMatch.wordLength) {
        case 0...3:
            allowedDistance = 1
        case 4...6:
            allowedDistance = 2
        default:
            allowedDistance = 3
        }

        let minimumSimilarity: CGFloat = compact.count <= 4 ? 0.5 : 0.56
        if bestMatch.distance <= allowedDistance && bestMatch.similarity >= minimumSimilarity {
            return bestMatch.command
        }

        return nil
    }

    private func singleLetterCommand(_ compact: String) -> String? {
        switch compact {
        case "e":
            return "explain"
        case "w":
            return "why"
        case "y":
            return "why"
        case "s":
            return "summarize"
        case "d":
            return "diagram"
        case "im":
            return "image"
        default:
            return nil
        }
    }

    private func noisyShortCommandMatch(_ compact: String) -> String? {
        switch compact {
        case "cras", "craw", "drau", "daw", "dawh", "drow", "drw":
            return "draw"
        case "gras":
            return "diagram"
        default:
            return nil
        }
    }

    private func bestVocabularyCommand(from candidates: [(text: String, confidence: Float)]) -> (command: String, rawText: String, confidence: Float)? {
        let aliases = commandAliases()
        var bestMatch: (command: String, rawText: String, confidence: Float, score: CGFloat)?

        for candidate in candidates {
            let compact = compactCommandText(candidate.text)
            guard !compact.isEmpty else {
                continue
            }

            for alias in aliases {
                for word in alias.words {
                    let distance = editDistance(between: compact, and: word)
                    let maxLength = max(compact.count, word.count)
                    guard maxLength > 0 else {
                        continue
                    }

                    let similarity = 1 - (CGFloat(distance) / CGFloat(maxLength))
                    let prefixBoost: CGFloat = word.hasPrefix(compact) || compact.hasPrefix(word) ? 0.12 : 0
                    let commandBoost: CGFloat = alias.command == "explain" ? 0.02 : 0.08
                    let score = similarity + CGFloat(candidate.confidence) * 0.18 + prefixBoost + commandBoost

                    let requiredScore: CGFloat
                    switch maxLength {
                    case 0...3:
                        requiredScore = 0.68
                    case 4...6:
                        requiredScore = 0.62
                    default:
                        requiredScore = 0.56
                    }

                    guard score >= requiredScore else {
                        continue
                    }

                    if bestMatch == nil || score > bestMatch!.score {
                        bestMatch = (
                            command: alias.command,
                            rawText: candidate.text,
                            confidence: max(candidate.confidence, Float(min(score, 0.92))),
                            score: score
                        )
                    }
                }
            }
        }

        return bestMatch.map {
            (command: $0.command, rawText: $0.rawText, confidence: $0.confidence)
        }
    }

    private func compactCommandText(_ text: String) -> String {
        text
            .lowercased()
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .filter { $0.isLetter || $0.isNumber || $0 == "?" }
    }

    private func commandVocabularyWords() -> [String] {
        Array(Set(commandAliases().flatMap(\.words) + [
            "e", "E", "w", "W", "y", "Y", "s", "S", "d", "D",
            "im", "Im", "IM",
            "?", "explain", "why", "simplify", "summarize", "summarise",
            "summary", "define", "definition", "diagram", "graph", "draw", "map",
            "mindmap", "image", "icon", "visual", "scene", "eli5"
        ]))
    }

    private func commandAliases() -> [(command: String, words: [String])] {
        [
            ("explain", [
                "explain", "expain", "expln", "explan", "explane", "explam",
                "explair", "explanin", "explainn", "what", "help"
            ]),
            ("why", [
                "why", "wh", "wly", "wny", "whv", "y", "wy", "wby"
            ]),
            ("simplify", [
                "simplify", "simplfy", "simpli", "simpify", "simplefy",
                "simple", "simpler", "simply", "simp", "eli5"
            ]),
            ("summarize", [
                "summarize", "summarise", "summary", "summery", "sumary",
                "sum", "summ", "summry", "summar", "summariz", "summrise",
                "sumarize", "sumarise", "sumerize", "sumerise", "summarizee",
                "summarisee", "summeryze", "summeryse"
            ]),
            ("define", [
                "define", "defne", "defin", "defime", "defire", "definition",
                "def", "defn", "dfine", "deine", "defi", "defie", "defile",
                "defline", "deflne", "defme", "defime", "detine", "dehne",
                "defibe", "definee", "fine", "meaning", "mean"
            ]),
            ("diagram", [
                "diagram", "diagran", "diagrm", "diagam", "diagr", "diagm",
                "digram", "digrm", "dagram", "diaram", "diaqram",
                "graph", "graf", "grph", "map",
                "mapp", "mindmap", "diag"
            ]),
            ("draw", [
                "draw", "drawimage", "drawpicture", "drow", "drw", "drau",
                "craw", "cras", "daw", "image", "img", "imge", "imgae",
                "icon", "ikon", "visual", "scene", "picture", "pic",
                "illustration", "illust", "art"
            ])
        ]
    }

    private func minimumConfidence(for command: String, rawText: String) -> Float {
        if rawText.contains("?") {
            return 0.18
        }

        switch command {
        case "explain", "why":
            return 0.18
        case "diagram", "draw", "image", "summarize", "simplify", "define":
            return 0.18
        default:
            return 0.25
        }
    }

    private func editDistance(between first: String, and second: String) -> Int {
        let firstCharacters = Array(first)
        let secondCharacters = Array(second)

        if firstCharacters.isEmpty {
            return secondCharacters.count
        }
        if secondCharacters.isEmpty {
            return firstCharacters.count
        }

        var previousRow = Array(0...secondCharacters.count)
        var currentRow = Array(repeating: 0, count: secondCharacters.count + 1)

        for firstIndex in 1...firstCharacters.count {
            currentRow[0] = firstIndex

            for secondIndex in 1...secondCharacters.count {
                let substitutionCost = firstCharacters[firstIndex - 1] == secondCharacters[secondIndex - 1] ? 0 : 1
                currentRow[secondIndex] = min(
                    previousRow[secondIndex] + 1,
                    currentRow[secondIndex - 1] + 1,
                    previousRow[secondIndex - 1] + substitutionCost
                )
            }

            previousRow = currentRow
        }

        return previousRow[secondCharacters.count]
    }

    private func isQuestionMarkCandidate(_ group: HandwritingGroup) -> Bool {
        let groupBounds = group.bounds
        guard groupBounds.height >= 12,
              groupBounds.height <= 180,
              groupBounds.width >= 3,
              groupBounds.width <= 170,
              groupBounds.height > groupBounds.width * 0.38,
              group.strokes.count <= 5 else {
            return false
        }

        let groupAspectRatio = groupBounds.width / max(groupBounds.height, 1)
        if groupBounds.width > 95 && groupAspectRatio > 1.15 {
            return false
        }

        let sortedStrokes = group.strokes.sorted {
            bounds(for: $0).height > bounds(for: $1).height
        }
        guard let mainStroke = sortedStrokes.first else {
            return false
        }

        let mainBounds = bounds(for: mainStroke)
        let endpointDistance = distanceBetweenFirstAndLastPoint(mainStroke)
        let mainPathLength = pathLength(mainStroke)
        let mainAspectRatio = mainBounds.width / max(mainBounds.height, 1)
        let curvatureRatio = mainPathLength / max(endpointDistance, 1)
        let verticalTravel = abs((mainStroke.first?.y ?? 0) - (mainStroke.last?.y ?? 0))
        let horizontalTravel = abs((mainStroke.first?.x ?? 0) - (mainStroke.last?.x ?? 0))
        let hasDot = group.strokes.contains { stroke in
            let strokeBounds = bounds(for: stroke)
            return strokeBounds.maxY > groupBounds.midY &&
                strokeBounds.width <= max(22, groupBounds.width * 0.55) &&
                strokeBounds.height <= max(22, groupBounds.height * 0.35)
        }
        let isHookLike = curvatureRatio > 1.06 &&
            mainAspectRatio < 2.4 &&
            mainBounds.height > 10
        let isLooseQuestionMark = mainBounds.height > groupBounds.height * 0.48 &&
            mainAspectRatio < 2.8 &&
            mainPathLength > 20
        let isCheckLikeQuestionMark = curvatureRatio > 1.12 &&
            mainBounds.height > 10 &&
            horizontalTravel > 4 &&
            verticalTravel > 4
        let hasSeparatedMark = group.strokes.count > 1 &&
            group.strokes.contains { stroke in
                let strokeBounds = bounds(for: stroke)
                return strokeBounds.midY > mainBounds.maxY - max(6, mainBounds.height * 0.15) &&
                    strokeBounds.width < max(24, groupBounds.width * 0.65) &&
                    strokeBounds.height < max(24, groupBounds.height * 0.45)
            }

        if hasDot || hasSeparatedMark {
            return mainBounds.height > 10 &&
                mainAspectRatio < 2.4 &&
                groupAspectRatio < 2.2 &&
                (isHookLike || isLooseQuestionMark || isCheckLikeQuestionMark)
        }

        return group.strokes.count <= 2 &&
            groupAspectRatio < 1.05 &&
            mainBounds.height > 18 &&
            (isHookLike || isLooseQuestionMark || isCheckLikeQuestionMark)
    }

    private func isUnderline(points: [CGPoint], bounds: CGRect) -> Bool {
        let endpointDistance = distanceBetweenFirstAndLastPoint(points)
        let aspectRatio = bounds.width / max(bounds.height, 1)
        guard bounds.width > 70,
              aspectRatio > 8,
              bounds.height < min(28, max(16, bounds.width * 0.12)),
              endpointDistance > bounds.width * 0.72 else {
            return false
        }

        let centerY = bounds.midY
        let maxVerticalDeviation = points
            .map { abs($0.y - centerY) }
            .max() ?? 0

        return maxVerticalDeviation < 16
    }

    private func isCircle(points: [CGPoint], bounds: CGRect) -> Bool {
        let aspectRatio = bounds.width / max(bounds.height, 1)
        let distance = distanceBetweenFirstAndLastPoint(points)
        let maxDimension = max(bounds.width, bounds.height)
        let minDimension = min(bounds.width, bounds.height)
        let strokeLength = pathLength(points)
        let closureLimit = maxDimension > 120 ? maxDimension * 0.68 : maxDimension * 0.48

        return maxDimension > 70 &&
            minDimension > 36 &&
            aspectRatio > 0.25 &&
            aspectRatio < 4.0 &&
            distance < closureLimit &&
            strokeLength > bounds.perimeter * 0.45
    }

    private func bounds(for points: [CGPoint]) -> CGRect {
        let xs = points.map(\.x)
        let ys = points.map(\.y)

        guard let minX = xs.min(),
              let maxX = xs.max(),
              let minY = ys.min(),
              let maxY = ys.max() else {
            return .zero
        }

        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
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
            let midpoint = CGPoint(
                x: (points[index].x + points[index + 1].x) / 2,
                y: (points[index].y + points[index + 1].y) / 2
            )
            path.addQuadCurve(to: midpoint, controlPoint: points[index])
        }

        if let last = points.last {
            path.addLine(to: last)
        }

        return path
    }

    private func distanceBetweenFirstAndLastPoint(_ points: [CGPoint]) -> CGFloat {
        guard let first = points.first, let last = points.last else {
            return 0
        }

        return distance(from: first, to: last)
    }

    private func pathLength(_ points: [CGPoint]) -> CGFloat {
        guard points.count > 1 else {
            return 0
        }

        return zip(points, points.dropFirst()).reduce(CGFloat(0)) { partial, pair in
            partial + distance(from: pair.0, to: pair.1)
        }
    }

    private func distance(from first: CGPoint, to second: CGPoint) -> CGFloat {
        hypot(first.x - second.x, first.y - second.y)
    }

    private func distanceBetweenRects(_ first: CGRect, _ second: CGRect) -> CGFloat {
        if first.intersects(second) {
            return 0
        }

        let dx = max(first.minX - second.maxX, second.minX - first.maxX, 0)
        let dy = max(first.minY - second.maxY, second.minY - first.maxY, 0)
        return hypot(dx, dy)
    }
}

private struct BatchClassification {
    var targets: [TargetCandidate]
    var handwritingGroups: [HandwritingGroup]
}

private struct TargetCandidate {
    var gestureType: PencilCommand.GestureType
    var bounds: CGRect
}

private struct HandwritingGroup {
    var strokes: [[CGPoint]]
    var bounds: CGRect
}

private struct HandwrittenCommandCandidate {
    var commandText: String
    var rawText: String
    var bounds: CGRect
    var confidence: Float
}

private extension CGRect {
    var center: CGPoint {
        CGPoint(x: midX, y: midY)
    }

    var area: CGFloat {
        width * height
    }

    var perimeter: CGFloat {
        (width + height) * 2
    }
}
