/// Minab VPN Plus design system: tokens, theme, and shared components.
///
/// Everything visual in the redesign builds on these tokens. Do not invent
/// one-off colors, radii, or durations in pages: add a token here instead.
///
/// This file imports `package:material_ui/material_ui.dart` — the vendored
/// Material fork the app uses — never `package:flutter/material.dart`; the
/// two libraries' [ThemeData] types are not interchangeable.
library;

import 'package:flutter_animate/flutter_animate.dart';
import 'package:material_ui/material_ui.dart';

import 'widgets.dart';

/// The app's violet. Kept in both themes; dark mode lightens it instead.
const _seedViolet = Color(0xFF5B5BD6);

/// The teal end of the aurora gradients.
const _teal = Color(0xFF00A3A8);

/// The dark theme's lightened violet.
const _darkViolet = Color(0xFF8B8CFF);

/// Corner radii.
abstract final class MinabRadii {
  static const double card = 20;
  static const double sheet = 28;
  static const double button = 16;
  static const double pill = 999;
}

/// Spacing steps (4-pt grid).
abstract final class MinabSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Animation durations.
abstract final class MinabMotion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 250);
  static const Duration slow = Duration(milliseconds: 400);
}

/// Aurora gradients: violet -> teal, and the hero wash behind the home page.
abstract final class MinabGradients {
  /// A soft violet -> teal wash over the scaffold color (light) or a deep
  /// navy night with violet/teal glow stops (dark).
  static LinearGradient hero(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF1A2150),
          Color(0xFF2E3390),
          Color(0xFF0E3A3E),
          Color(0xFF070A18),
        ],
        stops: [0.0, 0.35, 0.65, 1.0],
      );
    }
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        _seedViolet.withValues(alpha: 0.10),
        _teal.withValues(alpha: 0.08),
        const Color(0xFFF4F4F9),
      ],
      stops: const [0.0, 0.55, 1.0],
    );
  }

  /// The connected-state aurora: violet -> teal.
  static LinearGradient auroraConnected(Brightness brightness) {
    return LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: brightness == Brightness.dark
          ? const [_darkViolet, Color(0xFF00C2C7)]
          : const [_seedViolet, _teal],
    );
  }

  /// The brand gradient, violet -> teal, for borders and accents.
  static LinearGradient primary() => const LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [_seedViolet, _teal],
  );
}

/// A rounded surface card: radius 20, theme surface, a 1px outlineVariant
/// border at half alpha, no elevation. [gradientBorder] swaps the plain
/// border for a violet -> teal gradient border. [onTap] makes it tappable
/// with an ink splash clipped to the same radius.
class MinabCard extends StatelessWidget {
  const MinabCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.onTap,
    this.gradientBorder = false,
    this.margin = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool gradientBorder;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(MinabRadii.card);
    final inner = Material(
      color: scheme.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: gradientBorder
            ? BorderRadius.circular(MinabRadii.card - 1.5)
            : radius,
        side: gradientBorder
            ? BorderSide.none
            : BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.5),
              ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Padding(padding: padding, child: child),
      ),
    );
    final Widget card = gradientBorder
        ? DecoratedBox(
            decoration: BoxDecoration(
              gradient: MinabGradients.primary(),
              borderRadius: radius,
            ),
            child: Padding(
              padding: const EdgeInsets.all(1.5),
              child: inner,
            ),
          )
        : inner;
    return Container(margin: margin, child: card);
  }
}

/// A section heading: an icon in a tinted rounded square, a semibold
/// title, an optional subtitle, and an optional trailing widget.
class MinabSectionHeader extends StatelessWidget {
  const MinabSectionHeader({
    super.key,
    required this.title,
    this.icon,
    this.trailing,
    this.subtitle,
  });

