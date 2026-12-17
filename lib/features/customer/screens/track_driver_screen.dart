import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/constants/map_presence_config.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/tuk_tuk_color.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/driving_distance_service.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/services/nearby_providers_service.dart';
import 'package:hilla_ride/core/widgets/google_map_view.dart';
import 'package:hilla_ride/core/widgets/hilla_map_commands.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';
import 'package:hilla_ride/core/widgets/map_camera_follow.dart';
import 'package:hilla_ride/core/widgets/map_marker_icons.dart';
import 'package:hilla_ride/core/widgets/marker_animator.dart';
import 'package:hilla_ride/core/utils/driver_phone_call.dart';
import 'package:hilla_ride/core/widgets/system_navigation_padding.dart';
import 'package:hilla_ride/core/utils/trip_distance_label.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hilla_ride/features/customer/customer_ride_actions.dart';
import 'package:hilla_ride/features/customer/widgets/assigned_tuk_tuk_details.dart';
import 'package:hilla_ride/features/shared/widgets/profile_avatar_circle.dart';
import 'package:hilla_ride/features/customer/screens/trip_completed_screen.dart';
import 'package:hilla_ride/features/shared/screens/ride_chat_screen.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:provider/provider.dart';

class TrackDriverScreen extends StatefulWidget {
  const TrackDriverScreen({
    super.key,
    required this.rideId,
    this.embedded = false,
  });

  final String rideId;
  final bool embedded;

  @override
  State<TrackDriverScreen> createState() => _TrackDriverScreenState();
}

class _TrackDriverScreenState extends State<TrackDriverScreen> {
  GoogleMapController? _mapController;
  final _mapCommands = HillaMapCommands();
  static const _fareService = FareService();
  final _routeService = DrivingDistanceService();
  final _markerAnimator = MarkerAnimator();
  final _cameraFollow = MapCameraFollowController();
  var _markersReady = false;
  var _didInitialCameraFit = false;
  List<LatLng> _lastCameraPoints = const [];
  BitmapDescriptor? _pickupMarkerIcon;
  BitmapDescriptor? _destinationMarkerIcon;
  String? _loadedMarkerKey;
  List<LatLng> _routePoints = const [];
  int? _etaMinutes;
  double? _distanceKm;
  var _routeApproximate = false;

  void _applyRoute({
    required DrivingRouteInfo info,
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
  }) {
    final shown = TripDistanceLabel.between(
      fromLat: fromLat,
      fromLng: fromLng,
      toLat: toLat,
      toLng: toLng,
      arabic: true,
      roadKm: info.hasRoadMetrics ? info.distanceKm : null,
      roadMinutes: info.hasRoadMetrics ? info.durationMinutes : null,
    );
    _etaMinutes = shown?.durationMinutes;
    _distanceKm = shown?.distanceKm;
    _routeApproximate = shown?.approximate ?? false;
    _routePoints = info.isRoadRoute
        ? info.polylinePoints
            .map((p) => LatLng(p.latitude, p.longitude))
            .toList(growable: false)
        : (shown == null
            ? const <LatLng>[]
            : [LatLng(fromLat, fromLng), LatLng(toLat, toLng)]);
  }
  DateTime? _lastRouteRefreshAt;
  LatLng? _lastRouteOrigin;
  String? _lastRouteKey;

  @override
  void initState() {
    super.initState();
    _markerAnimator.onTick = () {
      if (mounted) setState(() {});
    };
    MapMarkerIcons.ensureLoaded().then((_) {
      if (mounted) setState(() => _markersReady = true);
    });
  }

  @override
  void dispose() {
    _markerAnimator.dispose();
    super.dispose();
  }

  Future<void> _loadTripMarkers({
    required String pickupLabel,
    required String destinationLabel,
  }) async {
    if (!_markersReady) return;
    final key = '$pickupLabel|$destinationLabel';
    if (_loadedMarkerKey == key &&
        _pickupMarkerIcon != null &&
        _destinationMarkerIcon != null) {
      return;
    }

    final l10n = AppLocalizations.of(context)!;
    final icons = await Future.wait([
      MapMarkerIcons.tripMarker(isPickup: true, label: l10n.pickup),
      MapMarkerIcons.tripMarker(
        isPickup: false,
        label: destinationLabel,
      ),
    ]);
    if (!mounted) return;
    setState(() {
      _pickupMarkerIcon = icons[0];
      _destinationMarkerIcon = icons[1];
      _loadedMarkerKey = key;
    });
  }

