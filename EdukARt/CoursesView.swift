//
//  CoursesView.swift
//  EdukARt-Rebuild
//
//  Created by Sina Steinmüller on 20.08.26.
//

import SwiftUI

struct CoursesView: View {

    @ObservedObject var eduardModelStore: EduardModelStore
    @ObservedObject var controller: RobotController
    @ObservedObject var gameMapStore: GameMapStore

    @StateObject private var mapBuilder = AprilTagMapBuilder()

    @State private var editingMap: GameMap?
    @State private var selectedMapID: GameMap.ID?
    @State private var isShowingEditView = false

    var body: some View {
        MapMenuBackground {
            MapMenuPanel(fillsHeight: true) {
                Text("Courses")
                    .mapMenuTitleStyle()

                NavigationLink {
                    CreateMapView(
                        eduardModelStore: eduardModelStore,
                        controller: controller,
                        mapBuilder: mapBuilder,
                        gameMapStore: gameMapStore
                    )
                } label: {
                    Text("Create Course")
                }
                .buttonStyle(MapMenuButtonStyle(color: Color("BrandGreen")))

                Text("Saved Maps")
                    .font(.headline)
                    .foregroundStyle(.white)

                Text("Select a course to edit it, or swipe to edit or delete.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.65))

                SavedMapsListView(
                    gameMapStore: gameMapStore,
                    selectedMapID: selectedMapID,
                    onSelect: { selectedMapID = $0.id },
                    showsCourseActions: true,
                    onEdit: beginEditing,
                    onDelete: gameMapStore.delete
                )

                if let selectedMap = gameMapStore.maps.first(where: { $0.id == selectedMapID }) {
                    Button("Edit Course") { beginEditing(selectedMap) }
                        .buttonStyle(MapMenuButtonStyle(color: Color("BrandGreen")))
                }
            }
            .padding(.bottom, 50)
        }
        .onAppear {

            controller.resetForManualControl()
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(
            isPresented:
                $isShowingEditView
        ) {

            if let editingMap {

                CreateMapView(
                    eduardModelStore:
                        eduardModelStore,

                    controller:
                        controller,

                    mapBuilder:
                        mapBuilder,

                    gameMapStore:
                        gameMapStore,

                    editingMap:
                        editingMap
                )

            } else {

                EmptyView()
            }
        }
    }

    private func beginEditing(_ map: GameMap) {

        editingMap =
            map

        isShowingEditView =
            true
    }
}

#Preview {
    CoursesView(
        eduardModelStore: EduardModelStore(),
        controller: RobotController(),
        gameMapStore: GameMapStore()
    )
}
