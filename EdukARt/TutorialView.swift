import SwiftUI
import UIKit
import PDFKit
import MessageUI
import SwiftUIJoystick

enum TutorialStep: Int {
    case welcome
    case connection
    case controls
    case emergencyStop
}

enum TutorialArrowEndpoint: Hashable {
    case powerIcon
    case controlButton
}

struct TutorialArrowAnchorsKey: PreferenceKey {
    static var defaultValue: [TutorialArrowEndpoint: Anchor<CGRect>] = [:]

    static func reduce(
        value: inout [TutorialArrowEndpoint: Anchor<CGRect>],
        nextValue: () -> [TutorialArrowEndpoint: Anchor<CGRect>]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct TutorialView: View {
    let step: TutorialStep
    let robotName: String
    let isWifiReachable: Bool
    let isRobotConnected: Bool
    let isRobotEnabled: Bool
    let onNext: () -> Void
    let onBack: () -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.86)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                HStack {
                    Text("Game Guide")
                        .font(.headline)
                    Spacer()
                    Text("\(step.rawValue + 1) / 4")
                        .monospacedDigit()
                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                    }
                    .accessibilityLabel("Close tutorial")
                    .opacity(step == .emergencyStop ? 0 : 1)
                    .disabled(step == .emergencyStop)
                    .accessibilityHidden(step == .emergencyStop)
                }

                // Only the page content scrolls. Navigation stays at the same
                // bottom position regardless of text length or current page.
                ScrollView {
                    VStack(spacing: 24) {
                        switch step {
                        case .welcome:
                            TutorialTagsPage()
                        case .connection:
                            TutorialConnectionPage(robotName: robotName, isWifiReachable: isWifiReachable)
                        case .controls:
                            TutorialControlsPage()
                        case .emergencyStop:
                            TutorialPowerPage(
                                isWifiReachable: isWifiReachable,
                                isRobotConnected: isRobotConnected,
                                isRobotEnabled: isRobotEnabled
                            )
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                }
                .frame(maxHeight: .infinity)
                .id(step)

                HStack(spacing: 16) {
                    Button("Back", action: onBack)
                        .buttonStyle(.bordered)
                        .opacity(step == .welcome ? 0 : 1)
                        .disabled(step == .welcome)

                    Spacer()

                    Button("Next", action: onNext)
                        .buttonStyle(.borderedProminent)
                        .tint(Color("BrandGreen"))
                        .disabled(step == .emergencyStop)
                        .opacity(step == .emergencyStop ? 0 : 1)
                        .accessibilityHidden(step == .emergencyStop)
                }
                .controlSize(.large)
            }
            .padding(24)
            .frame(maxWidth: 600, maxHeight: .infinity)
            .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 22))
            .padding(.horizontal, 20)
            .padding(.top, 100)
            .padding(.bottom, 24)
        }
        .foregroundStyle(.white)
    }
}

struct TutorialTagsPage: View {
    var isGerman = false
    @State private var thumbnail: UIImage?
    @State private var presentation: PDFPresentation?
    @State private var attachment = Data()
    @State private var showsMailUnavailable = false
    @State private var errorMessage = ""
    @State private var showsError = false

    private var pdfURL: URL? {
        Bundle.main.url(forResource: "AprilTags_black96mm_0-39", withExtension: "pdf")
    }

    var body: some View {
        VStack(spacing: 20) {
            Text(isGerman ? "AprilTags drucken und verteilen" : "Print and place AprilTags")
                .font(.title2.bold())

            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 190)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityLabel(isGerman ? "Vorschau der AprilTag-Druckvorlage" : "AprilTag print sheet preview")
            } else {
                Image(systemName: "printer.fill")
                    .font(.system(size: 80))
                    .foregroundStyle(Color("BrandGreen"))
                    .accessibilityHidden(true)
            }

            if let pdfURL {
                TutorialPDFPrintButton(url: pdfURL, isGerman: isGerman) {
                    showError($0)
                }
                .frame(height: 48)

                Button {
                    if MFMailComposeViewController.canSendMail() {
                        do {
                            attachment = try Data(contentsOf: pdfURL)
                            presentation = .mail
                        } catch {
                            showError(isGerman ? "Die PDF konnte nicht geladen werden." : "Could not load the PDF.")
                        }
                    } else {
                        showsMailUnavailable = true
                    }
                } label: {
                    Label(isGerman ? "Per Mail senden" : "Send by email", systemImage: "envelope")
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.bordered)
            } else {
                Text(isGerman ? "Die AprilTag-PDF ist nicht verfügbar." : "The AprilTag PDF is unavailable.")
                    .foregroundStyle(.red)
            }

