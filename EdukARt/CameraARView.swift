//
//  CameraARView.swift
//  EdukARt-Rebuild
//
//  Created by Sina Steinmüller on 21.08.26.
//  CameraARView provides the RealityKit-based augmented reality environment
//  used during gameplay. It connects the SwiftUI game interface with an
//  ARKit world-tracking session and hosts the AR map and robot entities.
//
//  The Coordinator continuously receives AR frames and uses SwiftAprilTag
//  to detect AprilTags in the camera image. Detected tags are passed to
//  AprilTagLocalization, which estimates their poses and transforms them
//  into the ARKit world coordinate system. AprilTagLocalization calculates
//  map-space poses, while the Coordinator establishes and stabilizes MapRoot.
//
//  RobotController owns logical robot state. EduardSimulation applies
//  RobotPose to the visible AR representation, and EduardOccluder applies
//  the measured physical RobotPose to occlusion geometry.
//
//  Sources:
//  Apple ARKit:
//  https://developer.apple.com/documentation/arkit
//
//
//  RealityKit:
//  https://developer.apple.com/documentation/realitykit
//
//  SwiftAprilTag:
//  https://github.com/keyqcloud/SwiftAprilTag
//

// Technical Bridge to ARKit / RealityKit -> Street, Items, Obstacles, Eduard 3D 

import SwiftUI
import RealityKit
import ARKit
import Combine
import SwiftAprilTag
import SwiftUIJoystick
import UIKit

extension MeshResource {
    static func compatibleCylinder(height: Float, radius: Float, segments: Int = 32) -> MeshResource {
        let segmentCount = max(3, segments)
        let halfHeight = height / 2
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []

        func appendTriangle(
            _ first: SIMD3<Float>,
            _ second: SIMD3<Float>,
            _ third: SIMD3<Float>,
            normal: SIMD3<Float>
        ) {
            let baseIndex = UInt32(positions.count)
            positions.append(contentsOf: [first, second, third])
            normals.append(contentsOf: [normal, normal, normal])
            indices.append(contentsOf: [baseIndex, baseIndex + 1, baseIndex + 2])
        }

        for segment in 0..<segmentCount {
            let firstAngle = Float(segment) / Float(segmentCount) * 2 * .pi
            let secondAngle = Float(segment + 1) / Float(segmentCount) * 2 * .pi
            let firstNormal = SIMD3<Float>(cos(firstAngle), 0, sin(firstAngle))
            let secondNormal = SIMD3<Float>(cos(secondAngle), 0, sin(secondAngle))
            let bottomFirst = SIMD3<Float>(radius * firstNormal.x, -halfHeight, radius * firstNormal.z)
            let bottomSecond = SIMD3<Float>(radius * secondNormal.x, -halfHeight, radius * secondNormal.z)
            let topFirst = SIMD3<Float>(bottomFirst.x, halfHeight, bottomFirst.z)
            let topSecond = SIMD3<Float>(bottomSecond.x, halfHeight, bottomSecond.z)

            let sideBaseIndex = UInt32(positions.count)
            positions.append(contentsOf: [bottomFirst, bottomSecond, topFirst, topSecond])
            normals.append(contentsOf: [firstNormal, secondNormal, firstNormal, secondNormal])
            indices.append(contentsOf: [
                sideBaseIndex, sideBaseIndex + 1, sideBaseIndex + 2,
                sideBaseIndex + 2, sideBaseIndex + 1, sideBaseIndex + 3
            ])

            appendTriangle(
                SIMD3<Float>(0, halfHeight, 0),
                topFirst,
                topSecond,
                normal: SIMD3<Float>(0, 1, 0)
            )
            appendTriangle(
                SIMD3<Float>(0, -halfHeight, 0),
                bottomSecond,
                bottomFirst,
                normal: SIMD3<Float>(0, -1, 0)
            )
        }

        var descriptor = MeshDescriptor(name: "iOS17CompatibleCylinder")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.primitives = .triangles(indices)

        do {
            return try MeshResource.generate(from: [descriptor])
        } catch {
            print("Could not create cylinder mesh:", error)
            return MeshResource.generateBox(width: radius * 2, height: height, depth: radius * 2)
        }
    }
}

private func applyCompatibleOpacity(_ opacity: Float, to entity: Entity) {
    if var modelComponent = entity.components[ModelComponent.self] {
        modelComponent.materials = modelComponent.materials.map { material in
            if var material = material as? PhysicallyBasedMaterial {
                material.blending = .transparent(opacity: .init(floatLiteral: opacity))
                return material
            }
            if var material = material as? UnlitMaterial {
                material.blending = .transparent(opacity: .init(floatLiteral: opacity))
                return material
            }
            if var material = material as? CustomMaterial {
                material.blending = .transparent(opacity: .init(floatLiteral: opacity))
                return material
            }
            return material
        }
        entity.components.set(modelComponent)
    }

    for child in entity.children {
        applyCompatibleOpacity(opacity, to: child)
    }
}

private func setEntityOpacity(_ opacity: Float, on entity: Entity) {
    if #available(iOS 18.0, *) {
        entity.components.set(OpacityComponent(opacity: opacity))
    } else {
        applyCompatibleOpacity(opacity, to: entity)
    }
}

final class ARCoinRenderer {

    private var coinEntities:
        [UUID: Entity] = [:]

    private var basePositions:
        [UUID: SIMD3<Float>] = [:]

    private var phases:
        [UUID: Float] = [:]

    private var coinDefinitions: [UUID: GameCoin] = [:]
    private var animatesNormalCoins = true

    private var animationSubscription:
        Cancellable?

    private var elapsedTime:
        Float = 0

    private var hasPrintedHierarchyDebug =
        false


    func update(
        coins:
            [GameCoin],

        parent:
            Entity?,

        mapAnchor:
            Entity?,

        arView:
            ARView?,

        animates:
            Bool = true
    ) {

        guard let parent
        else {
            return
        }

        let activeIDs =
            Set(
                coins.map {
                    $0.id
                }
            )

        for id in Array(
            coinEntities.keys
        )
        where activeIDs.contains(id) == false {

            coinEntities[id]?
                .removeFromParent()

            coinEntities[id] =
                nil

            basePositions[id] =
                nil

            phases[id] =
                nil

            coinDefinitions[id] = nil
        }

        for coin in coins {

            coinDefinitions[coin.id] = coin

            guard coinEntities[
                coin.id
            ] == nil
            else {
                continue
            }

            do {

                let model =
                    try Entity.load(
                        named:
                            "Coin"
                    )

                let root =
                    Entity()

                root.name =
                    "ARCoin-\(coin.id)"

                root.position =
                    SIMD3<Float>(
                        coin.position.x,
                        0.10,
                        coin.position.y
                    )

                normalizeCoinSize(
                    model
                )

                correctCoinPivot(
                    model
                )

                root.addChild(
                    model
                )

                parent.addChild(
                    root
                )

                coinEntities[
                    coin.id
                ] =
                    root

                basePositions[
                    coin.id
                ] =
                    root.position

                phases[
                    coin.id
                ] =
                    Float.random(
                        in:
                            0...(.pi * 2)
                    )

            } catch {

                let mesh =
                    MeshResource.compatibleCylinder(
                        height:
                            0.008,

                        radius:
                            0.035
                    )

                let material =
                    SimpleMaterial(
                        color:
                            .yellow,

                        isMetallic:
                            true
                    )

                let entity =
                    ModelEntity(
                        mesh:
                            mesh,

                        materials:
                            [
                                material
                            ]
                    )

                entity.name =
                    "ARCoin-\(coin.id)"

                entity.position =
                    SIMD3<Float>(
                        coin.position.x,
                        0.10,
                        coin.position.y
                    )

                parent.addChild(
                    entity
                )

                coinEntities[
                    coin.id
                ] =
                    entity

                basePositions[
                    coin.id
                ] =
                    entity.position

                phases[
                    coin.id
                ] =
                    Float.random(
                        in:
                            0...(.pi * 2)
                    )
            }
        }

        animatesNormalCoins = animates
        if animates || coins.contains(where: { $0.orbit != nil }) {
            updateAnimation(arView: arView)
        } else {
            animationSubscription?.cancel()
            animationSubscription = nil
        }

        printHierarchyDebugIfNeeded(
            mapAnchor:
                mapAnchor,

            mapRoot:
                parent
        )
    }


    func clear() {

        for entity in coinEntities.values {

            entity.removeFromParent()
        }

        coinEntities
            .removeAll()

        coinDefinitions.removeAll()

        basePositions
            .removeAll()

        phases
            .removeAll()

        animationSubscription?
            .cancel()

        animationSubscription =
            nil

        hasPrintedHierarchyDebug =
            false
    }


    private func normalizeCoinSize(
        _ entity:
            Entity
    ) {

        let bounds =
            entity.visualBounds(
                relativeTo:
                    nil
            )

        let width =
            max(
                bounds.extents.x,
                bounds.extents.z
            )

        guard width > 0
        else {
            return
        }

        entity.scale *=
            SIMD3<Float>(
                repeating:
                    0.07 / width
            )
    }


    private func correctCoinPivot(
        _ entity:
            Entity
    ) {

        let bounds =
            entity.visualBounds(
                relativeTo:
                    entity
            )

        entity.position.y -=
            bounds.center.y
    }


    private func printHierarchyDebugIfNeeded(
        mapAnchor:
            Entity?,

        mapRoot:
            Entity
    ) {

        guard hasPrintedHierarchyDebug == false,
              let firstCoin =
                coinEntities.values.first
        else {
            return
        }

        hasPrintedHierarchyDebug =
            true

        print(
            "# COIN HIERARCHY | mapAnchor y:",
            mapAnchor?.position.y ?? 0,
            "| mapRoot y:",
            mapRoot.position.y,
            "| first coinRoot y:",
            firstCoin.position.y
        )
    }


