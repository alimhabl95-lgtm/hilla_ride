import 'package:cloud_firestore/cloud_firestore.dart';

enum WalletStatus {
  active,
  low,
  blocked,
}

extension WalletStatusX on WalletStatus {
  String get value => name;

  static WalletStatus fromString(String? raw) {
    switch (raw) {
      case 'low':
        return WalletStatus.low;
      case 'blocked':
        return WalletStatus.blocked;
      default:
        return WalletStatus.active;
    }
  }
}

enum WalletLedgerType {
  recharge,
  commission,
  adjustment,
  refund,
  bonus,
  penalty,
  reward,
  withdrawal,
  competitionReward,
}

enum WalletLedgerStatus {
  posted,
  pending,
  reversed,
}

extension WalletLedgerStatusX on WalletLedgerStatus {
  String get value => name;

  static WalletLedgerStatus fromString(String? raw) {
    return WalletLedgerStatus.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => WalletLedgerStatus.posted,
    );
  }
}

enum WalletWithdrawalStatus {
  pending,
  approved,
  processing,
  completed,
  rejected,
  cancelled,
}

extension WalletWithdrawalStatusX on WalletWithdrawalStatus {
  String get value => name;

  static WalletWithdrawalStatus fromString(String? raw) {
    return WalletWithdrawalStatus.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => WalletWithdrawalStatus.pending,
    );
  }
}

extension WalletLedgerTypeX on WalletLedgerType {
  String get value => name;

  static WalletLedgerType fromString(String? raw) {
    if (raw == 'competition_reward' || raw == 'competitionReward') {
      return WalletLedgerType.competitionReward;
    }
    return WalletLedgerType.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => WalletLedgerType.adjustment,
    );
  }
}

enum WalletRechargeMethod {
  superQi,
  zainCash,
  cash,
  bankTransfer,
  gateway,
}

extension WalletRechargeMethodX on WalletRechargeMethod {
  String get value => name;

  static WalletRechargeMethod fromString(String? raw) {
    return WalletRechargeMethod.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => WalletRechargeMethod.superQi,
    );
  }
}

enum WalletRechargeStatus {
  pending,
  approved,
  rejected,
}

extension WalletRechargeStatusX on WalletRechargeStatus {
  String get value => name;

  static WalletRechargeStatus fromString(String? raw) {
    return WalletRechargeStatus.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => WalletRechargeStatus.pending,
    );
  }
}

class PaymentMethodSettings {
  const PaymentMethodSettings({
    this.depositEnabled = false,
    this.withdrawalEnabled = false,
    this.accountNumber = '',
    this.accountName = '',
    this.instructionsAr = '',
    this.instructionsEn = '',
    this.minAmountIqd = 1000,
    this.maxAmountIqd = 0,
  });

  final bool depositEnabled;
  final bool withdrawalEnabled;
  final String accountNumber;
  final String accountName;
  final String instructionsAr;
  final String instructionsEn;
  final int minAmountIqd;
  final int maxAmountIqd;

