//
//  Eduard.swift
//  EdukARt-Rebuild
//
//  Represents the physical Eduard robot.
//  Contains all Eduard-specific ROS commands,
//  including movement, operating mode and lighting.
//

import Foundation
import Network
import pingx


final class Eduard {

    // ======================================================
    // MARK: - Light Mode
    // ======================================================

    enum LightMode:
        String,
        CaseIterable,
        Identifiable {

        case dimmed
        case enabled
        case loading
        case slowBlinking
        case beam
        case flashLeft
        case flashRight
        case rotation
        case running
        case solid
        case rainbow
        case rainbowSolid


        var id: String {
            rawValue
        }


        static let visibleModes: [LightMode] = [
            .enabled,
            .loading,
            .slowBlinking,
            .rotation,
            .solid,
            .rainbow,
            .flashLeft,
            .flashRight,
            .running
        ]


        static let allLightsModes: [LightMode] = [
            .slowBlinking,
            .rotation,
            .running,
            .solid,
            .rainbow,
            .rainbowSolid
        ]


        var title: String {

            switch self {

            case .dimmed:
                return "Dimmed Light"

            case .enabled:
                return "Enabled Light"

            case .loading:
                return "Pulsation"

            case .slowBlinking:
                return "Slow Blinking"

            case .beam:
                return "High Beam"

            case .flashLeft:
                return "Left Signal"

            case .flashRight:
                return "Right Signal"

            case .rotation:
                return "Fast Blinking"

            case .running:
                return "Running Light"

            case .solid:
                return "Solid Color"

            case .rainbow:
                return "Rainbow Running"

            case .rainbowSolid:
                return "Rainbow Solid"
            }
        }


        var systemImageName: String {

            switch self {

            case .dimmed:
                return "lightbulb"

            case .enabled:
                return "checkmark.circle"

            case .loading:
                return "hourglass"

            case .slowBlinking:
                return "exclamationmark.triangle"

            case .beam:
                return "light.high.beam"

            case .flashLeft:
                return "arrowtriangle.left.fill"

            case .flashRight:
                return "arrowtriangle.right.fill"

            case .rotation:
                return "rotate.3d"

            case .running:
                return "camera.filters"

            case .solid:
                return "circle.fill"

            case .rainbow:
                return "camera.filters"

            case .rainbowSolid:
                return "paintpalette"
            }
        }


        var isFirmwareImplemented: Bool {

            switch self {

            case .solid,
                 .rainbowSolid:

                return false


            default:

                return true
            }
        }
    }


    // ======================================================
    // MARK: - Lighting Types
    // ======================================================

    private struct RGBColor {

        let red: Int
        let green: Int
        let blue: Int
    }


    private enum LightingMode:
        Int {

        case off = 0
        case dim = 1
        case flash = 2
        case pulsation = 3
        case rotation = 4
        case running = 5
    }


    private struct LightingCommand {

        let lightingName: String

        let red: Int
        let green: Int
        let blue: Int

        let brightness: Double

        let mode:
            LightingMode
    }


    private enum LightingGroup {
        static var all: String { RobotConfigurationStore.shared.configuration.allLights }
        static var leftSide: String { RobotConfigurationStore.shared.configuration.leftLights }
        static var rightSide: String { RobotConfigurationStore.shared.configuration.rightLights }
    }


    // ======================================================
    // MARK: - ROS
    // ======================================================

    private var setModeService: String {
        RobotConfigurationStore.shared.configuration.modeService
    }

    private var driveVelocityTopic: String {
        RobotConfigurationStore.shared.configuration.driveTopic
    }

    private var lightingTopic: String {
        RobotConfigurationStore.shared.configuration.lightingTopic
    }

    private var lightingMessageType: String {
        RobotConfigurationStore.shared.configuration.lightingType
    }


    
    // ======================================================
    // MARK: - ROS Value
    // ======================================================

    private indirect enum ROSValue:
        Encodable {

        case bool(Bool)
        case int(Int)
        case double(Double)
        case string(String)
        case array([ROSValue])
        case object([String: ROSValue])


        func encode(
            to encoder: Encoder
        ) throws {

            var container =
                encoder.singleValueContainer()


            switch self {

            case .bool(let value):
                try container.encode(value)

            case .int(let value):
                try container.encode(value)

            case .double(let value):
                try container.encode(value)

            case .string(let value):
                try container.encode(value)

            case .array(let value):
                try container.encode(value)

            case .object(let value):
                try container.encode(value)
            }
        }
    }


    // ======================================================
    // MARK: - ROS Commands
    // ======================================================

    private struct ROSPublishCommand:
        Encodable {

        let kind =
            "publish"

        let topic:
            String

        let messageType:
            String

        let message:
            [String: ROSValue]
    }