  Future<void> _recenterCamera(Iterable<LatLng> points) async {
    final controller = _mapController;
    if (controller == null) {
      await _mapCommands.fit();
      return;
    }
    final list = points.toList();
    if (list.isEmpty) return;
    _lastCameraPoints = list;
    await _cameraFollow.fitPoints(controller, list);
  }

  Future<void> _refreshStaticTripRoute({required Ride ride}) async {
    if (_lastRouteKey == 'static_trip') return;
    _lastRouteKey = 'static_trip';
    final pickup = LatLng(ride.pickupLat, ride.pickupLng);
    final destination = LatLng(ride.destinationLat, ride.destinationLng);
    try {
      final origin = ll.LatLng(pickup.latitude, pickup.longitude);
      final dest = ll.LatLng(destination.latitude, destination.longitude);
      final info = await _routeService.getDrivingRouteDetails(origin, dest);
      if (!mounted) return;
      setState(() {
        _applyRoute(
          info: info,
          fromLat: pickup.latitude,
          fromLng: pickup.longitude,
          toLat: destination.latitude,
          toLng: destination.longitude,
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _applyRoute(
          info: const DrivingRouteInfo(
            distanceKm: 0,
            durationMinutes: 0,
            isEstimated: true,
          ),
          fromLat: pickup.latitude,
          fromLng: pickup.longitude,
          toLat: destination.latitude,
          toLng: destination.longitude,
        );
      });
    }
  }

  Future<void> _refreshRoute({
    required Ride ride,
    required LatLng driverPos,
  }) async {
    final toPickup = ride.status == RideStatus.accepted ||
        ride.status == RideStatus.matched;
    final destination = toPickup
        ? LatLng(ride.pickupLat, ride.pickupLng)
        : LatLng(ride.destinationLat, ride.destinationLng);
    final routeKey =
        '${toPickup ? 'pickup' : 'dest'}|${destination.latitude}|${destination.longitude}';

    final now = DateTime.now();
    final movedEnough = _lastRouteOrigin == null ||
        GeolocatorLite.distanceMeters(_lastRouteOrigin!, driverPos) >=
            MapPresenceConfig.routeRefreshMinMoveMeters;
    final timedOut = _lastRouteRefreshAt == null ||
        now.difference(_lastRouteRefreshAt!) >=
            MapPresenceConfig.routeRefreshInterval;
    final statusChanged = _lastRouteKey != null &&
        !_lastRouteKey!.startsWith(toPickup ? 'pickup' : 'dest');
    if (_lastRouteKey == routeKey && !movedEnough && !timedOut && !statusChanged) {
      return;
    }

    _lastRouteKey = routeKey;
    _lastRouteRefreshAt = now;
    _lastRouteOrigin = driverPos;

    try {
      final origin = ll.LatLng(driverPos.latitude, driverPos.longitude);
      final dest = ll.LatLng(destination.latitude, destination.longitude);
      final info = await _routeService.getDrivingRouteDetails(origin, dest);
      if (!mounted) return;
      setState(() {
        _applyRoute(
          info: info,
          fromLat: driverPos.latitude,
          fromLng: driverPos.longitude,
          toLat: destination.latitude,
          toLng: destination.longitude,
        );
      });
      if (!_didInitialCameraFit || statusChanged) {
        final fitPoints = <LatLng>[
          driverPos,
          destination,
          ..._routePoints,
        ];
        _lastCameraPoints = fitPoints;
        if (_mapController != null &&
            (_cameraFollow.followEnabled || statusChanged)) {
          _didInitialCameraFit = true;
          unawaited(_recenterCamera(fitPoints));
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _applyRoute(
          info: const DrivingRouteInfo(
            distanceKm: 0,
            durationMinutes: 0,
            isEstimated: true,
          ),
          fromLat: driverPos.latitude,
          fromLng: driverPos.longitude,
          toLat: destination.latitude,
          toLng: destination.longitude,
        );
      });
    }
  }

  Set<Marker> _buildMarkers({
    required LatLng pickup,
    required LatLng destination,
  }) {
    if (!_markersReady ||
        _pickupMarkerIcon == null ||
        _destinationMarkerIcon == null) {
      return const {};
    }

    final markers = <Marker>{
      Marker(
        markerId: const MarkerId('pickup'),
        position: pickup,
        icon: _pickupMarkerIcon!,
        anchor: const Offset(0.5, 1),
        zIndexInt: 2,
      ),
      Marker(
        markerId: const MarkerId('destination'),
        position: destination,
        icon: _destinationMarkerIcon!,
        anchor: const Offset(0.5, 1),
        zIndexInt: 2,
      ),
    };

    final driverIcon = MapMarkerIcons.driver;
    final animated = _markerAnimator.markers['driver'];
    if (driverIcon != null && animated != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('driver'),
          position: animated.position,
          icon: driverIcon,
          rotation: animated.heading,
          flat: true,
          anchor: const Offset(0.5, 0.5),
          zIndexInt: 3,
        ),
      );
    }

