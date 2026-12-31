import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_theme.dart';
import '../../../core/glass_widgets.dart';

/// Frosted-glass vertical slider: swipe DOWN = Power Off, swipe UP = Restart.
class VerticalPowerSlider extends StatefulWidget {
  const VerticalPowerSlider({
    super.key,
    required this.enabled,
    required this.hint,
    required this.onShutdown,
    required this.onRestart,
    required this.onTapShutdown,
    required this.onTapRestart,
    this.onDragTintChanged,
  });

  final bool enabled;
  final String hint;
  final VoidCallback onShutdown;
  final VoidCallback onRestart;
  final VoidCallback onTapShutdown;
  final VoidCallback onTapRestart;
  final void Function(Color? color, double opacity, Alignment alignment)?
  onDragTintChanged;

  @override
  State<VerticalPowerSlider> createState() => _VerticalPowerSliderState();
}

class _VerticalPowerSliderState extends State<VerticalPowerSlider>
    with SingleTickerProviderStateMixin {
  static const double _trackHeight = 290;
  static const double _puckSize = 74;
  static const double _maxTravel = (_trackHeight - _puckSize) / 2 - 14;
  static const double _armThreshold = 0.72;

  late final AnimationController _springController;
  double _dy = 0;
  double _springStartDy = 0;
  String? _armed; // 'shutdown' | 'restart'

  @override
  void initState() {
    super.initState();
    _springController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() {
      final t = Curves.easeOutCubic.transform(_springController.value);
      setState(() {
        _dy = _springStartDy * (1.0 - t);
      });
    });
  }

  @override
  void dispose() {
    _springController.dispose();
    super.dispose();
  }

  double get _norm => (_dy / _maxTravel).clamp(-1.0, 1.0);

  void _onDragUpdate(DragUpdateDetails details) {
    if (!widget.enabled) return;
    _springController.stop();
    final c = TailPowerColors.of(context);
    setState(() {
      _dy = (_dy + details.delta.dy).clamp(-_maxTravel, _maxTravel);
    });
    final norm = _norm;
    if (norm >= _armThreshold) {
      if (_armed != 'shutdown') {
        HapticFeedback.selectionClick();
        _armed = 'shutdown';
      }
      widget.onDragTintChanged?.call(
        c.danger.withValues(alpha: 0.34),
        norm * 0.9,
        const Alignment(-0.4, 0.75),
      );
    } else if (norm <= -_armThreshold) {
      if (_armed != 'restart') {
        HapticFeedback.selectionClick();
        _armed = 'restart';
      }
      widget.onDragTintChanged?.call(
        c.amber.withValues(alpha: 0.32),
        (-norm) * 0.9,
        const Alignment(-0.4, -0.7),
      );
    } else {
      _armed = null;
      if (norm > 0.05) {
        widget.onDragTintChanged?.call(
          c.danger.withValues(alpha: 0.28),
          norm * 0.75,
          const Alignment(-0.4, 0.75),
        );
      } else if (norm < -0.05) {
        widget.onDragTintChanged?.call(
          c.amber.withValues(alpha: 0.26),
          (-norm) * 0.75,
          const Alignment(-0.4, -0.7),
        );
      } else {
        widget.onDragTintChanged?.call(null, 0, Alignment.center);
      }
    }
  }

  void _onDragEnd(DragEndDetails details) {
    if (!widget.enabled) return;
    final trigger = _armed;
    _armed = null;
    widget.onDragTintChanged?.call(null, 0, Alignment.center);
    _springStartDy = _dy;
    _springController.forward(from: 0);

    if (trigger == 'shutdown') {
      HapticFeedback.heavyImpact();
      widget.onShutdown();
    } else if (trigger == 'restart') {
      HapticFeedback.heavyImpact();
      widget.onRestart();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = TailPowerColors.of(context);
    final norm = _norm;
    final downP = norm > 0 ? norm : 0.0;
    final upP = norm < 0 ? -norm : 0.0;

    final puckBg = _armed == 'shutdown'
        ? c.danger
        : _armed == 'restart'
        ? c.amber
        : (c.isDark ? const Color(0x38FFFFFF) : const Color(0xBFFFFFFF));
    final puckFg = _armed == 'shutdown'
        ? Colors.white
        : _armed == 'restart'
        ? const Color(0xFF14110B)
        : c.text;

    return GlassSurface(
      borderRadius: 26,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 9),
      child: Opacity(
        opacity: widget.enabled ? 1.0 : 0.45,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Container(
                height: _trackHeight,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: c.well,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: c.border),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Up amber progress wash
                    Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                        height: (_trackHeight / 2) * upP,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              c.amber.withValues(alpha: 0.44),
                              c.amber.withValues(alpha: 0.06),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Down red progress wash
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        height: (_trackHeight / 2) * downP,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [
                              c.danger.withValues(alpha: 0.48),
                              c.danger.withValues(alpha: 0.06),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Top tap/label cap (Restart)
                    Positioned(
                      top: 8,
                      child: InkWell(
                        onTap: widget.enabled ? widget.onTapRestart : null,
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          child: Column(
                            children: [
                              Icon(
                                Icons.restart_alt_rounded,
                                size: 18,
                                color: c.amber,
                              ),
                              Text(
                                _armed == 'restart' ? 'Release!' : 'Restart',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: c.amber,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 66,
                      child: Icon(
                        Icons.keyboard_arrow_up_rounded,
                        size: 18,
                        color: c.muted.withValues(alpha: 0.55),
                      ),
                    ),
                    Positioned(
                      bottom: 66,
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: c.muted.withValues(alpha: 0.55),
                      ),
                    ),
                    // Bottom tap/label cap (Power Off)
                    Positioned(
                      bottom: 8,
                      child: InkWell(
                        onTap: widget.enabled ? widget.onTapShutdown : null,
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          child: Column(
                            children: [
                              Text(
                                _armed == 'shutdown' ? 'Release!' : 'Power Off',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: c.danger,
                                ),
                              ),
                              Icon(
                                Icons.power_settings_new_rounded,
                                size: 18,
                                color: c.danger,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Draggable Frosted-Glass Power Puck
                    Transform.translate(
                      offset: Offset(0, _dy),
                      child: Semantics(
                        slider: true,
                        label: 'Slide down to shut down, slide up to restart',
                        child: GestureDetector(
                          key: const Key('vertical_power_puck'),
                          onVerticalDragUpdate: _onDragUpdate,
                          onVerticalDragEnd: _onDragEnd,
                          onVerticalDragCancel: () {
                            _armed = null;
                            widget.onDragTintChanged?.call(
                              null,
                              0,
                              Alignment.center,
                            );
                            _springStartDy = _dy;
                            _springController.forward(from: 0);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 110),
                            width: _puckSize,
                            height: _puckSize,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: puckBg,
                              border: Border.all(
                                color: c.isDark
                                    ? const Color(0x4DFFFFFF)
                                    : const Color(0xFFFFFFFF),
                                width: 1.2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: _armed == 'shutdown'
                                      ? c.danger.withValues(alpha: 0.42)
                                      : _armed == 'restart'
                                      ? c.amber.withValues(alpha: 0.38)
                                      : const Color(0x40000000),
                                  blurRadius: 18,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Icon(
                              Icons.power_settings_new_rounded,
                              size: 30,
                              color: puckFg,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _armed == 'shutdown'
                  ? 'Release: Power Off'
                  : _armed == 'restart'
                  ? 'Release: Restart'
                  : widget.hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: _armed == 'shutdown'
                    ? c.danger
                    : _armed == 'restart'
                    ? c.amber
                    : c.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
