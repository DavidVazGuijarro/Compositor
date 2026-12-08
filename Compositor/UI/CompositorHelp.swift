import SwiftUI

struct CompositorHelpCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Compositor Help") { openWindow(id: "compositorHelp") }
                .keyboardShortcut("?", modifiers: .command)
            Button("Show Welcome Again…") { openWindow(id: "welcome") }
        }
    }
}

struct CompositorHelpView: View {
    private struct Guide: Identifiable {
        let title: String
        let symbol: String
        let instructions: String
        var id: String { symbol + title }
    }

    private let guides = [
        Guide(title: String(localized: "Create a Canvas for Printing"), symbol: "doc.badge.plus",
              instructions: String(localized: "In New Canvas, open Presets and choose A3, A4, A5 or another size. Use the arrows between Width and Height to change the orientation. Check the resolution and background before clicking Create Canvas.")),
        Guide(title: String(localized: "Open Images, PDFs and Photoshop Files"), symbol: "folder",
              instructions: String(localized: "Use Open Image to start from a photo. For a PDF, PSD or PSB, choose Open File. Each PDF page becomes an image layer. From Photoshop, the supported layers are imported. Save the result as a project to keep editing it.")),
        Guide(title: String(localized: "Save Projects and Export Images"), symbol: "square.and.arrow.up",
              instructions: String(localized: "Save keeps your layers in a .dv project. If you open an older .comp, Save updates that project. Use Save As to make a .dv copy. To share an image, choose Export As in the File menu and pick the output format.")),
        Guide(title: String(localized: "Organize Layers and Masks"), symbol: "square.3.layers.3d",
              instructions: String(localized: "Select the layer you want to edit. Click the eye to hide it and drag its row to change the order. To hide only part of it, add a mask, select its thumbnail and paint in black. Paint in white to bring the area back.")),
        Guide(title: String(localized: "Select and Move"), symbol: "rectangle.dashed",
              instructions: String(localized: "Drag with the marquee or draw an outline with the lasso. Hold Shift to add areas or Option to subtract them. Use Transform to move the content and the handles to resize it.")),
        Guide(title: String(localized: "Smart Erase"), symbol: "eraser",
              instructions: String(localized: "Paint over the object and release to review the marked area. If the detection covers too much, press Esc and repeat with Option to keep to your stroke. Option-click to choose a sample area, generate the preview and compare it with the original before applying.")),
        Guide(title: String(localized: "Clone Stamp"), symbol: "paintbrush",
              instructions: String(localized: "Select a layer with pixels. Hold Option and click the area you want to copy. Release Option and paint over the destination. Sample again near the retouch to follow changes in light and texture.")),
        Guide(title: String(localized: "Zoom and Panels"), symbol: "magnifyingglass",
              instructions: String(localized: "Click the percentage in the top bar to set the zoom or fit the canvas. Hold the Space bar and drag to move around. The buttons on either side of the zoom show or hide the tools and the layers.")),
        Guide(title: String(localized: "History and Keyboard Shortcuts"), symbol: "keyboard",
              instructions: String(localized: "Open Edit → Show History to review the document's steps. In Compositor → Settings → Shortcuts, click a command, type the new combination and save. The list below shows the current combinations."))
    ]
    @State private var query = ""

    private func matches(_ text: String) -> Bool {
        query.split(whereSeparator: { $0.isWhitespace }).allSatisfy {
            text.range(of: String($0), options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    var body: some View {
        let topics = guides.filter { matches($0.title + " " + $0.instructions) }
        let shortcuts = ShortcutDefinition.all.filter {
            matches($0.localizedTitle + " " + ShortcutSettings.shared.chord($0).label)
        }
        List {
            if !topics.isEmpty {
                Section("Guides") {
                    ForEach(topics) { guide in
                        VStack(alignment: .leading, spacing: 7) {
                            Label(guide.title, systemImage: guide.symbol).font(.headline)
                                .foregroundStyle(.indigo)
                            Text(guide.instructions).lineSpacing(3).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 8)
                    }
                }
            }
            if !shortcuts.isEmpty {
                Section("Keyboard Shortcuts") {
                    ForEach(shortcuts) { shortcut in
                        HStack {
                            Text(shortcut.localizedTitle)
                            Spacer()
                            Text(ShortcutSettings.shared.chord(shortcut).label)
                                .font(.body.monospaced()).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
        .overlay {
            if topics.isEmpty && shortcuts.isEmpty {
                ContentUnavailableView("No Results", systemImage: "magnifyingglass",
                                       description: Text("Try “layers”, “erase” or “PDF”."))
            }
        }
        .searchable(text: $query, placement: .toolbar, prompt: "Search guides and shortcuts")
        .frame(minWidth: 480, minHeight: 360)
    }
}