    private func updateAnimation(
        arView:
            ARView?
    ) {

        guard coinEntities.isEmpty == false,
              animationSubscription == nil,
              let arView
        else {
            return
        }

        animationSubscription =
            arView.scene.subscribe(
                to:
                    SceneEvents.Update.self
            ) { [weak self] event in

                guard let self
                else {
                    return
                }

                self.elapsedTime +=
                    Float(
                        event.deltaTime
                    )

                for (
                    id,
                    entity
                ) in self.coinEntities {

                    guard let coin = self.coinDefinitions[id],
                          self.animatesNormalCoins || coin.orbit != nil else { continue }

                    guard let basePosition =
                        self.basePositions[
                            id
                        ]
                    else {
                        continue
                    }

                    let phase =
                        self.phases[
                            id
                        ]
                        ?? 0

                    let position = coin.position(at: ProcessInfo.processInfo.systemUptime)
                    entity.position = SIMD3<Float>(
                        position.x,
                        basePosition.y + sin(self.elapsedTime * 2 + phase) * 0.015,
                        position.y
                    )

                    entity.orientation =
                        simd_quatf(
                            angle:
                                self.elapsedTime * 2.5
                                +
                                phase,

                            axis:
                                SIMD3<Float>(
                                    0,
                                    1,
                                    0
                                )
                        )
                }

                if self.coinEntities.isEmpty {

                    self.animationSubscription?
                        .cancel()

                    self.animationSubscription =
                        nil
                }
            }
    }
}


struct CameraARView: UIViewRepresentable {

    @ObservedObject private var robotConfigurationStore = RobotConfigurationStore.shared
    @ObservedObject var eduardModelStore: EduardModelStore
    @ObservedObject var joystickMonitor: JoystickMonitor
    @ObservedObject var turnJoystickMonitor: JoystickMonitor

    @ObservedObject var mapBuilder: AprilTagMapBuilder
    @ObservedObject var controller:
        RobotController
    @ObservedObject var gameController:
        GameController
    let ghostPlayback: GhostPlaybackController?
    let gameMap:
        GameMap?
    let localizationResetID:
        Int
    let requiredReferenceTagID:
        Int
    let onReferenceTagLocalized:
        () -> Void
    let onRobotPoseUpdated:
        (RobotPose) -> Void
    let onRobotPoseLost:
        () -> Void
    let roadCourse: Course?
    let isRoadCaptureActive: Bool
    let roadTapBottomInset: CGFloat
    let creationMapObjects: [PlacedMapObject]?
    let creationCoins: [GameCoin]?
    let selectedCreationMapObjectID: UUID?
    let selectedPlacementType: MapObjectType?
    let isMovingSelection: Bool
    let onPlaceMapObject: (SIMD2<Float>) -> Void
    let onTapMapPoint: (SIMD2<Float>?) -> Bool
    let onLongPressMapPoint: (SIMD2<Float>?) -> Void
    let selectedRoadPointIndex: Int?

    init(
        eduardModelStore: EduardModelStore,
        joystickMonitor: JoystickMonitor,
        turnJoystickMonitor: JoystickMonitor,
        mapBuilder: AprilTagMapBuilder,
        controller: RobotController,
        gameController: GameController,
        ghostPlayback: GhostPlaybackController? = nil,
        gameMap: GameMap? = nil,
        localizationResetID: Int = 0,
        requiredReferenceTagID: Int = 0,
        onReferenceTagLocalized: @escaping () -> Void = {},
        onRobotPoseUpdated: @escaping (RobotPose) -> Void = { _ in },
        onRobotPoseLost: @escaping () -> Void = {},
        roadCourse: Course? = nil,
        isRoadCaptureActive: Bool = false,
        roadTapBottomInset: CGFloat = 0,
        creationMapObjects: [PlacedMapObject]? = nil,
        creationCoins: [GameCoin]? = nil,
        selectedCreationMapObjectID: UUID? = nil,
        selectedPlacementType: MapObjectType? = nil,
        isMovingSelection: Bool = false,
        onPlaceMapObject: @escaping (SIMD2<Float>) -> Void = { _ in },
        onTapMapPoint: @escaping (SIMD2<Float>?) -> Bool = { _ in false },
        onLongPressMapPoint: @escaping (SIMD2<Float>?) -> Void = { _ in },
        selectedRoadPointIndex: Int? = nil
    ) {

        self.eduardModelStore =
            eduardModelStore

        self.joystickMonitor =
            joystickMonitor

        self.turnJoystickMonitor =
            turnJoystickMonitor

        self.mapBuilder =
            mapBuilder

        self.controller =
            controller

        self.gameController =
            gameController
        self.ghostPlayback = ghostPlayback

        self.gameMap =
            gameMap

        self.localizationResetID =
            localizationResetID

        self.requiredReferenceTagID =
            requiredReferenceTagID

        self.onReferenceTagLocalized =
            onReferenceTagLocalized

        self.onRobotPoseUpdated =
            onRobotPoseUpdated

        self.onRobotPoseLost =
            onRobotPoseLost
        self.roadCourse = roadCourse
        self.isRoadCaptureActive = isRoadCaptureActive
        self.roadTapBottomInset = roadTapBottomInset
        self.creationMapObjects = creationMapObjects
        self.creationCoins = creationCoins
        self.selectedCreationMapObjectID = selectedCreationMapObjectID
        self.selectedPlacementType = selectedPlacementType
        self.isMovingSelection = isMovingSelection
        self.onPlaceMapObject = onPlaceMapObject
        self.onTapMapPoint = onTapMapPoint
        self.onLongPressMapPoint = onLongPressMapPoint
        self.selectedRoadPointIndex = selectedRoadPointIndex
    }

    // MARK: - Coordinator

    func makeCoordinator() -> Coordinator {

        Coordinator(
            mapBuilder:
                mapBuilder,

            controller:
                controller,

            gameMap:
                gameMap,

            requiredReferenceTagID:
                requiredReferenceTagID,

            onReferenceTagLocalized:
                onReferenceTagLocalized,

            onRobotPoseUpdated:
                onRobotPoseUpdated,

            onRobotPoseLost:
                onRobotPoseLost,
            roadCourse:
                roadCourse
        )
    }


    // MARK: - Create ARView

    func makeUIView(
        context: Context
    ) -> ARView {

        PerformanceLogger.shared.start(
            "Create ARView"
        )


        // --------------------------------------------------
        // Create ARView
        // --------------------------------------------------

        let arView = ARView(
            frame: .zero,
            cameraMode: .ar,
            automaticallyConfigureSession: false
        )

        context.coordinator.arView =
            arView
        let roadTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleRoadTap(_:))
        )
        let mapPointLongPress = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleMapPointLongPress(_:))
        )
        mapPointLongPress.minimumPressDuration = 0.4
        mapPointLongPress.isEnabled = false
        context.coordinator.mapPointLongPressRecognizer = mapPointLongPress
        roadTap.require(toFail: mapPointLongPress)
        arView.addGestureRecognizer(roadTap)
        arView.addGestureRecognizer(mapPointLongPress)


        // --------------------------------------------------
        // ARSession Delegate
        // --------------------------------------------------

        arView.session.delegate =
            context.coordinator

        arView.session.delegateQueue =
            DispatchQueue(
                label: "AprilTagDetectionQueue",
                qos: .userInitiated
            )


        PerformanceLogger.shared.end(
            "Create ARView"
        )


        // --------------------------------------------------
        // RealityKit Statistics
        // --------------------------------------------------
