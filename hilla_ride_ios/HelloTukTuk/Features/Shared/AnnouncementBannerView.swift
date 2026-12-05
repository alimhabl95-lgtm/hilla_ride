import FirebaseFirestore
import SwiftUI

private struct RewardSlide: Identifiable {
    let id: String
    let title: String
    let body: String
    let reward: String
    let toward: Int
    let target: Int
    let remaining: Int
}

/// Large teal-and-gold Hello Rewards banner. Admin announcements stay in a separate strip.
struct CustomerOffersBarView: View {
    @EnvironmentObject private var appState: AppState
    @State private var announcements: [Announcement] = []
    @State private var progress: [String: (toward: Int, target: Int)] = [:]
    @State private var watchTask: Task<Void, Never>?
    @State private var progressListener: ListenerRegistration?

    private let service = AnnouncementService()
    private let gold = Color(red: 0.91, green: 0.78, blue: 0.45)
    private let teal = Color(red: 0.024, green: 0.18, blue: 0.173)

    private var isAr: Bool { appState.language == .arabic }
    private var user: AppUser? { appState.currentUser }

    private var slides: [RewardSlide] {
        var out: [RewardSlide] = []
        if let user, user.loyaltyFreeRidesRemaining > 0 {
            let n = user.loyaltyFreeRidesRemaining
            out.append(RewardSlide(
                id: "free",
                title: isAr ? "مشوارك المجاني جاهز" : "Your free ride is ready",
                body: isAr
                    ? (n == 1 ? "احجز الآن — هذه الرحلة مجانية." : "لديك \(n) مشاوير مجانية.")
                    : (n == 1 ? "Book now — this trip is free." : "You have \(n) free rides."),
                reward: isAr ? "مشوار مجاني" : "Free ride",
                toward: 0,
                target: 0,
                remaining: 0
            ))
        }
        for item in announcements where !item.promotionId.isEmpty {
            if let user, !item.visibleToCustomer(createdAt: user.createdAt, completedRides: user.completedRidesCount) {
                continue
            }
            if out.count >= 6 { break }
            let stored = progress[item.promotionId]
            let target = stored?.target ?? item.ridesRequired
            let toward = stored?.toward ?? 0
            let remaining = target > 0 ? max(0, target - toward) : 0
            let n = target > 0 ? target : item.ridesRequired
            let storedTitle = item.localizedTitle(isAr: isAr)
            let storedBody = item.localizedBody(isAr: isAr)
            let freeOffer = storedTitle.contains("مجاني") || storedBody.contains("مجاني")
                || storedTitle.lowercased().contains("free") || storedBody.lowercased().contains("free")
            let title = n > 0 && freeOffer
                ? (isAr ? "كل \(n) مشاوير، مشوار علينا!" : "Every \(n) rides, one is on us!")
                : storedTitle
            var body = item.localizedBody(isAr: isAr)
            if body.trimmingCharacters(in: .whitespaces).isEmpty, remaining == 0, toward > 0 {
                body = isAr ? "مكافأتك جاهزة للاستخدام." : "Your reward is ready to use."
            }
            out.append(RewardSlide(
                id: item.id,
                title: title,
                body: body,
                reward: item.localizedReward(isAr: isAr),
                toward: toward,
                target: target,
                remaining: remaining
            ))
        }
        return out
    }

    var body: some View {
        let items = slides
        Group {
            if !items.isEmpty {
                TabView {
                    ForEach(items) { slide in
                        rewardCard(slide)
                            .padding(.horizontal, 12)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: items.count > 1 ? .automatic : .never))
                .frame(height: 200)
                .padding(.top, 8)
            }
        }
        .onAppear(perform: startWatching)
        .onDisappear(perform: stopWatching)
        .onChange(of: appState.currentUser?.uid) { _ in
            startWatching()
        }
    }

