import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/theme/customer_palette.dart';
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
/// Shown above the home content and never over the booking button.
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
  String? _imageUrl;
  String _link = '';
  String _seenKey = '';
  var _checking = false;

  @override
  void didUpdateWidget(CustomerDailyPopup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.blocked && _imageUrl != null) {
      setState(() => _imageUrl = null);
    }
  }

  String _baghdadDay() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 3));
    return '${now.year}-${now.month}-${now.day}';
  }

  Future<void> _maybeShow(Map<String, dynamic> data) async {
    if (_checking || widget.blocked || !mounted || _imageUrl != null) return;
    _checking = true;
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
    _checking = false;
    if (!show || !mounted || widget.blocked) return;
    setState(() {
      _imageUrl = imageUrl;
      _link = '${data['linkUrl'] ?? ''}'.trim();
      _seenKey = key;
    });
  }

  Future<void> _close() async {
    final key = _seenKey;
    if (key.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, _baghdadDay());
    }
    if (mounted) setState(() => _imageUrl = null);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.blocked || widget.userId.isEmpty) return const SizedBox.shrink();
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('config').doc('customerPopup').snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        if (data != null && _imageUrl == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow(data));
        }
        final imageUrl = _imageUrl;
        if (imageUrl == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Material(
            color: CustomerPalette.card,
            elevation: 3,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                InkWell(
                  onTap: () async {
                    final uri = Uri.tryParse(_link);
                    if (uri != null) {
                      await launchUrl(uri, mode: LaunchMode.externalApplication);
                    }
                  },
                  child: Image.network(
                    imageUrl,
                    height: 160,
                    width: double.infinity,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
                PositionedDirectional(
                  top: 4,
                  end: 4,
                  child: Material(
                    color: CustomerPalette.navy,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _close,
                      child: const SizedBox(
                        width: 48,
                        height: 48,
                        child: Icon(Icons.close, color: Colors.white, size: 22),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
