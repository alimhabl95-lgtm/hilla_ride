import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/tuk_tuk_color.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';
import 'package:hilla_ride/features/shared/widgets/profile_avatar_circle.dart';

/// Customer-facing driver and tuk-tuk details for the assigned driver only.
/// Shows the public profile. Identity documents are never rendered here.
class AssignedTukTukDetails extends StatelessWidget {
  const AssignedTukTukDetails({
    super.key,
    required this.driver,
    this.showName = true,
    this.showPlate = true,
    this.showRating = false,
    this.onContact,
    this.contactLabel,
  });

  final DriverProfile? driver;
  final bool showName;
  final bool showPlate;
  final bool showRating;
  final VoidCallback? onContact;
  final String? contactLabel;

  @override
  Widget build(BuildContext context) {
    final driver = this.driver;
    if (driver == null) return const SizedBox.shrink();
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final colorLabel = TukTukColors.label(
      stored: driver.vehicleColor,
      note: driver.vehicleColorNote,
      isAr: isAr,
    );
    final plate = driver.vehiclePlate.trim();
    final photoUrl = driver.vehiclePhotoUrl.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showName)
          Row(
            children: [
              ProfileAvatarCircle.driver(
                driverId: driver.uid,
                name: driver.name,
                profilePhotoUrl: driver.profilePhotoUrl,
                radius: 28,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      driver.name,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: AppBrandAssets.brandNavy,
                          ),
                    ),
                    if (showPlate && plate.isNotEmpty)
                      Text(
                        plate,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppBrandAssets.brandMuted,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    if (showRating)
                      Row(
                        children: [
                          const Icon(
                            Icons.star,
                            size: 16,
                            color: AppBrandAssets.brandGold,
                          ),
                          const SizedBox(width: 4),
                          Text(driver.rating.toStringAsFixed(1)),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        if (colorLabel.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              TukTukColorSwatch(color: TukTukColors.swatch(driver.vehicleColor)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  colorLabel,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppBrandAssets.brandNavy,
                      ),
                ),
              ),
            ],
          ),
        ],
        if (showPlate && !showName && plate.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              plate,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        if (photoUrl.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadii.md),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Image.network(
                photoUrl,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    const SizedBox.shrink(),
              ),
            ),
          ),
        ],
        if (onContact != null && (contactLabel ?? '').isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          AppSecondaryButton(
            label: contactLabel!,
            icon: Icons.chat_bubble_outline,
            onPressed: onContact,
          ),
        ],
      ],
    );
  }
}

class TukTukColorSwatch extends StatelessWidget {
  const TukTukColorSwatch({super.key, required this.color, this.size = 18});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFF9AA3B2)),
      ),
    );
  }
}

class TukTukColorDropdown extends StatelessWidget {
  const TukTukColorDropdown({
    super.key,
    required this.colorKey,
    required this.otherController,
    required this.onColorKey,
    this.isAr = false,
  });

  final String colorKey;
  final TextEditingController otherController;
  final ValueChanged<String> onColorKey;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final label = isAr ? 'لون التكتك' : 'Tuk-tuk colour';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          value: colorKey.isEmpty ? null : colorKey,
          decoration: InputDecoration(labelText: label),
          items: [
            for (final option in TukTukColors.options)
              DropdownMenuItem(
                value: option.key,
                child: Row(
                  children: [
                    TukTukColorSwatch(color: option.color, size: 16),
                    const SizedBox(width: 8),
                    Text(option.label(isAr)),
                  ],
                ),
              ),
          ],
          onChanged: (value) {
            if (value != null) onColorKey(value);
          },
        ),
        if (colorKey == 'other') ...[
          const SizedBox(height: 12),
          TextField(
            controller: otherController,
            decoration: InputDecoration(
              labelText: isAr ? 'اكتب اللون' : 'Describe the colour',
            ),
          ),
        ],
      ],
    );
  }
}
