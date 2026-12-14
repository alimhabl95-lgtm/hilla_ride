import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hilla_ride/core/constants/babil_regions.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/region_search_context.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/services/ios_map_pin_mode.dart';
import 'package:hilla_ride/core/services/local_places_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/services/places_catalog_sync.dart';
import 'package:hilla_ride/core/utils/pin_camera_ios.dart';
import 'package:hilla_ride/core/utils/pin_camera_lock.dart';
import 'package:hilla_ride/core/utils/pin_place_label.dart';
import 'package:hilla_ride/core/services/place_search_policy.dart';
import 'package:hilla_ride/core/utils/plus_code.dart';
import 'package:hilla_ride/core/widgets/google_map_view.dart';
import 'package:hilla_ride/core/widgets/map_marker_icons.dart';
import 'package:hilla_ride/core/widgets/selection_map_pin.dart';
import 'package:hilla_ride/core/widgets/system_navigation_padding.dart';
import 'package:hilla_ride/features/customer/widgets/pin_picker_keyboard_body.dart';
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
  final _searchFocus = FocusNode();
  final _searchPanelKey = GlobalKey();
  final _localPlaces = LocalPlacesService();
  List<PlaceResult> _searchResults = const [];
  var _holdLabel = false;
  var _confirming = false;
  String _lockedLabel = '';
  ll.LatLng? _lockedPoint;
  var _labelRequest = 0;
  BitmapDescriptor? _keptPin;
  var _iosMoving = false;
  var _iosProgrammatic = false;
  var _iosZoomedDuringMove = false;
  var _iosZoomAtStart = 16.0;
  ll.LatLng? _iosSelectedAtStart;
  Size _mapSize = Size.zero;
  var _showDiagnostics = false;
  Map<String, Object?> _iosMapStatus = const {};
  final List<String> _pinLog = [];
  String _placesReport = '';

  bool get _iosMap => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  StreamSubscription<List<SavedPlace>>? _savedSub;
  List<SavedPlace> _savedPlaces = const [];

  @override
  void initState() {
    super.initState();
    _selectedPoint =
        widget.initialPoint ?? widget.region.searchCenter;
    _cameraTarget = LatLng(_selectedPoint.latitude, _selectedPoint.longitude);
    if (_iosMap) {
      unawaited(_enableIosCenterZoom());
    }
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
    _searchFocus.dispose();
    if (_iosMap) unawaited(IosMapPinMode.setCenterZoom(false));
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

  void _openSavedPlaces() {
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    final places = List<SavedPlace>.of(_savedPlaces);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final bottom = SystemNavigationPadding.systemBar(sheetContext);
        final maxList = MediaQuery.sizeOf(sheetContext).height * 0.42;
        return Padding(
          padding: EdgeInsets.only(bottom: bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  isAr ? 'الأماكن المحفوظة' : 'Saved places',
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
              ),
              if (places.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Text(
                    isAr ? 'لا توجد أماكن محفوظة' : 'No saved places yet',
                  ),
                )
              else
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxList),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: places.length,
                    itemBuilder: (context, index) {
                      final saved = places[index];
                      return ListTile(
                        dense: true,
                        title: Text(
                          saved.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          unawaited(_selectSaved(saved));
                        },
                        trailing: IconButton(
                          tooltip: isAr ? 'تعديل' : 'Edit',
                          icon: const Icon(Icons.more_horiz),
                          onPressed: () {
                            Navigator.of(sheetContext).pop();
                            unawaited(_editSaved(saved));
                          },
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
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
    final areaId = widget.isPickup ? widget.region.subDistrictId : null;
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
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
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
    if (_confirming || (_iosMap && _iosMoving && !_iosProgrammatic)) return;
    setState(() => _confirming = true);
    final l10n = AppLocalizations.of(context)!;
    final geocoding = context.read<AppState>().geocodingService;
    final confirmed = _selectedPoint;
    final near = geocoding.isNearSelectedArea(widget.region, confirmed);
    final inBox = BabilRegions.isInBabilServiceBox(confirmed);
    if (!near && !inBox) {
      if (mounted) setState(() => _confirming = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.searchOutsideRegion)),
      );
      return;
    }

    String? lookedUp;
    try {
      lookedUp = _iosMap
          ? (_keepsLockedName(confirmed)
              ? _lockedLabel.trim()
              : await _localPinLabel(confirmed))
          : await _resolveStreetLabel();
    } catch (_) {
      // The exact coordinate is still useful if an offline label is missing.
    }
    if (!mounted) return;
    if (_selectedPoint != confirmed ||
        (_iosMap && _iosMoving && !_iosProgrammatic)) {
      setState(() => _confirming = false);
      return;
    }
    final isArabic = l10n.localeName.startsWith('ar');
    final label = PlaceSearchPolicy.pinBookingLabel(
      lookedUp: lookedUp,
      areaLabel: widget.region.label(isArabic: isArabic),
      latitude: confirmed.latitude,
      longitude: confirmed.longitude,
    );

    Navigator.of(context).pop(
      PlaceResult(
        label: label,
        latitude: confirmed.latitude,
        longitude: confirmed.longitude,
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
    final areaId = widget.isPickup ? widget.region.subDistrictId : null;
    _searchDebounce = Timer(const Duration(milliseconds: 250), () async {
      var results = await _localPlaces.search(
        trimmed,
        acceptLanguage: language,
        areaId: areaId,
      );
      if (widget.isPickup &&
          results.isEmpty &&
          areaId != null &&
          areaId.isNotEmpty) {
        results = await _localPlaces.search(
          trimmed,
          acceptLanguage: language,
        );
      }
      if (!widget.isPickup && ServiceAreaCatalog.instance.hasSynced) {
        results = results
            .where(
              (place) => ServiceAreaCatalog.instance.isWithinAnyActiveArea(
                ll.LatLng(place.latitude, place.longitude),
              ),
            )
            .toList();
      }
      if (!mounted || _searchController.text.trim() != trimmed) return;
      setState(() => _searchResults = results);
    });
  }

  Future<void> _selectPlace(PlaceResult place) async {
    _searchFocus.unfocus();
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
    if (!_iosMap || _mapController == null) return;
    final current = _cameraTarget;
    _iosProgrammatic = current != target ||
        (_cameraZoom - zoom).abs() > iosPinZoomEpsilon;
  }

  Future<void> _enableIosCenterZoom() async {
    final status = await IosMapPinMode.setCenterZoom(true);
    if (mounted) setState(() => _iosMapStatus = status);
  }

  void _onIosMoveStarted() {
    if (_iosMoving) return;
    _iosMoving = true;
    _iosZoomedDuringMove = false;
    _iosZoomAtStart = _cameraZoom;
    _iosSelectedAtStart = _selectedPoint;
  }

  void _onCameraMove(CameraPosition position) {
    if (_iosMap) {
      if (!_iosMoving) _onIosMoveStarted();
      _iosZoomedDuringMove |=
          (position.zoom - _iosZoomAtStart).abs() > iosPinZoomEpsilon;
      _cameraTarget = position.target;
      _cameraZoom = position.zoom;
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
      await _updateCenterFromMapIos();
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

  Future<void> _updateCenterFromMapIos() async {
    final target = _cameraTarget;
    if (target == null || !mounted || !_iosMoving) return;
    final before = _iosSelectedAtStart ?? _selectedPoint;
    final zoomStart = _iosZoomAtStart;
    final decision = decideIosPinIdle(
      selectedLat: _selectedPoint.latitude,
      selectedLng: _selectedPoint.longitude,
      targetLat: target.latitude,
      targetLng: target.longitude,
      zoomAtStart: zoomStart,
      zoomAtIdle: _cameraZoom,
      zoomedDuringMove: _iosZoomedDuringMove,
      programmatic: _iosProgrammatic,
    );
    _iosMoving = false;
    _iosSelectedAtStart = null;
    _iosProgrammatic = false;
    switch (decision.action) {
      case IosPinIdleAction.keep:
        break;
      case IosPinIdleAction.adopt:
        setState(() {
          _selectedPoint = ll.LatLng(decision.latitude, decision.longitude);
        });
        _scheduleLabelRefresh();
    }
    if (_showDiagnostics || kDebugMode) {
      await _logIosIdle(
        action: decision.action,
        before: before,
        after: _selectedPoint,
        target: target,
        zoomStart: zoomStart,
        zoomEnd: _cameraZoom,
      );
    }
  }

  Future<void> _logIosIdle({
    required IosPinIdleAction action,
    required ll.LatLng before,
    required ll.LatLng after,
    required LatLng target,
    required double zoomStart,
    required double zoomEnd,
  }) async {
    var tip = '';
    final controller = _mapController;
    if (controller != null && _mapSize != Size.zero) {
      try {
        final screen = await controller.getScreenCoordinate(
          LatLng(after.latitude, after.longitude),
        );
        final dx = screen.x - _mapSize.width / 2;
        final dy = screen.y - _mapSize.height / 2;
        tip = ' selectedOffset(${dx.toStringAsFixed(1)},${dy.toStringAsFixed(1)})pt';
      } catch (_) {}
    }
    final moved = pinDistanceMeters(
      before.latitude,
      before.longitude,
      after.latitude,
      after.longitude,
    );
    final line = '${action.name} z${zoomStart.toStringAsFixed(2)}'
        '→${zoomEnd.toStringAsFixed(2)} '
        'before ${_coord(before.latitude, before.longitude)} '
        'after ${_coord(after.latitude, after.longitude)} '
        'camera ${_coord(target.latitude, target.longitude)} '
        'moved ${moved.toStringAsFixed(2)}m$tip';
    _pinLog.insert(0, line);
    if (kDebugMode) debugPrint('HILLA_PIN $line');
    if (_pinLog.length > 12) _pinLog.removeLast();
    if (mounted && _showDiagnostics) setState(() {});
  }

  String _coord(double lat, double lng) =>
      '${lat.toStringAsFixed(7)},${lng.toStringAsFixed(7)}';

  Future<void> _toggleDiagnostics() async {
    if (!_iosMap) return;
    final next = !_showDiagnostics;
    setState(() => _showDiagnostics = next);
    if (!next) return;
    final status = await IosMapPinMode.status();
    final report = await PlacesCatalogSync.diagnosticsReport(_localPlaces);
    if (!mounted) return;
    setState(() {
      _iosMapStatus = status;
      _placesReport = report;
    });
  }

  String _diagnosticsText() {
    final centerZoom = IosMapPinMode.centerZoomActive(_iosMapStatus);
    return [
      'iOS center zoom: ${centerZoom ? 'ON' : 'OFF'} $_iosMapStatus',
      'selected ${_coord(_selectedPoint.latitude, _selectedPoint.longitude)} '
          'zoom ${_cameraZoom.toStringAsFixed(2)}',
      ..._pinLog,
      _placesReport,
    ].join('\n');
  }

  Widget _diagnosticsPanel() {
    return Material(
      color: const Color(0xEE0F172A),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                child: SelectableText(
                  _diagnosticsText(),
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontFamily: 'Menlo',
                  ),
                ),
              ),
            ),
            Row(
              children: [
                TextButton(
                  onPressed: () => Clipboard.setData(
                    ClipboardData(text: _diagnosticsText()),
                  ),
                  child: const Text('Copy'),
                ),
                TextButton(
                  onPressed: () async {
                    final report = await PlacesCatalogSync.diagnosticsReport(
                      _localPlaces,
                      forceSync: true,
                    );
                    final status = await IosMapPinMode.status();
                    if (!mounted) return;
                    setState(() {
                      _placesReport = report;
                      _iosMapStatus = status;
                    });
                  },
                  child: const Text('Sync now'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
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

  Widget _searchPanel({required bool expandResults}) {
    final results = _searchResults.isEmpty
        ? const SizedBox.shrink()
        : ListView.builder(
            key: const ValueKey('pin-picker-search-results'),
            shrinkWrap: !expandResults,
            itemCount: _searchResults.length,
            itemBuilder: (context, index) {
              final place = _searchResults[index];
              return ListTile(
                dense: true,
                title: Text(place.label),
                onTap: () => _selectPlace(place),
              );
            },
          );

    return Material(
      key: _searchPanelKey,
      elevation: 4,
      borderRadius: BorderRadius.circular(12),
      color: Colors.white,
      child: Column(
        mainAxisSize: expandResults ? MainAxisSize.max : MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('pin-picker-search-field'),
            controller: _searchController,
            focusNode: _searchFocus,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: Localizations.localeOf(context)
                      .languageCode
                      .startsWith('ar')
                  ? 'ابحث عن مكان'
                  : 'Search for a place',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                key: const ValueKey('saved-places-button'),
                tooltip: Localizations.localeOf(context)
                        .languageCode
                        .startsWith('ar')
                    ? 'الأماكن المحفوظة'
                    : 'Saved places',
                icon: const Icon(Icons.bookmark_outline),
                onPressed: _openSavedPlaces,
              ),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
            ),
            onChanged: _onSearchChanged,
          ),
          if (expandResults)
            Expanded(
              child: _searchResults.isEmpty
                  ? const SizedBox.shrink()
                  : results,
            )
          else if (_searchResults.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: results,
            ),
        ],
      ),
    );
  }

  Widget _mapStack() {
    return Stack(
      children: [
        GoogleMapView(
          initialPosition: LatLng(
            _selectedPoint.latitude,
            _selectedPoint.longitude,
          ),
          zoom: 16,
          onMapCreated: (controller) {
            _mapController = controller;
            if (_iosMap) unawaited(_enableIosCenterZoom());
            if (widget.centerOnGps) unawaited(_recenterOnGps());
          },
          markers: _mapMarkers(),
          onCameraMove: _onCameraMove,
          onCameraMoveStarted: _iosMap ? _onIosMoveStarted : null,
          onCameraIdle: () => unawaited(_updateCenterFromMap()),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _mapSize = constraints.biggest;
                return Center(
                  child: SelectionMapPin(isPickup: widget.isPickup),
                );
              },
            ),
          ),
        ),
        if (_showDiagnostics)
          Positioned(
            left: 12,
            right: 12,
            bottom: 64,
            child: _diagnosticsPanel(),
          ),
        Positioned(
          top: 12,
          left: 12,
          right: 12,
          child: _searchPanel(expandResults: false),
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
    );
  }

  Widget _confirmPanel(AppLocalizations l10n) {
    final systemBar = SystemNavigationPadding.systemBar(context);
    return Material(
      key: const ValueKey('pin-picker-confirm-panel'),
      elevation: 8,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 8 + systemBar),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 52),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.dragMapToSelectPin,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    if (_isLoadingLabel)
                      const LinearProgressIndicator()
                    else
                      Text(
                        _label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: _saveCurrentPlace,
                child: Text(l10n.placeSaveAction),
              ),
            ),
            FilledButton(
              key: const ValueKey('pin-picker-confirm-button'),
              style: FilledButton.styleFrom(
                backgroundColor: widget.isPickup
                    ? MapMarkerIcons.pickupColor
                    : MapMarkerIcons.destinationColor,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: _confirming ? null : _confirm,
              child: _confirming
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      widget.confirmLabel ?? l10n.confirmLocation,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final keyboardOpen = PinPickerKeyboardBody.isKeyboardOpen(
      MediaQuery.viewInsetsOf(context).bottom,
    );

    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: GestureDetector(
          onLongPress: _toggleDiagnostics,
          child: Text(widget.title),
        ),
      ),
      body: PinPickerKeyboardBody(
        keyboardOpen: keyboardOpen,
        searchPanel: keyboardOpen
            ? Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                child: _searchPanel(expandResults: true),
              )
            : const SizedBox.shrink(),
        mapStack: keyboardOpen ? const SizedBox.shrink() : _mapStack(),
        confirmPanel: const SizedBox.shrink(),
      ),
      bottomNavigationBar: keyboardOpen ? null : _confirmPanel(l10n),
    );
  }
}
