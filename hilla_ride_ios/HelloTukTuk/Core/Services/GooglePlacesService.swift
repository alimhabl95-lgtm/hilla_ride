import CoreLocation
import FirebaseFunctions
import Foundation

struct PlacesSearchResult: Identifiable, Equatable {
    let label: String
    let latitude: Double
    let longitude: Double
    var placeId: String? = nil
    var sessionToken: String? = nil
    var coordinatesPending: Bool = false

    var id: String {
        if let placeId, !placeId.isEmpty { return placeId }
        return "\(latitude),\(longitude)|\(label)"
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var asMapPlace: MapPlace {
        MapPlace(label: label, coordinate: coordinate)
    }
}

enum PlacesSearchError: Equatable {
    case disabled
    case emptyQuery
    case httpStatus(Int)
    case network(String)
    case decode
    case apiDenied

    var debugDescription: String {
        switch self {
        case .disabled: return "Places HTTP disabled"
        case .emptyQuery: return "Empty query"
        case .httpStatus(let code): return "HTTP \(code)"
        case .network(let message): return "Network: \(message)"
        case .decode: return "Decode failed"
        case .apiDenied: return "API denied (403)"
        }
    }
}

/// Autocomplete through the signed-in Places proxy. Place Details runs only
/// after the customer selects a suggestion. Text Search runs once when
/// Autocomplete returns nothing.
final class GooglePlacesService {
    private let functions = Functions.functions(region: "us-central1")

    private(set) var lastError: PlacesSearchError?
    private(set) var apiDenied = false
    private var sessionToken = UUID().uuidString
    private var textSearchedQueries = Set<String>()

    func beginSession() {
        sessionToken = UUID().uuidString
        textSearchedQueries.removeAll()
    }

    func searchPlaces(
        query: String,
        center: CLLocationCoordinate2D,
        radiusKm: Double,
        languageCode: String,
        regionLabel: String? = nil,
        allowTextFallback: Bool = false,
        south: Double,
        west: Double,
        north: Double,
        east: Double,
        useCircle: Bool
    ) async -> [PlacesSearchResult] {
        lastError = nil
        if apiDenied {
            lastError = .apiDenied
            return []
        }
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else {
            lastError = .emptyQuery
            return []
        }
        let language = normalizedLanguageCode(languageCode)
        let radius = max(1000.0, min(radiusKm * 1000.0, 50_000.0))
        let predictions = await autocomplete(
            query: trimmedQuery,
            center: center,
            radiusMeters: radius,
            languageCode: language,
            south: south,
            west: west,
            north: north,
            east: east,
            useCircle: useCircle
        )
        let triedKey = trimmedQuery.lowercased()
        if !allowTextFallback || !predictions.isEmpty || apiDenied || lastError != nil || textSearchedQueries.contains(triedKey) {
            return predictions
        }
        textSearchedQueries.insert(triedKey)
        let label = regionLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let textQuery = label.isEmpty ? "\(trimmedQuery) Babil Iraq" : "\(trimmedQuery) \(label) Babil Iraq"
        return await textSearch(
            query: textQuery,
            center: center,
            radiusMeters: radius,
            languageCode: language,
            south: south,
            west: west,
            north: north,
            east: east,
            useCircle: useCircle
        )
    }

    func resolveSelection(_ result: PlacesSearchResult, languageCode: String) async -> PlacesSearchResult? {
        guard result.coordinatesPending, let placeId = result.placeId else {
            return result
        }
        let token = result.sessionToken ?? sessionToken
        let detailed = await placeDetails(
            placeId: placeId,
            sessionToken: token,
            languageCode: normalizedLanguageCode(languageCode),
            fallbackLabel: result.label
        )
        if detailed != nil {
            beginSession()
        }
        return detailed
    }

    private func autocomplete(
        query: String,
        center: CLLocationCoordinate2D,
        radiusMeters: Double,
        languageCode: String,
        south: Double,
        west: Double,
        north: Double,
        east: Double,
        useCircle: Bool
    ) async -> [PlacesSearchResult] {
        let payload: [String: Any] = [
            "query": query,
            "sessionToken": sessionToken,
            "languageCode": languageCode,
            "latitude": center.latitude,
            "longitude": center.longitude,
            "radiusMeters": radiusMeters,
            "restriction": useCircle ? "circle" : "rectangle",
            "south": south,
            "west": west,
            "north": north,
            "east": east
        ]
        if let data = await call("placesAutocomplete", payload) {
            if apiDenied || lastError != nil { return [] }
            return parseProxyList(data, pending: true)
        }
        if lastError == nil { lastError = .disabled }
        return []
    }

