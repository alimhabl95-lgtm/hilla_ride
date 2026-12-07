import 'package:flutter/material.dart';

/// Predefined tuk-tuk colours. Stored on the driver profile as [key].
/// A custom colour uses the key `other` plus `vehicleColorNote`.
class TukTukColorOption {
  const TukTukColorOption({
    required this.key,
    required this.nameAr,
    required this.nameEn,
    required this.color,
  });

  final String key;
  final String nameAr;
  final String nameEn;
  final Color color;

  String label(bool isAr) => isAr ? nameAr : nameEn;
}

class TukTukColors {
  static const yellow = TukTukColorOption(
    key: 'yellow',
    nameAr: 'أصفر',
    nameEn: 'Yellow',
    color: Color(0xFFF2C14B),
  );
  static const green = TukTukColorOption(
    key: 'green',
    nameAr: 'أخضر',
    nameEn: 'Green',
    color: Color(0xFF2E7D32),
  );
  static const blue = TukTukColorOption(
    key: 'blue',
    nameAr: 'أزرق',
    nameEn: 'Blue',
    color: Color(0xFF1565C0),
  );
  static const red = TukTukColorOption(
    key: 'red',
    nameAr: 'أحمر',
    nameEn: 'Red',
    color: Color(0xFFC62828),
  );
  static const white = TukTukColorOption(
    key: 'white',
    nameAr: 'أبيض',
    nameEn: 'White',
    color: Color(0xFFF7F7F7),
  );
  static const black = TukTukColorOption(
    key: 'black',
    nameAr: 'أسود',
    nameEn: 'Black',
    color: Color(0xFF212121),
  );
  static const orange = TukTukColorOption(
    key: 'orange',
    nameAr: 'برتقالي',
    nameEn: 'Orange',
    color: Color(0xFFEF6C00),
  );
  static const silver = TukTukColorOption(
    key: 'silver',
    nameAr: 'فضي',
    nameEn: 'Silver',
    color: Color(0xFFB0BEC5),
  );
  static const other = TukTukColorOption(
    key: 'other',
    nameAr: 'أخرى',
    nameEn: 'Other',
    color: Color(0xFF9E9E9E),
  );

  static const options = <TukTukColorOption>[
    yellow,
    green,
    blue,
    red,
    white,
    black,
    orange,
    silver,
    other,
  ];

  static const _aliases = <String, String>{
    'yellow': 'yellow',
    'اصفر': 'yellow',
    'أصفر': 'yellow',
    'green': 'green',
    'اخضر': 'green',
    'أخضر': 'green',
    'blue': 'blue',
    'ازرق': 'blue',
    'أزرق': 'blue',
    'red': 'red',
    'احمر': 'red',
    'أحمر': 'red',
    'white': 'white',
    'ابيض': 'white',
    'أبيض': 'white',
    'black': 'black',
    'اسود': 'black',
    'أسود': 'black',
    'orange': 'orange',
    'برتقالي': 'orange',
    'silver': 'silver',
    'فضي': 'silver',
    'other': 'other',
    'اخرى': 'other',
    'أخرى': 'other',
  };

  static TukTukColorOption? optionFor(String stored) {
    final key = _aliases[stored.trim().toLowerCase()] ??
        _aliases[stored.trim()];
    if (key == null) return null;
    for (final option in options) {
      if (option.key == key) return option;
    }
    return null;
  }

  /// Splits a stored colour into a dropdown key and an Other note.
  static ({String key, String note}) split(String stored, String note) {
    final trimmed = stored.trim();
    final known = optionFor(trimmed);
    if (trimmed.isEmpty) return (key: '', note: '');
    if (known != null && known.key != 'other') {
      return (key: known.key, note: note.trim());
    }
    if (known?.key == 'other') {
      return (key: 'other', note: note.trim());
    }
    return (key: 'other', note: note.trim().isNotEmpty ? note.trim() : trimmed);
  }

  static String label({
    required String stored,
    required String note,
    required bool isAr,
  }) {
    final known = optionFor(stored);
    if (known == null) return stored.trim();
    if (known.key == 'other') {
      final custom = note.trim();
      if (custom.isNotEmpty && custom.toLowerCase() != 'other') return custom;
      return known.label(isAr);
    }
    return known.label(isAr);
  }

  static Color swatch(String stored) {
    return optionFor(stored)?.color ?? other.color;
  }
}
