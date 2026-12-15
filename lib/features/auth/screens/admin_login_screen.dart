import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/auth/auth_error_messages.dart';
import 'package:hilla_ride/core/auth/phone_auth_credentials.dart';
import 'package:hilla_ride/core/config/firebase_config.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/auth/screens/assistant_register_screen.dart';
import 'package:hilla_ride/features/auth/widgets/admin_web_credentials.dart';
import 'package:hilla_ride/features/auth/widgets/password_text_field.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _webCredentials = AdminWebCredentialsController();
  var _loginAsAssistant = false;
  var _isLoading = false;

  static final _emailRegExp = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  @override
  void initState() {
    super.initState();
    AdminWebCredentials.showNativeOverlay();
    AdminWebCredentials.listenNativeLogin((phone, password) {
      _webCredentials.phone = phone;
      _webCredentials.password = password;
      _login();
    });
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  String get _phoneRaw {
    if (!_loginAsAssistant && AdminWebCredentials.supported) {
      return _webCredentials.phone;
    }
    return _phoneController.text;
  }

  String get _passwordRaw {
    if (!_loginAsAssistant && AdminWebCredentials.supported) {
      return _webCredentials.password;
    }
    return _passwordController.text;
  }

  void _fail(String message) {
    AdminWebCredentials.showNativeError(message);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _login() async {
    final l10n = AppLocalizations.of(context)!;
    final auth = context.read<AppState>().authService;

    setState(() => _isLoading = true);
    try {
      if (_loginAsAssistant) {
        final email = _emailController.text.trim();
        if (!_emailRegExp.hasMatch(email)) {
          _fail(l10n.assistantFormInvalid);
          return;
        }
        await auth.signInWithEmailPassword(
          email: email,
          password: _passwordController.text,
        );
      } else {
        if (!PhoneAuthCredentials.isValidIraqiPhone(_phoneRaw)) {
          _fail(l10n.phoneNumberInvalid);
          return;
        }
        await auth.signInWithPhonePassword(
          phoneRaw: _phoneRaw,
          password: _passwordRaw,
        );
      }
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      _fail(authErrorMessage(error, l10n));
    } catch (_) {
      if (!mounted) return;
      _fail(l10n.loginFailed);
    } finally {
      AdminWebCredentials.finishNativeLogin();
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 32),
              Text(
                l10n.adminPanelTitle,
                style: Theme.of(context).textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              if (FirebaseConfig.useStaging) ...[
                const SizedBox(height: 8),
                const Text(
                  'لوحة الإدارة التجريبية · بناء 209 · ليست بيانات الإنتاج',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AdminChrome.teal,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              SegmentedButton<bool>(
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return AdminChrome.sidebarAccent;
                    }
                    return Colors.white;
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return const Color(0xFF101828);
                    }
                    return AdminChrome.muted;
                  }),
                ),
                segments: [
                  ButtonSegment(value: false, label: Text(l10n.roleManager)),
                  ButtonSegment(value: true, label: Text(l10n.roleAssistant)),
                ],
                selected: {_loginAsAssistant},
                onSelectionChanged: (selection) {
                  setState(() => _loginAsAssistant = selection.first);
                },
              ),
              const SizedBox(height: 24),
              if (_loginAsAssistant)
                TextField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: const TextStyle(fontSize: 16),
                  decoration: InputDecoration(
                    labelText: l10n.emailLabel,
                    prefixIcon: const Icon(Icons.email_outlined),
                    hintText: 'assistant@example.com',
                  ),
                )
              else if (AdminWebCredentials.supported)
                AdminWebCredentials(controller: _webCredentials)
              else ...[
                TextField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: const TextStyle(fontSize: 16),
                  decoration: InputDecoration(
                    labelText: l10n.phoneHint,
                    prefixIcon: const Icon(Icons.phone),
                    hintText: '7701234567',
                  ),
                ),
                const SizedBox(height: 12),
                PasswordTextField(
                  controller: _passwordController,
                  label: l10n.passwordLabel,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _login(),
                ),
              ],
              if (_loginAsAssistant) ...[
                const SizedBox(height: 12),
                PasswordTextField(
                  controller: _passwordController,
                  label: l10n.passwordLabel,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _login(),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _isLoading ? null : _login,
                child: _isLoading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.loginButton),
              ),
              if (_loginAsAssistant) ...[
                const SizedBox(height: 12),
                Text(
                  l10n.assistantLoginHint,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _isLoading
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const AssistantRegisterScreen(),
                            ),
                          ),
                  icon: const Icon(Icons.person_add_alt_1_outlined),
                  label: Text(l10n.assistantRegisterButton),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
