import FirebaseFirestore
import Foundation

struct Announcement: Identifiable, Equatable {
    let id: String
    let audience: String
    let title: String
    let body: String
    let createdAt: Date?
    let showAsBanner: Bool
    let ridesRequired: Int
    let promotionId: String
    let titleAr: String
    let titleEn: String
    let bodyAr: String
    let bodyEn: String
    let audienceSegment: String
    let registrationCutoffAt: Date?
    let rewardValueAr: String
    let rewardValueEn: String

    init?(documentID: String, data: [String: Any]) {
        id = documentID
        audience = data["audience"] as? String ?? ""
        title = data["title"] as? String ?? ""
        body = data["body"] as? String ?? ""
        if let timestamp = data["createdAt"] as? Timestamp {
            createdAt = timestamp.dateValue()
        } else {
            createdAt = nil
        }
        let bannerFlag = data["showAsBanner"]
        if let boolFlag = bannerFlag as? Bool {
            showAsBanner = boolFlag
        } else if let intFlag = bannerFlag as? Int {
            showAsBanner = intFlag != 0
        } else {
            showAsBanner = false
        }
        ridesRequired = (data["ridesRequired"] as? NSNumber)?.intValue
            ?? (data["target"] as? NSNumber)?.intValue
            ?? 0
        promotionId = data["promotionId"] as? String ?? ""
        titleAr = data["titleAr"] as? String ?? ""
        titleEn = data["titleEn"] as? String ?? ""
        bodyAr = data["bodyAr"] as? String ?? ""
        bodyEn = data["bodyEn"] as? String ?? ""
        audienceSegment = data["audienceSegment"] as? String ?? "all"
        registrationCutoffAt = (data["registrationCutoffAt"] as? Timestamp)?.dateValue()
        rewardValueAr = data["rewardValueAr"] as? String ?? ""
        rewardValueEn = data["rewardValueEn"] as? String ?? ""
        let starts = (data["startsAt"] as? Timestamp)?.dateValue()
        self.startsAt = starts
        guard !title.isEmpty || !titleAr.isEmpty || !titleEn.isEmpty else { return nil }
    }

    let startsAt: Date?

    func localizedTitle(isAr: Bool) -> String {
        let preferred = isAr ? titleAr : titleEn
        let fallback = isAr ? titleEn : titleAr
        if !preferred.trimmingCharacters(in: .whitespaces).isEmpty { return preferred }
        if !fallback.trimmingCharacters(in: .whitespaces).isEmpty { return fallback }
        return title
    }

    func localizedBody(isAr: Bool) -> String {
        let preferred = isAr ? bodyAr : bodyEn
        let fallback = isAr ? bodyEn : bodyAr
        if !preferred.trimmingCharacters(in: .whitespaces).isEmpty { return preferred }
        if !fallback.trimmingCharacters(in: .whitespaces).isEmpty { return fallback }
        return body
    }

    func localizedReward(isAr: Bool) -> String {
        let preferred = isAr ? rewardValueAr : rewardValueEn
        let fallback = isAr ? rewardValueEn : rewardValueAr
        if !preferred.trimmingCharacters(in: .whitespaces).isEmpty { return preferred }
        return fallback
    }

    func visibleToCustomer(createdAt: Date?, completedRides: Int) -> Bool {
        switch audienceSegment {
        case "existing":
            let before = startsAt != nil && createdAt != nil && createdAt! < startsAt!
            return completedRides > 0 || before
        case "new":
            if let startsAt {
                return createdAt != nil && createdAt! >= startsAt
            }
            return completedRides == 0
        case "first_registered":
            guard let registrationCutoffAt else { return true }
            return createdAt != nil && createdAt! <= registrationCutoffAt
        default:
            return true
        }
    }
}
