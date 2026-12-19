import CoreLocation
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Flutter
import Foundation
import Network

/// Native iOS presence. Core Location keeps GPS callbacks alive in the
/// background when the driver is online and Always permission is granted.
/// Heartbeats are independent of Flutter timers and of the GPS write cadence.
/// Old coordinates are never written as fresh.
final class DriverPresenceLocation: NSObject, CLLocationManagerDelegate {
  static let shared = DriverPresenceLocation()

  private let manager = CLLocationManager()
  private let pathMonitor = NWPathMonitor()
  private let monitorQueue = DispatchQueue(label: "hilla.presence.network")
  private var heartbeat: Timer?
  private var stationary: Timer?
  private var driverId: String?
  private var lastWriteAt: Date?
  private var lastHeartbeatAt: Date?
  private var lastCoordinate: CLLocationCoordinate2D?
  private var pendingHeartbeat = false
  private var pendingLocation: CLLocation?
  private var monitoringNetwork = false

  private override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyBest
    manager.distanceFilter = kCLDistanceFilterNone
    manager.activityType = .automotiveNavigation
    manager.pausesLocationUpdatesAutomatically = false
    manager.showsBackgroundLocationIndicator = true
  }

  func start(driverId: String) throws {
    guard !driverId.isEmpty else {
      throw NSError(domain: "DriverPresence", code: 1, userInfo: [NSLocalizedDescriptionKey: "missing_driver"])
    }
    guard FirebaseApp.app() != nil else {
      throw NSError(
        domain: "DriverPresence",
        code: 4,
        userInfo: [NSLocalizedDescriptionKey: "firebase_not_ready"]
      )
    }
    HillaApplyFirestoreSettingsIfNeeded()
    guard CLLocationManager.locationServicesEnabled() else {
      throw NSError(domain: "DriverPresence", code: 2, userInfo: [NSLocalizedDescriptionKey: "location_disabled"])
    }
    let status = manager.authorizationStatus
    guard status == .authorizedAlways else {
      throw NSError(domain: "DriverPresence", code: 3, userInfo: [NSLocalizedDescriptionKey: "location_permission_denied"])
    }
    if #available(iOS 9.0, *) {
      manager.allowsBackgroundLocationUpdates = true
    }
    self.driverId = driverId
    UserDefaults.standard.set(driverId, forKey: Self.driverKey)
    manager.startUpdatingLocation()
    manager.requestLocation()
    startTimers()
    watchNetwork()
    publishHeartbeat()
  }

  func stop() {
    heartbeat?.invalidate()
    heartbeat = nil
    stationary?.invalidate()
    stationary = nil
    manager.stopUpdatingLocation()
    driverId = nil
    pendingLocation = nil
    pendingHeartbeat = false
    lastWriteAt = nil
    lastHeartbeatAt = nil
    lastCoordinate = nil
    UserDefaults.standard.removeObject(forKey: Self.driverKey)
  }

  func resumeIfNeeded() {
    guard FirebaseApp.app() != nil else { return }
    guard driverId == nil,
          let stored = UserDefaults.standard.string(forKey: Self.driverKey),
          !stored.isEmpty else { return }
    try? start(driverId: stored)
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let location = locations.last, isFresh(location) else { return }
    publishLocation(location, force: false)
    if lastHeartbeatAt == nil || Date().timeIntervalSince(lastHeartbeatAt!) >= 75 {
      publishHeartbeat()
    }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    NSLog("DriverPresence location failed: \(error.localizedDescription)")
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    guard driverId != nil else { return }
    if manager.authorizationStatus != .authorizedAlways {
      stop()
    }
  }

  private func startTimers() {
    heartbeat?.invalidate()
    stationary?.invalidate()
    heartbeat = Timer.scheduledTimer(withTimeInterval: 75, repeats: true) { [weak self] _ in
      self?.publishHeartbeat()
    }
    stationary = Timer.scheduledTimer(withTimeInterval: 90, repeats: true) { [weak self] _ in
      self?.publishStationaryIfFresh()
    }
    if let heartbeat {
      RunLoop.main.add(heartbeat, forMode: .common)
    }
    if let stationary {
      RunLoop.main.add(stationary, forMode: .common)
    }
  }

  private func watchNetwork() {
    guard !monitoringNetwork else { return }
    monitoringNetwork = true
    pathMonitor.pathUpdateHandler = { [weak self] path in
      guard path.status == .satisfied else { return }
      DispatchQueue.main.async {
        self?.retryPending()
        self?.manager.requestLocation()
      }
    }
    pathMonitor.start(queue: monitorQueue)
  }

  private func publishHeartbeat() {
    guard let driverId else { return }
    lastHeartbeatAt = Date()
    guard canPublish(driverId) else {
      pendingHeartbeat = true
      return
    }
    Firestore.firestore().collection("drivers").document(driverId).updateData([
      "lastSeenAt": FieldValue.serverTimestamp(),
      "presenceVersion": 2,
    ]) { [weak self] error in
      self?.pendingHeartbeat = error != nil
    }
  }

  private func publishStationaryIfFresh() {
    guard let location = manager.location, isFresh(location) else {
      manager.requestLocation()
      return
    }
    let last = lastWriteAt ?? .distantPast
    if Date().timeIntervalSince(last) >= 90 {
      publishLocation(location, force: true)
    }
  }

  private func publishLocation(_ location: CLLocation, force: Bool) {
    guard isFresh(location) else { return }
    guard let driverId else { return }
    if !force && !shouldWrite(location) { return }
    pendingLocation = location
    guard canPublish(driverId) else { return }
    let heading = location.course >= 0 ? location.course : 0
    var payload: [String: Any] = [
      "latitude": location.coordinate.latitude,
      "longitude": location.coordinate.longitude,
      "heading": heading,
      "geohash": Self.geohash(location.coordinate.latitude, location.coordinate.longitude),
      "locationUpdatedAt": FieldValue.serverTimestamp(),
      "lastSeenAt": FieldValue.serverTimestamp(),
    ]
    if location.horizontalAccuracy >= 0 {
      payload["accuracyM"] = location.horizontalAccuracy
    }
    Firestore.firestore().collection("drivers").document(driverId).updateData(payload) { [weak self] error in
      guard let self else { return }
      if error == nil {
        self.lastWriteAt = Date()
        self.lastCoordinate = location.coordinate
        self.pendingLocation = nil
      }
    }
  }

  private func retryPending() {
    if pendingHeartbeat { publishHeartbeat() }
    if let location = pendingLocation, isFresh(location) {
      publishLocation(location, force: true)
    } else {
      pendingLocation = nil
      manager.requestLocation()
    }
  }

  private func canPublish(_ driverId: String) -> Bool {
    Auth.auth().currentUser?.uid == driverId
  }

  private func isFresh(_ location: CLLocation) -> Bool {
    let age = Date().timeIntervalSince(location.timestamp)
    return age >= 0 && age <= 15
  }

  private func shouldWrite(_ location: CLLocation) -> Bool {
    guard let lastCoordinate, let lastWriteAt else { return true }
    let previous = CLLocation(latitude: lastCoordinate.latitude, longitude: lastCoordinate.longitude)
    let moved = location.distance(from: previous)
    let elapsed = Date().timeIntervalSince(lastWriteAt)
    if elapsed < 3 && moved < 10 { return false }
    if moved >= 10 { return true }
    return location.speed >= 1 && elapsed >= 3
  }

  private static let driverKey = "hilla_presence_driver_id"

  static func geohash(_ latitude: Double, _ longitude: Double, precision: Int = 6) -> String {
    let base32 = Array("0123456789bcdefghjkmnpqrstuvwxyz")
    var latMin = -90.0, latMax = 90.0, lngMin = -180.0, lngMax = 180.0
    var hash = ""
    var bit = 0
    var ch = 0
    var isLng = true
    while hash.count < precision {
      if isLng {
        let mid = (lngMin + lngMax) / 2
        if longitude >= mid { ch = (ch << 1) + 1; lngMin = mid } else { ch <<= 1; lngMax = mid }
      } else {
        let mid = (latMin + latMax) / 2
        if latitude >= mid { ch = (ch << 1) + 1; latMin = mid } else { ch <<= 1; latMax = mid }
      }
      isLng.toggle()
      bit += 1
      if bit == 5 {
        hash.append(base32[ch])
        bit = 0
        ch = 0
      }
    }
    return hash
  }

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "hilla_ride/presence", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "start":
        let args = call.arguments as? [String: Any]
        let driverId = (args?["driverId"] as? String) ?? ""
        do {
          try shared.start(driverId: driverId)
          result(nil)
        } catch {
          result(FlutterError(code: "presence_start_failed", message: error.localizedDescription, details: nil))
        }
      case "stop":
        shared.stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
