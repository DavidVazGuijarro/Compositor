import SwiftUI

struct FirstLaunchWelcome: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    @AppStorage("welcome.seen") private var seen = false

    func body(content: Content) -> some View {
        content.task {
            guard !seen, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
                  !ProcessInfo.processInfo.arguments.contains("-ApplePersistenceIgnoreState") else { return }
            openWindow(id: "welcome")
        }
    }
}

struct WelcomeTour: View {
    private struct Step {
        let title: LocalizedStringKey
        let symbol: String
        let detail: LocalizedStringKey
        let tip: LocalizedStringKey
    }

    private let steps: [Step] = [
        Step(title: "Welcome to Compositor", symbol: "photo.on.rectangle.angled",
             detail: "Create a design from scratch, combine photos or retouch an image. To begin, choose Open Image or pick a size in New Canvas.",
             tip: "For printing, choose a paper size such as A4 and check the orientation in the preview."),
        Step(title: "Find Your Tools", symbol: "sidebar.left",
             detail: "Choose a tool on the left. Its options appear above the canvas. Click the zoom percentage to fit the image to the window.",
             tip: "Hold the Space bar and drag to move around a zoomed-in image."),
        Step(title: "Work in Layers", symbol: "square.3.layers.3d",
             detail: "In the right panel, click + to add a layer and draw on it. Click the eye to compare the result with the original photo. Drag a layer to change its place in the stack.",
             tip: "Try lowering the top layer's opacity to blend two images."),
        Step(title: "Retouch with Smart Erase", symbol: "eraser",
             detail: "Paint over what you want to remove and release to review the marked area. Generate a preview, compare it with the original and click Apply when you like it.",
             tip: "If too much is marked, press Esc and repeat the stroke with Option to limit the erase to the painted area."),
        Step(title: "Save and Share", symbol: "square.and.arrow.up",
             detail: "Use File → Save to keep your layers in a .dv project. To share a copy as PNG or JPEG, choose File → Export As.",
             tip: "Compositor Help has guides and your keyboard shortcuts. You can also reopen this welcome from the Help menu.")
    ]
    @AppStorage("welcome.seen") private var seen = false
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0

    var body: some View {
        let step = steps[index]
        VStack(spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 22)
                    .fill(LinearGradient(colors: [.indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: step.symbol).font(.system(size: 50, weight: .medium))
                    .foregroundStyle(.white).accessibilityHidden(true)
            }
            .frame(height: 124)
            Text(step.title).font(.system(size: 23, weight: .bold, design: .rounded))
                .accessibilityAddTraits(.isHeader)
            Text(step.detail).lineSpacing(4).multilineTextAlignment(.center)
                .frame(minHeight: 65).padding(.horizontal, 12)
            Label(step.tip, systemImage: "lightbulb")
                .font(.callout).frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                .padding(12).background(Color.indigo.opacity(0.10), in: .rect(cornerRadius: 12))
            HStack {
                Button("Skip") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Text("\(index + 1) of \(steps.count)").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button("Back") { index -= 1 }.disabled(index == 0)
                Button(index == steps.count - 1 ? "Get Started" : "Next") {
                    if index == steps.count - 1 { dismiss() } else { index += 1 }
                }
                .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
        .padding(24).frame(width: 540)
        .onAppear { seen = true; index = 0 }
    }
}
