#import "SafePluginRegistrant.h"

#if __has_include(<cloud_firestore/FLTFirebaseFirestorePlugin.h>)
#import <cloud_firestore/FLTFirebaseFirestorePlugin.h>
#else
@import cloud_firestore;
#endif

#if __has_include(<cloud_functions/FirebaseFunctionsPlugin.h>)
#import <cloud_functions/FirebaseFunctionsPlugin.h>
#else
@import cloud_functions;
#endif

#if __has_include(<firebase_auth/FLTFirebaseAuthPlugin.h>)
#import <firebase_auth/FLTFirebaseAuthPlugin.h>
#else
@import firebase_auth;
#endif

#if __has_include(<firebase_core/FLTFirebaseCorePlugin.h>)
#import <firebase_core/FLTFirebaseCorePlugin.h>
#else
@import firebase_core;
#endif

#if __has_include(<firebase_messaging/FLTFirebaseMessagingPlugin.h>)
#import <firebase_messaging/FLTFirebaseMessagingPlugin.h>
#else
@import firebase_messaging;
#endif

#if __has_include(<firebase_storage/FLTFirebaseStoragePlugin.h>)
#import <firebase_storage/FLTFirebaseStoragePlugin.h>
#else
@import firebase_storage;
#endif

#if __has_include(<flutter_local_notifications/FlutterLocalNotificationsPlugin.h>)
#import <flutter_local_notifications/FlutterLocalNotificationsPlugin.h>
#else
@import flutter_local_notifications;
#endif

#if __has_include(<geolocator_apple/GeolocatorPlugin.h>)
#import <geolocator_apple/GeolocatorPlugin.h>
#else
@import geolocator_apple;
#endif

#if __has_include(<google_maps_flutter_ios/FGMGoogleMapsPlugin.h>)
#import <google_maps_flutter_ios/FGMGoogleMapsPlugin.h>
#else
@import google_maps_flutter_ios;
#endif

#if __has_include(<google_places_sdk_plus_ios/SwiftFlutterGooglePlacesSdkIosPlugin.h>)
#import <google_places_sdk_plus_ios/SwiftFlutterGooglePlacesSdkIosPlugin.h>
#else
@import google_places_sdk_plus_ios;
#endif

#if __has_include(<image_picker_ios/FLTImagePickerPlugin.h>)
#import <image_picker_ios/FLTImagePickerPlugin.h>
#else
@import image_picker_ios;
#endif

#if __has_include(<package_info_plus/FPPPackageInfoPlusPlugin.h>)
#import <package_info_plus/FPPPackageInfoPlusPlugin.h>
#else
@import package_info_plus;
#endif

#if __has_include(<permission_handler_apple/PermissionHandlerPlugin.h>)
#import <permission_handler_apple/PermissionHandlerPlugin.h>
#else
@import permission_handler_apple;
#endif

#if __has_include(<record_ios/RecordIosPlugin.h>)
#import <record_ios/RecordIosPlugin.h>
#else
@import record_ios;
#endif

#if __has_include(<shared_preferences_foundation/SharedPreferencesPlugin.h>)
#import <shared_preferences_foundation/SharedPreferencesPlugin.h>
#else
@import shared_preferences_foundation;
#endif

#if __has_include(<url_launcher_ios/URLLauncherPlugin.h>)
#import <url_launcher_ios/URLLauncherPlugin.h>
#else
@import url_launcher_ios;
#endif

#if __has_include(<sqflite_darwin/SqflitePlugin.h>)
#import <sqflite_darwin/SqflitePlugin.h>
#else
@import sqflite_darwin;
#endif

#if __has_include(<integration_test/IntegrationTestPlugin.h>)
#import <integration_test/IntegrationTestPlugin.h>
#define HILLA_HAS_INTEGRATION_TEST 1
#endif

#import <objc/runtime.h>

