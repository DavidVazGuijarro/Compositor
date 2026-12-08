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
    enum Failure: LocalizedError {
        case areaTooLarge

        var errorDescription: String? {
            String(localized: "The marked area is too large. Try a smaller stroke or use Brush Area mode.")
        }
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

    static func fill(_ image: CGImage, points: [CGPoint], diameter: CGFloat, mapping: CGAffineTransform,
                     detectObject: Bool, limit: SelectionClip? = nil) throws -> CGImage? {
        let toPixels = mapping.inverted()
        guard let stroke = strokeOutline(points: points, diameter: diameter) else { return nil }
        var inverse = toPixels
        guard let paintedArea = stroke.copy(using: &inverse) else { return nil }
        let size = CGSize(width: image.width, height: image.height)
        let imageBounds = CGRect(origin: .zero, size: size)
        guard paintedArea.boundingBoxOfPath.intersects(imageBounds) else { return nil }

        let detected = detectObject ? (try? outline(on: image, points: points.map { $0.applying(toPixels) })) : nil
        let path = detected ?? paintedArea
        let bounds = path.boundingBoxOfPath.intersection(imageBounds)
        let margin = max(64, max(bounds.width, bounds.height))
        let working = bounds.insetBy(dx: -margin, dy: -margin).intersection(imageBounds)
        guard working.width * working.height <= 9_000_000 else { throw Failure.areaTooLarge }
        let selection = try DocumentSelection(path: path).clip(canvas: size)
        guard selection.coverage != nil else { return nil }
        let job = FilterJob(kind: .contentAwareFill, image: image, settings: FilterSettings(), scale: 1,
                            selection: selection, mapping: .identity)
        let filled = try ContentFill.run(job)
        if let limit {
            return try PixelAdjust.blend(filled, over: image, through: limit, pixelToDocument: mapping,
                                         isMask: false, sixteenBit: false)
        }
        return filled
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
            context.interpolationQuality = .high
            BrushRaster.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height), mask: false, context: context)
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
            let limit = try selection?.clip(canvas: document.size)
            let result = try await Task.detached(priority: .userInitiated) { () -> ImportedImage? in
                guard let image = try SmartErase.fill(asset.image, points: points, diameter: diameter,
                                                      mapping: mapping, detectObject: detectObject, limit: limit) else { return nil }
                return ImportedImage(image: image, thumbnail: try PixelAdjust.thumbnail(of: image), name: asset.name)
            }.value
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
