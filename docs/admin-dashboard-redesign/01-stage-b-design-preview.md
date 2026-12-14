# Stage B — Design Preview

**Branch:** `dev/admin-dashboard-redesign`  
**Goal:** Desktop-first Hello Tuk-Tuk admin chrome and navigation for approval before Phase 1 page migration.

## Brand tokens

| Token | Value |
|-------|-------|
| Primary orange | `#F97316` |
| Dark orange | `#EA580C` |
| Dark navy | `#0F172A` |
| Sidebar | `#1E293B` |
| Content background | `#F5F7FA` |
| Success | `#16A34A` |
| Danger | `#DC2626` |
| Cards | White (light) / `#1E293B` (dark) |

Light and dark modes are toggled from the top bar. Existing page bodies keep working; Phase 1 will restyle tables and forms page by page.

## Navigation groups (all previous destinations kept)

1. **Dashboard** — Overview  
2. **Operations** — Live map, Trips, Failed bookings, Customer feedback  
3. **Users** — Customers, Drivers & approvals  
4. **Financial management** — Finance, Driver wallets, Platform commission, Financial requests  
5. **Marketing and growth** — Rewards, Referral, Announcements, Commercial ads, Competitions, Promotional campaigns  
6. **Communications** — Push notifications  
7. **Service areas and pricing** — Service areas, Places, Trip pricing, Fare escalation  
8. **Customer support** — Complaints & support, FAQ  
9. **Analytics and reports** — Financial reports, Cost monitoring  
10. **System administration** — App updates, Permissions & settings  

Sidebar groups collapse/expand. The group that contains the current page stays open.

## What Stage B changed

- `admin_chrome.dart` — brand theme, compact cards, page header helper, dark theme  
- `admin_main_nav.dart` — remapped groups and stable sort order  
- `admin_main_side_nav.dart` — collapsible groups, orange selection  
- `admin_dashboard_screen.dart` — theme wiring, dark-mode toggle, compact top bar  
- `admin_home_dashboard.dart` — orange KPI accents  

No Cloud Functions, rules, pricing values, or mobile apps were changed.

## How to preview

**Staging preview channel (14 days):**  
https://hello-tiktok-57dc5--admin-redesign-stage-b-ntwwup67.web.app  

Expires: 2026-12-28. This is a Hosting **preview channel**, not the live production Hosting release.

Local rebuild: `flutter build web --release -t lib/main_admin.dart`  
Local run: `flutter run -d chrome -t lib/main_admin.dart`

## Approval checklist

- [ ] Sidebar groups and Arabic/English labels  
- [ ] Orange brand vs previous teal accent  
- [ ] Light and dark modes  
- [ ] Compact top bar on a laptop width  
- [ ] Every previous page still reachable  
- [ ] Approve before Stage C (full page restyle/migration)  
