#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Applies the app Firestore cache settings once, before the first Firestore use.
FOUNDATION_EXPORT void HillaApplyFirestoreSettingsIfNeeded(void);

/// YES after the process-wide settings assignment has succeeded.
FOUNDATION_EXPORT BOOL HillaFirestoreSettingsAlreadyApplied(void);

NS_ASSUME_NONNULL_END