    return markers;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final rideService = context.read<AppState>().rideService;
    final driverService = context.read<AppState>().driverService;
    final authService = context.read<AppState>().authService;
    final currentUser = authService.currentUser;
    final isArabic = l10n.localeName.startsWith('ar');

    return Scaffold(
      appBar: AppBar(title: Text(l10n.trackDriverTitle)),
      body: StreamBuilder<Ride?>(
        stream: rideService.watchRide(widget.rideId),
        builder: (context, rideSnapshot) {
          final ride = rideSnapshot.data;
          if (ride == null) {
            return const Center(child: CircularProgressIndicator());
          }

          if (ride.status == RideStatus.cancelled && !widget.embedded) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!context.mounted) return;
              Navigator.of(context).popUntil((route) => route.isFirst);
            });
            return const SizedBox.shrink();
          }

          if (ride.status == RideStatus.completed && !widget.embedded) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!context.mounted) return;
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(
                  builder: (_) => TripCompletedScreen(rideId: widget.rideId),
                ),
              );
            });
          }

          final driverId = ride.driverId?.trim();
          if (driverId == null || driverId.isEmpty) {
            return Center(child: Text(l10n.searchingDriver));
          }

          return StreamBuilder<DriverProfile?>(
            stream: driverService.watchDriverLocation(driverId),
            builder: (context, driverSnapshot) {
              final driver = driverSnapshot.data;
              final pickup = LatLng(ride.pickupLat, ride.pickupLng);
              final destination =
                  LatLng(ride.destinationLat, ride.destinationLng);
              LatLng? driverPos;
              if (driver?.latitude != null && driver?.longitude != null) {
                driverPos = LatLng(driver!.latitude!, driver.longitude!);
                _markerAnimator.syncTargets({
                  'driver': (
                    position: driverPos,
                    heading: driver.heading,
                  ),
                });
                unawaited(_refreshRoute(ride: ride, driverPos: driverPos));
              } else {
                _markerAnimator.syncTargets({});
                unawaited(_refreshStaticTripRoute(ride: ride));
              }

              unawaited(_loadTripMarkers(
                pickupLabel: ride.pickupLabel,
                destinationLabel: ride.destinationLabel,
              ));

              final animatedPos =
                  _markerAnimator.markers['driver']?.position ?? driverPos;
              final toPickup = ride.status == RideStatus.accepted ||
                  ride.status == RideStatus.matched;
              final focusDest = toPickup ? pickup : destination;
              final cameraPoints = <LatLng>[
                if (animatedPos != null) animatedPos,
                focusDest,
                ..._routePoints,
              ];
              if (cameraPoints.isEmpty) {
                cameraPoints
                  ..add(pickup)
                  ..add(destination);
              }
              _lastCameraPoints = cameraPoints;

              final markers = _buildMarkers(
                pickup: pickup,
                destination: destination,
              );
              final polylines = _routePoints.length >= 2
                  ? {
                      Polyline(
                        polylineId: const PolylineId('route'),
                        points: _routePoints,
                        color: _routeApproximate
                            ? const Color(0xFF94A3B8)
                            : AppBrandAssets.brandTealDark,
                        width: _routeApproximate ? 3 : 5,
                        patterns: _routeApproximate
                            ? [
                                PatternItem.dash(18),
                                PatternItem.gap(12),
                              ]
                            : const [],
                      ),
                    }
                  : <Polyline>{};

              final colorLabel = TukTukColors.label(
                stored: driver?.vehicleColor ?? '',
                note: driver?.vehicleColorNote ?? '',
                isAr: isArabic,
              );
              final plate = driver?.vehiclePlate.trim() ?? '';
              final fareLabel = ride.isLoyaltyFreeRide
                  ? (isArabic ? 'مجاني' : 'Free')
                  : _fareService.formatIqd(
                      ride.fareAmountIqd,
                      locale: l10n.localeName,
                    );
              final canCancel = customerCanCancelRide(
                ride.status,
                rideId: ride.id,
                reported: ride.customerReportedTripCompleted,
              );

              return LayoutBuilder(
                builder: (context, constraints) {
                  final collapsedTop = constraints.maxHeight * 0.76;
                  return Stack(
                    children: [
                      GoogleMapView(
                        initialPosition: animatedPos ?? pickup,
                        zoom: 14,
                        markers: markers,
                        polylines: polylines,
                        commands: _mapCommands,
                        onCameraMove: (_) =>
                            _cameraFollow.onUserCameraInteraction(),
                        onMapCreated: (c) {
                          _mapController = c;
                          if (!_didInitialCameraFit) {
                            _didInitialCameraFit = true;
                            unawaited(_recenterCamera(cameraPoints));
                          }
                        },
                      ),
                      PositionedDirectional(
                        end: 12,
                        top: collapsedTop - 56,
                        child: Material(
                          color: Colors.white,
                          elevation: 3,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => unawaited(
                              _recenterCamera(_lastCameraPoints),
                            ),
                            child: const SizedBox(
                              width: 40,
                              height: 40,
                              child: Icon(
                                Icons.my_location,
                                size: 20,
                                color: AppBrandAssets.brandTealDark,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (driverPos == null)
                        Positioned(
                          top: AppSpacing.sm,
                          left: AppSpacing.sm,
                          right: AppSpacing.sm,
                          child: AppBanner(
                            message: l10n.noLocationYet,
                            icon: Icons.location_searching,
                            tone: AppBannerTone.info,
                          ),
                        ),
                      DraggableScrollableSheet(
                        initialChildSize: 0.24,
                        minChildSize: 0.22,
                        maxChildSize: 0.56,
                        snap: true,
                        snapSizes: const [0.24, 0.56],
                        builder: (context, scrollController) {
                          final dialUri = customerMayCallAssignedDriver(ride.status)
                              ? driverDialUri(driver?.phone ?? '')
                              : null;
                          final showIdentity =
                              customerMayCallAssignedDriver(ride.status);
                          return _CompactTrackingSheet(
                            scrollController: scrollController,
                            driver: showIdentity ? driver : null,
                            colorLabel: showIdentity ? colorLabel : '',
                            plate: showIdentity ? plate : '',
                            rating: showIdentity ? (driver?.rating ?? 5) : 0,
                            etaMinutes: _etaMinutes,
                            distanceKm: _distanceKm,
                            approximate: _routeApproximate,
                            fareLabel: fareLabel,
                            isArabic: isArabic,
                            canCancel: canCancel,
                            onCall: dialUri == null
                                ? null
                                : () {
                                    HapticFeedback.lightImpact();
                                    unawaited(
                                      launchUrl(
                                        dialUri,
                                        mode: LaunchMode.externalApplication,
                                      ),
                                    );
                                  },
                            onChat: currentUser == null
                                ? null
                                : () {
                                    HapticFeedback.lightImpact();
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => RideChatScreen(
                                          rideId: widget.rideId,
                                          currentUserId: currentUser.uid,
                                          currentUserRole: UserRole.customer,
                                          currentUserName: authService
                                                      .currentUser
                                                      ?.displayName
                                                      ?.trim()
                                                      .isNotEmpty ==
                                                  true
                                              ? authService.currentUser!
                                                  .displayName!
                                                  .trim()
                                              : l10n.roleCustomer,
                                        ),
                                      ),
                                    );
                                  },
                            onCancel: () => cancelCustomerRideAndExit(
                              context,
                              widget.rideId,
                              ride: ride,
                            ),
                            details: AssignedTukTukDetails(
                              driver: showIdentity ? driver : null,
                              showName: false,
                              showPlate: false,
                            ),
                          );
                        },
                      ),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

}

class _CompactTrackingSheet extends StatelessWidget {
  const _CompactTrackingSheet({
    required this.scrollController,
    required this.driver,
    required this.colorLabel,
    required this.plate,
    required this.rating,
    required this.etaMinutes,
    required this.distanceKm,
    required this.approximate,
    required this.fareLabel,
    required this.isArabic,
    required this.canCancel,
    required this.onCall,
    required this.onChat,
    required this.onCancel,
    required this.details,
  });

  final ScrollController scrollController;
  final DriverProfile? driver;
  final String colorLabel;
  final String plate;
  final double rating;
  final int? etaMinutes;
  final double? distanceKm;
  final bool approximate;
  final String fareLabel;
  final bool isArabic;
  final bool canCancel;
  final VoidCallback? onCall;
  final VoidCallback? onChat;
  final VoidCallback onCancel;
  final Widget details;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final name = driver?.name.trim() ?? '';
    final swatch = TukTukColors.swatch(driver?.vehicleColor ?? '');
    final eta = etaMinutes == null
        ? null
        : isArabic
            ? '$etaMinutes د'
            : '$etaMinutes ${l10n.minutes}';
    final distance = distanceKm == null
        ? null
        : TripDistanceLabel.formatKm(distanceKm!, arabic: isArabic);
    final meta = [
      if (eta != null) eta,
      if (distance != null) approximate ? '$distance ~' : distance,
      fareLabel,
    ].join('  •  ');

    return Material(
      color: Colors.white,
      elevation: 8,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: ListView(
        controller: scrollController,
        padding: EdgeInsets.fromLTRB(
          12,
          6,
          12,
          10 + SystemNavigationPadding.inset(context),
        ),
        children: [
          const Center(child: AppSheetHandle()),
          if (canCancel) ...[
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onCancel,
                icon: const Icon(Icons.close, size: 18),
                label: Text(l10n.cancel),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppBrandAssets.brandDanger,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
          if (driver != null)
          Row(
            children: [
              ProfileAvatarCircle.driver(
                driverId: driver!.uid,
                name: driver!.name,
                profilePhotoUrl: driver!.profilePhotoUrl,
                radius: 16,
              ),
              const SizedBox(width: 8),
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: swatch, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: AppBrandAssets.brandNavy,
                  ),
                ),
              ),
              const Icon(Icons.star, size: 14, color: AppBrandAssets.brandGold),
              const SizedBox(width: 2),
              Text(
                rating.toStringAsFixed(1),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              if (colorLabel.isNotEmpty) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    colorLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppBrandAssets.brandMuted,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
              if (plate.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  plate,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: AppBrandAssets.brandNavy,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              if (onCall != null) ...[
                Semantics(
                  button: true,
                  label: l10n.callDriver,
                  child: SizedBox(
                    width: 40,
                    height: 36,
                    child: OutlinedButton(
                      onPressed: onCall,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Icon(Icons.phone, size: 16),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onChat,
                  icon: const Icon(Icons.chat_bubble_outline, size: 16),
                  label: Text(l10n.openChat),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ),
              if (canCancel) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onCancel,
                    icon: const Icon(Icons.close, size: 16),
                    label: Text(l10n.cancel),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppBrandAssets.brandDanger,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          details,
        ],
      ),
    );
  }
}

/// Tiny haversine helper to avoid importing geolocator into UI for one calc.
class GeolocatorLite {
  static double distanceMeters(LatLng a, LatLng b) {
    return NearbyProvidersService.straightLineKm(
          ll.LatLng(a.latitude, a.longitude),
          ll.LatLng(b.latitude, b.longitude),
        ) *
        1000;
  }
}
