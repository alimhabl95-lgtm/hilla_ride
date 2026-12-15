# Build 205 — test candidate (pre-publish)

**Version:** `1.1.4+205`  
**Purpose:** Internal / management testing before any store publish.  
**Not published.** Production **1.1.3** and live Cloud Functions remain unchanged until you approve deploy + publish.

## Scale / reliability hardening in this build

| Change | Why (1M users) |
| --- | --- |
| Walking route mode **forced off** in release/AOT | Prevents accidental slow/wrong footpath routing in store builds |
| Route cache TTL **45s** | Fewer duplicate Directions/callable hits under load |
| Waiting map shows **booked distance immediately** | No delay / interim wrong estimate while polyline loads |
| Offer dialog uses **ride.distanceKm** (204) | No extra Directions per offer popup |
| Shortest driving + clear fare/area errors (203/204) | Fewer booking mistakes |

## Artifacts

| Platform | Path / action |
| --- | --- |
| Android APK | `Desktop\hilla_ride_candidate_205\hilla_ride-1.1.4+205.apk` |
| Android AAB | `Desktop\hilla_ride_candidate_205\hilla_ride-1.1.4+205.aab` |
| iOS | Codemagic Flutter workflow `BUILD_NUMBER=205`, `submit_to_testflight: false` |

## Test before publish

1. Customer book Qasim↔Madhatiyah (~13–14 km), winding short trips, >20 km blocked with distance message.  
2. Driver: FG/BG/locked notification sound+vibrate.  
3. Admin (after hosting publish): System management, leaderboard, manager-only assistant create.  
4. Confirm no walking routes in release APK.  
5. Only after pass: approve functions gate deploy (if needed), then store submit.

## Do not

- Activate promotions / change pricing  
- Deploy functions or rules without approval  
- Submit to Play/App Store until this candidate is signed off  
