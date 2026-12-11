import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HelpFaq {
  const HelpFaq({
    required this.id,
    required this.audience,
    required this.questionAr,
    required this.answerAr,
    required this.questionEn,
    required this.answerEn,
    required this.published,
    required this.order,
  });

  final String id;
  final String audience;
  final String questionAr;
  final String answerAr;
  final String questionEn;
  final String answerEn;
  final bool published;
  final int order;

  String question(bool isAr) {
    if (!isAr && questionEn.trim().isNotEmpty) return questionEn;
    return questionAr;
  }

  String answer(bool isAr) {
    if (!isAr && answerEn.trim().isNotEmpty) return answerEn;
    return answerAr;
  }

  Map<String, Object> toMap() => {
        'id': id,
        'audience': audience,
        'questionAr': questionAr,
        'answerAr': answerAr,
        'questionEn': questionEn,
        'answerEn': answerEn,
        'published': published,
        'order': order,
      };

  factory HelpFaq.fromMap(Map<String, dynamic> data, int index) {
    return HelpFaq(
      id: '${data['id'] ?? 'faq_$index'}',
      audience: data['audience'] == 'driver' ? 'driver' : 'customer',
      questionAr: '${data['questionAr'] ?? ''}',
      answerAr: '${data['answerAr'] ?? ''}',
      questionEn: '${data['questionEn'] ?? ''}',
      answerEn: '${data['answerEn'] ?? ''}',
      published: data['published'] != false,
      order: (data['order'] as num?)?.toInt() ?? index,
    );
  }
}

class HelpCenterContent {
  const HelpCenterContent({
    required this.version,
    required this.phone,
    required this.whatsapp,
    required this.customerVideoUrl,
    required this.driverVideoUrl,
    required this.items,
  });

  final int version;
  final String phone;
  final String whatsapp;
  final String customerVideoUrl;
  final String driverVideoUrl;
  final List<HelpFaq> items;

  List<HelpFaq> visible(String audience) {
    final rows = items.where((item) => item.audience == audience && item.published && item.questionAr.trim().isNotEmpty).toList();
    rows.sort((a, b) => a.order.compareTo(b.order));
    return rows;
  }

  static HelpCenterContent fallback() {
    return HelpCenterContent(
      version: 0,
      phone: '',
      whatsapp: '',
      customerVideoUrl: '',
      driverVideoUrl: '',
      items: [
        for (var index = 0; index < _customer.length; index++)
          HelpFaq(
            id: 'customer_$index',
            audience: 'customer',
            questionAr: _customer[index].$1,
            answerAr: _customer[index].$2,
            questionEn: _customer[index].$3,
            answerEn: _customer[index].$4,
            published: true,
            order: index,
          ),
        for (var index = 0; index < _driver.length; index++)
          HelpFaq(
            id: 'driver_$index',
            audience: 'driver',
            questionAr: _driver[index].$1,
            answerAr: _driver[index].$2,
            questionEn: _driver[index].$3,
            answerEn: _driver[index].$4,
            published: true,
            order: index,
          ),
      ],
    );
  }

  factory HelpCenterContent.fromMap(Map<String, dynamic>? data) {
    final fallback = HelpCenterContent.fallback();
    if (data == null) return fallback;
    final raw = data['items'];
    final items = raw is List
        ? [
            for (var index = 0; index < raw.length; index++)
              if (raw[index] is Map) HelpFaq.fromMap(Map<String, dynamic>.from(raw[index] as Map), index),
          ]
        : fallback.items;
    return HelpCenterContent(
      version: (data['version'] as num?)?.toInt() ?? 0,
      phone: '${data['phone'] ?? ''}',
      whatsapp: '${data['whatsapp'] ?? ''}',
      customerVideoUrl: '${data['customerVideoUrl'] ?? ''}',
      driverVideoUrl: '${data['driverVideoUrl'] ?? ''}',
      items: items.isEmpty ? fallback.items : items,
    );
  }
}

