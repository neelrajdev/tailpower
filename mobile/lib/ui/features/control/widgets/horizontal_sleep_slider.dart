import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_theme.dart';
import '../../../core/glass_widgets.dart';

/// Frosted-glass horizontal capsule slider: swipe RIGHT = Sleep.
class HorizontalSleepSlider extends StatefulWidget {
  const HorizontalSleepSlider({
    super.key,
    required this.enabled,
    required this.label,
    required this.onSleep,
    required this.onTapSleep,
    this.onDragTintChanged,
  });

  final bool enabled;
  final String label;
  final VoidCallback onSleep;
  final VoidCallback onTapSleep;
  final void Function(Color? color, double opacity, Alignment alignment)?
  onDragTintChanged;

  @override
  State<HorizontalSleepSlider> createState() => _HorizontalSleepSliderState();
}

class _HorizontalSleepSliderState extends State<HorizontalSleepSlider>
    with SingleTickerProviderStateMixin {
  static const double _height = 64;
  static const double _puckSize = 52;
  static const double _pad = 6;
  static const double _armThreshold = 0.72;

  late final AnimationController _spring;
  double _dx = 0;
  double _startDx = 0;
  bool _armed = false;

  @override
  void initState() {
    super.initState();
    _spring = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() {
      final t = Curves.easeOutCubic.transform(_spring.value);
      setState(() => _dx = _startDx * (1.0 - t));
    });
  }

  @override
  void dispose() {
    _spring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = TailPowerColors.of(context);
    return GlassSurface(
      borderRadius: 999,
      padding: const EdgeInsets.all(_pad),
      child: Opacity(
        opacity: widget.enabled ? 1.0 : 0.45,
        child: SizedBox(
          height: _height - _pad * 2,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxTravel = (constraints.maxWidth - _puckSize).clamp(
                60.0,
                500.0,
              );
              final progress = (_dx / maxTravel).clamp(0.0, 1.0);

              return Stack(
                alignment: Alignment.centerLeft,
                children: [
                  // Blue shimmer fill trailing behind thumb
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      width: _puckSize + _dx,
                      height: _puckSize,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            c.blue.withValues(alpha: 0.36 * progress),
                            c.blue.withValues(alpha: 0.12 * progress),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: InkWell(
                      onTap: widget.enabled ? widget.onTapSleep : null,
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 10,
                        ),
                        child: Text(
                          _armed ? 'Release to Sleep' : '${widget.label}  ››',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: _armed ? c.blue : c.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Transform.translate(
                    offset: Offset(_dx, 0),
                    child: Semantics(
                      slider: true,
                      label: 'Slide right to sleep laptop',
                      child: GestureDetector(
                        key: const Key('horizontal_sleep_puck'),
                        onHorizontalDragUpdate: (details) {
                          if (!widget.enabled) return;
                          _spring.stop();
                          setState(() {
                            _dx = (_dx + details.delta.dx).clamp(0.0, maxTravel);
                          });
                          final p = _dx / maxTravel;
                          widget.onDragTintChanged?.call(
                            c.blue.withValues(alpha: 0.3),
                            p * 0.85,
                            const Alignment(0.55, 0.2),
                          );
                          if (p >= _armThreshold) {
                            if (!_armed) {
                              HapticFeedback.selectionClick();
                              _armed = true;
                            }
                          } else {
                            _armed = false;
                          }
                        },
                        onHorizontalDragEnd: (_) {
                          if (!widget.enabled) return;
                          final trigger = _armed;
                          _armed = false;
                          widget.onDragTintChanged?.call(
                            null,
                            0,
                            Alignment.center,
                          );
                          _startDx = _dx;
                          _spring.forward(from: 0);
                          if (trigger) {
                            HapticFeedback.mediumImpact();
                            widget.onSleep();
                          }
                        },
                        onHorizontalDragCancel: () {
                          _armed = false;
                          widget.onDragTintChanged?.call(
                            null,
                            0,
                            Alignment.center,
                          );
                          _startDx = _dx;
                          _spring.forward(from: 0);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 110),
                          width: _puckSize,
                          height: _puckSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _armed
                                ? c.blue
                                : (c.isDark
                                      ? const Color(0x3DFFFFFF)
                                      : const Color(0xD9FFFFFF)),
                            border: Border.all(
                              color: c.isDark
                                  ? const Color(0x4DFFFFFF)
                                  : Colors.white,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: _armed
                                    ? c.blue.withValues(alpha: 0.42)
                                    : const Color(0x33000000),
                                blurRadius: 14,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.bedtime_rounded,
                            size: 22,
                            color: _armed ? Colors.white : c.blue,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
