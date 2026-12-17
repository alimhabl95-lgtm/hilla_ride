import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

typedef PrivateTestingLoader = Future<Map<String, dynamic>> Function();
typedef PrivateTestingSaver = Future<Map<String, dynamic>> Function({
  required bool enabled,
  String? customerPhone,
  String? driverPhone,
});

class PrivateTestingView {
  const PrivateTestingView({
    required this.enabled,
    required this.active,
    required this.remainingMs,
    required this.customerPhone,
    required this.driverPhone,
    required this.customerName,
    required this.driverName,
  });

  final bool enabled;
  final bool active;
  final int remainingMs;
  final String customerPhone;
  final String driverPhone;
  final String customerName;
  final String driverName;

  static const off = PrivateTestingView(
    enabled: false,
    active: false,
    remainingMs: 0,
    customerPhone: '',
    driverPhone: '',
    customerName: '',
    driverName: '',
  );

  factory PrivateTestingView.fromMap(Map<String, dynamic> data) {
    return PrivateTestingView(
      enabled: data['enabled'] == true,
      active: data['active'] == true,
      remainingMs: (data['remainingMs'] as num?)?.toInt() ?? 0,
      customerPhone: '${data['customerPhone'] ?? ''}',
      driverPhone: '${data['driverPhone'] ?? ''}',
      customerName: '${data['customerName'] ?? ''}',
      driverName: '${data['driverName'] ?? ''}',
    );
  }
}

/// Administrator control for a two-hour private dispatch session.
/// The mode is off until this page starts it. Phone numbers are resolved
/// on the server.
class AdminPrivateTestingPage extends StatefulWidget {
  const AdminPrivateTestingPage({
    super.key,
    this.loadStatus,
    this.saveStatus,
  });

  final PrivateTestingLoader? loadStatus;
  final PrivateTestingSaver? saveStatus;

  @override
  State<AdminPrivateTestingPage> createState() =>
      _AdminPrivateTestingPageState();
}

class _AdminPrivateTestingPageState extends State<AdminPrivateTestingPage> {
  final _customerPhone = TextEditingController();
  final _driverPhone = TextEditingController();
  PrivateTestingView _view = PrivateTestingView.off;
  var _loading = true;
  var _saving = false;
  String _error = '';
  Timer? _ticker;
  late int _shownRemainingMs;

