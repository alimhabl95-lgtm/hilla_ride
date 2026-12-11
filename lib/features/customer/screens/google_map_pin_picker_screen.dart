import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hilla_ride/core/constants/babil_regions.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/region_search_context.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/local_places_service.dart';
import 'package:hilla_ride/core/services/places_catalog_sync.dart';
import 'package:hilla_ride/core/utils/pin_camera_ios.dart';
import 'package:hilla_ride/core/utils/pin_camera_lock.dart';
import 'package:hilla_ride/core/utils/pin_place_label.dart';
import 'package:hilla_ride/core/services/place_search_policy.dart';
import 'package:hilla_ride/core/utils/plus_code.dart';
import 'package:hilla_ride/core/widgets/google_map_view.dart';
import 'package:hilla_ride/core/widgets/map_marker_icons.dart';
import 'package:hilla_ride/core/widgets/selection_map_pin.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:provider/provider.dart';

class GoogleMapPinPickerScreen extends StatefulWidget {
  const GoogleMapPinPickerScreen({
    super.key,
    required this.title,
    required this.region,
    this.initialPoint,
    this.isPickup = true,
    this.confirmLabel,
    this.centerOnGps = false,
    this.keptMarker,
  });

  final String title;
  final RegionSearchContext region;
  final ll.LatLng? initialPoint;
  final bool isPickup;
  final String? confirmLabel;
  final bool centerOnGps;
  final ll.LatLng? keptMarker;

  @override
  State<GoogleMapPinPickerScreen> createState() =>
      _GoogleMapPinPickerScreenState();
}

class _GoogleMapPinPickerScreenState extends State<GoogleMapPinPickerScreen> {
  static const _bottomPanelHeight = 176.0;

  GoogleMapController? _mapController;
  LatLng? _cameraTarget;
  var _cameraZoom = 16.0;
  var _gestureStartZoom = 16.0;
  var _gestureMoved = false;
  var _restoringCamera = false;
  late ll.LatLng _selectedPoint;
  String _label = '';
  var _isLoadingLabel = false;
  Timer? _labelDebounce;
  Timer? _searchDebounce;
  final _searchController = TextEditingController();
  final _localPlaces = LocalPlacesService();
  List<PlaceResult> _searchResults = const [];
  var _holdLabel = false;
  var _confirming = false;
  String _lockedLabel = '';
  ll.LatLng? _lockedPoint;
  var _labelRequest = 0;
  BitmapDescriptor? _keptPin;
  final _iosPinOffset = ValueNotifier<Offset>(Offset.zero);
  var _iosIgnoringCamera = false;
  var _iosGestureOpen = false;
  var _iosMapSettled = false;
  var _iosConsumeProgrammaticStart = false;
  ll.LatLng? _iosAnchorPoint;
  var _iosAnchorZoom = 16.0;
  var _iosAnchorOffset = Offset.zero;
  LatLng? _iosProgrammaticTarget;
  var _iosProgrammaticZoom = 16.0;
  ll.LatLng? _iosLabeledPoint;

  bool get _iosMap => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  StreamSubscription<List<SavedPlace>>? _savedSub;
  List<SavedPlace> _savedPlaces = const [];

