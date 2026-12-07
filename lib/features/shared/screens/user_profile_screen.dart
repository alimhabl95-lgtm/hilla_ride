import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';
import 'package:hilla_ride/core/models/tuk_tuk_color.dart';
import 'package:hilla_ride/features/shared/screens/edit_profile_screen.dart';
import 'package:hilla_ride/features/shared/screens/help_support_screen.dart';
import 'package:hilla_ride/features/shared/widgets/firebase_driver_photo_image.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

class UserProfileScreen extends StatelessWidget {
  const UserProfileScreen({super.key, required this.role});

  final UserRole role;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final authService = context.read<AppState>().authService;
    final driverService = context.read<AppState>().driverService;
    final uid = authService.currentUser?.uid;

    if (uid == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.myProfileTitle)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.myProfileTitle),
        actions: [
          IconButton(
            tooltip: l10n.editProfileButton,
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final user = await authService.getCurrentProfile();
              if (user == null || !context.mounted) return;
              DriverProfile? driver;
              if (role == UserRole.driver) {
                driver = await driverService.watchDriver(uid).first;
              }
              if (!context.mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => EditProfileScreen(
                    role: role,
                    user: user,
                    driver: driver,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: StreamBuilder<AppUser?>(
        stream: authService.watchCurrentProfile(),
        builder: (context, userSnapshot) {
          final user = userSnapshot.data;
          if (user == null) {
            return const Center(child: CircularProgressIndicator());
          }

          if (role == UserRole.driver) {
            return StreamBuilder<DriverProfile?>(
              stream: driverService.watchDriver(uid),
              builder: (context, driverSnapshot) {
                final driver = driverSnapshot.data;
                return _ProfileBody(
                  user: user,
                  driver: driver,
                  role: role,
                );
              },
            );
          }

          return _ProfileBody(user: user, role: role);
        },
      ),
    );
  }
}

class _ProfileBody extends StatelessWidget {
  const _ProfileBody({
    required this.user,
    required this.role,
    this.driver,
  });

  final AppUser user;
  final UserRole role;
  final DriverProfile? driver;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final registeredAt = user.createdAt;
    final registeredLabel = registeredAt == null
        ? '—'
        : DateFormat.yMMMd(l10n.localeName).add_jm().format(registeredAt);

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Center(
          child: _ProfileAvatar(user: user, driver: driver, role: role),
        ),
        const SizedBox(height: 24),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.accountInformation,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              _InfoRow(label: l10n.fullName, value: user.name),
              _InfoRow(label: l10n.phoneHint, value: user.phone),
              if (user.email != null && user.email!.isNotEmpty)
                _InfoRow(label: l10n.recoveryEmailLabel, value: user.email!),
              _InfoRow(
                label: l10n.accountTypeLabel,
                value: role == UserRole.driver
                    ? l10n.roleDriver
                    : l10n.roleCustomer,
              ),
              if (role == UserRole.customer) ...[
                _InfoRow(label: l10n.age, value: '${user.age}'),
                if (user.gender != null && user.gender!.isNotEmpty)
                  _InfoRow(label: l10n.gender, value: user.gender!),
              ],
              _InfoRow(label: l10n.registeredAt, value: registeredLabel),
            ],
          ),
        ),
        if (role == UserRole.driver && driver != null) ...[
          const SizedBox(height: 16),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.driverRegistration,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                _InfoRow(
                  label: l10n.vehicleType,
                  value: driver!.vehicleType,
                ),
                _InfoRow(
                  label: l10n.vehicleColor,
                  value: TukTukColors.label(
                    stored: driver!.vehicleColor,
                    note: driver!.vehicleColorNote,
                    isAr: l10n.localeName.startsWith('ar'),
                  ),
                ),
                _InfoRow(
                  label: l10n.vehiclePlate,
                  value: driver!.vehiclePlate,
                ),
                _InfoRow(
                  label: l10n.licenseNumber,
                  value: driver!.licenseNumber,
                ),
                _InfoRow(
                  label: l10n.statusLabel,
                  value: driver!.approvalStatus.name,
                ),
                _InfoRow(
                  label: l10n.completedRidesCount,
                  value: '${driver!.completedRidesCount}',
                ),
              ],
            ),
          ),
        ],
        if (role == UserRole.customer) ...[
          const SizedBox(height: 16),
          _ReferralCard(user: user),
        ],
        const SizedBox(height: 16),
        AppSecondaryButton(
          label: l10n.editProfileButton,
          icon: Icons.edit_outlined,
          onPressed: () async {
            final driverService = context.read<AppState>().driverService;
            var driverProfile = driver;
            if (role == UserRole.driver && driverProfile == null) {
              driverProfile =
                  await driverService.watchDriver(user.uid).first;
            }
            if (!context.mounted) return;
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => EditProfileScreen(
                  role: role,
                  user: user,
                  driver: driverProfile,
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        AppSecondaryButton(
          label: Localizations.localeOf(context).languageCode == 'ar'
              ? 'المساعدة والدعم'
              : 'Help & Support',
          icon: Icons.help_outline,
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const HelpSupportScreen(),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        AppSecondaryButton(
          label: l10n.deleteAccount,
          icon: Icons.delete_forever_outlined,
          destructive: true,
          onPressed: () => _confirmDeleteAccount(context),
        ),
      ],
    );
  }

  Future<void> _confirmDeleteAccount(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteAccount),
        content: Text(
          !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
              ? l10n.deleteAccountMessageIos
              : l10n.deleteAccountMessage,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.deleteAccountConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await context.read<AppState>().authService.deleteMyAccount();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.deleteAccountSuccess)),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.deleteAccountFailed)),
      );
    }
  }
}

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({
    required this.user,
    required this.role,
    this.driver,
  });

  final AppUser user;
  final UserRole role;
  final DriverProfile? driver;

  @override
  Widget build(BuildContext context) {
    if (role == UserRole.driver && driver != null) {
      return SizedBox(
        width: 84,
        height: 84,
        child: ClipOval(
          child: FirebaseDriverPhotoImage(
            driverId: driver!.uid,
            fileName: 'profile_photo.jpg',
            imageUrl: driver!.profilePhotoUrl,
          ),
        ),
      );
    }

    if (user.profilePhotoUrl.isNotEmpty) {
      return CircleAvatar(
        radius: 42,
        backgroundImage: NetworkImage(user.profilePhotoUrl),
      );
    }

    return CircleAvatar(
      radius: 42,
      child: Icon(
        role == UserRole.driver ? Icons.local_taxi : Icons.person,
        size: 42,
      ),
    );
  }
}

