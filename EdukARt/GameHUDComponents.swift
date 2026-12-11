import SwiftUI
import SwiftUIJoystick

enum CompactMinimapLayout {
    static func size(for screenWidth: CGFloat) -> CGFloat {
        min(144, screenWidth * 0.38) * 0.8
    }

    static let trailingInset: CGFloat = 20
}

struct GameARMenu: View {
    @Binding var isOpen: Bool
    @Environment(\.displayScale) private var displayScale
    let isSimulationVisible: Bool
    let isLiveSyncEnabled: Bool
    let canPlaceOnStart: Bool
    let canShowAR: Bool
    let canPlayGhost: Bool
    let isExample: Bool
    let topInset: CGFloat
    let onPlaceOnStart: () -> Void
    let onSync: () -> Void
    let onToggleLiveSync: () -> Void
    let onToggleAR: () -> Void
    let onPlayGhost: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isOpen.toggle()
                }
            } label: {
                Image(systemName: "arkit")
                    .font(.title3.weight(.bold))
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("AR Menu")
            }
            .buttonStyle(RobotStatusIconButtonStyle(isEnabled: isOpen))

            if isOpen {
                VStack(alignment: .leading, spacing: 10) {
                    Button(action: onPlaceOnStart) {
                        row(icon: "scope", title: "Place on Start")
                    }
                    .disabled(!canPlaceOnStart)

                    Button(action: onSync) {
                        row(icon: "arrow.triangle.2.circlepath", title: "Sync")
                    }
                    .disabled(isExample)

                    Button(action: onToggleLiveSync) {
                        row(
                            icon: "dot.radiowaves.left.and.right",
                            title: "Live Sync",
                            statusIcon: isLiveSyncEnabled ? "checkmark.circle.fill" : "xmark.circle.fill",
                            statusColor: isLiveSyncEnabled ? .green : .red
                        )
                    }
                    .disabled(isExample)

                    Button(action: onToggleAR) {
                        row(
                            icon: isSimulationVisible ? "eye.slash" : "arkit",
                            title: isSimulationVisible ? "Hide AR" : "Show AR"
                        )
                    }
                    .disabled(!canShowAR)

                    if let onPlayGhost {
                        Button(action: onPlayGhost) {
                            row(icon: "play.circle", title: "Best Ghost")
                        }
                        .disabled(!canPlayGhost)
                    }

                    if isExample {
                        Text("Sync and Live Sync require AprilTags")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.7))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .font(.caption.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.top, 12)
                .padding(.bottom, 9)
                .background(.black.opacity(0.68))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(.white, lineWidth: 1 / displayScale)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .buttonStyle(.plain)
        .padding(.top, topInset)
        .padding(.leading, 21)
    }

    private func row(
        icon: String,
        title: String,
        statusIcon: String? = nil,
        statusColor: Color = .white
    ) -> some View {
        HStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: icon)
                    .frame(width: 28, height: 22)
                if let statusIcon {
                    Image(systemName: statusIcon)
                        .foregroundStyle(statusColor)
                        .font(.caption2)
                        .offset(x: 8, y: -4)
                }
            }
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(width: 124, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct GameMinimapPanel: View {
    @Environment(\.displayScale) private var displayScale
    let map: GameMap?
    let robotPose: RobotPose?
    let simulationPose: RobotPose?
    let runtimeMapObjects: [PlacedMapObject]?
    let shitDots: [ShitDot]
    let isLocalized: Bool
    let coinCount: String?
    let speedPercent: Int?
    let healthPercent: Int?

    var body: some View {
        GeometryReader { geometry in
            let compactSize = CompactMinimapLayout.size(for: geometry.size.width)
            VStack(alignment: .trailing, spacing: 6) {
                if let map {
                    StoredGameMapView(
                        map: map,
                        robotPose: robotPose,
                        simulationPose: simulationPose,
                        runtimeMapObjects: runtimeMapObjects,
                        shitDots: shitDots
                    )
                    .frame(width: isLocalized ? compactSize : 360, height: isLocalized ? compactSize : 360)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(.black.opacity(0.5))
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(.white, lineWidth: 1 / displayScale)
                        Text("No AprilTags")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                    }
                    .frame(width: compactSize, height: compactSize)
                }

                if let coinCount {
                    HStack(spacing: 5) {
                        Text("🪙")
                            .font(.title3)
                            .overlay {
                                Color.yellow.opacity(0.3)
                                    .mask(Text("🪙").font(.title3))
                            }
                            .accessibilityHidden(true)
                        Text(coinCount)
                            .font(.caption.bold())
                    }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.55))
                        .clipShape(Capsule())
                }

                if let speedPercent, let healthPercent {
                    VStack(alignment: .trailing, spacing: 6) {
                        statBadge(icon: "speedometer", value: "\(speedPercent)%")
                        statBadge(icon: "heart.fill", value: "\(healthPercent)%")
                    }
                }
            }
            .frame(
                maxWidth: .infinity,
                maxHeight: .infinity,
                alignment: isLocalized ? .topTrailing : .bottom
            )
            .padding(.trailing, isLocalized ? CompactMinimapLayout.trailingInset : 0)
            .padding(.bottom, isLocalized ? 0 : 40)
            .animation(.easeInOut(duration: 0.45), value: isLocalized)
            .allowsHitTesting(false)
        }
    }

    private func statBadge(icon: String, value: String) -> some View {
        HStack(spacing: 5) {
            Text(value)
                .font(.caption.bold())
            Image(systemName: icon)
                .font(.title3)
                .frame(width: 22)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.black.opacity(0.55))
        .clipShape(Capsule())
    }
}

