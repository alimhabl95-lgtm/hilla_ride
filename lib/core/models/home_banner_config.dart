import 'package:flutter/material.dart';

/// Home-screen banner copy and colours. Stored in `config/homeBanners`
/// so admin can change them without a new app release.
class HomeBannerSide {
  const HomeBannerSide({
    required this.brandAr,
    required this.brandEn,
    required this.titleAr,
    required this.titleEn,
    required this.bodyAr,
    required this.bodyEn,
    required this.background,
    required this.accent,
    required this.text,
    this.backgroundEnd,
    this.imageUrl = '',
  });

  final String brandAr;
  final String brandEn;
  final String titleAr;
  final String titleEn;
  final String bodyAr;
  final String bodyEn;
  final Color background;
  final Color accent;
  final Color text;
  final Color? backgroundEnd;
  final String imageUrl;

  String brand(bool isAr) => _pick(isAr, brandAr, brandEn);
  String title(bool isAr) => _pick(isAr, titleAr, titleEn);
  String body(bool isAr) => _pick(isAr, bodyAr, bodyEn);

  static HomeBannerSide customerDefault() {
    return const HomeBannerSide(
      brandAr: 'مكافآت هلو',
      brandEn: 'Hello Rewards',
      titleAr: 'أهلاً بك في هلو تك تك',
      titleEn: 'Welcome to Hello Tuk-Tuk',
      bodyAr: 'العروض والمكافآت تظهر هنا فور نشرها من الإدارة.',
      bodyEn: 'Offers and rewards appear here as soon as admin publishes them.',
      background: Color(0xFF0E8C7B),
      accent: Color(0xFFF2C14B),
      text: Color(0xFFFFFFFF),
    );
  }

  static HomeBannerSide driverDefault() {
    return const HomeBannerSide(
      brandAr: 'مكافآت السائق',
      brandEn: 'Driver rewards',
      titleAr: 'أهلاً بك، السائق',
      titleEn: 'Welcome, driver',
      bodyAr: 'عروض السائقين والتنبيهات تظهر هنا فور نشرها.',
      bodyEn: 'Driver offers and notices appear here as soon as they are published.',
      background: Color(0xFF10243F),
      backgroundEnd: Color(0xFF1E3A5F),
      accent: Color(0xFFF2C14B),
      text: Color(0xFFFFFFFF),
    );
  }

  factory HomeBannerSide.fromMap(
    Map<String, dynamic>? raw,
    HomeBannerSide fallback,
  ) {
    if (raw == null) return fallback;
    return HomeBannerSide(
      brandAr: _text(raw['brandAr'], fallback.brandAr),
      brandEn: _text(raw['brandEn'], fallback.brandEn),
      titleAr: _text(raw['titleAr'], fallback.titleAr),
      titleEn: _text(raw['titleEn'], fallback.titleEn),
      bodyAr: _text(raw['bodyAr'], fallback.bodyAr),
      bodyEn: _text(raw['bodyEn'], fallback.bodyEn),
      background: _color(raw['backgroundColor'], fallback.background),
      backgroundEnd: _colorOrNull(raw['backgroundEndColor']) ?? fallback.backgroundEnd,
      accent: _color(raw['accentColor'], fallback.accent),
      text: _color(raw['textColor'], fallback.text),
      imageUrl: _text(raw['imageUrl'], ''),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'brandAr': brandAr,
      'brandEn': brandEn,
      'titleAr': titleAr,
      'titleEn': titleEn,
      'bodyAr': bodyAr,
      'bodyEn': bodyEn,
      'backgroundColor': _hex(background),
      if (backgroundEnd != null) 'backgroundEndColor': _hex(backgroundEnd!),
      'accentColor': _hex(accent),
      'textColor': _hex(text),
      'imageUrl': imageUrl,
    };
  }

  static String _pick(bool isAr, String ar, String en) {
    final preferred = isAr ? ar : en;
    final other = isAr ? en : ar;
    if (preferred.trim().isNotEmpty) return preferred.trim();
    return other.trim();
  }
}

class HomeBannerConfig {
  const HomeBannerConfig({required this.customer, required this.driver});

  final HomeBannerSide customer;
  final HomeBannerSide driver;

  static HomeBannerConfig defaults() {
    return HomeBannerConfig(
      customer: HomeBannerSide.customerDefault(),
      driver: HomeBannerSide.driverDefault(),
    );
  }

  factory HomeBannerConfig.fromMap(Map<String, dynamic>? data) {
    final base = HomeBannerConfig.defaults();
    if (data == null) return base;
    return HomeBannerConfig(
      customer: HomeBannerSide.fromMap(_asMap(data['customer']), base.customer),
      driver: HomeBannerSide.fromMap(_asMap(data['driver']), base.driver),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'customer': customer.toMap(),
      'driver': driver.toMap(),
    };
  }
}

Map<String, dynamic>? _asMap(Object? raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) return Map<String, dynamic>.from(raw);
  return null;
}

String _text(Object? raw, String fallback) {
  final value = '$raw'.trim();
  if (value.isEmpty || value == 'null') return fallback;
  return value;
}

Color _color(Object? raw, Color fallback) {
  return _colorOrNull(raw) ?? fallback;
}

Color? _colorOrNull(Object? raw) {
  final text = '$raw'.trim().replaceFirst('#', '');
  if (!RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(text)) return null;
  return Color(int.parse('FF$text', radix: 16));
}

String _hex(Color color) {
  final rgb = color.toARGB32() & 0xFFFFFF;
  return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}
