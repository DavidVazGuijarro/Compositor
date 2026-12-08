import Foundation
import CoreGraphics

extension EditorSession {
    func projectSnapshot() -> ProjectSnapshot? {
        guard let document else { return nil }
        var images: [UUID: ImportedImage] = [:]
        var masks: [UUID: ImportedImage] = [:]
        var animations: [UUID: GIFAnimation] = [:]
        let layers = document.layers.map { layer in
            let asset = savedAsset(for: layer)
            if let asset { images[layer.id] = asset }
            if let mask = layer.mask { masks[layer.id] = mask.asset }
            var gif: ProjectGIFRecord?
            if let animation = currentGIFAnimation(for: layer) {
                animations[layer.id] = animation
                gif = ProjectGIFRecord(sourceFile: "\(layer.id.uuidString).gif", selectedFrameIndex: animation.selectedFrameIndex,
                    geometry: animation.geometry,
                    framePixels: animation.framePixels.keys.sorted().map {
                        ProjectGIFPixelsRecord(index: $0, imageFile: "\(layer.id.uuidString).frame-\($0).png")
                    }, deletedFrameIndices: animation.deletedFrameIndices.sorted(), frameOrder: animation.frameOrder,
                    timing: animation.timing == GIFFrameTiming() ? nil : ProjectGIFTimingRecord(animation.timing))
            }
            return ProjectLayerRecord(id: layer.id, name: layer.name, isVisible: layer.isVisible,
                transform: layer.transform, imageFile: asset?.file(for: layer.id), parentID: layer.parentID, isGroup: layer.isGroup, opacity: layer.opacity, blendMode: layer.blendMode, maskFile: layer.mask == nil ? nil : "\(layer.id.uuidString).mask.png", maskEnabled: layer.mask?.isEnabled, maskSourceID: layer.maskSourceID, adjustment: layer.adjustment, maskPlacement: layer.mask?.placement, maskLinked: layer.mask?.isLinked, shape: layer.liveShape?.style, effects: layer.effects, text: layer.liveText?.style, gif: gif, movie: layer.movie)
        }
        return ProjectSnapshot(manifest: ProjectManifest(resolution: document.resolution, documentID: document.id, width: document.width,
            height: document.height, activeLayerID: activeLayerID, layers: layers,
            guides: document.guides.isEmpty ? nil : document.guides, variants: document.variants.isEmpty ? nil : document.variants), images: images, masks: masks,
            animations: animations)
    }

    /// Called only after the entire package has successfully validated and loaded.
    func installProject(_ snapshot: ProjectSnapshot, from url: URL) {
        clearGIFTimeline()
        collapsedGroupIDs = []
        isMaskSelected = false
        cancelCrop()
        guideDrag = nil
        let manifest = snapshot.manifest
        transformEdit = nil
        document = CanvasDocument(id: manifest.documentID, width: manifest.width, height: manifest.height,
            layers: snapshot.documentLayers, resolution: manifest.resolution ?? 72, guides: manifest.guides ?? [])
        document?.variants = manifest.variants ?? []
        activeLayerID = manifest.activeLayerID
        projectURL = url
        sourceImageURL = nil
        renamingLayerID = nil
        history.reset()
        viewport.fit(documentSize: document!.size)
    }

    /// Replaces the document with what its package holds now, after something else wrote it. Unlike `installProject`
    /// it keeps the viewport, the collapsed folders and the selection where those layers still exist, so the
    /// reload is invisible beyond the change itself. Undo history is session-only and starts over, as after an open.
    func reloadProject(_ snapshot: ProjectSnapshot) {
        guard let url = projectURL else { return }
        let viewport = self.viewport
        let collapsed = collapsedGroupIDs
        let active = activeLayerID
        let selected = selectedLayerIDs
        installProject(snapshot, from: url)
        self.viewport = viewport
        let ids = Set(snapshot.manifest.layers.map(\.id))
        collapsedGroupIDs = collapsed.intersection(ids)
        if let active, ids.contains(active) {
            activeLayerID = active
            selectedLayerIDs = selected.intersection(ids).union([active])
        }
    }

