import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/features/admin/widgets/admin_account_control_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_ui_kit.dart';

/// Investigation view. It never blocks, fines, or suspends an account by itself.
class AdminFraudMonitorPage extends StatelessWidget {
  const AdminFraudMonitorPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const AdminToolbar(
          title: 'مراقبة الرحلات الوهمية والتلاعب',
          subtitle: 'للتحقيق فقط. لا يُعاقب أي حساب تلقائياً.',
        ),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('rides')
              .where('status', isEqualTo: 'cancelled')
              .orderBy('createdAt', descending: true)
              .limit(200)
              .snapshots(),
          builder: (context, snap) {
            final docs = snap.data?.docs ?? const [];
            final counts = <String, int>{};
            for (final doc in docs) {
              final driver = '${doc.data()['driverId'] ?? ''}';
              final customer = '${doc.data()['customerId'] ?? ''}';
              if (driver.isNotEmpty) counts[driver] = (counts[driver] ?? 0) + 1;
              if (customer.isNotEmpty) {
                counts[customer] = (counts[customer] ?? 0) + 1;
              }
            }
            final hot = counts.entries.where((e) => e.value >= 3).toList()
              ..sort((a, b) => b.value.compareTo(a.value));
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('حسابات ضمن آخر ${docs.length} إلغاء (3 أو أكثر)'),
                for (final entry in hot.take(30))
                  ListTile(
                    title: Text(entry.key),
                    subtitle: Text('${entry.value} إلغاء في هذه النافذة'),
                    trailing: TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => AdminAccountFocusScreen(userId: entry.key),
                        ),
                      ),
                      child: const Text('إدارة الحساب'),
                    ),
                  ),
                const Divider(),
                const Text('إلغاءات قريبة من الوجهة'),
                for (final doc in docs
                    .where((d) => d.data()['cancelNearDestinationReview'] == true)
                    .take(40))
                  ListTile(
                    title: Text('#${doc.data()['rideNumber'] ?? doc.id}'),
                    subtitle: Text(
                      'سائق ${doc.data()['driverId'] ?? '—'} · زبون ${doc.data()['customerId'] ?? '—'}',
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class AdminAccountFocusScreen extends StatelessWidget {
  const AdminAccountFocusScreen({super.key, required this.userId});

  final String userId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إدارة الحساب')),
      body: FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        future: FirebaseFirestore.instance.collection('users').doc(userId).get(),
        builder: (context, snap) {
          final data = snap.data?.data() ?? const <String, dynamic>{};
          final role = '${data['role'] ?? 'customer'}';
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              AdminAccountControlPanel(
                userId: userId,
                role: role == 'driver' ? 'driver' : 'customer',
                displayName: '${data['name'] ?? ''}',
                phone: '${data['phone'] ?? ''}',
              ),
            ],
          );
        },
      ),
    );
  }
}
