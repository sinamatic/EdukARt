//
//  InfoView.swift
//  EdukARt
//
//  Created by Sina Steinmüller.
//

import SwiftUI
import UIKit

struct InfoView: View {
    @ObservedObject var controller: RobotController
    @State private var isGerman = false

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(alignment: .top, spacing: 8) {
                        InfoHeader(isGerman: isGerman)
                        Spacer(minLength: 0)
                        HStack(spacing: 4) {
                            languageButton("EN", isGerman: false)
                            languageButton("DE", isGerman: true)
                        }
                    }

                    if isGerman {
                        InfoTextSection(
                            title: "EdukARt – echte Roboter, virtuelle Abenteuer",
                            primaryText: "Steuere einen echten Roboter durch eine Rennstrecke mit virtuellen Hindernissen und Items: EdukARt verbindet Robotik mit Augmented Reality. Auf dem iPhone verschmelzen die reale Umgebung und digitale Spielelemente – virtuelle Ereignisse beeinflussen dabei die Bewegung und Beleuchtung des echten Roboters.",
                            secondaryText: "Die Idee dahinter: Spaß am Spielen mit Bewegung verbinden, Neugier auf Technik wecken und dazu motivieren, eigene Roboter zu bauen, zu programmieren und weiterzuentwickeln."
                        )

                        InfoGameInstructions(isGerman: true)

                        InfoGameItems(isGerman: true)

                        InfoTextSection(
                            title: "Von der Bachelorarbeit zum Forschungsprojekt",
                            primaryText: "EdukARt ist als Bachelorarbeit von Sina Steinmüller im Studiengang Media Engineering entstanden und wird nun im Master of Applied Research weitergeführt. Für die Entwicklung und Erprobung des ersten Prototyps wurde Eduard von EduArt Robotik verwendet."
                        )

                        InfoTextSection(
                            title: "Ein Projekt zum Mitgestalten",
                            primaryText: "Die App befindet sich noch in der Testphase. Aktuell wird untersucht, welche Spielideen, Funktionen und Einsatzbereiche besonders interessant sind – ob auf Messen, in Bildungsprojekten oder beim Spielen mit dem eigenen Roboter. Deine Erfahrungen und Ideen helfen dabei, die weitere Richtung von EdukARt mitzubestimmen."
                        )

                        InfoTextSection(
                            title: "Kontakt, Kooperation und Sponsoring",
                            primaryText: "Du hast Feedback oder möchtest EdukARt durch eine Kooperation oder Sponsoring unterstützen? Ich freue mich über deine Nachricht!",
                            secondaryText: "Sina Steinmüller",
                            linkTitle: "hello@sinamatic.de",
                            linkURLString: "mailto:hello@sinamatic.de"
                        )

                        InfoPrivacyLink(isGerman: true)

                        InfoTextSection(
                            title: "Feedback geben",
                            primaryText: "Was macht Spaß? Was fehlt? Teile deine Erfahrungen mit EdukARt und hilf dabei, die App weiterzuentwickeln.",
                            linkTitle: "Zur Feedback-Umfrage",
                            linkURLString: "https://www.umfrageonline.com/c/btxxap4r"
                        )
                    } else {
                        EnglishInfoContent()
                    }

                    Divider().overlay(.white.opacity(0.5))
                    InfoToolsSection(controller: controller, isGerman: isGerman)
                }
                .padding(24)
            }
        }
        .navigationTitle(isGerman ? "Infos" : "Info")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func languageButton(_ title: String, isGerman value: Bool) -> some View {
        Button(title) { isGerman = value }
            .font(.subheadline.bold())
            .foregroundStyle(isGerman == value ? .black : .white)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(isGerman == value ? Color("BrandGreen") : Color.white.opacity(0.15), in: Capsule())
    }
}