class _ReferralCard extends StatefulWidget {
  const _ReferralCard({required this.user});

  final AppUser user;

  @override
  State<_ReferralCard> createState() => _ReferralCardState();
}

class _ReferralCardState extends State<_ReferralCard> {
  String? _code;
  var _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final code = await context
          .read<AppState>()
          .referralService
          .ensureReferralCode(widget.user.uid);
      if (mounted) {
        setState(() {
          _code = code;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isAr ? 'برنامج الإحالة' : 'Referral program',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (_loading)
            const LinearProgressIndicator()
          else if (_code == null)
            Text(isAr ? 'تعذر تحميل الرمز' : 'Could not load code')
          else ...[
            _InfoRow(
              label: isAr ? 'رمزك' : 'Your code',
              value: _code!,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _code!));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          isAr ? 'تم نسخ الرمز' : 'Code copied',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy, size: 18),
                  label: Text(isAr ? 'نسخ' : 'Copy'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    final message = isAr
                        ? 'انضم إلى Hello TukTuk! استخدم رمز الإحالة $_code'
                        : 'Join Hello TukTuk! Use my referral code $_code';
                    Clipboard.setData(ClipboardData(text: message));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          isAr ? 'تم نسخ رسالة المشاركة' : 'Share message copied',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.share_outlined, size: 18),
                  label: Text(isAr ? 'مشاركة' : 'Share'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
        ],
      ),
    );
  }
}
