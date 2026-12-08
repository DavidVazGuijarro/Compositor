import AppKit

nonisolated enum ContentFill {
    enum Failure: LocalizedError {
        case noSource
        var errorDescription: String? { String(localized: "Not enough unselected, opaque image pixels to synthesize a fill. Use a smaller selection with some surrounding image.") }
    }
    static func run(_ job: FilterJob) throws -> CGImage {
        guard let selection = job.selection else { throw Failure.noSource }
        let w=job.image.width, h=job.image.height
        let pixels = try BrushRaster.context(width: w, height: h, mask: false)
        let mask = try BrushRaster.context(width: w, height: h, mask: true)
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        BrushRaster.draw(job.image, in: rect, mask: false, context: pixels)
        mask.saveGState()
        mask.concatenate(job.mapping.inverted())
        selection.apply(to: mask)
        mask.setFillColor(gray: 1, alpha: 1)
        mask.fill(rect.applying(job.mapping))
        mask.restoreGState()
        // Multi-scale PatchMatch (PatchPixels.c), the same engine as Spot Healing's Content-Aware mode.
        let result = patch_fill(pixels.data!.assumingMemoryBound(to: UInt8.self), pixels.bytesPerRow,
            mask.data!.assumingMemoryBound(to: UInt8.self), mask.bytesPerRow, Int32(w), Int32(h), job.seed)
        guard result != 0 else { throw Failure.noSource }
        guard result == 1, let image = pixels.makeImage() else { throw ExportError.render }
        return image
    }
}


