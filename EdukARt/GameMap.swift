//
//  GameMap.swift
//  EdukARt-Rebuild
//
//  Represents a persistent game environment.
//
//  AprilTag positions define the physical map coordinate
//  system. Track points are stored in the same coordinate
//  system and are independent of the current ARKit session.
//

import Foundation


// MARK: - Game Map

struct GameMap:
    Identifiable,
    Codable {

    let id:
        UUID

    var name:
        String

    let createdAt:
        Date

    let referenceTagID:
        Int

    var aprilTags:
        [StoredAprilTag]
    
    var mapObjects:
        [PlacedMapObject]

    // Final normalized track centerline.
    //
    // These are NOT the raw finger input points.
    var trackPoints:
        [StoredTrackPoint]

    var rawTrackPoints: [StoredTrackPoint]
    
    

    // MARK: - Init

    init(
        id: UUID = UUID(),
        name: String,
        createdAt: Date = Date(),
        referenceTagID: Int,
        aprilTags: [StoredAprilTag],
        trackPoints: [StoredTrackPoint] = [],
        rawTrackPoints: [StoredTrackPoint] = [],
        mapObjects: [PlacedMapObject] = []
    ) {

        self.id =
            id

        self.name =
            name

        self.createdAt =
            createdAt

        self.referenceTagID =
            referenceTagID

        self.aprilTags =
            aprilTags

        self.trackPoints =
            trackPoints

        self.rawTrackPoints = rawTrackPoints
        
        self.mapObjects =
                mapObjects
    }


    // MARK: - Codable

    private enum CodingKeys:
        String,
        CodingKey {

        case id
        case name
        case createdAt
        case referenceTagID
        case aprilTags
        case trackPoints
        case rawTrackPoints
        case mapObjects
    }


    init(
        from decoder: Decoder
    ) throws {

        let container =
            try decoder.container(
                keyedBy:
                    CodingKeys.self
            )


        id =
            try container.decode(
                UUID.self,
                forKey:
                    .id
            )

        name =
            try container.decode(
                String.self,
                forKey:
                    .name
            )

        createdAt =
            try container.decode(
                Date.self,
                forKey:
                    .createdAt
            )

        referenceTagID =
            try container.decode(
                Int.self,
                forKey:
                    .referenceTagID
            )

        aprilTags =
            try container.decode(
                [StoredAprilTag].self,
                forKey:
                    .aprilTags
            )


        // Existing maps created before track support
        // simply receive an empty track.
        trackPoints =
            try container.decodeIfPresent(
                [StoredTrackPoint].self,
                forKey:
                    .trackPoints
            )
            ?? []

        rawTrackPoints = try container.decode(
            [StoredTrackPoint].self, forKey: .rawTrackPoints
        )

        mapObjects =
            try container.decodeIfPresent(
                [PlacedMapObject].self,
                forKey:
                    .mapObjects
            )
            ?? []
    }
}


// MARK: - Stored AprilTag

struct StoredAprilTag:
    Identifiable,
    Codable {

    let id:
        Int

    let x:
        Float

    let z:
        Float

    let rotation:
        Float
}


// MARK: - Stored Track Point

struct StoredTrackPoint:
    Codable {

    let x:
        Float

    let z:
        Float
}



// MARK: - Map Object Type

