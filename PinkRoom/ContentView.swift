import ARKit
import SwiftUI

struct ContentView: View {
    @StateObject private var paint = PaintSession()
    @StateObject private var stencils = StencilStore()
    @State private var showSoloOption = false
    @State private var editingName = false
    @State private var draftName = ""
    /// GestureState, not State: SwiftUI resets it when a touch is cancelled (app backgrounded, call, Control Centre),
    /// where a plain onEnded never fires and the spray would stay on.
    @GestureState private var pressing = false
    @GestureState private var finger: CGPoint?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            ARPaintView(paint: paint)
                .ignoresSafeArea()
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($finger) { value, state, _ in state = value.location }
                )
                .onChange(of: finger) { _, point in paint.touchPoint = point }

            if paint.locked {
                ZStack {
                    if paint.tool == .spray, let stencil = paint.stencil {
                        Image(uiImage: stencil.mask)
                            .resizable()
                            .interpolation(.none)
                            .scaledToFit()
                            .frame(width: 150, height: 150)
                            .foregroundStyle(paint.color.color.opacity(0.45))
                    }
                    Crosshair(color: paint.color.color)
                }
                .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                topBar
                if let toast = paint.toast {
                    ToastView(text: toast)
                        .padding(.top, 14)
                        .transition(.move(edge: .top).combined(with: .opacity))
                } else if let hint = paint.scrubHint ?? paint.trackingHint, paint.locked {
                    Text(hint)
                        .font(Theme.body(14, .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Theme.ink.opacity(0.6), in: Capsule())
                        .padding(.top, 14)
                }
                Spacer()
                if !paint.locked {
                    CoachCard(showSolo: showSoloOption) { paint.paintSolo() }
                        .padding(.horizontal, 24)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                    Spacer()
                }
                controls
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .animation(.spring(duration: 0.4), value: paint.locked)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { paint.stopInput() }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task { await stencils.load() }
        .task {
            try? await Task.sleep(for: .seconds(10))
            withAnimation { showSoloOption = true }
        }
        .alert("Your name on the big screen", isPresented: $editingName) {
            TextField("Ana", text: $draftName)
                .textInputAutocapitalization(.words)
            Button("Save") { paint.name = String(draftName.prefix(40)) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Optional. It shows next to your paint on the projector.")
        }
    }

    private var topBar: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Unofficial")
                    .font(Theme.body(12, .bold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Theme.primary, in: Capsule())
                if paint.findsTotal > 0 {
                    Label("Finds \(paint.findsFound)/\(paint.findsTotal)", systemImage: "sparkles")
                        .font(Theme.body(13, .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.primary)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Theme.ink.opacity(0.72), in: Capsule())
                        .contentTransition(.numericText())
                        .animation(.snappy, value: paint.findsFound)
                        .accessibilityLabel("\(paint.findsFound) of \(paint.findsTotal) finds found")
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 6) {
                    if paint.offline {
                        Image(systemName: "wifi.slash")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.hot)
                    }
                    Text("\(paint.dotCount.formatted()) dots of pink")
                        .font(Theme.body(14, .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy, value: paint.dotCount)
                }
                .foregroundStyle(Theme.primary)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Theme.ink.opacity(0.72), in: Capsule())

                Button {
                    draftName = paint.name
                    editingName = true
                } label: {
                    Label(paint.name.isEmpty ? "Add your name" : paint.name, systemImage: "person.fill")
                        .font(Theme.body(12, .semibold))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.white.opacity(0.85), in: Capsule())
                }
            }
        }
        .padding(.top, 8)
    }

    /// Sponsors' logos as stencils. Tap to pick, tap again for free spray.
    private var stencilStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(stencils.stencils) { stencil in
                    let picked = paint.stencil == stencil
                    Button {
                        paint.stencil = picked ? nil : stencil
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Image(uiImage: stencil.mask)
                            .resizable()
                            .interpolation(.none)
                            .scaledToFit()
                            .foregroundStyle(paint.color.color)
                            .frame(width: 34, height: 34)
                            .padding(8)
                            .background(Theme.ink.opacity(picked ? 0.9 : 0.62), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(Theme.primary, lineWidth: picked ? 3 : 0)
                            )
                            .scaleEffect(picked ? 1.08 : 1)
                    }
                    .accessibilityLabel("\(stencil.title) stencil")
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .animation(.spring(duration: 0.25), value: paint.stencil)
        }
        .scrollClipDisabled()
    }

    private var controls: some View {
        VStack(spacing: 18) {
            HStack(spacing: 16) {
                ForEach(Pink.allCases) { pink in
                    Button {
                        paint.color = pink
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Circle()
                            .fill(pink.color)
                            .frame(width: 38, height: 38)
                            .overlay(Circle().stroke(.white, lineWidth: paint.color == pink ? 3 : 0))
                            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                            .scaleEffect(paint.color == pink ? 1.15 : 1)
                    }
                    .accessibilityLabel(pink.rawValue)
                }
            }
            .animation(.spring(duration: 0.25), value: paint.color)

            if !stencils.stencils.isEmpty {
                stencilStrip
            }

            ZStack {
                SprayButton(label: buttonLabel, pressing: pressing, enabled: paint.locked)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($pressing) { _, state, _ in state = true }
                    )
                    .onChange(of: pressing) { _, down in paint.buttonDown = down }
                toolToggle
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private var buttonLabel: String {
        if paint.tool == .scrub { return "Scrub" }
        return paint.stencil == nil ? "Spray" : "Stamp"
    }

    /// Spray or Scrub, next to the big button.
    private var toolToggle: some View {
        VStack(spacing: 6) {
            toolButton(.spray, "Spray") {
                Image(systemName: "paintbrush.pointed.fill")
                    .font(.system(size: 19, weight: .bold))
            }
            toolButton(.scrub, "Scrub") {
                SpongeIcon()
                    .fill(style: FillStyle(eoFill: true))
                    .frame(width: 26, height: 22)
            }
        }
        .padding(5)
        .background(Theme.ink.opacity(0.72), in: Capsule())
        .animation(.spring(duration: 0.25), value: paint.tool)
    }

    private func toolButton<Icon: View>(_ tool: PaintSession.Tool, _ name: String, @ViewBuilder icon: () -> Icon) -> some View {
        let picked = paint.tool == tool
        return Button {
            paint.tool = tool
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            icon()
                .foregroundStyle(picked ? Theme.ink : Theme.primary)
                .frame(width: 46, height: 46)
                .background(Theme.primary.opacity(picked ? 1 : 0), in: Circle())
        }
        .accessibilityLabel(name)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

/// A kitchen sponge: a rounded block with a few holes. Fill with eoFill so the holes show.
private struct SpongeIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var path = Path(roundedRect: rect.insetBy(dx: 0, dy: h * 0.12), cornerRadius: w * 0.2)
        let holes: [(x: CGFloat, y: CGFloat, r: CGFloat)] = [
            (0.28, 0.38, 0.09), (0.6, 0.33, 0.065), (0.48, 0.64, 0.1), (0.78, 0.62, 0.06),
        ]
        for hole in holes {
            let r = hole.r * w
            path.addEllipse(in: CGRect(x: rect.minX + hole.x * w - r, y: rect.minY + hole.y * h - r, width: 2 * r, height: 2 * r))
        }
        return path
    }
}

private struct SprayButton: View {
    let label: String
    let pressing: Bool
    let enabled: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(Theme.primary)
                .shadow(color: Theme.primary.opacity(pressing ? 0.9 : 0.4), radius: pressing ? 24 : 10)
            Circle()
                .stroke(.white, lineWidth: 4)
                .padding(5)
            Text(label)
                .font(Theme.display(22))
                .foregroundStyle(Theme.ink)
        }
        .frame(width: 96, height: 96)
        .scaleEffect(pressing ? 0.9 : 1)
        .opacity(enabled ? 1 : 0.55)
        .animation(.spring(duration: 0.2), value: pressing)
        .accessibilityLabel(label == "Stamp" ? "Stamp the logo" : "Hold to \(label.lowercased())")
        .accessibilityAddTraits(.isButton)
    }
}

