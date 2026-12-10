import Foundation
import Combine
import Security

enum AprilTagPosition: String, Codable {
    case front
    case back
}

struct RobotConfiguration: Codable, Equatable {
    var host = "192.168.0.100"
    var udpPort = 50505
    var sshPort = 22
    var sshUsername = "user"
    var environment = "{}"
    var excludedAprilTagID: Int? = 0

    var namespace = "eduard/blue3"
    var driveTopic = "cmd_vel"
    var driveType = "geometry_msgs/msg/Twist"
    var modeService = "set_mode"
    var modeServiceType = "edu_robot/srv/SetMode"
    var lightingTopic = "set_lighting_color"
    var lightingType = "edu_robot/msg/SetLightingColor"
    var allLights = "all"
    var leftLights = "left_side"
    var rightLights = "right_side"
    var enabledMode = 2
    var disabledMode = 0
    var mecanumMode = 2
    var offroadMode = 1
    var featureMode = 0
    var enabledDisableFeature = 0
    var disabledDisableFeature = 1
    var lightOff = 0
    var lightDim = 1
    var lightFlash = 2
    var lightPulsation = 3
    var lightRotation = 4
    var lightRunning = 5

    // Legacy flag retained only to decode configurations from the old settings view.
    var useCustomCommands = true
    var driveMessage = """
    {"kind":"publish","topic":"cmd_vel","messageType":"geometry_msgs/msg/Twist","message":{"linear":{"x":"$forward","y":"$sideways","z":0},"angular":{"x":0,"y":0,"z":"$rotation"}}}
    """
    var enableAction = """
    {"kind":"service","service":"set_mode","serviceType":"edu_robot/srv/SetMode","request":{"mode":{"mode":2,"drive_kinematic":"$driveKinematic","feature_mode":0},"disable_feature":0}}
    """
    var disableAction = """
    {"kind":"service","service":"set_mode","serviceType":"edu_robot/srv/SetMode","request":{"mode":{"mode":0,"drive_kinematic":"$driveKinematic","feature_mode":0},"disable_feature":1}}
    """
    var lightsAction = """
    {"kind":"publish","topic":"set_lighting_color","messageType":"edu_robot/msg/SetLightingColor","message":{"lighting_name":"$lightingName","r":"$red","g":"$green","b":"$blue","brightness":{"data":"$brightness"},"mode":"$mode"}}
    """
    var report = ""
    var lastDiscovery = ""

    static let defaults = RobotConfiguration()

    mutating func formatJSONFields() {
        driveMessage = Self.readableJSON(driveMessage)
        enableAction = Self.readableJSON(enableAction)
        disableAction = Self.readableJSON(disableAction)
        lightsAction = Self.readableJSON(lightsAction)
        environment = Self.readableJSON(environment)
    }

    private static func readableJSON(_ text: String) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)),
              let data = try? JSONSerialization.data(
                withJSONObject: object,
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              ) else { return text }
        return String(decoding: data, as: UTF8.self)
    }

    func resolvedName(_ name: String) -> String {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("/") { return cleaned }
        let relative = cleaned.split(separator: "/").joined(separator: "/")
        let prefix = namespace.split(separator: "/").joined(separator: "/")
        if prefix.isEmpty || relative == prefix || relative.hasPrefix(prefix + "/") {
            return "/" + relative
        }
        return "/" + prefix + "/" + relative
    }

    func validate() throws {
        try validateConnection()
        let variables = try Self.object(environment)
        guard variables.allSatisfy({ key, value in
            key.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) != nil && value is String
        }) else {
            throw RobotConfigurationError("ROS-Umgebung muss ein JSON-Objekt aus Textwerten sein.")
        }
        for (index, action) in [driveMessage, enableAction, disableAction, lightsAction].enumerated() {
            let object = try Self.object(action)
            if object.isEmpty && action != driveMessage { continue }
            let kind = object["kind"] as? String
            guard kind == (index == 0 || index == 3 ? "publish" : "service") else {
                throw RobotConfigurationError("JSON-Paket benötigt kind: publish oder service.")
            }
            let isService = kind == "service"
            guard let name = object[isService ? "service" : "topic"] as? String, !name.isEmpty,
                  let type = object[isService ? "serviceType" : "messageType"] as? String,
                  type.contains(isService ? "/srv/" : "/msg/"),
                  object[isService ? "request" : "message"] is [String: Any] else {
                throw RobotConfigurationError("Aktion benötigt Topic/Service, Typ und message/request als JSON-Objekt.")
            }
        }
    }

    func validateConnection() throws {
        guard !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              udpPort > 0 && udpPort <= 65535,
              sshPort > 0 && sshPort <= 65535,
              !sshUsername.isEmpty else {
            throw RobotConfigurationError("Host, Benutzer und Ports prüfen.")
        }
    }

    static func object(_ text: String) throws -> [String: Any] {
        guard let value = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            throw RobotConfigurationError("Ein JSON-Objekt wird erwartet.")
        }
        return value
    }

    func customPacket(_ text: String, values: [String: Any] = [:]) throws -> Data? {
        var value = try Self.object(text)
        if value.isEmpty { return nil }
        for key in ["topic", "service"] {
            if let name = value[key] as? String { value[key] = resolvedName(name) }
        }
        return try JSONSerialization.data(withJSONObject: Self.substitute(value, values: values))
    }

    func drivePacket(_ command: RobotDriveCommand) throws -> Data {
        let values = ["$forward": command.forward, "$sideways": command.sideways, "$rotation": -command.rotation]
        guard let packet = try customPacket(driveMessage, values: values) else {
            throw RobotConfigurationError("Fahrnachricht darf nicht leer sein.")
        }
        return packet
    }

    private static func substitute(_ value: Any, values: [String: Any]) -> Any {
        if let string = value as? String, let number = values[string] { return number }
        if let object = value as? [String: Any] { return object.mapValues { substitute($0, values: values) } }
        if let array = value as? [Any] { return array.map { substitute($0, values: values) } }
        return value
    }
}

