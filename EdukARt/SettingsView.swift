//
//  SettingsView.swift
//  EdukARt-Rebuild
//
//  Created by Sina Steinmüller on 20.08.26.
//

import SwiftUI

struct SettingsView: View {
    @ObservedObject var controller: RobotController
    @ObservedObject private var store = RobotConfigurationStore.shared
    @State private var showingAddRobot = false
    @State private var newRobotName = ""
    @State private var newRobotKind: RobotKind = .ros
    @State private var robotToRename: RobotProfile?
    @State private var renamedRobotName = ""
    @State private var showingDeleteConfirmation = false
    @State private var deleteError: String?
    @State private var robotSelectionExpanded = false
    @State private var generalSizeExpanded = false

    private var sortedProfiles: [RobotProfile] {
        store.profiles.sorted {
            if $0.useCount != $1.useCount { return $0.useCount > $1.useCount }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    var body: some View {
        Group {
            if !controller.hasSelectedRobot {
                VStack(spacing: 0) {
                    robotSelection
                    dimensionsSettings
                    Text("No physical robot selected. AR Eduard will appear automatically in the game.")
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(20)
                    Spacer()
                }
            } else if controller.activeRobot.kind == .cyberbrick {
                GeometryReader { available in
                    ScrollView {
                        VStack(spacing: 0) {
                            robotSelectionSection
                            dimensionsSettings
                            CyberbrickConfigurationView(controller: controller, availableWidth: available.size.width) {
                                showingDeleteConfirmation = true
                            }
                                .id(controller.activeRobot.id)
                        }
                    }
                }
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        robotSelectionSection
                        dimensionsSettings
                        RobotConfigurationView(controller: controller) {
                            showingDeleteConfirmation = true
                        }
                        .id(controller.activeRobot.id)
                    }
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Settings")
        .sheet(isPresented: $showingAddRobot) {
            NavigationStack {
                Form {
                    TextField("Robot name", text: $newRobotName)
                    Picker("Robot type", selection: $newRobotKind) {
                        ForEach(RobotKind.allCases, id: \.self) { kind in
                            Text(kind.rawValue).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .navigationTitle("Add new robot")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showingAddRobot = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") {
                            let name = newRobotName.trimmingCharacters(in: .whitespacesAndNewlines)
                            let profile = store.addProfile(name: name, kind: newRobotKind)
                            controller.selectRobot(profile)
                            showingAddRobot = false
                        }
                        .disabled(newRobotName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .sheet(item: $robotToRename) { robot in
            NavigationStack {
                Form {
                    TextField("Robot name", text: $renamedRobotName)
                }
                .navigationTitle("Rename Robot")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { robotToRename = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            store.renameProfile(robot.id, to: renamedRobotName)
                            controller.selectRobot(store.activeProfile)
                            robotToRename = nil
                        }
                        .disabled(renamedRobotName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .confirmationDialog("Delete \(store.activeProfile.name)?",
                            isPresented: $showingDeleteConfirmation, titleVisibility: .visible) {
            Button("Delete Robot", role: .destructive) {
                let id = store.activeProfile.id
                do {
                    try store.deleteProfile(id)
                    controller.selectRobot(store.activeProfile)
                } catch {
                    deleteError = error.localizedDescription
                }
            }
        } message: {
            Text("This robot and its settings will be deleted permanently.")
        }
        .alert("Robot could not be deleted", isPresented: Binding(
            get: { deleteError != nil },
            set: { if !$0 { deleteError = nil } }
        )) {
            Button("OK") { deleteError = nil }
        } message: {
            Text(deleteError ?? "")
        }
    }

    private var dimensionsSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation { generalSizeExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "ruler")
                    Text("General").font(.subheadline.weight(.bold))
                    Spacer()
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(generalSizeExpanded ? 0 : -90))
                }
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)

            if generalSizeExpanded {
                VStack(spacing: 8) {
                    Text("Width (mm)")
                        .font(.caption)
                        .foregroundStyle(.white)
                    dimensionField("Width (mm)", \.widthCM)
                        .frame(width: 90)
                    horizontalSizeBar
                        .frame(height: 14)
                    Image(controller.hasSelectedRobot && controller.activeRobot.kind == .ros
                          ? "EduardTop" : "CyberbrickEduardTop")
                        .resizable()
                        .aspectRatio(795.22 / (controller.hasSelectedRobot && controller.activeRobot.kind == .ros
                                                  ? 737.28 : 733.93), contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .overlay(alignment: .leading) {
                            verticalSizeBar
                                .frame(width: 14)
                                .offset(x: -20)
                        }
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Length (mm)")
                                .font(.caption)
                                .foregroundStyle(.white)
                            dimensionField("Length (mm)", \.lengthCM)
                                .frame(width: 90)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("Height (mm)")
                                .font(.caption)
                                .foregroundStyle(.white)
                            dimensionField("Height (mm)", \.heightCM)
                                .frame(width: 90)
                        }
                    }
                }
                .frame(maxWidth: 300)
                .frame(maxWidth: .infinity)

                if controller.hasSelectedRobot && controller.activeRobot.kind == .cyberbrick {
                    cyberbrickAprilTagSettings
                } else if controller.hasSelectedRobot && controller.activeRobot.kind == .ros {
                    eduardAprilTagSettings
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var cyberbrickAprilTagSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider().overlay(.white.opacity(0.25))
            HStack {
                Text("April Tag Size (Black) (mm)")
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                TextField("mm", value: Binding(
                    get: { store.activeProfile.cyberbrickSettings.aprilTagBlackEdgeMM },
                    set: { width in
                        guard width.isFinite && width > 0 else { return }
                        store.updateActiveCyberbrickConfiguration { $0.aprilTagBlackEdgeMM = width }
                    }
                ), format: .number)
                .keyboardType(.decimalPad)
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
            }
            HStack {
                Text("April Tag Number")
                    .foregroundStyle(.white)
                Spacer()
                TextField("Number", value: Binding(
                    get: { store.activeProfile.cyberbrickSettings.aprilTagID },
                    set: { id in
                        store.updateActiveCyberbrickConfiguration { $0.aprilTagID = max(0, id) }
                    }
                ), format: .number)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
            }
            HStack {
                Text("April Tag Rotation (°)")
                    .foregroundStyle(.white)
                Spacer()
                TextField("Degrees", value: Binding(
                    get: { store.activeProfile.cyberbrickSettings.aprilTagRotationDegrees },
                    set: { degrees in
                        guard degrees.isFinite else { return }
                        store.updateActiveCyberbrickConfiguration { $0.aprilTagRotationDegrees = degrees }
                    }
                ), format: .number)
                .keyboardType(.numbersAndPunctuation)
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
            }
            Text("April Tag Position")
                .foregroundStyle(.white)
            Picker("April Tag Position", selection: Binding(
                get: { store.activeProfile.cyberbrickSettings.aprilTagPosition },
                set: { position in
                    store.updateActiveCyberbrickConfiguration { $0.aprilTagPosition = position }
                }
            )) {
                Text("Front").tag(AprilTagPosition.front)
                Text("Back").tag(AprilTagPosition.back)
            }
            .pickerStyle(.segmented)
        }
        .font(.subheadline)
    }

    private var eduardAprilTagSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider().overlay(.white.opacity(0.25))
            HStack {
                Text("April Tag Size (Black) (mm)")
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                TextField("mm", value: Binding(
                    get: { store.activeProfile.rosAprilTagBlackEdgeMM },
                    set: { width in
                        guard width.isFinite && width > 0 else { return }
                        store.updateActiveProfile { $0.rosAprilTagBlackEdgeMM = width }
                    }
                ), format: .number)
                .keyboardType(.decimalPad)
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
            }
            HStack {
                Text("April Tag Number")
                    .foregroundStyle(.white)
                Spacer()
                TextField("Number", value: Binding(
                    get: { store.activeProfile.rosAprilTagID },
                    set: { id in
                        store.updateActiveProfile { $0.rosAprilTagID = max(0, id) }
                    }
                ), format: .number)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
            }
            HStack {
                Text("April Tag Rotation (°)")
                    .foregroundStyle(.white)
                Spacer()
                TextField("Degrees", value: Binding(
                    get: { store.activeProfile.rosAprilTagRotationDegrees },
                    set: { degrees in
                        guard degrees.isFinite else { return }
                        store.updateActiveProfile { $0.rosAprilTagRotationDegrees = degrees }
                    }
                ), format: .number)
                .keyboardType(.numbersAndPunctuation)
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
            }
            Text("April Tag Position")
                .foregroundStyle(.white)
            Picker("April Tag Position", selection: Binding(
                get: { store.activeProfile.rosAprilTagPosition },
                set: { position in
                    store.updateActiveProfile { $0.rosAprilTagPosition = position }
                }
            )) {
                Text("Front").tag(AprilTagPosition.front)
                Text("Back").tag(AprilTagPosition.back)
            }
            .pickerStyle(.segmented)
        }
        .font(.subheadline)
    }

    private var horizontalSizeBar: some View {
        GeometryReader { geometry in
            Path { path in
                let middle = geometry.size.height / 2
                path.move(to: CGPoint(x: 0, y: middle))
                path.addLine(to: CGPoint(x: geometry.size.width, y: middle))
                path.move(to: CGPoint(x: 0, y: 0))
                path.addLine(to: CGPoint(x: 0, y: geometry.size.height))
                path.move(to: CGPoint(x: geometry.size.width, y: 0))
                path.addLine(to: CGPoint(x: geometry.size.width, y: geometry.size.height))
            }
            .stroke(Color("BrandGreen"), lineWidth: 2)
        }
    }

    private var verticalSizeBar: some View {
        GeometryReader { geometry in
            Path { path in
                let middle = geometry.size.width / 2
                path.move(to: CGPoint(x: middle, y: 0))
                path.addLine(to: CGPoint(x: middle, y: geometry.size.height))
                path.move(to: CGPoint(x: 0, y: 0))
                path.addLine(to: CGPoint(x: geometry.size.width, y: 0))
                path.move(to: CGPoint(x: 0, y: geometry.size.height))
                path.addLine(to: CGPoint(x: geometry.size.width, y: geometry.size.height))
            }
            .stroke(Color("BrandGreen"), lineWidth: 2)
        }
    }

    private func dimensionField(
        _ title: String,
        _ keyPath: WritableKeyPath<RobotDimensions, Double>
    ) -> some View {
        TextField(title, value: Binding(
            get: { store.activeDimensions[keyPath: keyPath] * 10 },
            set: { value in
                guard value.isFinite && value > 0 else { return }
                store.updateActiveDimensions { $0[keyPath: keyPath] = value / 10 }
            }
        ), format: .number)
        .keyboardType(.decimalPad)
        .textFieldStyle(.roundedBorder)
    }

    private var robotSelection: some View { robotSelectionView() }

    private var robotSelectionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation { robotSelectionExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.stack.3d.up")
                    Text("Select Robot").font(.subheadline.weight(.bold))
                    Spacer()
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(robotSelectionExpanded ? 0 : -90))
                }
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)

            if robotSelectionExpanded {
                robotSelectionView(showTitle: false)
            }
        }
        .padding(14)
        .background(.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    private func robotSelectionView(showTitle: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if showTitle {
                Text("Select Robot")
                    .font(.headline)
                    .foregroundStyle(.white)
            }

            ScrollView(.horizontal, showsIndicators: sortedProfiles.count > 2) {
                HStack(spacing: 8) {
                    Button {
                        controller.deselectRobot()
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "arkit")
                            Text("No Robot").lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(!controller.hasSelectedRobot ? Color("BrandGreen") : .white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(!controller.hasSelectedRobot ? Color("BrandGreen") : .white.opacity(0.25), lineWidth: 2)
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(width: 100)
                    ForEach(sortedProfiles) { robot in
                        robotButton(robot).frame(width: 100)
                    }
                }
            }

            Button {
                newRobotName = ""
                newRobotKind = .ros
                showingAddRobot = true
            } label: {
                Label("Add new robot", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(10)
                    .background(Color("BrandGreen"))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .foregroundStyle(.white)

            if controller.hasSelectedRobot {
                Text("Robot Wi-Fi name (SSID)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.68))
                TextField("e.g. Eduard_Green", text: Binding(
                    get: { controller.activeRobot.wifiSSID },
                    set: { controller.updateSelectedRobotWiFiSSID($0) }
                ))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                if let ssid = controller.currentWiFiSSID {
                    Text("Connected Wi-Fi: \(ssid)")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.68))
                }
                Text("A matching Wi-Fi name selects this robot automatically. This requires Precise Location permission. Leave blank for manual selection.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.68))

                Text("Drive Mode")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.68))

                Picker("Drive Mode", selection: Binding(
                    get: { controller.driveMode },
                    set: { controller.setDriveMode($0) }
                )) {
                    ForEach(RobotDriveMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
        .padding(.horizontal, showTitle ? 20 : 0)
        .padding(.vertical, 4)
    }

    private func robotButton(_ robot: RobotProfile) -> some View {
        Button {
            controller.selectRobot(robot)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: robot.kind == .ros ? "car.side.fill" : "cpu.fill")
                Text(robot.name).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(controller.hasSelectedRobot && controller.activeRobot.id == robot.id ? Color("BrandGreen") : .white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(controller.hasSelectedRobot && controller.activeRobot.id == robot.id ? Color("BrandGreen") : .white.opacity(0.25), lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Rename Robot", systemImage: "pencil") {
                renamedRobotName = robot.name
                robotToRename = robot
            }
        }
    }
}

struct ScoresView: View {

    @ObservedObject var gameMapStore:
        GameMapStore

    var body: some View {

        ZStack {

            Color.black
                .ignoresSafeArea()

            ScrollView {

                VStack(
                    alignment:
                        .leading,

                    spacing:
                        18
                ) {

                    Text(
                        "Scores"
                    )
                    .font(
                        .largeTitle.bold()
                    )
                    .foregroundStyle(
                        .white
                    )

                    if gameMapStore.maps.isEmpty {

                        Text(
                            "No maps available"
                        )
                        .foregroundStyle(
                            .white.opacity(
                                0.7
                            )
                        )

                    } else {

                        ForEach(
                            gameMapStore.maps
                        ) { map in

                            VStack(
                                alignment:
                                    .leading,

                                spacing:
                                    10
                            ) {

                                Text(
                                    map.name
                                )
                                .font(
                                    .headline
                                )
                                .foregroundStyle(
                                    .white
                                )

                                LeaderboardResultsView(
                                    results:
                                        LeaderboardStore.load(for: map.id)
                                )
                            }
                        }
                    }
                }
                .padding(
                    24
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }


}


#Preview {

    NavigationStack {

        SettingsView(controller: RobotController())
    }
}
