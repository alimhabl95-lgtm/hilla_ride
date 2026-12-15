import 'package:flutter/widgets.dart';

class AdminWebCredentialsController {
  String phone = '';
  String password = '';
}

class AdminWebCredentials extends StatelessWidget {
  const AdminWebCredentials({super.key, required this.controller});

  static const supported = false;

  final AdminWebCredentialsController controller;

  static void listenNativeLogin(
    void Function(String phone, String password) onSubmit,
  ) {}

  static void showNativeOverlay() {}

  static void hideNativeOverlay() {}

  static void showNativeError(String message) {}

  static void finishNativeLogin() {}

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