  final String title;
  final IconData? icon;
  final Widget? trailing;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      children: [
        if (icon != null) ...[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(MinabSpacing.md),
            ),
            child: Icon(icon, size: 20, color: scheme.onPrimaryContainer),
          ),
          const SizedBox(width: MinabSpacing.md),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (subtitle case final s?) ...[
                const SizedBox(height: 2),
                Text(
                  s,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Press feedback shared by the buttons: scale to 0.96 while pressed,
/// springing back on release. Skipped when animations are disabled.
class _PressScale extends StatefulWidget {
  const _PressScale({required this.child});

  final Widget child;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final disabled = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      onTapDown: (_) {
        if (!_pressed) setState(() => _pressed = true);
      },
      onTapUp: (_) {
        if (_pressed) setState(() => _pressed = false);
      },
      onTapCancel: () {
        if (_pressed) setState(() => _pressed = false);
      },
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: disabled ? Duration.zero : MinabMotion.fast,
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// The primary action button: filled, radius 16, at least 52px tall,
/// press-scale 0.96. While [loading], a small spinner replaces the icon
/// and the button is disabled.
class MinabPrimaryButton extends StatelessWidget {
  const MinabPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expanded = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = FilledButton.styleFrom(
      minimumSize: const Size(0, 52),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MinabRadii.button),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20),
    );
    // While loading, a small spinner replaces the icon. It stays a
    // real spinner even when animations are disabled: the sign-in form
    // shows it while Mozilla answers, and that state is asserted. A
    // loading button must therefore never be left loading across a
    // pumpAndSettle — the announcement panel clears its loading state
    // before it shows its fallback dialog instead.
    final Widget button = loading || icon != null
        ? FilledButton.icon(
            onPressed: loading ? null : onPressed,
            style: style,
            icon: loading
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.onPrimary,
                    ),
                  )
                : Icon(icon),
            label: Text(label),
          )
        : FilledButton(
            onPressed: onPressed,
            style: style,
            child: Text(label),
          );
    final Widget scaled = _PressScale(child: button);
    return expanded ? SizedBox(width: double.infinity, child: scaled) : scaled;
  }
}

/// The secondary action button: outlined, same sizing and press-scale
/// as [MinabPrimaryButton].
class MinabGhostButton extends StatelessWidget {
  const MinabGhostButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.expanded = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final style = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 52),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MinabRadii.button),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20),
    );
    final Widget button = icon != null
        ? OutlinedButton.icon(
            onPressed: onPressed,
            style: style,
            icon: Icon(icon),
            label: Text(label),
          )
        : OutlinedButton(
            onPressed: onPressed,
            style: style,
            child: Text(label),
          );
    final Widget scaled = _PressScale(child: button);
    return expanded ? SizedBox(width: double.infinity, child: scaled) : scaled;
  }
}

/// A pulsing placeholder block for content still loading. Pulses on a
/// 1.2s loop; static when animations are disabled.
class MinabSkeleton extends StatefulWidget {
  const MinabSkeleton({super.key, this.width, this.height, this.borderRadius = 12});

  final double? width;
  final double? height;
  final double borderRadius;

  @override
  State<MinabSkeleton> createState() => _MinabSkeletonState();
}

class _MinabSkeletonState extends State<MinabSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _dim = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _controller.addListener(() {
      // Flip the opacity target at the ends of each swing.
      final dim = _controller.value < 0.5;
      if (dim != _dim) setState(() => _dim = dim);
    });
  }

  // The pulse must never run while animations are disabled: a repeating
  // controller schedules frames forever, so a pumpAndSettle while a
  // skeleton is mounted would never finish. Start or stop it here,
  // where the MediaQuery is readable, instead of unconditionally in
  // initState.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      if (_controller.isAnimating) _controller.stop();
      if (_dim) setState(() => _dim = false);
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(widget.borderRadius),
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) return box;
    return AnimatedOpacity(
      opacity: _dim ? 0.45 : 1.0,
      duration: const Duration(milliseconds: 600),
      child: box,
    );
  }
}