// Pin picker only: pinch and double-tap zoom stay on the map center, so the
// selected coordinate under the center pin cannot move while zooming. Other
// maps keep the default Google Maps gestures.
static BOOL gCenterZoom = NO;
static NSHashTable<UIView *> *gMapViews;
static NSMapTable<UIView *, NSDictionary *> *gSavedSettings;
static void (*gOriginalDidMoveToWindow)(id, SEL);

static void HillaApplyCenterZoom(UIView *mapView) {
  @try {
    id settings = [mapView valueForKey:@"settings"];
    if ([gSavedSettings objectForKey:mapView] == nil) {
      [gSavedSettings setObject:@{
        @"allowScrollGesturesDuringRotateOrZoom" :
            [settings valueForKey:@"allowScrollGesturesDuringRotateOrZoom"],
        @"rotateGestures" : [settings valueForKey:@"rotateGestures"],
        @"tiltGestures" : [settings valueForKey:@"tiltGestures"],
        @"paddingAdjustmentBehavior" : [mapView valueForKey:@"paddingAdjustmentBehavior"],
      } forKey:mapView];
    }
    [settings setValue:@NO forKey:@"allowScrollGesturesDuringRotateOrZoom"];
    [settings setValue:@NO forKey:@"rotateGestures"];
    [settings setValue:@NO forKey:@"tiltGestures"];
    [mapView setValue:@2 forKey:@"paddingAdjustmentBehavior"];
  } @catch (NSException *error) {
    NSLog(@"HillaMapPin: could not apply center zoom: %@", error);
  }
}

static void HillaRestoreMaps(void) {
  for (UIView *mapView in gSavedSettings.keyEnumerator.allObjects) {
    NSDictionary *saved = [gSavedSettings objectForKey:mapView];
    @try {
      id settings = [mapView valueForKey:@"settings"];
      for (NSString *key in @[ @"allowScrollGesturesDuringRotateOrZoom", @"rotateGestures", @"tiltGestures" ]) {
        [settings setValue:saved[key] forKey:key];
      }
      [mapView setValue:saved[@"paddingAdjustmentBehavior"] forKey:@"paddingAdjustmentBehavior"];
    } @catch (NSException *error) {
      NSLog(@"HillaMapPin: could not restore map settings: %@", error);
    }
  }
  [gSavedSettings removeAllObjects];
}

static void HillaMapDidMoveToWindow(UIView *self, SEL _cmd) {
  if (gOriginalDidMoveToWindow) gOriginalDidMoveToWindow(self, _cmd);
  if (self.window == nil) return;
  [gMapViews addObject:self];
  if (gCenterZoom) HillaApplyCenterZoom(self);
}

static void HillaInstallMapHook(void) {
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    gMapViews = [NSHashTable weakObjectsHashTable];
    gSavedSettings = [NSMapTable weakToStrongObjectsMapTable];
    Class mapClass = NSClassFromString(@"GMSMapView");
    if (mapClass == Nil) {
      NSLog(@"HillaMapPin: GMSMapView not found");
      return;
    }
    SEL selector = @selector(didMoveToWindow);
    Method inherited = class_getInstanceMethod(mapClass, selector);
    IMP inheritedImp = method_getImplementation(inherited);
    const char *types = method_getTypeEncoding(inherited);
    if (class_addMethod(mapClass, selector, (IMP)HillaMapDidMoveToWindow, types)) {
      gOriginalDidMoveToWindow = (void (*)(id, SEL))inheritedImp;
    } else {
      Method own = class_getInstanceMethod(mapClass, selector);
      gOriginalDidMoveToWindow =
          (void (*)(id, SEL))method_setImplementation(own, (IMP)HillaMapDidMoveToWindow);
    }
  });
}

