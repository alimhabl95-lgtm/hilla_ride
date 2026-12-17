import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/services/notification_service.dart';
import 'package:permission_handler/permission_handler.dart';

/// Temporary physical-test report. It does not show tokens or credentials.
class DriverRideDiagnosticsScreen extends StatefulWidget {
  const DriverRideDiagnosticsScreen({super.key, required this.driver});

  final DriverProfile driver;

  @override
  State<DriverRideDiagnosticsScreen> createState() =>
      _DriverRideDiagnosticsScreenState();
}

class _DriverRideDiagnosticsScreenState extends State<DriverRideDiagnosticsScreen> {
  String _report = 'جارٍ قراءة التشخيص...';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    final native = await NotificationService.rideAlertDiagnosticsReport();
    final notification = await Permission.notification.status;
    final overlay = await NotificationService.androidOverlayPermitted();
    String gps = widget.driver.locationUpdatedAt?.toIso8601String() ?? 'none';
    String heartbeat = 'none';
    try {
      final snap = await FirebaseFirestore.instance
          .collection('drivers')
          .doc(widget.driver.uid)
          .get();
      final data = snap.data() ?? {};
      gps = _time(data['locationUpdatedAt']) ?? gps;
      heartbeat = _time(data['lastSeenAt']) ?? 'none';
    } catch (error) {
      heartbeat = 'read_failed';
    }
    final report = [
      'Hello TukTuk ride alert diagnostics',
      'driverUid=${widget.driver.uid}',
      'lastGps=$gps',
      'lastHeartbeat=$heartbeat',
      'notificationPermission=$notification',
      'overlayPermission=$overlay',
      native,
    ].join('\n');
    if (!mounted) return;
    setState(() {
      _report = report;
      _busy = false;
    });
  }

  String? _time(Object? value) {
    if (value is Timestamp) return value.toDate().toIso8601String();
    return null;
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _report));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم نسخ التقرير')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تشخيص التنبيهات')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: _busy ? null : _load,
                  child: const Text('تحديث'),
                ),
                FilledButton(
                  onPressed: _copy,
                  child: const Text('نسخ التقرير'),
                ),
                OutlinedButton(
                  onPressed: () => NotificationService.playRideAlertTestTone(),
                  child: const Text('تشغيل النغمة'),
                ),
                TextButton(
                  onPressed: () async {
                    await NotificationService.clearRideAlertDiagnostics();
                    await _load();
                  },
                  child: const Text('مسح السجل'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: SelectableText(_report),
            ),
          ),
        ],
      ),
    );
  }
}
