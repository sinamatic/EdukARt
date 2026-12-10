import Foundation
import Network

struct CyberbrickConfiguration: Codable, Equatable {
    var host = "192.168.4.1"
    var udpPort = 50505
    var lightColors: [String: Int] = [:]
    var reversedWheels: [String: Bool] = [:]
    var wheelAssignments: [String: String] = [:]
    var aprilTagID = 0
    var aprilTagBlackEdgeMM = 55.0
    var aprilTagRotationDegrees = 0.0
    var aprilTagPosition: AprilTagPosition = .front
    var robotHeightCM = 7.0

    init() {}

    private enum CodingKeys: String, CodingKey {
        case host, udpPort, lightColors, reversedWheels, wheelAssignments
        case aprilTagID, aprilTagBlackEdgeMM, aprilTagRotationDegrees, aprilTagPosition, robotHeightCM
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        host = try values.decodeIfPresent(String.self, forKey: .host) ?? host
        udpPort = try values.decodeIfPresent(Int.self, forKey: .udpPort) ?? udpPort
        lightColors = try values.decodeIfPresent([String: Int].self, forKey: .lightColors) ?? lightColors
        reversedWheels = try values.decodeIfPresent([String: Bool].self, forKey: .reversedWheels) ?? reversedWheels
        wheelAssignments = try values.decodeIfPresent([String: String].self, forKey: .wheelAssignments) ?? wheelAssignments
        aprilTagID = try values.decodeIfPresent(Int.self, forKey: .aprilTagID) ?? aprilTagID
        aprilTagBlackEdgeMM = try values.decodeIfPresent(Double.self, forKey: .aprilTagBlackEdgeMM) ?? aprilTagBlackEdgeMM
        aprilTagRotationDegrees = try values.decodeIfPresent(Double.self, forKey: .aprilTagRotationDegrees) ?? aprilTagRotationDegrees
        aprilTagPosition = try values.decodeIfPresent(AprilTagPosition.self, forKey: .aprilTagPosition) ?? aprilTagPosition
        robotHeightCM = try values.decodeIfPresent(Double.self, forKey: .robotHeightCM) ?? robotHeightCM
    }
}

final class CyberbrickRobot {
    enum LightEffect {
        case oil, water, shit, tree, finish
    }
    let configuration: CyberbrickConfiguration

    private var driveConnection: NWConnection?

    init(configuration: CyberbrickConfiguration) {
        self.configuration = configuration
    }

    func drive(_ command: RobotDriveCommand) {
        let message: [String: Any] = [
            "linear": ["x": command.forward, "y": command.sideways, "z": 0],
            "angular": ["x": 0, "y": 0, "z": -command.rotation]
        ]
        guard let data = try? packet([
            "kind": "publish",
            "topic": "cmd_vel",
            "messageType": "geometry_msgs/msg/Twist",
            "message": message
        ]) else { return }

        if driveConnection == nil {
            guard let connection = try? makeConnection() else { return }
            driveConnection = connection
            connection.start(queue: .global(qos: .userInitiated))
        }
        driveConnection?.send(content: data, completion: .contentProcessed { error in
            if let error { print("# CYBERBRICK UDP ERROR | \(error)") }
        })
    }

    func disconnect() {
        driveConnection?.cancel()
        driveConnection = nil
    }

    func setMotorsEnabled(_ enabled: Bool) async throws {
        let reply = try await request([
            "kind": "service",
            "service": "set_mode",
            "request": ["mode": ["mode": enabled ? 2 : 0]]
        ])
        guard reply["ok"] as? Bool == true, reply["enabled"] as? Bool == enabled else {
            throw RobotConfigurationError("Cyberbrick did not confirm the motor mode.")
        }
    }

    func showEnabledLights() async throws {
        try await setLight(group: "front", red: 255, green: 255, blue: 255, mode: 1)
        try await setLight(group: "back", red: 255, green: 0, blue: 0, mode: 1)
    }

    func turnOffLights() async throws {
        try await setLight(group: "all", red: 0, green: 0, blue: 0, mode: 0)
    }

    func showEffectLights(red: Int, green: Int, blue: Int, mode: Int) async throws {
        try await setLight(group: "all", red: red, green: green, blue: blue, mode: mode)
    }

    func showEffectLights(_ effect: LightEffect) async throws {
        switch effect {
        case .oil:
            try await showEffectLights(red: 255, green: 80, blue: 80, mode: 2)
        case .water:
            try await showEffectLights(red: 0, green: 80, blue: 255, mode: 4)
        case .shit:
            try await showEffectLights(red: 255, green: 100, blue: 0, mode: 4)
        case .tree:
            try await showEffectLights(red: 0, green: 255, blue: 0, mode: 4)
        case .finish:
            try await showEffectLights(red: 180, green: 80, blue: 255, mode: 5)
        }
    }

    private func setLight(group: String, red: Int, green: Int, blue: Int, mode: Int) async throws {
        try await send([
            "kind": "publish",
            "topic": "set_lighting_color",
            "message": [
                "lighting_name": group,
                "r": red, "g": green, "b": blue,
                "brightness": ["data": 0.7],
                "mode": mode
            ]
        ])
    }

    private func send(_ object: [String: Any]) async throws {
        let connection = try makeConnection()
        let data = try packet(object)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.start(queue: .global(qos: .userInitiated))
            connection.send(content: data, completion: .contentProcessed { error in
                connection.cancel()
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
    }

    func sendWheel(port: String, reverse: Bool) async throws {
        let connection = try makeConnection()
        let data = try packet(["kind": "configure", "wheel": port, "reverse": reverse])
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.start(queue: .global(qos: .userInitiated))
            connection.send(content: data, completion: .contentProcessed { error in
                connection.cancel()
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
    }

    func request(_ object: [String: Any], timeout: TimeInterval = 2) async throws -> [String: Any] {
        let connection = try makeConnection()
        let data = try packet(object)
        let queue = DispatchQueue(label: "cyberbrick.request")
        let reply: Data = try await withCheckedThrowingContinuation { continuation in
            var finished = false
            func finish(_ result: Result<Data, Error>) {
                queue.async {
                    guard !finished else { return }
                    finished = true
                    connection.cancel()
                    continuation.resume(with: result)
                }
            }
            connection.start(queue: queue)
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { finish(.failure(error)) }
            })
            connection.receiveMessage { content, _, _, error in
                if let content { finish(.success(content)) }
                else { finish(.failure(error ?? RobotConfigurationError("Empty reply from the robot."))) }
            }
            queue.asyncAfter(deadline: .now() + timeout) {
                finish(.failure(RobotConfigurationError(
                    "Robot not reachable. Is this iPhone connected to the robot's Wi-Fi?")))
            }
        }
        guard let object = try? JSONSerialization.jsonObject(with: reply) as? [String: Any] else {
            throw RobotConfigurationError("The robot sent an unreadable reply.")
        }
        return object
    }

    private func makeConnection() throws -> NWConnection {
        let host = configuration.host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, let udpPort = UInt16(exactly: configuration.udpPort),
              let endpointPort = NWEndpoint.Port(rawValue: udpPort) else {
            throw RobotConfigurationError("Enter a valid Cyberbrick IP and UDP port.")
        }
        return NWConnection(host: NWEndpoint.Host(host), port: endpointPort, using: .udp)
    }

    private func packet(_ object: [String: Any]) throws -> Data {
        var data = try JSONSerialization.data(withJSONObject: object)
        data.append(0x0A)
        return data
    }
}
