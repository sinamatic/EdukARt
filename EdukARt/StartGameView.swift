//
//  StartGameView.swift
//  EdukARt-Rebuild
//
//  Created by Sina Steinmüller on 20.08.26.
//

import SwiftUI
import UniformTypeIdentifiers

struct StartGameView: View {

    @ObservedObject var eduardModelStore: EduardModelStore
    @ObservedObject var controller: RobotController
    @ObservedObject var gameMapStore: GameMapStore
    @StateObject private var mapBuilder = AprilTagMapBuilder()

    @State private var selectedMapID: GameMap.ID?
    @State private var didSelectInitialMap = false
    @State private var editingMap: GameMap?
    @State private var isShowingEditView = false
    @State private var isImportingCourses = false
    @State private var sharedCourseFile: SharedCourseFile?
    @State private var transferError: String?

    private var selectedMap: GameMap? {
        gameMapStore.maps.first { $0.id == selectedMapID }
    }

    var body: some View {
        MapMenuBackground(topPadding: 80) {
            VStack(spacing: 10) {
                MapMenuPanel(fillsHeight: true) {
                    Text("Select Course")
                        .mapMenuTitleStyle()

                    Text("Select a course to play, or create a new one. Swipe a course to share, edit, or delete it.")
                        .mapMenuSubtitleStyle()

                    SavedMapsListView(
                        gameMapStore: gameMapStore,
                        selectedMapID: selectedMapID,
                        onSelect: { selectedMapID = selectedMapID == $0.id ? nil : $0.id },
                        showsCourseActions: true,
                        onShare: shareMap,
                        onEdit: beginEditing,
                        onDelete: deleteMap
                    )
                }

                VStack(spacing: 12) {
                    Button("Import Courses") {
                        isImportingCourses = true
                    }
                    .buttonStyle(MapMenuButtonStyle(color: Color("BlackOverlay")))

                    NavigationLink {
                        CreateMapView(
                            eduardModelStore: eduardModelStore,
                            controller: controller,
                            mapBuilder: mapBuilder,
                            gameMapStore: gameMapStore
                        )
                        .backButtonOnly()
                    } label: {
                        Text("Create Course")
                    }
                    .buttonStyle(MapMenuButtonStyle(color: Color("BlackOverlay")))

                    NavigationLink {
                        if let selectedMap {
                            GameView(
                                map: selectedMap,
                                eduardModelStore: eduardModelStore,
                                controller: controller
                            )
                            .backButtonOnly()
                        } else {
                            ExampleARView(
                                eduardModelStore: eduardModelStore,
                                controller: controller
                            )
                            .backButtonOnly()
                        }
                    } label: {
                        Text("Start Game")
                    }
                    .buttonStyle(MapMenuButtonStyle(color: Color("BrandGreen")))
                    .accessibilityLabel(selectedMap.map { "Start Game with \($0.name)" } ?? "Start Game without Map")
                }
                .padding(.bottom, 68)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            controller.resetForManualControl()
            if !didSelectInitialMap {
                selectedMapID = gameMapStore.maps.last?.id
                didSelectInitialMap = true
            }
        }
        .onChange(of: gameMapStore.maps.count) { _, _ in
            if selectedMap == nil { selectedMapID = nil }
        }
        .navigationDestination(isPresented: $isShowingEditView) {
            if let editingMap {
                CreateMapView(
                    eduardModelStore: eduardModelStore,
                    controller: controller,
                    mapBuilder: mapBuilder,
                    gameMapStore: gameMapStore,
                    editingMap: editingMap
                )
                .backButtonOnly()
            }
        }
        .fileImporter(isPresented: $isImportingCourses, allowedContentTypes: [.json]) { result in
            do {
                try gameMapStore.importCourses(from: result.get())
            } catch {
                if (error as? CocoaError)?.code != .userCancelled {
                    transferError = error.localizedDescription
                }
            }
        }
        .sheet(item: $sharedCourseFile) { file in
            CourseShareSheet(url: file.url)
        }
        .alert("Course transfer failed", isPresented: Binding(
            get: { transferError != nil },
            set: { if !$0 { transferError = nil } }
        )) {
            Button("OK", role: .cancel) { transferError = nil }
        } message: {
            Text(transferError ?? "")
        }
    }

    private func shareMap(_ map: GameMap) {
        do {
            sharedCourseFile = SharedCourseFile(url: try gameMapStore.shareFile(for: map))
        } catch {
            transferError = error.localizedDescription
        }
    }

    private func beginEditing(_ map: GameMap) {
        editingMap = map
        isShowingEditView = true
    }

    private func deleteMap(_ map: GameMap) {
        gameMapStore.delete(map)
        if selectedMapID == map.id { selectedMapID = nil }
    }
}

private struct SharedCourseFile: Identifiable {
    let id = UUID()
    let url: URL
}

private struct CourseShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct MapMenuBackground<Content: View>: View {

    var topPadding: CGFloat = 192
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
                .opacity(0.68)
                .ignoresSafeArea()

            if DeviceLayout.isPad {
                content
                    .frame(maxWidth: 680)
                    .padding(.horizontal, 40)
                    .padding(.top, topPadding)
                    .padding(.bottom, 60)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                content
                    .padding(.horizontal, 30)
                    .padding(.top, topPadding)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
    var onShare: ((GameMap) -> Void)?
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
                            .padding(.horizontal, 8)
                            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if showsCourseActions {
                                    Button("Edit") {
                                        onEdit?(map)
                                    }
                                    .tint(Color("BrandGreen"))

                                    Button("Share") {
                                        onShare?(map)
                                    }
                                    .tint(Color(red: 0.12, green: 0.25, blue: 0.43))

                                    Button("Delete", role: .destructive) {
                                        onDelete?(map)
                                    }
                                }
                            }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .frame(height: min(CGFloat(gameMapStore.maps.count) * 128, 344))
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
        HStack(spacing: 10) {
            StoredGameMapView(map: map)
                .frame(width: 77, height: 77)

            VStack(alignment: .leading, spacing: 6) {
                Text(map.name)
                    .font(.headline)
                    .foregroundStyle(.white)

                Text("Coins \(GameController.generateCoins(from: map.trackPoints, mapObjects: map.mapObjects).count) | Items & Obstacles \(map.mapObjects.filter { $0.type != .treeTrigger }.count)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))

                Text("Created \(map.createdAt.formatted(date: .abbreviated, time: .omitted)) | Rides \(rideCount)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))
            }

            Spacer()
        }
        .padding(10)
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
