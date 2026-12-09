//
//  CreateMapView.swift
//  EdukARt-Rebuild
//
//  Provides the user interface for creating a new map.
//

import SwiftUI
import SwiftUIJoystick

struct CreateMapView: View {

    @ObservedObject var eduardModelStore: EduardModelStore
    @ObservedObject var controller: RobotController
    @ObservedObject var mapBuilder: AprilTagMapBuilder
    @ObservedObject var gameMapStore: GameMapStore
    let editingMap:
        GameMap?

    init(
        eduardModelStore: EduardModelStore,
        controller: RobotController,
        mapBuilder: AprilTagMapBuilder,
        gameMapStore: GameMapStore,
        editingMap: GameMap? = nil
    ) {

        self.eduardModelStore =
            eduardModelStore

        self.controller =
            controller

        self.mapBuilder =
            mapBuilder

        self.gameMapStore =
            gameMapStore

        self.editingMap =
            editingMap
    }

    @Environment(\.dismiss) private var dismiss

    @StateObject private var joystickMonitor = JoystickMonitor()
    @StateObject private var turnJoystickMonitor = JoystickMonitor()
    @StateObject private var course = Course()
    @StateObject private var gameController =
        GameController(
            map:
                GameMap(
                    name:
                        "Mapping",

                    referenceTagID:
                        0,

                    aprilTags:
                        []
                )
        )
    
    @State private var placedMapObjects: [PlacedMapObject] = []
    @State private var selectedMapObjectType: MapObjectType?
    @State private var previewCoins: [GameCoin] = []
    
    // AprilTag geometry is frozen when Step 1 is completed.
    // Steps 2 and 3 no longer depend on live measurements.
    @State private var frozenAprilTags:
        [StoredAprilTag] = []

    @State private var frozenReferenceTagID:
        Int?

    @State private var localizationResetID:
        Int = 0

    @State private var creationStep = CreationStep.createMap
    @State private var mapName = ""
    @State private var showNameDialog = false
    @State private var hasConfiguredInitialState = false

    private let items:
        [MapObjectType] = [
            .itembox,
            .eggs,
            .eggCup,
            .shit
        ]

    private let obstacles:
        [MapObjectType] = [
            .tree,
            .water,
            .rock,
            .oil
        ]

    private var footerHeight: CGFloat {
        creationStep == .itemsObstacles ? 250 : (creationStep == .drawRoad ? 170 : 116)
    }

    private var showsCamera: Bool {
        showNameDialog == false
    }

    private var isEditingExistingMap: Bool {
        editingMap != nil
    }

