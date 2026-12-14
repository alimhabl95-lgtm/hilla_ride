import 'package:flutter/material.dart';
import 'package:hilla_ride/core/auth/phone_auth_credentials.dart';
import 'package:hilla_ride/core/auth/phone_digit_formatter.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/features/admin/widgets/admin_ui_kit.dart';
import 'package:hilla_ride/features/auth/widgets/password_text_field.dart';
import 'package:provider/provider.dart';

/// Shared admin dialogs for password reset and phone changes.
/// Callables may be undeployed; failures surface as connection/unavailable errors.
class AdminAccountActions {
  AdminAccountActions._();

  static Future<void> resetPassword(
    BuildContext context, {
    required String userId,
    required String role,
    required String displayName,
  }) async {
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    final password = TextEditingController();
    final confirm = TextEditingController();
    final reason = TextEditingController();
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            isAr ? 'إعادة تعيين كلمة المرور' : 'Reset password',
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isAr
                      ? 'بعد التحقق من هوية $displayName، عيّن كلمة مرور جديدة. لن تُعرض كلمة المرور الحالية أبداً.'
                      : 'After verifying $displayName, set a new password. The current password is never shown.',
                ),
                const SizedBox(height: 12),
                PasswordTextField(
                  controller: password,
                  label: isAr ? 'كلمة المرور الجديدة' : 'New password',
                ),
                const SizedBox(height: 8),
                PasswordTextField(
                  controller: confirm,
                  label: isAr ? 'تأكيد كلمة المرور' : 'Confirm password',
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: reason,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: isAr ? 'سبب التحقق' : 'Verification reason',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(isAr ? 'إلغاء' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(isAr ? 'تعيين' : 'Set password'),
            ),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
      if (password.text.length < 6 || password.text != confirm.text) {
        AdminUi.snack(
          context,
          isAr
              ? 'كلمة المرور غير صالحة أو غير متطابقة'
              : 'Password invalid or does not match',
          error: true,
        );
        return;
      }
      if (reason.text.trim().length < 3) {
        AdminUi.snack(
          context,
          isAr ? 'أدخل سبب التحقق' : 'Enter a verification reason',
          error: true,
        );
        return;
      }
      final admin = context.read<AppState>().adminService;
      if (role == 'driver') {
        await admin.resetDriverPassword(
          driverId: userId,
          newPassword: password.text,
          confirmPassword: confirm.text,
          reason: reason.text.trim(),
        );
      } else {
        await admin.resetCustomerPassword(
          customerId: userId,
          newPassword: password.text,
          confirmPassword: confirm.text,
          reason: reason.text.trim(),
        );
      }
      if (context.mounted) {
        AdminUi.snack(
          context,
          isAr ? 'تم تعيين كلمة المرور' : 'Password updated',
        );
      }
    } catch (error) {
      if (context.mounted) {
        AdminUi.snack(
          context,
          isAr
              ? 'تعذر إعادة التعيين. تحقق من نشر الدالة والصلاحيات.'
              : 'Reset failed. Check function deploy and permissions.',
          error: true,
        );
      }
    } finally {
      password.dispose();
      confirm.dispose();
      reason.dispose();
    }
  }

  static Future<void> changePhone(
    BuildContext context, {
    required String userId,
    required String role,
    required String currentPhone,
  }) async {
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    final phone = TextEditingController(
      text: currentPhone.replaceAll(RegExp(r'\D'), ''),
    );
    final reason = TextEditingController();
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(isAr ? 'تغيير رقم الهاتف' : 'Change phone number'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isAr
                      ? 'سيبقى نفس الحساب والرصيد والسجل. تحقق من ملكية الرقم الجديد قبل الحفظ.'
                      : 'The same account, balance, and history are kept. Verify ownership of the new number before saving.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phone,
                  keyboardType: TextInputType.phone,
                  inputFormatters: const [PhoneDigitFormatter()],
                  decoration: InputDecoration(
                    labelText: isAr ? 'الرقم الجديد' : 'New phone',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: reason,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: isAr ? 'سبب التغيير' : 'Reason',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(isAr ? 'إلغاء' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(isAr ? 'حفظ' : 'Save'),
            ),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
      if (!PhoneAuthCredentials.isValidIraqiPhone(phone.text)) {
        AdminUi.snack(
          context,
          isAr ? 'رقم عراقي غير صالح' : 'Invalid Iraqi phone',
          error: true,
        );
        return;
      }
      if (reason.text.trim().length < 3) {
        AdminUi.snack(
          context,
          isAr ? 'أدخل سبب التغيير' : 'Enter a reason',
          error: true,
        );
        return;
      }
      await context.read<AppState>().adminService.updateUserPhone(
            userId: userId,
            role: role,
            newPhone: phone.text,
            reason: reason.text.trim(),
          ); // role is optional metadata for audit/deployed callable
      if (context.mounted) {
        AdminUi.snack(
          context,
          isAr ? 'تم تحديث الرقم' : 'Phone updated',
        );
      }
    } catch (error) {
      if (context.mounted) {
        AdminUi.snack(
          context,
          isAr
              ? 'تعذر تحديث الرقم. تحقق من نشر الدالة وعدم تكرار الرقم.'
              : 'Phone update failed. Check deploy and duplicates.',
          error: true,
        );
      }
    } finally {
      phone.dispose();
      reason.dispose();
    }
  }
}
