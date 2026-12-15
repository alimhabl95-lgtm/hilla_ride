import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/features/admin/widgets/admin_app_settings_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_assistants_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_audit_log_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_pricing_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_reports_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_service_areas_panel.dart';

/// Secondary tools — not on the main sidebar.
Future<void> showAdminMoreMenu(BuildContext context, AppUser adminUser) {
  final isAr = Localizations.localeOf(context).languageCode == 'ar';

  Future<void> openPanel(Widget panel, String title) async {
    Navigator.pop(context);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: panel,
        ),
      ),
    );
  }

  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Text(
                isAr ? 'إعدادات ومزيد' : 'Settings & more',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
            ),
            if (adminUser.hasAdminPermission(AdminPermissions.pricing))
              ListTile(
                leading: const Icon(Icons.payments_outlined),
                title: Text(isAr ? 'أسعار المشاوير والعمولة' : 'Ride prices and commission'),
                onTap: () => openPanel(
                  const AdminPricingPanel(),
                  isAr ? 'أسعار المشاوير والعمولة' : 'Ride prices and commission',
                ),
              ),
            if (adminUser.hasAdminPermission(AdminPermissions.serviceAreas))
              ListTile(
                leading: const Icon(Icons.map_outlined),
                title: Text(isAr ? 'مناطق الخدمة' : 'Service areas'),
                onTap: () => openPanel(
                  const AdminServiceAreasPanel(),
                  isAr ? 'مناطق الخدمة' : 'Service areas',
                ),
              ),
            if (adminUser.hasAdminPermission(AdminPermissions.appSettings))
              ListTile(
                leading: const Icon(Icons.tune_outlined),
                title: Text(isAr ? 'إعدادات التطبيق' : 'App settings'),
                onTap: () => openPanel(
                  const AdminAppSettingsPanel(),
                  isAr ? 'إعدادات التطبيق' : 'App settings',
                ),
              ),
            if (adminUser.hasAdminPermission(AdminPermissions.manageAssistants))
              ListTile(
                leading: const Icon(Icons.admin_panel_settings_outlined),
                title: Text(isAr ? 'مساعدو الإدارة' : 'Assistants'),
                onTap: () => openPanel(
                  AdminAssistantsPanel(adminUser: adminUser),
                  isAr ? 'مساعدو الإدارة' : 'Assistants',
                ),
              ),
            if (adminUser.hasAdminPermission(AdminPermissions.reports))
              ListTile(
                leading: const Icon(Icons.summarize_outlined),
                title: Text(isAr ? 'التقارير' : 'Reports'),
                onTap: () => openPanel(
                  const AdminReportsPanel(),
                  isAr ? 'التقارير' : 'Reports',
                ),
              ),
            if (adminUser.hasAdminPermission(AdminPermissions.auditLog))
              ListTile(
                leading: const Icon(Icons.history_outlined),
                title: Text(isAr ? 'سجل التدقيق' : 'Audit log'),
                onTap: () => openPanel(
                  const AdminAuditLogPanel(),
                  isAr ? 'سجل التدقيق' : 'Audit log',
                ),
              ),
            const SizedBox(height: 12),
          ],
        ),
      );
    },
  );
}