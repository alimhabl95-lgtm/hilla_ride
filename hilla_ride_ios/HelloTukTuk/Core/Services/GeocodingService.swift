import CoreLocation
import Foundation

final class GeocodingService {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func reverseGeocode(
        _ coordinate: CLLocationCoordinate2D,
        languageCode: String
    ) async -> String {
        guard MapsConfig.useGooglePlacesHTTP else {
            return ""
        }

        let lang = languageCode == "ar" ? "ar" : "en"
        let urlString = "https://maps.googleapis.com/maps/api/geocode/json?latlng=\(coordinate.latitude),\(coordinate.longitude)&language=\(lang)&key=\(MapsConfig.placesWebApiKey)"
        guard let url = URL(string: urlString) else {
            return ""
        }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]] else {
                return ""
            }
            if let label = Self.displayLabel(from: results, arabic: lang == "ar") {
                return label
            }
        } catch {
            return ""
        }
        return ""
    }

    /// Landmark, street, neighbourhood, then city. Never a raw coordinate.
    static func displayLabel(from results: [[String: Any]], arabic: Bool) -> String? {
        let preferred = [
            "point_of_interest", "establishment", "premise", "school",
            "hospital", "mosque", "place_of_worship", "restaurant", "store"
        ]
        for result in results {
            guard let components = result["address_components"] as? [[String: Any]] else { continue }
            var name: String?
            var area: String?
            for component in components {
                let types = component["types"] as? [String] ?? []
                let longName = (component["long_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if longName.isEmpty { continue }
                if name == nil && types.contains(where: preferred.contains) {
                    name = longName
                }
                if area == nil && (types.contains("neighborhood") || types.contains("sublocality") || types.contains("locality")) {
                    area = longName
                }
            }
            if let name {
                let label = area == nil || name.contains(area!) ? name : "\(name)، \(area!)"
                if acceptable(label, arabic: arabic) { return label }
            }
        }
        for result in results {
            if let formatted = result["formatted_address"] as? String,
               acceptable(formatted, arabic: arabic) {
                return formatted
            }
        }
        return nil
    }

    static func acceptable(_ value: String, arabic: Bool) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return false }
        if trimmed.range(of: #"-?\d+\.\d{3,}\s*,\s*-?\d+\.\d{3,}"#, options: .regularExpression) != nil {
            return false
        }
        if trimmed.range(of: #"^\d+$"#, options: .regularExpression) != nil { return false }
        if trimmed.range(of: #"^(طريق|route|road)\s*\d+$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return false
        }
        if arabic && trimmed.range(of: #"\p{Arabic}"#, options: .regularExpression) == nil {
            return false
        }
        return true
    }
}
