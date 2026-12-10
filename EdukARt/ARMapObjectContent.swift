import RealityKit
import simd
import UIKit

struct ARAnimatedMapObject {
    let entity: Entity
    let type: MapObjectType
    let basePosition: SIMD3<Float>
    let baseOrientation: simd_quatf
    let phase: Float
}

enum ARMapObjectContent {
    static func height(for type: MapObjectType) -> Float {
        switch type {
        case .water:
            ARLayerHeights.water
        case .tree, .rock, .oil:
            ARLayerHeights.groundObstacle
        case .treeTrigger:
            ARLayerHeights.groundObstacle + 0.002
        default:
            0
        }
    }

    static func makeEntity(for object: PlacedMapObject, selected: Bool = false) throws -> Entity? {
        guard let modelName = object.type.modelName else { return nil }
        let model = try Entity.load(named: modelName)
        if object.type == .eggs || object.type == .eggCup {
            makeWhite(model)
        }
        if object.type == .tree,
           let trunk = model.findEntity(named: "cartoon_tree_round_trunk"),
           let branches = model.findEntity(named: "cartoon_tree_round_branches") {
            // The USDZ is Z-up. Stretch only the trunk and move the unchanged canopy above it.
            let trunkTop = trunk.visualBounds(relativeTo: trunk.parent).max.z
            branches.position.z += 0.5 * (trunkTop - trunk.position.z)
            trunk.scale.z *= 1.5
        }
        if selected { recolor(model, to: .magenta) }
        model.scale *= SIMD3<Float>(repeating: object.type.arModelScale)

        let root = Entity()
        root.name = "ARMapObject-\(object.id)"
        root.position = SIMD3<Float>(object.x, height(for: object.type), object.z)
        let rotation = object.rotation + (object.type == .eggCup ? .pi : 0)
        root.orientation = simd_quatf(angle: rotation, axis: SIMD3<Float>(0, 1, 0))
        root.addChild(model)
        return root
    }

    static func makeWhite(_ entity: Entity) {
        recolor(entity, to: .white)
    }

    private static func recolor(_ entity: Entity, to color: UIColor) {
        if let modelEntity = entity as? ModelEntity,
           var model = modelEntity.model {
            model.materials = model.materials.map { _ in
                SimpleMaterial(color: color, isMetallic: false)
            }
            modelEntity.model = model
        }
        for child in entity.children {
            recolor(child, to: color)
        }
    }

    static func animation(
        for object: PlacedMapObject,
        entity: Entity,
        phase: Float
    ) -> ARAnimatedMapObject? {
        switch object.type {
        case .oil, .eggCup, .rock, .tree, .treeTrigger:
            return nil
        default:
            break
        }
        return ARAnimatedMapObject(
            entity: entity,
            type: object.type,
            basePosition: entity.position,
            baseOrientation: entity.orientation,
            phase: phase
        )
    }

    static func animate(_ objects: [ARAnimatedMapObject], at elapsedTime: Float) {
        for object in objects {
            let time = elapsedTime + object.phase

            if object.type == .eggs {
                let height = max(0, sin(time * 5)) * 0.03
                object.entity.position = object.basePosition + SIMD3<Float>(0, height, 0)
                object.entity.orientation = object.baseOrientation
            } else if object.type == .water {
                object.entity.position = object.basePosition
                object.entity.orientation = simd_quatf(
                    angle: time * 0.35,
                    axis: SIMD3<Float>(0, 1, 0)
                ) * object.baseOrientation
            } else {
                object.entity.position = object.basePosition
                    + SIMD3<Float>(0, sin(time * 3.2) * 0.018, 0)
                object.entity.orientation = simd_quatf(
                    angle: sin(time * 4) * 0.10,
                    axis: SIMD3<Float>(0, 1, 0)
                ) * object.baseOrientation
            }
        }
    }
}
