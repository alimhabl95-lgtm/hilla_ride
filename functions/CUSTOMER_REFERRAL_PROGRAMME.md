# Customer referral programme: backend contract

This is separate from the legacy `applyReferralCode` wallet programme. No
`config/app` fields, existing referral codes, customer balances, or loyalty and
promotion terms are migrated or overwritten. The new collections are callable
only under existing Firestore rules. Missing `customerReferralProgramme/settings`
means disabled, with a threshold of two rides, independent 50% rewards for one
ride each, a 30-day validity, ten rewarded invites per referrer, and zero spend
in all three budget periods.

## Customer callables

All use the authenticated caller; clients never supply a customer ID.

- `getReferralDashboard({})` returns `{ enabled, code, invitedCount,
  pendingCount, successfulCount, rewards, signupReferral }`. The code is a
  string, empty until one is issued. Rewards have `id`, `status` (`active`,
  `expired`, `consumed`), `remainingRides`, `reservedRides`, `expiresAt` (ISO 8601
  UTC), `type`, `value`, `discountedRides` and `maxDiscountIqd` (nullable).
  `remainingRides - reservedRides` is the currently available count before
  considering area, expiry or budget. `signupReferral` is null or `{ status:
  'pending'|'earned'|'capped', completedRides, requiredCompletedRides }`.
- `registerReferral({ code })` is for the newly authenticated customer, after
  the profile exists and before signing out or booking. It returns `{ ok,
  status }`; repeating the same code returns current status. It does not write
  to the user's wallet. Pass the new 12-character hex code, not a legacy
  wallet referral code.
- `quoteReferralDiscount({ originalFareIqd, districtId, subDistrictId })`
  returns `{ originalFareIqd, discountIqd, finalFareIqd, rewardId? }`. No
  applicable reward, exhausted budget, an automatic loyalty-free ride or a
  paused programme returns a zero-discount quote with no reward ID. This is a
  non-binding preview. The app chooses either referral, legacy promo or loyalty;
  discounts cannot be stacked.
- `createReferralRide`: send the existing `createRide` payload with
  `referralRewardId`, `originalFareIqd` (gross), `fareAmountIqd` (quoted final,
  including zero for a fully covered ride) and a `requestId` (e.g. UUID).
  Include the standard live customer GPS fields; the server validates the
  pickup area and recalculates the gross fare. Do not send legacy promo or
  loyalty fields for referral checkout. Generate a request ID once per
  booking intent and reuse it with the same route/reward/fare on retries.
  Returns `{ ok, rideId, status, originalFareIqd, discountIqd, finalFareIqd }`.
  An already-committed request returns that same ride even after cancellation,
  expiry, or a pause. A changed payload with the same ID is rejected. Refresh
  the quote on `referral_quote_changed`, `referral_reward_unavailable` or
  `referral_budget_exhausted`; don't silently book at a higher price. Without
  `referralRewardId`, the callable uses normal booking behavior, but clients
  should continue to use **the existing `createRide`** for ordinary bookings.

## Admin callables

The existing manager or assistant `rewards` permission applies. Both
`adminGetReferralProgramme({ afterId? })` and `adminSaveReferralProgramme({ config,
previewOnly })` return `{ config, stats, transactions }`. A save accepts a
strict patch (including partial reward objects). With `previewOnly: true` it
writes nothing and also returns `preview` with a 3,000 IQD example for each
reward, a projected cost for both grants and proposed budget availability.
`stats` includes invite and financial totals, area performance, liability
breakdown and current Baghdad budget limits, reservations and spend. Uncapped
percentage uses are reported separately from the known maximum liability.
`transactions` includes up to 50 events with ISO timestamps; use
`nextTransactionId` to fetch older rows. Redeemed events include original
fare, customer payment, compensation, commission and driver net. Admin exports
contain the history pages currently loaded in the dashboard.

Config fields:

- `enabled`, `requiredCompletedRides`, `maxRewardedReferrals` (lifetime per inviter).
- `referrerReward`, `referredReward`: `{ type: 'percent'|'fixed', value,
  discountedRides, maxDiscountIqd, validDays }`. Whole IQD and percentages
  only; `maxDiscountIqd: null` means no extra cap beyond the gross fare.
