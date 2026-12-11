import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/admin_filter_models.dart';

void main() {
  test('active area filter ignores the registered area', () {
    const filters = AdminFilterCriteria(subDistrictId: 'siyahi', areaScope: 'active');
    expect(
      filters.matchesDriverWorkArea(
        assignedDistrictId: 'hashimiya',
        assignedSubDistrictId: 'siyahi',
        registeredDistrictId: 'hashimiya',
        registeredSubDistrictId: 'shumali',
        activeProvinceId: 'babil',
        registeredProvinceId: 'babil',
      ),
      isTrue,
    );
  });

  test('registered area filter uses the stored registration area', () {
    const filters = AdminFilterCriteria(subDistrictId: 'shumali', areaScope: 'registered');
    expect(
      filters.matchesDriverWorkArea(
        assignedDistrictId: 'hashimiya',
        assignedSubDistrictId: 'siyahi',
        registeredDistrictId: 'hashimiya',
        registeredSubDistrictId: 'shumali',
        activeProvinceId: 'babil',
        registeredProvinceId: 'babil',
      ),
      isTrue,
    );
    expect(
      filters.matchesDriverWorkArea(
        assignedDistrictId: 'hashimiya',
        assignedSubDistrictId: 'siyahi',
        registeredDistrictId: 'hashimiya',
        registeredSubDistrictId: 'qasim',
        activeProvinceId: 'babil',
        registeredProvinceId: 'babil',
      ),
      isFalse,
    );
  });
}
