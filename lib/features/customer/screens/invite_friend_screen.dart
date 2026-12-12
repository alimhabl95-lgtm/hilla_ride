import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/referral_service.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

class InviteFriendScreen extends StatefulWidget {
  const InviteFriendScreen({super.key});

  static String title(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar'
      ? 'دعوة صديق'
      : 'Invite a Friend';

  @override
  State<InviteFriendScreen> createState() => _InviteFriendScreenState();
}

class _InviteFriendScreenState extends State<InviteFriendScreen> {
  static const _share = MethodChannel('hilla_ride/share');
  late Future<ReferralDashboard> _dashboard;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  String _text(String ar, String en) => _ar ? ar : en;

  @override
  void initState() {
    super.initState();
    _dashboard = context.read<AppState>().referralService.getDashboard();
  }

  Future<void> _refresh() async {
    final next = context.read<AppState>().referralService.getDashboard();
    setState(() => _dashboard = next);
    try {
      await next;
    } catch (_) {
      // FutureBuilder displays the error and a retry action.
    }
  }

  Future<void> _copy(String value, String message) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _shareInvite(String code) async {
    final message =
        '${_text('انضم إلى Hello TukTuk واستخدم رمز الإحالة $code عند التسجيل.', 'Join Hello TukTuk and use my referral code $code when you sign up.')}\n${ReferralService.downloadUrl}';
    try {
      await _share.invokeMethod<void>('shareText', message);
    } on PlatformException {
      if (mounted)
        await _copy(message, _text('تم نسخ الدعوة', 'Invitation copied'));
    } on MissingPluginException {
      if (mounted)
        await _copy(message, _text('تم نسخ الدعوة', 'Invitation copied'));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(InviteFriendScreen.title(context))),
    body: SafeArea(
      child: FutureBuilder<ReferralDashboard>(
        future: _dashboard,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data;
          if (snapshot.hasError || data == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _text(
                      'تعذر تحميل بيانات الإحالة',
                      'Could not load referrals',
                    ),
                  ),
                  TextButton(
                    onPressed: _refresh,
                    child: Text(_text('إعادة المحاولة', 'Retry')),
                  ),
                ],
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _text('رمز الإحالة الخاص بك', 'Your referral code'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (data.code.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        SelectableText(
                          data.code,
                          textDirection: TextDirection.ltr,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _copy(
                                data.code,
                                _text('تم نسخ الرمز', 'Code copied'),
                              ),
                              icon: const Icon(Icons.copy_outlined),
                              label: Text(_text('نسخ الرمز', 'Copy code')),
                            ),
                            FilledButton.icon(
                              onPressed: data.enabled
                                  ? () => _shareInvite(data.code)
                                  : null,
                              icon: const Icon(Icons.share_outlined),
                              label: Text(
                                _text('مشاركة الدعوة', 'Share invitation'),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (!data.enabled)
                        Text(
                          _text(
                            'دعوات الإحالة الجديدة غير متاحة حالياً.',
                            'New referrals are currently paused.',
                          ),
                        ),
                      TextButton.icon(
                        onPressed: () async {
                          final url = Uri.parse(ReferralService.downloadUrl);
                          if (!await launchUrl(url) && mounted) {
                            await _copy(
                              url.toString(),
                              _text('تم نسخ الرابط', 'Link copied'),
                            );
                          }
                        },
                        icon: const Icon(Icons.download_outlined),
                        label: Text(
                          _text('رابط تحميل التطبيق', 'App download link'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AppCard(
                  child: Column(
                    children: [
                      _count(
                        _text('الإحالات الناجحة', 'Successful referrals'),
                        data.successfulCount,
                      ),
                      _count(
                        _text('الإحالات المعلقة', 'Pending referrals'),
                        data.pendingCount,
                      ),
                      _count(
                        _text('إجمالي الإحالات', 'Total referrals'),
                        data.invitedCount,
                      ),
                      if (data.signupProgress case final progress?)
                        ListTile(
                          title: Text(
                            _text('تقدم إحالتك', 'Your signup reward progress'),
                          ),
                          trailing: Text(
                            '${progress.completed} / ${progress.required}',
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  _text('مكافآت الإحالة', 'Referral rewards'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (data.rewards.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(_text('لا توجد مكافآت بعد', 'No rewards yet')),
                  ),
                for (final reward in data.rewards) _rewardTile(reward),
              ],
            ),
          );
        },
      ),
    ),
  );

  Widget _count(String label, int value) => ListTile(
    dense: true,
    title: Text(label),
    trailing: Text(
      NumberFormat.decimalPattern(_ar ? 'ar' : 'en').format(value),
    ),
  );

  Widget _rewardTile(ReferralReward reward) {
    final locale = _ar ? 'ar' : 'en';
    final value = NumberFormat.decimalPattern(locale).format(reward.value);
    final type = reward.isFixed ? '$value ${_text('د.ع', 'IQD')}' : '$value%';
    final status = switch (reward.status) {
      ReferralRewardStatus.available => _text('متاحة', 'Available'),
      ReferralRewardStatus.reserved => _text('محجوزة', 'Reserved'),
      ReferralRewardStatus.redeemed => _text('مستخدمة', 'Used'),
      ReferralRewardStatus.expired => _text('منتهية', 'Expired'),
      ReferralRewardStatus.unknown => '—',
    };
    final expiry = reward.expiresAt;
    final date = expiry == null
        ? null
        : DateFormat.yMMMd(locale).format(expiry.toLocal());
    final used = reward.discountedRides - reward.remainingRides;
    final usable = reward.remainingRides - reward.reservedRides;
    return ListTile(
      leading: const Icon(Icons.local_offer_outlined),
      title: Text('$type · $status'),
      subtitle: Text(
        [
          if (reward.status == ReferralRewardStatus.available && usable > 0)
            _text('المشاوير المتاحة: $usable', 'Rides available: $usable'),
          if (used > 0) _text('المشاوير المستخدمة: $used', 'Rides used: $used'),
          if (reward.reservedRides > 0)
            _text(
              'المشاوير المحجوزة: ${reward.reservedRides}',
              'Rides reserved: ${reward.reservedRides}',
            ),
          if (reward.maxDiscountIqd > 0)
            _text(
              'حد الخصم: ${reward.maxDiscountIqd} د.ع',
              'Maximum discount: ${reward.maxDiscountIqd} IQD',
            ),
          if (date != null) _text('تنتهي في $date', 'Expires $date'),
        ].join('\n'),
      ),
    );
  }
}
