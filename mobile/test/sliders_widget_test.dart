import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tailpower_app/ui/core/app_theme.dart';
import 'package:tailpower_app/ui/features/control/widgets/horizontal_sleep_slider.dart';
import 'package:tailpower_app/ui/features/control/widgets/vertical_power_slider.dart';

void main() {
  testWidgets('VerticalPowerSlider fires shutdown on full downward drag', (
    tester,
  ) async {
    var shutdowns = 0;
    var restarts = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTailPowerTheme(Brightness.dark),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 150,
              child: VerticalPowerSlider(
                enabled: true,
                hint: '↓ off · ↑ restart',
                onShutdown: () => shutdowns++,
                onRestart: () => restarts++,
                onTapShutdown: () {},
                onTapRestart: () {},
              ),
            ),
          ),
        ),
      ),
    );

    final puck = find.byKey(const Key('vertical_power_puck'));
    expect(puck, findsOneWidget);

    // Partial drag should NOT trigger shutdown
    await tester.drag(puck, const Offset(0, 25));
    await tester.pumpAndSettle();
    expect(shutdowns, 0);
    expect(restarts, 0);

    // Full downward drag triggers shutdown
    await tester.drag(puck, const Offset(0, 110));
    await tester.pumpAndSettle();
    expect(shutdowns, 1);
    expect(restarts, 0);

    // Full upward drag triggers restart
    await tester.drag(puck, const Offset(0, -110));
    await tester.pumpAndSettle();
    expect(restarts, 1);
  });

  testWidgets('HorizontalSleepSlider fires sleep on full right drag', (
    tester,
  ) async {
    var sleeps = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTailPowerTheme(Brightness.light),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 340,
              child: HorizontalSleepSlider(
                enabled: true,
                label: 'Slide right to Sleep',
                onSleep: () => sleeps++,
                onTapSleep: () {},
              ),
            ),
          ),
        ),
      ),
    );

    final puck = find.byKey(const Key('horizontal_sleep_puck'));
    await tester.drag(puck, const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(sleeps, 0);

    await tester.drag(puck, const Offset(270, 0));
    await tester.pumpAndSettle();
    expect(sleeps, 1);
  });
}
