import 'package:flutter/material.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/utils/web_download.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

Future<void> showWalletReceipt(BuildContext context, String storagePath) async {
  final isAr = Localizations.localeOf(context).languageCode == 'ar';
  final messenger = ScaffoldMessenger.of(context);
  try {
    final bytes =
        await context.read<AppState>().walletService.loadReceiptBytes(storagePath);
    if (!context.mounted) return;
    final name = storagePath.split('/').last;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'إيصال التحويل' : 'Transfer receipt'),
        content: SingleChildScrollView(
          child: Image.memory(bytes, fit: BoxFit.contain),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final saved = await downloadBinaryFile(
                filename: name,
                bytes: bytes,
                mimeType: name.endsWith('.png') ? 'image/png' : 'image/jpeg',
              );
              if (!ctx.mounted) return;
              ScaffoldMessenger.of(ctx).showSnackBar(
                SnackBar(
                  content: Text(
                    isAr ? 'تم حفظ الإيصال: $saved' : 'Receipt saved: $saved',
                  ),
                ),
              );
            },
            child: Text(isAr ? 'تنزيل' : 'Download'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(isAr ? 'إغلاق' : 'Close'),
          ),
        ],
      ),
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
  }
}

/// Uploads a transfer receipt, then marks the withdrawal completed.
/// Returns false when the administrator does not choose an image.
Future<bool> completeWithdrawalWithReceipt(
  BuildContext context, {
  required String requestId,
  required String driverId,
}) async {
  final isAr = Localizations.localeOf(context).languageCode == 'ar';
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    imageQuality: 85,
    maxWidth: 2000,
  );
  if (file == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'ارفع إيصال التحويل قبل إتمام السحب'
                : 'Upload the transfer receipt before completing the withdrawal.',
          ),
        ),
      );
    }
    return false;
  }
  final bytes = await file.readAsBytes();
  if (!context.mounted) return false;
  final mime = file.mimeType ?? 'image/jpeg';
  await context.read<AppState>().walletService.uploadAndCompleteWithdrawal(
        requestId: requestId,
        driverId: driverId,
        bytes: bytes,
        contentType: mime.startsWith('image/') ? mime : 'image/jpeg',
      );
  return true;
}