const _customer = <(String, String, String, String)>[
  (
    'شلون أسجل كزبون جديد؟',
    'اضغط على «إنشاء حساب»، وأدخل اسمك ورقم هاتفك وكلمة المرور. بعد إنشاء الحساب، سجل الدخول باستخدام رقم هاتفك وكلمة المرور. احرص على حفظ كلمة المرور بمكان آمن لأنك تحتاجها عند تسجيل الدخول مرة ثانية.',
    'How do I create a customer account?',
    'Tap Create account and enter your name, phone number, and password. Then sign in with that phone number and password. Keep the password somewhere safe because you need it the next time you sign in.',
  ),
  (
    'شلون أسجل الدخول؟',
    'أدخل رقم هاتفك وكلمة المرور اللي اخترتها عند إنشاء الحساب، واضغط على تسجيل الدخول.',
    'How do I sign in?',
    'Enter the phone number and password you chose when creating the account, then tap Sign in.',
  ),
  (
    'شلون أحجز مشوار؟',
    'حدد مكان الانطلاق والوجهة عن طريق البحث أو الخريطة، وراجع أجرة المشوار، بعدها أكد الحجز.',
    'How do I book a ride?',
    'Choose the pickup and destination by search or on the map, review the fare, then confirm the booking.',
  ),
  (
    'إذا ما لكيت اسم المكان بالبحث، شسوي؟',
    'تقدر تحدد المكان مباشرة على الخريطة باستخدام الدبوس.',
    'What if the place name is not in search?',
    'You can set the place directly on the map with the pin.',
  ),
  (
    'شنو المناطق المتوفرة؟',
    'تقدر تشوف جميع المناطق المتاحة من قائمة المناطق بالصفحة الرئيسية للتطبيق.',
    'Which areas are available?',
    'You can see every available area in the area list on the app home screen.',
  ),
  (
    'ليش ما أكدر أحجز مشوار؟',
    'تأكد من اتصال الإنترنت وتفعيل خدمة الموقع GPS، وأنك موجود ضمن إحدى مناطق الخدمة المتاحة.',
    'Why can I not book a ride?',
    'Check your internet connection, turn on GPS location, and make sure you are inside an available service area.',
  ),
  (
    'شلون أعرف أجرة المشوار؟',
    'تظهر أجرة المشوار بعد تحديد مكان الانطلاق والوجهة وقبل تأكيد الحجز.',
    'How do I see the fare?',
    'The fare appears after you choose the pickup and destination, and before you confirm the booking.',
  ),
  (
    'شلون أتواصل ويا السائق؟',
    'بعد قبول المشوار، تقدر تتواصل ويا السائق عن طريق إرسال رسالة مباشرة داخل التطبيق.',
    'How do I contact the driver?',
    'After the ride is accepted, you can message the driver inside the app.',
  ),
  (
    'شلون ألغي المشوار؟',
    'اضغط على إلغاء المشوار، ثم أكد عملية الإلغاء.',
    'How do I cancel a ride?',
    'Tap Cancel ride, then confirm the cancellation.',
  ),
  (
    'شلون أحصل على مشوار مجاني؟',
    'تابع قسم المكافآت والعروض داخل التطبيق لمعرفة شروط الحصول على مشوار مجاني.',
    'How do I get a free ride?',
    'Open Rewards and offers in the app to see the conditions for a free ride.',
  ),
];

const _driver = <(String, String, String, String)>[
  (
    'شلون أستلم طلب مشوار؟',
    'فعّل التوفر من لوحة السائق. يوصلك الطلب بإشعار، وتقدر تقبله أو ترفضه.',
    'How do I receive a ride request?',
    'Turn on availability from the driver dashboard. The request arrives as a notification, and you can accept or reject it.',
  ),
  (
    'شلون أتواصل ويا الزبون؟',
    'بعد قبول المشوار، تقدر تراسل الزبون برسالة داخل التطبيق.',
    'How do I contact the customer?',
    'After you accept the ride, you can message the customer inside the app.',
  ),
  (
    'شلون أشوف أرباحي؟',
    'الأرباح والمحفظة تظهر في لوحة السائق.',
    'Where do I see my earnings?',
    'Earnings and the wallet are on the driver dashboard.',
  ),
];

/// One catalog document, cached on the phone. Later edits download only when
/// the version changes.
class HelpCenterStore {
  HelpCenterStore._();

  static const _key = 'help_center_v1';
  static HelpCenterContent current = HelpCenterContent.fallback();
  static final changes = StreamController<HelpCenterContent>.broadcast();

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          current = HelpCenterContent.fromMap(Map<String, dynamic>.from(decoded));
        }
      }
    } catch (_) {}
    changes.add(current);
  }

  static Future<void> refresh() async {
    try {
      final snap = await FirebaseFirestore.instance.doc('config/helpCenter').get();
      if (!snap.exists) return;
      final next = HelpCenterContent.fromMap(snap.data());
      if (next.version == current.version && current.version != 0) return;
      current = next;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(next.toCache()));
      changes.add(current);
    } catch (_) {}
  }
}

extension on HelpCenterContent {
  Map<String, Object> toCache() => {
        'version': version,
        'phone': phone,
        'whatsapp': whatsapp,
        'customerVideoUrl': customerVideoUrl,
        'driverVideoUrl': driverVideoUrl,
        'items': [for (final item in items) item.toMap()],
      };
}
