import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/services/admin_service.dart';

void main() {
  test('admin create driver sends no photo fields when none are chosen', () {
    expect(adminApprovedDriverPhotoFields(), isEmpty);
    expect(adminApprovedDriverPhotoFields(profilePhoto: Uint8List(0)), isEmpty);
  });

  test('admin create driver sends only the profile photo when one is chosen', () {
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    expect(
      adminApprovedDriverPhotoFields(profilePhoto: bytes),
      {'profilePhotoBase64': base64Encode(bytes)},
    );
  });
}
