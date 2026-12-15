import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

@JS('__hillaPhone')
external String? get _jsPhone;

@JS('__hillaPassword')
external String? get _jsPassword;

@JS('__hillaLoginReady')
external set _jsLoginReady(bool value);

@JS('__hillaPendingLogin')
external bool? get _jsPendingLogin;

@JS('__hillaPendingLogin')
external set _jsPendingLogin(bool value);

class AdminWebCredentialsController {
  String phone = '';
  String password = '';
}

/// Real DOM fields so iPhone Safari can type a phone and password.
class AdminWebCredentials extends StatefulWidget {
  const AdminWebCredentials({super.key, required this.controller});

  static const supported = true;

  static bool _listening = false;
  static void Function(String phone, String password)? _onSubmit;

  static void listenNativeLogin(
    void Function(String phone, String password) onSubmit,
  ) {
    _onSubmit = onSubmit;
    _jsLoginReady = true;
    if (!_listening) {
      _listening = true;
      web.window.addEventListener(
        'hilla-admin-login',
        ((web.Event _) {
          _onSubmit?.call(_jsPhone ?? '', _jsPassword ?? '');
        }).toJS,
      );
    }
    if (_jsPendingLogin == true) {
      _jsPendingLogin = false;
      onSubmit(_jsPhone ?? '', _jsPassword ?? '');
    }
  }

  static web.HTMLElement? _overlay() {
    final el = web.document.getElementById('hilla-safari-login');
    if (el == null) return null;
    return el as web.HTMLElement;
  }

  static void showNativeOverlay() {
    final el = _overlay();
    if (el != null) {
      el.style.display = 'flex';
    }
  }

  static void hideNativeOverlay() {
    final el = _overlay();
    if (el != null) {
      el.style.display = 'none';
    }
  }

  static void showNativeError(String message) {
    final el = web.document.getElementById('hilla-login-error');
    if (el != null) {
      el.textContent = message;
    }
    finishNativeLogin();
  }

  static void finishNativeLogin() {
    web.window.dispatchEvent(web.Event('hilla-admin-login-done'));
  }

  final AdminWebCredentialsController controller;

  @override
  State<AdminWebCredentials> createState() => _AdminWebCredentialsState();
}

class _AdminWebCredentialsState extends State<AdminWebCredentials> {
  late final String _viewType;
  late final web.HTMLInputElement _phone;
  late final web.HTMLInputElement _password;

  @override
  void initState() {
    super.initState();
    _viewType = 'hilla-admin-login-${identityHashCode(this)}';
    _phone = _field(
      type: 'tel',
      autocomplete: 'username',
      placeholder: '7701234567',
      inputMode: 'numeric',
    );
    _password = _field(
      type: 'password',
      autocomplete: 'current-password',
      placeholder: '',
      inputMode: 'text',
    );
    _phone.oninput = ((web.Event _) {
      widget.controller.phone = _phone.value;
    }).toJS;
    _password.oninput = ((web.Event _) {
      widget.controller.password = _password.value;
    }).toJS;
    final root = web.HTMLDivElement()
      ..dir = 'rtl'
      ..style.cssText =
          'display:flex;flex-direction:column;gap:12px;width:100%;';
    root.append(_label('رقم الهاتف', _phone));
    root.append(_label('كلمة المرور', _password));
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (_) => root);
  }

  web.HTMLInputElement _field({
    required String type,
    required String autocomplete,
    required String placeholder,
    required String inputMode,
  }) {
    return web.HTMLInputElement()
      ..type = type
      ..autocomplete = autocomplete
      ..placeholder = placeholder
      ..dir = 'ltr'
      ..spellcheck = false
      ..style.cssText =
          'width:100%;box-sizing:border-box;font-size:16px;line-height:1.4;'
          'padding:14px 12px;border:1px solid #D0D5DD;border-radius:12px;'
          'background:#fff;-webkit-appearance:none;appearance:none;'
      ..setAttribute('inputmode', inputMode)
      ..setAttribute('autocapitalize', 'off')
      ..setAttribute('autocorrect', 'off');
  }

  web.HTMLElement _label(String text, web.HTMLInputElement input) {
    final wrap = web.HTMLLabelElement()
      ..style.cssText =
          'display:flex;flex-direction:column;gap:6px;font-size:13px;color:#475467;';
    wrap.append(web.HTMLSpanElement()..textContent = text);
    wrap.append(input);
    return wrap;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 168,
      child: HtmlElementView(viewType: _viewType),
    );
  }
}
