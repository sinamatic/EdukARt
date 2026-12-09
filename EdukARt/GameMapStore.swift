//
//  GameMapStore.swift
//  EdukARt-Rebuild
//
//  Stores and loads the game maps created by the user.
//

import Foundation
import Combine

// MARK: - Game Map Store

@MainActor
final class GameMapStore:
    ObservableObject {

    @Published private(set)
    var maps:
        [GameMap] = []


    private let fileURL:
        URL


    // MARK: - Init

    init() {

        let documentsDirectory =
            FileManager.default.urls(
                for:
                    .documentDirectory,
                in:
                    .userDomainMask
            )[0]


        fileURL =
            documentsDirectory
                .appendingPathComponent(
                    "game-maps.json"
                )


        load()
    }


    // MARK: - Save Map

    func save(
        _ map: GameMap
    ) {

        if let index =
            maps.firstIndex(
                where: {
                    $0.id == map.id
                }
            ) {

            maps[index] =
                map

        } else {

            maps.append(
                map
            )
        }


        saveToDisk()
    }

    func shareFile(for map: GameMap) throws -> URL {
        let filename = map.name.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(filename)-\(map.id.uuidString).json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(map).write(to: url, options: .atomic)
        return url
    }

    func importCourses(from url: URL) throws {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        let importedMaps: [GameMap]
        if let map = try? decoder.decode(GameMap.self, from: data) {
            importedMaps = [map]
        } else {
            importedMaps = try decoder.decode([GameMap].self, from: data)
        }

        for map in importedMaps {
            // An imported course is a new copy, so it cannot overwrite a local course.
            maps.append(GameMap(
                name: map.name,
                createdAt: map.createdAt,
                referenceTagID: map.referenceTagID,
                aprilTags: map.aprilTags,
                trackPoints: map.trackPoints,
                rawTrackPoints: map.rawTrackPoints,
                mapObjects: map.mapObjects
            ))
        }
        saveToDisk()
    }


    static func rideCount(for map: GameMap) -> Int {
        UserDefaults.standard.integer(forKey: "rides-\(map.id.uuidString)")
    }

    static func recordRide(for map: GameMap) {
        let key = "rides-\(map.id.uuidString)"
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: key) + 1, forKey: key)
    }

    // MARK: - Delete Map

    func delete(
        _ map: GameMap
    ) {

        maps.removeAll {
            $0.id == map.id
        }
        UserDefaults.standard.removeObject(forKey: "rides-\(map.id.uuidString)")

        saveToDisk()
    }


    // MARK: - Load

    private func load() {

        guard
            let data =
                try? Data(
                    contentsOf:
                        fileURL
                ),

            let savedMaps =
                try? JSONDecoder()
                    .decode(
                        [GameMap].self,
                        from:
                            data
                    )

        else {
            return
        }


        maps =
            savedMaps
    }


    // MARK: - Save to Disk

    private func saveToDisk() {

        guard let data =
            try? JSONEncoder()
                .encode(
                    maps
                )

        else {
            return
        }


        try? data.write(
            to:
                fileURL,

            options:
                .atomic
        )
    }
}