enum MapObjectType:
    String,
    Codable,
    CaseIterable {

    // Items
    case itembox
    case eggs
    case eggCup
    case shit

    // Obstacles
    case tree
    case water
    case rock
    case oil
    case treeTrigger


    init(
        from decoder:
            Decoder
    ) throws {

        let container =
            try decoder.singleValueContainer()

        let rawValue =
            try container.decode(
                String.self
            )

        switch rawValue {

        case "eggCup":
            self =
                .eggCup

        default:
            guard let type =
                Self(
                    rawValue:
                        rawValue
                )
            else {
                throw DecodingError.dataCorruptedError(
                    in:
                        container,
                    debugDescription:
                        "Invalid map object type: \(rawValue)"
                )
            }

            self =
                type
        }
    }


    func encode(
        to encoder:
            Encoder
    ) throws {

        var container =
            encoder.singleValueContainer()

        try container.encode(
            rawValue
        )
    }


    var symbol: String {

        switch self {

        case .eggCup:
            "🪺"

        case .eggs:
            "🥚"

        case .shit:
            "💩"

        case .itembox:
            "🎁"

        case .oil:
            "🛢"

        case .water:
            "💧"

        case .rock:
            "🪨"

        case .tree:
            "🌳"

        case .treeTrigger:
            "🌳"

        }
    }


    var name: String {

        switch self {

        case .eggCup:
            "Egg Cup"

        case .eggs:
            "Eggs"

        case .shit:
            "Shit"

        case .itembox:
            "Itembox"

        case .oil:
            "Oil"

        case .water:
            "Water"

        case .rock:
            "Rock"

        case .tree:
            "Tree"

        case .treeTrigger:
            "Tree Trigger"

        }
    }
    
    
    // MARK: - Classification

    var isObstacle: Bool {

        switch self {

        case .oil,
             .water,
             .rock,
             .tree,
             .treeTrigger:
            true

        default:
            false
        }
    }
    
    // MARK: - Trigger Collision

    var triggerRadius: Float? {

        switch self {

        case .eggCup:
            return 0.138 // Another 15% larger

        case .eggs:
            return 0.07 // 30% smaller collision radius

        case .shit:
            return 0.07776 // Another 10% smaller

        case .itembox:
            return 0.108 // 10% smaller

        case .oil:
            return 0.18 // ToDo: size

        case .water:
            return 0.32 // Matches the lake's 20% smaller size.

        case .rock:
            return nil

        case .tree:
            return 0.072 // 20% smaller collision radius

        case .treeTrigger:
            return 0.18 // ToDo: size

        }
    }


    // MARK: - Blocking Collision

    var blockingRadius: Float? {

        switch self {

        case .oil:
            return 0.07 // ToDo: size

        case .rock:
            return 0.15 // Broad-phase radius; precise collision uses blockingBoxSize.

        case .tree:
            return 0.072 // 20% smaller collision radius

        default:
            return nil
        }
    }


    // Adjust these two dimensions after inspecting the stone on device.
    var blockingBoxSize: SIMD2<Float>? {
        self == .rock ? SIMD2<Float>(0.42, 0.18) : nil
    }

    var blockingBoxRotationOffset: Float {
        self == .rock ? -.pi / 4 : 0
    }

    var arModelScale: Float {

        switch self {

        case .eggCup:
            return 0.2 // ToDo: size

        case .eggs:
            return 0.2 // ToDo: size

        case .oil:
            return 0.15 // ToDo: size

        case .itembox:
            return 0.8 // ToDo: size

        case .water:
            return 0.08 // 20% smaller lake.

        default:
            return 0.3 // ToDo: size
        }
    }
    
    // MARK: - AR Model

    var modelName: String? {

        switch self {

        case .shit:
            "Shit"

        case .oil:
            "Oil"

        case .itembox:
            "Itembox"

        case .rock:
            "Stonehendge"

        case .eggs:
            "Egg"

        case .eggCup:
            "mrz" // ToDo: size

        case .tree:
            "tree"

        case .water:
            "water"

        case .treeTrigger:
            nil
        }
    }
    
   
}


// MARK: - Placed Map Object

struct PlacedMapObject:
    Identifiable,
    Codable {

    let id:
        UUID

    let type:
        MapObjectType

    var x:
        Float // ToDo: position

    var z:
        Float // ToDo: position

    var rotation:
        Float // ToDo: rotation


    init(
        id: UUID = UUID(),
        type: MapObjectType,
        x: Float,
        z: Float,
        rotation: Float = 0
    ) {

        self.id =
            id

        self.type =
            type

        self.x =
            x

        self.z =
            z

        self.rotation =
            rotation
    }
}

enum MapObjectPlacement {
    static func add(
        _ type: MapObjectType,
        at point: SIMD2<Float>,
        rotation: Float = 0,
        to objects: inout [PlacedMapObject]
    ) {
        objects.append(PlacedMapObject(
            type: type, x: point.x, z: point.y, rotation: rotation
        ))
    }

    static func addTree(
        at tree: SIMD2<Float>,
        trigger: SIMD2<Float>,
        rotation: Float,
        to objects: inout [PlacedMapObject]
    ) {
        add(.tree, at: tree, rotation: rotation, to: &objects)
        add(.treeTrigger, at: trigger, rotation: rotation, to: &objects)
    }

    @discardableResult
    static func remove(id: UUID, from objects: inout [PlacedMapObject]) -> MapObjectType? {
        guard let index = objects.firstIndex(where: { $0.id == id }) else { return nil }
        let type = objects[index].type
        let partner: Int?
        if type == .tree, index + 1 < objects.count,
           objects[index + 1].type == .treeTrigger {
            partner = index + 1
        } else if type == .treeTrigger, index > 0,
                  objects[index - 1].type == .tree {
            partner = index - 1
        } else {
            partner = nil
        }
        if let partner { objects.remove(at: partner) }
        objects.removeAll { $0.id == id }
        return type
    }
}
