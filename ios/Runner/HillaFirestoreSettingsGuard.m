#import "HillaFirestoreSettingsGuard.h"

#import <FirebaseCore/FirebaseCore.h>
#import <FirebaseFirestore/FirebaseFirestore.h>

// Build 227 crash, UUID 9E95E37C-DFBA-3741-A792-5BA54A2D4EE1:
// querySnapshot -> getFIRFirestoreFromAppNameFromPigeon assigned
// FIRFirestore.settings after Firestore had already started.
// Settings are assigned once, before first use. Later callers reuse that
// assignment and do not write settings again.

static NSLock *HillaFirestoreSettingsLock(void) {
  static NSLock *lock;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    lock = [[NSLock alloc] init];
  });
  return lock;
}

static BOOL gSettingsApplied = NO;

static FIRFirestoreSettings *HillaMakeFirestoreSettings(void) {
  FIRFirestoreSettings *settings = [[FIRFirestoreSettings alloc] init];
  settings.cacheSettings =
      [[FIRPersistentCacheSettings alloc] initWithSizeBytes:@(20 * 1024 * 1024)];
  return settings;
}

BOOL HillaFirestoreSettingsAlreadyApplied(void) {
  NSLock *lock = HillaFirestoreSettingsLock();
  [lock lock];
  BOOL applied = gSettingsApplied;
  [lock unlock];
  return applied;
}

void HillaApplyFirestoreSettingsIfNeeded(void) {
  NSLock *lock = HillaFirestoreSettingsLock();
  [lock lock];
  if (gSettingsApplied) {
    [lock unlock];
    return;
  }
  if ([FIRApp defaultApp] == nil) {
    [lock unlock];
    return;
  }
  FIRFirestore *firestore = [FIRFirestore firestore];
  firestore.settings = HillaMakeFirestoreSettings();
  gSettingsApplied = YES;
  [lock unlock];
}