/// A skeleton row for list loading: an avatar-sized block and two lines.
class MinabSkeletonRow extends StatelessWidget {
  const MinabSkeletonRow({super.key});

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        MinabSkeleton(width: 40, height: 40, borderRadius: 12),
        SizedBox(width: MinabSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              MinabSkeleton(height: 12),
              SizedBox(height: MinabSpacing.sm),
              MinabSkeleton(width: 140, height: 12),
            ],
          ),
        ),
      ],
    );
  }
}

/// A centered empty state: a 64px tinted circle icon, title, optional
/// subtitle, and an optional action widget.
class MinabEmptyState extends StatelessWidget {
  const MinabEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(MinabSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 28, color: scheme.primary),
            ),
            const SizedBox(height: MinabSpacing.lg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge,
            ),
            if (subtitle != null) ...[
              const SizedBox(height: MinabSpacing.sm),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: MinabSpacing.lg),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// A centered error state: an error icon in a tinted circle, the message,
/// and an optional retry button.
class MinabErrorState extends StatelessWidget {
  const MinabErrorState({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = 'Retry',
  });

  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(MinabSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: scheme.error.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.error_outline_rounded,
                size: 28,
                color: scheme.error,
              ),
            ),
            const SizedBox(height: MinabSpacing.lg),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: MinabSpacing.lg),
              FilledButton(
                onPressed: onRetry,
                child: Text(retryLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Staggered entrance: fade in while sliding up from 15% of the child's
/// height, delayed 45ms per index, over 350ms. A no-op when [enabled] is
/// false or the system disables animations.
///
/// The no-op matters: with animations off there is no `Animate` at all,
/// so no delayed start timer is left pending for a test to trip over.
/// Do NOT stagger a widget whose children keep paint-position state
/// across rebuilds — the servers page's location rows slide with
/// [_Slide] (servers_page.dart), and swapping this wrapper in or out
/// when the animation flag changes rebuilds the whole subtree below it,
/// throwing that state away. Those rows are left unstaggered instead.
extension MinabStagger on Widget {
  Widget staggerIn(int index, {bool enabled = true}) {
    return Builder(
      builder: (context) {
        if (!enabled || MediaQuery.disableAnimationsOf(context)) return this;
        return animate(
              delay: Duration(milliseconds: index * 45),
            )
            .fade(duration: const Duration(milliseconds: 350))
            .slideY(
              begin: 0.15,
              end: 0,
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
            );
      },
    );
  }
}

/// Shared page transitions.
abstract final class MinabPageTransitions {
  /// Fade in while sliding up 24px, 300ms, easeOutCubic.
  static Route<T> fadeSlide<T>(Widget page, {String? name}) {
    return PageRouteBuilder<T>(
      settings: RouteSettings(name: name),
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionDuration: const Duration(milliseconds: 300),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return AnimatedBuilder(
          animation: curved,
          builder: (context, child) => Opacity(
            opacity: curved.value,
            child: Transform.translate(
              offset: Offset(0, 24 * (1 - curved.value)),
              child: child,
            ),
          ),
          child: child,
        );
      },
    );
  }

  /// A plain fade, 250ms, easeOutCubic.
  static Route<T> fade<T>(Widget page) {
    return PageRouteBuilder<T>(
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionDuration: MinabMotion.medium,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          ),
          child: child,
        );
      },
    );
  }
}

/// The app theme, light and dark. Seed violet 0xFF5B5BD6 in both; dark
/// lightens the primary to 0xFF8B8CFF. Inter for Latin, Vazirmatn for
/// Persian/Arabic (see [languageFont]); other languages keep the platform
/// typography.
abstract final class MinabTheme {
  static ThemeData light(Locale locale) => _build(Brightness.light, locale);

  static ThemeData dark(Locale locale) => _build(Brightness.dark, locale);

