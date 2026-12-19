# Build 227 iOS crash — symbolication

**Date:** 2026-12-19  
**Release approval:** blocked. Physical-device regression has not been run.  
**Rebuilds:** stopped.

## Artifacts

| Artifact | Result |
|----------|--------|
| Crash report | `C:\Users\Bi\Downloads\Runner-2026-12-19-132533.ips` |
| IPA | `C:\Users\Bi\Downloads\hilla_ride.ipa`, 1.1.6 (227), `com.hillaride.hillaRide` |
| Runner UUID | `9E95E37C-DFBA-3741-A792-5BA54A2D4EE1` in crash, IPA binary, and IPA `Symbols/9E95E37C-DFBA-3741-A792-5BA54A2D4EE1.symbols` |
| Load address | `0x104e14000` / `4376838144` |
| `Runner.app.dSYM` bundle | Not retrieved. App Store Connect `dSYMUrl` is still `null`. Codemagic archive download remains blocked. |
| Symbols used | IPA `Symbols` package generated from `/Users/builder/clone/build/ios/archive/Runner.xcarchive/dSYMs/Runner.app.dSYM`. UUID matches. |

The `.ips` file does not contain an `exceptionReason` or NSException name. Those strings below come from the symbolicated frames and the matching Runner binary, not from a missing field in the crash JSON.

## Crash facts

- `EXC_CRASH (SIGABRT)`, Abort trap 6, `abort() called`
- Uncaught Objective-C exception on Thread 0, main queue
- Foreground, iPhone16,2, iOS 27.2.1, TestFlight
- Launch 13:10:25, crash 13:25:33 Asia/Baghdad, uptime 15m 08s
- Thread 1 is `com.google.firebase.firestore`. That queue is not the cause. The faulting frames are.

## Symbolicated last-exception backtrace

| Runtime | Offset | Symbol |
|---------|--------|--------|
| `0x1056f2804` | 9299972 | `firebase::firestore::util::ObjcThrowHandler` + 112 |
| `0x1056f22cc` | 9298636 | `firebase::firestore::util::Throw` + 20 |
| `0x105710f88` | 9424776 | `firebase::firestore::util::ThrowIllegalState<>` + 56 |
| `0x105710f2c` | 9424684 | `firebase::firestore::api::Firestore::set_settings` + 180 |
| `0x10572e458` | 9544792 | `-[FIRFirestore setSettings:]` + 116 |
| `0x104e5c868` | 297064 | `-[FLTFirebaseFirestorePlugin getFIRFirestoreFromAppNameFromPigeon:]` + 1012, `FLTFirebaseFirestorePlugin.m:294:5` |
| `0x104e5df60` | 302944 | `-[FLTFirebaseFirestorePlugin querySnapshotApp:path:isCollectionGroup:parameters:options:includeMetadataChanges:source:completion:]` + 116, `FLTFirebaseFirestorePlugin.m:555` |
| `0x104e76a14` | 403988 | `___SetUpFirebaseFirestoreHostApiWithSuffix_block_invoke_3.509` + 384, `FirestoreMessages.g.m:1927:7` |

C++ frames have function names from the matching symbols package. That package has no source-line records for those Firestore C++ functions.

## Throwing function, reason, source

The throwing path is `Firestore::set_settings` → `ThrowIllegalState` → `Throw` → `ObjcThrowHandler`.

`ThrowIllegalState` is the illegal-state path. In this Runner binary, `Firestore::set_settings` raises that path with:

> Firestore instance has already been started and its settings can no longer be changed. You can only set settings before calling any other methods on a Firestore instance.

The same function also contains the `sslEnabled` / host check, but that check uses the invalid-argument throw path. Frame 3 is `ThrowIllegalState`, so the crash is the already-started settings assignment.

cloud_firestore 6.6.0 always assigns `firestore.settings = settings` the first time a plugin instance is created. The crash happened on a `querySnapshot` call that created that instance after Firestore had already started.

## Local fix, not rebuilt

- Native `HillaFirestoreSettingsGuard` applies the 20 MB cache settings at launch and ignores later `setSettings:` assignments, including the plugin assignment.
- Dart no longer writes Firestore settings on iOS.
- Native driver presence applies settings before its first `Firestore.firestore()` use.
- Pending inbox and driver-bell corrections remain in the local tree.

No mobile rebuild, TestFlight upload, production write, or publication was done. 20 consecutive cold launches, including offline and recovery, are still required.
