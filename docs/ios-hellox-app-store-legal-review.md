# Hello Tuk-Tuk iOS — HELLOX TECHNOLOGIES LTD App Store legal review

Scope: iOS app only (bundle `com.hillaride.hillaRide`, team `XAZ6V7UTYT`, App Store Connect app 6786867377). Android is unchanged.

Status: final versions awaiting owner sign-off (preview: https://hello-tiktok-57dc5--hellox-signoff-664ckepa.web.app/legal/). The live URLs still show the drafts. Nothing has been submitted to App Review.

## 1. Documents and public URLs

| Document | URL | Source file |
| --- | --- | --- |
| Privacy Policy | https://hello-tiktok-57dc5.web.app/legal/hellox-privacy.html | `web/legal/hellox-privacy.html` |
| Terms and Conditions | https://hello-tiktok-57dc5.web.app/legal/hellox-terms.html | `web/legal/hellox-terms.html` |

Both are static pages on Firebase Hosting and do not require sign-in. The final versions in the repository have no draft notice or placeholders; they replace the live drafts after owner sign-off.

The existing `privacy.html` / `terms.html` pages and the inline legal text in remote config are still used by Android and the web app. They are not shown on iOS.

## 2. Where the links appear in the iOS app

`LegalConfig.usesCompanyDocuments` is true only on iOS. On iOS, `LegalContentScreen.open` always opens the HELLOX URLs instead of the inline remote-config text.

- Sign-up screen: Privacy Policy and Terms links (before account creation).
- Driver registration screen: Privacy Policy and Terms links.
- Customer side menu: Privacy Policy and Terms of Service. The Terms item is shown on iOS only.
- Driver side menu: Privacy Policy and Terms of Service. The Terms item is shown on iOS only.
- Support screen: Privacy Policy and Terms.
- App bar legal documents button.

## 3. Data inventory (verified against the code)

| Data | Who | Why | Where stored | Shared with | Deleted by in-app account deletion? |
| --- | --- | --- | --- | --- | --- |
| Name, phone number | All | Account, sign-in (phone mapped to an internal auth email), shown to the other party in a ride | Firebase Auth, Firestore `users` | Firebase; the other party in a ride | Yes. A `released_phones` record (phone only) is kept until the number is registered again; it can no longer be listed by clients |
| Email | Optional | Account contact | Firestore `users` | Firebase | Yes |
| Password | All | Sign-in | Firebase Auth only | Firebase | Yes |
| Profile photo | Optional | Profile | Cloud Storage | Firebase; the other party in a ride | Yes |
| Driver age, ID photo, plate, colour, vehicle type, licence | Drivers | Verification, shown to customer (plate) | Firestore `drivers`, Storage | Firebase; customer sees plate. ID photo readable only by the driver and admins (via server) | Yes |
| Precise location | All (While Using only) | Pickup, nearby drivers, live tracking, area matching | Firestore user/driver/ride docs | Firebase; Google Maps Platform; the other party during a ride | Yes (with profile and rides) |
| Trip records (points, fare, commission, status, timestamps, ratings, cancellations) | All | Service, earnings, disputes | Firestore `rides` | Firebase; the other party | Yes. Also removes the trip from the other party's history |
| Ride rejections | Drivers | Do not re-offer rejected rides | Firestore | Firebase | Yes |
| Chat text | All | In-ride communication | Firestore ride sub-collection | Firebase; the other party | Yes |
| Chat voice messages | All | In-ride communication | Cloud Storage | Firebase; the other party | Yes |
| Support messages | All | Support | Firestore | Firebase | Yes |
| Complaints | All | Complaints handling | Firestore | Firebase | Yes (complaints the user submitted) |
| Wallet ledger, recharge requests (receipt screenshot), withdrawal requests (cardholder name, last 4 digits), reward payments | Drivers | Wallet and payouts | Firestore, Storage | Firebase; HELLOX staff | No: kept as financial records as long as the law requires. Full card number is stored server-only and erased when the withdrawal closes |
| Referral info, saved places, favourite businesses, reward progress | All | Rewards and offers | Firestore | Firebase | Yes (reward payments to drivers are kept as financial records) |
| Push token | All | Notifications | Firestore user doc | Firebase Cloud Messaging, Apple APNs | Yes |
| Language and notification preferences | All | App settings | On device (UserDefaults) | No one | Removed with the app |

No advertising, analytics, crash-reporting, or tracking SDKs are included in the iOS build. There is no App Tracking Transparency prompt because nothing tracks the user.

## 4. Third-party services and SDKs reviewed

- Firebase Authentication, Cloud Firestore, Cloud Storage, Cloud Functions, Cloud Messaging (Google LLC).
- Apple Push Notification service.
- Google Maps SDK for iOS, Places API, Routes API (Google LLC).
- OpenStreetMap-based services (Overpass API) for some place searches.
- External apps opened only when the user taps them: Waze, Google Maps, Apple Maps, WhatsApp.
- Device plugins: geolocator, image picker / camera, audio recorder, permission_handler, shared_preferences, url_launcher.

## 5. Permission review

| Permission | When requested | Purpose string (Info.plist) | Required to use the app? |
| --- | --- | --- | --- |
| Location (When In Use) | When a map or ride screen needs it | Pickup point, nearby drivers, sharing position with driver/customer during a ride; driver ride requests | No. Customers can set pickup manually. Drivers need it to receive rides, which is core to the driver role |
| Location (Always key) | Never requested. geolocator calls `requestWhenInUseAuthorization` when the When-In-Use key exists | States that the app does not track location in the background. The key is kept because the geolocator binary references the Always API, and App Store Connect flags a missing purpose string | No |
| Notifications | At first launch (`NotificationService.initialize` in `bootstrap.dart`) | System prompt | No. The app works if the user declines |
| Microphone | Only when recording a voice message | Voice messages during a ride | No |
| Camera / Photos | Only when picking a profile photo, driver ID, or wallet receipt | Profile photo, driver ID, wallet receipt | No |

There is no background location mode in `UIBackgroundModes`. Only `fetch` and `remote-notification` are declared.

## 6. Apple requirements checked

- 5.1.1(i): privacy policy link in the app and in App Store Connect. Done in the app; the URL must be entered in App Store Connect.
- 5.1.1(v): in-app account deletion exists (profile, then Delete account). Since 28 Nov 2026 it also deletes chat voice files, complaints the user submitted, ride rejection records, reward progress, all profile sub-collections, and pending withdrawals with their card numbers. Only financial records, the released-phone marker, and admin audit logs remain; the policy and the iOS deletion dialog say so.
- 5.1.1(ix): apps in sensitive categories should be submitted by a legal entity. The App Store seller name comes from the Apple Developer account. If the current account is an individual account, it must be converted to or re-enrolled as an organisation (HELLOX TECHNOLOGIES LTD, needs a D-U-N-S number) before the seller shows as the company. Only the account holder can do this with Apple.
- 5.1.2(i): the app does not require location or notifications to open or browse.
- Privacy manifest (`ios/Runner/PrivacyInfo.xcprivacy`) updated to declare the collected data types below.
- Export compliance: `ITSAppUsesNonExemptEncryption` is false.

## 7. Recommended App Privacy answers (App Store Connect)

Tracking: **No**, for all data types. Linked to the user: **Yes**, for all. Purpose: **App Functionality** only.

- Contact Info: Name, Email Address, Phone Number.
- Location: Precise Location.
- User Content: Photos or Videos, Audio Data, Customer Support, Other User Content (chat).
- Identifiers: User ID, Device ID (push token).
- Financial Info: Payment Info (withdrawal card number), Other Financial Info (wallet and earnings).
- Purchases: Purchase History (trip fares).
- Other Data: Other Data Types (driver ID document, vehicle details).

Not collected: Health, Fitness, Contacts, Browsing History, Search History, Sensitive Info, Diagnostics, Usage Data, Advertising Data.

## 8. Resolution of open items (28 Nov 2026)

Resolved from verified app behaviour or applicable law:
- Company number and registered office: confirmed by management.
- Data location: Firestore `nam5` (United States).
- Commission: percentage set by HELLOX, shown per ride in the driver wallet (no rate stated).
- Cancellation fees: none charged today (verified); any future fee must be shown in the app first.
- Fare disputes and complaints: handled through in-app complaints or email (no response-time commitment).
- Data-request response time: one month (UK GDPR Article 12).
- Driver minimum age 18: enforced in the sign-up form.
- Account deletion and card-number storage: fixed server-side (see section 10).

Owner decisions (recommended options used in the final text):
- Effective date: 1 December 2026.
- Customer minimum age: 18.
- Drivers are independent and not employees of HELLOX.
- Liability: standard UK consumer-safe wording; counsel review recommended.
- Governing law: Scotland, with consumers' mandatory local protections preserved.
- Apple Developer organisation account for the seller name.
- Arabic translation after English sign-off.

## 9. Build

- Codemagic workflow `hello-tuk-tuk-flutter-ios`, Xcode 27.2. Build 134 is in TestFlight; the next build will add the iOS-only deletion-dialog text.
- Upload to App Store Connect only (`submit_to_testflight: false`). Add the build to an internal tester group manually.
- Do not submit for App Review until the owner approves the build and both documents.

## 10. Backend privacy and security fixes deployed (28 Nov 2026)

- Account deletion extended (`deleteUserFirestoreData`, `deleteRidesForUser`).
- Withdrawal card numbers erased on cancel, reject, complete, and account deletion; the hourly `privacyMaintenance` job erases any remaining closed ones.
- Driver ID photos and wallet receipts: Storage reads limited to the owner (admins use server functions). The public ID-photo link is no longer stored on driver profiles, and existing links are revoked by `privacyMaintenance`.
- `released_phones`: clients can no longer list it; the old account ID is no longer stored.
- `requestPasswordReset` restricted to admins; `resetPasswordByPhoneVerified` now requires a verification code; the debug functions `sendWhatsAppOtpDebug` and `sendWhatsAppOtpDryRun` were deleted.
- Functions runtime moved to Node.js 22 (Node.js 20 can no longer be deployed).
- Still open: `resetPasswordByPhone` (used by Forgot Password) accepts any phone number without verification. This is the owner's decision.
- Still open: `users` and `drivers` profiles are readable by every signed-in user. Fixing this needs app changes on both platforms.