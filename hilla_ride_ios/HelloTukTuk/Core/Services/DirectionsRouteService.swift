import CoreLocation
import FirebaseFunctions
import Foundation
import os.log

struct DrivingRouteResult {
    let path: [CLLocationCoordinate2D]
    let distanceKm: Double
    let durationMinutes: Int
}

/// Fetches road polylines via the same `getDrivingRoute` Cloud Function Flutter uses,
/// with optional direct Google fallbacks.
final class DirectionsRouteService {
    private let session: URLSession
    private let functions = Functions.functions(region: "us-central1")
    private let log = Logger(subsystem: "com.hillaride.hillaRide", category: "Directions")

    init(session: URLSession = .shared) {
        self.session = session
    }

    func routePath(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D
    ) async -> [CLLocationCoordinate2D] {
        if let full = await drivingRoute(from: origin, to: destination),
           full.path.count >= 3,
           full.distanceKm >= 0.05 {
            return full.path
        }
        return []
    }

    func drivingRoute(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D
    ) async -> DrivingRouteResult? {
        if let cloud = await cloudFunctionRoute(from: origin, to: destination) {
            return cloud
        }
        if let routes = await computeRoutes(from: origin, to: destination), routes.count >= 3 {
            let km = polylineLengthKm(routes)
            guard km >= 0.05 else { return nil }
            return DrivingRouteResult(
                path: routes,
                distanceKm: km,
                durationMinutes: NearbyProvidersService.estimateMinutes(distanceKm: km)
            )
        }
        if let legacy = await legacyDirections(from: origin, to: destination), legacy.count >= 3 {
            let km = polylineLengthKm(legacy)
            guard km >= 0.05 else { return nil }
            return DrivingRouteResult(
                path: legacy,
                distanceKm: km,
                durationMinutes: NearbyProvidersService.estimateMinutes(distanceKm: km)
            )
        }
        return nil
    }

    private func polylineLengthKm(_ path: [CLLocationCoordinate2D]) -> Double {
        guard path.count >= 2 else { return 0 }
        var total = 0.0
        for i in 1..<path.count {
            total += NearbyProvidersService.distanceKm(from: path[i - 1], to: path[i])
        }
        return total
    }

    private func cloudFunctionRoute(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D
    ) async -> DrivingRouteResult? {
        do {
            let result = try await functions.httpsCallable("getDrivingRoute").call([
                "originLat": origin.latitude,
                "originLng": origin.longitude,
                "destLat": destination.latitude,
                "destLng": destination.longitude
            ])
            guard let data = result.data as? [String: Any],
                  let encoded = data["encodedPolyline"] as? String,
                  !encoded.isEmpty else {
                return nil
            }
            let path = Self.decodePolyline(encoded)
            guard path.count >= 3 else { return nil }
            let distanceKm = (data["distanceKm"] as? NSNumber)?.doubleValue
                ?? polylineLengthKm(path)
            guard distanceKm >= 0.05 else { return nil }
            let durationMinutes = (data["durationMinutes"] as? NSNumber)?.intValue
                ?? NearbyProvidersService.estimateMinutes(distanceKm: distanceKm)
            return DrivingRouteResult(
                path: path,
                distanceKm: distanceKm,
                durationMinutes: max(1, durationMinutes)
            )
        } catch {
            log.error("getDrivingRoute CF failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func computeRoutes(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D
    ) async -> [CLLocationCoordinate2D]? {
        guard MapsConfig.useGooglePlacesHTTP,
              let url = URL(string: "https://routes.googleapis.com/directions/v2:computeRoutes") else {
            return nil
        }

        let body: [String: Any] = [
            "origin": [
                "location": [
                    "latLng": [
                        "latitude": origin.latitude,
                        "longitude": origin.longitude
                    ]
                ]
            ],
            "destination": [
                "location": [
                    "latLng": [
                        "latitude": destination.latitude,
                        "longitude": destination.longitude
                    ]
                ]
            ],
            "travelMode": "DRIVE",
            "routingPreference": "TRAFFIC_AWARE",
            "computeAlternativeRoutes": false,
            "languageCode": "ar-IQ",
            "units": "METRIC"
        ]

        guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = payload
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(MapsConfig.placesWebApiKey, forHTTPHeaderField: "X-Goog-Api-Key")
        request.setValue("routes.polyline.encodedPolyline", forHTTPHeaderField: "X-Goog-FieldMask")
        request.timeoutInterval = 8

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let routes = json["routes"] as? [[String: Any]],
                  let polyline = routes.first?["polyline"] as? [String: Any],
                  let encoded = polyline["encodedPolyline"] as? String else {
                return nil
            }
            return Self.decodePolyline(encoded)
        } catch {
            return nil
        }
    }

    private func legacyDirections(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D
    ) async -> [CLLocationCoordinate2D]? {
        guard MapsConfig.useGooglePlacesHTTP else { return nil }
        var components = URLComponents(string: "https://maps.googleapis.com/maps/api/directions/json")
        components?.queryItems = [
            URLQueryItem(name: "origin", value: "\(origin.latitude),\(origin.longitude)"),
            URLQueryItem(name: "destination", value: "\(destination.latitude),\(destination.longitude)"),
            URLQueryItem(name: "mode", value: "driving"),
            URLQueryItem(name: "region", value: "iq"),
            URLQueryItem(name: "key", value: MapsConfig.placesWebApiKey)
        ]
        guard let url = components?.url else { return nil }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (json["status"] as? String) == "OK",
                  let routes = json["routes"] as? [[String: Any]],
                  let overview = routes.first?["overview_polyline"] as? [String: Any],
                  let encoded = overview["points"] as? String else {
                return nil
            }
            return Self.decodePolyline(encoded)
        } catch {
            return nil
        }
    }

    static func decodePolyline(_ encoded: String) -> [CLLocationCoordinate2D] {
        var points: [CLLocationCoordinate2D] = []
        var index = encoded.startIndex
        var lat = 0
        var lng = 0

        while index < encoded.endIndex {
            var shift = 0
            var result = 0
            var byte: Int
            repeat {
                byte = Int(encoded[index].asciiValue ?? 63) - 63
                index = encoded.index(after: index)
                result |= (byte & 0x1f) << shift
                shift += 5
            } while byte >= 0x20 && index < encoded.endIndex
            let deltaLat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1)
            lat += deltaLat

            shift = 0
            result = 0
            repeat {
                byte = Int(encoded[index].asciiValue ?? 63) - 63
                index = encoded.index(after: index)
                result |= (byte & 0x1f) << shift
                shift += 5
            } while byte >= 0x20 && index < encoded.endIndex
            let deltaLng = (result & 1) != 0 ? ~(result >> 1) : (result >> 1)
            lng += deltaLng

            points.append(
                CLLocationCoordinate2D(
                    latitude: Double(lat) / 1e5,
                    longitude: Double(lng) / 1e5
                )
            )
        }
        return points
    }
}
