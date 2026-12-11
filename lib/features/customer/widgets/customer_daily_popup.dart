import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

bool shouldShowCustomerPopup({
  required bool enabled,
  required bool blocked,
  required bool hasImage,
  required String today,
  required String? seenDay,
  required DateTime nowUtc,
  DateTime? startUtc,
  DateTime? endUtc,
  required List<String> districtIds,
  required String districtId,
}) {
  if (!enabled || blocked || !hasImage) return false;
  if (startUtc != null && nowUtc.isBefore(startUtc.toUtc())) return false;
  if (endUtc != null && nowUtc.isAfter(endUtc.toUtc())) return false;
  if (districtIds.isNotEmpty && !districtIds.contains(districtId)) return false;
  return seenDay != today;
}

/// One promotional image per customer per Baghdad day.
class CustomerDailyPopup extends StatefulWidget {
  const CustomerDailyPopup({
    super.key,
    required this.userId,
    required this.districtId,
    required this.blocked,
  });

  final String userId;
  final String districtId;
  final bool blocked;

  @override
  State<CustomerDailyPopup> createState() => _CustomerDailyPopupState();
}

class _CustomerDailyPopupState extends State<CustomerDailyPopup> {
  bool _shown = false;
  bool _opening = false;

  @override
  void didUpdateWidget(CustomerDailyPopup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.blocked && oldWidget.blocked) _shown = false;
  }

  String _baghdadDay() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 3));
    return '${now.year}-${now.month}-${now.day}';
  }

  Future<void> _maybeShow(Map<String, dynamic> data) async {
    if (_shown || _opening || widget.blocked || !mounted) return;
    _opening = true;
    final imageUrl = '${data['imageUrl'] ?? ''}'.trim();
    final areas = data['districtIds'];
    final start = data['startAt'];
    final end = data['endAt'];
    final prefs = await SharedPreferences.getInstance();
    final key = 'customer_popup_${widget.userId}_${data['revision'] ?? 0}';
    final seen = prefs.getString(key);
    final show = shouldShowCustomerPopup(
      enabled: data['enabled'] == true,
      blocked: widget.blocked,
      hasImage: imageUrl.isNotEmpty,
      today: _baghdadDay(),
      seenDay: seen,
      nowUtc: DateTime.now().toUtc(),
      startUtc: start is Timestamp ? start.toDate() : null,
      endUtc: end is Timestamp ? end.toDate() : null,
      districtIds: areas is List ? areas.map((item) => '$item').toList() : const [],
      districtId: widget.districtId,
    );
    if (!show) {
      _opening = false;
      return;
    }
    _shown = true;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (context) => Dialog(
        child: Stack(
          children: [
            InkWell(
              onTap: () async {
                final link = '${data['linkUrl'] ?? ''}'.trim();
                if (link.isEmpty) return;
                final uri = Uri.tryParse(link);
                if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
              },
              child: Image.network(imageUrl, fit: BoxFit.contain),
            ),
            Positioned(
              top: 4,
              right: 4,
              child: Material(
                color: Colors.black87,
                shape: const CircleBorder(),
                child: IconButton(
                  tooltip: 'X',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await prefs.setString(key, _baghdadDay());
  }

  @override
  Widget build(BuildContext context) {
    if (widget.blocked || widget.userId.isEmpty) return const SizedBox.shrink();
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('config')
          .doc('customerPopup')
          .snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        if (data != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow(data));
        }
        return const SizedBox.shrink();
      },
    );
  }
}