- `eligibleDistrictIds`, `eligibleSubDistrictIds`: empty lists are unrestricted;
  both filters apply if both are set.
- `dailyBudgetIqd`, `weeklyBudgetIqd`, `monthlyBudgetIqd`: zero prevents new
  spend; `null` explicitly removes the limit for that period.

## Lifecycle and accounting

The signup relationship snapshots the ride threshold and qualifying areas.
Only distinct cash-confirmed, started and ended, positive-fare rides booked
after signup attribution count. Fake, blocked or unapproved drivers, trips
with the inviter as driver, referral-discounted trips and free loyalty trips
do not count. A legitimate legacy promo ride that still collects cash can
qualify. For qualification and referral-ride acceptance, an approved driver
must have an existing backend audit record for approval or admin creation.
Manually imported drivers without that record can continue ordinary trips,
but require an audited approval for referral trips. Awarding both rewards and
advancing the invite is transactional;
remaining rewards keep their authored value, count, qualifying redemption
areas and expiry regardless of admin edits. Expiration starts at award.

Registration uses the Auth phone or canonical phone-derived Auth login, not
the mutable profile phone. It rejects self-referrals, identity reuse, blocked
or removed customers, non-new referred accounts (over 24 hours old or any
prior booking), legacy referral recipients, and invites that don't point to an
older account. Private identity bindings are retained to prevent a phone
from re-enrolling through account recreation. Password signup does not prove
phone possession, and the programme does not claim to detect coordinated
fraud across independent accounts and phone numbers.

A booking transaction reserves one available use and the same discount in all
three Baghdad buckets (Monday starts the week). Settlement converts those
exact booking-period reservations to spend, even if the day, week or month
has since changed. A cancel/expiry releases them without consuming a use;
redispatch is not a terminal cancellation. Disabling the programme stops new
registrations, qualifying progress and reservations without revoking grants
or releasing an active booking. Existing reservations can always settle or
release using their snapshotted values, even after expiry or budget cuts.

The driver collects 1,500 on a 3,000 IQD ride with a 50% referral benefit. A
10% commission is calculated from 3,000 (300 IQD); the driver wallet receives
a distinct 1,500 compensation credit with immutable ride financial detail
and a 300 commission debit, so cash plus
wallet movement is 2,700 IQD. Any existing driver commission benefit still
applies to the gross commission. The ride, compensation ledger entry,
commission ledger entry (if nonzero), driver wallet, reward use and budget
redemption commit together. The normal wallet trigger does not post either
entry again. If a driver has spent the prepaid balance after acceptance, an
exact debit can take this wallet below zero and block new offers until covered;
legacy cash debt is not cleared or incremented by referral settlement.

## Activation and limitations

Before enabling, verify rules/IAM and the live trigger wiring in staging.
For local transaction verification use
`firebase emulators:exec --project demo-hello-tuktuk-referral --only firestore "node functions/referral_emulator_check.cjs"`.
The deployment set must include the updated `confirmCashCollected`,
`applyPendingRideEarnings`, `cancelRide`, `acceptRide`, `rejectRide`, `assignNearestDriver`,
`onRideDispatchSync`, `onRideUpdated`, both existing expiry jobs, and the new
referral exports. **Do not redeploy `createRide`** for this feature. Old
settlement handlers must not run for active referral bookings. The referral
booking transaction serializes its own attempts and updates the same cooldown
as GPS-aware regular booking; it cannot retrofit that protection into an
unchanged old client booking without GPS that races from another session.

To roll back after an activation, first pause the programme in Referral &
Rewards Management. Keep the referral-aware settlement and cancellation
handlers deployed until all existing reserved rides have settled or been
cancelled. Do not delete the balances, ledger rows, reward grants or budgets.
The existing booking callable stays in place. The reward notification trigger
can be rolled back separately; already earned rewards remain visible on the
customer's referral dashboard.
