//
//  RobotController.swift
//  EdukARt-Rebuild
//
//  Created by Sina Steinmüller on 26.08.26.
//
//  Central controller for the physical and
//  simulated Eduard robots.
//

import Combine
import Foundation
import Network
import UIKit


final class RobotController:
    ObservableObject {

    @Published private(set) var activeRobot = RobotConfigurationStore.shared.activeProfile
    @Published private(set) var hasSelectedRobot = RobotConfigurationStore.shared.isRobotSelected
    @Published private(set) var currentWiFiSSID: String?

    private let wifiAccess = RobotWiFiAccess()
    private var wifiSelectionTask: Task<Void, Never>?
    private var lastObservedSSID: String?

    var selectedRobot: RobotProfile? { hasSelectedRobot ? activeRobot : nil }

    func selectRobot(_ profile: RobotProfile) {
        if hasSelectedRobot && activeRobot.id == profile.id {
            activeRobot = RobotConfigurationStore.shared.activeProfile
            return
        }
        if hasSelectedRobot { disconnect() }
        RobotConfigurationStore.shared.selectProfile(profile.id)
        activeRobot = RobotConfigurationStore.shared.activeProfile
        cyberbrickRobot = CyberbrickRobot(configuration: activeRobot.cyberbrickSettings)
        hasSelectedRobot = true
        driveMode = activeRobot.driveMode
        if isSimulationVisible { toggleSimulationVisibility() }
        controlMode = .real
        if activeRobot.kind == .ros { eduard.reconnect() }
    }

    func refreshCyberbrickConfiguration() {
        guard hasSelectedRobot && activeRobot.kind == .cyberbrick else { return }
        stopCommandLoop()
        let oldRobot = cyberbrickRobot
        if isEnabled { Task { try? await oldRobot.setMotorsEnabled(false) } }
        oldRobot.disconnect()
        cyberbrickRobot = CyberbrickRobot(configuration: RobotConfigurationStore.shared.activeProfile.cyberbrickSettings)
        isConnected = false
        isEnabled = false
    }

    func updateSelectedRobotWiFiSSID(_ ssid: String) {
        guard hasSelectedRobot else { return }
        RobotConfigurationStore.shared.updateWiFiSSID(ssid, for: activeRobot.id)
        activeRobot = RobotConfigurationStore.shared.activeProfile
        refreshConnectedWiFi(forceSelection: true)
    }

    func refreshConnectedWiFi(forceSelection: Bool = false) {
        let hasWiFiProfiles = RobotConfigurationStore.shared.profiles.contains {
            !$0.wifiSSID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard hasWiFiProfiles && isWifiReachable else { return }
        wifiAccess.requestAccessIfNeeded()
        wifiSelectionTask?.cancel()
        wifiSelectionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let ssid = await self.wifiAccess.currentSSID()
            guard !Task.isCancelled else { return }
            self.currentWiFiSSID = ssid
            guard let ssid else { return }
            let hasChanged = self.lastObservedSSID != ssid
            self.lastObservedSSID = ssid
            guard hasChanged || forceSelection else { return }
            let matches = RobotConfigurationStore.shared.profiles.filter { $0.wifiSSID == ssid }
            if matches.count == 1, let profile = matches.first {
                self.selectRobot(profile)
            }
        }
    }

    func deselectRobot() {
        guard hasSelectedRobot else { return }
        wifiSelectionTask?.cancel()
        lastObservedSSID = currentWiFiSSID
        disconnect()
        eduard.disconnect()
        RobotConfigurationStore.shared.deselectRobot()
        hasSelectedRobot = false
        controlMode = .simulation
        if !isSimulationVisible { toggleSimulationVisibility() }
    }


    // MARK: - Connection State

    enum ConnectionState:
        Equatable {

        case disconnected
        case connected
        case enabled


        var title: String {

            switch self {

            case .disconnected:
                return "Not connected"

            case .connected:
                return "Connected, not enabled"

            case .enabled:
                return "Enabled"
            }
        }
    }


    // MARK: - Joystick Direction

    enum JoystickDirection {

        case idle

        case forward
        case backward

        case left
        case right

        case forwardLeft
        case forwardRight

        case backwardLeft
        case backwardRight
    }


    // MARK: - Robots

    let eduard:
        Eduard

    private(set) var cyberbrickRobot = CyberbrickRobot(
        configuration: RobotConfigurationStore.shared.activeProfile.cyberbrickSettings
    )

    let eduardSimulation:
        EduardSimulation

    let eduardOccluder:
        EduardOccluder


    // MARK: - Control State

    @Published var controlMode:
        RobotControlMode = .real {
            didSet {
                if controlMode == .simulation {
                    cancelPhysicalOilEffect()
                } else {
                    cancelSimulationItemEffects()
                }
            }
        }

    @Published var driveMode:
        RobotDriveMode = RobotConfigurationStore.shared.activeProfile.driveMode


    // MARK: - AR Synchronization

    @Published var isLiveSyncEnabled =
        false {
            didSet {
                if isLiveSyncEnabled {
                    cancelSimulationItemEffects()
                }
            }
        }


    // MARK: - AR Robot Visibility

    @Published private(set)
    var isSimulationVisible =
        false


    // MARK: - Physical Robot State

    @Published private(set)
    var isConnected =
        false

    @Published private(set) var hasSuccessfulPing = false

    @Published private(set)
    var isWifiReachable =
        false

    @Published private(set)
    var isEnabled =
        false

    @Published private(set)
    var statusMessage =
        "Ready to enable Eduard."


    // MARK: - Robot Localization

    @Published private(set)
    var realRobotPose:
        RobotPose?


    // MARK: - Joystick State

    @Published private(set)
    var activeJoystickDirection:
        JoystickDirection = .idle


    // ======================================================
    // MARK: - Gameplay Drive Override
    // ======================================================

    @Published private(set)
    var isGameplayDriveLocked =
        false


    var isGhostPlaybackActive = false

    private var gameplayDriveCommand:
        RobotDriveCommand?


    private var gameplayDriveTask:
        Task<Void, Never>?

    @Published private(set)
    var gameplaySpeedMultiplier:
        Double = 0.80

    @Published private var normalGameplaySpeedMultiplier:
        Double = 0.80

    private var coinBoostEndDate:
        Date?

    private var coinBoostTask:
        Task<Void, Never>?

    private var isMovementCurrentlyBlocked =
        false

    private var obstacleDamageCooldownEndDates:
        [UUID: Date] = [:]

    private var onObstacleDamage:
        ((MapObjectType) -> Void)?

    @Published private(set)
    var isWaterModeActive =
        false

    private var waterStrokeArmed =
        false

    private var waterStrokeTask:
        Task<Void, Never>?

    private var waterPreviousLightMode:
        Eduard.LightMode?

    private var waterPreviousAllLightsColor:
        (red: Int, green: Int, blue: Int)?

    private var blockingObjects:
        [PlacedMapObject] = []

    private var blockingRevealedTreeIDs:
        Set<UUID> = []

    private let collisionManager =
        CollisionManager()


    private var joystickInput =
        (
            x: 0.0,
            y: 0.0
        )

    private var mechanumRotationInput =
        0.0


    // MARK: - Settings

    private let commandRepeatInterval =
        0.05

    private let joystickDeadZone =
        0.05

    private let diagonalDirectionThreshold =
        0.35

    // Maximum commanded linear speed in meters per second.
    private var maximumLinearSpeed: Double {
        switch driveMode {
        case .mechanum:
            return 0.32
        case .offroad:
            return 1.5
        }
    }

    private let maxAngularSpeed =
        Double.pi

    private let waterStrokeDistance:
        Double = 0.05

    private let waterStrokeSpeed:
        Double = 0.30

    private let baseGameplaySpeedMultiplier:
        Double = 0.80

    private let coinBoostGameplaySpeedMultiplier:
        Double = 0.90

    private let coinBoostDuration:
        TimeInterval = 2.0

    private let obstacleDamageStep:
        Double = 0.10

    private let shitZigzagSpeedFactor: Double = 0.30

    private let obstacleDamageCooldownDuration:
        TimeInterval = 10

    private(set) var minSpeedPercent:
        Int = 80

    private(set) var maxSpeedPercent:
        Int = 80


    // MARK: - Timer

    private var commandTimer:
        Timer?

    private let wifiMonitor =
        NWPathMonitor(requiredInterfaceType: .wifi)

    private var simulationOilEffectTask:
        Task<Void, Never>?

    private var physicalOilEffectTask:
        Task<Void, Never>?

    private var pendingPhysicalWaterModeAfterOil: Bool?

    private var simulationShitEffectTask:
        Task<Void, Never>?

    private var pendingWaterModeAfterOil: Bool?

    private var treeLightEffectTask:
        Task<Void, Never>?

    private var feedbackLightTask:
        Task<Void, Never>?

    private var isGameplayInputLocked =
        false

    private var isCheckingConnection =
        false

    private var isCyberbrickModeChanging = false


    // MARK: - Connection State

    var connectionState:
        ConnectionState {

        if isEnabled {
            return .enabled
        }

        if isWifiReachable {
            return .connected
        }

        return .disconnected
    }


    var currentSpeedPercent:
        Int {

        Int(
            round(
                gameplaySpeedMultiplier
                * 100
            )
        )
    }

    var currentHealthPercent: Int {
        // Use the existing damage and repair state as the health display.
        max(0, min(100, Int((normalGameplaySpeedMultiplier / baseGameplaySpeedMultiplier * 100).rounded())))
    }


    // MARK: - Effective Control Mode

    private var effectiveControlMode:
        RobotControlMode {

        isSimulationVisible ? .simulation : .real
    }

    var isSimulationDriveActive: Bool {
        isSimulationVisible && effectiveControlMode == .simulation
    }

    var isPhysicalDriveActive: Bool {
        hasSelectedRobot && isConnected && isEnabled && effectiveControlMode != .simulation
    }


    private var currentCollisionPose:
        RobotPose? {

        switch effectiveControlMode {

        case .real,
             .synchronized:
            return realRobotPose

        case .simulation:
            return eduardSimulation.pose
        }
    }


    private var blockingSafetyMargin:
        Float {

        switch effectiveControlMode {

        case .simulation:
            return 0.02

        case .real,
             .synchronized:
            return 0.05
        }
    }


    private var isCoinBoostActive:
        Bool {

        guard let coinBoostEndDate
        else {
            return false
        }

        return Date() < coinBoostEndDate
    }


    // MARK: - Init

    init(
        eduard:
            Eduard = Eduard(),

        eduardSimulation:
            EduardSimulation =
                EduardSimulation(),

        eduardOccluder:
            EduardOccluder =
                EduardOccluder()
    ) {

        self.eduard =
            eduard

        self.eduardSimulation =
            eduardSimulation

        self.eduardOccluder =
            eduardOccluder

        if !hasSelectedRobot {
            isSimulationVisible = true
            eduardSimulation.setVisible(true)
            controlMode = .simulation
        }
        wifiAccess.onAuthorizationChange = { [weak self] in
            self?.refreshConnectedWiFi()
        }
        startConnectionChecks()
    }


    deinit {

        commandTimer?
            .invalidate()

        wifiMonitor.cancel()
        wifiSelectionTask?.cancel()

        physicalOilEffectTask?
            .cancel()

        simulationOilEffectTask?
            .cancel()

        treeLightEffectTask?
            .cancel()

        feedbackLightTask?
            .cancel()

        gameplayDriveTask?
            .cancel()

        coinBoostTask?
            .cancel()

        waterStrokeTask?
            .cancel()
    }


    // ======================================================
    // MARK: - Gameplay Speed
    // ======================================================

    func setObstacleDamageHandler(
        _ handler: @escaping (MapObjectType) -> Void
    ) {

        onObstacleDamage =
            handler
    }


    func applyCoinSpeedBoost() {

        let now =
            Date()

        let startDate =
            max(
                coinBoostEndDate ?? now,
                now
            )

        coinBoostEndDate =
            startDate
                .addingTimeInterval(
                    coinBoostDuration
                )

        updateEffectiveGameplaySpeed()
        scheduleCoinBoostEndCheck()
    }


    func repairObstacleDamage() {

        normalGameplaySpeedMultiplier =
            baseGameplaySpeedMultiplier

        updateEffectiveGameplaySpeed()
    }


    private func applyObstacleDamage() {

        normalGameplaySpeedMultiplier =
            max(
                0,
                normalGameplaySpeedMultiplier
                - obstacleDamageStep
            )

        updateEffectiveGameplaySpeed()

        if canRunSimulationItemEffects {
            eduardSimulation.blinkLights(
                color: UIColor(red: 120 / 255, green: 0, blue: 0, alpha: 1),
                duration: 0.8
            )
        } else if isSimulationDriveActive == false {
            blinkObstacleDamageLights()
        }
    }


    private func canApplyObstacleDamage(
        for objectID:
            UUID
    ) -> Bool {

        guard let cooldownEndDate =
            obstacleDamageCooldownEndDates[
                objectID
            ]
        else {
            return true
        }

        return Date() >= cooldownEndDate
    }


    private func startObstacleDamageCooldown(
        for objectID:
            UUID
    ) {

        obstacleDamageCooldownEndDates[
            objectID
        ] =
            Date()
                .addingTimeInterval(
                    obstacleDamageCooldownDuration
                )
    }


    private func updateEffectiveGameplaySpeed() {

        gameplaySpeedMultiplier =
            isCoinBoostActive
            ? coinBoostGameplaySpeedMultiplier
            : normalGameplaySpeedMultiplier

        let percent =
            currentSpeedPercent

        minSpeedPercent =
            min(
                minSpeedPercent,
                percent
            )

        maxSpeedPercent =
            max(
                maxSpeedPercent,
                percent
            )
    }


    private func scheduleCoinBoostEndCheck() {

        coinBoostTask?
            .cancel()

        guard let coinBoostEndDate
        else {
            return
        }

        let delay =
            max(
                coinBoostEndDate.timeIntervalSinceNow,
                0
            )

        coinBoostTask =
            Task { @MainActor [weak self] in

                try? await Task.sleep(
                    for:
                        .seconds(
                            delay
                        )
                )

                guard let self,
                      Task.isCancelled == false
                else {
                    return
                }

                if self.isCoinBoostActive == false {

                    self.coinBoostEndDate =
                        nil

                    self.updateEffectiveGameplaySpeed()
                }

                self.coinBoostTask =
                    nil
            }
    }


    // ======================================================
    // MARK: - Connection
    // ======================================================

    func connect() {
        guard hasSelectedRobot && activeRobot.kind == .ros else { return }

        eduard.reconnect()

        isConnected =
            true

        statusMessage =
            "Ready for Eduard."
    }


    func reconnect() {

        connect()
    }

    func checkConnection() {
        guard hasSelectedRobot && activeRobot.kind == .ros && isCheckingConnection == false else { return }
        isCheckingConnection =
            true

        eduard.checkConnection { [weak self] isConnected in
            DispatchQueue.main.async {
                self?.isCheckingConnection =
                    false

                self?.reportPingResult(isConnected)
            }
        }
    }

    func disconnect() {
        if hasSelectedRobot && activeRobot.kind == .cyberbrick && isEnabled {
            let robot = cyberbrickRobot
            Task {
                try? await robot.setMotorsEnabled(false)
                try? await robot.turnOffLights()
            }
        }

        cancelPhysicalOilEffect()
        stopCommandLoop()
        if hasSelectedRobot && activeRobot.kind == .cyberbrick {
            cyberbrickRobot.drive(.stop)
            cyberbrickRobot.disconnect()
        }

        eduard.stop()
        
        eduard.stopLights()

        activeJoystickDirection =
            .idle

        mechanumRotationInput =
            0

        isConnected =
            false

        hasSuccessfulPing = false

        isEnabled =
            false

        statusMessage =
            "Disconnected."
    }

    private func reportPingResult(_ reachable: Bool) {
        // ICMP may be blocked even while the bridge accepts UDP commands.
        // A ping result must not overwrite the iPhone's Wi-Fi status.
        hasSuccessfulPing = reachable
        statusMessage = reachable
            ? "Eduard responds to ping."
            : "No ICMP reply. UDP control may still work."
    }


    // ======================================================
    // MARK: - Enable / Disable
    // ======================================================

    func toggleEnabled() {

        if isEnabled {
            sendDisable()
        } else {
            sendEnable()
        }
    }
    
    func sendEnable() {
        guard hasSelectedRobot else { return }
        if activeRobot.kind == .cyberbrick {
            setCyberbrickEnabled(true)
            return
        }

        // Recreate the UDP connection.
        //
        // This is especially important if the user
        // opened WiFi Settings and connected to Eduard
        // after the app had already been started.

        eduard.reconnect()


        eduard.setEnabled(
            true,
            driveMode:
                driveMode
        )


        isConnected =
            true

        isEnabled =
            true


        statusMessage =
            "Enable active."


        startCommandLoop()
    }


    func sendDisable(showFinishLights: Bool = false) {
        guard hasSelectedRobot else { return }
        if activeRobot.kind == .cyberbrick {
            cancelPhysicalOilEffect()
            feedbackLightTask?.cancel()
            treeLightEffectTask?.cancel()
            gameplayDriveTask?.cancel()
            gameplayDriveTask = nil
            gameplayDriveCommand = nil
            isGameplayDriveLocked = false
            stopJoystick()
            stopMechanumRotation()
            stopCommandLoop()
            cyberbrickRobot.drive(.stop)
            setCyberbrickEnabled(false, showFinishLights: showFinishLights)
            return
        }
        cancelPhysicalOilEffect()
        stopJoystick()
        stopMechanumRotation()
        stopCommandLoop()

        eduard.setEnabled(
            false,
            driveMode:
                driveMode
        )


        isEnabled =
            false

        setDisabledLightState()

        statusMessage =
            "Disable sent."
    }

    func finishRace() {
        if activeRobot.kind == .cyberbrick {
            sendDisable(showFinishLights: true)
        } else {
            sendDisable()
            startFinishLightEffect()
        }
    }


    private func setCyberbrickEnabled(_ enabled: Bool, showFinishLights: Bool = false) {
        guard !isCyberbrickModeChanging else { return }
        isCyberbrickModeChanging = true
        let robot = cyberbrickRobot
        let profileID = activeRobot.id

        Task { @MainActor [weak self] in
            defer { self?.isCyberbrickModeChanging = false }
            do {
                try await robot.setMotorsEnabled(enabled)
                guard let self, self.hasSelectedRobot, self.activeRobot.id == profileID,
                      self.cyberbrickRobot === robot else {
                    if enabled { try? await robot.setMotorsEnabled(false) }
                    return
                }
                self.isConnected = true
                self.isEnabled = enabled
                if enabled { self.startCommandLoop() }
                else { robot.disconnect() }
                do {
                    if enabled {
                        try await robot.showEnabledLights()
                    } else if showFinishLights {
                        try await robot.showEffectLights(.finish)
                        self.feedbackLightTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .seconds(10))
                            guard let self, !Task.isCancelled, !self.isEnabled,
                                  self.activeRobot.id == profileID,
                                  self.cyberbrickRobot === robot else { return }
                            try? await robot.turnOffLights()
                            self.feedbackLightTask = nil
                        }
                    } else {
                        try await robot.turnOffLights()
                    }
                    self.statusMessage = enabled ? "Cyberbrick enabled." : "Cyberbrick disabled."
                } catch {
                    self.statusMessage = "Cyberbrick motors \(enabled ? "enabled" : "disabled"); lights: \(error.localizedDescription)"
                }
            } catch {
                self?.statusMessage = "Cyberbrick: \(error.localizedDescription)"
            }
        }
    }

    func resetPhysicalRobot() {
        guard hasSelectedRobot && activeRobot.kind == .ros else { return }

        print(
            "# ROBOT RESET | Start"
        )

        resetGameplayState()

        eduard.reconnect()

        if isConnected {

            if isGhostPlaybackActive == false {
                eduard.drive(.stop)
            }

            eduard.setEnabled(
                false,
                driveMode:
                    driveMode
            )

            eduard.setEnabled(
                true,
                driveMode:
                    driveMode
            )

            isEnabled =
                true

            statusMessage =
                "Robot drive reset sent."

            startCommandLoop()
        } else {

            statusMessage =
                "Robot reset prepared. Connect Eduard first."
        }

        print(
            "# ROBOT RESET | Finished"
        )
    }


    // ======================================================
    // MARK: - Drive Mode
    // ======================================================

    func setDriveMode(
        _ mode:
            RobotDriveMode
    ) {

        guard driveMode != mode
        else {
            return
        }


        driveMode =
            mode

        RobotConfigurationStore.shared.updateActiveProfile { $0.driveMode = mode }
        activeRobot.driveMode = mode

        stopJoystick()


        if isEnabled {

            eduard.setEnabled(
                true,
                driveMode:
                    mode
            )
        }
    }


    // ======================================================
    // MARK: - Joystick
    // ======================================================

    func updateJoystickInput(
        x: Float,
        y: Float
    ) {

        guard isGameplayInputLocked == false,
              isGameplayDriveLocked == false
        else {
            return
        }

        if isWaterModeActive {

            updateWaterJoystickInput(
                x:
                    x,

                y:
                    y
            )

            return
        }

        joystickInput =
            normalizedJoystickInput(
                x:
                    Double(x),

                y:
                    Double(y)
            )


        activeJoystickDirection =
            joystickDirection(
                x:
                    joystickInput.x,

                y:
                    joystickInput.y
            )


        sendCurrentCommand()
    }


    func setGameplayInputLocked(
        _ isLocked:
            Bool
    ) {

        isGameplayInputLocked =
            isLocked

        if isLocked {

            joystickInput =
                (
                    x: 0,
                    y: 0
                )

            activeJoystickDirection =
                .idle

            mechanumRotationInput =
                0

            sendCurrentCommand()
        }
    }


    func resetGameplayEffects() {

        cancelPhysicalOilEffect()
        cancelSimulationItemEffects()

        treeLightEffectTask?
            .cancel()

        treeLightEffectTask =
            nil

        feedbackLightTask?
            .cancel()

        feedbackLightTask =
            nil

        gameplayDriveTask?
            .cancel()

        gameplayDriveTask =
            nil

        gameplayDriveCommand =
            nil

        coinBoostTask?
            .cancel()

        coinBoostTask =
            nil

        coinBoostEndDate =
            nil

        waterStrokeTask?
            .cancel()

        waterStrokeTask =
            nil

        isWaterModeActive =
            false

        waterStrokeArmed =
            false

        restoreWaterLights()

        setDisabledLightState()

        isGameplayDriveLocked =
            false

        isGameplayInputLocked =
            false

        normalGameplaySpeedMultiplier =
            baseGameplaySpeedMultiplier

        gameplaySpeedMultiplier =
            baseGameplaySpeedMultiplier

        minSpeedPercent =
            currentSpeedPercent

        maxSpeedPercent =
            currentSpeedPercent

        isMovementCurrentlyBlocked =
            false

        obstacleDamageCooldownEndDates
            .removeAll()

        blockingObjects
            .removeAll()

        blockingRevealedTreeIDs
            .removeAll()

        realRobotPose =
            nil

        feedbackLightTask?
            .cancel()

        feedbackLightTask =
            nil

        joystickInput =
            (
                x: 0,
                y: 0
            )

        activeJoystickDirection =
            .idle

        mechanumRotationInput =
            0

        sendCurrentCommand()
    }


    func resetGameplayState() {

        resetGameplayEffects()
    }


    func resetForManualControl() {

        resetGameplayState()
    }


    private func setDisabledLightState() {

        eduard.setLightMode(
            .running
        )

        eduard.setAllLightsColor(
            red:
                140,

            green:
                0,

            blue:
                255
        )
    }


    func updateBlockingObjects(
        _ objects:
            [PlacedMapObject],

        revealedTreeIDs:
            Set<UUID>
    ) {

        blockingObjects =
            objects

        blockingRevealedTreeIDs =
            revealedTreeIDs
    }

    // MARK: - Physical Oil Effect

    func startPhysicalOilEffect(duration: TimeInterval) {
        guard duration > 0,
              isConnected,
              isEnabled,
              isPhysicalDriveActive,
              isGhostPlaybackActive == false,
              isGameplayDriveLocked == false,
              physicalOilEffectTask == nil else { return }

        let resumeWater = isWaterModeActive
        if resumeWater { setWaterMode(false) }
        pendingPhysicalWaterModeAfterOil = resumeWater

        let previousLightMode = eduard.activeLightMode
        let previousColor = eduard.activeAllLightsColor

        isGameplayDriveLocked = true
        joystickInput = (x: 0, y: 0)
        mechanumRotationInput = 0
        activeJoystickDirection = .idle

        gameplayDriveCommand = RobotDriveCommand(
            forward: 0,
            sideways: 0,
            rotation: maxAngularSpeed * gameplaySpeedMultiplier
        )
        if activeRobot.kind == .cyberbrick {
            showCyberbrickEffectLights(.oil)
        } else {
            eduard.setAllLightsColor(red: 255, green: 80, blue: 80)
            eduard.setLightMode(.slowBlinking)
        }
        sendCurrentCommand()

        physicalOilEffectTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(duration))
            } catch {
                return
            }
            guard let self, Task.isCancelled == false else { return }
            self.gameplayDriveCommand = .stop
            self.sendCurrentCommand()
            self.gameplayDriveCommand = nil
            self.isGameplayDriveLocked = false
            self.physicalOilEffectTask = nil

            if self.activeRobot.kind == .cyberbrick {
                self.restoreCyberbrickLights()
            } else {
                self.eduard.setAllLightsColor(
                    red: previousColor.red,
                    green: previousColor.green,
                    blue: previousColor.blue
                )
                self.eduard.setLightMode(previousLightMode)
            }

            let resumeWater = self.pendingPhysicalWaterModeAfterOil ?? false
            self.pendingPhysicalWaterModeAfterOil = nil
            if resumeWater { self.setWaterMode(true) }
        }
    }

    private func cancelPhysicalOilEffect() {
        guard physicalOilEffectTask != nil else { return }
        physicalOilEffectTask?.cancel()
        physicalOilEffectTask = nil
        pendingPhysicalWaterModeAfterOil = nil
        if isConnected && isEnabled && isGhostPlaybackActive == false {
            if activeRobot.kind == .cyberbrick { cyberbrickRobot.drive(.stop) }
            else { eduard.drive(.stop) }
        }
        gameplayDriveCommand = nil
        isGameplayDriveLocked = false
    }

    func setWaterMode(
        _ active:
            Bool
    ) {

        if physicalOilEffectTask != nil {
            pendingPhysicalWaterModeAfterOil = active
            return
        }

        guard isWaterModeActive != active
        else {
            return
        }


        isWaterModeActive =
            active

        if active {

            if hasSelectedRobot && activeRobot.kind == .cyberbrick {
                showCyberbrickEffectLights(.water)
            } else {
                waterPreviousLightMode = eduard.activeLightMode
                waterPreviousAllLightsColor = eduard.activeAllLightsColor
                eduard.setLightMode(.rotation)
                eduard.setAllLightsColor(red: 0, green: 80, blue: 255)
            }

            gameplayDriveCommand =
                .stop

            sendCurrentCommand()

            gameplayDriveCommand =
                nil

            waterStrokeArmed =
                false

        } else {

            waterStrokeTask?
                .cancel()

            waterStrokeTask =
                nil

            waterStrokeArmed =
                false

            gameplayDriveCommand = .stop
            sendCurrentCommand()
            gameplayDriveCommand = nil
            restoreWaterLights()
        }
    }


    private func restoreWaterLights() {

        if hasSelectedRobot && activeRobot.kind == .cyberbrick {
            restoreCyberbrickLights()
            return
        }

        if let color =
            waterPreviousAllLightsColor {

            eduard.setAllLightsColor(
                red:
                    color.red,

                green:
                    color.green,

                blue:
                    color.blue
            )
        }

        if let mode =
            waterPreviousLightMode {

            eduard.setLightMode(
                mode
            )
        }

        waterPreviousLightMode =
            nil

        waterPreviousAllLightsColor =
            nil
    }


    private func blinkObstacleDamageLights() {

        blinkAllLights(
            red:
                120,

            green:
                0,

            blue:
                0,

            duration:
                0.8,

            mode:
                .slowBlinking
        )
    }


    func blinkCoinCollectedLights() {

        blinkAllLights(
            red:
                255,

            green:
                220,

            blue:
                0,

            duration:
                0.55,

            mode:
                .rotation
        )
    }


    func blinkItemboxCollectedLights() {

        blinkAllLights(
            red:
                180,

            green:
                80,

            blue:
                255,

            duration:
                0.8,

            mode:
                .rotation
        )
    }


    func blinkEggCollectedLights() {

        blinkAllLights(
            red:
                0,

            green:
                255,

            blue:
                0,

            duration:
                0.55,

            mode:
                .rotation
        )
    }


    func blinkEggsDeliveredLights() {

        blinkAllLights(
            red:
                0,

            green:
                255,

            blue:
                0,

            duration:
                1.5,

            mode:
                .rotation
        )
    }


    func startFinishLightEffect() {

        feedbackLightTask?
            .cancel()

        eduard.setLightMode(
            .rainbow
        )

        feedbackLightTask =
            Task { [weak self] in

                try? await Task.sleep(
                    for:
                        .seconds(
                            10
                        )
                )

                guard Task.isCancelled == false,
                      let self
                else {
                    return
                }

                self.eduard.setLightMode(
                    .enabled
                )

                self.feedbackLightTask =
                    nil
            }
    }


    private func blinkAllLights(
        red: Int,
        green: Int,
        blue: Int,
        duration: TimeInterval,
        mode: Eduard.LightMode
    ) {

        feedbackLightTask?
            .cancel()

        if hasSelectedRobot && activeRobot.kind == .cyberbrick {
            let robot = cyberbrickRobot
            let profileID = activeRobot.id
            let cyberbrickMode = mode == .rotation ? 4 : mode == .slowBlinking ? 2 : 1
            feedbackLightTask = Task { @MainActor [weak self] in
                try? await robot.showEffectLights(red: red, green: green, blue: blue, mode: cyberbrickMode)
                try? await Task.sleep(for: .seconds(duration))
                guard let self, !Task.isCancelled, self.isEnabled,
                      self.activeRobot.id == profileID, self.cyberbrickRobot === robot else { return }
                try? await robot.showEnabledLights()
                self.feedbackLightTask = nil
            }
            return
        }

        let previousLightMode =
            eduard.activeLightMode

        let previousAllLightsColor =
            eduard.activeAllLightsColor

        eduard.setLightMode(
            mode
        )

        eduard.setAllLightsColor(
            red:
                red,

            green:
                green,

            blue:
                blue
        )

        feedbackLightTask =
            Task { [weak self] in

                try? await Task.sleep(
                    for:
                        .seconds(
                            duration
                        )
                )

                guard Task.isCancelled == false,
                      let self
                else {
                    return
                }


                self.eduard.setAllLightsColor(
                    red:
                        previousAllLightsColor.red,

                    green:
                        previousAllLightsColor.green,

                    blue:
                        previousAllLightsColor.blue
                )

                self.eduard.setLightMode(
                    previousLightMode
                )

                self.feedbackLightTask =
                    nil
            }
    }

    private func showCyberbrickEffectLights(_ effect: CyberbrickRobot.LightEffect) {
        guard hasSelectedRobot && activeRobot.kind == .cyberbrick && isEnabled,
              !isCyberbrickModeChanging else { return }
        let robot = cyberbrickRobot
        Task { try? await robot.showEffectLights(effect) }
    }

    private func restoreCyberbrickLights() {
        guard hasSelectedRobot && activeRobot.kind == .cyberbrick && isEnabled,
              !isCyberbrickModeChanging else { return }
        let robot = cyberbrickRobot
        Task { try? await robot.showEnabledLights() }
    }

    func stopJoystick() {

        guard isGameplayInputLocked == false,
              isGameplayDriveLocked == false
        else {
            return
        }

        joystickInput =
            (
                x: 0,
                y: 0
            )

        activeJoystickDirection =
            .idle

        if isWaterModeActive {

            waterStrokeArmed =
                true
        }

        sendCurrentCommand()
    }


    // ======================================================
    // MARK: - Rotation
    // ======================================================

    func updateMechanumRotationInput(
        x: Float
    ) {

        guard isGameplayInputLocked == false,
              isGameplayDriveLocked == false
        else {
            return
        }

        guard driveMode == .mechanum
        else {
            return
        }

        if isWaterModeActive {

            updateWaterRotationInput(
                x:
                    x
            )

            return
        }


        let input =
            Double(x)

        mechanumRotationInput =
            abs(input) < joystickDeadZone
            ? 0
            : min(
                max(input, -1),
                1
            )

        sendCurrentCommand()
    }

    func stopMechanumRotation() {

        guard isGameplayInputLocked == false,
              isGameplayDriveLocked == false
        else {
            return
        }

        mechanumRotationInput =
            0

        sendCurrentCommand()
    }


    // ======================================================
    // MARK: - Water Movement
    // ======================================================

    private var canRunWaterStroke: Bool {
        guard isWaterModeActive, isGhostPlaybackActive == false else { return false }
        if effectiveControlMode == .simulation {
            return canRunSimulationItemEffects
        }
        return isConnected && isEnabled && isGameplayDriveLocked == false
    }

    private func updateWaterJoystickInput(
        x: Float,
        y: Float
    ) {

        let input =
            normalizedJoystickInput(
                x:
                    Double(x),

                y:
                    Double(y)
            )

        let magnitude =
            sqrt(
                input.x * input.x
                +
                input.y * input.y
            )

        if magnitude <= joystickDeadZone {

            waterStrokeArmed =
                true

            activeJoystickDirection =
                .idle

            return
        }


        activeJoystickDirection =
            joystickDirection(
                x:
                    input.x,

                y:
                    input.y
            )

        guard waterStrokeArmed
        else {
            return
        }


        waterStrokeArmed =
            false

        startWaterStroke(
            x:
                input.x,

            y:
                input.y
        )
    }


    private func startWaterStroke(
        x: Double,
        y: Double
    ) {

        guard canRunWaterStroke,
              waterStrokeTask == nil
        else {
            return
        }


        let magnitude =
            sqrt(
                x * x
                +
                y * y
            )

        guard magnitude > joystickDeadZone
        else {
            return
        }


        let normalizedX =
            x
            / magnitude

        let normalizedY =
            y
            / magnitude

        let forward =
            -normalizedY
            * waterStrokeSpeed

        let sideways =
            driveMode == .mechanum
            ? -normalizedX
                * waterStrokeSpeed
            : 0

        let command =
            RobotDriveCommand(
                forward:
                    forward,

                sideways:
                    sideways,

                rotation:
                    0
            )

        let duration =
            waterStrokeDistance
            / waterStrokeSpeed

        waterStrokeTask =
            Task { @MainActor [weak self] in

                guard let self
                else {
                    return
                }

                guard self.canRunWaterStroke else { return }


                gameplayDriveCommand =
                    command

                sendCurrentCommand()

                try? await Task.sleep(
                    for:
                        .seconds(
                            duration
                        )
                )

                guard Task.isCancelled == false,
                      self.canRunWaterStroke
                else {
                    return
                }


                gameplayDriveCommand =
                    .stop

                sendCurrentCommand()

                gameplayDriveCommand =
                    nil

                waterStrokeTask =
                    nil
            }
    }


    private func updateWaterRotationInput(
        x: Float
    ) {

        let input =
            Double(x)

        if abs(input) <= joystickDeadZone {

            waterStrokeArmed =
                true

            mechanumRotationInput =
                0

            return
        }


        guard waterStrokeArmed
        else {
            return
        }


        waterStrokeArmed =
            false

        startWaterRotationStroke(
            x:
                input
        )
    }


    private func startWaterRotationStroke(
        x: Double
    ) {

        guard canRunWaterStroke,
              waterStrokeTask == nil
        else {
            return
        }


        let direction =
            x < 0
            ? -1.0
            : 1.0

        let command =
            RobotDriveCommand(
                forward:
                    0,

                sideways:
                    0,

                rotation:
                    direction
                    * waterStrokeSpeed
                    * 2
            )

        let duration =
            waterStrokeDistance
            / waterStrokeSpeed

        waterStrokeTask =
            Task { @MainActor [weak self] in

                guard let self
                else {
                    return
                }

                guard self.canRunWaterStroke else { return }


                gameplayDriveCommand =
                    command

                sendCurrentCommand()

                try? await Task.sleep(
                    for:
                        .seconds(
                            duration
                        )
                )

                guard Task.isCancelled == false,
                      self.canRunWaterStroke
                else {
                    return
                }


                gameplayDriveCommand =
                    .stop

                sendCurrentCommand()

                gameplayDriveCommand =
                    nil

                waterStrokeTask =
                    nil
            }
    }


    // ======================================================
    // MARK: - Lights
    // ======================================================

    func sendLightMode(
        _ mode:
            Eduard.LightMode
    ) {

        switch effectiveControlMode {

        case .real:

            eduard.setLightMode(
                mode
            )


        case .simulation:

            eduardSimulation
                .setLightMode(
                    mode
                )


        case .synchronized:

            eduard.setLightMode(
                mode
            )

            // Does nothing when the AR model is hidden.
            eduardSimulation
                .setLightMode(
                    mode
                )
        }
    }


    func startShitEffect(
        duration:
            TimeInterval
    ) {

        guard isGameplayDriveLocked == false
        else {
            return
        }


        gameplayDriveTask?
            .cancel()


        gameplayDriveTask =
            Task { @MainActor [weak self] in

                guard let self
                else {
                    return
                }


                isGameplayDriveLocked =
                    true


                joystickInput =
                    (
                        x: 0,
                        y: 0
                    )

                activeJoystickDirection =
                    .idle

                mechanumRotationInput =
                    0


                if activeRobot.kind == .cyberbrick {
                    showCyberbrickEffectLights(.shit)
                } else {
                    sendLightMode(.rotation)
                    eduard.setAllLightsColor(red: 255, green: 100, blue: 0)
                }


                let diagonalComponent =
                    maximumLinearSpeed
                    * shitZigzagSpeedFactor
                    / sqrt(2.0)

                let diagonalLeft =
                    RobotDriveCommand(
                        forward:
                            diagonalComponent,
                        sideways:
                            diagonalComponent,
                        rotation:
                            0
                    )

                let diagonalRight =
                    RobotDriveCommand(
                        forward:
                            diagonalComponent,
                        sideways:
                            -diagonalComponent,
                        rotation:
                            0
                    )


                let commands =
                    [
                        diagonalLeft,
                        diagonalRight,
                        diagonalLeft,
                        diagonalRight
                    ]

                let segmentDuration =
                    duration
                    / Double(
                        commands.count
                    )


                for command in commands {

                    gameplayDriveCommand =
                        command

                    sendCurrentCommand()

                    try? await Task.sleep(
                        for:
                            .seconds(
                                segmentDuration
                            )
                    )

                    guard Task.isCancelled == false
                    else {

                        finishShitEffect(
                            switchToDimmedLights:
                                false
                        )
                        return
                    }
                }


                finishShitEffect(
                    switchToDimmedLights:
                        true
                )
            }
    }


    private func finishShitEffect(
        switchToDimmedLights:
            Bool
    ) {

        gameplayDriveCommand =
            .stop

        sendCurrentCommand()


        gameplayDriveCommand =
            nil

        if activeRobot.kind == .cyberbrick { restoreCyberbrickLights() }
        else if switchToDimmedLights { sendLightMode(.dimmed) }

        isGameplayDriveLocked =
            false

        activeJoystickDirection =
            .idle

        joystickInput =
            (
                x: 0,
                y: 0
            )

        mechanumRotationInput =
            0

        gameplayDriveTask =
            nil
    }


    func startTreeEffect(
        duration: TimeInterval
    ) {

        treeLightEffectTask?
            .cancel()

        if hasSelectedRobot && activeRobot.kind == .cyberbrick {
            showCyberbrickEffectLights(.tree)
            treeLightEffectTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(duration))
                guard let self, !Task.isCancelled else { return }
                self.restoreCyberbrickLights()
                self.treeLightEffectTask = nil
            }
            return
        }

        let previousLightMode =
            eduard.activeLightMode

        let previousAllLightsColor =
            eduard.activeAllLightsColor

        eduard.setLightMode(
            .rotation
        )

        eduard.setAllLightsColor(
            red:
                0,

            green:
                255,

            blue:
                0
        )

        print(
            "# TREE LIGHTS | physical Eduard green rotation"
        )


        treeLightEffectTask =
            Task { [weak self] in

                try? await Task.sleep(
                    for:
                        .seconds(
                            duration
                        )
                )


                guard Task.isCancelled == false,
                      let self
                else {
                    return
                }

                self.eduard.setAllLightsColor(
                    red:
                        previousAllLightsColor.red,

                    green:
                        previousAllLightsColor.green,

                    blue:
                        previousAllLightsColor.blue
                )

                self.eduard.setLightMode(
                    previousLightMode
                )
            }
    }

    // MARK: - Simulation Item Effects

    private var canRunSimulationItemEffects: Bool {
        isSimulationDriveActive && isLiveSyncEnabled == false
            && isGhostPlaybackActive == false
    }

    func stopSimulationItemEffects() {
        cancelSimulationItemEffects()
    }

    private func cancelSimulationItemEffects() {
        simulationShitEffectTask?.cancel()
        simulationShitEffectTask = nil
        simulationOilEffectTask?.cancel()
        simulationOilEffectTask = nil
        pendingWaterModeAfterOil = nil
        waterStrokeTask?.cancel()
        waterStrokeTask = nil
        gameplayDriveCommand = nil
        isGameplayDriveLocked = false
        isGameplayInputLocked = false
        isWaterModeActive = false
        waterStrokeArmed = false
        eduardSimulation.stop()
        eduardSimulation.stopItemEffects()
    }

    func setSimulationWaterMode(_ active: Bool) {
        guard canRunSimulationItemEffects || active == false else { return }
        if simulationOilEffectTask != nil {
            pendingWaterModeAfterOil = active
            return
        }
        if active && simulationShitEffectTask != nil {
            cancelSimulationItemEffects()
        }
        guard isWaterModeActive != active else { return }
        isWaterModeActive = active
        waterStrokeArmed = false
        eduardSimulation.setWaterEffect(active)

        if active {
            gameplayDriveCommand = .stop
            eduardSimulation.drive(.stop)
            gameplayDriveCommand = nil
        } else {
            waterStrokeTask?.cancel()
            waterStrokeTask = nil
            gameplayDriveCommand = nil
            eduardSimulation.drive(.stop)
        }
    }

    func startSimulationShitEffect(duration: TimeInterval) {
        guard canRunSimulationItemEffects,
              isGameplayDriveLocked == false else { return }
        simulationShitEffectTask?.cancel()
        isGameplayDriveLocked = true
        joystickInput = (x: 0, y: 0)
        mechanumRotationInput = 0
        activeJoystickDirection = .idle
        eduardSimulation.startShitEffect(duration: duration)

        // Consumenta's four alternating diagonal commands, confined to AR.
        let component = maximumLinearSpeed * shitZigzagSpeedFactor / sqrt(2.0)
        let commands = [
            RobotDriveCommand(forward: component, sideways: component, rotation: 0),
            RobotDriveCommand(forward: component, sideways: -component, rotation: 0),
            RobotDriveCommand(forward: component, sideways: component, rotation: 0),
            RobotDriveCommand(forward: component, sideways: -component, rotation: 0)
        ]

        simulationShitEffectTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for command in commands {
                guard Task.isCancelled == false,
                      self.canRunSimulationItemEffects else { return }
                self.gameplayDriveCommand = command
                self.sendCurrentCommand()
                try? await Task.sleep(for: .seconds(duration / Double(commands.count)))
            }
            guard Task.isCancelled == false,
                  self.canRunSimulationItemEffects else { return }
            self.gameplayDriveCommand = .stop
            self.sendCurrentCommand()
            self.gameplayDriveCommand = nil
            self.isGameplayDriveLocked = false
            self.simulationShitEffectTask = nil
        }
    }

    func startSimulationOilEffect(duration: TimeInterval) {
        guard duration > 0, canRunSimulationItemEffects,
              simulationOilEffectTask == nil else { return }

        // Oil takes over a running simulation item effect before locking the
        // joystick; otherwise Shit's drive lock discards the oil command.
        if simulationShitEffectTask != nil || isWaterModeActive {
            let shouldResumeWater = isWaterModeActive
            cancelSimulationItemEffects()
            if shouldResumeWater {
                pendingWaterModeAfterOil = true
            }
        }
        guard isGameplayDriveLocked == false else { return }

        isGameplayDriveLocked = true
        joystickInput = (x: 0, y: 0)
        mechanumRotationInput = 0
        activeJoystickDirection = .idle
        eduardSimulation.startOilEffect(duration: duration)

        // updateMovement subtracts command rotation; a negative command
        // preserves the previous positive, one-turn oil rotation.
        gameplayDriveCommand = RobotDriveCommand(
            forward: 0,
            sideways: 0,
            rotation: -(2 * .pi / duration)
        )
        sendCurrentCommand()

        simulationOilEffectTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(duration))
            } catch {
                return // Cancellation stops the simulation in cancelSimulationItemEffects.
            }
            guard let self else { return }
            guard self.canRunSimulationItemEffects else {
                self.cancelSimulationItemEffects()
                return
            }
            self.gameplayDriveCommand = .stop
            self.sendCurrentCommand()
            self.gameplayDriveCommand = nil
            self.isGameplayDriveLocked = false
            self.simulationOilEffectTask = nil
            if let pendingWaterMode = self.pendingWaterModeAfterOil {
                self.pendingWaterModeAfterOil = nil
                self.setSimulationWaterMode(pendingWaterMode)
            }
        }
    }

    // MARK: - Place Simulation at Start Line

    func placeSimulationAtStartLine(_ startLinePose: StartLinePose) {

        eduardSimulation.setPose(
            startLinePose.robotPose(behindBy: StartLinePose.startingClearance)
        )
    }


    func toggleSimulationVisibility() {

        isSimulationVisible.toggle()
        if isSimulationVisible == false {
            cancelSimulationItemEffects()
        }

        eduardSimulation.setVisible(
            isSimulationVisible
        )
    }


    // MARK: - Real Robot Pose

    func updateRealRobotPose(
        _ pose:
            RobotPose
    ) {

        // Always store the current physical pose.
        realRobotPose =
            pose

        eduardOccluder
            .setEnabled(
                true
            )

        eduardOccluder
            .setPose(
                pose
            )


        // Continuously transfer the physical pose
        // only when Live Sync is enabled.
        guard isLiveSyncEnabled
        else {
            return
        }


        eduardSimulation
            .setPose(
                pose
            )
    }

    func clearRealRobotPose() {
        realRobotPose = nil
        eduardOccluder.setEnabled(false)
    }


    // MARK: - Sync Now

    func synchronizeSimulationToEduard() {

        guard let realRobotPose
        else {
            return
        }


        eduardSimulation
            .setPose(
                realRobotPose
            )
    }


    // ======================================================
    // MARK: - Send Command
    // ======================================================

    private func sendCurrentCommand() {

        guard isGhostPlaybackActive == false else { return }
        if (simulationOilEffectTask != nil || simulationShitEffectTask != nil)
            && canRunSimulationItemEffects == false {
            cancelSimulationItemEffects()
        }
        var command: RobotDriveCommand

        if let gameplayDriveCommand {

            command =
                gameplayDriveCommand

        } else if isWaterModeActive {

            command =
                .stop

        } else {

            command =
                currentDriveCommand()
        }

        if let pose =
            currentCollisionPose {

            if let blockedObject =
                collisionManager.blockingObject(
                    actor: isSimulationDriveActive ? .simulation : .real,
                    robotPose:
                        pose,

                    command:
                        command,

                    objects:
                        blockingObjects,

                    revealedTreeIDs:
                        blockingRevealedTreeIDs,

                    additionalSafetyMargin:
                        blockingSafetyMargin
                ) {

                if hasLinearMovement(
                    command
                ),
                   isMovementCurrentlyBlocked == false,
                   canApplyObstacleDamage(
                    for:
                        blockedObject.id
                   ) {

                    isMovementCurrentlyBlocked =
                        true

                    startObstacleDamageCooldown(
                        for:
                            blockedObject.id
                    )

                    applyObstacleDamage()

                    onObstacleDamage?(
                        blockedObject.type
                    )
                } else if hasLinearMovement(
                    command
                ) {

                    isMovementCurrentlyBlocked =
                        true
                }

                command =
                    RobotDriveCommand(
                        forward:
                            0,
                        sideways:
                            0,
                        rotation:
                            command.rotation
                    )

            } else {

                isMovementCurrentlyBlocked =
                    false
            }

        } else {

            isMovementCurrentlyBlocked =
                false
        }


        switch effectiveControlMode {

        // --------------------------------------------------
        // Physical Eduard only
        // --------------------------------------------------

        case .real:

            eduardSimulation.stop()
            if hasSelectedRobot && activeRobot.kind == .cyberbrick {
                if isEnabled { cyberbrickRobot.drive(command) }
            } else {
                eduard.drive(command)
            }


        // --------------------------------------------------
        // Simulation only
        // --------------------------------------------------

        case .simulation:

            eduardSimulation.drive(
                command
            )


        // --------------------------------------------------
        // Physical + synchronized simulation
        // --------------------------------------------------

        case .synchronized:

            if hasSelectedRobot && activeRobot.kind == .cyberbrick {
                if isEnabled { cyberbrickRobot.drive(command) }
            } else {
                eduard.drive(command)
            }

            // The simulated position is supplied by
            // AprilTag #0 while synchronized.
            // Only animate the wheels here.

            eduardSimulation.animate(
                command
            )
        }
    }


    private func hasLinearMovement(
        _ command:
            RobotDriveCommand
    ) -> Bool {

        abs(
            command.forward
        )
        > 0.001
        ||
        abs(
            command.sideways
        )
        > 0.001
    }


    // ======================================================
    // MARK: - Drive Command
    // ======================================================

    private func currentDriveCommand()
        -> RobotDriveCommand {


        let magnitude =
            joystickMagnitude


        // ----------------------------------------------
        // Rotation
        // ----------------------------------------------

        let rotation:
            Double


        if driveMode == .mechanum {

                rotation =
                    mechanumRotationInput
                    * maxAngularSpeed
                    * gameplaySpeedMultiplier

        } else if driveMode == .offroad {

            rotation =
                -joystickInput.x
                * maxAngularSpeed
                * gameplaySpeedMultiplier

        } else {

            rotation =
                0
        }


        // ----------------------------------------------
        // No joystick movement
        // ----------------------------------------------

        guard magnitude
                > joystickDeadZone

        else {

            return RobotDriveCommand(
                forward:
                    0,

                sideways:
                    0,

                rotation:
                    rotation
            )
        }


        // ----------------------------------------------
        // Linear Movement
        // ----------------------------------------------

        let forward =
            -joystickInput.y
            * maximumLinearSpeed
            * gameplaySpeedMultiplier


        let sideways:
            Double


        if driveMode == .mechanum {

            sideways =
                -joystickInput.x
                * maximumLinearSpeed
                * gameplaySpeedMultiplier

        } else {

            sideways =
                0
        }


        return RobotDriveCommand(
            forward:
                forward,

            sideways:
                sideways,

            rotation:
                rotation
        )
    }


    // ======================================================
    // MARK: - Command Loop
    // ======================================================

    private func startCommandLoop() {

        stopCommandLoop()


        commandTimer =
            Timer.scheduledTimer(
                withTimeInterval:
                    commandRepeatInterval,

                repeats:
                    true
            ) { [weak self] _ in

                self?
                    .sendCurrentCommand()
            }
    }


    private func stopCommandLoop() {

        commandTimer?
            .invalidate()

        commandTimer =
            nil
    }


    private func startConnectionChecks() {
        wifiMonitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                self?.isWifiReachable = path.status == .satisfied
                if path.status == .satisfied {
                    self?.refreshConnectedWiFi()
                } else {
                    self?.currentWiFiSSID = nil
                    self?.lastObservedSSID = nil
                }
            }
        }
        wifiMonitor.start(queue: .global(qos: .utility))
    }


    // ======================================================
    // MARK: - Joystick Helpers
    // ======================================================

    private var joystickMagnitude:
        Double {

        sqrt(
            joystickInput.x
                * joystickInput.x
            +
            joystickInput.y
                * joystickInput.y
        )
    }


    private func normalizedJoystickInput(
        x: Double,
        y: Double
    ) -> (
        x: Double,
        y: Double
    ) {

        let clampedX =
            min(
                max(x, -1),
                1
            )

        let clampedY =
            min(
                max(y, -1),
                1
            )


        let magnitude =
            sqrt(
                clampedX
                    * clampedX
                +
                clampedY
                    * clampedY
            )


        guard magnitude > 1
        else {

            return (
                clampedX,
                clampedY
            )
        }


        return (
            clampedX / magnitude,
            clampedY / magnitude
        )
    }


    private func joystickDirection(
        x: Double,
        y: Double
    ) -> JoystickDirection {

        guard joystickMagnitude
                > joystickDeadZone

        else {
            return .idle
        }


        if y
            < -diagonalDirectionThreshold {

            if x
                < -diagonalDirectionThreshold {

                return .forwardLeft
            }


            if x
                > diagonalDirectionThreshold {

                return .forwardRight
            }


            return .forward
        }


        if y
            > diagonalDirectionThreshold {

            if x
                < -diagonalDirectionThreshold {

                return .backwardLeft
            }


            if x
                > diagonalDirectionThreshold {

                return .backwardRight
            }


            return .backward
        }


        if x
            < -diagonalDirectionThreshold {

            return .left
        }


        if x
            > diagonalDirectionThreshold {

            return .right
        }


        return .idle
    }
}
