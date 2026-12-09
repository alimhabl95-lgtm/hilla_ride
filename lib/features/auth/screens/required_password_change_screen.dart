import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/auth/auth_error_messages.dart';
import 'package:hilla_ride/core/auth/phone_auth_credentials.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';
import 'package:hilla_ride/features/auth/widgets/password_text_field.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

/// Shown once, before the driver home, when an administrator created the account.
class RequiredPasswordChangeScreen extends StatefulWidget {
  const RequiredPasswordChangeScreen({super.key});

  @override
  State<RequiredPasswordChangeScreen> createState() =>
      _RequiredPasswordChangeScreenState();
}

class _RequiredPasswordChangeScreenState extends State<RequiredPasswordChangeScreen> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  var _saving = false;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    if (!PhoneAuthCredentials.isValidPassword(_password.text)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.passwordMinLength)),
      );
      return;
    }
    if (_password.text != _confirm.text) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'كلمتا المرور غير متطابقتين' : 'The passwords do not match',
          ),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    final auth = context.read<AppState>().authService;
    try {
      await auth.completeRequiredPasswordChange(_password.text);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: Text(isAr ? 'تم تغيير كلمة المرور' : 'Password updated'),
          content: Text(
            isAr
                ? 'سجّل الدخول الآن بكلمة المرور الجديدة.'
                : 'Sign in now with your new password.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(l10n.loginButton),
            ),
          ],
        ),
      );
      await auth.signOut();
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      showAuthErrorSnackBar(context, error);
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      showFunctionsErrorSnackBar(context, error);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'تعذر تغيير كلمة المرور' : 'Could not change the password',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: AppBrandAssets.brandSurface,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isAr ? 'تغيير كلمة المرور' : 'Change your password',
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppBrandAssets.brandNavy,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                isAr
                    ? 'هذه أول مرة تدخل فيها. اختر كلمة مرور جديدة قبل استخدام التطبيق.'
                    : 'This is your first sign-in. Choose a new password before using the app.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppBrandAssets.brandMuted,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 28),
              PasswordTextField(
                controller: _password,
                label: isAr ? 'كلمة المرور الجديدة' : 'New password',
              ),
              const SizedBox(height: 8),
              Text(l10n.passwordMinLength, style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
              PasswordTextField(
                controller: _confirm,
                label: isAr ? 'تأكيد كلمة المرور' : 'Confirm password',
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 24),
              AppPrimaryButton(
                label: isAr ? 'حفظ كلمة المرور' : 'Save password',
                onPressed: _save,
                isLoading: _saving,
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _saving
                    ? null
                    : () => context.read<AppState>().authService.signOut(),
                child: Text(isAr ? 'تسجيل الخروج' : 'Sign out'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
