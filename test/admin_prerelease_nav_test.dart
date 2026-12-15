import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/features/admin/admin_main_nav.dart';

AppUser _user({
  required UserRole role,
  List<String> permissions = const [],
}) {
  return AppUser(
    uid: 'u1',
    phone: '+9647700000000',
    role: role,
    name: 'Test',
    age: 30,
    permissions: permissions,
  );
}

void main() {
  test('manager sees System management and monthly leaderboard', () {
    final manager = _user(role: UserRole.manager);
    final items = AdminMainNavX.forUser(manager);
    expect(items, contains(AdminMainNav.settings));
    expect(items, contains(AdminMainNav.monthlyLeaderboard));
    expect(items, contains(AdminMainNav.rewards));
    expect(items, contains(AdminMainNav.referralRewards));
    expect(items, contains(AdminMainNav.campaigns));
    expect(items, contains(AdminMainNav.appUpdates));
    expect(items, contains(AdminMainNav.pricing));
    expect(AdminMainNav.campaigns.title(true), 'العروض والحملات الترويجية');
    expect(AdminMainNav.settings.title(true), 'إدارة النظام');
    expect(AdminMainNav.monthlyLeaderboard.title(true), 'لوحة المتصدرين الشهرية');
  });

  test('assistant with manageAssistants reaches settings but not campaigns without pricing', () {
    final assistant = _user(
      role: UserRole.assistant,
      permissions: [
        AdminPermissions.manageAssistants,
        AdminPermissions.rewards,
        AdminPermissions.monthlyLeaderboard,
      ],
    );
    expect(AdminMainNav.settings.visibleFor(assistant), isTrue);
    expect(AdminMainNav.monthlyLeaderboard.visibleFor(assistant), isTrue);
    expect(AdminMainNav.rewards.visibleFor(assistant), isTrue);
    expect(AdminMainNav.campaigns.visibleFor(assistant), isFalse);
  });

  test('assistant with pricing can open campaigns nav', () {
    final assistant = _user(
      role: UserRole.assistant,
      permissions: [AdminPermissions.pricing],
    );
    expect(AdminMainNav.campaigns.visibleFor(assistant), isTrue);
  });

  test('sidebar keeps campaigns under finance next to trip pricing', () {
    final manager = _user(role: UserRole.manager);
    final items = AdminMainNavX.forUser(manager);
    expect(AdminMainNav.campaigns.groupId(), 'money');
    expect(AdminMainNav.pricing.groupId(), 'money');
    expect(AdminMainNav.pricing.groupTitle(true), 'المالية');
    expect(AdminMainNav.appUpdates.groupTitle(true), 'النظام');
    final pricingAt = items.indexOf(AdminMainNav.pricing);
    final campaignsAt = items.indexOf(AdminMainNav.campaigns);
    expect(pricingAt, greaterThanOrEqualTo(0));
    expect(campaignsAt, pricingAt + 1);
    expect(items.indexOf(AdminMainNav.appUpdates), lessThan(items.indexOf(AdminMainNav.settings)));
  });

  test('manager is owner for assistant create policy', () {
    expect(_user(role: UserRole.manager).isOwnerManager, isTrue);
    expect(_user(role: UserRole.assistant).isOwnerManager, isFalse);
  });
}