    private var canContinue: Bool {

        switch creationStep {

        case .createMap:

            return
                mapBuilder.referenceTagID != nil
                && mapBuilder.mapPoints.isEmpty == false


        case .drawRoad:

            return course.rawPoints.count >= 2 || course.trackPoints.count >= 2


        case .itemsObstacles:

            return true
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let mapSize = creationStep != .createMap
                ? min(144, geometry.size.width * 0.38)
                : geometry.size.width
            let mapCenterX = creationStep != .createMap
                ? geometry.size.width - mapSize / 2 - 20
                : geometry.size.width / 2
            let mapCenterY = creationStep != .createMap
                ? 160 + mapSize / 2
                : geometry.size.height / 2
            let mapLeftX = mapCenterX - mapSize / 2
            let mapRightX = mapCenterX + mapSize / 2
            let mapTopY = mapCenterY - mapSize / 2

            ZStack {
                backgroundView
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()

                VStack(spacing: 0) {
                    Color.black.opacity(0.5)
                    Color.clear.frame(height: mapSize)
                    Color.black.opacity(0.5)
                }
                .allowsHitTesting(false)
                .opacity(creationStep == .createMap ? 1 : 0)

                if creationStep == .createMap {

                    // ----------------------------------------------
                    // STEP 1
                    // Live AprilTag measurement preview
                    // ----------------------------------------------

                    AprilTagMapView(
                        mapBuilder:
                            mapBuilder,

                        course:
                            course,

                        mapWidthFactor:
                            1.0,

                        mapAlignment:
                            .center,

                        showsClearCourseButton:
                            false,

                        allowsCourseDrawing:
                            false,

                        backgroundColor:
                            .clear
                    )
                    .frame(
                        width:
                            mapSize,

                        height:
                            mapSize
                    )
                    .position(
                        x:
                            mapCenterX,

                        y:
                            mapCenterY
                    )

                } else if let referenceTagID =
                    frozenReferenceTagID {

                    // ----------------------------------------------
                    // STEP 2 + STEP 3
                    // Frozen persistent map geometry
                    // ----------------------------------------------

                    GameMapView(
                        aprilTags:
                            frozenAprilTags,

                        referenceTagID:
                            referenceTagID,

                        course:
                            course,
                        
                        allowsCourseDrawing:
                                false,
                        showsRawTrackPoints:
                                creationStep == .drawRoad,
                        
                        mapObjects:
                                $placedMapObjects,

                        allowsObjectPlacement:
                                creationStep == .itemsObstacles,

                        backgroundColor:
                            creationStep == .drawRoad ? .black.opacity(0.55) : .clear,

                        borderColor:
                            .white.opacity(0.7),

                        borderLineWidth:
                            1
                    )
                    .frame(
                        width:
                            mapSize,

                        height:
                            mapSize
                    )
                    .position(
                        x:
                            mapCenterX,

                        y:
                            mapCenterY
                    )
                }
                
                if creationStep == .drawRoad {
                    roadPlacementIndicator
                        .position(x: geometry.size.width / 2, y: geometry.size.height * 0.62 - 44)
                        .allowsHitTesting(false)
                    if course.rawPoints.isEmpty {
                        Text("Tap anywhere on the screen to place road markers")
                            .font(.headline.bold())
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(width: max(160, geometry.size.width - 156))
                            .position(x: geometry.size.width / 2, y: geometry.size.height * 0.62 - 155)
                            .allowsHitTesting(false)
                    }
                }

                stepControls(
                    mapLeftX: mapLeftX,
                    mapRightX: mapRightX,
                    mapTopY: mapTopY,
                    mapCenterY: creationStep == .createMap ? mapCenterY : geometry.size.height / 2,
                    screenWidth: geometry.size.width,
                    screenHeight: geometry.size.height
                )

                VStack(spacing: 0) {
                    headerView
                        .frame(height: 190, alignment: .top)
                        .padding(.horizontal, 24)
                        .padding(.top, 38)

                    Spacer()

                    footerView
                        .frame(height: footerHeight, alignment: .bottom)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 62)
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
        }
        .ignoresSafeArea()
        .background(
            SwipeBackDisabler()
        )
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            configureInitialStateIfNeeded()
        }
        .alert("Course Name", isPresented: $showNameDialog) {
            TextField("Name", text: $mapName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { saveMap() }
                .disabled(mapName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("Enter a name for the new course.")
        }
    }

    private var headerView: some View {
        VStack(spacing: 12) {
            VStack(spacing: 2) {
                Text(creationStep.stepLabel)
                    .font(.headline.bold())
                    .foregroundStyle(.white.opacity(0.82))
                Text(creationStep.title)
                    .mapMenuTitleStyle()
            }
            Text(creationStep.subtitle(referenceTagID: mapBuilder.referenceTagID))
                .mapMenuSubtitleStyle()
                .lineLimit(4)
                .frame(height: 92, alignment: .top)
        }
    }


    private func configureInitialStateIfNeeded() {

        guard hasConfiguredInitialState == false
        else {
            return
        }


        hasConfiguredInitialState =
            true


        if let editingMap {

            mapBuilder.reset()

            course.load(
                storedTrackPoints:
                    editingMap.trackPoints
            )

            frozenAprilTags =
                editingMap.aprilTags

            frozenReferenceTagID =
                editingMap.referenceTagID

            placedMapObjects =
                editingMap.mapObjects
            previewCoins = GameController.generateCoins(from: editingMap.trackPoints)

            mapName =
                editingMap.name

            creationStep =
                .drawRoad

        } else {

            mapBuilder.reset()

            course.reset()

            frozenReferenceTagID =
                nil

            mapName =
                ""

            creationStep =
                .createMap

            placedMapObjects.removeAll()
        }
    }

    private var roadPlacementIndicator: some View {
        ZStack {
            Path { path in
                path.move(to: CGPoint(x: 22, y: 2))
                path.addLine(to: CGPoint(x: 22, y: 52))
            }
            .stroke(Color("BrandGreen"), style: StrokeStyle(lineWidth: 5, lineCap: .square))
            Path { path in
                path.move(to: CGPoint(x: 4, y: 48))
                path.addLine(to: CGPoint(x: 40, y: 48))
                path.addLine(to: CGPoint(x: 22, y: 70))
                path.closeSubpath()
            }
            .fill(Color("BrandGreen"))
        }
        .frame(width: 44, height: 72)
        .shadow(color: .black.opacity(0.8), radius: 5)
        .accessibilityLabel("Aim here and tap to place a road point")
    }

    private var backgroundView: some View {
        ZStack {
            CameraARView(
                eduardModelStore: eduardModelStore,
                joystickMonitor: joystickMonitor,
                turnJoystickMonitor: turnJoystickMonitor,
                mapBuilder: mapBuilder,
                controller: controller,
                gameController: gameController,
                gameMap: editingMap,
                localizationResetID: localizationResetID,
                requiredReferenceTagID: editingMap?.referenceTagID ?? 0,
                roadCourse: course,
                isRoadCaptureActive: creationStep == .drawRoad,
                roadTapBottomInset: footerHeight - 5,
                creationMapObjects: creationStep == .itemsObstacles ? placedMapObjects : nil,
                creationCoins: creationStep == .itemsObstacles ? previewCoins : nil,
                selectedPlacementType: creationStep == .itemsObstacles ? selectedMapObjectType : nil,
                onPlaceMapObject: { point in
                    placeSelectedObject(at: point)
                }
            )
            if !showsCamera {
                Image("Keyvisual")
                    .resizable()
                    .scaledToFill()
            }
        }
    }

    private func stepControls(
        mapLeftX: CGFloat,
        mapRightX: CGFloat,
        mapTopY: CGFloat,
        mapCenterY: CGFloat,
        screenWidth: CGFloat,
        screenHeight: CGFloat
    ) -> some View {
        ZStack {
            if let previousStep = creationStep.previousStep {
                if isEditingExistingMap == false
                    || creationStep != .drawRoad {

                    stepArrow(
                        systemName: "chevron.left.circle.fill",
                        targetStep: previousStep
                    )
                    .position(
                        x: creationStep == .drawRoad ? 36 : max(mapLeftX - 64, 36),
                        y: mapCenterY
                    )
                }
            }

            if let nextStep = creationStep.nextStep, canContinue {
                stepArrow(
                    systemName: "chevron.right.circle.fill",
                    targetStep: nextStep
                )
                .position(
                    x: creationStep == .drawRoad
                        ? screenWidth - 36
                        : min(mapRightX + 84, screenWidth - 36),
                    y: mapCenterY
                )
            }

            if creationStep != .drawRoad {
                Button("Reset") {
                    resetCurrentStep()
                }
                .buttonStyle(.bordered)
                .tint(.white)
                .position(
                    x: min(mapRightX - 34, screenWidth - 48),
                    y: max(mapTopY - 34, 44)
                )
            }

            if creationStep == .itemsObstacles {

                Button {

                    undoLastItemsStepAction()

                } label: {

                    Label(
                        "Undo",
                        systemImage:
                            "arrow.uturn.backward"
                    )
                }
                .buttonStyle(.bordered)
                .tint(.white)
                .disabled(canUndoItemsStepAction == false)
                .opacity(
                    canUndoItemsStepAction
                    ? 1
                    : 0.45
                )
                .position(
                    x:
                        min(
                            mapRightX - 120,
                            screenWidth - 128
                        ),
                    y:
                        max(
                            mapTopY - 34,
                            44
                        )
                )
            }
        }
    }

    private func stepArrow(
        systemName: String,
        targetStep: CreationStep
    ) -> some View {
        Button {

            changeStep(
                to:
                    targetStep
            )

        } label: {
            Image(systemName: systemName)
                .font(.largeTitle)
                .foregroundStyle(.white)
        }
    }
    
    // MARK: - Change Step

    private func changeStep(
        to targetStep: CreationStep
    ) {

        // Leaving Step 1 freezes the AprilTag geometry.
        if creationStep == .createMap,
           targetStep == .drawRoad {
            freezeAprilTagMap()
        }
        if creationStep == .drawRoad,
           targetStep == .itemsObstacles {
            if course.rawPoints.count >= 2 {
                course.finishDrawing()
            }
            previewCoins = GameController.generateCoins(from: course.storedTrackPoints())
        }

        creationStep = targetStep
    }
    
    // MARK: - Freeze AprilTag Map

    private func freezeAprilTagMap() {

        guard let referenceTagID =
            mapBuilder.referenceTagID
        else {
            return
        }


        frozenReferenceTagID =
            referenceTagID


        frozenAprilTags =
            mapBuilder.mapPoints.map { point in

                StoredAprilTag(
                    id:
                        point.id,

                    x:
                        point.x,

                    z:
                        point.z,

                    rotation:
                        point.rotation
                )
            }


        print(
            "# MAP FROZEN | Reference ID \(referenceTagID)"
        )
    }

    private func resetCurrentStep() {

        switch creationStep {

        case .createMap:

            mapBuilder.reset()

            course.reset()

            frozenAprilTags.removeAll()

            frozenReferenceTagID =
                nil

            localizationResetID += 1


        case .drawRoad:

            course.reset()
            previewCoins.removeAll()


        case .itemsObstacles:
            placedMapObjects.removeAll()
        }
    }


    private var canUndoItemsStepAction:
        Bool {

        placedMapObjects.isEmpty == false
    }


    private func undoLastItemsStepAction() {

        guard creationStep == .itemsObstacles
        else {
            return
        }


        guard let lastObject =
            placedMapObjects.last
        else {
            return
        }


        placedMapObjects.removeLast()

        if lastObject.type == .tree,
           placedMapObjects.last?.type == .treeTrigger {

            placedMapObjects.removeLast()
        }
    }

    private var footerView: some View {
        VStack(spacing: 14) {
            if creationStep == .itemsObstacles {
                objectPaletteView
            }

            Text(creationStep == .drawRoad
                 ? "\(course.rawPoints.count) road points placed"
                 : creationStep == .itemsObstacles
                    ? (selectedMapObjectType.map { "\($0.name) selected · Tap to place" }
                       ?? "Select an item, then tap to place")
                    : creationStep.footerText(tagCount: mapBuilder.mapPoints.count))
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))

            if creationStep == .drawRoad {
                roadControls
            }

            Button(creationStep.primaryButtonTitle) {
                guard canContinue else {
                    return
                }

                if creationStep == .itemsObstacles {
                    if isEditingExistingMap {

                        saveMap()

                    } else {

                        showNameDialog = true
                    }
                } else if creationStep == .drawRoad {
                    changeStep(to: .itemsObstacles)
                } else if let nextStep =
                    creationStep.nextStep {

                    changeStep(
                        to:
                            nextStep
                    )
                }
            }
            .buttonStyle(MapMenuButtonStyle(color: Color("BrandGreen")))
            .disabled(canContinue == false)
            .opacity(canContinue ? 1 : 0.45)
        }
    }

