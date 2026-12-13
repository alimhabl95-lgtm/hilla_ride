import 'package:flutter/material.dart';
import 'package:hilla_ride/core/widgets/system_navigation_padding.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

/// Lets the booking home use a saved place without a second places database.
class SavedPlaceNavigation {
  static void Function(SavedPlace place, {required bool asPickup})? apply;
}

class CustomerSavedPlacesScreen extends StatelessWidget {
  const CustomerSavedPlacesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final uid = context.read<AppState>().authService.currentUser?.uid;
    final service = context.read<AppState>().savedPlacesService;

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'الأماكن المحفوظة' : 'Saved places'),
      ),
      body: uid == null
          ? Center(child: Text(isAr ? 'يلزم تسجيل الدخول' : 'Sign in required'))
          : StreamBuilder<List<SavedPlace>>(
              stream: service.watchSavedPlaces(uid),
              builder: (context, snapshot) {
                final places = snapshot.data ?? const <SavedPlace>[];
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (places.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        isAr
                            ? 'احفظ الأماكن من البحث لاستخدامها لاحقاً.'
                            : 'Save places from search to reuse them quickly.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  padding: EdgeInsets.only(
                    bottom: SystemNavigationPadding.inset(context),
                  ),
                  itemCount: places.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final place = places[index];
                    return ListTile(
                      leading: const Icon(Icons.bookmark_outline),
                      title: Text(place.label),
                      subtitle: Text(
                        '${place.latitude.toStringAsFixed(5)}, ${place.longitude.toStringAsFixed(5)}',
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) async {
                          if (value == 'pickup' || value == 'destination') {
                            SavedPlaceNavigation.apply?.call(
                              place,
                              asPickup: value == 'pickup',
                            );
                            Navigator.of(context).pop();
                            return;
                          }
                          if (value == 'delete') {
                            await service.deleteSavedPlace(
                              uid: uid,
                              placeId: place.id,
                            );
                            return;
                          }
                          final controller =
                              TextEditingController(text: place.label);
                          final name = await showDialog<String>(
                            context: context,
                            builder: (dialogContext) => AlertDialog(
                              title: Text(isAr ? 'تعديل الاسم' : 'Rename'),
                              content: TextField(
                                controller: controller,
                                autofocus: true,
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.of(dialogContext).pop(),
                                  child: Text(isAr ? 'إلغاء' : 'Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.of(
                                    dialogContext,
                                  ).pop(controller.text.trim()),
                                  child: Text(isAr ? 'حفظ' : 'Save'),
                                ),
                              ],
                            ),
                          );
                          controller.dispose();
                          final trimmed = name?.trim() ?? '';
                          if (trimmed.isEmpty) return;
                          await service.updateSavedPlace(
                            uid: uid,
                            placeId: place.id,
                            label: trimmed,
                          );
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: 'pickup',
                            child: Text(isAr ? 'نقطة الانطلاق' : 'Use as pickup'),
                          ),
                          PopupMenuItem(
                            value: 'destination',
                            child: Text(isAr ? 'الوجهة' : 'Use as destination'),
                          ),
                          PopupMenuItem(
                            value: 'rename',
                            child: Text(isAr ? 'تعديل الاسم' : 'Rename'),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(isAr ? 'حذف' : 'Delete'),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}
