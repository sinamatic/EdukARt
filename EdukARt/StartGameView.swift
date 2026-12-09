//
//  StartGameView.swift
//  EdukARt-Rebuild
//
//  Created by Sina Steinmüller on 20.08.26.
//

import SwiftUI

struct StartGameView: View {

    @ObservedObject var eduardModelStore: EduardModelStore
    @ObservedObject var controller: RobotController
    @ObservedObject var gameMapStore: GameMapStore

    @State private var selectedMapID: GameMap.ID?

    private var selectedMap: GameMap? {
        gameMapStore.maps.first { $0.id == selectedMapID }
    }

    var body: some View {
        MapMenuBackground {
            VStack(spacing: 20) {
                MapMenuPanel {
                    Text("Select Course")
                        .mapMenuTitleStyle()

                    Text("Select a Course to start the game or go to Courses to create or edit them.")
                        .mapMenuSubtitleStyle()

                    SavedMapsListView(
                        gameMapStore: gameMapStore,
                        selectedMapID: selectedMapID,
                        onSelect: { selectedMapID = $0.id }
                    )
                }

                Spacer(minLength: 12)

                VStack(spacing: 12) {
                    NavigationLink {
                        CoursesView(
                            eduardModelStore: eduardModelStore,
                            controller: controller,
                            gameMapStore: gameMapStore
                        )
                    } label: {
                        Text("Edit Courses")
                    }
                    .buttonStyle(MapMenuButtonStyle(color: Color("BlackOverlay")))

                    NavigationLink {
                        ExampleARView(
                            eduardModelStore: eduardModelStore,
                            controller: controller
                        )
                    } label: {
                        Text("Start without Map")
                    }
                    .buttonStyle(MapMenuButtonStyle(color: Color("BlackOverlay")))

                    if let selectedMap {
                        NavigationLink {
                            GameView(
                                map:
                                    selectedMap,

                                eduardModelStore:
                                    eduardModelStore,

                                controller:
                                    controller
                            )
                        } label: {
                            Text("Start Game")
                        }
                        .buttonStyle(MapMenuButtonStyle(color: Color("BrandGreen")))
                        .accessibilityLabel("Start Game with \(selectedMap.name)")
                    }
                }
                .padding(.bottom, 96)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            controller.resetForManualControl()
            selectFirstMapIfNeeded()
        }
        .onChange(of: gameMapStore.maps.count) { _, _ in
            selectFirstMapIfNeeded()
        }
    }

    private func selectFirstMapIfNeeded() {
        guard gameMapStore.maps.contains(where: { $0.id == selectedMapID }) == false else {
            return
        }

        selectedMapID = gameMapStore.maps.last?.id
    }
}

struct MapMenuBackground<Content: View>: View {

    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            if DeviceLayout.isPad {
                IPadKeyvisualBackground()
                    .ignoresSafeArea()
            } else {
                Image("Keyvisual")
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
            }

            Color.black
                .opacity(0.58)
                .ignoresSafeArea()

            if DeviceLayout.isPad {
                content
                    .frame(maxWidth: 680)
                    .padding(.horizontal, 40)
                    .padding(.top, 120)
                    .padding(.bottom, 60)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                content
                    .padding(.horizontal, 30)
                    .padding(.top, 192)
            }
        }
    }
}

struct MapMenuPanel<Content: View>: View {

    var fillsHeight = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            content
        }
        .frame(maxHeight: fillsHeight ? .infinity : nil, alignment: .top)
        .padding(18)
        .background(Color.black.opacity(0.76))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}

struct SavedMapsListView: View {

    @ObservedObject var gameMapStore: GameMapStore

    var selectedMapID: GameMap.ID?
    var onSelect: ((GameMap) -> Void)?
    var showsCourseActions = false
    var onEdit: ((GameMap) -> Void)?
    var onDelete: ((GameMap) -> Void)?

    var body: some View {
        Group {
            if gameMapStore.maps.isEmpty {
                Text("No saved maps yet")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Color("BlackOverlay"))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                List {
                    ForEach(gameMapStore.maps.reversed()) { map in
                        mapRow(for: map)
                            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if showsCourseActions {
                                    Button("Delete", role: .destructive) {
                                        onDelete?(map)
                                    }

                                    Button("Edit") {
                                        onEdit?(map)
                                    }
                                    .tint(Color("BrandGreen"))
                                }
                            }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .frame(maxHeight: 366)
            }
        }
    }

    @ViewBuilder
    private func mapRow(for map: GameMap) -> some View {
        if let onSelect {
            Button {
                onSelect(map)
            } label: {
                MapCardView(
                    map: map,
                    isSelected: selectedMapID == map.id
                )
            }
            .buttonStyle(.plain)
        } else {
            MapCardView(
                map: map,
                isSelected: selectedMapID == map.id
            )
        }
    }
}

struct MapCardView: View {

    let map: GameMap
    let isSelected: Bool
    @State private var rideCount = 0

    var body: some View {
        HStack(spacing: 12) {
            StoredGameMapView(map: map)
                .frame(width: 86, height: 86)

            VStack(alignment: .leading, spacing: 7) {
                Text(map.name)
                    .font(.headline)
                    .foregroundStyle(.white)

                Text("Coins \(GameController.generateCoins(from: map.trackPoints).count) | Items & Obstacles \(map.mapObjects.filter { $0.type != .treeTrigger }.count)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))

                Text("Created \(map.createdAt.formatted(date: .abbreviated, time: .omitted)) | Rides \(rideCount)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))
            }

            Spacer()
        }
        .padding(12)
        .background(
            isSelected
            ? Color("BrandGreen").opacity(0.42)
            : Color("BlackOverlay")
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(
                    Color("BrandGreen"),
                    lineWidth: isSelected ? 3 : 1.5
                )
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .onAppear { rideCount = GameMapStore.rideCount(for: map) }
    }
}

struct MapMenuButtonStyle: ButtonStyle {

    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity)
            .foregroundStyle(.white)
            .padding()
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension Text {

    func mapMenuTitleStyle() -> some View {
        font(.largeTitle.bold())
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 10)
    }

    func mapMenuSubtitleStyle() -> some View {
        font(.subheadline)
            .multilineTextAlignment(.center)
            .foregroundStyle(.white.opacity(0.75))
            .frame(maxWidth: .infinity)
    }
}

#Preview {
    StartGameView(
        eduardModelStore: EduardModelStore(),
        controller: RobotController(),
        gameMapStore: GameMapStore()
    )
}
