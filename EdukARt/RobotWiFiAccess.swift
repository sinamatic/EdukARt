import CoreLocation
import NetworkExtension

@MainActor
final class RobotWiFiAccess: NSObject, CLLocationManagerDelegate {
    private let locationManager = CLLocationManager()
    var onAuthorizationChange: (() -> Void)?

    override init() {
        super.init()
        locationManager.delegate = self
    }

    func requestAccessIfNeeded() {
        if locationManager.authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        }
    }

    func currentSSID() async -> String? {
        guard locationManager.authorizationStatus == .authorizedWhenInUse ||
              locationManager.authorizationStatus == .authorizedAlways,
              locationManager.accuracyAuthorization == .fullAccuracy else { return nil }
        return await NEHotspotNetwork.fetchCurrent()?.ssid
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onAuthorizationChange?()
    }
}
