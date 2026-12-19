class AdminBookingFailureFormat {
  static String primaryCode(Map<String, dynamic> data) {
    final errorCode = '${data['errorCode'] ?? ''}'.trim();
    if (errorCode.isNotEmpty) return errorCode;
    return '${data['reason'] ?? ''}'.trim();
  }

  static String title({required Map<String, dynamic> data, required bool isAr}) {
    final code = primaryCode(data);
    final line = code.split('\n').first.trim();
    return _labelForCode(line.isEmpty ? code : line, isAr);
  }

  static String fullReason(Map<String, dynamic> data) {
    final parts = <String>[];
    final errorCode = '${data['errorCode'] ?? ''}'.trim();
    final reason = '${data['reason'] ?? ''}'.trim();
    if (errorCode.isNotEmpty) parts.add(errorCode);
    if (reason.isNotEmpty && reason != errorCode) parts.add(reason);
    return parts.join('\n\n');
  }

  static String _labelForCode(String code, bool isAr) {
    if (code.contains('outside_area')) {
      return isAr ? 'خارج منطقة الخدمة' : 'Outside the service area';
    }
    if (code.contains('invalid_distance')) {
      return isAr ? 'مسافة طريق غير صالحة' : 'Invalid road distance';
    }
    if (code.contains('out_of_service')) {
      return isAr ? 'تجاوز الحد الأقصى للمسافة' : 'Over maximum trip distance';
    }
    if (code.contains('location_required') || code.contains('location_stale')) {
      return isAr ? 'الموقع مطلوب أو قديم' : 'Location required or stale';
    }
    if (code.contains('location_inaccurate')) {
      return isAr ? 'دقة الموقع غير كافية' : 'Location is not accurate enough';
    }
    if (code.contains('area_inactive') || code.contains('area_mismatch')) {
      return isAr ? 'المنطقة غير مطابقة' : 'Service area mismatch';
    }
    if (code.contains('duplicate_request')) {
      return isAr ? 'طلب مكرر' : 'Duplicate request';
    }
    if (code.contains('network connection was lost') ||
        code.contains('unavailable')) {
      return isAr ? 'انقطع الاتصال' : 'Connection lost';
    }
    if (code.contains('active_ride_exists')) {
      return isAr ? 'يوجد مشوار جارٍ' : 'An active ride already exists';
    }
    if (code.isEmpty) {
      return isAr ? 'فشل غير مصنف' : 'Unclassified failure';
    }
    if (code.length <= 120) return code;
    return '${code.substring(0, 120)}…';
  }
}