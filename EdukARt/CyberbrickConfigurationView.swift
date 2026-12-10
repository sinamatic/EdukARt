import SwiftUI

struct CyberbrickConfigurationView: View {
    @ObservedObject var controller: RobotController
    let availableWidth: CGFloat
    let onDelete: () -> Void

    @ObservedObject private var store = RobotConfigurationStore.shared
    private var robot: CyberbrickRobot { controller.cyberbrickRobot }
    @State private var selectedWheel: WheelPoint?
    @State private var selectedLight: LightPoint?
    @State private var wheelDirection = false
    @State private var pendingPort: String?
    @State private var isTesting = false
    @State private var wheelStatus = ""
    @State private var lightStatus = ""
    @State private var saveStatus = ""
    @State private var isSaving = false
    @State private var connectionExpanded = false
    @State private var cameraExpanded = false
    @State private var frontLightsExpanded = false
    @State private var eduardTopExpanded = true
    @State private var backLightsExpanded = false

    private struct WheelPoint: Identifiable {
        let id: String
        let name: String
        let x: CGFloat
        let y: CGFloat
    }

    private let wheels = [
        WheelPoint(id: "front-left-wheel", name: "Front left wheel", x: 0.085, y: 0.23),
        WheelPoint(id: "front-right-wheel", name: "Front right wheel", x: 0.915, y: 0.23),
        WheelPoint(id: "back-left-wheel", name: "Back left wheel", x: 0.085, y: 0.80),
        WheelPoint(id: "back-right-wheel", name: "Back right wheel", x: 0.915, y: 0.80)
    ]

    private let testOrder = ["front-right-wheel", "back-right-wheel",
                             "back-left-wheel", "front-left-wheel"]

    private struct LightPoint: Identifiable {
        let id: String
        let number: Int
        let name: String
        let x: CGFloat
        let y: CGFloat
        let defaultColor: Int
    }

    private let colors: [(name: String, color: Color)] = [
        ("Cool white", Color(red: 0.78, green: 0.91, blue: 1)),
        ("Red", .red), ("Orange", .orange), ("Yellow", .yellow),
        ("Green", .green), ("Teal", Color(red: 0, green: 0.5, blue: 0.4)),
        ("Blue", .blue), ("Purple", .purple)
    ]

    private let frontLights = [
        LightPoint(id: "front-outer-left", number: 2, name: "Left front light · outer LED",
                   x: 322.32 / 881.52, y: 158.65 / 356.54, defaultColor: 0),
        LightPoint(id: "front-inner-left", number: 1, name: "Left front light · inner LED",
                   x: 368.53 / 881.52, y: 158.65 / 356.54, defaultColor: 0),
        LightPoint(id: "front-inner-right", number: 8, name: "Right front light · inner LED",
                   x: 514.10 / 881.52, y: 159.85 / 356.54, defaultColor: 0),
        LightPoint(id: "front-outer-right", number: 7, name: "Right front light · outer LED",
                   x: 560.31 / 881.52, y: 159.84 / 356.54, defaultColor: 0)
    ]

    private let backLights = [
        LightPoint(id: "back-outer-left", number: 6, name: "Left back light · outer LED",
                   x: 279.30 / 881.52, y: 159.79 / 356.54, defaultColor: 1),
        LightPoint(id: "back-inner-left", number: 5, name: "Left back light · inner LED",
                   x: 326.16 / 881.52, y: 159.79 / 356.54, defaultColor: 1),
        LightPoint(id: "back-inner-right", number: 4, name: "Right back light · inner LED",
                   x: 556.00 / 881.52, y: 164.39 / 356.54, defaultColor: 1),
        LightPoint(id: "back-outer-right", number: 3, name: "Right back light · outer LED",
                   x: 602.86 / 881.52, y: 164.39 / 356.54, defaultColor: 1)
    ]

    private var configuredWheelCount: Int { store.activeProfile.cyberbrickSettings.wheelAssignments.count }

    private let wheelPorts = ["S1", "S2", "S3", "S4"]