  @override
  void initState() {
    super.initState();
    _selectedPoint =
        widget.initialPoint ?? widget.region.searchCenter;
    _cameraTarget = LatLng(_selectedPoint.latitude, _selectedPoint.longitude);
    _iosLabeledPoint = _selectedPoint;
    if (widget.keptMarker != null) {
      unawaited(MapMarkerIcons.selectionPin(isPickup: true).then((icon) {
        if (mounted) setState(() => _keptPin = icon);
      }));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(PlacesCatalogSync.refresh(force: true));
      _loadLabel();
      _listenSavedPlaces();
    });
  }

  @override
  void dispose() {
    _labelDebounce?.cancel();
    _searchDebounce?.cancel();
    _savedSub?.cancel();
    _searchController.dispose();
    _iosPinOffset.dispose();
    super.dispose();
  }

  void _listenSavedPlaces() {
    final uid = context.read<AppState>().authService.currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    _savedSub = context
        .read<AppState>()
        .savedPlacesService
        .watchSavedPlaces(uid)
        .listen((places) {
      if (mounted) setState(() => _savedPlaces = places);
    });
  }

  Future<void> _selectSaved(SavedPlace place) async {
    await _selectPlace(place.toPlaceResult());
  }

  Future<String?> _askPlaceName({String initial = ''}) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('الأماكن المحفوظة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'اسم المكان',
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final name in const ['المنزل', 'العمل'])
                  ActionChip(
                    label: Text(name),
                    onPressed: () => Navigator.of(dialogContext).pop(name),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    controller.dispose();
    final trimmed = result?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  Future<void> _saveCurrentPlace() async {
    final uid = context.read<AppState>().authService.currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    final l10n = AppLocalizations.of(context)!;
    final suggested = PlusCode.looksLike(_label) ? '' : _label.trim();
    final name = await _askPlaceName(initial: suggested);
    if (name == null || !mounted) return;
    final type = name == 'المنزل'
        ? SavedPlaceType.home
        : name == 'العمل'
            ? SavedPlaceType.work
            : SavedPlaceType.other;
    try {
      await context.read<AppState>().savedPlacesService.addSavedPlace(
            uid: uid,
            label: name,
            latitude: _selectedPoint.latitude,
            longitude: _selectedPoint.longitude,
            placeType: type,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.placeSaved)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.bookRideFailed)),
      );
    }
  }

  Future<void> _editSaved(SavedPlace place) async {
    final uid = context.read<AppState>().authService.currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('تعديل الاسم'),
              onTap: () => Navigator.of(sheetContext).pop('edit'),
            ),
            ListTile(
              title: const Text('حذف'),
              onTap: () => Navigator.of(sheetContext).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    final service = context.read<AppState>().savedPlacesService;
    if (action == 'delete') {
      await service.deleteSavedPlace(uid: uid, placeId: place.id);
      return;
    }
    final name = await _askPlaceName(initial: place.label);
    if (name == null || !mounted) return;
    await service.updateSavedPlace(
      uid: uid,
      placeId: place.id,
      label: name,
    );
  }

  bool _keepsLockedName(ll.LatLng point) {
    final locked = _lockedPoint;
    if (locked == null || _lockedLabel.trim().isEmpty) return false;
    final meters = Geolocator.distanceBetween(
      locked.latitude,
      locked.longitude,
      point.latitude,
      point.longitude,
    );
    return meters < 40;
  }

  Future<String> _localPinLabel(ll.LatLng point) async {
    final isArabic = Localizations.localeOf(context).languageCode.startsWith('ar');
    final areaId = widget.region.subDistrictId;
    final places = LocalPlacesService();
    final nearest = await places.nearest(
      ll.LatLng(point.latitude, point.longitude),
      maxMeters: PlacesCatalogSync.pinMatchMeters.toDouble(),
      areaId: areaId,
    );
    final landmark = nearest == null
        ? ''
        : (isArabic
            ? nearest.nameAr
            : (nearest.nameEn.trim().isNotEmpty ? nearest.nameEn : nearest.nameAr));
    final usable = landmark.trim().isNotEmpty && !PlusCode.looksLike(landmark)
        ? landmark.trim()
        : '';
    return pinPlaceLabel(arabic: isArabic, nearestName: usable);
  }

  Future<void> _loadLabel() async {
    final request = ++_labelRequest;
    final point = _selectedPoint;
    if (_keepsLockedName(point)) {
      if (!mounted || request != _labelRequest) return;
      setState(() => _label = _lockedLabel);
      return;
    }
    setState(() => _isLoadingLabel = true);
    try {
      final label = await _localPinLabel(point);
      if (!mounted || request != _labelRequest) return;
      setState(() => _label = label);
    } finally {
      if (mounted && request == _labelRequest) {
        setState(() => _isLoadingLabel = false);
      }
    }
  }

  Future<void> _recenterOnGps() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      final position = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      final target = LatLng(position.latitude, position.longitude);
      setState(() {
        _selectedPoint = ll.LatLng(position.latitude, position.longitude);
        _lockedLabel = '';
        _lockedPoint = null;
        _holdLabel = false;
      });
      _beginIosProgrammaticMove(target, 16);
      await _mapController?.animateCamera(
        CameraUpdate.newLatLngZoom(target, 16),
      );
      _scheduleLabelRefresh();
    } catch (_) {}
  }

  Future<String?> _resolveStreetLabel() async {
    if (_keepsLockedName(_selectedPoint)) return _lockedLabel.trim();
    if (_isLoadingLabel) {
      while (_isLoadingLabel && mounted) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }

    var label = _label.trim();
    if (label.isNotEmpty &&
        !_looksLikeCoordinateLabel(label) &&
        !PlusCode.looksLike(label)) {
      return label;
    }

    await _loadLabel();
    label = _label.trim();
    if (label.isNotEmpty &&
        !_looksLikeCoordinateLabel(label) &&
        !PlusCode.looksLike(label)) {
      return label;
    }
    return null;
  }

  bool _looksLikeCoordinateLabel(String value) =>
      RegExp(r'^-?\d+\.\d{4,6},\s*-?\d+\.\d{4,6}$').hasMatch(value.trim());

  void _confirm() async {
    if (_confirming) return;
    setState(() => _confirming = true);
    final l10n = AppLocalizations.of(context)!;
    final geocoding = context.read<AppState>().geocodingService;
    final near = geocoding.isNearSelectedArea(widget.region, _selectedPoint);
    final inBox = BabilRegions.isInBabilServiceBox(_selectedPoint);
    if (!near && !inBox) {
      if (mounted) setState(() => _confirming = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.searchOutsideRegion)),
      );
      return;
    }

    final lookedUp = await _resolveStreetLabel();
    if (!mounted) return;
    final isArabic = l10n.localeName.startsWith('ar');
    final label = PlaceSearchPolicy.pinBookingLabel(
      lookedUp: lookedUp,
      areaLabel: widget.region.label(isArabic: isArabic),
      latitude: _selectedPoint.latitude,
      longitude: _selectedPoint.longitude,
    );

    Navigator.of(context).pop(
      PlaceResult(
        label: label,
        latitude: _selectedPoint.latitude,
        longitude: _selectedPoint.longitude,
      ),
    );
    if (mounted) setState(() => _confirming = false);
  }

  void _scheduleLabelRefresh() {
    if (_keepsLockedName(_selectedPoint)) {
      if (mounted && _label != _lockedLabel) {
        setState(() => _label = _lockedLabel);
      }
      return;
    }
    _lockedLabel = '';
    _lockedPoint = null;
    if (_holdLabel) {
      _holdLabel = false;
      return;
    }
    _labelDebounce?.cancel();
    _labelDebounce = Timer(const Duration(milliseconds: 900), _loadLabel);
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(() => _searchResults = const []);
      return;
    }
    final language = Localizations.localeOf(context).languageCode;
    final areaId = widget.region.subDistrictId;
    _searchDebounce = Timer(const Duration(milliseconds: 250), () async {
      var results = await _localPlaces.search(
        trimmed,
        acceptLanguage: language,
        areaId: areaId,
      );
      if (results.isEmpty && areaId != null && areaId.isNotEmpty) {
        results = await _localPlaces.search(
          trimmed,
          acceptLanguage: language,
        );
      }
      if (!mounted || _searchController.text.trim() != trimmed) return;
      setState(() => _searchResults = results);
    });
  }

  Future<void> _selectPlace(PlaceResult place) async {
    final target = LatLng(place.latitude, place.longitude);
    _holdLabel = true;
    _lockedLabel = place.label;
    _lockedPoint = ll.LatLng(place.latitude, place.longitude);
    _labelDebounce?.cancel();
    setState(() {
      _selectedPoint = ll.LatLng(place.latitude, place.longitude);
      _label = place.label;
      _searchResults = const [];
      _searchController.text = place.label;
      _searchController.selection = TextSelection.collapsed(
        offset: place.label.length,
      );
    });
    _beginIosProgrammaticMove(target, 17);
    await _mapController?.animateCamera(
      CameraUpdate.newLatLngZoom(target, 17),
    );
  }

  void _beginIosProgrammaticMove(LatLng target, double zoom) {
    if (!_iosMap) return;
    _iosIgnoringCamera = true;
    _iosConsumeProgrammaticStart = true;
    _iosGestureOpen = false;
    _iosProgrammaticTarget = target;
    _iosProgrammaticZoom = zoom;
    _iosLabeledPoint = _selectedPoint;
  }

  void _onIosGestureStart() {
    if (_iosIgnoringCamera && _iosConsumeProgrammaticStart) {
      _iosConsumeProgrammaticStart = false;
      return;
    }
    if (!_iosMapSettled && !_iosIgnoringCamera) return;
    _iosIgnoringCamera = false;
    _iosProgrammaticTarget = null;
    _iosGestureOpen = true;
    _iosAnchorPoint = _selectedPoint;
    _iosAnchorZoom = _cameraZoom;
    _iosAnchorOffset = _iosPinOffset.value;
  }

  void _applyIosFrame(IosPinFrame frame) {
    _selectedPoint = ll.LatLng(frame.latitude, frame.longitude);
    final next = Offset(frame.offsetX, frame.offsetY);
    if ((_iosPinOffset.value - next).distance > 0.5) {
      _iosPinOffset.value = next;
    }
  }

  void _onCameraMove(CameraPosition position) {
    if (_iosMap) {
      _cameraTarget = position.target;
      _cameraZoom = position.zoom;
      if (_iosIgnoringCamera) {
        _applyIosFrame(iosPinFrame(
          keepCoordinate: true,
          anchorLat: _selectedPoint.latitude,
          anchorLng: _selectedPoint.longitude,
          anchorOffsetX: 0,
          anchorOffsetY: 0,
          cameraLat: position.target.latitude,
          cameraLng: position.target.longitude,
          zoom: position.zoom,
        ));
        return;
      }
      if (!_iosGestureOpen) return;
      final anchor = _iosAnchorPoint ?? _selectedPoint;
      final zooming =
          (position.zoom - _iosAnchorZoom).abs() > iosPinZoomEpsilon;
      _applyIosFrame(iosPinFrame(
        keepCoordinate: zooming,
        anchorLat: anchor.latitude,
        anchorLng: anchor.longitude,
        anchorOffsetX: _iosAnchorOffset.dx,
        anchorOffsetY: _iosAnchorOffset.dy,
        cameraLat: position.target.latitude,
        cameraLng: position.target.longitude,
        zoom: position.zoom,
      ));
      return;
    }
    if (_restoringCamera) return;
    if (!_gestureMoved) {
      _gestureStartZoom = _cameraZoom;
      _gestureMoved = true;
    }
    _cameraTarget = position.target;
    _cameraZoom = position.zoom;
  }

  Future<void> _updateCenterFromMap() async {
    if (_iosMap) {
      _updateCenterFromMapIos();
      return;
    }
    if (_restoringCamera) {
      _restoringCamera = false;
      _gestureMoved = false;
      return;
    }
    final target = _cameraTarget;
    if (target == null || !mounted) return;
    final startZoom = _gestureMoved ? _gestureStartZoom : _cameraZoom;
    _gestureMoved = false;
    final decision = decidePinCamera(
      selectedLat: _selectedPoint.latitude,
      selectedLng: _selectedPoint.longitude,
      cameraLat: target.latitude,
      cameraLng: target.longitude,
      zoomBefore: startZoom,
      zoomAfter: _cameraZoom,
    );
    if (decision.keepSelected) {
      final drift = Geolocator.distanceBetween(
        _selectedPoint.latitude,
        _selectedPoint.longitude,
        target.latitude,
        target.longitude,
      );
      if (drift < 2) return;
      _restoringCamera = true;
      final locked = LatLng(decision.latitude, decision.longitude);
      _cameraTarget = locked;
      await _mapController?.moveCamera(
        CameraUpdate.newLatLngZoom(locked, _cameraZoom),
      );
      _restoringCamera = false;
      return;
    }
    final moved = Geolocator.distanceBetween(
      _selectedPoint.latitude,
      _selectedPoint.longitude,
      decision.latitude,
      decision.longitude,
    );
    if (moved < 2) return;
    setState(() {
      _selectedPoint = ll.LatLng(decision.latitude, decision.longitude);
    });
    _scheduleLabelRefresh();
  }

  void _updateCenterFromMapIos() {
    if (!mounted) return;
    _iosGestureOpen = false;
    _iosAnchorPoint = null;
    _iosMapSettled = true;
    if (_iosIgnoringCamera) {
      final target = _iosProgrammaticTarget;
      final camera = _cameraTarget;
      if (target == null || camera == null) {
        _iosIgnoringCamera = false;
      } else {
        final drift = Geolocator.distanceBetween(
          target.latitude,
          target.longitude,
          camera.latitude,
          camera.longitude,
        );
        final zoomOk = (_cameraZoom - _iosProgrammaticZoom).abs() < 0.3;
        if (drift < 40 && zoomOk) {
          _iosIgnoringCamera = false;
          _iosProgrammaticTarget = null;
          _iosConsumeProgrammaticStart = false;
        }
      }
    } else {
      _iosConsumeProgrammaticStart = false;
    }
    final labeled = _iosLabeledPoint;
    if (labeled != null) {
      final moved = Geolocator.distanceBetween(
        labeled.latitude,
        labeled.longitude,
        _selectedPoint.latitude,
        _selectedPoint.longitude,
      );
      if (moved < 2) return;
    }
    _iosLabeledPoint = _selectedPoint;
    _scheduleLabelRefresh();
  }

  Set<Marker> _mapMarkers() => _keptMarkers();

  Set<Marker> _keptMarkers() {
    final kept = widget.keptMarker;
    if (kept == null) return const {};
    return {
      Marker(
        markerId: const MarkerId('confirmed-pickup'),
        position: LatLng(kept.latitude, kept.longitude),
        icon: _keptPin ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
        anchor: const Offset(0.5, 1),
        zIndexInt: 1,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(
        children: [
          Expanded(
            child: Stack(
        children: [
          GoogleMapView(
            initialPosition: LatLng(
              _selectedPoint.latitude,
              _selectedPoint.longitude,
            ),
            zoom: 16,
            onMapCreated: (controller) {
              _mapController = controller;
              if (widget.centerOnGps) unawaited(_recenterOnGps());
            },
            markers: _mapMarkers(),
            onCameraMove: _onCameraMove,
            onCameraMoveStarted: _iosMap ? _onIosGestureStart : null,
            onCameraIdle: () => unawaited(_updateCenterFromMap()),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: _iosMap
                  ? ValueListenableBuilder<Offset>(
                      valueListenable: _iosPinOffset,
                      builder: (context, offset, child) {
                        return Center(
                          child: Transform.translate(
                            offset: offset,
                            child: child,
                          ),
                        );
                      },
                      child: SelectionMapPin(isPickup: widget.isPickup),
                    )
                  : Center(
                      child: SelectionMapPin(isPickup: widget.isPickup),
                    ),
            ),
          ),
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              color: Colors.white,
              child: Column(
                children: [
                  TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: Localizations.localeOf(context)
                              .languageCode
                              .startsWith('ar')
                          ? 'ابحث عن مكان'
                          : 'Search for a place',
                      prefixIcon: const Icon(Icons.search),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onChanged: _onSearchChanged,
                  ),
                  if (_searchResults.isEmpty && _savedPlaces.isNotEmpty)
                    SizedBox(
                      height: 44,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                        itemCount: _savedPlaces.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final saved = _savedPlaces[index];
                          return GestureDetector(
                            onLongPress: () => _editSaved(saved),
                            child: ActionChip(
                              label: Text(saved.label),
                              onPressed: () => _selectSaved(saved),
                            ),
                          );
                        },
                      ),
                    ),
                  if (_searchResults.isNotEmpty)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 180),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: _searchResults.length,
                        itemBuilder: (context, index) {
                          final place = _searchResults[index];
                          return ListTile(
                            dense: true,
                            title: Text(place.label),
                            onTap: () => _selectPlace(place),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 16,
            bottom: 16,
            child: FloatingActionButton.small(
              heroTag: 'pin-recenter',
              onPressed: _recenterOnGps,
              child: const Icon(Icons.my_location),
            ),
          ),
            ],
          ),
        ),
          Material(
              elevation: 8,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
              child: SizedBox(
                height: _bottomPanelHeight,
                width: double.infinity,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(l10n.dragMapToSelectPin),
                      const SizedBox(height: 8),
                      if (_isLoadingLabel)
                        const LinearProgressIndicator()
                      else
                        Text(
                          _label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      const Spacer(),
                      TextButton(
                        onPressed: _saveCurrentPlace,
                        child: Text(l10n.placeSaveAction),
                      ),
                      FilledButton(
                        onPressed: _confirming ? null : _confirm,
                        child: _confirming
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(
                                widget.confirmLabel ?? l10n.confirmLocation,
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