  static ThemeData _build(Brightness brightness, Locale locale) {
    final dark = brightness == Brightness.dark;
    final font = languageFont(locale.languageCode);
    final scheme = ColorScheme.fromSeed(
      seedColor: _seedViolet,
      brightness: brightness,
    ).copyWith(
      surface: dark ? const Color(0xFF17181F) : Colors.white,
      onSurface: dark ? Colors.white : const Color(0xFF17181F),
      surfaceContainer: dark ? const Color(0xFF1F2029) : null,
      primary: dark ? _darkViolet : null,
    );
    final textTheme = _textTheme(font);
    return ThemeData(
      colorScheme: scheme,
      fontFamily: font,
      scaffoldBackgroundColor: dark
          ? const Color(0xFF0D0E14)
          : const Color(0xFFF4F4F9),
      textTheme: textTheme,
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MinabRadii.card),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: scheme.primaryContainer,
        indicatorShape: const StadiumBorder(),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: font,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: dark ? const Color(0xFF15161D) : const Color(0xFFECECF4),
        // NavigationRail replaces DefaultTextStyle, so retain the resolved
        // platform font instead of letting a null family choose a fallback.
        selectedLabelTextStyle: textTheme.labelLarge!.copyWith(
          fontSize: 15.5,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
        unselectedLabelTextStyle: textTheme.labelLarge!.copyWith(
          fontSize: 15.5,
          fontWeight: FontWeight.w600,
          color: scheme.onSurfaceVariant,
        ),
        selectedIconTheme: IconThemeData(
          size: 24,
          color: scheme.onSecondaryContainer,
        ),
        unselectedIconTheme: IconThemeData(
          size: 24,
          color: scheme.onSurfaceVariant,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MinabRadii.sheet),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        elevation: 0,
        showDragHandle: true,
        dragHandleColor: scheme.outlineVariant,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(MinabRadii.sheet),
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.onPrimary;
          }
          return scheme.outline;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return scheme.surfaceContainerHighest;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return scheme.outline;
        }),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MinabRadii.button),
            ),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MinabRadii.button),
        ),
        contentTextStyle: TextStyle(
          fontFamily: font,
          fontSize: 14,
          color: scheme.onInverseSurface,
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(MinabRadii.button),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(MinabRadii.button),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(MinabRadii.button),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.5),
        thickness: 1,
        space: 1,
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        iconColor: scheme.onSurfaceVariant,
        textColor: scheme.onSurface,
      ),
    );
  }

  /// Display 32/700 tight, headline 24/700, title 18/600, body 15/400,
  /// label 13/600; numbers use tabular figures so figures don't jump.
  static TextTheme _textTheme(String? font) {
    TextStyle style(
      double size,
      FontWeight weight, {
      double? height,
      double? letterSpacing,
      bool tabular = false,
    }) => TextStyle(
      fontFamily: font,
      fontSize: size,
      fontWeight: weight,
      height: height,
      letterSpacing: letterSpacing,
      fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
    );
    return TextTheme(
      displayLarge: style(32, FontWeight.w700, height: 1.1, letterSpacing: -0.5),
      displayMedium: style(28, FontWeight.w700, height: 1.15),
      displaySmall: style(24, FontWeight.w700, height: 1.2),
      headlineLarge: style(24, FontWeight.w700, height: 1.2),
      headlineMedium: style(22, FontWeight.w700, height: 1.25),
      headlineSmall: style(20, FontWeight.w700, height: 1.25),
      titleLarge: style(18, FontWeight.w600, height: 1.3),
      titleMedium: style(16, FontWeight.w600, height: 1.35),
      titleSmall: style(14, FontWeight.w600, height: 1.4),
      bodyLarge: style(16, FontWeight.w400, height: 1.5, tabular: true),
      bodyMedium: style(15, FontWeight.w400, height: 1.5, tabular: true),
      bodySmall: style(13, FontWeight.w400, height: 1.45, tabular: true),
      labelLarge: style(13, FontWeight.w600, height: 1.4, tabular: true),
      labelMedium: style(12, FontWeight.w600, height: 1.4),
      labelSmall: style(11, FontWeight.w600, height: 1.4),
    );
  }
}
