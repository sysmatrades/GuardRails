import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

/// Static ambient background used behind every app screen.
class AmbientBackdrop extends StatelessWidget {
  const AmbientBackdrop({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF060912), Color(0xFF05070D), Color(0xFF04060B)],
            ),
          ),
        ),
        const Positioned(
          top: -160,
          right: -120,
          child: _Glow(color: Color(0x387C8CFF), size: 360),
        ),
        const Positioned(
          top: 210,
          left: -170,
          child: _Glow(color: Color(0x245EEAD4), size: 380),
        ),
        const Positioned(
          bottom: -180,
          right: -100,
          child: _Glow(color: Color(0x1F5B6CFF), size: 340),
        ),
        if (child != null) child!,
      ],
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
            stops: const [0.0, 1.0],
          ),
        ),
      ),
    );
  }
}

/// Layered glass surface with a subtle top highlight and thin rim.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = 18,
    this.onTap,
    this.borderColor,
    this.gradient,
    this.shadow = true,
    this.clip = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final Color? borderColor;
  final Gradient? gradient;
  final bool shadow;
  final bool clip;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    final decoration = BoxDecoration(
      borderRadius: r,
      gradient: gradient ??
          const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xC2141C2E), Color(0xB80B111E)],
          ),
      border: Border.all(color: borderColor ?? const Color(0x16FFFFFF)),
      boxShadow: shadow
          ? [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ]
          : null,
    );

    Widget content = Padding(padding: padding, child: child);
    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: r,
          onTap: onTap,
          splashColor: Colors.white.withValues(alpha: 0.05),
          highlightColor: Colors.white.withValues(alpha: 0.03),
          child: content,
        ),
      );
    }
    return DecoratedBox(
      decoration: decoration,
      child: clip ? ClipRRect(borderRadius: r, child: content) : content,
    );
  }
}

/// Primary call-to-action with gradient fill and ripple.
class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.gradient = AppGradients.brand,
    this.icon,
    this.busy = false,
    this.height = 50,
    this.expand = true,
    this.radius = 14,
    this.foreground = Colors.white,
    this.fontSize = 14,
  });

  final String label;
  final VoidCallback? onPressed;
  final Gradient gradient;
  final IconData? icon;
  final bool busy;
  final double height;
  final bool expand;
  final double radius;
  final Color foreground;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final r = BorderRadius.circular(radius);
    final content = AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: enabled ? 1 : 0.45,
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: r,
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (busy)
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: foreground),
              )
            else if (icon != null)
              Icon(icon, size: 17, color: foreground),
            if (busy || icon != null) const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Manrope',
                  fontSize: fontSize,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.15,
                  color: foreground,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return Opacity(
      opacity: 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: r,
          onTap: enabled ? onPressed : null,
          child: content,
        ),
      ),
    );
  }
}

/// Secondary button on glass.
class GhostButton extends StatelessWidget {
  const GhostButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color,
    this.busy = false,
    this.height = 44,
    this.expand = true,
    this.radius = 12,
    this.fontSize = 13,
    this.filled = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color? color;
  final bool busy;
  final double height;
  final bool expand;
  final double radius;
  final double fontSize;
  final bool filled;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final c = color ?? AppColors.ink;
    final r = BorderRadius.circular(radius);
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: enabled ? 1 : 0.4,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: r,
          onTap: enabled ? onPressed : null,
          child: Container(
            height: height,
            padding: padding,
            decoration: BoxDecoration(
              color: filled ? c.withValues(alpha: 0.14) : AppColors.glass,
              borderRadius: r,
              border: Border.all(
                color: filled ? c.withValues(alpha: 0.35) : AppColors.lineStrong,
              ),
            ),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (busy)
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: c),
                  )
                else if (icon != null)
                  Icon(icon, size: 15, color: c),
                if (busy || icon != null) const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Manrope',
                      fontSize: fontSize,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.1,
                      color: c,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SegmentOption<T> {
  const SegmentOption({
    required this.value,
    required this.label,
    this.icon,
    this.activeGradient,
    this.activeColor,
    this.activeForeground,
  });

  final T value;
  final String label;
  final IconData? icon;
  final Gradient? activeGradient;
  final Color? activeColor;
  final Color? activeForeground;
}

