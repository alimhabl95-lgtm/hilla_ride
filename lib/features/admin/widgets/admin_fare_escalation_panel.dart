import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/models/fare_escalation_config.dart';

/// Admin controls for dynamic fare escalation. Saving writes only the
/// `fareEscalation` field on the existing pricing config document.
class AdminFareEscalationPanel extends StatefulWidget {
  const AdminFareEscalationPanel({super.key});

  @override
  State<AdminFareEscalationPanel> createState() =>
      _AdminFareEscalationPanelState();
}

class _AdminFareEscalationPanelState extends State<AdminFareEscalationPanel> {
  final _min = TextEditingController(text: '8');
  final _max = TextEditingController(text: '20');
  final _stage1 = TextEditingController(text: '500');
  final _stage2 = TextEditingController(text: '1000');
  final _stage3 = TextEditingController(text: '1500');
  final _cap = TextEditingController(text: '1500');
  final _wait = TextEditingController(text: '60');
  final _search = TextEditingController(text: '240');
  var _enabled = false;
  var _mode = '';
  var _areas = <String>[];
  var _selected = <String>{};
  var _loading = true;
  var _saving = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in [
      _min,
      _max,
      _stage1,
      _stage2,
      _stage3,
      _cap,
      _wait,
      _search,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  FareEscalationConfig get _draft => FareEscalationConfig(
        enabled: _enabled,
        minDistanceKm: double.tryParse(_min.text.trim()) ?? 0,
        maxDistanceKm: double.tryParse(_max.text.trim()) ?? 0,
        stage1Iqd: int.tryParse(_stage1.text.trim()) ?? 0,
        stage2Iqd: int.tryParse(_stage2.text.trim()) ?? 0,
        stage3Iqd: int.tryParse(_stage3.text.trim()) ?? 0,
        maxAdditionalIqd: int.tryParse(_cap.text.trim()) ?? 0,
        waitSeconds: int.tryParse(_wait.text.trim()) ?? 0,
        maxSearchSeconds: int.tryParse(_search.text.trim()) ?? 0,
        areaIds: _selected.toList()..sort(),
        commissionMode: _mode,
      );

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final db = FirebaseFirestore.instance;
      final config = await db.collection('config').doc('pricing').get();
      final areas = await db
          .collection('serviceSubDistricts')
          .where('status', isEqualTo: 'active')
          .get();
      final raw = config.data()?['fareEscalation'];
      final parsed = FareEscalationConfig.fromMap(
        raw is Map ? Map<String, dynamic>.from(raw) : null,
      );
      if (!mounted) return;
      setState(() {
        _enabled = parsed.enabled;
        _min.text = parsed.minDistanceKm.toString();
        _max.text = parsed.maxDistanceKm.toString();
        _stage1.text = parsed.stage1Iqd.toString();
        _stage2.text = parsed.stage2Iqd.toString();
        _stage3.text = parsed.stage3Iqd.toString();
        _cap.text = parsed.maxAdditionalIqd.toString();
        _wait.text = parsed.waitSeconds.toString();
        _search.text = parsed.maxSearchSeconds.toString();
        _mode = parsed.commissionMode;
        _selected = parsed.areaIds.toSet();
        _areas = areas.docs.map((doc) => doc.id).toList()..sort();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _message = '$error';
      });
    }
  }

  Future<void> _save() async {
    final draft = _draft;
    final errors = draft.errors;
    if (draft.enabled && (errors.isNotEmpty || !draft.hasCommissionMode)) {
      setState(() {
        _message = errors.isEmpty
            ? 'Choose a commission treatment before enabling.'
            : errors.join(', ');
      });
      return;
    }
    if (errors.isNotEmpty) {
      setState(() => _message = errors.join(', '));
      return;
    }
    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance.collection('config').doc('pricing').set(
        {'fareEscalation': draft.toMap()},
        SetOptions(merge: true),
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = 'Saved. The feature stays inactive until it is enabled here '
            'and the backend release is deployed.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          'Dynamic Fare Escalation — الزيادة التلقائية لأجور المشاوير',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        const Text(
          'Disabled by default. Commission treatment is not approved yet. '
          'Do not enable this in production until that choice is confirmed. '
          'The current dispatch job checks about once a minute, so a wait '
          'below 60 seconds is not exact.',
        ),
        const SizedBox(height: 16),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Enable fare escalation'),
          value: _enabled,
          onChanged: (value) => setState(() => _enabled = value),
        ),
        _number(_min, 'Minimum distance km (rides at or below this stay fixed)'),
        _number(_max, 'Maximum distance km'),
        _number(_stage1, 'Stage 1 addition IQD'),
        _number(_stage2, 'Stage 2 total addition IQD'),
        _number(_stage3, 'Stage 3 total addition IQD'),
        _number(_cap, 'Maximum additional fare IQD'),
        _number(_wait, 'Seconds before and between stages'),
        _number(_search, 'Maximum search seconds'),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          // ignore: deprecated_member_use
          value: _mode,
          decoration: const InputDecoration(
            labelText: 'Commission treatment (not approved)',
          ),
          items: const [
            DropdownMenuItem(value: '', child: Text('Not selected')),
            DropdownMenuItem(
              value: FareEscalationConfig.driverKeepsExtra,
              child: Text('Extra fare goes to the driver'),
            ),
            DropdownMenuItem(
              value: FareEscalationConfig.commissionOnFinal,
              child: Text('Commission on the final fare'),
            ),
          ],
          onChanged: (value) => setState(() => _mode = value ?? ''),
        ),
        const SizedBox(height: 12),
        Text('Eligible service areas', style: Theme.of(context).textTheme.titleMedium),
        for (final id in _areas)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(id),
            value: _selected.contains(id),
            onChanged: (checked) {
              setState(() {
                if (checked == true) {
                  _selected.add(id);
                } else {
                  _selected.remove(id);
                }
              });
            },
          ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save settings'),
        ),
        if (_message != null) ...[
          const SizedBox(height: 12),
          Text(_message!),
        ],
      ],
    );
  }

  Widget _number(TextEditingController controller, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        decoration: InputDecoration(labelText: label),
      ),
    );
  }
}
