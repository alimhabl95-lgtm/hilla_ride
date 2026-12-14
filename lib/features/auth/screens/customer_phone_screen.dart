import 'package:flutter/material.dart';
import 'package:hilla_ride/core/auth/phone_auth_credentials.dart';
import 'package:hilla_ride/core/auth/phone_digit_formatter.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/customer_account_lookup.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';
import 'package:hilla_ride/features/auth/screens/login_screen.dart';
import 'package:hilla_ride/features/auth/screens/signup_screen.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

/// Phone-first customer entry. A failed lookup never opens registration.
class CustomerPhoneScreen extends StatefulWidget {
  const CustomerPhoneScreen({super.key});

  @override
  State<CustomerPhoneScreen> createState() => _CustomerPhoneScreenState();
}

class _CustomerPhoneScreenState extends State<CustomerPhoneScreen> {
  final _phoneController = TextEditingController();
  var _loading = false;
  String? _message;

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    if (!PhoneAuthCredentials.isValidIraqiPhone(_phoneController.text)) {
      setState(() => _message = l10n.phoneNumberInvalid);
      return;
    }
    setState(() {
      _loading = true;
      _message = null;
    });
    final status = await context
        .read<AppState>()
        .authService
        .lookupCustomerAccount(_phoneController.text);
    if (!mounted) return;
    setState(() => _loading = false);
    final phone = PhoneAuthCredentials.normalizePhone(_phoneController.text);
    switch (status) {
      case CustomerAccountStatus.available:
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SignupScreen(
              selectedMode: UserRole.customer,
              initialPhone: phone,
              expressCustomer: true,
            ),
          ),
        );
      case CustomerAccountStatus.customer:
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => LoginScreen(
              selectedMode: UserRole.customer,
              initialPhone: phone,
              returningCustomer: true,
            ),
          ),
        );
      case CustomerAccountStatus.driverOnly:
        setState(() {
          _message = isAr
              ? 'هذا الرقم مسجل كحساب كابتن. استخدم زر حساب الكابتن.'
              : 'This number is a captain account. Use the captain button.';
        });
      case CustomerAccountStatus.unavailable:
        setState(() {
          _message = isAr
              ? 'تعذر التحقق من الرقم. تحقق من الاتصال ثم أعد المحاولة.'
              : 'The number could not be checked. Check your connection and try again.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    return Scaffold(
      backgroundColor: AppBrandAssets.brandSurface,
      appBar: AppBar(title: Text(isAr ? 'حساب الزبون' : 'Customer account')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
          children: [
            Text(
              isAr ? 'أدخل رقم هاتفك للمتابعة' : 'Enter your mobile number',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              inputFormatters: const [PhoneDigitFormatter()],
              decoration: InputDecoration(
                labelText: l10n.phoneHint,
                prefixIcon: const Icon(Icons.phone),
              ),
              onSubmitted: (_) => _continue(),
            ),
            if (_message != null) ...[
              const SizedBox(height: 12),
              Text(_message!, style: const TextStyle(color: Color(0xFFB45309))),
            ],
            const SizedBox(height: 20),
            AppPrimaryButton(
              label: isAr ? 'متابعة' : 'Continue',
              isLoading: _loading,
              onPressed: _continue,
            ),
          ],
        ),
      ),
    );
  }
}
