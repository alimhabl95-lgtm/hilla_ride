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

  test('manager is owner for assistant create policy', () {
    expect(_user(role: UserRole.manager).isOwnerManager, isTrue);
    expect(_user(role: UserRole.assistant).isOwnerManager, isFalse);
  });
}
