import SwiftUI

struct MainMenuView: View {
    @ObservedObject var eduardModelStore: EduardModelStore
    @ObservedObject var controller: RobotController
    @ObservedObject var gameMapStore: GameMapStore
    var showsMenuContent = true
    var onShowTutorial: () -> Void = {}
    private let secondaryButtonColor = Color.black.opacity(0.86)
    @Environment(\.displayScale) private var displayScale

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

            GeometryReader { geometry in
                VStack(spacing: 12) {
                    NavigationLink {
                        StartGameView(
                            eduardModelStore: eduardModelStore,
                            controller: controller,
                            gameMapStore: gameMapStore
                        )
                        .backButtonOnly()
                    } label: {
                        Text(controller.selectedRobot.map { "Start Game using \($0.name)" } ?? "Start Game using AR Eduard")
                    }
                    .buttonStyle(MenuButtonStyle(color: Color("BrandGreen"), hasOutline: true))

                    if let robot = controller.selectedRobot {
                        NavigationLink {
                            RobotRemoteView(controller: controller)
                                .backButtonOnly()
                        } label: {
                            Text("\(robot.name) Remote")
                        }
                        .buttonStyle(MenuButtonStyle(color: secondaryButtonColor))
                    }

                    NavigationLink {
                        SettingsView(controller: controller)
                            .backButtonOnly()
                    } label: {
                        Text("Settings")
                    }
                    .buttonStyle(MenuButtonStyle(color: secondaryButtonColor))

                    NavigationLink {
                        ScoresView(gameMapStore: gameMapStore)
                            .backButtonOnly()
                    } label: {
                        Text("Scores")
                    }
                    .buttonStyle(MenuButtonStyle(color: secondaryButtonColor))
                    .padding(.top, 18)

                    NavigationLink {
                        InfoView(controller: controller)
                            .backButtonOnly()
                    } label: {
                        Text("Infos")
                    }
                    .buttonStyle(MenuButtonStyle(color: secondaryButtonColor))
                }
                .padding(30)
                .padding(.bottom, 32)
                .frame(maxWidth: DeviceLayout.isPad ? 560 : .infinity)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: geometry.size.height * 0.05)
                .opacity(showsMenuContent ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) {
            Button(action: onShowTutorial) {
                Image(systemName: "questionmark")
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background(secondaryButtonColor)
                    .overlay {
                        RoundedRectangle(cornerRadius: 18)
                            .strokeBorder(.white, lineWidth: 1 / displayScale)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18))
            }
            .accessibilityLabel("Open game guide")
            .padding(.top, 52 - 15 / displayScale)
            .padding(.leading, 20)
            .opacity(showsMenuContent ? 1 : 0)
        }
        .overlay(alignment: .bottom) {
            MainMenuFooter()
                .padding(.bottom, 14)
                .opacity(showsMenuContent ? 1 : 0)
        }
        .onAppear {
            controller.resetForManualControl()
        }
    }

    private struct MainMenuFooter: View {
        var body: some View {
            VStack(spacing: 4) {
                if let websiteURL = URL(string: "https://www.sinamatic.de/edukart") {
                    Link("www.sinamatic.de/edukart", destination: websiteURL)
                        .tint(.white)
                }
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text("Version \(version) 12/26 | © Sina Steinmüller")
                }
            }
            .font(.caption2)
            .foregroundStyle(.white)
        }
    }

    private struct MenuButtonStyle: ButtonStyle {
        let color: Color
        var hasOutline = false
        @Environment(\.displayScale) private var displayScale

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.headline)
                .frame(maxWidth: .infinity)
                .foregroundStyle(.white)
                .padding()
                .background(color)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay {
                    if hasOutline {
                        RoundedRectangle(cornerRadius: 18)
                            .strokeBorder(.white, lineWidth: 1 / displayScale)
                    }
                }
                .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

#Preview {
    MainMenuView(
        eduardModelStore: EduardModelStore(),
        controller: RobotController(),
        gameMapStore: GameMapStore()
    )
}