    private var roadControls: some View {
        VStack(spacing: 8) {
            HStack {
                Button("Undo") {
                    course.undoLastRawPoint()
                }
                .disabled(course.rawPoints.isEmpty)
                Button("Reset") {
                    resetCurrentStep()
                }
            }
            .buttonStyle(.bordered)
            .tint(.white)
        }
    }

    private func placeSelectedObject(at point: SIMD2<Float>) {
        guard creationStep == .itemsObstacles,
              let selectedMapObjectType,
              let referenceTagID = frozenReferenceTagID else { return }
        GameMapView(
            aprilTags: frozenAprilTags,
            referenceTagID: referenceTagID,
            course: course,
            mapObjects: $placedMapObjects,
            allowsObjectPlacement: true
        ).addObject(
            type: selectedMapObjectType,
            point: point,
            placeTreeAtPoint: true
        )
    }

    private var objectPaletteView: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 18) {
                paletteSection(title: "Items", options: items)
                paletteSection(title: "Obstacles", options: obstacles)
            }
            .padding(.horizontal, 2)
        }
        .frame(height: 118)
    }

    private func paletteSection(
        title: String,
        options: [MapObjectType]
    ) -> some View {

        VStack(
            alignment:
                .leading,
            spacing:
                8
        ) {

            Text(title)
                .font(.caption.bold())
                .foregroundStyle(
                    .white.opacity(0.75)
                )


            HStack(spacing: 10) {

                ForEach(
                    options,
                    id:
                        \.self
                ) { type in

                    objectTile(
                        type:
                            type
                    )
                }
            }
        }
    }

    private func objectTile(
        type: MapObjectType
    ) -> some View {

        return VStack(spacing: 6) {

            Text(type.symbol)
                .font(
                    .system(
                        size:
                            30
                    )
                )
                .frame(
                    height:
                        36
                )


            Text(type.name)
                .font(
                    .caption2.bold()
                )
                .foregroundStyle(
                    .white
                )
                .lineLimit(1)
                .minimumScaleFactor(
                    0.75
                )
        }
        .frame(
            width:
                82,

            height:
                78
        )
        .background(
            Color.black.opacity(
                0.55
            )
        )
        .overlay {

            RoundedRectangle(
                cornerRadius:
                    12
            )
            .stroke(
                selectedMapObjectType == type ? Color("BrandGreen") : Color.white.opacity(0.28),
                lineWidth: selectedMapObjectType == type ? 3 : 1
            )
        }
        .clipShape(
            RoundedRectangle(
                cornerRadius:
                    12
            )
        )

        .onTapGesture {
            selectedMapObjectType = type
        }
        .draggable(
            type.rawValue
        )
    }

    // MARK: - Save Map

    private func saveMap() {

        let name =
            mapName
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )


        guard name.isEmpty == false,
              let referenceTagID =
                frozenReferenceTagID
        else {
            return
        }


        let gameMap =
            GameMap(
                id:
                    editingMap?.id
                    ?? UUID(),

                name:
                    editingMap?.name
                    ?? name,

                createdAt:
                    editingMap?.createdAt
                    ?? Date(),

                referenceTagID:
                    referenceTagID,

                aprilTags:
                    frozenAprilTags,

                trackPoints:
                    course.storedTrackPoints(),

                mapObjects:
                           placedMapObjects
            )


        print(
            "# MAP SAVED | Reference ID \(referenceTagID) | Objects \(placedMapObjects.count)"
        )


        gameMapStore.save(
            gameMap
        )


        mapName =
            ""

        dismiss()
    }
}

