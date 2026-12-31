import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

class AmbientBackdrop extends StatelessWidget {
  const AmbientBackdrop({
    super.key,
    required this.child,
    this.tintColor,
    this.tintOpacity = 0.0,
    this.tintAlignment = Alignment.center,
  });

  final Widget child;
  final Color? tintColor;
  final double tintOpacity;
  final Alignment tintAlignment;

  @override
  Widget build(BuildContext context) {
    final c = TailPowerColors.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: c.bg,
            gradient: RadialGradient(
              center: const Alignment(-0.75, 0.58),
              radius: 1.0,
              colors: [c.ambient1, Colors.transparent],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.85, -0.68),
              radius: 0.95,
              colors: [c.ambient2, Colors.transparent],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.0, -0.9),
              radius: 0.75,
              colors: [c.ambient3, Colors.transparent],
            ),
          ),
        ),
        if (tintColor != null && tintOpacity > 0.01)
          IgnorePointer(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 90),
              opacity: tintOpacity.clamp(0.0, 1.0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: tintAlignment,
                    radius: 1.05,
                    colors: [tintColor!, Colors.transparent],
                  ),
                ),
              ),
            ),
          ),
        child,
      ],
    );
  }
}

class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = 22,
    this.padding = EdgeInsets.zero,
    this.backgroundColor,
    this.borderColor,
    this.blurSigma = 20,
    this.onTap,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final Color? borderColor;
  final double blurSigma;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = TailPowerColors.of(context);
    final radius = BorderRadius.circular(borderRadius);
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor ?? c.glass,
        borderRadius: radius,
        border: Border.all(color: borderColor ?? c.border, width: 1),
        boxShadow: [
          BoxShadow(
            color: c.isDark ? const Color(0x45000000) : const Color(0x140F172A),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );

    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: onTap != null
            ? Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onTap,
                  borderRadius: radius,
                  child: content,
                ),
              )
            : content,
      ),
    );
  }
}

class PowerBrandMark extends StatelessWidget {
  const PowerBrandMark({super.key, this.size = 38, this.iconSize = 19});

  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final c = TailPowerColors.of(context);
    return GlassSurface(
      borderRadius: size * 0.31,
      child: SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Icon(
            Icons.power_settings_new_rounded,
            size: iconSize,
            color: c.danger,
          ),
        ),
      ),
    );
  }
}
