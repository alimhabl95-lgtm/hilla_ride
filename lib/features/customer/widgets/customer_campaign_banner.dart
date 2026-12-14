import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// One read of active campaigns. A rules or network failure hides the card
/// and leaves the existing rewards and ads in place.
class CustomerCampaignBanner extends StatefulWidget {
  const CustomerCampaignBanner({super.key});

  @override
  State<CustomerCampaignBanner> createState() => _CustomerCampaignBannerState();
}

class _CustomerCampaignBannerState extends State<CustomerCampaignBanner> {
  String? _text;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final master = await FirebaseFirestore.instance
          .collection('config')
          .doc('promotionalCampaigns')
          .get();
      if (master.data()?['enabled'] != true || !mounted) return;
      final snap = await FirebaseFirestore.instance
          .collection('promotionalCampaigns')
          .where('status', isEqualTo: 'active')
          .limit(3)
          .get();
      if (!mounted || snap.docs.isEmpty) return;
      final data = snap.docs.first.data();
      final name = '${data['name'] ?? ''}';
      final discount = (data['maxDiscountIqd'] as num?)?.toInt() ?? 0;
      final limit = (data['rideLimit'] as num?)?.toInt() ?? 0;
      final reserved = (data['reservedRides'] as num?)?.toInt() ?? 0;
      final completed = (data['completedRides'] as num?)?.toInt() ?? 0;
      final remaining = (limit - reserved - completed).clamp(0, limit);
      if (discount <= 0 || remaining <= 0) return;
      final description = '${data['descriptionAr'] ?? ''}'.trim();
      setState(() {
        _text = description.isNotEmpty
            ? description
            : '$name لغاية $discount دينار!\nاستفد من العرض لـ $remaining مشوار متبقٍ.';
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final text = _text;
    if (text == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF28A1A)),
      ),
      child: Text(text, textAlign: TextAlign.right),
    );
  }
}
