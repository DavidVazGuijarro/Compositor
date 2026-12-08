import SwiftUI
import AppKit
import ImageIO

/// The units New Canvas sizes can be typed in. Print units turn into pixels at the chosen DPI.
nonisolated enum NewCanvasUnit: String, CaseIterable, Sendable {
    case pixels = "px", inches = "in", centimeters = "cm", millimeters = "mm"

    /// The unit written out, for the summary line's pill.
    var name: String {
        switch self {
        case .pixels: "Pixels"
        case .inches: "Inches"
        case .centimeters: "Centimeters"
        case .millimeters: "Millimeters"
        }
    }
    /// The next unit, for the pill: px → in → cm → mm → px.
    var next: NewCanvasUnit { Self.allCases[(Self.allCases.firstIndex(of: self)! + 1) % Self.allCases.count] }
    private var perInch: Double? {
        switch self {
        case .pixels: nil
        case .inches: 1
        case .centimeters: 2.54
        case .millimeters: 25.4
        }
    }
    /// Whole pixels for a typed size, or nil when it isn't a size a canvas can have.
    func pixels(_ text: String, resolution: Double) -> Int? {
        guard let value = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")),
              value.isFinite, value > 0 else { return nil }
        let pixels = perInch.map { (value / $0 * resolution).rounded() } ?? value
        guard pixels == pixels.rounded(), (1...Double(DocumentLimits.maxSide)).contains(pixels) else { return nil }
        return Int(pixels)
    }
    /// A pixel size written in this unit: whole pixels, or print sizes to two decimals at most.
    func text(_ pixels: Int, resolution: Double) -> String {
        guard let perInch else { return String(pixels) }
        return (Double(pixels) / resolution * perInch).formatted(.number.precision(.fractionLength(0...2)).grouping(.never)
            .locale(Locale(identifier: "en_US_POSIX")))
    }
}

/// What a new canvas starts as: see-through, or a Background layer of white or black.
nonisolated enum NewCanvasBackground: String, CaseIterable, Sendable {
    case transparent, white, black
    var title: String { "\(rawValue.capitalized) canvas" }
    var next: NewCanvasBackground { Self.allCases[(Self.allCases.firstIndex(of: self)! + 1) % Self.allCases.count] }
    var color: CGColor? {
        switch self {
        case .transparent: nil
        case .white: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        case .black: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        }
    }
}

