import 'package:flutter/material.dart';
import 'package:hilla_ride/core/utils/announcement_icon_catalog.dart';

class AdminAnnouncementIconPicker extends StatelessWidget {
  const AdminAnnouncementIconPicker({
    super.key,
    required this.value,
    required this.onChanged,
    required this.isAr,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final key = AnnouncementIconCatalog.normalize(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isAr ? 'أيقونة العرض' : 'Offer icon',
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in AnnouncementIconCatalog.options())
              ChoiceChip(
                label: Text(AnnouncementIconCatalog.label(option.$1, isAr: isAr)),
                avatar: Icon(option.$2, size: 18),
                selected: key == option.$1,
                onSelected: (_) => onChanged(option.$1),
              ),
          ],
        ),
      ],
    );
  }
}