private enum CreationStep {
    case createMap
    case drawRoad
    case itemsObstacles

    var previousStep: CreationStep? {
        switch self {
        case .createMap:
            nil
        case .drawRoad:
            .createMap
        case .itemsObstacles:
            .drawRoad
        }
    }

    var nextStep: CreationStep? {
        switch self {
        case .createMap:
            .drawRoad
        case .drawRoad:
            .itemsObstacles
        case .itemsObstacles:
            nil
        }
    }

    var stepLabel: String {
        switch self {
        case .createMap:
            "Step 1/3"
        case .drawRoad:
            "Step 2/3"
        case .itemsObstacles:
            "Step 3/3"
        }
    }

    var title: String {
        switch self {
        case .createMap:
            "Create Map"
        case .drawRoad:
            "Create Road"
        case .itemsObstacles:
            "Items / Obstacles"
        }
    }

    func subtitle(referenceTagID: Int?) -> String {
        switch self {
        case .createMap:
            referenceTagID == nil
            ? "Scan the first AprilTag carefully: the red reference tag is where the map must be placed when the game starts."
            : "The red reference tag anchors the map in the game. Continue scanning the remaining AprilTags."
        case .drawRoad:
            "Tap anywhere on the screen to place road points. The road will smooth itself when you're done."
        case .itemsObstacles:
            "Select an item below, aim at the floor and tap to place it."
        }
    }

    var primaryButtonTitle: String {
        switch self {
        case .createMap:
            "Next: Create Road"
        case .drawRoad:
            "Finish Road"
        case .itemsObstacles:
            "Save Course"
        }
    }

    func footerText(tagCount: Int) -> String {
        switch self {
        case .createMap:
            "\(tagCount) AprilTags mapped"
        case .drawRoad:
            "Create Road"
        case .itemsObstacles:
            "Items / Obstacles"
        }
    }
}