private struct Crosshair: View {
    let color: Color

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.9), lineWidth: 2).frame(width: 30, height: 30)
            Circle().fill(color).frame(width: 7, height: 7)
        }
        .shadow(color: .black.opacity(0.3), radius: 2)
    }
}

private struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.body(16, .bold))
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18).padding(.vertical, 11)
            .background(Theme.primary, in: Capsule())
            .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
    }
}

private struct CoachCard: View {
    let showSolo: Bool
    let onSolo: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "qrcode.viewfinder")
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(Theme.primary)
                .symbolEffect(.pulse, options: .repeating)
            Text("Point at the pink QR")
                .font(Theme.display(28))
                .foregroundStyle(Theme.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
            Text("Find the code taped up in the room and hold your phone about a metre from it. Every phone paints in the same space.")
                .font(Theme.body(15))
                .foregroundStyle(.white.opacity(0.9))
                .multilineTextAlignment(.center)
            if showSolo {
                Button("Can't find it? Paint solo", action: onSolo)
                    .font(Theme.body(14, .semibold))
                    .foregroundStyle(Theme.primary)
                    .underline()
                    .padding(.top, 4)
            }
        }
        .padding(24)
        .frame(maxWidth: 360)
        .background(Theme.ink.opacity(0.82), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

struct ARPaintView: UIViewRepresentable {
    let paint: PaintSession

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView(frame: .zero)
        paint.attach(view)
        return view
    }

    func updateUIView(_ view: ARSCNView, context: Context) {}
}

#Preview {
    ContentView()
}
