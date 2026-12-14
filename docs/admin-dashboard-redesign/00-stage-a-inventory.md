# Stage A — Existing Admin Functionality Inventory

**Branch:** `dev/admin-dashboard-redesign`  
**Base commit:** `f970918` (1.1.4 source including campaigns UI, GPS work)  
**Project:** `hello-tiktok-57dc5`  
**Rule:** Every item below must remain reachable after the redesign (reorganized navigation is allowed; deletion is not).

## Shell

| Item | Location |
|------|----------|
| Root dashboard | `AdminDashboardScreen` |
| Collapsible sidebar | `AdminMainSideNav` |
| Nav destinations | `AdminMainNav` (28 items) |
| Overview home | `AdminHomeDashboard` |
| Global search | `AdminGlobalSearchField` |
| Owner broadcast | `AdminBroadcastActions` (owner manager only) |
| Profile chip | `AdminProfileButton` (read-only) |
| Login audit | callable `logAdminLogin` |

## Sidebar destinations (preserve all)

### Operations

| Nav | Screen | Sub-tabs / sections | Key actions |
|-----|--------|---------------------|-------------|
| Overview | `AdminHomeDashboard` | Metrics + quick actions | Navigate to other pages |
| Live map | `AdminLiveMapPanel` | Layer toggles | Open driver / ride |
| Trips | `AdminRidesWorkspace` | Active, History, Cancelled by drivers, Cancelled by customers, Cancel monitoring | Open ride detail |
| Failed bookings | `AdminFailedBookingsScreen` | List | Read-only |
| Customer feedback | `AdminRideFeedbackScreen` | Campaign editor | Save feedback campaigns |

### Users

| Nav | Screen | Sub-tabs / sections | Key actions |
|-----|--------|---------------------|-------------|
| Customers | `AdminCustomersPanel` | List + detail | Block/unblock, **admin password reset** |
| Drivers & approvals | `AdminPeopleWorkspace` | Pending, All drivers, Ratings | Approve/reject, create driver, fake test drivers, open detail |

### Financial management

| Nav | Screen | Key actions |
|-----|--------|-------------|
| Finance | `AdminSimpleFinancePage` | Driver balances + withdrawals tab |
| Driver wallets | `AdminDriverWalletsPage` | Low-balance threshold, open wallet |
| Platform commission | `AdminPlatformRevenuePage` | Save commission %, revenue tables |
| Financial requests | `AdminFinancialRequestsPage` | Approve/reject recharge & withdrawal |
| Trip pricing | `AdminPricingManagementPage` | Local, Cross-area, Escalation, History |
| Fare escalation | `AdminFareEscalationPanel` | Escalation rules (also under pricing) |
| Financial reports | `AdminReportsPanel` | CSV export |
| Cost monitoring | `AdminCostMonitoringScreen` | Setup guidance only (no live billing) |

### Marketing and growth

| Nav | Screen | Key actions |
|-----|--------|-------------|
| Rewards and announcements | `AdminSimpleRewardsPage` | Free-ride compensation, promotions, grants |
| Referral & rewards | `AdminReferralProgrammeScreen` | Programme settings, settlements |
| Announcements | `AdminAnnouncementsPage` | Edit/toggle announcements |
| Commercial ads | `AdminCommercialAdsScreen` | CRUD ads + image upload |
| Competitions | `AdminCompetitionsPage` | Save, close, winners, payments |
| Promotional campaigns | `AdminCampaignsPage` | Master switch, campaign CRUD, export |

### Communications / support / system

