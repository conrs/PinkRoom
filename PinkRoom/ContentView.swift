import ARKit
import SwiftUI

struct ContentView: View {
    @StateObject private var paint = PaintSession()
    @StateObject private var stencils = StencilStore()
    @State private var showSoloOption = false
    @State private var editingName = false
    @State private var draftName = ""
    @State private var pressing = false

    var body: some View {
        ZStack {
            ARPaintView(paint: paint)
                .ignoresSafeArea()
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { paint.touchPoint = $0.location }
                        .onEnded { _ in paint.touchPoint = nil }
                )

            if paint.locked {
                ZStack {
                    if let stencil = paint.stencil {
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
                } else if let hint = paint.trackingHint, paint.locked {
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
            Text("Unofficial")
                .font(Theme.body(12, .bold))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Theme.primary, in: Capsule())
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

            SprayButton(label: paint.stencil == nil ? "Spray" : "Stamp", pressing: pressing, enabled: paint.locked)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            if !pressing {
                                pressing = true
                                paint.buttonDown = true
                            }
                        }
                        .onEnded { _ in
                            pressing = false
                            paint.buttonDown = false
                        }
                )
        }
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
        .accessibilityLabel(label == "Spray" ? "Hold to spray" : "Stamp the logo")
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