    private struct ROSServiceCommand:
        Encodable {

        let kind =
            "service"

        let service:
            String

        let serviceType:
            String

        let request:
            [String: ROSValue]
    }
    
    // ======================================================
    // MARK: - Values
    // ======================================================

    private var remoteControlledModeValue: Double {
        Double(RobotConfigurationStore.shared.configuration.enabledMode)
    }

    private var disabledModeValue: Double {
        Double(RobotConfigurationStore.shared.configuration.disabledMode)
    }


    // ======================================================
    // MARK: - Light State
    // ======================================================

    private(set) var activeLightMode:
        LightMode = .dimmed

    private var allLightsColor =
        RGBColor(
            red: 255,
            green: 136,
            blue: 0
        )

    var activeAllLightsColor:
        (red: Int, green: Int, blue: Int) {

        (
            allLightsColor.red,
            allLightsColor.green,
            allLightsColor.blue
        )
    }

    private var signalColor =
        RGBColor(
            red: 255,
            green: 136,
            blue: 0
        )


    private let rainbowInterval =
        0.18

    private var rainbowTimer:
        Timer?

    private var rainbowHue =
        0.0

    private var activeRainbowMode:
        LightingMode = .running
    
    
    // MARK: - Init

    init() {

        let endpointHost =
            NWEndpoint.Host(
                RobotConfigurationStore.shared.configuration.host
            )

        let endpointPort =
            NWEndpoint.Port(
                rawValue:
                    UInt16(RobotConfigurationStore.shared.configuration.udpPort)
            )
            ?? 50505


        connection =
            NWConnection(
                host:
                    endpointHost,

                port:
                    endpointPort,

                using:
                    .udp
            )


        if RobotConfigurationStore.shared.isRobotSelected &&
            RobotConfigurationStore.shared.activeProfile.kind == .ros {
            connection.start(queue: .global(qos: .userInitiated))
        }
    }


    // ======================================================
    // MARK: - UDP Transport
    // ======================================================

    private var targetHost: String {
        RobotConfigurationStore.shared.configuration.host
    }

    private var targetPort: UInt16 {
        UInt16(RobotConfigurationStore.shared.configuration.udpPort)
    }

    private var connection:
        NWConnection

    private let connectionPinger =
        Pinger()

    private let encoder =
        JSONEncoder()

    deinit {

        rainbowTimer?
            .invalidate()

        connection.cancel()
    }


    // ======================================================
    // MARK: - Enable / Disable
    // ======================================================

    func setEnabled(
        _ enabled: Bool,
        driveMode: RobotDriveMode
    ) {

        if enabled == false {
            stop()
        }


        let config = RobotConfigurationStore.shared.configuration
        let action = enabled ? config.enableAction : config.disableAction
        let values: [String: Any] = [
            "$mode": enabled ? config.enabledMode : config.disabledMode,
            "$driveKinematic": Int(driveMode.driveKinematicValue),
            "$featureMode": config.featureMode,
            "$disableFeature": enabled ? config.enabledDisableFeature : config.disabledDisableFeature
        ]
        if let packet = try? config.customPacket(action, values: values) {
            sendPacket(packet)
        }


        if enabled {
            stop()
        }
    }

    // ======================================================
    // MARK: - Drive
    // ======================================================

    func drive(
        _ command:
            RobotDriveCommand
    ) {

        let config = RobotConfigurationStore.shared.configuration
        if let packet = try? config.drivePacket(command) {
            sendPacket(packet)
        }
    }

    // MARK: - Stop

    func stop() {

        drive(
            .stop
        )
    }


    // ======================================================
    // MARK: - Lights
    // ======================================================

    func setLightMode(
        _ mode:
            LightMode
    ) {

        activeLightMode =
            mode


        if mode == .rainbow
            || mode == .rainbowSolid {

            startRainbow(
                mode:
                    mode == .rainbow
                    ? .running
                    : .dim
            )

            return
        }


        stopRainbow()


        lightingCommands(
            for:
                mode
        )
        .forEach(
            sendLightingCommand
        )
    }


    func setAllLightsColor(
        red: Int,
        green: Int,
        blue: Int
    ) {

        allLightsColor =
            RGBColor(
                red:
                    clampedColorComponent(
                        red
                    ),

                green:
                    clampedColorComponent(
                        green
                    ),

                blue:
                    clampedColorComponent(
                        blue
                    )
            )


        guard LightMode
                .allLightsModes
                .contains(
                    activeLightMode
                )

        else {
            return
        }


        setLightMode(
            activeLightMode
        )
    }


