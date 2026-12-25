import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import 'glass.dart';

enum ToastKind { info, success, error }

/// Floating in-app toast (rendered above the bottom navigation).
void showToast(BuildContext context, String message, {ToastKind kind = ToastKind.info}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final Widget leading;
  final Color accent;
  switch (kind) {
    case ToastKind.success:
      leading = const Icon(Icons.check_circle_rounded, size: 18, color: AppColors.up);
      accent = AppColors.up;
    case ToastKind.error:
      leading = const Icon(Icons.error_rounded, size: 18, color: AppColors.down);
      accent = AppColors.down;
    case ToastKind.info:
      leading = const Icon(Icons.info_rounded, size: 18, color: AppColors.brand);
      accent = AppColors.brand;
  }

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 3),
        backgroundColor: const Color(0xFF141D2E),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: accent.withValues(alpha: 0.35)),
        ),
        content: Row(
          children: [
            leading,
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontFamily: 'Manrope',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                  color: AppColors.inkStrong,
                ),
              ),
            ),
          ],
        ),
      ),
    );
}

/// Styled confirmation dialog; resolves to true when the operator confirms.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  Color? confirmColor,
  IconData? icon,
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    builder: (ctx) {
      final accent = confirmColor ?? (destructive ? AppColors.down : AppColors.brand);
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 26),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF18223A), Color(0xFF0D1422)],
            ),
            border: Border.all(color: AppColors.lineStrong),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 30, offset: const Offset(0, 14)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: accent.withValues(alpha: 0.32)),
                    ),
                    child: Icon(icon ?? Icons.shield_outlined, size: 19, color: accent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(title, style: AppText.h3)),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                message,
                style: AppText.bodySoft.copyWith(height: 1.5),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: GhostButton(
                      label: cancelLabel,
                      onPressed: () => Navigator.of(ctx).pop(false),
                      height: 44,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GradientButton(
                      label: confirmLabel,
                      height: 44,
                      fontSize: 13.5,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [accent.withValues(alpha: 0.95), accent.withValues(alpha: 0.72)],
                      ),
                      onPressed: () => Navigator.of(ctx).pop(true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  return result ?? false;
}