    private func textSearch(
        query: String,
        center: CLLocationCoordinate2D,
        radiusMeters: Double,
        languageCode: String,
        south: Double,
        west: Double,
        north: Double,
        east: Double,
        useCircle: Bool
    ) async -> [PlacesSearchResult] {
        let payload: [String: Any] = [
            "query": query,
            "languageCode": languageCode,
            "latitude": center.latitude,
            "longitude": center.longitude,
            "radiusMeters": radiusMeters,
            "reason": "autocomplete_empty",
            "restriction": useCircle ? "circle" : "rectangle",
            "south": south,
            "west": west,
            "north": north,
            "east": east
        ]
        if let data = await call("placesTextSearch", payload) {
            if apiDenied || lastError != nil { return [] }
            return parseProxyList(data, pending: false)
        }
        if lastError == nil { lastError = .disabled }
        return []
    }

    private func placeDetails(
        placeId: String,
        sessionToken: String,
        languageCode: String,
        fallbackLabel: String
    ) async -> PlacesSearchResult? {
        let payload: [String: Any] = [
            "placeId": placeId,
            "sessionToken": sessionToken,
            "languageCode": languageCode,
            "fallbackLabel": fallbackLabel
        ]
        if let data = await call("placesDetails", payload),
           let place = data["place"] as? [String: Any] {
            return parseProxyPlace(place, fallbackLabel: fallbackLabel)
        }
        if lastError == nil { lastError = .disabled }
        return nil
    }

    /// Returns nil when the proxy is not deployed. The app does not call
    /// Google Places with a client key. A denied response is not retried.
    private func call(_ name: String, _ payload: [String: Any]) async -> [String: Any]? {
        do {
            let result = try await functions.httpsCallable(name).call(payload)
            return result.data as? [String: Any]
        } catch {
            let ns = error as NSError
            let code = FunctionsErrorCode(rawValue: ns.code)
            let message = ns.localizedDescription
            if code == .failedPrecondition && message.contains("places_denied") {
                apiDenied = true
                lastError = .apiDenied
                return [:]
            }
            if code == .resourceExhausted || code == .unauthenticated || code == .invalidArgument {
                lastError = .httpStatus(code == .resourceExhausted ? 429 : 400)
                return [:]
            }
            if code == .notFound || code == .unimplemented {
                lastError = .disabled
                return nil
            }
            lastError = .network(message)
            return [:]
        }
    }

    private func parseProxyList(_ data: [String: Any], pending: Bool) -> [PlacesSearchResult] {
        let rows = data["results"] as? [[String: Any]] ?? []
        return rows.compactMap { parseProxyPlace($0, fallbackLabel: "", forcePending: pending) }
    }

    private func parseProxyPlace(
        _ place: [String: Any],
        fallbackLabel: String,
        forcePending: Bool? = nil
    ) -> PlacesSearchResult? {
        let pending = forcePending ?? (place["coordinatesPending"] as? Bool ?? false)
        let label = (place["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedLabel = (label?.isEmpty == false ? label! : fallbackLabel)
        guard !resolvedLabel.isEmpty else { return nil }
        if pending {
            guard let placeId = place["placeId"] as? String, !placeId.isEmpty else { return nil }
            return PlacesSearchResult(
                label: resolvedLabel,
                latitude: 0,
                longitude: 0,
                placeId: placeId,
                sessionToken: place["sessionToken"] as? String ?? sessionToken,
                coordinatesPending: true
            )
        }
        guard let lat = Self.doubleValue(place["latitude"]),
              let lng = Self.doubleValue(place["longitude"]) else {
            return nil
        }
        return PlacesSearchResult(
            label: resolvedLabel,
            latitude: lat,
            longitude: lng,
            placeId: place["placeId"] as? String,
            coordinatesPending: false
        )
    }

    private func normalizedLanguageCode(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("en") { return "en" }
        return "ar"
    }

    static func doubleValue(_ any: Any?) -> Double? {
        if let number = any as? NSNumber { return number.doubleValue }
        if let value = any as? Double { return value }
        if let value = any as? Float { return Double(value) }
        if let value = any as? Int { return Double(value) }
        if let value = any as? String { return Double(value) }
        return nil
    }
}