    func setSignalColor(
        red: Int,
        green: Int,
        blue: Int
    ) {

        signalColor =
            RGBColor(
                red:
                    clampedColorComponent(
                        red
                    ),

                green:
                    clampedColorComponent(
                        green
                    ),

                blue:
                    clampedColorComponent(
                        blue
                    )
            )


        guard activeLightMode == .flashLeft
                || activeLightMode == .flashRight

        else {
            return
        }


        setLightMode(
            activeLightMode
        )
    }


    // ======================================================
    // MARK: - Lighting Commands
    // ======================================================

    private func lightingCommands(
        for mode:
            LightMode
    ) -> [LightingCommand] {

        switch mode {


        case .dimmed:

            return [
                LightingCommand(
                    lightingName:
                        LightingGroup.all,

                    red: 255,
                    green: 255,
                    blue: 255,

                    brightness:
                        0.35,

                    mode:
                        .dim
                )
            ]


        case .enabled,
             .beam:

            return [
                LightingCommand(
                    lightingName:
                        LightingGroup.all,

                    red: 255,
                    green: 255,
                    blue: 255,

                    brightness:
                        1,

                    mode:
                        .dim
                )
            ]


        case .loading:

            return [
                LightingCommand(
                    lightingName:
                        LightingGroup.all,

                    red: 255,
                    green: 255,
                    blue: 255,

                    brightness:
                        1,

                    mode:
                        .pulsation
                )
            ]


        case .slowBlinking:

            return [
                lightingCommand(
                    group:
                        LightingGroup.all,

                    color:
                        allLightsColor,

                    mode:
                        .flash
                )
            ]


        case .flashLeft:

            return [
                lightingCommand(
                    group:
                        LightingGroup.leftSide,

                    color:
                        signalColor,

                    mode:
                        .flash
                )
            ]


        case .flashRight:

            return [
                lightingCommand(
                    group:
                        LightingGroup.rightSide,

                    color:
                        signalColor,

                    mode:
                        .flash
                )
            ]


        case .rotation:

            return [
                lightingCommand(
                    group:
                        LightingGroup.all,

                    color:
                        allLightsColor,

                    mode:
                        .rotation
                )
            ]


        case .running:

            return [
                lightingCommand(
                    group:
                        LightingGroup.all,

                    color:
                        allLightsColor,

                    mode:
                        .running
                )
            ]


        case .solid:

            return [
                lightingCommand(
                    group:
                        LightingGroup.all,

                    color:
                        allLightsColor,

                    mode:
                        .dim
                )
            ]


        case .rainbow,
             .rainbowSolid:

            return []
        }
    }


    private func lightingCommand(
        group: String,
        color: RGBColor,
        mode: LightingMode
    ) -> LightingCommand {

        LightingCommand(
            lightingName:
                group,

            red:
                color.red,

            green:
                color.green,

            blue:
                color.blue,

            brightness:
                1,

            mode:
                mode
        )
    }


    private func sendLightingCommand(
        _ command:
            LightingCommand
    ) {
        let config = RobotConfigurationStore.shared.configuration
        let values: [String: Any] = [
            "$lightingName": command.lightingName,
            "$red": command.red,
            "$green": command.green,
            "$blue": command.blue,
            "$brightness": command.brightness,
            "$mode": configuredLightMode(command.mode)
        ]
        if let packet = try? config.customPacket(config.lightsAction, values: values) {
            sendPacket(packet)
        }
    }
    



    // ======================================================
    private func configuredLightMode(_ mode: LightingMode) -> Int {
        let config = RobotConfigurationStore.shared.configuration
        switch mode {
        case .off: return config.lightOff
        case .dim: return config.lightDim
        case .flash: return config.lightFlash
        case .pulsation: return config.lightPulsation
        case .rotation: return config.lightRotation
        case .running: return config.lightRunning
        }
    }

    // MARK: - Rainbow
    // ======================================================

    private func startRainbow(
        mode:
            LightingMode
    ) {

        stopRainbow()

        activeRainbowMode =
            mode

        sendRainbowStep()


        rainbowTimer =
            Timer.scheduledTimer(
                withTimeInterval:
                    rainbowInterval,

                repeats:
                    true
            ) { [weak self] _ in

                self?
                    .sendRainbowStep()
            }
    }


    private func stopRainbow() {

        rainbowTimer?
            .invalidate()

        rainbowTimer =
            nil
    }


    private func sendRainbowStep() {

        let color =
            rgbColor(
                hue:
                    rainbowHue
            )


        rainbowHue =
            (
                rainbowHue
                + 0.025
            )
            .truncatingRemainder(
                dividingBy:
                    1
            )


        sendLightingCommand(
            LightingCommand(
                lightingName:
                    LightingGroup.all,

                red:
                    color.red,

                green:
                    color.green,

                blue:
                    color.blue,

                brightness:
                    1,

                mode:
                    activeRainbowMode
            )
        )
        
    }
    
    
    // MARK: - Stop Lights

