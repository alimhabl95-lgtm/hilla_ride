import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:hilla_ride/core/models/service_area_models.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/utils/geo_polygon.dart';
import 'package:hilla_ride/core/widgets/app_map.dart';
import 'package:latlong2/latlong.dart';

/// Admin-only OpenStreetMap for trip / booking investigations (web-safe).
class AdminTripInvestigationMap extends StatefulWidget {
  const AdminTripInvestigationMap({
    super.key,
    this.pickup,
    this.destination,
    this.tripPolyline = const [],
    this.serviceAreaSubDistrictId = '',
    this.serviceAreaDistrictId = '',
    this.height = 320,
    this.straightTripLineWhenNoRoute = true,
  });

  final LatLng? pickup;
  final LatLng? destination;
  final List<LatLng> tripPolyline;
  final String serviceAreaSubDistrictId;
  final String serviceAreaDistrictId;
  final double height;
  final bool straightTripLineWhenNoRoute;

  @override
  State<AdminTripInvestigationMap> createState() =>
      _AdminTripInvestigationMapState();
}

class _AdminTripInvestigationMapState extends State<AdminTripInvestigationMap> {
  final _mapController = fm.MapController();
  var _fitted = false;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final polylines = <fm.Polyline>[];
    final points = <LatLng>[];

    void addPoint(LatLng? p) {
      if (p != null) points.add(p);
    }

    addPoint(widget.pickup);
    addPoint(widget.destination);

    final route = widget.tripPolyline;
    if (route.length >= 2) {
      polylines.add(
        fm.Polyline(
          points: route,
          color: const Color(0xFF2563EB),
          strokeWidth: 4,
        ),
      );
      points.addAll(route);
    } else if (widget.straightTripLineWhenNoRoute &&
        widget.pickup != null &&
        widget.destination != null) {
      polylines.add(
        fm.Polyline(
          points: [widget.pickup!, widget.destination!],
          color: const Color(0xFF94A3B8),
          strokeWidth: 3,
        ),
      );
    }

    final boundary = _serviceAreaBoundary();
    if (boundary.length >= 3) {
      polylines.add(
        fm.Polyline(
          points: [...boundary, boundary.first],
          color: const Color(0xFFDC2626).withValues(alpha: 0.85),
          strokeWidth: 2.5,
        ),
      );
      points.addAll(boundary);
    }

    final markers = <fm.Marker>[];
    if (widget.pickup != null) {
      markers.add(_pin(widget.pickup!, const Color(0xFF0F766E), isAr ? 'الانطلاق' : 'Pickup'));
    }
    if (widget.destination != null) {
      markers.add(_pin(widget.destination!, const Color(0xFF7C3AED), isAr ? 'الوجهة' : 'Destination'));
    }

    final center = _centerFor(points);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_fitted || points.length < 2) return;
      _fitted = true;
      _fit(points);
    });

    return SizedBox(
      height: widget.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AppMap(
          mapController: _mapController,
          center: center,
          zoom: 13,
          markers: markers,
          polylines: polylines,
        ),
      ),
    );
  }

  LatLng _centerFor(List<LatLng> points) {
    if (points.isEmpty) return const LatLng(32.48, 44.42);
    var lat = 0.0;
    var lng = 0.0;
    for (final p in points) {
      lat += p.latitude;
      lng += p.longitude;
    }
    return LatLng(lat / points.length, lng / points.length);
  }

  void _fit(List<LatLng> points) {
    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    final bounds = fm.LatLngBounds(
      LatLng(minLat, minLng),
      LatLng(maxLat, maxLng),
    );
    _mapController.fitCamera(
      fm.CameraFit.bounds(bounds: bounds, padding: const EdgeInsets.all(36)),
    );
  }

  fm.Marker _pin(LatLng point, Color color, String label) {
    return fm.Marker(
      point: point,
      width: 40,
      height: 40,
      child: Tooltip(
        message: label,
        child: Icon(Icons.location_on, color: color, size: 36),
      ),
    );
  }

  List<LatLng> _serviceAreaBoundary() {
    final catalog = ServiceAreaCatalog.instance;
    if (!catalog.hasSynced) return const [];
    final subId = widget.serviceAreaSubDistrictId.trim();
    final districtId = widget.serviceAreaDistrictId.trim();
    ServiceSubDistrict? sub;
    if (subId.isNotEmpty) {
      for (final candidate in catalog.subsForDistrict(districtId)) {
        if (candidate.id == subId) {
          sub = candidate;
          break;
        }
      }
    } else if (districtId.isNotEmpty) {
      final candidates = catalog.subsForDistrict(districtId);
      if (candidates.isNotEmpty) sub = candidates.first;
    }
    if (sub == null) return const [];
    return GeoPolygon.effectiveBoundary(
      center: sub.center,
      radiusKm: sub.searchRadiusKm,
      storedBoundary: sub.boundary,
    );
  }
}