private struct EnglishInfoContent: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            InfoTextSection(
                title: "EdukARt – real robots, virtual adventures",
                primaryText: "Drive a real robot through a race course with virtual obstacles and items. EdukARt combines robotics with augmented reality: digital events affect the real robot's movement and lights.",
                secondaryText: "The goal is to combine play and movement, spark an interest in technology, and inspire people to build and program robots."
            )

            InfoGameInstructions(isGerman: false)

            InfoGameItems(isGerman: false)

            InfoTextSection(
                title: "From a bachelor's thesis to a research project",
                primaryText: "EdukARt began as Sina Steinmüller's bachelor's thesis in Media Engineering and continues in the Master of Applied Research program. Eduard by EduArt Robotik was used to develop and test the first prototype."
            )
            InfoTextSection(
                title: "Help shape the project",
                primaryText: "The app is still being tested. Your experiences and ideas help shape EdukARt's next steps."
            )
            InfoTextSection(
                title: "Contact, partnerships and sponsorship",
                primaryText: "Have feedback or want to support EdukARt through a partnership or sponsorship? I would love to hear from you!",
                secondaryText: "Sina Steinmüller",
                linkTitle: "hello@sinamatic.de",
                linkURLString: "mailto:hello@sinamatic.de"
            )
            InfoPrivacyLink(isGerman: false)
            InfoTextSection(
                title: "Give feedback",
                primaryText: "What is fun? What is missing? Share your experience and help improve EdukARt.",
                linkTitle: "Feedback survey",
                linkURLString: "https://www.umfrageonline.com/c/btxxap4r"
            )
        }
    }
}

private struct InfoGameInstructions: View {
    let isGerman: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(isGerman ? "Spielanleitung" : "How to play")
                .font(.title2.bold())
                .foregroundStyle(Color("BrandGreen"))

            TutorialTagsPage(isGerman: isGerman)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(20)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))

            if isGerman {
                InfoTextSection(
                    title: "Roboter oder AR wählen",
                    primaryText: "Verbinde dein iPhone mit dem WLAN von Eduard. Du kannst auch ohne echten Roboter mit dem AR-Roboter spielen: Lokalisiere bei einer gespeicherten Strecke zuerst die Karte, öffne dann das AR-Menü und wähle „Show AR“.",
                    linkTitle: "WLAN-Einstellungen",
                    linkURLString: UIApplication.openSettingsURLString
                )
                InfoTextSection(
                    title: "Roboter aktivieren und deaktivieren",
                    primaryText: "Der Knopf rechts oben aktiviert oder deaktiviert den Roboter. Die Ampel zeigt den Status: Rot bedeutet, dass das WLAN nicht erreichbar ist; Gelb bedeutet deaktiviert; Grün bedeutet aktiviert. Tippe auf den Knopf, bis die Ampel grün zeigt.",
                    secondaryText: "Bei Verbindungsverlust kann es nötig sein, den Knopf ein- bis zweimal zu drücken. Im Notfall verwende den roten Not-Aus-Knopf am echten Roboter."
                )
                InfoTextSection(
                    title: "Strecken erstellen",
                    primaryText: "Verteile die AprilTags im Raum mit weniger als 3 m Abstand zueinander. Öffne „Start Game“ und „Create Course“ und scanne die Tags. Der zuerst gescannte Tag wird zum Referenzpunkt für die gesamte Strecke.",
                    secondaryText: "Merke dir den zuerst gescannten Referenz-Tag für den Spielstart. Danach kannst du den Streckenverlauf zeichnen und Items sowie Hindernisse platzieren."
                )
                InfoTextSection(
                    title: "Spiel starten",
                    primaryText: "Wähle unter „Start Game“ eine Strecke aus. Scanne ihren Referenz-Tag erneut und halte ihn im Bild, bis die AR-Strecke erscheint. Wähle im AR-Menü „Show AR“, wenn du mit dem virtuellen Roboter spielen möchtest.",
                    secondaryText: "Ohne ausgewählten Kurs startet „Start Game“ eine kurze Beispielstrecke auf einer erkannten Bodenfläche. Der rechte Joystick bewegt den AR-Roboter vorwärts und seitwärts, der linke dreht ihn. Für Item-Effekte brauchst du gedruckte AprilTags und eine erstellte Karte."
                )
            } else {
                InfoTextSection(
                    title: "Choose a robot or AR",
                    primaryText: "Connect your iPhone to Eduard's Wi-Fi network. You can also play without a physical robot: for a saved course, localize the map first, then open the AR menu and choose Show AR.",
                    linkTitle: "Wi-Fi Settings",
                    linkURLString: UIApplication.openSettingsURLString
                )
                InfoTextSection(
                    title: "Enable or disable the robot",
                    primaryText: "The button at the top right controls the robot. Red means Wi-Fi is unavailable, yellow means disabled, and green means enabled. Tap until the light is green.",
                    secondaryText: "If the connection drops, you may need to press it once or twice. In an emergency, use the red emergency stop button on the physical robot."
                )
                InfoTextSection(
                    title: "Create a course",
                    primaryText: "Place AprilTags less than 3 m apart. Open Start Game, then Create Course, and scan the tags. The first scanned tag becomes the reference point for the course.",
                    secondaryText: "Remember the reference tag for starting the game. Then draw the road and place items and obstacles."
                )
                InfoTextSection(
                    title: "Start a game",
                    primaryText: "Select a course under Start Game. Scan its reference tag again and keep it in view until the AR course appears. Choose Show AR to play with the virtual robot.",
                    secondaryText: "With no course selected, Start Game opens a short example course. The right joystick moves the AR robot; the left one turns it. Item effects require printed AprilTags and a saved map."
                )
            }
        }
    }
}