  factory PaymentMethodSettings.fromMap(Map<String, dynamic>? data) {
    final raw = data ?? const <String, dynamic>{};
    return PaymentMethodSettings(
      depositEnabled: raw['depositEnabled'] == true,
      withdrawalEnabled: raw['withdrawalEnabled'] == true,
      accountNumber: raw['accountNumber'] as String? ?? '',
      accountName: raw['accountName'] as String? ?? '',
      instructionsAr: raw['instructionsAr'] as String? ?? '',
      instructionsEn: raw['instructionsEn'] as String? ?? '',
      minAmountIqd: (raw['minAmountIqd'] as num?)?.toInt() ?? 1000,
      maxAmountIqd: (raw['maxAmountIqd'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
        'depositEnabled': depositEnabled,
        'withdrawalEnabled': withdrawalEnabled,
        'accountNumber': accountNumber,
        'accountName': accountName,
        'instructionsAr': instructionsAr,
        'instructionsEn': instructionsEn,
        'minAmountIqd': minAmountIqd,
        'maxAmountIqd': maxAmountIqd,
      };

  PaymentMethodSettings copyWith({
    bool? depositEnabled,
    bool? withdrawalEnabled,
    String? accountNumber,
    String? accountName,
    String? instructionsAr,
    String? instructionsEn,
    int? minAmountIqd,
    int? maxAmountIqd,
  }) {
    return PaymentMethodSettings(
      depositEnabled: depositEnabled ?? this.depositEnabled,
      withdrawalEnabled: withdrawalEnabled ?? this.withdrawalEnabled,
      accountNumber: accountNumber ?? this.accountNumber,
      accountName: accountName ?? this.accountName,
      instructionsAr: instructionsAr ?? this.instructionsAr,
      instructionsEn: instructionsEn ?? this.instructionsEn,
      minAmountIqd: minAmountIqd ?? this.minAmountIqd,
      maxAmountIqd: maxAmountIqd ?? this.maxAmountIqd,
    );
  }
}

class WalletConfig {
  const WalletConfig({
    /// Managers can raise this in Admin → Wallet. Balance must also be > 0.
    this.minBalanceIqd = 1,
    this.lowBalanceWarningIqd = 2000,
    this.minWithdrawalIqd = 5000,
    this.maxWithdrawalIqd = 0,
    this.withdrawalsEnabled = true,
    /// Auto-credited to driver wallet on approve. 0 disables.
    this.registrationBonusIqd = 0,
    this.welcomeCreditEnabled = true,
    this.companySuperQiNumber = '',
    this.companySuperQiName = 'Hello Tuk-Tuk',
    /// WhatsApp number drivers use to send SuperQi / payment receipts.
    this.managerWhatsappNumber = '',
    this.rechargeInstructionsEn =
        'Transfer the amount to the company SuperQi number, then submit your receipt for verification.',
    this.rechargeInstructionsAr =
        'حوّل المبلغ إلى رقم سوبر كي الخاص بالشركة، ثم أرسل إيصال الدفع للمراجعة.',
    this.enabledMethods = const ['superQi', 'cash', 'bankTransfer'],
    this.superQi = const PaymentMethodSettings(
      depositEnabled: true,
      withdrawalEnabled: true,
    ),
    this.zainCash = const PaymentMethodSettings(),
  });

  final int minBalanceIqd;
  final int lowBalanceWarningIqd;
  final int minWithdrawalIqd;
  /// 0 means no maximum.
  final int maxWithdrawalIqd;
  final bool withdrawalsEnabled;
  final int registrationBonusIqd;
  final bool welcomeCreditEnabled;
  final String companySuperQiNumber;
  final String companySuperQiName;
  final String managerWhatsappNumber;
  final String rechargeInstructionsEn;
  final String rechargeInstructionsAr;
  final List<String> enabledMethods;
  final PaymentMethodSettings superQi;
  final PaymentMethodSettings zainCash;

  factory WalletConfig.fromMap(Map<String, dynamic>? data) {
    if (data == null) return const WalletConfig();
    return WalletConfig(
      minBalanceIqd: (data['minBalanceIqd'] as num?)?.toInt() ?? 1,
      lowBalanceWarningIqd:
          (data['lowBalanceWarningIqd'] as num?)?.toInt() ?? 2000,
      minWithdrawalIqd: (data['minWithdrawalIqd'] as num?)?.toInt() ?? 5000,
      maxWithdrawalIqd: (data['maxWithdrawalIqd'] as num?)?.toInt() ?? 0,
      withdrawalsEnabled: data['withdrawalsEnabled'] as bool? ?? true,
      registrationBonusIqd:
          (data['registrationBonusIqd'] as num?)?.toInt() ?? 0,
      welcomeCreditEnabled: data['welcomeCreditEnabled'] as bool? ??
          ((data['registrationBonusIqd'] as num?)?.toInt() ?? 0) > 0,
      companySuperQiNumber: data['companySuperQiNumber'] as String? ?? '',
      companySuperQiName:
          data['companySuperQiName'] as String? ?? 'Hello Tuk-Tuk',
      managerWhatsappNumber: data['managerWhatsappNumber'] as String? ?? '',
      rechargeInstructionsEn: data['rechargeInstructionsEn'] as String? ??
          'Transfer the amount to the company SuperQi number, then submit your receipt for verification.',
      rechargeInstructionsAr: data['rechargeInstructionsAr'] as String? ??
          'حوّل المبلغ إلى رقم سوبر كي الخاص بالشركة، ثم أرسل إيصال الدفع للمراجعة.',
      enabledMethods: (data['enabledMethods'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const ['superQi', 'cash', 'bankTransfer'],
      superQi: data['paymentMethods'] is Map
          ? PaymentMethodSettings.fromMap(
              Map<String, dynamic>.from(
                (data['paymentMethods'] as Map)['superQi'] as Map? ?? {},
              ),
            )
          : PaymentMethodSettings(
              depositEnabled: true,
              withdrawalEnabled: true,
              accountNumber: data['companySuperQiNumber'] as String? ?? '',
              accountName:
                  data['companySuperQiName'] as String? ?? 'Hello Tuk-Tuk',
            ),
      zainCash: data['paymentMethods'] is Map
          ? PaymentMethodSettings.fromMap(
              Map<String, dynamic>.from(
                (data['paymentMethods'] as Map)['zainCash'] as Map? ?? {},
              ),
            )
          : const PaymentMethodSettings(),
    );
  }

  WalletConfig copyWith({
    PaymentMethodSettings? superQi,
    PaymentMethodSettings? zainCash,
  }) {
    final nextSuper = superQi ?? this.superQi;
    return WalletConfig(
      minBalanceIqd: minBalanceIqd,
      lowBalanceWarningIqd: lowBalanceWarningIqd,
      minWithdrawalIqd: minWithdrawalIqd,
      maxWithdrawalIqd: maxWithdrawalIqd,
      withdrawalsEnabled: withdrawalsEnabled,
      registrationBonusIqd: registrationBonusIqd,
      welcomeCreditEnabled: welcomeCreditEnabled,
      companySuperQiNumber: nextSuper.accountNumber.isNotEmpty
          ? nextSuper.accountNumber
          : companySuperQiNumber,
      companySuperQiName: nextSuper.accountName.isNotEmpty
          ? nextSuper.accountName
          : companySuperQiName,
      managerWhatsappNumber: managerWhatsappNumber,
      rechargeInstructionsEn: rechargeInstructionsEn,
      rechargeInstructionsAr: rechargeInstructionsAr,
      enabledMethods: enabledMethods,
      superQi: nextSuper,
      zainCash: zainCash ?? this.zainCash,
    );
  }

  Map<String, dynamic> toMap() => {
        'minBalanceIqd': minBalanceIqd,
        'lowBalanceWarningIqd': lowBalanceWarningIqd,
        'minWithdrawalIqd': minWithdrawalIqd,
        'maxWithdrawalIqd': maxWithdrawalIqd,
        'withdrawalsEnabled': withdrawalsEnabled,
        'registrationBonusIqd': registrationBonusIqd,
        'welcomeCreditEnabled': welcomeCreditEnabled,
        'companySuperQiNumber': companySuperQiNumber,
        'companySuperQiName': companySuperQiName,
        'managerWhatsappNumber': managerWhatsappNumber,
        'rechargeInstructionsEn': rechargeInstructionsEn,
        'rechargeInstructionsAr': rechargeInstructionsAr,
        'enabledMethods': enabledMethods,
        'paymentMethods': {
          'superQi': superQi.toMap(),
          'zainCash': zainCash.toMap(),
        },
      };

  /// Digits only for `wa.me/{digits}`.
  String get managerWhatsappDigits =>
      managerWhatsappNumber.replaceAll(RegExp(r'[^0-9]'), '');

  String instructionsForLocale(String locale) =>
      locale.startsWith('ar') ? rechargeInstructionsAr : rechargeInstructionsEn;

  PaymentMethodSettings method(String id) =>
      id == 'zainCash' ? zainCash : superQi;

  List<(String, PaymentMethodSettings)> get enabledDeposits => [
        if (superQi.depositEnabled) ('superQi', superQi),
        if (zainCash.depositEnabled) ('zainCash', zainCash),
      ];

  List<(String, PaymentMethodSettings)> get enabledWithdrawals => [
        if (superQi.withdrawalEnabled && withdrawalsEnabled) ('superQi', superQi),
        if (zainCash.withdrawalEnabled && withdrawalsEnabled) ('zainCash', zainCash),
      ];
}

class ReferralCompensationDetails {
  const ReferralCompensationDetails.fromAmounts({
    this.originalFareIqd,
    this.customerPaymentIqd,
    this.discountIqd,
    this.compensationIqd,
    this.commissionIqd,
    this.netDriverEarningsIqd,
  });

  factory ReferralCompensationDetails.fromMap(Map data) =>
      ReferralCompensationDetails.fromAmounts(
        originalFareIqd: (data['originalFareIqd'] as num?)?.toInt(),
        customerPaymentIqd: (data['customerPaymentIqd'] as num?)?.toInt(),
        discountIqd: (data['discountIqd'] as num?)?.toInt(),
        compensationIqd: (data['compensationIqd'] as num?)?.toInt(),
        commissionIqd: (data['commissionIqd'] as num?)?.toInt(),
        netDriverEarningsIqd: (data['netDriverEarningsIqd'] as num?)?.toInt(),
      );

  final int? originalFareIqd;
  final int? customerPaymentIqd;
  final int? discountIqd;
  final int? compensationIqd;
  final int? commissionIqd;
  final int? netDriverEarningsIqd;
}

class WalletLedgerEntry {
  const WalletLedgerEntry({
    required this.id,
    required this.driverId,
    required this.type,
    required this.amountIqd,
    required this.balanceAfterIqd,
    this.balanceBeforeIqd,
    this.rideId = '',
    this.rechargeRequestId = '',
    this.withdrawalRequestId = '',
    this.referenceId = '',
    this.status = WalletLedgerStatus.posted,
    this.createdBy = '',
    this.note = '',
    this.description = '',
    this.receiptStoragePath = '',
    this.paymentMethod = '',
    this.completedByName = '',
    this.source = '',
    this.referralCompensation,
    this.createdAt,
  });

  final String id;
  final String driverId;
  final WalletLedgerType type;
  final int amountIqd;
  final int balanceAfterIqd;
  final int? balanceBeforeIqd;
  final String rideId;
  final String rechargeRequestId;
  final String withdrawalRequestId;
  final String referenceId;
  final WalletLedgerStatus status;
  final String createdBy;
  final String note;
  final String description;
  final String receiptStoragePath;
  final String paymentMethod;
  final String completedByName;
  /// e.g. admin_manual_topup vs driver payment recharge.
  final String source;
  final ReferralCompensationDetails? referralCompensation;
  final DateTime? createdAt;

  String get displayDescription =>
      description.isNotEmpty ? description : note;

  bool get isAdminManualTopUp => source == 'admin_manual_topup';

  bool get isDriverPayment =>
      type == WalletLedgerType.recharge || source == 'driver_payment';

  factory WalletLedgerEntry.fromMap(
    String id,
    Map<String, dynamic> data,
  ) {
    final rideId = data['rideId'] as String? ?? '';
    final rechargeRequestId = data['rechargeRequestId'] as String? ?? '';
    final withdrawalRequestId = data['withdrawalRequestId'] as String? ?? '';
    final rewardGrantId = data['rewardGrantId'] as String? ?? '';
    final referenceId = (data['referenceId'] as String? ?? '').isNotEmpty
        ? data['referenceId'] as String
        : (withdrawalRequestId.isNotEmpty
            ? withdrawalRequestId
            : (rechargeRequestId.isNotEmpty
                ? rechargeRequestId
                : (rideId.isNotEmpty
                    ? rideId
                    : rewardGrantId)));
    final isCompensation = (data['source'] == 'customer_referral' &&
            referenceId.startsWith('REFERRAL-COMP-')) ||
        (data['source'] == 'promotional_campaign' &&
            referenceId.startsWith('CAMPAIGN-COMP-'));
    return WalletLedgerEntry(
      id: id,
      driverId: data['driverId'] as String? ?? '',
      type: WalletLedgerTypeX.fromString(data['type'] as String?),
      amountIqd: (data['amountIqd'] as num?)?.toInt() ?? 0,
      balanceAfterIqd: (data['balanceAfterIqd'] as num?)?.toInt() ?? 0,
      balanceBeforeIqd: (data['balanceBeforeIqd'] as num?)?.toInt(),
      rideId: rideId,
      rechargeRequestId: rechargeRequestId,
      withdrawalRequestId: withdrawalRequestId,
      referenceId: referenceId,
      status: WalletLedgerStatusX.fromString(data['status'] as String?),
      createdBy: data['createdBy'] as String? ?? '',
      note: data['note'] as String? ?? '',
      description: data['description'] as String? ?? '',
      receiptStoragePath: data['receiptStoragePath'] as String? ?? '',
      paymentMethod: data['paymentMethod'] as String? ?? '',
      completedByName: data['completedByName'] as String? ?? '',
      source: data['source'] as String? ?? '',
      referralCompensation: isCompensation
          ? ReferralCompensationDetails.fromMap(
            ((data['campaignCompensation'] ?? data['referralCompensation']) as Map?) ??
                const {},
          )
          : null,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
    );
  }

  factory WalletLedgerEntry.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    return WalletLedgerEntry.fromMap(doc.id, doc.data() ?? const {});
  }
}

class WalletWithdrawalRequest {
  const WalletWithdrawalRequest({
    required this.id,
    required this.driverId,
    required this.amountIqd,
    required this.status,
    this.cardholderName = '',
    this.cardLast4 = '',
    this.cardBrand = 'mastercard',
    this.driverName = '',
    this.driverPhone = '',
    this.provinceId = '',
    this.districtId = '',
    this.subDistrictId = '',
    this.receiptStoragePath = '',
    this.completedBy = '',
    this.completedByName = '',
    this.adminNote = '',
    this.rejectionReason = '',
    this.referenceId = '',
    this.ledgerEntryId = '',
    this.reviewedBy = '',
    this.processedBy = '',
    this.reviewedAt,
    this.processedAt,
    this.completedAt,
    this.createdAt,
    this.updatedAt,
    this.method = '',
    this.destinationName = '',
    this.destinationAccount = '',
  });

  final String id;
  final String driverId;
  final int amountIqd;
  final WalletWithdrawalStatus status;
  final String cardholderName;
  final String cardLast4;
  final String cardBrand;
  final String driverName;
  final String driverPhone;
  final String provinceId;
  final String districtId;
  final String subDistrictId;
  final String receiptStoragePath;
  final String completedBy;
  final String completedByName;
  final String adminNote;
  final String rejectionReason;
  final String referenceId;
  final String ledgerEntryId;
  final String reviewedBy;
  final String processedBy;
  final DateTime? reviewedAt;
  final DateTime? processedAt;
  final DateTime? completedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String method;
  final String destinationName;
  final String destinationAccount;

  bool get isOpen =>
      status == WalletWithdrawalStatus.pending ||
      status == WalletWithdrawalStatus.approved ||
      status == WalletWithdrawalStatus.processing;

  factory WalletWithdrawalRequest.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? {};
    return WalletWithdrawalRequest(
      id: doc.id,
      driverId: data['driverId'] as String? ?? '',
      amountIqd: (data['amountIqd'] as num?)?.toInt() ?? 0,
      status: WalletWithdrawalStatusX.fromString(data['status'] as String?),
      cardholderName: data['cardholderName'] as String? ?? '',
      cardLast4: data['cardLast4'] as String? ?? '',
      cardBrand: data['cardBrand'] as String? ?? 'mastercard',
      driverName: data['driverName'] as String? ?? '',
      driverPhone: data['driverPhone'] as String? ?? '',
      provinceId: data['provinceId'] as String? ?? '',
      districtId: data['districtId'] as String? ?? '',
      subDistrictId: data['subDistrictId'] as String? ?? '',
      receiptStoragePath: data['receiptStoragePath'] as String? ?? '',
      completedBy: data['completedBy'] as String? ?? '',
      completedByName: data['completedByName'] as String? ?? '',
      adminNote: data['adminNote'] as String? ?? '',
      rejectionReason: data['rejectionReason'] as String? ?? '',
      referenceId: data['referenceId'] as String? ?? '',
      ledgerEntryId: data['ledgerEntryId'] as String? ?? '',
      reviewedBy: data['reviewedBy'] as String? ?? '',
      processedBy: data['processedBy'] as String? ?? '',
      reviewedAt: (data['reviewedAt'] as Timestamp?)?.toDate(),
      processedAt: (data['processedAt'] as Timestamp?)?.toDate(),
      completedAt: (data['completedAt'] as Timestamp?)?.toDate(),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate(),
      method: data['method'] as String? ?? '',
      destinationName: data['destinationName'] as String? ??
          data['cardholderName'] as String? ??
          '',
      destinationAccount: data['destinationAccount'] as String? ?? '',
    );
  }
}

class WalletRechargeRequest {
  const WalletRechargeRequest({
    required this.id,
    required this.driverId,
    required this.method,
    required this.amountIqd,
    required this.status,
    this.referenceNumber = '',
    this.notes = '',
    this.screenshotUrl = '',
    this.driverName = '',
    this.driverPhone = '',
    this.provinceId = '',
    this.districtId = '',
    this.subDistrictId = '',
    this.reviewedBy = '',
    this.reviewedAt,
    this.rejectionReason = '',
    this.createdAt,
  });

  final String id;
  final String driverId;
  final WalletRechargeMethod method;
  final int amountIqd;
  final WalletRechargeStatus status;
  final String referenceNumber;
  final String notes;
  final String screenshotUrl;
  final String driverName;
  final String driverPhone;
  final String provinceId;
  final String districtId;
  final String subDistrictId;
  final String reviewedBy;
  final DateTime? reviewedAt;
  final String rejectionReason;
  final DateTime? createdAt;

  factory WalletRechargeRequest.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? {};
    return WalletRechargeRequest(
      id: doc.id,
      driverId: data['driverId'] as String? ?? '',
      method: WalletRechargeMethodX.fromString(data['method'] as String?),
      amountIqd: (data['amountIqd'] as num?)?.toInt() ?? 0,
      status: WalletRechargeStatusX.fromString(data['status'] as String?),
      referenceNumber: data['referenceNumber'] as String? ?? '',
      notes: data['notes'] as String? ?? '',
      screenshotUrl: data['screenshotUrl'] as String? ?? '',
      driverName: data['driverName'] as String? ?? '',
      driverPhone: data['driverPhone'] as String? ?? '',
      provinceId: data['provinceId'] as String? ?? '',
      districtId: data['districtId'] as String? ?? '',
      subDistrictId: data['subDistrictId'] as String? ?? '',
      reviewedBy: data['reviewedBy'] as String? ?? '',
      reviewedAt: (data['reviewedAt'] as Timestamp?)?.toDate(),
      rejectionReason: data['rejectionReason'] as String? ?? '',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}
