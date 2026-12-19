import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/features/admin/screens/admin_customer_detail_screen.dart';
import 'package:hilla_ride/features/admin/utils/admin_booking_failure_format.dart';
import 'package:hilla_ride/features/admin/utils/admin_geo_coords.dart';
import 'package:hilla_ride/features/admin/widgets/admin_trip_investigation_map.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

class AdminFailedBookingDetailScreen extends StatelessWidget {
  const AdminFailedBookingDetailScreen({
    super.key,
    required this.failureId,
    required this.data,
  });

  final String failureId;
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final userId = '${data['userId'] ?? ''}'.trim();
    final adminService = context.read<AppState>().adminService;
    final catalog = ServiceAreaCatalog.instance;

    final pickup = adminLatLngFromData(data, 'pickupLat', 'pickupLng');
    final destination =
        adminLatLngFromData(data, 'destinationLat', 'destinationLng');
    final hasTripCoords = pickup != null && destination != null;

    final createdAt = data['createdAt'];
    final when = createdAt is Timestamp
        ? DateFormat('yyyy-MM-dd HH:mm:ss').format(
            createdAt.toDate().toUtc().add(const Duration(hours: 3)),
          )
        : '—';

    final districtId = '${data['districtId'] ?? ''}'.trim();
    final subDistrictId = '${data['subDistrictId'] ?? ''}'.trim();
    final appBuild = data['appBuild'];
    final appPlatform = '${data['appPlatform'] ?? ''}'.trim();

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'تفاصيل الحجز الفاشل' : 'Failed booking detail'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            AdminBookingFailureFormat.title(data: data, isAr: isAr),
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 8),
          Text('${isAr ? 'وقت المحاولة' : 'Attempt time'} (UTC+3): $when'),
          const SizedBox(height: 16),
          FutureBuilder<AppUser?>(
            future: userId.isEmpty ? Future.value(null) : adminService.getUser(userId),
            builder: (context, snapshot) {
              final user = snapshot.data;
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAr ? 'الزبون' : 'Customer',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      if (user != null)
                        TextButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  AdminCustomerDetailScreen(customer: user),
                            ),
                          ),
                          child: Text(user.name),
                        )
                      else
                        Text('—'),
                      Text('${isAr ? 'الهاتف' : 'Phone'}: ${user?.phone ?? '—'}'),
                      if (userId.isNotEmpty)
                        Text('${isAr ? 'معرّف الحساب' : 'User id'}: $userId'),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isAr ? 'سبب الفشل' : 'Failure reason',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  SelectableText(AdminBookingFailureFormat.fullReason(data)),
                  if ('${data['category'] ?? ''}'.trim().isNotEmpty)
                    Text('${isAr ? 'التصنيف' : 'Category'}: ${data['category']}'),
                  if ('${data['functionName'] ?? ''}'.trim().isNotEmpty)
                    Text('${isAr ? 'المصدر' : 'Function'}: ${data['functionName']}'),
                  if ('${data['source'] ?? ''}'.trim().isNotEmpty)
                    Text('${isAr ? 'سجل' : 'Logged by'}: ${data['source']}'),
                  if (data['distanceKm'] != null)
                    Text(
                      '${isAr ? 'المسافة المقتبسة' : 'Quoted distance'}: ${data['distanceKm']} km',
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isAr ? 'الجهاز والإصدار' : 'Device & build',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${isAr ? 'المنصة' : 'Platform'}: '
                    '${appPlatform.isEmpty ? (isAr ? 'غير مسجّل' : 'Not recorded') : appPlatform}',
                  ),
                  Text(
                    '${isAr ? 'رقم البناء' : 'App build'}: '
                    '${appBuild == null ? (isAr ? 'غير مسجّل' : 'Not recorded') : appBuild}',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if ('${data['pickupLabel'] ?? ''}'.trim().isNotEmpty ||
              '${data['destinationLabel'] ?? ''}'.trim().isNotEmpty) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isAr ? 'العناوين المسجّلة' : 'Recorded labels',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if ('${data['pickupLabel'] ?? ''}'.trim().isNotEmpty)
                      Text('${isAr ? 'الانطلاق' : 'Pickup'}: ${data['pickupLabel']}'),
                    if ('${data['destinationLabel'] ?? ''}'.trim().isNotEmpty)
                      Text(
                        '${isAr ? 'الوجهة' : 'Destination'}: ${data['destinationLabel']}',
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Text(
            isAr ? 'الخريطة' : 'Map',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (!hasTripCoords)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                isAr
                    ? 'لا توجد إحداثيات انطلاق/وجهة محفوظة لهذه المحاولة. تُعرض حدود منطقة الخدمة عند توفرها فقط.'
                    : 'No pickup/destination coordinates were stored for this attempt. Only service-area boundaries are shown when available.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          AdminTripInvestigationMap(
            pickup: pickup,
            destination: destination,
            serviceAreaDistrictId: districtId,
            serviceAreaSubDistrictId: subDistrictId,
            straightTripLineWhenNoRoute: hasTripCoords,
          ),
          const SizedBox(height: 8),
          Text(
            catalog.hasSynced
                ? '${isAr ? 'المنطقة' : 'Area'}: '
                    '${catalog.localizedDistrictName(districtId, isAr: isAr)}'
                    '${subDistrictId.isNotEmpty ? ' · ${catalog.localizedSubName(subDistrictId, isAr: isAr)}' : ''}'
                : (isAr
                    ? 'جاري تحميل حدود المناطق…'
                    : 'Loading service-area boundaries…'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 24),
          Text(
            '${isAr ? 'معرّف السجل' : 'Record id'}: $failureId',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
    );
  }
}