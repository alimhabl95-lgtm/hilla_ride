class CommercialAd {
  const CommercialAd({
    required this.id,
    required this.titleAr,
    required this.titleEn,
    required this.advertiserName,
    this.descriptionAr = '',
    this.descriptionEn = '',
    required this.imageUrl,
    this.imagePath = '',
    this.allCustomers = false,
    this.governorateIds = const [],
    this.districtIds = const [],
    this.areaIds = const [],
    this.startsAt,
    this.endsAt,
    this.dailyStartMinute = 0,
    this.dailyEndMinute = 1440,
    this.maxImpressionsPerDay = 1,
    this.placement = 'both',
    this.bannerSize = 'small',
    this.bannerCustomHeight = 75,
    this.bannerFit = 'contain',
    this.popupSize = 'small',
    this.popupCustomHeight = 75,
    this.popupFit = 'contain',
    this.allActiveAreas = false,
    this.linkType = 'none',
    this.linkValue = '',
    this.status = 'paused',
    this.impressions = 0,
    this.uniqueViewers = 0,
    this.clicks = 0,
    this.dismissals = 0,
    this.updatedAt,
  });

  final String id;
  final String titleAr;
  final String titleEn;
  final String advertiserName;
  final String descriptionAr;
  final String descriptionEn;
  final String imageUrl;
  final String imagePath;
  final bool allCustomers;
  final List<String> governorateIds;
  final List<String> districtIds;
  final List<String> areaIds;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final int dailyStartMinute;
  final int dailyEndMinute;
  final int maxImpressionsPerDay;
  final String placement;
  final String bannerSize;
  final int bannerCustomHeight;
  final String bannerFit;
  final String popupSize;
  final int popupCustomHeight;
  final String popupFit;
  final bool allActiveAreas;
  final String linkType;
  final String linkValue;
  final String status;
  final int impressions;
  final int uniqueViewers;
  final int clicks;
  final int dismissals;
  final DateTime? updatedAt;

  bool get isActive => status == 'active';
  bool get showsPopup => placement == 'popup' || placement == 'both';
  bool get showsBanner => placement == 'banner' || placement == 'both';

  String get presentationKey =>
      '$imageUrl|$titleAr|$titleEn|$descriptionAr|$descriptionEn|$advertiserName|$status|$bannerSize|$bannerCustomHeight|$bannerFit|$popupSize|$popupCustomHeight|$popupFit';

  static String _size(Object? value) {
    final size = '$value';
    if (size == 'medium' || size == 'large' || size == 'custom') return size;
    return 'small';
  }

  static String _fit(Object? value) => '$value' == 'cover' ? 'cover' : 'contain';

  String title({required bool isAr}) {
    final arabic = titleAr.trim();
    final english = titleEn.trim();
    if (isAr) return arabic.isNotEmpty ? arabic : english;
    return english.isNotEmpty ? english : arabic;
  }

  String description({required bool isAr}) {
    final arabic = descriptionAr.trim();
    final english = descriptionEn.trim();
    if (isAr) return arabic.isNotEmpty ? arabic : english;
    return english.isNotEmpty ? english : arabic;
  }

  factory CommercialAd.fromMap(String id, Map<String, dynamic> data) {
    DateTime? time(Object? value) {
      if (value == null) return null;
      if (value is DateTime) return value;
      final millis = value is int ? value : int.tryParse('$value');
      if (millis != null && millis > 0) return DateTime.fromMillisecondsSinceEpoch(millis);
      try {
        final parsed = (value as dynamic).toDate();
        if (parsed is DateTime) return parsed;
      } catch (_) {}
      return null;
    }

    List<String> strings(Object? value) {
      if (value is! List) return const [];
      return [for (final item in value) '$item'.trim()].where((item) => item.isNotEmpty).toList();
    }

    int number(Object? value, int fallback) {
      if (value is num) return value.toInt();
      return int.tryParse('$value') ?? fallback;
    }

    return CommercialAd(
      id: id,
      titleAr: '${data['titleAr'] ?? ''}',
      titleEn: '${data['titleEn'] ?? ''}',
      advertiserName: '${data['advertiserName'] ?? ''}',
      descriptionAr: '${data['descriptionAr'] ?? ''}',
      descriptionEn: '${data['descriptionEn'] ?? ''}',
      imageUrl: '${data['imageUrl'] ?? ''}'.trim(),
      imagePath: '${data['imagePath'] ?? ''}'.trim(),
      allCustomers: data['allCustomers'] == true,
      governorateIds: strings(data['governorateIds']),
      districtIds: strings(data['districtIds']),
      areaIds: strings(data['areaIds']),
      startsAt: time(data['startsAt']),
      endsAt: time(data['endsAt']),
      dailyStartMinute: number(data['dailyStartMinute'], 0),
      dailyEndMinute: number(data['dailyEndMinute'], 1440),
      maxImpressionsPerDay: number(data['maxImpressionsPerDay'], 1),
      placement: '${data['placement'] ?? 'both'}',
      bannerSize: _size(data['bannerSize']),
      bannerCustomHeight: number(data['bannerCustomHeight'], 75),
      bannerFit: _fit(data['bannerFit']),
      popupSize: _size(data['popupSize']),
      popupCustomHeight: number(data['popupCustomHeight'], 75),
      popupFit: _fit(data['popupFit']),
      allActiveAreas: data['allActiveAreas'] == true,
      linkType: '${data['linkType'] ?? 'none'}',
      linkValue: '${data['linkValue'] ?? ''}'.trim(),
      status: '${data['status'] ?? 'paused'}',
      impressions: number(data['impressions'], 0),
      uniqueViewers: number(data['uniqueViewers'], 0),
      clicks: number(data['clicks'], 0),
      dismissals: number(data['dismissals'], 0),
      updatedAt: time(data['updatedAt']),
    );
  }

  Map<String, Object?> toCache() {
    return {
      'id': id,
      'titleAr': titleAr,
      'titleEn': titleEn,
      'advertiserName': advertiserName,
      'descriptionAr': descriptionAr,
      'descriptionEn': descriptionEn,
      'imageUrl': imageUrl,
      'imagePath': imagePath,
      'allCustomers': allCustomers,
      'governorateIds': governorateIds,
      'districtIds': districtIds,
      'areaIds': areaIds,
      'startsAt': startsAt?.millisecondsSinceEpoch,
      'endsAt': endsAt?.millisecondsSinceEpoch,
      'dailyStartMinute': dailyStartMinute,
      'dailyEndMinute': dailyEndMinute,
      'maxImpressionsPerDay': maxImpressionsPerDay,
      'placement': placement,
      'bannerSize': bannerSize,
      'bannerCustomHeight': bannerCustomHeight,
      'bannerFit': bannerFit,
      'popupSize': popupSize,
      'popupCustomHeight': popupCustomHeight,
      'popupFit': popupFit,
      'allActiveAreas': allActiveAreas,
      'linkType': linkType,
      'linkValue': linkValue,
      'status': status,
      'updatedAt': updatedAt?.millisecondsSinceEpoch,
    };
  }
}