nonisolated enum SmartErase {
    /// PatchMatch has several work buffers per pixel. Bound the long side of its local input
    /// instead of allowing an almost full-resolution camera image into the solver.
    static let maximumFillSide = 512

    static func processingSize(for region: CGRect) -> CGSize {
        let factor = min(1, CGFloat(maximumFillSide) / max(region.width, region.height))
        return CGSize(width: max(1, (region.width * factor).rounded(.down)),
                      height: max(1, (region.height * factor).rounded(.down)))
    }

    static func strokeOutline(points: [CGPoint], diameter: CGFloat) -> CGPath? {
        guard let first = points.first, diameter > 0, diameter.isFinite else { return nil }
        if points.count == 1 || points.allSatisfy({ $0 == first }) {
            return CGPath(ellipseIn: CGRect(x: first.x - diameter / 2, y: first.y - diameter / 2,
                                          width: diameter, height: diameter), transform: nil)
        }
        let centerline = CGMutablePath()
        centerline.addLines(between: points)
        return centerline.copy(strokingWithWidth: diameter, lineCap: .round, lineJoin: .round, miterLimit: 2)
    }

    /// Closing a loop marks its interior. An open gesture stays a brush stroke.
    static func markedOutline(points: [CGPoint], diameter: CGFloat) -> CGPath? {
        guard let stroke = strokeOutline(points: points, diameter: diameter) else { return nil }
        guard points.count >= 4, let first = points.first, let last = points.last,
              hypot(last.x - first.x, last.y - first.y) <= diameter else { return stroke }
        let loop = CGMutablePath()
        loop.addLines(between: points)
        loop.closeSubpath()
        let bounds = loop.boundingBoxOfPath
        guard bounds.width >= diameter, bounds.height >= diameter else { return stroke }
        return loop
    }

    /// Vision may return a person when the gesture marked a small detail on them. Only let
    /// detection adjust the edge locally, never expand a detail into its entire subject.
    static func boundedOutline(marked: CGPath, detected: CGPath?) -> CGPath {
        guard let detected, !detected.isEmpty else { return marked }
        let area = marked.boundingBoxOfPath
        let tolerance = min(32, max(4, min(area.width, area.height) * 0.18))
        let candidate = detected.boundingBoxOfPath
        guard candidate.intersects(area),
              area.insetBy(dx: -tolerance, dy: -tolerance).contains(candidate),
              candidate.width * candidate.height >= area.width * area.height * 0.2
        else { return marked }
        return detected
    }

    static func fill(_ image: CGImage, points: [CGPoint], diameter: CGFloat, mapping: CGAffineTransform,
                     detectObject: Bool, limit: SelectionClip? = nil) throws -> CGImage? {
        let toPixels = mapping.inverted()
        guard let stroke = markedOutline(points: points, diameter: diameter) else { return nil }
        var inverse = toPixels
        guard let paintedArea = stroke.copy(using: &inverse) else { return nil }
        let size = CGSize(width: image.width, height: image.height)
        let imageBounds = CGRect(origin: .zero, size: size)
        guard paintedArea.boundingBoxOfPath.intersects(imageBounds) else { return nil }

        try Task.checkCancellation()
        let detected = detectObject ? (try? outline(on: image, points: points.map { $0.applying(toPixels) })) : nil
        try Task.checkCancellation()
        let path = boundedOutline(marked: paintedArea, detected: detected)
        let bounds = path.boundingBoxOfPath.intersection(imageBounds)
        guard !bounds.isNull, !bounds.isEmpty else { return nil }

        let margin = min(256, max(64, max(bounds.width, bounds.height) * 0.4))
        let region = bounds.insetBy(dx: -margin, dy: -margin).integral.intersection(imageBounds)
        if let limit {
            guard limit.coverage != nil, bounds.applying(mapping).intersects(limit.rect) else { return nil }
        }
        guard let source = image.cropping(to: region) else { throw ExportError.render }
        let workSize = processingSize(for: region)
        let workImage: CGImage
        if workSize == region.size {
            workImage = source
        } else {
            let context = try BrushRaster.context(width: Int(workSize.width), height: Int(workSize.height), mask: false)
            drawScaled(source, in: CGRect(origin: .zero, size: workSize), context: context)
            guard let scaled = context.makeImage() else { throw ExportError.render }
            workImage = scaled
        }

        let sx = workSize.width / region.width, sy = workSize.height / region.height
        var toWork = CGAffineTransform(a: sx, b: 0, c: 0, d: sy, tx: -region.minX * sx, ty: -region.minY * sy)
        guard let workPath = path.copy(using: &toWork) else { throw ExportError.render }
        let clip = try DocumentSelection(path: workPath).clip(canvas: workSize)
        guard clip.coverage != nil else { return nil }
        let job = FilterJob(kind: .contentAwareFill, image: workImage, settings: FilterSettings(), scale: 1,
                            selection: clip, mapping: .identity)
        try Task.checkCancellation()
        let filled = try ContentFill.run(job)
        try Task.checkCancellation()

        // Apply the original-resolution outline, not the scaled one. Untouched regions keep their original pixels.
        let context = try BrushRaster.copy(image)
        if let limit {
            context.concatenate(mapping.inverted())
            limit.apply(to: context)
            context.concatenate(mapping)
        }
        context.addPath(path)
        context.clip(using: .winding)
        if workSize == region.size {
            BrushRaster.draw(filled, in: region, mask: false, context: context)
        } else {
            drawScaled(filled, in: region, context: context)
        }
        guard let result = context.makeImage() else { throw ExportError.render }
        return result
    }

    private static func drawScaled(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.interpolationQuality = .high
        context.setBlendMode(.copy)
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    private static func outline(on image: CGImage, points: [CGPoint]) throws -> CGPath? {
        let factor = min(1, 960 / CGFloat(max(image.width, image.height)))
        let width = max(1, Int((CGFloat(image.width) * factor).rounded()))
        let height = max(1, Int((CGFloat(image.height) * factor).rounded()))
        let preview: CGImage
        if width == image.width, height == image.height {
            preview = image
        } else {
            let context = try BrushRaster.context(width: width, height: height, mask: false)
            drawScaled(image, in: CGRect(x: 0, y: 0, width: width, height: height), context: context)
            guard let scaled = context.makeImage() else { return nil }
            preview = scaled
        }
        let down = CGAffineTransform(scaleX: CGFloat(width) / CGFloat(image.width), y: CGFloat(height) / CGFloat(image.height))
        let samples = points.map { $0.applying(down) }
        guard let detected = try ObjectSelection.select(in: preview, along: samples, edgeOffset: -3, smoothEdges: true) else { return nil }
        var up = down.inverted()
        return detected.copy(using: &up)
    }
}

extension EditorSession {
    var canSmartErase: Bool {
        guard canAdjustColors, hueSaturation == nil, gradientEdit == nil, transformEdit == nil, warpStroke == nil,
              !gifTimelineIsLoadingFrame, let layer = activeLayer, layer.liveShape == nil, layer.liveText == nil,
              let source = displayedAsset(for: layer), source.deep == nil else { return false }
        return true
    }

    func smartErase(points: [CGPoint], diameter: CGFloat, detectObject: Bool) async {
        guard canSmartErase, let document, let activeLayer else { return }
        let source = pixelEditingLayer(for: activeLayer)
        guard let asset = source.asset else { return }
        let mapping = BrushRaster.pixelToDocument(source.transform, width: asset.image.width, height: asset.image.height)
        guard mapping.a * mapping.d - mapping.b * mapping.c != 0 else { return }
        pauseGIFForEditing(for: activeLayer.id)
        brushError = nil
        isProjectBusy = true
        defer { isProjectBusy = false; refreshCanvasPreview?() }
        do {
            let activeSelection = selection
            let canvasSize = document.size
            let worker = Task.detached(priority: .userInitiated) { () throws -> ImportedImage? in
                try Task.checkCancellation()
                let limit = try activeSelection?.clip(canvas: canvasSize)
                guard let image = try SmartErase.fill(asset.image, points: points, diameter: diameter,
                                                      mapping: mapping, detectObject: detectObject, limit: limit) else { return nil }
                try Task.checkCancellation()
                return ImportedImage(image: image, thumbnail: try PixelAdjust.thumbnail(of: image), name: asset.name)
            }
            let result = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled, let result, self.document?.id == document.id,
                  let index = self.document?.layers.firstIndex(where: { $0.id == activeLayer.id }),
                  let current = self.document?.layers[index], pixelEditTargetMatches(current, original: source)
            else { return }
            let edited = try layerByEditingPixels(current, asset: result, transform: current.transform, mask: current.mask)
            beginEdit(String(localized: "Smart Erase"))
            self.document?.layers[index] = edited
            endEdit()
        } catch { if !Task.isCancelled { brushError = error.localizedDescription } }
    }
}