//
//        arView.debugOptions.insert(
//            .showStatistics
//        )


        // --------------------------------------------------
        // ARKit World Tracking
        // --------------------------------------------------
        //
        // No plane detection is required.
        //
        // ARKit is used to continuously track the
        // iPhone pose in the world coordinate system.
        // --------------------------------------------------

        let configuration =
            ARWorldTrackingConfiguration()
        configuration.planeDetection = [.horizontal]


        PerformanceLogger.shared.start(
            "Start ARSession"
        )

        arView.session.run(
            configuration
        )

        PerformanceLogger.shared.end(
            "Start ARSession"
        )


        // --------------------------------------------------
        // Map Anchor
        // --------------------------------------------------

        let mapAnchor =
            AnchorEntity(
                world: .zero
            )

        arView.scene.addAnchor(
            mapAnchor
        )

        context.coordinator.mapAnchor =
            mapAnchor


        // --------------------------------------------------
        // Load preloaded Eduard
        // --------------------------------------------------

        if roadCourse == nil {
            let occlusionRoot = makeEduardOcclusionRoot()
            context.coordinator.occlusionRoot = occlusionRoot
            context.coordinator.occlusionDimensions = robotConfigurationStore.activeDimensions
            controller.eduardOccluder.show(entity: occlusionRoot)
        }

        if roadCourse == nil, let model =
            eduardModelStore.model {

            let simulationRoot =
                Entity()

            let eduard =
                model.clone(
                    recursive:
                        true
                )

            simulationRoot.addChild(
                eduard
            )

            context.coordinator.simulationRoot =
                simulationRoot

            controller.eduardSimulation.show(
                entity:
                    simulationRoot
            )

            if let ghostPlayback {
                let ghostRoot = Entity()
                let ghostModel = model.clone(recursive: true)
                ghostRoot.addChild(ghostModel)
                applyCompatibleOpacity(0.65, to: ghostRoot)
                context.coordinator.ghostRoot = ghostRoot
                ghostPlayback.simulation.show(entity: ghostRoot)
                ghostPlayback.simulation.setVisible(false)
            }

            controller.eduardSimulation.setVisible(
                controller.isSimulationVisible
            )

            print(
                "# Used preloaded Eduard model"
            )

        } else if roadCourse == nil {

            print(
                "# Eduard model is not loaded yet"
            )
        }

        return arView
    }


    private func makeEduardOcclusionRoot() -> Entity {
        let dimensions = RobotConfigurationStore.shared.activeDimensions
        let width = Float(dimensions.widthCM / 100)
        let length = Float(dimensions.lengthCM / 100)
        let height = Float(dimensions.heightCM / 100)
        let box = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(width, height, length)),
            materials: [OcclusionMaterial()]
        )
        box.position.y = height / 2
        let root = Entity()
        root.addChild(box)
        return root
    }
    // MARK: - Update ARView

    func updateUIView(
        _ uiView: ARView,
        context: Context
    ) {

        let dimensions = robotConfigurationStore.activeDimensions
        if dimensions != context.coordinator.occlusionDimensions,
           let box = context.coordinator.occlusionRoot?.children.first as? ModelEntity {
            let width = Float(dimensions.widthCM / 100)
            let length = Float(dimensions.lengthCM / 100)
            let height = Float(dimensions.heightCM / 100)
            box.model = ModelComponent(
                mesh: .generateBox(size: SIMD3<Float>(width, height, length)),
                materials: [OcclusionMaterial()]
            )
            box.position.y = height / 2
            context.coordinator.occlusionDimensions = dimensions
        }

        context.coordinator.requiredReferenceTagID = requiredReferenceTagID
        context.coordinator.configureRoadCapture(
            isActive: isRoadCaptureActive,
            bottomInset: roadTapBottomInset
        )
        context.coordinator.creationMapObjects = creationMapObjects
        context.coordinator.creationCoins = creationCoins
        context.coordinator.configureObjectPlacement(
            isActive: creationMapObjects != nil,
            selectedType: selectedPlacementType,
            isMovingSelection: isMovingSelection,
            bottomInset: roadTapBottomInset,
            onPlace: onPlaceMapObject,
            onTapMapPoint: onTapMapPoint,
            onLongPressMapPoint: onLongPressMapPoint
        )
        context.coordinator.selectMapObject(
            id: selectedCreationMapObjectID, isMoving: isMovingSelection
        )
        context.coordinator.selectedRoadPointIndex = selectedRoadPointIndex
        context.coordinator.syncRoadPreview()

        if context.coordinator.lastLocalizationResetID
            != localizationResetID {

            context.coordinator
                .aprilTagLocalization
                .reset()

            context.coordinator
                .resetMultiTagLocalization()


            if context.coordinator.requiredReferenceTagID > 0 {

                context.coordinator
                    .aprilTagLocalization
                    .setReferenceTag(
                        id:
                            context.coordinator
                                .requiredReferenceTagID
                    )
            }


            context.coordinator
                .lastLocalizationResetID =
                localizationResetID

            context.coordinator
                .hasRenderedTrack =
                false

            context.coordinator
                .hasRenderedMapObjects =
                false

            context.coordinator
                .mapObjectAnimationSubscription?
                .cancel()

            context.coordinator
                .mapObjectAnimationSubscription =
                nil

            context.coordinator
                .animatedMapObjects
                .removeAll()

            context.coordinator
                .clearRuntimeGameARContent()
        }

        let visibleObjects = creationMapObjects
            ?? gameController.activeMapObjects.filter { $0.type != .treeTrigger }
        context.coordinator.updateRuntimeMapObjects(
            visibleObjects,
            revealedTreeIDs: creationMapObjects == nil
                ? gameController.revealedTreeIDs
                : Set(visibleObjects.filter { $0.type == .tree }.map(\.id)),
            animates: creationMapObjects == nil
        )

        context.coordinator
            .updateShitDots(
                gameController
                    .shitDots
            )

        context.coordinator
            .updateCoins(
                creationCoins ?? gameController.coins,
                animates: creationCoins == nil
            )

        context.coordinator
            .updateEggs(
                gameController
                    .runtimeEggs,

                robotPose:
                    gameController
                        .latestRobotPose
            )
    }
    
    




    // ======================================================
    // MARK: - Coordinator
    // ======================================================

    final class Coordinator:
        NSObject,
        ARSessionDelegate
    {

        weak var arView: ARView?
        weak var mapPointLongPressRecognizer: UILongPressGestureRecognizer?
        var mapAnchor: AnchorEntity?
        var mapRoot: Entity?
        private var isMapLocalized = false

        // ======================================================
        // MARK: - Multi-Tag Map Stabilization
        // ======================================================

        /// Current rendered map transform.
        ///
        /// Position may be corrected during gameplay.
        /// Rotation and height stay locked to the
        /// initial reference-tag localization.
        private var stabilizedMapWorldTransform:
            simd_float4x4?


        /// Initial map transform established by
        /// the reference AprilTag.
        ///
        /// This defines:
        /// - map rotation
        /// - floor height
        /// - original map origin
        ///
        /// It is never modified by runtime stabilization.
        private var lockedMapWorldTransform:
            simd_float4x4?


        /// AprilTag currently used for drift correction.
        private var activeCorrectionTagID:
            Int?


        /// Recent X/Z correction measurements
        /// from the same AprilTag.
        private var correctionSamples:
            [SIMD2<Float>] = []


        /// Number of measurements before one
        /// correction is applied.
        private let requiredCorrectionSamples =
            5


        /// Only use nearby tags for runtime correction.
        ///
        /// A distant AprilTag pose is less reliable.
        private let maximumCorrectionTagDistance:
            Float = 1.50


        /// Ignore extremely small corrections.
        ///
        /// Prevents constant micro-jitter.
        private let minimumCorrectionDistance:
            Float = 0.01


        /// Reject clearly implausible measurements.
        private let maximumCorrectionDistance:
            Float = 0.20


        /// Apply only part of the measured correction.
        ///
        /// 0.20 means 20 % of the measured drift.
        private let mapCorrectionFactor:
            Float = 0.20


        // ======================================================
        // MARK: - Robot Pose Stabilization
        // ======================================================

        private var stabilizedRobotPose:
            RobotPose?
        private var lastRobotPoseDiagnosticSecond = -1

        private let robotPoseStabilizationFactor:
            Float = 0.35

        var simulationRoot: Entity?
        var ghostRoot: Entity?
        var occlusionRoot: Entity?
        var occlusionDimensions: RobotDimensions?
        private let trackRenderer =
            ARTrackRenderer()
        private let roadCourse: Course?
        var creationMapObjects: [PlacedMapObject]?
        var creationCoins: [GameCoin]?
        private var isRoadCaptureActive = false
        private var roadTapBottomInset: CGFloat = 0
        private var previewPoints: [SIMD2<Float>] = []
        private var renderedTrackPoints: [SIMD2<Float>] = []
        private var renderedRawTrackPoints: [SIMD2<Float>] = []
        private var renderedFinishLineVisible = true
        var selectedRoadPointIndex: Int?
        private var previewSelectedRoadPointIndex: Int?
        private var previewIsMovingSelection = false
        private var placementPoint: SIMD2<Float>?
        private var firstRoadPointAngle: Float = 0
        private var selectedPlacementType: MapObjectType?
        private var selectedMapObjectID: UUID?
        private var isMovingSelection = false
        private var renderedObjectIsMovingSelection = false
        private var onPlaceMapObject: (SIMD2<Float>) -> Void = { _ in }
        private var onTapMapPoint: (SIMD2<Float>?) -> Bool = { _ in false }
        private var onLongPressMapPoint: (SIMD2<Float>?) -> Void = { _ in }
        private var allowsItemSelection = false
        private var objectPlacementPreview: Entity?
        private var previewObjectType: MapObjectType?
        var hasRenderedTrack =
            false
        var hasRenderedMapObjects =
            false
        var mapObjectAnimationSubscription:
            Cancellable?
        var mapObjectAnimationTime:
            Float = 0
        var animatedMapObjects:
            [AnimatedMapObject] = []

        private struct VisibleMapTag {

            let stored:
                StoredAprilTag

            let worldTransform:
                simd_float4x4

            /// Distance between camera and detected tag.
            let cameraDistance:
                Float
        }

        // MARK: - Runtime Game AR Content

        var mapObjectEntities:
            [UUID: Entity] = [:]

        private var showsCollisionDebugCircles = false

        private var collisionDebugCircleEntities:
            [String: Entity] = [:]

        var revealedTreeEntityIDs:
            Set<UUID> = []

        private var growingTrees:
            [UUID: GrowingTree] = [:]

        var shitDotEntities:
            [UUID: Entity] = [:]

        let coinRenderer =
            ARCoinRenderer()

        let eggRenderer =
            AREggRenderer()

        var lastLocalizationResetID:
            Int = 0
        
        // --------------------------------------------------
        // AR objects placed on AprilTags
        // --------------------------------------------------
        //
        // Stores one RealityKit anchor per AprilTag.
        // This prevents creating a new cube every time
        // the same tag is detected again.
        // --------------------------------------------------

        var aprilTagAnchors:
            [Int: AnchorEntity] = [:]
        
        // --------------------------------------------------
        // AprilTag Map Builder
        // --------------------------------------------------
        let mapBuilder: AprilTagMapBuilder
        let controller:
            RobotController
        let gameMap:
            GameMap?
        var requiredReferenceTagID:
            Int
        let onReferenceTagLocalized:
            () -> Void
        let onRobotPoseUpdated:
            (RobotPose) -> Void
        let onRobotPoseLost:
            () -> Void

        private var lastRobotPoseUpdate =
            Date.distantPast

        private let robotPoseTimeout:
            TimeInterval = 0.75

        init(
            mapBuilder: AprilTagMapBuilder,
            controller: RobotController,
            gameMap: GameMap?,
            requiredReferenceTagID: Int,
            onReferenceTagLocalized: @escaping () -> Void,
            onRobotPoseUpdated: @escaping (RobotPose) -> Void,
            onRobotPoseLost: @escaping () -> Void,
            roadCourse: Course?
        ) {

            self.mapBuilder =
                mapBuilder
            self.roadCourse = roadCourse

            self.controller =
                controller

            self.gameMap =
                gameMap

            self.requiredReferenceTagID =
                requiredReferenceTagID

            self.onReferenceTagLocalized =
                onReferenceTagLocalized

            self.onRobotPoseUpdated =
                onRobotPoseUpdated

            self.onRobotPoseLost =
                onRobotPoseLost


            super.init()


            if requiredReferenceTagID > 0 {

                aprilTagLocalization
                    .setReferenceTag(
                        id:
                            requiredReferenceTagID
                    )
            }
        }


        typealias AnimatedMapObject = ARAnimatedMapObject


        struct GrowingTree {

            let entity:
                Entity

            let finalScale:
                SIMD3<Float>

            let baseOrientation:
                simd_quatf

            var elapsed:
                Float = 0
        }

        // --------------------------------------------------
        // AprilTag Detector
        // --------------------------------------------------

        let detector =
            try! Detector(
                families: [
                    .tag36h11
                ]
            )


        // --------------------------------------------------
        // AprilTag Localization
        // --------------------------------------------------
        //
        // Tag 0 defines the origin and orientation
        // of the EdukARt 2D map.
        //
        // 96 mm = measured black AprilTag square.
        // --------------------------------------------------

        let aprilTagLocalization =
            AprilTagLocalization(
                tagSize: 0.096
            )


        // --------------------------------------------------
        // Detection Control
        // --------------------------------------------------

        var isDetecting =
            false

        var frameCounter =
            0



        // MARK: - AR road placement

        func configureRoadCapture(isActive: Bool, bottomInset: CGFloat) {
            isRoadCaptureActive = isActive
            roadTapBottomInset = bottomInset
            if !isActive {
                placementPoint = nil
                if let mapRoot {
                    trackRenderer.updatePlacementPoint(nil, parent: mapRoot)
                }
            }
        }

        func configureObjectPlacement(
            isActive: Bool,
            selectedType: MapObjectType?,
            isMovingSelection: Bool,
            bottomInset: CGFloat,
            onPlace: @escaping (SIMD2<Float>) -> Void,
            onTapMapPoint: @escaping (SIMD2<Float>?) -> Bool,
            onLongPressMapPoint: @escaping (SIMD2<Float>?) -> Void
        ) {
            if previewObjectType != selectedType {
                objectPlacementPreview?.removeFromParent()
                objectPlacementPreview = nil
                previewObjectType = nil
            }
            selectedPlacementType = selectedType
            self.isMovingSelection = isMovingSelection
            roadTapBottomInset = bottomInset
            onPlaceMapObject = onPlace
            self.onTapMapPoint = onTapMapPoint
            self.onLongPressMapPoint = onLongPressMapPoint
            allowsItemSelection = isActive
            mapPointLongPressRecognizer?.isEnabled = isActive || isRoadCaptureActive
            showsCollisionDebugCircles = false
            clearCollisionDebugCircles()
            if selectedType == nil {
                objectPlacementPreview?.removeFromParent()
                objectPlacementPreview = nil
            }
        }

        func selectMapObject(id: UUID?, isMoving: Bool) {
            guard selectedMapObjectID != id || renderedObjectIsMovingSelection != isMoving else { return }
            for changedID in [selectedMapObjectID, id].compactMap({ $0 }) {
                mapObjectEntities[changedID]?.removeFromParent()
                mapObjectEntities[changedID] = nil
            }
            selectedMapObjectID = id
            renderedObjectIsMovingSelection = isMoving
        }

        @objc func handleMapPointLongPress(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began,
                  (isRoadCaptureActive || allowsItemSelection),
                  !isMovingSelection, let arView,
                  recognizer.location(in: arView).y < arView.bounds.height - roadTapBottomInset
            else { return }
            onLongPressMapPoint(roadPlacementPoint(at: recognizer.location(in: arView)))
        }

        @objc func handleRoadTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended,
                  isRoadCaptureActive || selectedPlacementType != nil || allowsItemSelection,
                  let arView,
                  recognizer.location(in: arView).y < arView.bounds.height - roadTapBottomInset
            else { return }
            if isMovingSelection {
                updateRoadPlacementPoint()
                _ = onTapMapPoint(placementPoint)
                return
            }
            if onTapMapPoint(roadPlacementPoint(at: recognizer.location(in: arView))) {
                return
            }
            updateRoadPlacementPoint()
            guard let point = placementPoint else { return }
            if selectedPlacementType != nil {
                onPlaceMapObject(point)
                return
            }
            guard isRoadCaptureActive else { return }
            guard let course = roadCourse else { return }
            if course.rawPoints.isEmpty && !course.trackPoints.isEmpty {
                course.beginDrawing()
            }
            if course.rawPoints.isEmpty, let mapAnchor,
               let frame = arView.session.currentFrame {
                let forward = -frame.camera.transform.columns.2
                let local = simd_inverse(mapAnchor.transformMatrix(relativeTo: nil))
                    * SIMD4<Float>(forward.x, 0, forward.z, 0)
                firstRoadPointAngle = atan2(local.x, local.z)
            }
            guard course.addOrInsertRawPoint(point) else { return }
            if !course.trackPoints.isEmpty {
                course.finishDrawing()
            }
            syncRoadPreview()
        }

        private func updateRoadPlacementPoint() {
            let floorPoint = roadPlacementPoint()
            placementPoint = selectedPlacementType == .treeTrigger
                ? floorPoint.flatMap { roadCourse?.nearestTrackPoint(to: $0) } : floorPoint
            guard let mapRoot else { return }
            trackRenderer.updatePlacementPoint(
                isRoadCaptureActive ? placementPoint : nil,
                selected: isRoadCaptureActive && isMovingSelection,
                parent: mapRoot
            )
            guard let type = selectedPlacementType, let point = placementPoint else {
                objectPlacementPreview?.isEnabled = false
                return
            }
            if objectPlacementPreview == nil {
                do {
                    let object = PlacedMapObject(type: type, x: 0, z: 0)
                    objectPlacementPreview = type == .treeTrigger
                        ? makeTreeTriggerMarker(for: object, selected: isMovingSelection)
                        : try ARMapObjectContent.makeEntity(for: object, selected: isMovingSelection)
                    if let objectPlacementPreview {
                        mapRoot.addChild(objectPlacementPreview)
                        previewObjectType = type
                    }
                } catch {
                    print("# AR ITEM PREVIEW LOAD FAILED | \(error)")
                }
            }
            objectPlacementPreview?.position = SIMD3<Float>(
                point.x, ARMapObjectContent.height(for: type), point.y
            )
            objectPlacementPreview?.isEnabled = true
        }

        private func roadPlacementPoint(at screenPoint: CGPoint? = nil) -> SIMD2<Float>? {
            guard isRoadCaptureActive || selectedPlacementType != nil || allowsItemSelection,
                  isMapLocalized, let arView, let mapAnchor,
                  let frame = arView.session.currentFrame else { return nil }
            guard case .normal = frame.camera.trackingState else { return nil }

            let target = screenPoint
                ?? CGPoint(x: arView.bounds.midX, y: arView.bounds.height * 0.62)
            guard let hit = arView.raycast(
                from: target, allowing: .existingPlaneGeometry, alignment: .horizontal
            ).first ?? arView.raycast(
                from: target, allowing: .estimatedPlane, alignment: .horizontal
            ).first else { return nil }

            let reference = mapAnchor.transformMatrix(relativeTo: nil)
            let world = hit.worldTransform.columns.3
            guard abs(world.y - reference.columns.3.y) < 1.50 else { return nil }
            let local = simd_inverse(reference) * world
            let point = SIMD2<Float>(local.x, local.z)
            return point.x.isFinite && point.y.isFinite ? point : nil
        }

        func syncRoadPreview(force: Bool = false) {
            guard let course = roadCourse, let mapRoot else { return }
            let roadPoints = isRoadCaptureActive ? course.previewTrackPoints() : course.trackPoints
            let showsFinishLine = !isRoadCaptureActive
            if force || roadPoints != renderedTrackPoints || course.rawPoints != renderedRawTrackPoints
                || showsFinishLine != renderedFinishLineVisible {
                if roadPoints.count >= 2 {
                    trackRenderer.render(
                        trackPoints: roadPoints.map { StoredTrackPoint(x: $0.x, z: $0.y) },
                        rawTrackPoints: course.storedRawPoints(),
                        showsFinishLine: showsFinishLine,
                        parent: mapRoot
                    )
                } else {
                    mapRoot.findEntity(named: "ARTrack")?.removeFromParent()
                }
                renderedTrackPoints = roadPoints
                renderedRawTrackPoints = course.rawPoints
                renderedFinishLineVisible = showsFinishLine
            }

            let points = isRoadCaptureActive ? course.rawPoints : []
            guard force || points != previewPoints
                    || selectedRoadPointIndex != previewSelectedRoadPointIndex
                    || isMovingSelection != previewIsMovingSelection else { return }
            trackRenderer.clearPreview()
            previewPoints = points
            previewSelectedRoadPointIndex = selectedRoadPointIndex
            previewIsMovingSelection = isMovingSelection
            for (index, point) in points.enumerated() {
                trackRenderer.appendPreviewPoint(
                    point, selected: index == selectedRoadPointIndex,
                    dimmed: index == selectedRoadPointIndex && isMovingSelection,
                    parent: mapRoot
                )
            }
            if points.count == 1 {
                trackRenderer.appendPreviewStart(
                    at: points[0], angle: firstRoadPointAngle, parent: mapRoot
                )
            }
        }

        // ==================================================
        // MARK: - ARSession Frames
        // ==================================================

        func session(
            _ session: ARSession,
            didUpdate frame: ARFrame
        ) {

            // --------------------------------------------------
            // Only analyse every sixth ARFrame
            // --------------------------------------------------

            frameCounter += 1
            if (isRoadCaptureActive || selectedPlacementType != nil) && frameCounter % 3 == 0 {
                DispatchQueue.main.async {
                    self.updateRoadPlacementPoint()
                }
            }

            guard frameCounter % 6 == 0
            else {
                return
            }


            // --------------------------------------------------
            // Prevent simultaneous AprilTag detections
            // --------------------------------------------------

            guard isDetecting == false
            else {
                return
            }

            isDetecting =
                true

            defer {

                isDetecting =
                    false
            }


            // --------------------------------------------------
            // Camera image
            // --------------------------------------------------

            let pixelBuffer =
                frame.capturedImage


            do {

                // ----------------------------------------------
                // Detect ALL visible AprilTags
                // ----------------------------------------------

                let detections =
                    try detector.detect(
                        pixelBuffer:
                            pixelBuffer
                    )


                // ----------------------------------------------
                // Camera Intrinsics
                // ----------------------------------------------

                let cameraMatrix =
                    frame.camera.intrinsics


                let intrinsics =
                    CameraIntrinsics(

                        fx: Double(
                            cameraMatrix
                                .columns.0.x
                        ),

                        fy: Double(
                            cameraMatrix
                                .columns.1.y
                        ),

                        cx: Double(
                            cameraMatrix
                                .columns.2.x
                        ),

                        cy: Double(
                            cameraMatrix
                                .columns.2.y
                        )
                    )


                // --------------------------------------------------
                // Select reference tag
                // --------------------------------------------------

                if requiredReferenceTagID > 0 {

                    aprilTagLocalization
                        .setReferenceTag(
                            id:
                                requiredReferenceTagID
                        )

                } else {

                    aprilTagLocalization.selectReferenceTag(
                        from: detections.filter {
                            $0.id != RobotConfigurationStore.shared.activeRobotAprilTagID
                        }
                    )
                }
                
                // --------------------------------------------------
                // Publish finished reference tag to 2D map
                // --------------------------------------------------
                //
                // Selecting a reference ID is NOT sufficient.
                //
                // AprilTagLocalization first collects valid
                // measurements. Only once mapReferenceWorldTransform
                // exists is the reference actually finished.
                //
                // Until then the reference AprilTag must not appear
                // in the mini map.
                // --------------------------------------------------

                if let referenceID =
                    aprilTagLocalization.referenceTagID,
                   aprilTagLocalization
                    .mapReferenceWorldTransform
                    != nil {

                    DispatchQueue.main.async {

                        self.mapBuilder.setReferenceTag(
                            id: referenceID
                        )
                    }
                }
                
                // ======================================================
                // Localize visible AprilTags
                // ======================================================

                var didUpdateRobotPose =
                    false


                var visibleMapTags:
                    [VisibleMapTag] = []


                // Keep robot detection for a moment.
                // We localize it AFTER map stabilization.
                var robotDetection:
                    Detection?


                for detection in detections {


                    // --------------------------------------------------
                    // The robot tag is configured in Settings.
                    // --------------------------------------------------

                    if let robotTagID = RobotConfigurationStore.shared.activeRobotAprilTagID,
                       detection.id == robotTagID {

                        robotDetection =
                            detection

                        continue
                    }


                    // --------------------------------------------------
                    // Map tags
                    // --------------------------------------------------

                    guard let mapPose =
                        aprilTagLocalization.localize(
                            detection:
                                detection,

                            frame:
                                frame,

                            intrinsics:
                                intrinsics
                        )
                    else {
                        continue
                    }


                    // --------------------------------------------------
                    // Initial localization through reference tag
                    // --------------------------------------------------

                    if detection.id == requiredReferenceTagID
                        || (roadCourse != nil && gameMap == nil
                            && detection.id == aprilTagLocalization.referenceTagID) {

                        if let mapReferenceWorldTransform =
                            aprilTagLocalization
                                .mapReferenceWorldTransform {

                            let mapRootTransform =
                                makeMapRootTransform(
                                    from:
                                        mapReferenceWorldTransform
                                )


                            // Use initial reference as first
                            // stabilized map estimate.
                            if stabilizedMapWorldTransform
                                == nil {

                                // Initial localization through reference tag #1.
                                //
                                // This transform establishes the map coordinate
                                // system and is used as the permanent orientation
                                // and floor-height reference.
                                stabilizedMapWorldTransform =
                                    mapRootTransform

                                lockedMapWorldTransform =
                                    mapRootTransform


                                DispatchQueue.main.async {

                                    self.localizeMapAnchor(
                                        with:
                                            mapRootTransform
                                    )
                                    self.onReferenceTagLocalized()
                                }
                            }
                        }
                    }


                    // --------------------------------------------------
                    // Map Builder
                    // --------------------------------------------------

                    DispatchQueue.main.async {

                        self.mapBuilder.add(
                            pose:
                                mapPose
                        )
                    }


                    // --------------------------------------------------
                    // Is this tag part of the SAVED game map?
                    // --------------------------------------------------

                    if let storedTag =
                        gameMap?
                            .aprilTags
                            .first(
                                where: {
                                    $0.id
                                        == detection.id
                                }
                            ) {

                        // --------------------------------------------------
                        // Current tag position in ARKit world space
                        // --------------------------------------------------

                        let tagWorldPosition =
                            SIMD3<Float>(
                                mapPose.worldTransform.columns.3.x,
                                mapPose.worldTransform.columns.3.y,
                                mapPose.worldTransform.columns.3.z
                            )


                        // --------------------------------------------------
                        // Current camera position in ARKit world space
                        // --------------------------------------------------

                        let cameraWorldPosition =
                            SIMD3<Float>(
                                frame.camera.transform.columns.3.x,
                                frame.camera.transform.columns.3.y,
                                frame.camera.transform.columns.3.z
                            )


                        let cameraDistance =
                            simd_distance(
                                tagWorldPosition,
                                cameraWorldPosition
                            )


                        visibleMapTags.append(
                            VisibleMapTag(
                                stored:
                                    storedTag,

                                worldTransform:
                                    mapPose.worldTransform,

                                cameraDistance:
                                    cameraDistance
                            )
                        )
                    }


                    // ----------------------------------------------
                    // Debug output
                    // ----------------------------------------------

                    print(
                        String(
                            format:
                                "# ID %d | X %+7.3f | Z %+7.3f | Rotation %+7.2f° | Height %+7.3f",
                            mapPose.id,
                            mapPose.x,
                            mapPose.z,
                            mapPose.rotation
                                * 180
                                / .pi,
                            mapPose.height
                        )
                    )
                }


                // ======================================================
                // Multi-Tag map stabilization
                // ======================================================
                if gameMap != nil {

                    stabilizeMap(
                        using:
                            visibleMapTags
                    )
                }


                // ======================================================
                // Robot localization
                // ======================================================

                if let robotDetection {
                    let profile = RobotConfigurationStore.shared.activeProfile
                    let cyberbrickTag = profile.kind == .cyberbrick
                        ? profile.cyberbrickSettings : nil

                    if let robotPose =
                        aprilTagLocalization.localizeRobot(
                            detection:
                                robotDetection,

                            frame:
                                frame,

                            intrinsics:
                                intrinsics,

                            mapWorldTransform:
                                stabilizedMapWorldTransform,
                            robotTagID:
                                cyberbrickTag?.aprilTagID ?? profile.rosAprilTagID,
                            robotTagSize:
                                (cyberbrickTag?.aprilTagBlackEdgeMM ?? profile.rosAprilTagBlackEdgeMM) / 1000,
                            robotTagRotationDegrees:
                                cyberbrickTag?.aprilTagRotationDegrees ?? profile.rosAprilTagRotationDegrees,
                            robotTagHeight:
                                cyberbrickTag == nil ? 0 : profile.dimensions.heightCM / 100,
                            robotTagCenterOffset:
                                cyberbrickTag.map {
                                    let halfLength = profile.dimensions.lengthCM / 200
                                    return $0.aprilTagPosition == .front ? halfLength : -halfLength
                                } ?? (profile.rosAprilTagPosition == .front ? 0.13 : -0.13)
                        ) {

                        let stabilizedPose =
                            stabilizeRobotPose(
                                robotPose
                            )

                        let diagnosticSecond = Int(Date().timeIntervalSince1970)
                        if diagnosticSecond != lastRobotPoseDiagnosticSecond {
                            lastRobotPoseDiagnosticSecond = diagnosticSecond
                            print("# AR POSE | after smoothing | position \(stabilizedPose.position) | yaw \(stabilizedPose.rotation)")
                        }

                        didUpdateRobotPose =
                            true

                        lastRobotPoseUpdate =
                            Date()


                        DispatchQueue.main.async {

                            if self.roadCourse == nil {
                                self.controller.eduardOccluder.setEnabled(true)
                            }


                            self.onRobotPoseUpdated(
                                stabilizedPose
                            )
                        }
                    }
                }

                if didUpdateRobotPose == false {

                    let timeSinceLastPose =
                        Date()
                            .timeIntervalSince(
                                lastRobotPoseUpdate
                            )

                    if timeSinceLastPose
                        > robotPoseTimeout {

                        DispatchQueue.main.async {

                            self.onRobotPoseLost()
                        }
                    }
                }

            } catch {

                print(
                    "# AprilTag detection error:",
                    error
                )
            }
        }


        // MARK: - Stable Map Transform

        private func makeMapRootTransform(
            from transform: simd_float4x4
        ) -> simd_float4x4 {

            // Position of the detected reference AprilTag.
            let position =
                SIMD3<Float>(
                    transform.columns.3.x,
                    transform.columns.3.y,
                    transform.columns.3.z
                )


            // Take the tag's X direction,
            // but project it onto ARKit's horizontal X/Z plane.
            var xAxis =
                SIMD3<Float>(
                    transform.columns.0.x,
                    0,
                    transform.columns.0.z
                )


            guard simd_length(xAxis) > 0.001
            else {
                return transform
            }


            xAxis =
                simd_normalize(
                    xAxis
                )


            // ARKit Y is the vertical direction.
            let yAxis =
                SIMD3<Float>(
                    0,
                    1,
                    0
                )


            // Build the matching horizontal Z axis.
            let zAxis =
                simd_normalize(
                    simd_cross(
                        xAxis,
                        yAxis
                    )
                )


            return simd_float4x4(
                columns: (

                    SIMD4<Float>(
                        xAxis.x,
                        xAxis.y,
                        xAxis.z,
                        0
                    ),

                    SIMD4<Float>(
                        yAxis.x,
                        yAxis.y,
                        yAxis.z,
                        0
                    ),

                    SIMD4<Float>(
                        zAxis.x,
                        zAxis.y,
                        zAxis.z,
                        0
                    ),

                    SIMD4<Float>(
                        position.x,
                        position.y,
                        position.z,
                        1
                    )
                )
            )
        }


        // ======================================================
        // MARK: - Predicted Tag World Position
        // ======================================================

        private func predictedWorldPosition(
            of tag:
                StoredAprilTag,

            mapTransform:
                simd_float4x4
        ) -> SIMD3<Float> {

            // Tag position inside the persistent map.
            let mapPosition =
                SIMD4<Float>(
                    tag.x,
                    0,
                    tag.z,
                    1
                )


            // Convert map-local coordinates
            // into ARKit world coordinates.
            let worldPosition =
                mapTransform
                * mapPosition


            return SIMD3<Float>(
                worldPosition.x,
                worldPosition.y,
                worldPosition.z
            )
        }


        // ======================================================
        // MARK: - Stabilize Map
        // ======================================================

        private func stabilizeMap(
            using visibleTags:
                [VisibleMapTag]
        ) {

            // --------------------------------------------------
            // Map must already be initialized through #1.
            // --------------------------------------------------

            guard let currentTransform =
                stabilizedMapWorldTransform
            else {
                return
            }


            guard lockedMapWorldTransform
                    != nil
            else {
                return
            }


            // --------------------------------------------------
            // Only use nearby known AprilTags.
            // --------------------------------------------------

            let usableTags =
                visibleTags.filter {

                    $0.cameraDistance
                        <= maximumCorrectionTagDistance

                    &&

                    $0.stored.id
                        != requiredReferenceTagID
                }


            guard usableTags.isEmpty
                    == false
            else {
                return
            }


            // --------------------------------------------------
            // Select nearest visible tag.
            // --------------------------------------------------
            //
            // We deliberately use ONE good tag instead of
            // combining several noisy poses.
            // --------------------------------------------------

            guard let bestTag =
                usableTags.min(
                    by: {

                        $0.cameraDistance
                            < $1.cameraDistance
                    }
                )
            else {
                return
            }


            // --------------------------------------------------
            // When correction tag changes, start a fresh
            // measurement batch.
            // --------------------------------------------------

            if activeCorrectionTagID
                != bestTag.stored.id {

                activeCorrectionTagID =
                    bestTag.stored.id

                correctionSamples
                    .removeAll()

                print(
                    "# MAP CORRECTION TAG | ID \(bestTag.stored.id)"
                )

                return
            }


            // --------------------------------------------------
            // Where should this tag currently be?
            // --------------------------------------------------

            let predictedPosition =
                predictedWorldPosition(
                    of:
                        bestTag.stored,

                    mapTransform:
                        currentTransform
                )


            // --------------------------------------------------
            // Where is this tag actually measured?
            // --------------------------------------------------

            let observedPosition =
                SIMD3<Float>(
                    bestTag.worldTransform.columns.3.x,
                    bestTag.worldTransform.columns.3.y,
                    bestTag.worldTransform.columns.3.z
                )


            // --------------------------------------------------
            // Difference = horizontal map drift.
            // --------------------------------------------------
            //
            // Y is intentionally ignored.
            // --------------------------------------------------

            let correction =
                SIMD2<Float>(
                    observedPosition.x
                        - predictedPosition.x,

                    observedPosition.z
                        - predictedPosition.z
                )


            let correctionDistance =
                simd_length(
                    correction
                )


            // --------------------------------------------------
            // Reject clearly bad individual measurements.
            // --------------------------------------------------

            guard correctionDistance
                    <= maximumCorrectionDistance
            else {

                print(
                    String(
                        format:
                            "# MAP SAMPLE REJECTED | Tag %d | %.3f m",
                        bestTag.stored.id,
                        correctionDistance
                    )
                )

                return
            }


            // --------------------------------------------------
            // Store measurement.
            // --------------------------------------------------

            correctionSamples.append(
                correction
            )


            guard correctionSamples.count
                    >= requiredCorrectionSamples
            else {
                return
            }


            // --------------------------------------------------
            // Average measurements.
            // --------------------------------------------------

            var averageCorrection =
                SIMD2<Float>.zero


            for sample in correctionSamples {

                averageCorrection +=
                    sample
            }


            averageCorrection /=
                Float(
                    correctionSamples.count
                )


            correctionSamples
                .removeAll()


            let averageDistance =
                simd_length(
                    averageCorrection
                )


            // --------------------------------------------------
            // Ignore tiny residual drift.
            // --------------------------------------------------

            guard averageDistance
                    >= minimumCorrectionDistance
            else {

                print(
                    String(
                        format:
                            "# MAP CORRECTION IGNORED | Tag %d | %.3f m",
                        bestTag.stored.id,
                        averageDistance
                    )
                )

                return
            }


            // --------------------------------------------------
            // Final safety check.
            // --------------------------------------------------

            guard averageDistance
                    <= maximumCorrectionDistance
            else {

                print(
                    String(
                        format:
                            "# MAP CORRECTION REJECTED | Tag %d | %.3f m",
                        bestTag.stored.id,
                        averageDistance
                    )
                )

                return
            }


            // --------------------------------------------------
            // Correct ONLY X and Z.
            // --------------------------------------------------
            //
            // Rotation stays unchanged.
            // Height stays unchanged.
            // --------------------------------------------------

            var correctedTransform =
                currentTransform


            correctedTransform.columns.3.x +=
                averageCorrection.x
                * mapCorrectionFactor


            correctedTransform.columns.3.z +=
                averageCorrection.y
                * mapCorrectionFactor


            // --------------------------------------------------
            // Explicitly preserve original rotation + height.
            // --------------------------------------------------
            //
            // This makes it impossible for runtime stabilization
            // to tilt or rotate the map.
            // --------------------------------------------------

            if let locked =
                lockedMapWorldTransform {

                correctedTransform.columns.0 =
                    locked.columns.0

                correctedTransform.columns.1 =
                    locked.columns.1

                correctedTransform.columns.2 =
                    locked.columns.2

                correctedTransform.columns.3.y =
                    locked.columns.3.y
            }


            stabilizedMapWorldTransform =
                correctedTransform


            // RealityKit Entity updates on Main.
            DispatchQueue.main.async {

                self.localizeMapAnchor(
                    with:
                        correctedTransform
                )
            }


            print(
                String(
                    format:
                        "# MAP CORRECTED | Tag %d | measured %.3f m | applied %.3f m",
                    bestTag.stored.id,
                    averageDistance,
                    averageDistance
                        * self.mapCorrectionFactor
                )
            )
        }


        // MARK: - Reset Multi-Tag Localization

        func resetMultiTagLocalization() {
            isMapLocalized = false

            stabilizedMapWorldTransform =
                nil

            lockedMapWorldTransform =
                nil

            activeCorrectionTagID =
                nil

            correctionSamples
                .removeAll()

            stabilizedRobotPose =
                nil
        }


        // MARK: - Stabilize Robot Pose

        private func stabilizeRobotPose(
            _ pose:
                RobotPose
        ) -> RobotPose {

            guard let currentPose =
                stabilizedRobotPose
            else {

                stabilizedRobotPose =
                    pose

                return pose
            }


            let factor =
                robotPoseStabilizationFactor


            let position =
                simd_mix(
                    currentPose.position,
                    pose.position,
                    SIMD3<Float>(
                        repeating:
                            factor
                    )
                )


            let currentRotation =
                simd_quatf(
                    angle:
                        currentPose.rotation,

                    axis:
                        SIMD3<Float>(
                            0,
                            1,
                            0
                        )
                )


            let targetRotation =
                simd_quatf(
                    angle:
                        pose.rotation,

                    axis:
                        SIMD3<Float>(
                            0,
                            1,
                            0
                        )
                )


            let rotation =
                simd_slerp(
                    currentRotation,
                    targetRotation,
                    factor
                )


            let xAxis =
                rotation.act(
                    SIMD3<Float>(
                        1,
                        0,
                        0
                    )
                )


            let stabilizedPose =
                RobotPose(
                    position:
                        SIMD3<Float>(
                            position.x,
                            0,
                            position.z
                        ),

                    rotation:
                        // A positive Y quaternion rotates +X toward -Z.
                        atan2(
                            -xAxis.z,
                            xAxis.x
                        )
                )


            stabilizedRobotPose =
                stabilizedPose

            return stabilizedPose
        }
        
        // MARK: - Place AR Cube

        private func placeCube(
            for mapPose: AprilTagMapPose
        ) {

            // ARView must exist.
            guard let arView
            else {
                return
            }


            // --------------------------------------------------
            // Only one cube per AprilTag
            // --------------------------------------------------

            guard aprilTagAnchors[
                mapPose.id
            ] == nil

            else {
                return
            }


            // --------------------------------------------------
            // Cube
            // --------------------------------------------------

            let cubeSize:
                Float = 0.08


            let cube =
                ModelEntity(
                    mesh:
                        .generateBox(
                            size:
                                cubeSize
                        ),

                    materials: [
                        SimpleMaterial(
                            color:
                                .green,

                            isMetallic:
                                false
                        )
                    ]
                )


            // --------------------------------------------------
            // Anchor at detected AprilTag pose
            // --------------------------------------------------

            let anchor =
                AnchorEntity(
                    world:
                        mapPose.worldTransform
                )


            // --------------------------------------------------
            // Add cube
            // --------------------------------------------------

            anchor.addChild(
                cube
            )


            arView.scene.addAnchor(
                anchor
            )


            // --------------------------------------------------
            // Store anchor
            // --------------------------------------------------

            aprilTagAnchors[
                mapPose.id
            ] = anchor


            print(
                "# AR CUBE PLACED | TAG \(mapPose.id)"
            )
        }
        
        // MARK: - Localize Map Anchor

        private func localizeMapAnchor(
            with referenceWorldTransform:
                simd_float4x4
        ) {

            guard let mapAnchor
            else {
                return
            }

            let isFirstLocalization = !isMapLocalized
            isMapLocalized = true
            mapAnchor.setTransformMatrix(
                referenceWorldTransform,
                relativeTo:
                    nil
            )

            let mapRoot =
                ensureMapRoot(
                    in:
                        mapAnchor
                )


            if roadCourse != nil {
                if isFirstLocalization { syncRoadPreview(force: true) }
                if isFirstLocalization, let creationMapObjects {
                    updateRuntimeMapObjects(
                        creationMapObjects,
                        revealedTreeIDs: Set(creationMapObjects.filter { $0.type == .tree }.map(\.id)),
                        animates: false
                    )
                }
                if isFirstLocalization, let creationCoins {
                    updateCoins(creationCoins, animates: false)
                }
            } else {
                renderTrackIfNeeded(in: mapRoot)
            }

            attach(
                simulationRoot,
                to:
                    mapRoot
            )
            attach(ghostRoot, to: mapRoot)

            attach(
                occlusionRoot,
                to:
                    mapRoot
            )


            print(
                "# MAP ANCHOR LOCALIZED"
            )
        }


        private func ensureMapRoot(
            in mapAnchor: Entity
        ) -> Entity {

            if let mapRoot {
                return mapRoot
            }


            let mapRoot =
                Entity()

            mapRoot.name =
                "MapRoot"

            mapAnchor.addChild(
                mapRoot
            )

            self.mapRoot =
                mapRoot


            return mapRoot
        }


        private func renderTrackIfNeeded(
            in mapRoot: Entity
        ) {

            guard hasRenderedTrack == false,
                  let gameMap
            else {
                return
            }


            trackRenderer.render(
                trackPoints:
                    roadCourse?.storedTrackPoints() ?? gameMap.trackPoints,
                rawTrackPoints:
                    roadCourse?.storedRawPoints() ?? gameMap.rawTrackPoints,

                aprilTags:
                    gameMap.aprilTags,

                parent:
                    mapRoot
            )

            hasRenderedTrack =
                true
            renderedTrackPoints = roadCourse?.trackPoints ?? []
            renderedRawTrackPoints = roadCourse?.rawPoints
                ?? gameMap.rawTrackPoints.map { SIMD2<Float>($0.x, $0.z) }
        }


        // MARK: - Update Runtime Map Objects

        func updateRuntimeMapObjects(
            _ activeObjects:
                [PlacedMapObject],

            revealedTreeIDs:
                Set<UUID>,

            animates:
                Bool
        ) {

            guard let mapRoot
            else {
                return
            }


            // --------------------------------------------------
            // Active IDs
            // --------------------------------------------------

            let activeIDs =
                Set(
                    activeObjects.map {
                        $0.id
                    }
                )


            // --------------------------------------------------
            // Remove AR entities whose gameplay object disappeared
            // --------------------------------------------------

            let removedIDs =
                mapObjectEntities.keys.filter {
                    activeIDs.contains($0) == false
                }


            for id in removedIDs {

                mapObjectEntities[id]?
                    .removeFromParent()

                mapObjectEntities[id] =
                    nil

                animatedMapObjects.removeAll {
                    $0.entity.name == "ARMapObject-\(id)"
                }


                print(
                    "# AR OBJECT REMOVED | \(id)"
                )
            }


            // --------------------------------------------------
            // Add objects which do not yet exist in AR
            // --------------------------------------------------

            for object in activeObjects {

                guard mapObjectEntities[
                    object.id
                ] == nil
                else {

                    mapObjectEntities[object.id]?.position = mapObjectPosition(for: object)

                    if object.type == .tree {

                        revealTreeIfNeeded(
                            object:
                                object,

                            revealedTreeIDs:
                                revealedTreeIDs
                        )
                    }

                    continue
                }


                if object.type == .treeTrigger {

                    let marker =
                        makeTreeTriggerMarker(
                            for: object,
                            selected: object.id == selectedMapObjectID
                        )
                    if object.id == selectedMapObjectID && isMovingSelection {
                        setEntityOpacity(0.5, on: marker)
                    }

                    mapRoot.addChild(
                        marker
                    )

                    mapObjectEntities[
                        object.id
                    ] =
                        marker

                    print(
                        "# AR OBJECT ADDED | \(object.type.name)"
                    )

                    continue
                }


                guard let modelName =
                    object.type.modelName
                else {
                    continue
                }


                do {
                    guard let objectRoot = try ARMapObjectContent.makeEntity(
                        for: object, selected: object.id == selectedMapObjectID
                    ) else {
                        continue
                    }
                    if object.id == selectedMapObjectID && isMovingSelection {
                        setEntityOpacity(0.5, on: objectRoot)
                    }

                    if object.type == .tree {
                        if revealedTreeIDs.contains(object.id) {
                            revealedTreeEntityIDs.insert(object.id)
                        } else {
                            objectRoot.isEnabled = false
                        }
                    }

                    mapRoot.addChild(objectRoot)
                    mapObjectEntities[object.id] = objectRoot

                    if animates, let animation = ARMapObjectContent.animation(
                        for: object,
                        entity: objectRoot,
                        phase: Float(animatedMapObjects.count) * 0.7
                    ) {
                        animatedMapObjects.append(animation)
                        startMapObjectAnimationIfNeeded()
                    }

                    print("# AR OBJECT ADDED | \(object.type.name)")

                } catch {

                    print(
                        "# AR OBJECT LOAD FAILED | \(modelName) | \(error)"
                    )
                }
            }

            updateCollisionDebugCircles(
                for:
                    activeObjects,

                in:
                    mapRoot
            )
        }


        private func revealTreeIfNeeded(
            object:
                PlacedMapObject,

            revealedTreeIDs:
                Set<UUID>
        ) {

            guard object.type == .tree,
                  revealedTreeIDs.contains(
                    object.id
                  ),
                  revealedTreeEntityIDs.contains(
                    object.id
                  ) == false,
                  let entity =
                    mapObjectEntities[
                        object.id
                    ]
            else {
                return
            }

            revealedTreeEntityIDs.insert(
                object.id
            )

            entity.isEnabled =
                true

            let finalScale =
                entity.scale

            entity.scale =
                finalScale
                * 0.05

            growingTrees[
                object.id
            ] =
                GrowingTree(
                    entity:
                        entity,
                    finalScale:
                        finalScale,
                    baseOrientation:
                        entity.orientation
                )

            startMapObjectAnimationIfNeeded()
        }


        private func mapObjectPosition(
            for object:
                PlacedMapObject
        ) -> SIMD3<Float> {

            SIMD3<Float>(
                object.x,
                ARMapObjectContent.height(for: object.type),
                object.z
            )
        }


        private func makeTreeTriggerMarker(
            for object:
                PlacedMapObject,
            selected: Bool = false
        ) -> Entity {

            let mesh =
                MeshResource.compatibleCylinder(
                    height:
                        0.004,
                    radius:
                        object.type.triggerRadius ?? 0.18
                )

            let material = UnlitMaterial(
                color: selected ? .magenta
                    : UIColor(displayP3Red: 0.262, green: 0.122, blue: 0.0003, alpha: 1)
            )

            let marker =
                ModelEntity(
                    mesh:
                        mesh,
                    materials:
                        [
                            material
                        ]
                )

            let label = ModelEntity(
                mesh: .generateText(
                    "Tree Trigger",
                    extrusionDepth: 0.001,
                    font: .systemFont(ofSize: 0.025, weight: .semibold)
                ),
                materials: [UnlitMaterial(color: .white)]
            )
            let labelCenter = label.visualBounds(relativeTo: label).center
            label.orientation = simd_quatf(
                angle: -.pi / 2,
                axis: SIMD3<Float>(1, 0, 0)
            )
            label.position = SIMD3<Float>(
                -labelCenter.x,
                0.007,
                labelCenter.y
            )
            marker.addChild(label)

            marker.name =
                "ARMapObject-\(object.id)"

            marker.position =
                mapObjectPosition(
                    for:
                        object
                )

            return marker
        }


        // MARK: - Collision Debug Circles

        private struct CollisionDebugShape {
            let kind: String
            let radius: Float
            let boxSize: SIMD2<Float>?
            let color: UIColor
            let yOffset: Float
        }

        private func collisionDebugShapes(for type: MapObjectType) -> [CollisionDebugShape] {
            var shapes: [CollisionDebugShape] = []
            if type != .tree && type != .treeTrigger,
               let radius = type.triggerRadius {
                shapes.append(CollisionDebugShape(
                    kind: "trigger", radius: radius, boxSize: nil,
                    color: type == .oil ? .orange : .red, yOffset: 0.012
                ))
            }
            if let radius = type.blockingRadius {
                shapes.append(CollisionDebugShape(
                    kind: "blocking", radius: radius,
                    boxSize: type.blockingBoxSize, color: .red, yOffset: 0.032
                ))
            }
            return shapes
        }

        private func updateCollisionDebugCircles(
            for objects:
                [PlacedMapObject],

            in mapRoot:
                Entity
        ) {

            guard showsCollisionDebugCircles
            else {

                clearCollisionDebugCircles()

                return
            }

            var activeDebugIDs:
                Set<String> = []

            for (index, object) in objects.enumerated() {
                let layerOffset = Float(index) * 0.004
                for shape in collisionDebugShapes(for: object.type) {
                    let id = collisionDebugCircleID(object: object, kind: shape.kind)
                    activeDebugIDs.insert(id)
                    updateCollisionDebugCircle(
                        id: id, object: object, radius: shape.radius,
                        yOffset: shape.yOffset + layerOffset,
                        color: shape.color, boxSize: shape.boxSize, in: mapRoot
                    )
                }
            }

            for id in collisionDebugCircleEntities.keys
                .filter({
                    activeDebugIDs.contains(
                        $0
                    ) == false
                }) {

                collisionDebugCircleEntities[
                    id
                ]?
                .removeFromParent()

                collisionDebugCircleEntities[
                    id
                ] =
                    nil
            }
        }


        private func updateCollisionDebugCircle(
            id: String,
            object: PlacedMapObject,
            radius: Float,
            yOffset: Float,
            color: UIColor = .red,
            boxSize: SIMD2<Float>? = nil,
            in mapRoot: Entity
        ) {
            if let entity = collisionDebugCircleEntities[id] {
                entity.position = collisionDebugCirclePosition(
                    for: object, yOffset: yOffset
                )
                return
            }

            let shape = makeCollisionDebugCircle(
                radius: radius, color: color, boxSize: boxSize
            )
            shape.name = id
            shape.position = collisionDebugCirclePosition(for: object, yOffset: yOffset)
            shape.orientation = simd_quatf(
                angle: object.rotation + object.type.blockingBoxRotationOffset,
                axis: SIMD3<Float>(0, 1, 0)
            )
            mapRoot.addChild(shape)
            collisionDebugCircleEntities[id] = shape
        }

        private func makeCollisionDebugCircle(
            radius: Float,
            color: UIColor = .red,
            boxSize: SIMD2<Float>? = nil
        ) -> Entity {
            // A single flat surface avoids transparent front/back faces fighting each other.
            let mesh: MeshResource
            if let boxSize {
                mesh = .generatePlane(width: boxSize.x, depth: boxSize.y)
            } else {
                mesh = .generatePlane(
                    width: radius * 2, depth: radius * 2, cornerRadius: radius
                )
            }
            var material = UnlitMaterial(color: color)
            material.blending = .transparent(opacity: .init(floatLiteral: 0.2))
            return ModelEntity(mesh: mesh, materials: [material])
        }

        private func collisionDebugCirclePosition(
            for object:
                PlacedMapObject,

            yOffset:
                Float
        ) -> SIMD3<Float> {

            mapObjectPosition(
                for:
                    object
            )
            + SIMD3<Float>(
                0,
                yOffset,
                0
            )
        }


        private func collisionDebugCircleID(
            object:
                PlacedMapObject,

            kind:
                String
        ) -> String {

            "CollisionDebug-\(kind)-\(object.id.uuidString)"
        }


        private func clearCollisionDebugCircles() {

            for entity in collisionDebugCircleEntities.values {

                entity.removeFromParent()
            }

            collisionDebugCircleEntities
                .removeAll()
        }


        // MARK: - Update Shit Dots

        func updateShitDots(
            _ dots:
                [ShitDot]
        ) {

            guard let mapRoot
            else {
                return
            }


            // Remove dots which no longer exist.
            let activeIDs =
                Set(
                    dots.map {
                        $0.id
                    }
                )


            for id in shitDotEntities.keys
                where activeIDs.contains(id) == false {

                shitDotEntities[id]?
                    .removeFromParent()

                shitDotEntities[id] =
                    nil
            }


            // Add new dots.
            for dot in dots {

                guard shitDotEntities[
                    dot.id
                ] == nil

                else {
                    continue
                }


                let mesh =
                    MeshResource.compatibleCylinder(
                        height:
                            0.003,

                        radius:
                            dot.radius
                    )


                let material =
                    SimpleMaterial(
                        color:
                            .brown,

                        isMetallic:
                            false
                    )


                let entity =
                    ModelEntity(
                        mesh:
                            mesh,

                        materials:
                            [
                                material
                            ]
                    )


                entity.position =
                    SIMD3<Float>(
                        dot.position.x,

                        // Slightly above the road.
                        0.001,

                        dot.position.y
                    )


                mapRoot.addChild(
                    entity
                )


                shitDotEntities[
                    dot.id
                ] =
                    entity
            }
        }


        // MARK: - Update Coins

        func updateCoins(
            _ coins:
                [GameCoin],
            animates: Bool
        ) {

            coinRenderer.update(
                coins:
                    coins,

                parent:
                    mapRoot,

                mapAnchor:
                    mapAnchor,

                arView:
                    arView,

                animates:
                    animates
            )
        }


        // ======================================================
        // MARK: - Update Runtime Eggs
        // ======================================================

        func updateEggs(
            _ eggs:
                [RuntimeEgg],

            robotPose:
                RobotPose?
        ) {

            guard let mapRoot
            else {
                return
            }


            let eggCups =
                gameMap?
                    .mapObjects
                    .filter {

                        $0.type
                            == .eggCup
                    }
                ?? []


            eggRenderer.update(
                eggs:
                    eggs,

                robotPose:
                    robotPose,

                eggCups:
                    eggCups,

                parent:
                    mapRoot
            )
        }


        func clearRuntimeGameARContent() {

            for entity in mapObjectEntities.values {

                entity.removeFromParent()
            }

            mapObjectEntities
                .removeAll()

            clearCollisionDebugCircles()

            revealedTreeEntityIDs
                .removeAll()

            growingTrees
                .removeAll()

            for entity in shitDotEntities.values {

                entity.removeFromParent()
            }

            shitDotEntities
                .removeAll()

            coinRenderer
                .clear()

            eggRenderer
                .clear()
        }


        private func startMapObjectAnimationIfNeeded() {

            guard mapObjectAnimationSubscription == nil,
                  let arView
            else {
                return
            }


            mapObjectAnimationSubscription =
                arView.scene.subscribe(
                    to:
                        SceneEvents.Update.self
                ) { [weak self] event in

                    guard let self
                    else {
                        return
                    }


                    self.mapObjectAnimationTime +=
                        Float(
                            event.deltaTime
                        )


                    let treeIDs =
                        Array(
                            self.growingTrees.keys
                        )

                    for id in treeIDs {

                        guard var tree =
                            self.growingTrees[
                                id
                            ]
                        else {
                            continue
                        }

                        tree.elapsed +=
                            Float(
                                event.deltaTime
                            )

                        let duration:
                            Float = 1.0

                        let progress =
                            min(
                                tree.elapsed
                                / duration,
                                1
                            )

                        let growth =
                            1
                            - pow(
                                1 - progress,
                                3
                            )

                        let bounce =
                            sin(
                                progress
                                * .pi
                                * 3
                            )
                            * (1 - progress)
                            * 0.12

                        let scale =
                            max(
                                0.05,
                                growth
                                + bounce
                            )

                        tree.entity.scale =
                            tree.finalScale
                            * scale

                        let wiggle =
                            sin(
                                progress
                                * .pi
                                * 6
                            )
                            * (1 - progress)
                            * 0.12

                        tree.entity.orientation =
                            simd_quatf(
                                angle:
                                    wiggle,
                                axis:
                                    SIMD3<Float>(
                                        0,
                                        0,
                                        1
                                    )
                            )
                            * tree.baseOrientation

                        if progress >= 1 {

                            tree.entity.scale =
                                tree.finalScale

                            tree.entity.orientation =
                                tree.baseOrientation

                            self.growingTrees[
                                id
                            ] =
                                nil

                        } else {

                            self.growingTrees[
                                id
                            ] =
                                tree
                        }
                    }


                    ARMapObjectContent.animate(
                        self.animatedMapObjects,
                        at: self.mapObjectAnimationTime
                    )
                }
        }


        // MARK: - Attach Entity

        private func attach(
            _ entity:
                Entity?,

            to parent:
                Entity?
        ) {

            guard
                let entity,
                let parent,
                entity.parent !== parent
            else {
                return
            }


            entity.removeFromParent()

            parent.addChild(
                entity
            )
        }
        



    }
}