struct NewCanvasSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    let session: EditorSession
    var onOpen: (() -> Void)? = nil
    @AppStorage("newCanvas.width") private var lastWidth = 1920
    @AppStorage("newCanvas.height") private var lastHeight = 1080
    @State private var width = "1920"
    @State private var height = "1080"
    /// Remember dimensions in pixels, even when the last canvas was entered in print units.
    @State private var unit = NewCanvasUnit.pixels
    @State private var resolution = 72.0
    @State private var background = NewCanvasBackground.transparent
    @State private var initializedSize = false
    @FocusState private var focusedField: Field?
    private enum Field { case width, height }
    private var pixelWidth: Int? { unit.pixels(width, resolution: resolution) }
    private var pixelHeight: Int? { unit.pixels(height, resolution: resolution) }
    private var valid: Bool { pixelWidth != nil && pixelHeight != nil }
    private var resolutionHelp: String {
        let size = unit != .pixels ? pixelWidth.flatMap { w in pixelHeight.map { h in " · \(Int(resolution)) DPI: \(w) × \(h) pixels" } } : nil
        return "Resolution: 72 for screens, 300 for print. Click to switch." + (size ?? "")
    }
    /// Shows the sizes in another unit, the same canvas written differently.
    private func switchUnit(to new: NewCanvasUnit) {
        if let w = pixelWidth, let h = pixelHeight {
            width = new.text(w, resolution: resolution)
            height = new.text(h, resolution: resolution)
        }
        unit = new
    }
    /// Fills in a size given in pixels, written in the unit in use.
    private func setPixels(_ w: Int, _ h: Int) {
        width = unit.text(w, resolution: resolution)
        height = unit.text(h, resolution: resolution)
    }
    private var formatPreview: some View {
        VStack(spacing: 22) {
            if let w = pixelWidth, let h = pixelHeight, w > 0, h > 0 {
                let scale = min(144 / CGFloat(w), 188 / CGFloat(h))
                RoundedRectangle(cornerRadius: 3)
                    .fill(.white)
                    .frame(width: max(1, CGFloat(w) * scale), height: max(1, CGFloat(h) * scale))
                    .shadow(color: .black.opacity(0.22), radius: 12, y: 7)
                    .frame(width: 144, height: 188)
                Text(verbatim: "\(w) × \(h) px").font(.callout.monospacedDigit())
            } else {
                Image(systemName: "rectangle.dashed").font(.largeTitle)
            }
        }
        .foregroundStyle(.white)
        .frame(width: 210, height: 308)
        .background(LinearGradient(colors: [Color(red: 0.19, green: 0.24, blue: 0.46),
                                            Color(red: 0.13, green: 0.39, blue: 0.43)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: .rect(cornerRadius: 18))
        .accessibilityHidden(true)
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                formatPreview
                canvasForm.frame(width: 510)
            }
            canvasForm
        }
        .padding(12)
        .editorCard(radius: 26)
        .shadow(color: .black.opacity(0.13), radius: 24, y: 12)
        .padding(16)
    }

    private var canvasForm: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 14) {
                HStack {
                    Text("New canvas")
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                    Spacer()
                    Menu {
                        ForEach(CanvasPreset.groups.indices, id: \.self) { index in
                            Menu(LocalizedStringKey(CanvasPreset.groupTitles[index])) {
                                Picker("Size", selection: preset) {
                                    ForEach(CanvasPreset.groups[index]) { item in
                                        Text(LocalizedStringKey(item.title)).tag(CanvasPreset?.some(item))
                                    }
                                }
                                .pickerStyle(.inline).labelsHidden()
                            }
                        }
                    } label: {
                        Label("Preset sizes", systemImage: "rectangle.on.rectangle")
                    }
                    .fixedSize()
                    .help("Preset sizes for screens and common formats")
                    .accessibilityLabel("Preset sizes")
                }
            }
            HStack(spacing: 16) {
                dimension("Width", text: $width, field: .width)
                Button {
                    let previousWidth = width
                    width = height
                    height = previousWidth
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                }
                .buttonStyle(.borderless)
                .help("Swap Width and Height")
                .accessibilityLabel("Swap Width and Height")
                .padding(.top, 20)
                dimension("Height", text: $height, field: .height)
            }
            // The settings are pills, each changed the same way: click to step to the next choice.
            HStack(spacing: 4) {
                CyclePill(NSLocalizedString(background.title, comment: "New canvas background"), help: "Start see-through, or with a white or black Background layer. Click to switch.") {
                    background = background.next
                }
                .accessibilityIdentifier("canvasBackground")
                Text("·")
                CyclePill(NSLocalizedString(unit.name, comment: "New canvas dimensions unit"), help: "Units: pixels, inches, centimeters or millimeters. Click to switch.") {
                    switchUnit(to: unit.next)
                }
                .accessibilityIdentifier("canvasUnit")
                Text("·")
                // In print units the pixels follow the DPI; in pixels, the DPI is just stored with the file. The pixel
                // size it makes is in the pill's hover text, out of the way until it's wanted.
                CyclePill("\(Int(resolution)) DPI", help: resolutionHelp) {
                    resolution = resolution == 300 ? 72 : 300
                }
                .accessibilityIdentifier("canvasResolution")
            }
            .font(.callout).foregroundStyle(.secondary)
            if !valid {
                Text(unit == .pixels ? "Enter whole numbers from 1 to \(DocumentLimits.maxSide.formatted()) pixels."
                                     : "Enter a size up to \(DocumentLimits.maxSide.formatted()) pixels at this DPI.")
                    .font(.callout).foregroundStyle(.orange)
            }
            Divider()
            HStack(spacing: 10) {
                Button("Open File…") { onOpen?() }
                    .buttonStyle(.bordered)
                    .help("Open a .dv or .comp project, a PDF, or a Photoshop file.")
                    .disabled(onOpen == nil)
                Button("Open Image") { session.showsImporter = true }
                    .buttonStyle(.bordered)
                    .help("Open one or more images as layers in a new project.")
                Spacer()
                Button("Create canvas") {
                    guard let w = pixelWidth, let h = pixelHeight,
                          session.createNewProject(width: w, height: h, resolution: resolution, background: background.color) else { return }
                    lastWidth = w
                    lastHeight = h
                }
                .configuredNativeShortcut(.return).buttonStyle(.borderedProminent)
                .disabled(!valid).accessibilityIdentifier("createCanvas")
            }
        }
        .padding(24).frame(maxWidth: 510)
        .controlSize(.regular)
        .disabled(session.isImporting || session.showsBusy)
        .onAppear {
            if !initializedSize {
                initializedSize = true
                setPixels(lastWidth, lastHeight)
                if session.skipsInitialClipboardCanvasSize {
                    session.skipsInitialClipboardCanvasSize = false
                } else if let size = Self.clipboardDimensions() {
                    setPixels(size.width, size.height)
                }
            }
            focusedField = .width
        }
    }
    private var preset: Binding<CanvasPreset?> {
        Binding(get: {
            CanvasPreset.all.first { choice in
                let (w, h) = choice.pixelSize(resolution: resolution)
                return w == pixelWidth && h == pixelHeight
            }
        }, set: { choice in
            guard let choice else { return }
            if choice.isPrint {
                unit = .millimeters
                resolution = 300
                width = choice.width.formatted(.number.grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
                height = choice.height.formatted(.number.grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
            } else {
                unit = .pixels
                setPixels(Int(choice.width), Int(choice.height))
            }
        })
    }

    static func clipboardDimensions(_ pasteboard: NSPasteboard = .general) -> (width: Int, height: Int)? {
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            guard let data = pasteboard.data(forType: type),
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  var width = properties[kCGImagePropertyPixelWidth] as? Int,
                  var height = properties[kCGImagePropertyPixelHeight] as? Int else { continue }
            if let orientation = properties[kCGImagePropertyOrientation] as? Int, (5...8).contains(orientation) {
                swap(&width, &height)
            }
            guard CanvasDocument.validDimension(String(width)) != nil,
                  CanvasDocument.validDimension(String(height)) != nil else { continue }
            return (width, height)
        }
        return nil
    }
    private func dimension(_ title: String, text: Binding<String>, field: Field) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LocalizedStringKey(title)).font(.callout.weight(.medium))
            HStack {
                TextField(LocalizedStringKey(title), text: text).textFieldStyle(.plain)
                    .focused($focusedField, equals: field)
                    .accessibilityIdentifier(title.lowercased() + "Input")
                Text(unit.rawValue).foregroundStyle(.secondary)
            }
            // In Light, white at 60% over the surround: a gray field read as disabled, and solid white glared. Dark keeps
            // its faint tint.
            .padding(12).background(colorScheme == .light ? AnyShapeStyle(Color.white.opacity(0.6)) : AnyShapeStyle(.quaternary.opacity(0.5)),
                                    in: RoundedRectangle(cornerRadius: 7))
        }
    }
}