static NSDictionary *HillaMapStatus(void) {
  NSMutableArray *maps = [NSMutableArray array];
  for (UIView *mapView in gMapViews.allObjects) {
    if (mapView.window == nil) continue;
    @try {
      id settings = [mapView valueForKey:@"settings"];
      [maps addObject:@{
        @"allowScrollDuringZoom" : [settings valueForKey:@"allowScrollGesturesDuringRotateOrZoom"] ?: @YES,
        @"paddingBehavior" : [mapView valueForKey:@"paddingAdjustmentBehavior"] ?: @(-1),
      }];
    } @catch (NSException *error) {
      [maps addObject:@{@"error" : error.reason ?: @"unknown"}];
    }
  }
  return @{@"centerZoom" : @(gCenterZoom), @"maps" : maps};
}

static void HillaRegisterMapPinChannel(NSObject<FlutterPluginRegistry> *registry) {
  NSObject<FlutterPluginRegistrar> *registrar = [registry registrarForPlugin:@"HillaMapPinMode"];
  if (registrar == nil) return;
  FlutterMethodChannel *channel =
      [FlutterMethodChannel methodChannelWithName:@"hilla/map_pin_mode"
                                  binaryMessenger:[registrar messenger]];
  [channel setMethodCallHandler:^(FlutterMethodCall *call, FlutterResult result) {
    if ([call.method isEqualToString:@"setCenterZoom"]) {
      gCenterZoom = [call.arguments boolValue];
      if (gCenterZoom) {
        for (UIView *mapView in gMapViews.allObjects) {
          if (mapView.window != nil) HillaApplyCenterZoom(mapView);
        }
      } else {
        HillaRestoreMaps();
      }
      result(HillaMapStatus());
    } else if ([call.method isEqualToString:@"status"]) {
      result(HillaMapStatus());
    } else {
      result(FlutterMethodNotImplemented);
    }
  }];
}

static void RegisterPlugin(id registry, NSString* pluginKey, void (^registerBlock)(NSObject<FlutterPluginRegistrar>*)) {
  NSObject<FlutterPluginRegistrar>* registrar = [registry registrarForPlugin:pluginKey];
  if (registrar == nil) {
    NSLog(@"SafePluginRegistrant: skipping %@ (registrar is nil)", pluginKey);
    return;
  }
  registerBlock(registrar);
}

@implementation SafePluginRegistrant

+ (void)registerWithRegistry:(NSObject<FlutterPluginRegistry>*)registry {
  RegisterPlugin(registry, @"FLTFirebaseFirestorePlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [FLTFirebaseFirestorePlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"FirebaseFunctionsPlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [FirebaseFunctionsPlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"FLTFirebaseAuthPlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [FLTFirebaseAuthPlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"FLTFirebaseCorePlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [FLTFirebaseCorePlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"FLTFirebaseMessagingPlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [FLTFirebaseMessagingPlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"FLTFirebaseStoragePlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [FLTFirebaseStoragePlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"FlutterLocalNotificationsPlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [FlutterLocalNotificationsPlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"GeolocatorPlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [GeolocatorPlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"FGMGoogleMapsPlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [FGMGoogleMapsPlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"SwiftFlutterGooglePlacesSdkIosPlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [SwiftFlutterGooglePlacesSdkIosPlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"FLTImagePickerPlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [FLTImagePickerPlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"FPPPackageInfoPlusPlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [FPPPackageInfoPlusPlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"PermissionHandlerPlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [PermissionHandlerPlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"RecordIosPlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [RecordIosPlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"SharedPreferencesPlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [SharedPreferencesPlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"URLLauncherPlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [URLLauncherPlugin registerWithRegistrar:registrar];
  });
  RegisterPlugin(registry, @"SqflitePlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [SqflitePlugin registerWithRegistrar:registrar];
  });
#ifdef HILLA_HAS_INTEGRATION_TEST
  RegisterPlugin(registry, @"IntegrationTestPlugin", ^(NSObject<FlutterPluginRegistrar>* registrar) {
    [IntegrationTestPlugin registerWithRegistrar:registrar];
  });
#endif
  HillaInstallMapHook();
  HillaRegisterMapPinChannel(registry);
}

@end