struct RobotConfigurationError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct RobotDimensions: Codable, Equatable {
    var widthCM = 25.0
    var lengthCM = 35.0
    var heightCM = 20.0

    static let cyberbrick = RobotDimensions(widthCM: 25, lengthCM: 35, heightCM: 7)
    static let eduard = RobotDimensions(widthCM: 40, lengthCM: 38, heightCM: 14)

    init(widthCM: Double = 25, lengthCM: Double = 35, heightCM: Double = 20) {
        self.widthCM = widthCM
        self.lengthCM = lengthCM
        self.heightCM = heightCM
    }
}

enum RobotKind: String, Codable, CaseIterable {
    case ros = "ROS"
    case cyberbrick = "Cyberbrick"
}

struct RobotProfile: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var kind: RobotKind
    var rosConfiguration: RobotConfiguration?
    var cyberbrickConfiguration: CyberbrickConfiguration?
    var wifiSSID = ""
    var useCount = 0
    var driveMode: RobotDriveMode = .mechanum
    var dimensions = RobotDimensions()
    var rosAprilTagPosition: AprilTagPosition = .front
    var rosAprilTagID = 0
    var rosAprilTagBlackEdgeMM = 96.0
    var rosAprilTagRotationDegrees = 0.0

    var rawValue: String { name }
    var cyberbrickSettings: CyberbrickConfiguration {
        cyberbrickConfiguration ?? CyberbrickConfiguration()
    }

    init(id: String, name: String, kind: RobotKind) {
        self.id = id
        self.name = name
        self.kind = kind
        rosConfiguration = kind == .ros ? .defaults : nil
        cyberbrickConfiguration = kind == .cyberbrick ? CyberbrickConfiguration() : nil
        dimensions = kind == .cyberbrick ? .cyberbrick : .eduard
        if kind == .cyberbrick && name.caseInsensitiveCompare("Ceddi") == .orderedSame {
            cyberbrickConfiguration?.aprilTagRotationDegrees = 180
            cyberbrickConfiguration?.aprilTagPosition = .back
            dimensions.widthCM = 18
            dimensions.lengthCM = 19
        }
        wifiSSID = id == "eduard-default" ? "Eduard_Green" : ""
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, configuration, rosConfiguration, cyberbrickConfiguration
        case wifiSSID, useCount, driveMode, dimensions, rosAprilTagPosition
        case rosAprilTagID, rosAprilTagBlackEdgeMM, rosAprilTagRotationDegrees
        case lightColors, reversedWheels, wheelAssignments
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        kind = try values.decode(RobotKind.self, forKey: .kind)
        let legacyConfiguration = try values.decodeIfPresent(RobotConfiguration.self, forKey: .configuration)
        if kind == .ros {
            rosConfiguration = try values.decodeIfPresent(RobotConfiguration.self, forKey: .rosConfiguration)
                ?? legacyConfiguration ?? .defaults
            cyberbrickConfiguration = nil
        } else {
            rosConfiguration = nil
            if let saved = try values.decodeIfPresent(CyberbrickConfiguration.self, forKey: .cyberbrickConfiguration) {
                cyberbrickConfiguration = saved
            } else {
                // Preserve Cyberbrick settings saved before the configurations were separated.
                var migrated = CyberbrickConfiguration()
                migrated.host = legacyConfiguration?.host ?? migrated.host
                migrated.udpPort = legacyConfiguration?.udpPort ?? migrated.udpPort
                migrated.lightColors = try values.decodeIfPresent([String: Int].self, forKey: .lightColors) ?? [:]
                migrated.reversedWheels = try values.decodeIfPresent([String: Bool].self, forKey: .reversedWheels) ?? [:]
                migrated.wheelAssignments = try values.decodeIfPresent([String: String].self, forKey: .wheelAssignments) ?? [:]
                cyberbrickConfiguration = migrated
            }
        }
        wifiSSID = try values.decodeIfPresent(String.self, forKey: .wifiSSID)
            ?? (id == "eduard-default" ? "Eduard_Green" : "")
        useCount = try values.decodeIfPresent(Int.self, forKey: .useCount) ?? 0
        driveMode = try values.decodeIfPresent(RobotDriveMode.self, forKey: .driveMode) ?? .mechanum
        dimensions = try values.decodeIfPresent(RobotDimensions.self, forKey: .dimensions)
            ?? (kind == .cyberbrick
                ? RobotDimensions(widthCM: 25, lengthCM: 35,
                                  heightCM: cyberbrickSettings.robotHeightCM)
                : .eduard)
        rosAprilTagPosition = try values.decodeIfPresent(AprilTagPosition.self, forKey: .rosAprilTagPosition) ?? .front
        rosAprilTagID = try values.decodeIfPresent(Int.self, forKey: .rosAprilTagID)
            ?? rosConfiguration?.excludedAprilTagID ?? 0
        rosAprilTagBlackEdgeMM = try values.decodeIfPresent(Double.self, forKey: .rosAprilTagBlackEdgeMM) ?? 96
        rosAprilTagRotationDegrees = try values.decodeIfPresent(Double.self, forKey: .rosAprilTagRotationDegrees) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(kind, forKey: .kind)
        try values.encodeIfPresent(rosConfiguration, forKey: .rosConfiguration)
        try values.encodeIfPresent(cyberbrickConfiguration, forKey: .cyberbrickConfiguration)
        try values.encode(wifiSSID, forKey: .wifiSSID)
        try values.encode(useCount, forKey: .useCount)
        try values.encode(driveMode, forKey: .driveMode)
        try values.encode(dimensions, forKey: .dimensions)
        try values.encode(rosAprilTagPosition, forKey: .rosAprilTagPosition)
        try values.encode(rosAprilTagID, forKey: .rosAprilTagID)
        try values.encode(rosAprilTagBlackEdgeMM, forKey: .rosAprilTagBlackEdgeMM)
        try values.encode(rosAprilTagRotationDegrees, forKey: .rosAprilTagRotationDegrees)
    }

    static let eduard = RobotProfile(id: "eduard-default", name: "Eduard", kind: .ros)
}