    func clearProject() {
        clearGIFTimeline()
        collapsedGroupIDs = []
        isMaskSelected = false
        cancelCrop()
        transformEdit = nil
        guideDrag = nil
        document = nil
        activeLayerID = nil
        renamingLayerID = nil
        projectURL = nil
        sourceImageURL = nil
        history.reset()
    }

    @discardableResult
    func createNewProject(width: Int, height: Int, resolution: Double = 72, background: CGColor? = nil) -> Bool {
        guard !isProjectBusy, !isImporting, (1...DocumentLimits.maxSide).contains(width), (1...DocumentLimits.maxSide).contains(height) else { return false }
        clearProject()
        createDocument(width: width, height: height, emptyLayer: true, resolution: resolution, background: background)
        return true
    }
}

extension ProjectSnapshot {
    /// The layers the manifest records, each with its pixels, mask, effects and live text or shape. Opening a project
    /// and the edits that rebuild the document from a snapshot (canvas and image size, crop, trim) all build them here,
    /// so none of them leaves part of a layer behind.
    var documentLayers: [ImageLayer] {
        manifest.layers.map {
            ImageLayer(id: $0.id, asset: images[$0.id], name: $0.name,
                       isVisible: $0.isVisible, transform: $0.transform, parentID: $0.parentID, isGroup: $0.isGroup == true, opacity: $0.opacity ?? 1, blendMode: $0.blendMode ?? .normal, mask: mask(for: $0), maskSourceID: $0.maskSourceID, adjustment: $0.adjustment,
                       shape: LayerShape.loaded($0.shape, image: images[$0.id]?.image),
                       effects: $0.effects,
                       text: LayerText.loaded($0.text, image: images[$0.id]?.image),
                       gifAnimation: animations[$0.id], movie: $0.movie)
        }
    }
}


extension EditorSession {
    var canChangeVariants: Bool { canEditLayers && canSelectHistoryRevision && opacityEditLayerID == nil }

    func captureVariant(named name: String, replacing id: UUID? = nil) {
        guard canChangeVariants, let current = document else { return }
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard !name.isEmpty else { return }
        let others = current.variants.filter { $0.id != id }
        guard others.count < CompositionVariant.limit,
              others.reduce(current.layers.count, { $0 + $1.layers.count }) <= CompositionVariant.stateLimit else { return }
        let variant = CompositionVariant(id: id ?? UUID(), name: name, layers: current.layers.map { layer in
            .init(id: layer.id, isVisible: layer.isVisible, opacity: layer.opacity,
                  relativeOrigin: CGPoint(x: layer.transform.origin.x / CGFloat(current.width),
                                          y: layer.transform.origin.y / CGFloat(current.height)),
                  adjustment: layer.adjustment)
        })
        guard variant.isValid,
              let data = try? JSONEncoder().encode(others + [variant]),
              data.count <= CompositionVariant.metadataLimit else { return }
        beginEdit(String(localized: "Save Variant"))
        if let index = current.variants.firstIndex(where: { $0.id == id }) { document?.variants[index] = variant }
        else { document?.variants.append(variant) }
        endEdit()
    }

    func applyVariant(_ variant: CompositionVariant) {
        guard canChangeVariants, var current = document else { return }
        let states = Dictionary(uniqueKeysWithValues: variant.layers.map { ($0.id, $0) })
        beginEdit(String(localized: "Apply Variant"))
        for index in current.layers.indices {
            guard let state = states[current.layers[index].id] else { continue }
            current.layers[index].isVisible = state.isVisible
            current.layers[index].opacity = state.opacity
            current.layers[index].transform = state.transform(current.layers[index].transform, width: current.width, height: current.height)
            if let adjustment = state.adjustment, current.layers[index].adjustment?.kind == adjustment.kind {
                current.layers[index].adjustment = adjustment
            }
        }
        document = current
        endEdit()
    }

    func removeVariant(_ id: UUID) {
        guard canChangeVariants else { return }
        beginEdit(String(localized: "Delete Variant"))
        document?.variants.removeAll { $0.id == id }
        endEdit()
    }
}