struct MapScanDimOverlay: View {
    let openingSize: CGFloat

    var body: some View {
        GeometryReader { geometry in
            Path { path in
                path.addRect(CGRect(origin: .zero, size: geometry.size))
                let opening = CGRect(
                    x: (geometry.size.width - openingSize) / 2,
                    y: (geometry.size.height - openingSize) / 2,
                    width: openingSize,
                    height: openingSize
                )
                path.addPath(RoundedRectangle(cornerRadius: 18).path(in: opening))
            }
            .fill(.black.opacity(0.5), style: FillStyle(eoFill: true))
        }
        .allowsHitTesting(false)
    }
}


struct MapLocalizationScreen: View {
    let map: GameMap
    var robotPose: RobotPose? = nil
    var simulationPose: RobotPose? = nil
    var runtimeMapObjects: [PlacedMapObject]? = nil
    var shitDots: [ShitDot] = []

    var body: some View {
        GeometryReader { geometry in
            let mapSize = min(geometry.size.width, geometry.size.height)

            ZStack {
                MapScanDimOverlay(openingSize: mapSize)

                StoredGameMapView(
                    map: map,
                    robotPose: robotPose,
                    simulationPose: simulationPose,
                    runtimeMapObjects: runtimeMapObjects,
                    shitDots: shitDots,
                    backgroundColor: .clear
                )
                .frame(width: mapSize, height: mapSize)
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)

                VStack(spacing: 20) {
                    Text("Localize Map")
                        .mapMenuTitleStyle()
                    Text("Scan Red reference tag for a few seconds. The red tag anchors your map.")
                        .mapMenuSubtitleStyle()
                        .frame(maxWidth: 340)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 70)
            }
        }
        .ignoresSafeArea()
    }
}

struct GameJoystickControls: View {
    @ObservedObject var joystickMonitor: JoystickMonitor
    @ObservedObject var turnJoystickMonitor: JoystickMonitor
    let controller: RobotController
    let isEnabled: Bool

    var body: some View {
        JoystickView(
            joystickMonitor: joystickMonitor,
            turnJoystickMonitor: turnJoystickMonitor,
            width: 180,
            shape: .circle,
            spreadsControls: DeviceLayout.isPad
        )
        .frame(maxWidth: .infinity)
        .onChange(of: joystickMonitor.xyPoint) { _, point in
            guard isEnabled else { return }
            updateTranslation(point)
        }
        .onChange(of: turnJoystickMonitor.xyPoint) { _, point in
            guard isEnabled else { return }
            updateRotation(point)
        }
        .onDisappear {
            controller.stopJoystick()
            controller.stopMechanumRotation()
        }
    }

    private func updateTranslation(_ point: CGPoint) {
        let x: Float = Float(point.x) / 180
        let y: Float = Float(point.y) / 180
        controller.updateJoystickInput(x: x, y: y)
    }

    private func updateRotation(_ point: CGPoint) {
        let x: Float = Float(point.x) / 120
        controller.updateMechanumRotationInput(x: x)
    }
}

struct GameStatusBar: View {
    let timeText: String

    var body: some View {
        Text(timeText)
            .font(.headline.monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.black.opacity(0.62))
            .clipShape(Capsule())
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
    }
}