/// iOS-style segmented control used for Buy/Sell, Market/Limit and account
/// filters.
class PillSegmented<T> extends StatelessWidget {
  const PillSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.height = 42,
    this.radius = 12,
    this.fontSize = 13,
    this.padding = const EdgeInsets.all(3),
  });

  final List<SegmentOption<T>> options;
  final T value;
  final ValueChanged<T>? onChanged;
  final double height;
  final double radius;
  final double fontSize;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Container(
        height: height,
        padding: padding,
        decoration: BoxDecoration(
          color: const Color(0x73070B14),
          borderRadius: BorderRadius.circular(radius + 2),
          border: Border.all(color: AppColors.line),
        ),
        child: Row(
          children: [
            for (final option in options)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: _SegmentButton<T>(
                    option: option,
                    selected: option.value == value,
                    radius: radius,
                    fontSize: fontSize,
                    onTap: enabled && option.value != value
                        ? () => onChanged!(option.value)
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SegmentButton<T> extends StatelessWidget {
  const _SegmentButton({
    required this.option,
    required this.selected,
    required this.radius,
    required this.fontSize,
    required this.onTap,
  });

  final SegmentOption<T> option;
  final bool selected;
  final double radius;
  final double fontSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    final fg = selected
        ? (option.activeForeground ?? Colors.white)
        : AppColors.inkSoft;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: r,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            borderRadius: r,
            gradient: selected ? option.activeGradient : null,
            color: selected
                ? (option.activeGradient == null ? (option.activeColor ?? AppColors.brandSoftBg) : null)
                : null,
            boxShadow: selected && option.activeGradient != null
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.3),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (option.icon != null) ...[
                Icon(option.icon, size: fontSize + 3, color: fg),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  option.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Manrope',
                    fontSize: fontSize,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    letterSpacing: -0.1,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small pill badge with a leading dot, used for statuses and tags.
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.solid = false,
    this.fontSize = 10,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
  });

  final String label;
  final Color color;
  final IconData? icon;
  final bool solid;
  final double fontSize;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final fg = solid ? Colors.white : color;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color.withValues(alpha: solid ? 0.95 : 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: solid ? 0.95 : 0.32)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: fontSize + 2, color: fg),
            const SizedBox(width: 4),
          ] else ...[
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Manrope',
              fontSize: fontSize,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.35,
              height: 1.1,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

/// Uppercase muted section heading.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(text.toUpperCase(), style: AppText.micro)),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Centered empty state for lists.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.glass,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.line),
            ),
            child: Icon(icon, size: 22, color: AppColors.inkSoft),
          ),
          const SizedBox(height: 12),
          Text(title, style: AppText.h3, textAlign: TextAlign.center),
          const SizedBox(height: 5),
          Text(
            message,
            style: AppText.small.copyWith(fontWeight: FontWeight.w500, height: 1.45),
            textAlign: TextAlign.center,
          ),
          if (action != null) ...[const SizedBox(height: 14), action!],
        ],
      ),
    );
  }
}

/// Avatar circle with initials or a network image.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({
    super.key,
    required this.initials,
    this.size = 34,
    this.gradient = AppGradients.brand,
    this.imageUrl,
  });

  final String initials;
  final double size;
  final Gradient gradient;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: gradient,
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
        image: url != null && url.isNotEmpty
            ? DecorationImage(image: NetworkImage(url), fit: BoxFit.cover)
            : null,
      ),
      child: url != null && url.isNotEmpty
          ? null
          : Text(
              initials,
              style: TextStyle(
                fontFamily: 'Manrope',
                fontSize: size * 0.34,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
                color: Colors.white,
              ),
            ),
    );
  }
}

/// Thin overview banner for blocked / read-only / error states.
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({
    super.key,
    required this.message,
    this.color,
    this.icon,
    this.action,
  });

  final String message;
  final Color? color;
  final IconData? icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.warn;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon ?? Icons.info_outline_rounded, size: 16, color: c),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontFamily: 'Manrope',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 1.35,
                color: c,
              ),
            ),
          ),
          if (action != null) ...[const SizedBox(width: 8), action!],
        ],
      ),
    );
  }
}