            Text(isGerman ? "Drucke in „tatsächlicher Größe“ oder mit „100 % Skalierung“." : "Print at actual size or 100% scale.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.7))

            Text(isGerman ? "Platziere sie möglichst mit weniger als 3m Abstand zueinander." : "Keep the tags less than 3 m apart.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.7))

            if let websiteURL = URL(string: "https://www.sinamatic.de/edukart/") {
                VStack(spacing: 4) {
                    Text(isGerman ? "Besuche die Website für 3D-Druckdateien:" : "Visit the website for 3D print files:")
                    Link("sinamatic.de/edukart", destination: websiteURL)
                        .foregroundStyle(Color("BrandGreen"))
                }
                .font(.footnote)
            }
        }
        .task {
            if let pdfURL, let page = PDFDocument(url: pdfURL)?.page(at: 0) {
                thumbnail = page.thumbnail(of: CGSize(width: 360, height: 500), for: .mediaBox)
            }
        }
        .sheet(item: $presentation) { presentation in
            switch presentation {
            case .mail:
                TutorialPDFMailComposer(data: attachment, isGerman: isGerman)
            case .share:
                if let pdfURL {
                    TutorialPDFShareSheet(url: pdfURL)
                }
            }
        }
        .alert(isGerman ? "Mail ist nicht eingerichtet" : "Mail is not set up", isPresented: $showsMailUnavailable) {
            Button(isGerman ? "PDF teilen" : "Share PDF") { presentation = .share }
            Button(isGerman ? "Abbrechen" : "Cancel", role: .cancel) {}
        } message: {
            Text(isGerman ? "Richte einen Account in Apple Mail ein oder teile die PDF mit einer anderen App." : "Set up Apple Mail or share the PDF with another app.")
        }
        .alert(isGerman ? "PDF konnte nicht geöffnet werden" : "Could not open PDF", isPresented: $showsError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage)
        }
    }

    private func showError(_ message: String) {
        errorMessage = message
        showsError = true
    }

    private enum PDFPresentation: String, Identifiable {
        case mail
        case share
        var id: String { rawValue }
    }
}

private struct TutorialConnectionPage: View {
    let robotName: String
    let isWifiReachable: Bool

    var body: some View {
        VStack(spacing: 24) {
            Text("Choose your robot")
                .font(.title2.bold())

            Image(systemName: "wifi")
                .font(.system(size: 72))
                .foregroundStyle(Color("BrandGreen"))
                .accessibilityHidden(true)

            Text("Connect to \(robotName)'s Wi-Fi network.")
                .font(.title3)
                .multilineTextAlignment(.center)

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("Wi-Fi Settings", systemImage: "wifi")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(isWifiReachable ? Color.green.opacity(0.8) : Color.red.opacity(0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)

            Divider().overlay(.white.opacity(0.3))

            Text("Or play with the AR robot.")
                .font(.title3)

            HStack(spacing: 16) {
                Image(systemName: "arkit")
                    .font(.title3.bold())
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.14), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.36), lineWidth: 2))

                Image(systemName: "arrow.right")

                Label("Show AR", systemImage: "arkit")
                    .font(.headline)
                    .padding(12)
                    .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 8))
            }
            .accessibilityElement(children: .combine)

            Text("After tapping Start Game, open the AR menu with this icon and select Show AR.")
                .font(.body)
                .multilineTextAlignment(.center)
        }
    }
}

private struct TutorialControlsPage: View {
    @StateObject private var joystickMonitor = JoystickMonitor()
    @StateObject private var turnJoystickMonitor = JoystickMonitor()

    var body: some View {
        VStack(spacing: 24) {
            Text("Drive the robot")
                .font(.title2.bold())

            GeometryReader { geometry in
                let scale = min(1, geometry.size.width / 336)
                VStack(spacing: 8) {
                    JoystickView(
                        joystickMonitor: joystickMonitor,
                        turnJoystickMonitor: turnJoystickMonitor,
                        width: 180,
                        shape: .circle
                    )
                    .allowsHitTesting(false)

                    HStack(alignment: .top, spacing: 20) {
                        Text("Turn left / Turn right")
                            .frame(width: 120)
                        Text("Forward / Backward\nMecanum: sideways left / right")
                            .frame(width: 180)
                    }
                    .font(.subheadline.bold())
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
                }
                .frame(width: 336)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: 336 * scale, height: 245 * scale, alignment: .topLeading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(height: 245)

            Text("Use both joysticks together to drift.")
                .font(.headline)
                .foregroundStyle(Color("BrandGreen"))
                .multilineTextAlignment(.center)
        }
    }
}

private struct TutorialPowerPage: View {
    let isWifiReachable: Bool
    let isRobotConnected: Bool
    let isRobotEnabled: Bool