    var body: some View {
        let scale = min(max((availableWidth - 68) / 795.22, 0.1), 420 / 795.22)

        VStack(alignment: .leading, spacing: 16) {
            Text("Cyberbrick configuration")
                .font(.title2.bold())
                .foregroundStyle(.white)

            expandableSection("Connection", systemImage: "gearshape", isExpanded: $connectionExpanded) {
                Text("Connect your device to the robot's Wi-Fi network.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))

                TextField("Cyberbrick IP", text: Binding(
                    get: { store.activeProfile.cyberbrickSettings.host },
                    set: { host in
                        store.updateActiveCyberbrickConfiguration { $0.host = host }
                        controller.refreshCyberbrickConfiguration()
                    }
                ))
                .keyboardType(.numbersAndPunctuation)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
            }

            expandableSection("Camera", systemImage: "camera", isExpanded: $cameraExpanded) {
                CameraPreviewView()
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            expandableSection("Front Lights", systemImage: "lightbulb", isExpanded: $frontLightsExpanded) {
                Text("Configure Lights makes every LED on the robot glow in a different color. Tap the numbered LEDs in the illustration and choose the color you see at each position.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))

                Button("Configure Lights", action: startLightTest)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(10)
                    .background(Color("BrandGreen"), in: RoundedRectangle(cornerRadius: 8))
                    .disabled(isTesting)

                if !lightStatus.isEmpty {
                    Text(lightStatus).font(.caption).foregroundStyle(.white.opacity(0.75))
                }

                lightDiagram(image: "CyberbrickFrontLights", width: 795.22 * scale,
                             height: 795.22 * scale * 356.54 / 881.52,
                             points: frontLights)
            }

            expandableSection("Eduard Top", systemImage: "steeringwheel", isExpanded: $eduardTopExpanded) {
                Text("Select Wheel 1–4 to spin that port. The currently assigned wheel stays highlighted. Tap the wheel that actually moves to assign it or change its direction. Lift the robot before testing.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))

                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2), spacing: 8) {
                    ForEach(wheelPorts, id: \.self) { port in
                        wheelPortButton(port)
                    }
                }

                topDiagram(width: 795.22 * scale, height: 733.93 * scale)
                if configuredWheelCount == 4 {
                    Button("Test Config", action: testConfiguration)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(10)
                        .background(Color("BrandGreen"), in: RoundedRectangle(cornerRadius: 8))
                        .disabled(isTesting)
                }

                Button("Reset wheel assignments", action: resetWheelAssignments)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))

                if !wheelStatus.isEmpty {
                    Text(wheelStatus).font(.caption).foregroundStyle(.white.opacity(0.75))
                }
            }

            expandableSection("Back Lights", systemImage: "lightbulb", isExpanded: $backLightsExpanded) {
                lightDiagram(image: "CyberbrickBackLights", width: 795.22 * scale,
                             height: 795.22 * scale * 356.54 / 881.52,
                             points: backLights)
            }

            Button("Save Configuration", action: saveConfiguration)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(10)
                .background(Color("BrandGreen"), in: RoundedRectangle(cornerRadius: 8))
                .disabled(isSaving)

            if !saveStatus.isEmpty {
                Text(saveStatus)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
            }

            Button("Delete Robot", role: .destructive, action: onDelete)
                .frame(maxWidth: .infinity)
                .disabled(store.profiles.count <= 1)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: store.activeProfile) { _, _ in
            if !isSaving { saveStatus = "" }
        }
        .sheet(item: $selectedLight) { point in
            lightColorSheet(for: point)
                .presentationDetents([.height(330)])
        }
        .sheet(item: $selectedWheel) { wheel in
            wheelSheet(for: wheel)
                .presentationDetents([.height(420)])
        }
    }

