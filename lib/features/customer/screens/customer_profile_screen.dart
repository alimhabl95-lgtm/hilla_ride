import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/auth/app_logout.dart';
import 'package:hilla_ride/core/widgets/arabic_text_field.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

/// Shown only when a signed-in customer is missing a display name.
class CustomerProfileScreen extends StatefulWidget {
  const CustomerProfileScreen({super.key});

  @override
  State<CustomerProfileScreen> createState() => _CustomerProfileScreenState();
}

class _CustomerProfileScreenState extends State<CustomerProfileScreen> {
  final _nameController = TextEditingController();
  var _isSaving = false;
  var _hydratedUid = '';

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى إدخال الاسم')),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      await context.read<AppState>().authService.saveUserProfile(
            role: UserRole.customer,
            name: name,
            age: 0,
          );
    } on FirebaseException catch (error) {
      if (!mounted) return;
      final message = error.code == 'permission-denied'
          ? 'Firestore blocked the save. Open Firebase Console → Firestore → Rules, paste the rules from firestore.rules in your project, then click Publish.'
          : error.message ?? 'Could not save profile';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 8)),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return StreamBuilder<AppUser?>(
      stream: context.read<AppState>().authService.watchCurrentProfile(),
      builder: (context, snapshot) {
        final profile = snapshot.data;
        if (profile == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (profile.isProfileComplete) {
          return const SizedBox.shrink();
        }
        if (_hydratedUid != profile.uid) {
          _hydratedUid = profile.uid;
          _nameController.text = profile.name.trim();
        }

        return Scaffold(
          appBar: AppBar(
            title: Text(l10n.customerProfileTitle),
            actions: [
              TextButton(
                onPressed: _isSaving ? null : () => logoutFromApp(context),
                child: Text(l10n.logout),
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.localeName.startsWith('ar')
                      ? 'أدخل اسمك للمتابعة'
                      : 'Enter your name to continue',
                ),
                const SizedBox(height: 16),
                ArabicTextField(
                  controller: _nameController,
                  decoration: InputDecoration(labelText: l10n.fullName),
                ),
                const Spacer(),
                AppPrimaryButton(
                  label: l10n.save,
                  onPressed: _save,
                  isLoading: _isSaving,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}