  @override
  void initState() {
    super.initState();
    _shownRemainingMs = 0;
    _refresh();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _customerPhone.dispose();
    _driverPhone.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _load() {
    final injected = widget.loadStatus;
    if (injected != null) return injected();
    return FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('getPrivateTestingMode')
        .call()
        .then((result) => Map<String, dynamic>.from(result.data as Map));
  }

  Future<Map<String, dynamic>> _save({
    required bool enabled,
    String? customerPhone,
    String? driverPhone,
  }) {
    final injected = widget.saveStatus;
    if (injected != null) {
      return injected(
        enabled: enabled,
        customerPhone: customerPhone,
        driverPhone: driverPhone,
      );
    }
    return FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('setPrivateTestingMode')
        .call({
          'enabled': enabled,
          if (customerPhone != null) 'customerPhone': customerPhone,
          if (driverPhone != null) 'driverPhone': driverPhone,
        })
        .then((result) => Map<String, dynamic>.from(result.data as Map));
  }

  void _armTicker() {
    _ticker?.cancel();
    if (!_view.active) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _shownRemainingMs = (_shownRemainingMs - 1000).clamp(0, 1 << 31);
      });
      if (_shownRemainingMs <= 0) {
        _refresh();
      }
    });
  }

  Future<void> _refresh() async {
    try {
      final data = await _load();
      if (!mounted) return;
      final view = PrivateTestingView.fromMap(data);
      setState(() {
        _view = view;
        _shownRemainingMs = view.remainingMs;
        _loading = false;
        _error = '';
        if (_customerPhone.text.isEmpty) {
          _customerPhone.text = view.customerPhone;
        }
        if (_driverPhone.text.isEmpty) {
          _driverPhone.text = view.driverPhone;
        }
      });
      _armTicker();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _explain(error, _isAr);
      });
    }
  }

  bool get _isAr =>
      Localizations.localeOf(context).languageCode.startsWith('ar');

  String _clock(int ms) {
    final total = (ms / 1000).floor().clamp(0, 24 * 60 * 60);
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(hours)}:${two(minutes)}:${two(seconds)}';
  }

  Future<void> _enable() async {
    setState(() {
      _saving = true;
      _error = '';
    });
    try {
      final data = await _save(
        enabled: true,
        customerPhone: _customerPhone.text,
        driverPhone: _driverPhone.text,
      );
      if (!mounted) return;
      final view = PrivateTestingView.fromMap(data);
      setState(() {
        _view = view;
        _shownRemainingMs = view.remainingMs;
      });
      _armTicker();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _explain(error, _isAr));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _disable() async {
    setState(() {
      _saving = true;
      _error = '';
    });
    try {
      final data = await _save(enabled: false);
      if (!mounted) return;
      final view = PrivateTestingView.fromMap(data);
      setState(() {
        _view = view;
        _shownRemainingMs = 0;
      });
      _ticker?.cancel();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _explain(error, _isAr));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = _isAr;
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          isAr ? 'الاختبار الخاص' : 'Private testing',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
        ),
        const SizedBox(height: 8),
        Text(
          isAr
              ? 'الوضع متوقف افتراضياً. عند التشغيل تستمر الجلسة ساعتين، ويصل طلب زبون الاختبار إلى سائق الاختبار فقط.'
              : 'This mode is off by default. A session lasts two hours. Requests from the test customer go only to the test driver.',
        ),
        const SizedBox(height: 16),
        if (_view.active)
          _ActiveSession(
            isAr: isAr,
            clock: _clock(_shownRemainingMs),
            customerName: _view.customerName,
            customerPhone: _view.customerPhone,
            driverName: _view.driverName,
            driverPhone: _view.driverPhone,
            saving: _saving,
            onDisable: _disable,
          )
        else ...[
          Chip(
            avatar: const Icon(Icons.pause_circle_outline, size: 18),
            label: Text(isAr ? 'الاختبار الخاص متوقف' : 'Private testing is off'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _customerPhone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: isAr ? 'هاتف زبون الاختبار' : 'Test customer phone',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _driverPhone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: isAr ? 'هاتف سائق الاختبار' : 'Test driver phone',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _saving ? null : _enable,
            icon: const Icon(Icons.timer_outlined),
            label: Text(
              isAr ? 'بدء جلسة لساعتين' : 'Start a 2-hour session',
            ),
          ),
        ],
        if (_error.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(_error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 24),
        Text(
          isAr
              ? 'رحلات الزبائن الآخرين تبقى على التوزيع العادي. الرحلات التي بدأت أثناء الجلسة تبقى معزولة بعد الإيقاف أو انتهاء الوقت.'
              : 'Other customers keep normal dispatch. Rides started during the session stay isolated after it is stopped or expires.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _ActiveSession extends StatelessWidget {
  const _ActiveSession({
    required this.isAr,
    required this.clock,
    required this.customerName,
    required this.customerPhone,
    required this.driverName,
    required this.driverPhone,
    required this.saving,
    required this.onDisable,
  });

  final bool isAr;
  final String clock;
  final String customerName;
  final String customerPhone;
  final String driverName;
  final String driverPhone;
  final bool saving;
  final VoidCallback onDisable;

  @override
  Widget build(BuildContext context) {
    final customer = customerName.isEmpty ? customerPhone : '$customerName · $customerPhone';
    final driver = driverName.isEmpty ? driverPhone : '$driverName · $driverPhone';
    return Card(
      color: const Color(0xFFFFF7ED),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isAr ? 'جلسة اختبار خاص نشطة' : 'Private testing session is active',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            const SizedBox(height: 8),
            Text(
              isAr ? 'الوقت المتبقي $clock' : 'Time remaining $clock',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 22),
            ),
            const SizedBox(height: 8),
            Text(isAr ? 'الزبون: $customer' : 'Customer: $customer'),
            Text(isAr ? 'السائق: $driver' : 'Driver: $driver'),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
              ),
              onPressed: saving ? null : onDisable,
              icon: const Icon(Icons.stop_circle_outlined),
              label: Text(isAr ? 'إيقاف فوري' : 'Stop now'),
            ),
          ],
        ),
      ),
    );
  }
}

String _explain(Object error, bool isAr) {
  final text = error.toString();
  String pick(String ar, String en) => isAr ? ar : en;
  if (text.contains('customer_active_ride')) {
    return pick('لزبون الاختبار مشوار لم ينته بعد.', 'The test customer still has an open ride.');
  }
  if (text.contains('driver_active_ride')) {
    return pick('لسائق الاختبار مشوار لم ينته بعد.', 'The test driver still has an open ride.');
  }
  if (text.contains('customer_not_found')) {
    return pick('لا يوجد زبون بهذا الهاتف.', 'No customer is registered with that phone.');
  }
  if (text.contains('driver_not_found') || text.contains('driver_not_approved')) {
    return pick('لا يوجد سائق مقبول بهذا الهاتف.', 'No approved driver is registered with that phone.');
  }
  if (text.contains('customer_not_customer')) {
    return pick('هذا الهاتف ليس حساب زبون.', 'That phone is not a customer account.');
  }
  if (text.contains('same_account')) {
    return pick('اختر زبونًا وسائقًا مختلفين.', 'Choose a customer and a different driver.');
  }
  if (text.contains('invalid_phone')) {
    return pick('أدخل رقم هاتف عراقي صحيح.', 'Enter a valid Iraqi phone number.');
  }
  return pick('تعذر حفظ الاختبار الخاص.', 'Private testing could not be saved.');
}