/// A setting that steps through its few values when clicked, shown as plain text that gains a soft pill on hover.
private struct CyclePill: View {
    let title: String
    let help: String
    let action: () -> Void
    @State private var hovering = false
    init(_ title: String, help: String, action: @escaping () -> Void) { self.title = title; self.help = help; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title.localizedUI).foregroundStyle(.secondary).monospacedDigit()
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(.quaternary.opacity(hovering ? 1 : 0), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help.localizedUI)
    }
}

/// New Canvas sizes: common screens and resolutions, in pixels, upright as the device is usually held.
struct CanvasPreset: Identifiable, Hashable {
    let title: String
    let width: Double
    let height: Double
    var isPrint = false
    var id: String { title }

    func pixelSize(resolution: Double) -> (Int, Int) {
        guard isPrint else { return (Int(width), Int(height)) }
        let pixelsPerMillimeter = resolution / 25.4
        return (Int((Double(width) * pixelsPerMillimeter).rounded()), Int((Double(height) * pixelsPerMillimeter).rounded()))
    }

    private static func paper(_ title: String, _ width: Double, _ height: Double) -> CanvasPreset {
        CanvasPreset(title: title, width: width, height: height, isPrint: true)
    }

    static let groupTitles = ["International Paper", "US Paper", "Envelopes", "Screens", "Apple Devices", "Social Media"]
    static let groups: [[CanvasPreset]] = [
        [
            paper("A0", 841, 1189), paper("A1", 594, 841), paper("A2", 420, 594),
            paper("A3", 297, 420), paper("A4", 210, 297), paper("A5", 148, 210),
            paper("A6", 105, 148), paper("A7", 74, 105),
            paper("B4", 250, 353), paper("B5", 176, 250), paper("B6", 125, 176),
        ],
        [
            paper("US Letter", 215.9, 279.4), paper("US Legal", 215.9, 355.6), paper("US Tabloid", 279.4, 431.8),
        ],
        [
            paper("DL Envelope", 220, 110), paper("C4 Envelope", 324, 229),
            paper("C5 Envelope", 229, 162), paper("C6 Envelope", 162, 114),
            paper("C6/C5 Envelope", 229, 114), paper("B5 Envelope", 250, 176),
        ],
        [
            CanvasPreset(title: "4K", width: 3840, height: 2160),
            CanvasPreset(title: "1440p", width: 2560, height: 1440),
            CanvasPreset(title: "1080p", width: 1920, height: 1080),
        ],
        [
            CanvasPreset(title: "iPhone 18 Pro", width: 1206, height: 2622),
            CanvasPreset(title: "iPhone 18 Pro Max", width: 1320, height: 2868),
            CanvasPreset(title: "MacBook Pro 14\"", width: 3024, height: 1964),
            CanvasPreset(title: "MacBook Pro 16\"", width: 3456, height: 2234),
            CanvasPreset(title: "Studio Display", width: 5120, height: 2880),
        ],
        [
            CanvasPreset(title: "Instagram Square", width: 1080, height: 1080),
            CanvasPreset(title: "Instagram Portrait", width: 1080, height: 1350),
            CanvasPreset(title: "Instagram Story", width: 1080, height: 1920),
            CanvasPreset(title: "YouTube Thumb", width: 1080, height: 608),
        ],
    ]
    static let all = groups.flatMap { $0 }
}
