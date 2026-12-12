import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:provider/provider.dart';

/// The completed-ride screen already asks for a rating. Skip a second prompt
/// for that same ride until the screen closes.
class RideFeedbackCover {
  static String? rideId;
}

class RideFeedbackHost extends StatefulWidget {
  const RideFeedbackHost({super.key, required this.child});

  final Widget child;

  @override
  State<RideFeedbackHost> createState() => _RideFeedbackHostState();
}

class _RideFeedbackHostState extends State<RideFeedbackHost> {
  StreamSubscription<User?>? _authSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _inviteSub;
  var _showing = false;
  String? _shownId;

  @override
  void initState() {
    super.initState();
    _authSub = FirebaseAuth.instance.authStateChanges().listen(_listen);
  }

  @override
  void dispose() {
    unawaited(_authSub?.cancel());
    unawaited(_inviteSub?.cancel());
    super.dispose();
  }

  void _listen(User? user) {
    unawaited(_inviteSub?.cancel());
    _inviteSub = null;
    if (user == null) return;
    _inviteSub = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('feedback_invites')
        .where('status', isEqualTo: 'pending')
        .limit(5)
        .snapshots()
        .listen((snapshot) {
      if (!mounted || _showing) return;
      for (final doc in snapshot.docs) {
        final data = doc.data();
        if (data['kind'] == 'post_ride' &&
            data['rideId'] == RideFeedbackCover.rideId) {
          continue;
        }
        if (_shownId == doc.id) continue;
        unawaited(_open(doc.id, data));
        return;
      }
    });
  }

  Future<void> _open(String id, Map<String, dynamic> data) async {
    _showing = true;
    _shownId = id;
    final config = await _campaign();
    if (!mounted) return;
    final kind = '${data['kind'] ?? ''}';
    final campaign = _section(config, kind);
    if (campaign['enabled'] == false) {
      _showing = false;
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _FeedbackSheet(
        feedbackId: id,
        rideId: '${data['rideId'] ?? ''}',
        kind: kind,
        campaign: campaign,
      ),
    );
    _showing = false;
  }

  Future<Map<String, dynamic>> _campaign() async {
    try {
      final snap = await FirebaseFirestore.instance
          .doc('config/feedbackCampaigns')
          .get();
      return snap.data() ?? const {};
    } catch (_) {
      return const {};
    }
  }

  Map<String, dynamic> _section(Map<String, dynamic> config, String kind) {
    final key = kind == 'post_ride'
        ? 'postRide'
        : kind == 'customer_cancel'
            ? 'customerCancel'
            : 'driverCancel';
    final raw = config[key];
    return raw is Map<String, dynamic> ? raw : const {};
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _FeedbackSheet extends StatefulWidget {
  const _FeedbackSheet({
    required this.feedbackId,
    required this.rideId,
    required this.kind,
    required this.campaign,
  });

  final String feedbackId;
  final String rideId;
  final String kind;
  final Map<String, dynamic> campaign;

  @override
  State<_FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<_FeedbackSheet> {
  int _rating = 0;
  String _reasonId = '';
  final _comment = TextEditingController();
  var _busy = false;
  var _sent = false;

  FirebaseFunctions get _functions =>
      FirebaseFunctions.instanceFor(region: 'us-central1');

  @override
  void dispose() {
    if (!_sent) {
      unawaited(
        _functions.httpsCallable('dismissRideFeedback').call({
          'feedbackId': widget.feedbackId,
        }),
      );
    }
    _comment.dispose();
    super.dispose();
  }

  bool get _arabic =>
      Localizations.localeOf(context).languageCode.startsWith('ar');

  String _text(String arKey, String enKey, String fallbackAr, String fallbackEn) {
    final value = widget.campaign[_arabic ? arKey : enKey];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return _arabic ? fallbackAr : fallbackEn;
  }

  List<({String id, String label})> get _reasons {
    final raw = widget.campaign['reasons'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map)
          (
            id: '${item['id'] ?? ''}',
            label: _arabic
                ? '${item['labelAr'] ?? item['labelEn'] ?? ''}'
                : '${item['labelEn'] ?? item['labelAr'] ?? ''}',
          ),
    ].where((item) => item.id.isNotEmpty && item.label.isNotEmpty).toList();
  }

  Future<bool> _persistFeedback() async {
    final callable = _functions.httpsCallable(
      'submitRideFeedback',
      options: HttpsCallableOptions(timeout: Duration(seconds: 60)),
    );
    try {
      await callable.call({
        'feedbackId': widget.feedbackId,
        'rating': _rating,
        'reasonId': _reasonId,
        'comment': _comment.text,
      });
      return true;
    } catch (_) {
      if (widget.kind != 'post_ride' || _rating < 1) return false;
      final rideId = widget.rideId.trim().isNotEmpty
          ? widget.rideId.trim()
          : widget.feedbackId.replaceFirst(RegExp(r'_post_ride$'), '');
      final customerId = FirebaseAuth.instance.currentUser?.uid;
      if (rideId.isEmpty || customerId == null || !mounted) return false;
      final rideService = context.read<AppState>().rideService;
      await rideService.submitDriverRating(
            rideId: rideId,
            customerId: customerId,
            rating: _rating,
            feedback: _comment.text,
          );
      return true;
    }
  }

  Future<void> _submit() async {
    if (widget.kind == 'post_ride' && _rating < 1) return;
    setState(() => _busy = true);
    _sent = true;
    try {
      final saved = await _persistFeedback();
      if (!saved) _sent = false;
      if (mounted && saved) Navigator.of(context).pop();
    } catch (_) {
      _sent = false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _dismiss() async {
    setState(() => _busy = true);
    _sent = true;
    try {
      await _functions.httpsCallable('dismissRideFeedback').call({
        'feedbackId': widget.feedbackId,
      });
    } catch (_) {}
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final postRide = widget.kind == 'post_ride';
    final title = _text(
      'titleAr',
      'titleEn',
      postRide ? 'شكراً لاختيارك هلو تكتك' : 'لماذا ألغيت المشوار؟',
      postRide ? 'Thank you for choosing Hello TukTuk' : 'Why did you cancel?',
    );
    final body = _text(
      'bodyAr',
      'bodyEn',
      'شكراً لاختيارك هلو تكتك 💚 نتمنى كان مشوارك مريح. يهمنا رأيك حتى نطور خدمتنا ونقدم لك تجربة أفضل.',
      'Thank you for choosing Hello TukTuk. Your opinion helps us improve.',
    );
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(body),
              const SizedBox(height: 12),
              if (postRide)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(5, (index) {
                    final star = index + 1;
                    return IconButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() => _rating = star),
                      icon: Icon(
                        star <= _rating ? Icons.star : Icons.star_border,
                        color: const Color(0xFFE0A100),
                      ),
                    );
                  }),
                ),
              if (!postRide)
                for (final reason in _reasons)
                  ListTile(
                    leading: Icon(
                      _reasonId == reason.id
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                    ),
                    title: Text(reason.label),
                    onTap: _busy
                        ? null
                        : () => setState(() => _reasonId = reason.id),
                  ),
              TextField(
                controller: _comment,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: _arabic ? 'ملاحظة اختيارية' : 'Optional comment',
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _busy || (postRide && _rating < 1) ? null : _submit,
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(_arabic ? 'إرسال' : 'Send'),
              ),
              TextButton(
                onPressed: _busy ? null : _dismiss,
                child: Text(_arabic ? 'ليس الآن' : 'Not now'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