    private var isRobotReady: Bool {
        isWifiReachable && isRobotConnected && isRobotEnabled
    }

    var body: some View {
        VStack(spacing: 28) {
            Text("Enable / Disable Robot")
                .font(.title2.bold())

            HStack(spacing: 24) {
                VStack(spacing: 12) {
                    statusDot(.red, isWifiReachable == false)
                    statusDot(.yellow, isWifiReachable && isRobotReady == false)
                    statusDot(.green, isRobotReady)
                }
                .padding(12)
                .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 12))

                Image(systemName: "power")
                    .font(.system(size: 72, weight: .bold))
                    .frame(width: 132, height: 132)
                    .background(.red.opacity(0.86), in: Circle())
                    .anchorPreference(key: TutorialArrowAnchorsKey.self, value: .bounds) {
                        [.powerIcon: $0]
                    }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Robot status")
            .accessibilityValue(
                isRobotReady ? "Green, connected and enabled" :
                    isWifiReachable ? "Yellow, not connected or disabled" : "Red, Wi-Fi unavailable"
            )

            Text("Enable or disable the robot here. In an emergency or after losing the connection, press once or twice until the status light turns green again.")
                .font(.title3)
                .multilineTextAlignment(.center)

            Text("Tap the button at the top right until the status light turns green. This completes the tutorial.")
                .font(.headline)
                .foregroundStyle(Color("BrandGreen"))
                .multilineTextAlignment(.center)
        }
    }

    private func statusDot(_ color: Color, _ isActive: Bool) -> some View {
        Circle()
            .fill(color.opacity(isActive ? 1 : 0.15))
            .frame(width: 18, height: 18)
            .overlay(Circle().stroke(.white.opacity(isActive ? 0.7 : 0.2), lineWidth: 1))
    }
}

private struct TutorialPDFPrintButton: UIViewRepresentable {
    let url: URL
    let isGerman: Bool
    let onError: (String) -> Void

    func makeUIView(context: Context) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.title = isGerman ? "Drucken" : "Print"
        configuration.image = UIImage(systemName: "printer")
        configuration.imagePadding = 8
        configuration.baseBackgroundColor = UIColor(named: "BrandGreen")
        let button = UIButton(configuration: configuration)
        button.addAction(UIAction { [weak button] _ in
            guard let button else { return }
            guard UIPrintInteractionController.isPrintingAvailable,
                  UIPrintInteractionController.canPrint(url) else {
                onError(isGerman ? "Diese PDF kann auf diesem Gerät nicht gedruckt werden." : "This device cannot print the PDF.")
                return
            }

            let printer = UIPrintInteractionController.shared
            let info = UIPrintInfo(dictionary: nil)
            info.jobName = "AprilTags 0–39"
            info.outputType = .general
            info.duplex = .none
            printer.printInfo = info
            printer.printingItem = url
            let presented = printer.present(from: button.bounds, in: button, animated: true) { _, _, error in
                if let error { onError(error.localizedDescription) }
            }
            if !presented {
                onError(isGerman ? "Der Druckdialog konnte nicht geöffnet werden." : "Could not open the print dialog.")
            }
        }, for: .touchUpInside)
        return button
    }

    func updateUIView(_ uiView: UIButton, context: Context) {}
}

private struct TutorialPDFMailComposer: UIViewControllerRepresentable {
    let data: Data
    let isGerman: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let composer = MFMailComposeViewController()
        composer.mailComposeDelegate = context.coordinator
        composer.setSubject(isGerman ? "EdukARt – AprilTags zum Ausdrucken" : "EdukARt – AprilTags to print")
        composer.setMessageBody(isGerman ? "Im Anhang findest du die AprilTags für EdukARt." : "The AprilTags for EdukARt are attached.", isHTML: false)
        composer.addAttachmentData(data, mimeType: "application/pdf", fileName: "AprilTags_black96mm_0-39.pdf")
        return composer
    }

    func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            controller.dismiss(animated: true)
        }
    }
}

private struct TutorialPDFShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
