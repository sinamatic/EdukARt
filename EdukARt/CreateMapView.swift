//
//  CreateMapView.swift
//  EdukARt-Rebuild
//
//  Provides the user interface for creating a new map.
//

import SwiftUI
import SwiftUIJoystick
import simd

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
    @Environment(\.openURL) private var openURL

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
    @State private var showsItemInfo = true
    @State private var isPlacingTreeTrigger = false
    @State private var selectedRoadPointIndex: Int?
    @State private var selectedMapObjectID: UUID?
    @State private var isMovingSelection = false
    @State private var previewCoins: [GameCoin] = []
    
    // AprilTag geometry is frozen when Step 1 is completed.
    // Steps 2 and 3 no longer depend on live measurements.
    @State private var frozenAprilTags:
        [StoredAprilTag] = []

    @State private var frozenReferenceTagID:
        Int?

    @State private var localizationResetID:
        Int = 0
    @State private var isMapLocalized = false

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
        creationStep == .itemsObstacles ? 170 : (creationStep == .drawRoad ? 205 : 116)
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

            return !isPlacingTreeTrigger
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let mapSize = creationStep != .createMap
                ? CompactMinimapLayout.size(for: geometry.size.width)
                : geometry.size.width
            let mapCenterX = creationStep != .createMap
                ? geometry.size.width - mapSize / 2 - CompactMinimapLayout.trailingInset
                : geometry.size.width / 2
            let mapCenterY = creationStep != .createMap
                ? 160 + mapSize / 2
                : geometry.size.height / 2
            let mapRightX = mapCenterX + mapSize / 2
            let mapTopY = mapCenterY - mapSize / 2

            ZStack {
                backgroundView
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()

                MapScanDimOverlay(openingSize: mapSize)
                .opacity(creationStep == .createMap && editingMap == nil ? 1 : 0)

                if editingMap == nil || isMapLocalized {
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
                            selectedRawPointIndex: selectedRoadPointIndex,
                            isMovingRawPoint: isMovingSelection && selectedRoadPointIndex != nil,
                            selectedMapObjectID: selectedMapObjectID,
                            onSelectRawPoint: { index in
                                if creationStep == .drawRoad { selectRoadPoint(index) }
                            },
                            onSelectMapObject: { id in
                                if creationStep == .itemsObstacles { selectMapObject(id) }
                            },
                        
                            mapObjects:
                                    $placedMapObjects,

                            allowsObjectPlacement:
                                    creationStep == .itemsObstacles && !isPlacingTreeTrigger,

                            backgroundColor:
                                .black.opacity(0.55),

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
                
                    if creationStep == .drawRoad || creationStep == .itemsObstacles {
                        roadPlacementIndicator
                            .position(x: geometry.size.width / 2, y: geometry.size.height * 0.62 - 44)
                            .allowsHitTesting(false)
                        if creationStep == .drawRoad && course.rawPoints.isEmpty {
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
                        mapRightX: mapRightX,
                        mapTopY: mapTopY,
                        mapCenterY: creationStep == .createMap ? mapCenterY : geometry.size.height / 2,
                        screenWidth: geometry.size.width
                    )
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .zIndex(2)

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

                    if creationStep == .itemsObstacles {
                        itemPalette(in: geometry.size, top: mapTopY)
                        if showsItemInfo && itemInfoType != nil {
                            itemInfoView
                                .frame(width: max(100, mapCenterX - mapSize / 2 - 112),
                                       height: mapSize, alignment: .top)
                                .position(x: (104 + mapCenterX - mapSize / 2 - 8) / 2,
                                          y: mapCenterY)
                        }
                    }
                }

                if let editingMap, !isMapLocalized {
                    MapLocalizationScreen(map: editingMap)
                        .allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea()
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
            creationStep.subtitle(referenceTagID: mapBuilder.referenceTagID)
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
                    editingMap.trackPoints,
                rawTrackPoints: editingMap.rawTrackPoints
            )

            frozenAprilTags =
                editingMap.aprilTags

            frozenReferenceTagID =
                editingMap.referenceTagID

            placedMapObjects =
                editingMap.mapObjects
            refreshPreviewCoins()
            isMapLocalized = false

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
        .accessibilityLabel("Aim here and tap to place")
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
                requiredReferenceTagID: frozenReferenceTagID ?? editingMap?.referenceTagID ?? 0,
                onReferenceTagLocalized: { isMapLocalized = true },
                roadCourse: course,
                isRoadCaptureActive: creationStep == .drawRoad
                    && (editingMap == nil || isMapLocalized),
                roadTapBottomInset: footerHeight - 5,
                creationMapObjects: creationStep == .itemsObstacles
                    && (editingMap == nil || isMapLocalized)
                    ? placedMapObjects : nil,
                creationCoins: creationStep == .itemsObstacles
                    && (editingMap == nil || isMapLocalized)
                    ? previewCoins : nil,
                selectedCreationMapObjectID: creationStep == .itemsObstacles
                    ? selectedMapObjectID : nil,
                selectedPlacementType: editingMap == nil || isMapLocalized
                    ? activePlacementType : nil,
                isMovingSelection: isMovingSelection,
                onPlaceMapObject: { point in
                    placeSelectedObject(at: point)
                },
                onTapMapPoint: handleMapTap,
                onLongPressMapPoint: { point in
                    if creationStep == .drawRoad {
                        selectRoadPoint(at: point)
                    } else {
                        selectMapObject(at: point)
                    }
                },
                selectedRoadPointIndex: selectedRoadPointIndex
            )
        }
    }

    private func stepControls(
        mapRightX: CGFloat,
        mapTopY: CGFloat,
        mapCenterY: CGFloat,
        screenWidth: CGFloat
    ) -> some View {
        ZStack {
            if creationStep == .createMap,
               let nextStep = creationStep.nextStep, canContinue {
                stepArrow(
                    systemName: "chevron.right.circle.fill",
                    targetStep: nextStep
                )
                .position(
                    x: min(mapRightX + 84, screenWidth - 36),
                    y: mapCenterY
                )
            }

            if creationStep == .createMap {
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

        clearEditSelection()

        // Leaving Step 1 freezes the AprilTag geometry.
        if creationStep == .createMap,
           targetStep == .drawRoad {
            freezeAprilTagMap()
            localizationResetID += 1
        }
        if creationStep == .drawRoad,
           targetStep == .itemsObstacles {
            if course.rawPoints.count >= 2 {
                course.finishDrawing()
            }
            refreshPreviewCoins()
        }

        if creationStep == .itemsObstacles && targetStep != .itemsObstacles
            && isPlacingTreeTrigger {
            if let id = placedMapObjects.last?.id {
                MapObjectPlacement.remove(id: id, from: &placedMapObjects)
            }
            isPlacingTreeTrigger = false
        }
        creationStep = targetStep
    }
    
    private func refreshPreviewCoins() {
        previewCoins = GameController.generateCoins(
            from: course.storedTrackPoints(),
            mapObjects: placedMapObjects
        )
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
            let hadWater = placedMapObjects.contains(where: { $0.type == .water })
            placedMapObjects.removeAll()
            if hadWater { refreshPreviewCoins() }
            isPlacingTreeTrigger = false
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


        MapObjectPlacement.remove(id: lastObject.id, from: &placedMapObjects)
        if lastObject.type == .water { refreshPreviewCoins() }
        clearEditSelection()
        if isPlacingTreeTrigger {
            isPlacingTreeTrigger = false
        }
    }

    private var footerView: some View {
        VStack(spacing: 14) {
            if creationStep != .itemsObstacles || isMovingSelection || isPlacingTreeTrigger {
                Text(footerMessage)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }

            if selectedRoadPointIndex != nil || selectedMapObjectID != nil {
                selectionControls
            }

            if creationStep == .drawRoad || creationStep == .itemsObstacles {
                historyControls
            }

            HStack(spacing: 12) {
                if let previousStep = creationStep.previousStep,
                   (isEditingExistingMap == false || creationStep != .drawRoad) {
                    stepArrow(
                        systemName: "chevron.left.circle.fill",
                        targetStep: previousStep
                    )
                    .frame(width: 44)
                }

                Button(creationStep.primaryButtonTitle) {
                    guard canContinue else { return }

                    if creationStep == .itemsObstacles {
                        if isEditingExistingMap {
                            saveMap()
                        } else {
                            showNameDialog = true
                        }
                    } else if creationStep == .drawRoad {
                        changeStep(to: .itemsObstacles)
                    } else if let nextStep = creationStep.nextStep {
                        changeStep(to: nextStep)
                    }
                }
                .buttonStyle(MapMenuButtonStyle(color: Color("BrandGreen")))
                .disabled(canContinue == false)
                .opacity(canContinue ? 1 : 0.45)
            }
        }
    }

    private var footerMessage: String {
        switch creationStep {
        case .createMap:
            return creationStep.footerText(tagCount: mapBuilder.mapPoints.count)
        case .drawRoad:
            return isMovingSelection
                ? "Tap the new position for the road point"
                : "\(course.rawPoints.count) road points placed"
        case .itemsObstacles:
            if isMovingSelection { return "Tap the new position for the item" }
            if isPlacingTreeTrigger {
                return selectedMapObjectType == .tree
                    ? "Place trigger for tree" : "Select Tree to place its trigger"
            }
            return ""
        }
    }

    private var historyControls: some View {
        VStack(spacing: 8) {
            HStack {
                Button("Undo") {
                    if creationStep == .drawRoad {
                        course.undoLastRawPoint()
                    } else {
                        undoLastItemsStepAction()
                    }
                    clearEditSelection()
                }
                .disabled(creationStep == .drawRoad
                    ? course.rawPoints.isEmpty : !canUndoItemsStepAction)
                Button("Reset") {
                    resetCurrentStep()
                    clearEditSelection()
                }
            }
            .buttonStyle(.bordered)
            .tint(.white)
        }
    }

    private var selectionControls: some View {
        HStack {
            Button(isMovingSelection ? "Tap destination" : "Move") {
                isMovingSelection = true
            }
            .disabled(isMovingSelection)
            if creationStep == .drawRoad {
                Button("Delete", role: .destructive) {
                    if let index = selectedRoadPointIndex {
                        guard course.removeRawPoint(at: index) else { return }
                    }
                    clearEditSelection()
                }
                Button("Cancel") { clearEditSelection() }
            } else if creationStep == .itemsObstacles {
                Button("Delete", role: .destructive) {
                    if let id = selectedMapObjectID {
                        deleteMapObject(id: id)
                    }
                    clearEditSelection()
                }
                .tint(.red)
                Button("Cancel") { clearEditSelection() }
            }
        }
        .buttonStyle(.borderedProminent)
        .tint(Color("BrandGreen"))
        .foregroundStyle(.white)
    }

    private var activePlacementType: MapObjectType? {
        guard creationStep == .itemsObstacles else { return nil }
        if isMovingSelection, let id = selectedMapObjectID {
            return placedMapObjects.first(where: { $0.id == id })?.type
        }
        return selectedMapObjectType.map { isPlacingTreeTrigger ? .treeTrigger : $0 }
    }

    private func clearEditSelection() {
        selectedRoadPointIndex = nil
        selectedMapObjectID = nil
        isMovingSelection = false
    }

    private func selectRoadPoint(_ index: Int) {
        guard course.rawPoints.indices.contains(index) else { return }
        selectedRoadPointIndex = index
        selectedMapObjectID = nil
        isMovingSelection = false
    }

    private func selectRoadPoint(at point: SIMD2<Float>?) {
        guard creationStep == .drawRoad, let point,
              let index = course.rawPoints.indices.min(by: {
                  simd_distance(course.rawPoints[$0], point)
                      < simd_distance(course.rawPoints[$1], point)
              }), simd_distance(course.rawPoints[index], point) < 0.12
        else { return }
        selectRoadPoint(index)
    }

    private func selectMapObject(_ id: UUID) {
        guard placedMapObjects.contains(where: { $0.id == id }) else { return }
        selectedMapObjectID = id
        selectedRoadPointIndex = nil
        selectedMapObjectType = nil
        isMovingSelection = false
    }

    private func deleteMapObject(id: UUID) {
        guard let type = MapObjectPlacement.remove(id: id, from: &placedMapObjects)
        else { return }
        if type == .water { refreshPreviewCoins() }
        if type == .tree { isPlacingTreeTrigger = false }
    }

    private func handleMapTap(_ tappedPoint: SIMD2<Float>?) -> Bool {
        guard let point = tappedPoint else { return isMovingSelection }
        if isMovingSelection {
            if let index = selectedRoadPointIndex {
                guard course.moveRawPoint(at: index, to: point) else { return true }
            } else if let id = selectedMapObjectID,
                      let index = placedMapObjects.firstIndex(where: { $0.id == id }) {
                let destination = placedMapObjects[index].type == .treeTrigger
                    ? course.nearestTrackPoint(to: point) ?? point : point
                placedMapObjects[index].x = destination.x
                placedMapObjects[index].z = destination.y
                if placedMapObjects[index].type == .water { refreshPreviewCoins() }
            }
            isMovingSelection = false
            return true
        }

        if creationStep == .drawRoad {
            if selectedRoadPointIndex != nil {
                clearEditSelection()
                return true
            }
        } else if creationStep == .itemsObstacles && selectedMapObjectID != nil {
            clearEditSelection()
            return true
        }
        return false
    }

    private func selectMapObject(at point: SIMD2<Float>?) {
        guard creationStep == .itemsObstacles, let point,
              let object = placedMapObjects.min(by: {
                  simd_distance(SIMD2($0.x, $0.z), point)
                      < simd_distance(SIMD2($1.x, $1.z), point)
              }), simd_distance(SIMD2(object.x, object.z), point) < 0.25
        else { return }
        selectMapObject(object.id)
    }

    private func placeSelectedObject(at point: SIMD2<Float>) {
        guard creationStep == .itemsObstacles,
              let selectedMapObjectType else { return }
        if selectedMapObjectType == .tree {
            let type: MapObjectType = isPlacingTreeTrigger ? .treeTrigger : .tree
            MapObjectPlacement.add(type, at: point, to: &placedMapObjects)
            isPlacingTreeTrigger.toggle()
            return
        }
        MapObjectPlacement.add(selectedMapObjectType, at: point, to: &placedMapObjects)
        if selectedMapObjectType == .water { refreshPreviewCoins() }
    }

    private var itemInfoType: MapObjectType? {
        if isPlacingTreeTrigger { return .treeTrigger }
        if let selectedMapObjectType { return selectedMapObjectType }
        guard let id = selectedMapObjectID else { return nil }
        return placedMapObjects.first(where: { $0.id == id })?.type
    }

    private var itemInfoView: some View {
        VStack(spacing: 4) {
            Text(itemInfoType?.name ?? "")
                .font(.caption.bold())
                .foregroundStyle(.white)
            Text(itemInfoText)
                .mapMenuSubtitleStyle()
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .stroke(.white.opacity(0.7), lineWidth: 1)
        }
    }

    private var itemInfoText: String {
        switch itemInfoType {
        case .itembox: "Collect for a 20-second time bonus."
        case .eggs: "Collect eggs and deliver them to repair damage."
        case .eggCup: "Deliver eggs here to repair damage."
        case .shit: "Triggers a messy obstacle effect."
        case .tree: "Cross its road trigger to make the tree appear."
        case .water: "Swim in short strokes to move forward."
        case .rock: "A solid obstacle to steer around."
        case .oil: "Spins the kart once in a full circle."
        case .treeTrigger: "Cross this trigger to make the tree appear."
        case nil: ""
        }
    }

    private func itemPalette(in size: CGSize, top: CGFloat) -> some View {
        let height = max(80, size.height - top - 126)

        return objectPaletteView
            .frame(width: 84, height: height)
            .position(x: 50, y: top + height / 2)
    }

    private var objectPaletteView: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 4) {
                ScrollView(.vertical, showsIndicators: true) {
                    paletteSection(title: "Items", options: items + obstacles)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2)
                }

                Button {
                    withAnimation { proxy.scrollTo("suggest-item", anchor: .bottom) }
                } label: {
                    Image(systemName: "chevron.down")
                        .frame(width: 70, height: 28)
                        .background(Color.black.opacity(0.55), in: Capsule())
                }
                .accessibilityLabel("Scroll items down")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
        }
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

            HStack(spacing: 4) {
                Text(title)
                    .font(.headline.bold())
                    .foregroundStyle(.white.opacity(0.75))
                Button {
                    showsItemInfo.toggle()
                } label: {
                    Image(systemName: showsItemInfo ? "info.circle.fill" : "info.circle")
                        .font(.title3)
                        .foregroundStyle(.white)
                }
                .accessibilityLabel(showsItemInfo ? "Hide item info" : "Show item info")
            }


            VStack(spacing: 10) {

                ForEach(
                    options,
                    id:
                        \.self
                ) { type in

                    objectTile(
                        type:
                            type
                    )
                    .id(type)
                }

                Button {
                    var email = URLComponents()
                    email.scheme = "mailto"
                    email.path = "hello@sinamatic.de"
                    email.queryItems = [
                        URLQueryItem(name: "subject", value: "EdukARt - Item Vorschlag"),
                        URLQueryItem(name: "body", value: "Hi Sina, Ich hab eine Idee für ein Item: ")
                    ]
                    if let url = email.url {
                        openURL(url)
                    }
                } label: {
                    Text("suggest item")
                        .font(.caption2.bold())
                        .multilineTextAlignment(.center)
                        .frame(width: 70, height: 66)
                        .background(Color.black.opacity(0.55))
                        .overlay {
                            RoundedRectangle(cornerRadius: 18)
                                .stroke(Color.white.opacity(0.7), lineWidth: 1)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                }
                .id("suggest-item")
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
                            26
                    )
                )
                .frame(
                    height:
                        31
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
                70,

            height:
                66
        )
        .background(
            Color.black.opacity(
                0.55
            )
        )
        .overlay {

            RoundedRectangle(
                cornerRadius:
                    18
            )
            .stroke(
                selectedMapObjectType == type ? Color("BrandGreen") : Color.white.opacity(0.7),
                lineWidth: selectedMapObjectType == type ? 5 : 1
            )
        }
        .clipShape(
            RoundedRectangle(
                cornerRadius:
                    18
            )
        )

        .onTapGesture {
            clearEditSelection()
            if selectedMapObjectType == type {
                selectedMapObjectType = nil
            } else if !isPlacingTreeTrigger || type == .tree {
                selectedMapObjectType = type
            }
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

                rawTrackPoints:
                    course.storedRawPoints(),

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
            "Items"
        }
    }

    func subtitle(referenceTagID: Int?) -> Text {
        switch self {
        case .createMap:
            referenceTagID == nil
            ? Text("Scan the first AprilTag carefully: the red reference tag is where the map must be placed when the game starts.")
            : Text("The red reference tag anchors the map in the game. Continue scanning the remaining AprilTags.")
        case .drawRoad:
            Text("Scan the reference AprilTag again to localize, then tap to place road points. Tap and hold a road point to edit it.")
        case .itemsObstacles:
            Text("Select an item below, aim at the floor and tap to place it. Tap and hold an item to edit it. Tap ")
                + Text(Image(systemName: "info.circle"))
                + Text(" for hints.")
        }
    }

    var primaryButtonTitle: String {
        switch self {
        case .createMap:
            "Next: Create Road"
        case .drawRoad:
            "Next: Place Items"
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