    private func expandableSection<Content: View>(
        _ title: String,
        systemImage: String,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation { isExpanded.wrappedValue.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: systemImage)
                    Text(title).font(.subheadline.weight(.bold))
                    Spacer()
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isExpanded.wrappedValue ? 0 : -90))
                }
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)

            if isExpanded.wrappedValue {
                VStack(alignment: .leading, spacing: 12, content: content)
            }
        }
        .padding(14)
        .background(.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func lightDiagram(image: String, width: CGFloat, height: CGFloat,
                              points: [LightPoint]) -> some View {
        Image(image)
            .resizable()
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .onTapGesture { location in
                selectLight(at: location, in: CGSize(width: width, height: height), points: points)
            }
            .accessibilityRepresentation {
                ForEach(points) { point in
                    Button("LED \(point.number), \(point.name)") {
                        selectedLight = point
                    }
                }
            }
            .frame(maxWidth: .infinity)
    }

    private func selectLight(at location: CGPoint, in size: CGSize, points: [LightPoint]) {
        func distanceSquared(to point: LightPoint) -> CGFloat {
            let dx = location.x - point.x * size.width
            let dy = location.y - point.y * size.height
            return dx * dx + dy * dy
        }
        guard let nearest = points.min(by: { distanceSquared(to: $0) < distanceSquared(to: $1) }),
              distanceSquared(to: nearest) <= 24 * 24 else { return }
        selectedLight = nearest
    }

    private var highlightedWheelID: String? {
        selectedWheel?.id ?? pendingPort.flatMap { store.activeProfile.cyberbrickSettings.wheelAssignments[$0] }
    }

    private func wheelPortButton(_ port: String) -> some View {
        let wheelID = store.activeProfile.cyberbrickSettings.wheelAssignments[port]
        let wheelName = wheels.first(where: { $0.id == wheelID })?.name ?? "Not assigned"
        let number = port.dropFirst()
        return Button {
            pendingPort = port
            selectedWheel = nil
            spinWheel(port: port, reverse: wheelID.flatMap { store.activeProfile.cyberbrickSettings.reversedWheels[$0] } ?? false)
        } label: {
            VStack(spacing: 4) {
                Text("Wheel \(number)").font(.subheadline.weight(.bold))
                Text(wheelName)
                    .font(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(pendingPort == port ? Color("BrandGreen") : .white.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(isTesting)
    }

    private func topDiagram(width: CGFloat, height: CGFloat) -> some View {
        GeometryReader { geometry in
            ZStack {
                Image("CyberbrickEduardTop")
                    .resizable()
                    .frame(width: geometry.size.width, height: geometry.size.height)

                if let highlightedWheel = wheels.first(where: { $0.id == highlightedWheelID }) {
                    Path { path in
                        path.addRect(CGRect(origin: .zero, size: geometry.size))
                        path.addRect(wheelBounds(highlightedWheel, in: geometry.size))
                    }
                    .fill(.black.opacity(0.75), style: FillStyle(eoFill: true))
                    .allowsHitTesting(false)
                }

                ForEach(wheels) { wheel in
                    wheelHitArea(wheel, in: geometry.size)
                        .position(x: wheel.x * geometry.size.width,
                                  y: wheel.y * geometry.size.height)
                }
            }
        }
        .frame(width: width, height: height)
        .frame(maxWidth: .infinity)
    }

    private func wheelBounds(_ wheel: WheelPoint, in size: CGSize) -> CGRect {
        let width = 135 / 795.22 * size.width
        let height = 235 / 733.93 * size.height
        return CGRect(x: wheel.x * size.width - width / 2,
                      y: wheel.y * size.height - height / 2,
                      width: width, height: height)
    }

    private func wheelHitArea(_ wheel: WheelPoint, in size: CGSize) -> some View {
        let bounds = wheelBounds(wheel, in: size)
        let assigned = store.activeProfile.cyberbrickSettings.wheelAssignments.values.contains(wheel.id)
        let reversed = store.activeProfile.cyberbrickSettings.reversedWheels[wheel.id] ?? false
        return Button {
            wheelDirection = reversed
            selectedWheel = wheel
        } label: {
            ZStack {
                Color.clear
                if assigned {
                    Image(systemName: reversed ? "arrow.down" : "arrow.up")
                        .font(.caption.bold())
                        .foregroundStyle(Color("BrandGreen"))
                }
            }
            .frame(width: bounds.width, height: bounds.height)
            .contentShape(Rectangle())
            .overlay {
                if highlightedWheelID == wheel.id {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color("BrandGreen"), lineWidth: 2)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(wheel.name)
    }

    private func lightColorSheet(for point: LightPoint) -> some View {
        let selectedIndex = store.activeProfile.cyberbrickSettings.lightColors[point.id] ?? point.defaultColor
        return VStack(alignment: .leading, spacing: 18) {
            Text("LED \(point.number)")
                .font(.title2.bold())
            Text(point.name)
                .font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 18) {
                ForEach(colors.indices, id: \.self) { index in
                    Button {
                        store.updateActiveCyberbrickConfiguration { $0.lightColors[point.id] = index }
                        selectedLight = nil
                    } label: {
                        VStack(spacing: 5) {
                            Circle()
                                .fill(colors[index].color)
                                .frame(width: 32, height: 32)
                                .overlay(Circle().stroke(index == selectedIndex ? Color("BrandGreen") : .clear,
                                                         lineWidth: 3))
                            Text(colors[index].name)
                                .font(.caption)
                                .foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.ignoresSafeArea())
    }

    /// Asks the robot to light every LED in a different palette color
    /// (LED 0 = color 0, LED 1 = color 1, …). The user then matches each
    /// position in the diagram to the color seen on the robot; the robot
    /// works out which physical LED sits where when the config is saved.
    private func startLightTest() {
        isTesting = true
        lightStatus = "Sending light test …"
        Task {
            do {
                let reply = try await robot.request(
                    ["kind": "configure", "lights": "test"])
                guard reply["ok"] as? Bool == true else {
                    throw RobotConfigurationError(reply["error"] as? String ?? "The robot rejected the light test.")
                }
                store.updateActiveCyberbrickConfiguration { $0.lightColors.removeAll() }
                lightStatus = "Every LED on the robot now has its own color. Tap the corresponding numbered LED in the illustration and choose the color you see there."
            } catch {
                lightStatus = error.localizedDescription
            }
            isTesting = false
        }
    }

    /// Saves the profile in the app and sends the assignment to the robot,
    /// which stores it in robot_config.json.
    private func saveConfiguration() {
        let profile = store.activeProfile.cyberbrickSettings
        if !profile.wheelAssignments.isEmpty {
            let ports = Set(profile.wheelAssignments.keys)
            let wheels = Set(profile.wheelAssignments.values)
            guard ports == Set(["S1", "S2", "S3", "S4"]),
                  wheels == Set(["front-left-wheel", "front-right-wheel",
                                 "back-left-wheel", "back-right-wheel"]) else {
                saveStatus = "Assign all four wheels before saving. Use Configure Wheels Again if needed."
                return
            }
        }
        store.saveActiveProfile()
        isSaving = true
        saveStatus = "Saving on the robot …"
        Task {
            do {
                let reply = try await robot.request([
                    "kind": "save_config",
                    "wheelAssignments": profile.wheelAssignments,
                    "reversedWheels": profile.reversedWheels,
                    "lightColors": profile.lightColors
                ])
                if reply["ok"] as? Bool == true {
                    let wheels = reply["wheels"] as? Int ?? 0
                    let lights = reply["lights"] as? Int ?? 0
                    saveStatus = "Saved in the app and on the robot (\(wheels) wheels, \(lights) lights)."
                } else {
                    saveStatus = "Saved in the app only. Robot: \(reply["error"] as? String ?? "not saved")."
                }
            } catch {
                saveStatus = "Saved in the app only. \(error.localizedDescription)"
            }
            isSaving = false
        }
    }

    private func wheelSheet(for wheel: WheelPoint) -> some View {
        let assignedPort = store.activeProfile.cyberbrickSettings.wheelAssignments.first(where: { $0.value == wheel.id })?.key
        let port = pendingPort ?? assignedPort
        let isCurrentAssignment = port != nil && assignedPort == port
        return VStack(alignment: .leading, spacing: 18) {
            Text("Wheel \(port.flatMap { Int($0.dropFirst()) } ?? configuredWheelCount + 1)")
                .font(.title2.bold())
            Text(wheel.name)
                .font(.headline)
            if let port {
                Text("Physical port \(port)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                Text("Tap Configure Wheel first to identify the moving wheel.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }
            Picker("Direction", selection: $wheelDirection) {
                Text("Forward").tag(false)
                Text("Backward").tag(true)
            }
            .pickerStyle(.segmented)
            Button("Spin Wheel") {
                if let port { spinWheel(port: port, reverse: wheelDirection) }
            }
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(10)
            .background(Color("BrandGreen"), in: RoundedRectangle(cornerRadius: 8))
            .disabled(port == nil || isTesting)

            Button(isCurrentAssignment ? "Save Direction" : "Assign Wheel") {
                guard let port else { return }
                store.updateActiveCyberbrickConfiguration { profile in
                    let conflictingPorts = profile.wheelAssignments
                        .filter { $0.key != port && $0.value == wheel.id }
                        .map(\.key)
                    for conflictingPort in conflictingPorts {
                        profile.wheelAssignments.removeValue(forKey: conflictingPort)
                    }
                    if let previousWheel = profile.wheelAssignments[port], previousWheel != wheel.id {
                        profile.reversedWheels.removeValue(forKey: previousWheel)
                    }
                    profile.wheelAssignments[port] = wheel.id
                    profile.reversedWheels[wheel.id] = wheelDirection
                }
                pendingPort = nil
                selectedWheel = nil
                wheelStatus = "\(wheel.name) assigned to Wheel \(port.dropFirst()). Save Configuration to send it to the robot."
            }
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(10)
            .background(Color("BrandGreen"), in: RoundedRectangle(cornerRadius: 8))
            .disabled(port == nil)

            if isCurrentAssignment, let port {
                Button("Remove Assignment", role: .destructive) {
                    store.updateActiveCyberbrickConfiguration { profile in
                        profile.wheelAssignments.removeValue(forKey: port)
                        profile.reversedWheels.removeValue(forKey: wheel.id)
                    }
                    pendingPort = port
                    selectedWheel = nil
                    wheelStatus = "Wheel \(port.dropFirst()) assignment removed. Select the correct wheel."
                }
                .frame(maxWidth: .infinity)
            }

            Button("Cancel") { selectedWheel = nil }
                .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.ignoresSafeArea())
    }

    private func resetWheelAssignments() {
        store.updateActiveCyberbrickConfiguration {
            $0.wheelAssignments.removeAll()
            $0.reversedWheels.removeAll()
        }
        pendingPort = nil
        selectedWheel = nil
        wheelStatus = ""
    }

    private func spinWheel(port: String, reverse: Bool) {
        isTesting = true
        Task {
            do {
                try await robot.sendWheel(
                    port: port, reverse: reverse)
                wheelStatus = "Spin signal sent to \(port)."
            } catch {
                wheelStatus = error.localizedDescription
            }
            isTesting = false
        }
    }

    private func testConfiguration() {
        let profile = store.activeProfile.cyberbrickSettings
        isTesting = true
        Task {
            do {
                for wheelID in testOrder {
                    guard let port = profile.wheelAssignments.first(where: { $0.value == wheelID })?.key else {
                        throw RobotConfigurationError("Assign all four wheels first.")
                    }
                    let name = wheels.first(where: { $0.id == wheelID })?.name ?? wheelID
                    wheelStatus = "Testing \(name) …"
                    try await robot.sendWheel(
                        port: port, reverse: profile.reversedWheels[wheelID] ?? false)
                    try await Task.sleep(nanoseconds: 1_300_000_000)
                }
                wheelStatus = "Wheel test complete."
            } catch {
                wheelStatus = error.localizedDescription
            }
            isTesting = false
        }
    }
}