private struct InfoGameItems: View {
    let isGerman: Bool

    private func text(_ english: String, _ german: String) -> String {
        isGerman ? german : english
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text("Items and obstacles", "Items und Hindernisse"))
                .font(.title2.bold())
                .foregroundStyle(Color("BrandGreen"))

            InfoGameItemRow(icon: "🪙", title: text("Coin", "Münze"), effect: text("A brief speed boost. Each missed coin adds 5 seconds to your time.", "Kurzzeitiger Geschwindigkeitsschub. Jede fehlende Münze addiert 5 Sekunden zur Endzeit."))
            InfoGameItemRow(icon: "🎁", title: "Itembox", effect: text("Collect it to subtract 20 seconds from your time.", "Einsammeln zieht 20 Sekunden von der Endzeit ab."))
            InfoGameItemRow(icon: "💧", title: text("Water", "Wasser"), effect: text("Use short joystick strokes; release it between strokes.", "Bewege dich mit kurzen Joystick-Stößen und lass ihn dazwischen los."))
            InfoGameItemRow(icon: "🌳", title: text("Tree", "Baum"), effect: text("A tree appears when you cross its trigger. A collision causes damage and slows you down.", "Beim Überfahren des Triggers erscheint ein Baum. Eine Kollision verursacht Schaden und verlangsamt dich."))
            InfoGameItemRow(icon: "🪨", title: text("Stone", "Stein"), effect: text("Blocks the road. A collision causes damage and slows you down.", "Blockiert den Weg. Eine Kollision verursacht Schaden und verlangsamt dich."))
            InfoGameItemRow(icon: "🛢️", title: text("Oil", "Öl"), effect: text("The robot briefly spins in a circle. The barrel blocks the road.", "Der Roboter dreht sich kurz im Kreis. Das Fass blockiert den Weg."))
            InfoGameItemRow(icon: "💩", title: "Shit", effect: text("The robot briefly drives in a zigzag and leaves a trail.", "Der Roboter fährt kurz im Zickzack und hinterlässt eine Spur."))
            InfoGameItemRow(icon: "🥚", title: text("Egg", "Ei"), effect: text("Collect it and carry it to the nest.", "Sammle es ein und bringe es zum Nest."))
            InfoGameItemRow(icon: "🪺", title: text("Egg Cup / Nest", "Eierbecher / Nest"), effect: text("Deliver eggs to repair damage and restore normal speed.", "Liefere Eier ab, um Schaden zu reparieren und die normale Geschwindigkeit wiederherzustellen."))
        }
    }
}

private struct InfoGameItemRow: View {
    let icon: String
    let title: String
    let effect: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(verbatim: icon)
                .font(.title2)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(effect)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct InfoHeader: View {
    let isGerman: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("EdukARt")
                .font(.largeTitle.bold())
                .foregroundStyle(Color("BrandGreen"))

            Text(isGerman ? "Echte Roboter. Virtuelle Abenteuer." : "Real robots. Virtual adventures.")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)