| Nav | Screen | Sub-tabs / sections | Key actions |
|-----|--------|---------------------|-------------|
| Push notifications | `AdminNotificationsCenterPanel` | Compose + history | Send broadcast |
| Complaints & support | `AdminSupportWorkspace` | Inbox, Inactive follow-up, Templates, Complaints, Failed bookings, Daily popup | Reply, resolve, send follow-ups |
| FAQ and support | `AdminHelpCenterScreen` | FAQ editor | Save help center |
| Service areas | `AdminServiceAreaTree` | Iraq tree | Enable/disable areas, boundary editor |
| Places | `AdminPlacesScreen` | Catalog | CRUD, bulk publish, import/rollback |
| App updates | `AdminAppUpdatesPage` | Android/iOS policy | Save via `saveAppConfig` |
| Permissions & settings | `AdminSettingsWorkspace` | App settings, Permissions, Audit log | Assistants, audit, maintenance |

### Settings → App settings inner tabs

Maintenance · App updates · Legal / About · Referral · Complaints threshold

## Detail screens (not sidebar items)

- `AdminDriverDetailScreen` — approve/reject/block, work area, docs, photos, earnings  
- `AdminCustomerDetailScreen` — profile, rides, block  
- `AdminRideDetailScreen` — status, map, earnings, promo  
- `AdminDriverWalletScreen` — ledger + `adjustDriverWallet`  
- `AdminCreateDriverScreen` — `createApprovedDriver`  
- `AdminAreaBoundaryEditorScreen` — polygons  
- `AdminPlaceImportReview` — import batch  
- `AdminSupportThreadScreen` — thread replies  

## Permission keys (server + UI)

`overview`, `pendingDrivers`, `activeRides`, `liveMap`, `allDrivers`, `customers`, `rideHistory`, `pricing`, `earnings`, `driverReviews`, `supportInbox`, `manageAssistants`, `promoCodes`, `monthlyLeaderboard`, `wallet`, `serviceAreas`, `rewards`, `businessPartners`, `complaints`, `notifications`, `driverPerformance`, `reports`, `auditLog`, `appSettings`

**Role templates today:** Super Admin, Operations, Finance, Support.

**Permission keys without a dedicated sidebar item:** `monthlyLeaderboard`, `businessPartners`, `driverPerformance` (orphan panels still on disk).

## Orphan / legacy UI (must not be discarded without a replacement path)

| Widget | Note |
|--------|------|
| `AdminSideNav` / `AdminHubShell` / `AdminHubSideNav` | Pre-redesign shells |
| `AdminOverviewPanel` | Older overview |
| `AdminOffersWorkspace`, promotions hub panels | Older offers UI |
| `AdminBusinessPartnersPanel` | Partners CRUD — **not in current nav** |
| `AdminLeaderboardPanel` | Monthly prize — **not in current nav** |
| `AdminBonusesPanel`, `AdminDriverPerformancePanel` | Orphan |
| `AdminWalletPanel`, `AdminEarningsPanel` | Superseded finance UI |
| `showAdminMoreMenu` | Unused overflow menu |

These must be preserved in source or explicitly remapped into the new navigation groups during Phase 1.

## Auth architecture (audit)

| Actor | Mechanism |
|-------|-----------|
| Customers / drivers | Firebase Auth email+password on synthetic `{9647…}@hello-tiktok.app` via `PhoneAuthCredentials` |
| Managers | Same phone+password path |
| Assistants | Email+password; pending approval |
| Customer password reset by admin | Callable `adminResetCustomerPassword` (exists) |
| Driver forced password change | `mustChangePassword` + `completeRequiredPasswordChange` |
| Self-service phone change | Callable `updateAccountPhone` (logged-in user) |
| Admin UI phone change for users | **Not present** — Phase 2 |
| Admin UI password reset for drivers | **Not present** as a dedicated control — Phase 2 |
| Passwords in Firestore / logs | Must never be stored or displayed |

## Production protection notes

- Published apps Android 1.1.3 (190) and iOS 1.1.3 (189) must not be rebuilt or broken by this project.  
- Promotional campaigns remain **off** until separately approved.  
- `lookupCustomerAccount` is already deployed for mobile Continue; this admin project must not redeploy unrelated functions.  
- Mobile confirmation-button work (build 200) lives in git stash on `dev/1.1.4-customer-campaigns` and is **out of scope** here.