    private func rewardCard(_ slide: RewardSlide) -> some View {
        let cardTeal = Color(red: 0.055, green: 0.549, blue: 0.482)
        VStack(spacing: 8) {
            HStack {
                Text(isAr ? "مكافآت هلو" : "Hello Rewards")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: "gift")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(gold)
            }
            Text(slide.title)
                .font(.title3.weight(.heavy))
                .foregroundStyle(gold)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if !slide.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(slide.body)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            if slide.target > 0 {
                ProgressView(value: Double(min(slide.toward, slide.target)), total: Double(slide.target))
                    .tint(gold)
                    .scaleEffect(x: -1, y: 1)
                HStack {
                    Text(slide.remaining == 0 && slide.toward > 0
                         ? (isAr ? "مكافأتك جاهزة" : "Reward ready")
                         : (isAr ? "باقيلك \(slide.remaining) مشوار" : "\(slide.remaining) rides left"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("\(slide.toward) / \(slide.target)")
                        .font(.body.weight(.heavy))
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(cardTeal)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .environment(\.layoutDirection, .leftToRight)
    }

    private func startWatching() {
        stopWatching()
        watchTask = Task {
            for await batch in service.watchActiveBanners(audience: "customers") {
                guard !Task.isCancelled else { return }
                announcements = batch
            }
        }
        guard let uid = user?.uid, !uid.isEmpty else { return }
        progressListener = Firestore.firestore()
            .collection("promotionProgress")
            .whereField("userId", isEqualTo: uid)
            .limit(to: 20)
            .addSnapshotListener { snapshot, _ in
                var next: [String: (toward: Int, target: Int)] = [:]
                for doc in snapshot?.documents ?? [] {
                    let data = doc.data()
                    let promoId = data["promotionId"] as? String ?? ""
                    let target = (data["target"] as? NSNumber)?.intValue ?? 0
                    let windowRides = (data["windowRides"] as? NSNumber)?.intValue ?? 0
                    guard !promoId.isEmpty, target > 0 else { continue }
                    var toward = windowRides % target
                    if toward == 0 && windowRides > 0 { toward = target }
                    next[promoId] = (toward, target)
                }
                progress = next
            }
    }

    private func stopWatching() {
        watchTask?.cancel()
        watchTask = nil
        progressListener?.remove()
        progressListener = nil
    }
}

/// Admin announcements that are not Hello Rewards promotions.
struct CustomerAdminAnnouncementView: View {
    @EnvironmentObject private var appState: AppState
    @State private var announcements: [Announcement] = []
    @State private var watchTask: Task<Void, Never>?

    private let service = AnnouncementService()

    private var notice: Announcement? {
        announcements.first { $0.promotionId.isEmpty }
    }

    var body: some View {
        Group {
            if let notice {
                let isAr = appState.language == .arabic
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "megaphone.fill")
                        .foregroundStyle(BrandColors.tealDark)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(notice.localizedTitle(isAr: isAr))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(BrandColors.navy)
                        let body = notice.localizedBody(isAr: isAr)
                        if !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(body)
                                .font(.caption)
                                .foregroundStyle(BrandColors.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.sm)
                .background(Color(red: 0.93, green: 0.97, blue: 0.96))
            }
        }
        .onAppear {
            watchTask?.cancel()
            watchTask = Task {
                for await batch in service.watchActiveBanners(audience: "customers") {
                    guard !Task.isCancelled else { return }
                    announcements = batch
                }
            }
        }
        .onDisappear {
            watchTask?.cancel()
            watchTask = nil
        }
    }
}

struct AnnouncementBannerView: View {
    let audience: String

    var body: some View {
        if audience == "customers" {
            CustomerOffersBarView()
        } else {
            DriverOffersBarView()
        }
    }
}

struct DriverOffersBarView: View {
    @EnvironmentObject private var appState: AppState
    @State private var announcements: [Announcement] = []
    @State private var watchTask: Task<Void, Never>?
    private let service = AnnouncementService()

    private var reward: Announcement? {
        announcements.first { !$0.promotionId.isEmpty }
    }

    private var notice: Announcement? {
        announcements.first { $0.promotionId.isEmpty }
    }

    var body: some View {
        let isAr = appState.language == .arabic
        VStack(spacing: 0) {
            if let reward {
                VStack(alignment: .leading, spacing: 4) {
                    Text(isAr ? "مكافآت السائق" : "Driver rewards")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color(red: 0.95, green: 0.76, blue: 0.29))
                    Text(reward.localizedTitle(isAr: isAr))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    let detail = reward.localizedBody(isAr: isAr)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.9))
                    }
                    if reward.ridesRequired > 0 {
                        Text(isAr ? "الهدف: \(reward.ridesRequired) مشوار" : "Target: \(reward.ridesRequired) rides")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color(red: 0.95, green: 0.76, blue: 0.29))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color(red: 0.06, green: 0.14, blue: 0.25))
            }
            if let notice {
                HStack(alignment: .top, spacing: AppSpacing.sm) {
                    Image(systemName: "megaphone.fill")
                        .foregroundStyle(BrandColors.tealDark)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(notice.localizedTitle(isAr: isAr))
                            .font(.subheadline.weight(.semibold))
                        let detail = notice.localizedBody(isAr: isAr)
                        if !detail.isEmpty {
                            Text(detail).font(.caption).foregroundStyle(BrandColors.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.sm)
                .background(Color(red: 1, green: 0.97, blue: 0.93))
            }
        }
        .onAppear {
            watchTask?.cancel()
            watchTask = Task {
                for await batch in service.watchActiveBanners(audience: "drivers") {
                    guard !Task.isCancelled else { return }
                    announcements = batch
                }
            }
        }
        .onDisappear {
            watchTask?.cancel()
            watchTask = nil
        }
    }
}