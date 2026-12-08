import SwiftUI

struct BrushControls: View {
    @Bindable var session: EditorSession
    var body: some View {
        HStack(spacing: 12) {
            Text(session.tool == .spotHealing ? LocalizedStringKey("Spot Healing") : session.tool == .cloneStamp ? LocalizedStringKey("Clone Stamp") : session.tool == .blur ? LocalizedStringKey("Smear") : session.brushMode == .erase ? LocalizedStringKey("Eraser") : LocalizedStringKey("Brush")).font(ToolHeaderStyle.titleFont)
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    if session.tool == .brush {
                        CompositorSegmentedPicker("Mode", selection: $session.brushMode,
                                                 options: BrushToolMode.allCases) {
                            Text(LocalizedStringKey($0.rawValue))
                        }.fixedSize()
                        .help("Paint with the foreground color (B), or erase pixels away (E)")
                        // After Paint and Erase, which Tab switches: the tip serves both.
                        Picker("Brush", selection: $session.brushKind) {
                            ForEach(BrushKind.allCases, id: \.self) { kind in
                                Label(LocalizedStringKey(kind.rawValue), systemImage: kind.symbol).tag(kind)
                            }
                        }
                        .labelsHidden().pickerStyle(.menu).fixedSize()
                        .help("The Airbrush is soft, with Hardness to firm it up. The Pen lays smooth ink that tapers; the Pencil lays graphite that builds up on the paper’s grain")
                    }
                    if session.tool == .blur {
                        CompositorSegmentedPicker("Mode", selection: $session.blurMode,
                                                 options: BlurToolMode.allCases) {
                            Text(LocalizedStringKey($0.rawValue))
                        }.fixedSize()
                        .help("Liquify pushes pixels · Blur softens · Smudge drags color along")
                    }
                    if session.tool == .spotHealing {
                        CompositorSegmentedPicker("Type", selection: $session.spotHealingMode,
                                                 options: SpotHealingMode.allCases) {
                            Text(LocalizedStringKey($0.rawValue))
                        }.fixedSize()
                        .accessibilityIdentifier("spotHealingType")
                    }
                    if session.tool == .cloneStamp {
                        Toggle("Aligned", isOn: $session.cloneSettings.aligned)
                            .help("Keep the source moving with the brush between strokes; off starts every stroke at the source point")
                        CompositorSegmentedPicker("Sample", selection: $session.cloneSettings.sampleAllLayers,
                                                 options: [false, true]) {
                            $0 ? Text("All Layers") : Text("This Layer")
                        }.fixedSize()
                        .help("Copy from the active layer only, or from every visible layer as shown")
                    }
                    HStack(spacing: 6) {
                        Text("Size").scrubbable(sensitivity: 1.0, value: $session.brushSettings.diameter, range: 1...2000)
                        TextField("Size", value: Binding<Double>(get: { Double(session.brushSettings.diameter) },
                                                                 set: { session.brushSettings.diameter = $0.isFinite ? CGFloat(min(2000, max(1, $0))) : 40 }),
                                  format: .number.precision(.fractionLength(0)))
                        .frame(width: 48).textFieldStyle(.roundedBorder)
                        .arrowSteps(value: { Double(session.brushSettings.diameter) },
                                    change: { session.brushSettings.diameter = CGFloat(min(2000, max(1, $0))) })
                        .onChange(of: session.brushSettings.diameter) { _, value in
                            session.brushSettings.diameter = value.isFinite ? min(2000, max(1, value)) : 40
                        }
                    }
                    // A pen's pressure, as Photoshop's buttons beside Size and Opacity: only once a tablet pen has
                    // been used since the app opened.
                    if session.tool == .brush, session.brushKind == .airbrush, PenInput.shared.seen {
                        Toggle(isOn: $session.brushSettings.pressureSize) { Image(systemName: "pencil.tip.crop.circle") }
                            .toggleStyle(PenPressureToggleStyle())
                            .help("Pen pressure sets the size: a light touch paints a thinner line")
                            .accessibilityLabel("Pressure for size")
                    }
                    // A pencil is always hard, so Hardness has nothing to do with Anti-alias off. The Pen and Pencil
                    // have edges of their own.
                    if session.tool != .brush || session.brushKind == .airbrush {
                        Group {
                            Text("Hardness").scrubbable(sensitivity: 0.01, value: $session.brushSettings.hardness, range: 0...1)
                            AppSlider(value: $session.brushSettings.hardness, in: 0...1).frame(width: 100)
                            TextField("Hardness", value: Binding<Double>(get: { Double(session.brushSettings.hardness * 100) },
                                                                         set: { session.brushSettings.hardness = $0.isFinite ? CGFloat(min(1, max(0, $0 / 100))) : 1 }),
                                      format: .number.precision(.fractionLength(0)))
                            .frame(width: 42).textFieldStyle(.roundedBorder)
                            .arrowSteps(value: { Double(session.brushSettings.hardness * 100) },
                                        change: { session.brushSettings.hardness = CGFloat(min(1, max(0, $0 / 100))) })
                            .unitSuffix("%")
                        }
                        .disabled(session.tool == .brush && !session.brushSettings.antialiased)
                    }
                    Text(session.tool == .blur ? LocalizedStringKey("Strength") : LocalizedStringKey("Opacity"))
                        .scrubbable(sensitivity: 0.01, value: $session.brushSettings.opacity, range: 0.01...1)
                    AppSlider(value: $session.brushSettings.opacity, in: 0.01...1).frame(width: 100)
                    TextField("Opacity", value: Binding<Double>(get: { Double(session.brushSettings.opacity * 100) },
                                                                set: { session.brushSettings.opacity = $0.isFinite ? CGFloat(min(100, max(1, $0)) / 100) : 1 }),
                              format: .number.precision(.fractionLength(0)))
                    .frame(width: 42).textFieldStyle(.roundedBorder)
                    .arrowSteps(value: { Double(session.brushSettings.opacity * 100) },
                                change: { session.brushSettings.opacity = CGFloat(min(100, max(1, $0)) / 100) })
                    .help("Press 1–9 for 10–90%, 0 for 100%")
                    .unitSuffix("%")
                    if session.tool == .brush, session.brushKind == .airbrush, PenInput.shared.seen {
                        Toggle(isOn: $session.brushSettings.pressureOpacity) { Image(systemName: "pencil.tip.crop.circle") }
                            .toggleStyle(PenPressureToggleStyle())
                            .help("Pen pressure sets the opacity: a light touch paints fainter, up to the brush’s Opacity")
                            .accessibilityLabel("Pressure for opacity")
                    }
                    // Blur softens by a radius of its own, apart from how strongly it lays the softening down.
                    if session.tool == .blur, session.blurMode == .blur {
                        Text("Radius").scrubbable(sensitivity: 0.1, value: $session.brushSettings.blurRadius, range: 0.5...50)
                        // The slider covers everyday radii; typing or scrubbing reaches up to 50.
                        AppSlider(value: Binding(get: { min(20, session.brushSettings.blurRadius) },
                                              set: { session.brushSettings.blurRadius = $0 }), in: 0.5...20).frame(width: 100)
                        TextField("Radius", value: Binding<Double>(get: { Double(session.brushSettings.blurRadius) },
                                                                   set: { session.brushSettings.blurRadius = $0.isFinite ? CGFloat(min(50, max(0.5, $0))) : 5 }),
                                  format: .number.precision(.fractionLength(0...1)))
                        .frame(width: 42).textFieldStyle(.roundedBorder)
                        .arrowSteps(value: { Double(session.brushSettings.blurRadius) },
                                    change: { session.brushSettings.blurRadius = CGFloat(min(50, max(0.5, $0))) })
                        .help("How far the blur softens, in pixels")
                    }
                    // Paint and Erase only: healing, cloning and smearing have their own feel.
                    if session.tool == .brush {
                        Text("Smoothing")
                            .scrubbable(sensitivity: 1, value: $session.brushSettings.smoothing, range: 0...100)
                        AppSlider(value: $session.brushSettings.smoothing, in: 0...100).frame(width: 100)
                        TextField("Smoothing", value: Binding<Double>(get: { Double(session.brushSettings.smoothing) },
                                                                      set: { session.brushSettings.smoothing = $0.isFinite ? CGFloat(min(100, max(0, $0))) : 0 }),
                                  format: .number.precision(.fractionLength(0)))
                        .frame(width: 42).textFieldStyle(.roundedBorder)
                        .arrowSteps(value: { Double(session.brushSettings.smoothing) },
                                    change: { session.brushSettings.smoothing = CGFloat(min(100, max(0, $0))) })
                        .help("The brush trails the pointer on a string this long, so a shaky hand still draws a smooth line")
                    }
                    if session.tool == .brush, session.brushKind == .airbrush {
                        Toggle("Anti-alias", isOn: $session.brushSettings.antialiased)
                            .help("Smooth edges; turn off for hard pixel edges, like a pencil")
                    }
                    if session.isMaskSelected {
                        Picker("Paint", selection: $session.maskPaintWhite) {
                            Text("Black · Hide").tag(false)
                            Text("White · Reveal").tag(true)
                        }.frame(width: 180)
                    }
                    Spacer(minLength: 0)
                    if session.tool == .cloneStamp, session.cloneSource == nil {
                        Text("Option-click to set the source").foregroundStyle(.secondary)
                    }
                    if session.isMaskSelected { Text("Mask").foregroundStyle(.secondary) }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(.horizontal, 18).toolHeaderBar().releasesFocusOnCommit(session)
        .disabled(session.showsBusy)
    }
}

/// A pressure button: square, the height of the field beside it, which it sits close to.
private struct PenPressureToggleStyle: ToggleStyle {

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
            configuration.label
                .foregroundStyle(configuration.isOn ? .white : .primary)
                .frame(width: 22, height: 22)
                .background(configuration.isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary), in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .padding(.leading, -6)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// A rubber stamp for the tool rail (SF Symbols has none): round handle, neck, body, and pad.
struct CloneStampToolIcon: View {
    var body: some View {
        CloneStampShape().fill(Color.primary).accessibilityHidden(true)
    }
}

private struct CloneStampShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var stamp = Path()
        stamp.addEllipse(in: CGRect(x: rect.minX + w * 0.30, y: rect.minY + h * 0.04, width: w * 0.40, height: h * 0.38))
        stamp.addRoundedRect(in: CGRect(x: rect.minX + w * 0.40, y: rect.minY + h * 0.34, width: w * 0.20, height: h * 0.30),
                             cornerSize: CGSize(width: 1, height: 1))
        stamp.addRoundedRect(in: CGRect(x: rect.minX + w * 0.10, y: rect.minY + h * 0.57, width: w * 0.80, height: h * 0.23),
                             cornerSize: CGSize(width: 1.5, height: 1.5))
        stamp.addRoundedRect(in: CGRect(x: rect.minX + w * 0.06, y: rect.minY + h * 0.84, width: w * 0.88, height: h * 0.11),
                             cornerSize: CGSize(width: 0.7, height: 0.7))
        return stamp
    }
}
