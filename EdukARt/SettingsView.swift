//
//  SettingsView.swift
//  EdukARt-Rebuild
//
//  Created by Sina Steinmüller on 20.08.26.
//

import SwiftUI

struct SettingsView: View {
    @ObservedObject var controller: RobotController

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Select Robot")
                    .font(.headline)
                    .foregroundStyle(.white)

                ForEach(RobotController.Robot.allCases) { robot in
                    Button {
                        controller.activeRobot = robot
                    } label: {
                        HStack {
                            Text(robot.rawValue)
                            Spacer()
                            if controller.activeRobot == robot {
                                Image(systemName: "checkmark.circle.fill")
                            }
                        }
                        .font(.headline)
                        .foregroundStyle(controller.activeRobot == robot ? Color("BrandGreen") : .white)
                        .padding(14)
                        .background(.white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(controller.activeRobot == robot ? Color("BrandGreen") : .clear, lineWidth: 2)
                        }
                    }
                    .buttonStyle(.plain)
                }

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
            .padding(20)

            RobotConfigurationView(controller: controller)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Settings")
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