final class RobotConfigurationStore: ObservableObject {
    static let shared = RobotConfigurationStore()
    @Published private(set) var configuration: RobotConfiguration
    @Published private(set) var profiles: [RobotProfile] = []
    @Published private(set) var activeProfileID = RobotProfile.eduard.id
    @Published private(set) var isRobotSelected = true
    @Published private(set) var simulationDimensions = RobotDimensions()

    private static let key = "activeRobot.configuration"
    private static let profilesKey = "robot.profiles"
    private static let activeProfileKey = "robot.activeProfileID"
    private static let selectionKey = "robot.isSelected"
    private static let simulationDimensionsKey = "robot.simulationDimensions"
    private static let ceddiMigrationKey = "robot.ceddiNameMigrationComplete"
    private static let ceddiTagRotationMigrationKey = "robot.ceddiTagRotationMigrationComplete"
    private static let ceddiDimensionsMigrationKey = "robot.ceddiDimensionsMigrationComplete"
    private static let ceddiTagPositionMigrationKey = "robot.ceddiTagPositionMigrationComplete"
    private static let eduardDimensionsMigrationKey = "robot.eduardDimensionsMigrationComplete"
    private static let defaultNamespaceMigrationKey = "activeRobot.blue3DefaultMigrationComplete"
    private static let secretService = "EdukARt.RobotSSH"

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           var saved = try? JSONDecoder().decode(RobotConfiguration.self, from: data) {
            let defaults = RobotConfiguration.defaults
            let hasLegacyBlue3Namespace = saved.namespace == "eduard/blue3"
            // Old container and ROS setup keys are ignored by Codable. The
            // installation target is now discovered from the live ROS graph.

            // The old drive editor contained only a ROS message body. Keep its
            // edited body, adding the previously stored topic and type once.
            if let body = try? RobotConfiguration.object(saved.driveMessage), body["kind"] == nil {
                let topic = saved.driveTopic == "cmd_vel" ? "cmd_vel" : saved.driveTopic
                saved.driveMessage = Self.json([
                    "kind": "publish", "topic": topic,
                    "messageType": saved.driveType, "message": body
                ]) ?? defaults.driveMessage
            }

            // With the old toggle off, these JSON fields were ignored. Convert
            // the actual legacy Eduard values without discarding edited fields.
            if !saved.useCustomCommands {
                for enabled in [true, false] {
                    let template = enabled ? defaults.enableAction : defaults.disableAction
                    if var action = try? RobotConfiguration.object(template) {
                        action["service"] = saved.modeService
                        action["serviceType"] = saved.modeServiceType
                        if var request = action["request"] as? [String: Any],
                           var mode = request["mode"] as? [String: Any] {
                            mode["mode"] = enabled ? saved.enabledMode : saved.disabledMode
                            mode["feature_mode"] = saved.featureMode
                            request["mode"] = mode
                            request["disable_feature"] = enabled ? saved.enabledDisableFeature : saved.disabledDisableFeature
                            action["request"] = request
                        }
                        if let text = Self.json(action) {
                            if enabled { saved.enableAction = text }
                            else { saved.disableAction = text }
                        }
                    }
                }
                if var action = try? RobotConfiguration.object(defaults.lightsAction) {
                    action["topic"] = saved.lightingTopic == "/eduard/blue3/set_lighting_color"
                        ? "set_lighting_color" : saved.lightingTopic
                    action["messageType"] = saved.lightingType
                    saved.lightsAction = Self.json(action) ?? defaults.lightsAction
                }
                saved.useCustomCommands = true
            }
            if hasLegacyBlue3Namespace {
                // Preserve blue3, but make its known absolute default names
                // relative so later namespace edits affect these commands.
                saved.driveMessage = Self.migrateBlue3Name(saved.driveMessage,
                                                            key: "topic", old: "/eduard/blue3/cmd_vel", new: "cmd_vel")
                saved.enableAction = Self.migrateBlue3Name(saved.enableAction,
                                                           key: "service", old: "/eduard/blue3/set_mode", new: "set_mode")
                saved.disableAction = Self.migrateBlue3Name(saved.disableAction,
                                                            key: "service", old: "/eduard/blue3/set_mode", new: "set_mode")
                saved.lightsAction = Self.migrateBlue3Name(saved.lightsAction,
                                                           key: "topic", old: "/eduard/blue3/set_lighting_color", new: "set_lighting_color")
            }
            if !UserDefaults.standard.bool(forKey: Self.defaultNamespaceMigrationKey),
               saved.namespace == "eduard/blue",
               Self.hasUnchangedAppCommands(saved, defaults: defaults) {
                // Main previously shipped blue as a wrong default. Migrate
                // that exact command set while preserving customized robots.
                saved.namespace = defaults.namespace
            }
            configuration = saved
        } else {
            configuration = .defaults
        }
        UserDefaults.standard.set(true, forKey: Self.defaultNamespaceMigrationKey)
        isRobotSelected = UserDefaults.standard.object(forKey: Self.selectionKey) as? Bool ?? true
        if let data = UserDefaults.standard.data(forKey: Self.simulationDimensionsKey),
           let saved = try? JSONDecoder().decode(RobotDimensions.self, from: data) {
            simulationDimensions = saved
        }
        if let data = UserDefaults.standard.data(forKey: Self.profilesKey),
           let saved = try? JSONDecoder().decode([RobotProfile].self, from: data), !saved.isEmpty {
            profiles = saved
            let selectedID = UserDefaults.standard.string(forKey: Self.activeProfileKey) ?? RobotProfile.eduard.id
            activeProfileID = saved.contains(where: { $0.id == selectedID }) ? selectedID : saved[0].id
            configuration = activeProfile.rosConfiguration ?? .defaults
        } else {
            var eduard = RobotProfile.eduard
            eduard.rosConfiguration = configuration
            profiles = [eduard]
        }
        if !UserDefaults.standard.bool(forKey: Self.ceddiMigrationKey) {
            for index in profiles.indices where profiles[index].kind == .cyberbrick {
                if profiles[index].name.caseInsensitiveCompare("Hans") == .orderedSame ||
                    profiles[index].name.caseInsensitiveCompare("Ceddi") == .orderedSame {
                    profiles[index].name = "Ceddi"
                    profiles[index].wifiSSID = "Ceddi_Green"
                }
            }
            persistProfiles()
            UserDefaults.standard.set(true, forKey: Self.ceddiMigrationKey)
        }
        if !UserDefaults.standard.bool(forKey: Self.ceddiTagRotationMigrationKey) {
            for index in profiles.indices
                where profiles[index].kind == .cyberbrick
                    && profiles[index].name.caseInsensitiveCompare("Ceddi") == .orderedSame {
                profiles[index].cyberbrickConfiguration?.aprilTagRotationDegrees = 180
            }
            persistProfiles()
            UserDefaults.standard.set(true, forKey: Self.ceddiTagRotationMigrationKey)
        }
        if !UserDefaults.standard.bool(forKey: Self.ceddiDimensionsMigrationKey) {
            for index in profiles.indices
                where profiles[index].kind == .cyberbrick
                    && profiles[index].name.caseInsensitiveCompare("Ceddi") == .orderedSame
                    && profiles[index].dimensions.widthCM == 25
                    && profiles[index].dimensions.lengthCM == 35 {
                profiles[index].dimensions.widthCM = 18
                profiles[index].dimensions.lengthCM = 19
            }
            persistProfiles()
            UserDefaults.standard.set(true, forKey: Self.ceddiDimensionsMigrationKey)
        }
        if !UserDefaults.standard.bool(forKey: Self.ceddiTagPositionMigrationKey) {
            for index in profiles.indices
                where profiles[index].kind == .cyberbrick
                    && profiles[index].name.caseInsensitiveCompare("Ceddi") == .orderedSame {
                profiles[index].cyberbrickConfiguration?.aprilTagPosition = .back
            }
            persistProfiles()
            UserDefaults.standard.set(true, forKey: Self.ceddiTagPositionMigrationKey)
        }
        if !UserDefaults.standard.bool(forKey: Self.eduardDimensionsMigrationKey) {
            for index in profiles.indices
                where profiles[index].kind == .ros
                    && profiles[index].name.caseInsensitiveCompare("Eduard") == .orderedSame
                    && profiles[index].dimensions == RobotDimensions() {
                profiles[index].dimensions = .eduard
            }
            persistProfiles()
            UserDefaults.standard.set(true, forKey: Self.eduardDimensionsMigrationKey)
        }
    }

    var activeProfile: RobotProfile {
        profiles.first(where: { $0.id == activeProfileID }) ?? RobotProfile.eduard
    }

    var activeDimensions: RobotDimensions {
        isRobotSelected ? activeProfile.dimensions : simulationDimensions
    }

    func updateActiveDimensions(_ change: (inout RobotDimensions) -> Void) {
        if isRobotSelected {
            updateActiveProfile { change(&$0.dimensions) }
        } else {
            change(&simulationDimensions)
            UserDefaults.standard.set(
                try? JSONEncoder().encode(simulationDimensions),
                forKey: Self.simulationDimensionsKey
            )
        }
    }

    var activeRobotAprilTagID: Int? {
        activeProfile.kind == .cyberbrick
            ? activeProfile.cyberbrickSettings.aprilTagID
            : activeProfile.rosAprilTagID
    }

    func addProfile(name: String, kind: RobotKind) -> RobotProfile {
        var profile = RobotProfile(id: UUID().uuidString, name: name, kind: kind)
        if kind == .cyberbrick && name.caseInsensitiveCompare("Ceddi") == .orderedSame {
            profile.wifiSSID = "Ceddi_Green"
        }
        profiles.append(profile)
        persistProfiles()
        selectProfile(profile.id)
        return profile
    }

    func updateWiFiSSID(_ ssid: String, for id: String) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[index].wifiSSID = ssid.trimmingCharacters(in: .whitespacesAndNewlines)
        persistProfiles()
    }

    func renameProfile(_ id: String, to name: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[index].name = trimmedName
        persistProfiles()
    }

    func deleteProfile(_ id: String) throws {
        guard profiles.count > 1, let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        try Self.deletePassword(account: id == RobotProfile.eduard.id ? "activeRobot" : id)
        profiles.remove(at: index)
        if activeProfileID == id { selectProfile(profiles[0].id) }
        persistProfiles()
    }

    func selectProfile(_ id: String) {
        guard let profile = profiles.first(where: { $0.id == id }) else { return }
        isRobotSelected = true
        UserDefaults.standard.set(true, forKey: Self.selectionKey)
        activeProfileID = id
        configuration = profile.rosConfiguration ?? .defaults
        UserDefaults.standard.set(id, forKey: Self.activeProfileKey)
        UserDefaults.standard.set(try? JSONEncoder().encode(configuration), forKey: Self.key)
    }

    func deselectRobot() {
        isRobotSelected = false
        UserDefaults.standard.set(false, forKey: Self.selectionKey)
    }

    func recordUse() {
        updateActiveProfile { $0.useCount += 1 }
    }

    func updateActiveProfile(_ change: (inout RobotProfile) -> Void) {
        guard let index = profiles.firstIndex(where: { $0.id == activeProfileID }) else { return }
        change(&profiles[index])
        persistProfiles()
    }

    func updateActiveCyberbrickConfiguration(_ change: (inout CyberbrickConfiguration) -> Void) {
        updateActiveProfile { profile in
            guard profile.kind == .cyberbrick else { return }
            var settings = profile.cyberbrickSettings
            change(&settings)
            profile.cyberbrickConfiguration = settings
        }
    }

    func saveActiveProfile() {
        persistProfiles()
        selectProfile(activeProfileID)
    }

    private func persistProfiles() {
        UserDefaults.standard.set(try? JSONEncoder().encode(profiles), forKey: Self.profilesKey)
    }

    private static func json(_ object: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func migrateBlue3Name(_ text: String, key: String, old: String, new: String) -> String {
        guard var object = try? RobotConfiguration.object(text), object[key] as? String == old else {
            return text
        }
        object[key] = new
        return json(object) ?? text
    }

    private static func hasUnchangedAppCommands(_ saved: RobotConfiguration, defaults: RobotConfiguration) -> Bool {
        zip(
            [saved.driveMessage, saved.enableAction, saved.disableAction, saved.lightsAction],
            [defaults.driveMessage, defaults.enableAction, defaults.disableAction, defaults.lightsAction]
        ).allSatisfy { lhs, rhs in
            guard let left = normalizedJSON(lhs), let right = normalizedJSON(rhs) else { return false }
            return left == right
        }
    }

    private static func normalizedJSON(_ text: String) -> Data? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) else { return nil }
        return try? JSONSerialization.data(withJSONObject: object, options: .sortedKeys)
    }

    func save(_ configuration: RobotConfiguration, password: String) throws {
        try configuration.validate()
        try Self.savePassword(password, account: passwordAccount)
        UserDefaults.standard.set(try JSONEncoder().encode(configuration), forKey: Self.key)
        self.configuration = configuration
        updateActiveProfile { $0.rosConfiguration = configuration }
    }

    func reset() throws {
        try Self.deletePassword(account: passwordAccount)
        try Self.deleteHostKey(host: configuration.host, port: configuration.sshPort)
        UserDefaults.standard.removeObject(forKey: Self.key)
        configuration = .defaults
        updateActiveProfile { $0.rosConfiguration = .defaults }
    }

    private var passwordAccount: String {
        activeProfileID == RobotProfile.eduard.id ? "activeRobot" : activeProfileID
    }

    var password: String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.secretService,
            kSecAttrAccount as String: passwordAccount,
            kSecReturnData as String: true
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func savePassword(_ password: String, account: String) throws {
        if password.isEmpty { try deletePassword(account: account); return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: secretService,
            kSecAttrAccount as String: account
        ]
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: Data(password.utf8)] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = Data(password.utf8)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw RobotConfigurationError("SSH-Passwort konnte nicht gespeichert werden.") }
        } else if status != errSecSuccess {
            throw RobotConfigurationError("SSH-Passwort konnte nicht gespeichert werden.")
        }
    }

    private static func deleteHostKey(host: String, port: Int) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: secretService,
            kSecAttrAccount as String: "hostkey.\(host):\(port)"
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw RobotConfigurationError("SSH-Hostschlüssel konnte nicht gelöscht werden.")
        }
    }

    private static func deletePassword(account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: secretService,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw RobotConfigurationError("SSH-Passwort konnte nicht gelöscht werden.")
        }
    }
}