            if let websiteURL = URL(string: "https://www.sinamatic.de/edukart/") {
                Link(destination: websiteURL) {
                    Text(verbatim: "www.sinamatic.de/edukart")
                }
                .font(.headline)
                .foregroundStyle(Color("BrandGreen"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct InfoTextSection: View {
    let title: LocalizedStringResource
    let primaryText: LocalizedStringResource
    var secondaryText: LocalizedStringResource? = nil
    var linkTitle: LocalizedStringResource? = nil
    var linkURLString: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(Color("BrandGreen"))

            Text(primaryText)
                .font(.body)
                .foregroundStyle(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)

            if let secondaryText {
                Text(secondaryText)
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let linkTitle,
               let linkURLString,
               let linkURL = URL(string: linkURLString) {
                Link(linkTitle, destination: linkURL)
                    .font(.headline)
                    .foregroundStyle(Color("BrandGreen"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
    }
}

private struct InfoPrivacyLink: View {
    let isGerman: Bool

    var body: some View {
        VStack(spacing: 8) {
            if let privacyPolicyURL = URL(string: "https://www.sinamatic.de/edukart/datenschutz/") {
                Link(isGerman ? "Datenschutzerklärung" : "Privacy policy", destination: privacyPolicyURL)
            }

            if let websiteURL = URL(string: "https://www.sinamatic.de/edukart/") {
                Link(destination: websiteURL) {
                    Text(verbatim: "www.sinamatic.de/edukart")
                }
            }
        }
        .font(.footnote)
        .foregroundStyle(Color("BrandGreen"))
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

private struct InfoToolsSection: View {
    @ObservedObject var controller: RobotController
    let isGerman: Bool

    private func text(_ english: String, _ german: String) -> String {
        isGerman ? german : english
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(text("Robot and AR tools", "Roboter- und AR-Werkzeuge"))
                .font(.title2.bold())
                .foregroundStyle(Color("BrandGreen"))
            Text(text("Reset the robot's drive state or explore how AR coordinates are mapped.", "Setze den Fahrzustand des Roboters zurück oder sieh dir die AR-Koordinatensysteme an."))
                .foregroundStyle(.white.opacity(0.8))

            Button {
                controller.resetPhysicalRobot()
            } label: {
                Label(text("Reset Robot Drive", "Roboterantrieb zurücksetzen"), systemImage: "arrow.triangle.2.circlepath")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(InfoToolButtonStyle())
            toolDescription(text("Clears game effects and restarts the physical robot's drive state.", "Entfernt Spieleffekte und startet den Fahrzustand des echten Roboters neu."))

            toolLink(text("ARKit world coordinates", "ARKit-Weltkoordinaten"), "arkit", text("Shows ARKit's world origin and axes.", "Zeigt den ARKit-Weltursprung und seine Achsen.")) {
                ShowARkitCoordinateSystem()
            }
            toolLink(text("AprilTag coordinates", "AprilTag-Koordinaten"), "viewfinder", text("Shows coordinates relative to an AprilTag.", "Zeigt die Koordinaten relativ zu einem AprilTag.")) {
                ShowAprilTagCoordinateSystem()
            }
            toolLink(text("EdukARt map coordinates", "EdukARt-Kartenkoordinaten"), "map", text("Shows the saved map's reference frame.", "Zeigt das Bezugssystem der gespeicherten Karte.")) {
                ShowEdukARtMapCoordinateSystem()
            }
            toolLink(text("Floor minimap", "Boden-Minimap"), "grid", text("Shows how floor positions appear on the minimap.", "Zeigt, wie Bodenpositionen in der Minimap erscheinen.")) {
                ShowFloorMiniMapCoordinateSystem()
            }
            Text(controller.statusMessage)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.64))
        }
    }

    private func toolLink<Destination: View>(_ title: String, _ icon: String, _ explanation: String, @ViewBuilder destination: () -> Destination) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            NavigationLink(destination: destination) {
                Label(title, systemImage: icon).frame(maxWidth: .infinity)
            }
            .buttonStyle(InfoToolButtonStyle())
            toolDescription(explanation)
        }
    }

    private func toolDescription(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.white.opacity(0.72))
    }
}

private struct InfoToolButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .padding()
            .background(Color("BrandGreen").opacity(0.5), in: RoundedRectangle(cornerRadius: 18))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
    }
}

#Preview {
    NavigationStack {
        InfoView(controller: RobotController())
    }
}