    func stopLights() {

        stopRainbow()
    }
    
    


    // ======================================================
    // MARK: - Color Helpers
    // ======================================================

    private func clampedColorComponent(
        _ value: Int
    ) -> Int {

        min(
            max(
                value,
                0
            ),
            255
        )
    }


    private func rgbColor(
        hue: Double
    ) -> RGBColor {

        let saturation =
            1.0

        let brightness =
            1.0


        let scaledHue =
            hue * 6

        let sector =
            Int(
                scaledHue
            )

        let fraction =
            scaledHue
            - Double(
                sector
            )


        let p =
            brightness
            * (
                1
                - saturation
            )

        let q =
            brightness
            * (
                1
                - fraction
                * saturation
            )

        let t =
            brightness
            * (
                1
                - (
                    1
                    - fraction
                )
                * saturation
            )


        let components:
            (
                red: Double,
                green: Double,
                blue: Double
            )


        switch sector % 6 {

        case 0:

            components =
                (
                    brightness,
                    t,
                    p
                )

        case 1:

            components =
                (
                    q,
                    brightness,
                    p
                )

        case 2:

            components =
                (
                    p,
                    brightness,
                    t
                )

        case 3:

            components =
                (
                    p,
                    q,
                    brightness
                )

        case 4:

            components =
                (
                    t,
                    p,
                    brightness
                )

        default:

            components =
                (
                    brightness,
                    p,
                    q
                )
        }


        return RGBColor(
            red:
                Int(
                    (
                        components.red
                        * 255
                    )
                    .rounded()
                ),

            green:
                Int(
                    (
                        components.green
                        * 255
                    )
                    .rounded()
                ),

            blue:
                Int(
                    (
                        components.blue
                        * 255
                    )
                    .rounded()
                )
        )
        
        
        
    }


    // ======================================================
    // MARK: - ROS Transport
    // ======================================================
    
    

    func reconnect() {
        guard RobotConfigurationStore.shared.isRobotSelected &&
            RobotConfigurationStore.shared.activeProfile.kind == .ros else { return }

        connection.cancel()

        connection =
            makeConnection()

        connection.start(
            queue:
                .global(
                    qos:
                        .userInitiated
                )
        )
    }

    func disconnect() {
        connection.cancel()
    }

    func checkConnection(timeout: TimeInterval = 1, completion: @escaping (Bool) -> Void) {
        guard let destination = try? IPv4Address(address: targetHost) else {
            completion(false)
            return
        }

        let request = Request(destination: destination, timeoutInterval: .seconds(timeout))
        connectionPinger.ping(request: request) { result in
            completion((try? result.get()) != nil)
        }
    }


    // MARK: - Publish

    private func send(
        topic: String,
        messageType: String,
        message: [String: ROSValue]
    ) {

        let command =
            ROSPublishCommand(
                topic:
                    topic,

                messageType:
                    messageType,

                message:
                    message
            )


        sendCommand(
            command
        )
    }


    // MARK: - Service Call

    private func call(
        service: String,
        serviceType: String,
        request: [String: ROSValue]
    ) {

        let command =
            ROSServiceCommand(
                service:
                    service,

                serviceType:
                    serviceType,

                request:
                    request
            )


        sendCommand(
            command
        )
    }


    // MARK: - Send UDP Command

    private func sendCommand<
        Command: Encodable
    >(
        _ command: Command
    ) {

        guard let encodedCommand =
            try? encoder.encode(
                command
            )

        else {

            print(
                "# EDUARD UDP ERROR | Could not encode command"
            )

            return
        }


        if let json =
            String(
                data:
                    encodedCommand,

                encoding:
                    .utf8
            ) {

            print(
                "# EDUARD UDP SEND | \(json)"
            )
        }


        sendPacket(encodedCommand)
    }

    private func sendPacket(_ encodedCommand: Data) {
        guard RobotConfigurationStore.shared.isRobotSelected &&
            RobotConfigurationStore.shared.activeProfile.kind == .ros else { return }
        var packet =
            encodedCommand


        // Python receiver expects every JSON
        // command to end with a newline.
        packet.append(
            0x0A
        )


        connection.send(
            content:
                packet,

            completion:
                .contentProcessed { error in

                    if let error {

                        print(
                            "# EDUARD UDP ERROR | \(error)"
                        )
                    }
                }
        )
    }


    // MARK: - Create Connection

    private func makeConnection()
        -> NWConnection {

        let endpointHost =
            NWEndpoint.Host(
                targetHost
            )

        let endpointPort =
            NWEndpoint.Port(
                rawValue:
                    targetPort
            )
            ?? 50505


        return NWConnection(
            host:
                endpointHost,

            port:
                endpointPort,

            using:
                .udp
        )
    }

}
