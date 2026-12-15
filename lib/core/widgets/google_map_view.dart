import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hilla_ride/core/config/maps_config.dart';
import 'package:hilla_ride/core/widgets/hilla_map_commands.dart';

class GoogleMapView extends StatefulWidget {
  const GoogleMapView({
    super.key,
    required this.initialPosition,
    this.markers = const {},
    this.polylines = const {},
    this.onMapCreated,
    this.onCameraIdle,
    this.onCameraMove,
    this.onCameraMoveStarted,
    this.commands,
    this.zoom = 14,
    this.padding = EdgeInsets.zero,
  });

  final LatLng initialPosition;
  final Set<Marker> markers;
  final Set<Polyline> polylines;
  final void Function(GoogleMapController controller)? onMapCreated;
  final VoidCallback? onCameraIdle;
  final void Function(CameraPosition position)? onCameraMove;
  final VoidCallback? onCameraMoveStarted;
  final HillaMapCommands? commands;
  final double zoom;
  final EdgeInsets padding;

  @override
  State<GoogleMapView> createState() => _GoogleMapViewState();
}

class _GoogleMapViewState extends State<GoogleMapView> {
  var _myLocationEnabled = false;

  @override
  void initState() {
    super.initState();
    unawaited(_enableMyLocationWhenPermitted());
  }

  @override
  void dispose() {
    widget.commands?.unbind();
    super.dispose();
  }

  Future<void> _enableMyLocationWhenPermitted() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      final granted = permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse;
      if (!mounted || !granted || _myLocationEnabled) return;
      setState(() => _myLocationEnabled = true);
    } catch (error) {
      debugPrint('Map location layer skipped: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!MapsConfig.isConfigured) {
      return Container(
        color: Colors.grey.shade200,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: const Text(
          'Add your Google Maps API key in lib/core/config/maps_config.dart '
          'and android/app/src/main/AndroidManifest.xml',
          textAlign: TextAlign.center,
        ),
      );
    }

    return GoogleMap(
      mapType: MapType.normal,
      buildingsEnabled: false,
      indoorViewEnabled: false,
      trafficEnabled: false,
      mapToolbarEnabled: false,
      initialCameraPosition: CameraPosition(
        target: widget.initialPosition,
        zoom: widget.zoom,
      ),
      myLocationEnabled: _myLocationEnabled,
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      compassEnabled: false,
      liteModeEnabled: false,
      padding: widget.padding,
      markers: widget.markers,
      polylines: widget.polylines,
      onMapCreated: (controller) {
        widget.commands?.bind(
          fit: () => controller.animateCamera(
            CameraUpdate.newLatLngZoom(widget.initialPosition, widget.zoom),
          ),
          moveTo: (target, zoom) => controller.animateCamera(
            CameraUpdate.newLatLngZoom(target, zoom),
          ),
        );
        widget.onMapCreated?.call(controller);
      },
      onCameraIdle: widget.onCameraIdle,
      onCameraMove: widget.onCameraMove,
      onCameraMoveStarted: widget.onCameraMoveStarted,
    );
  }
}
