import 'package:material_ui/material_ui.dart';

import 'data/repositories/laptop_repository.dart';
import 'data/services/api_service.dart';
import 'data/services/biometric_service.dart';
import 'data/services/native_bridge_service.dart';
import 'data/services/storage_service.dart';
import 'data/services/wol_service.dart';
import 'ui/core/app_theme.dart';
import 'ui/core/glass_widgets.dart';
import 'ui/features/auth/login_view.dart';
import 'ui/features/control/control_view.dart';
import 'ui/features/control/control_view_model.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final repo = LaptopRepository(
    api: ApiService(),
    wol: const WolService(),
    storage: StorageService(),
    biometrics: BiometricService(),
    nativeBridge: NativeBridgeService(),
  );
  final vm = ControlViewModel(repository: repo);
  runApp(TailPowerApp(viewModel: vm));
}

class TailPowerApp extends StatefulWidget {
  const TailPowerApp({super.key, required this.viewModel});

  final ControlViewModel viewModel;

  @override
  State<TailPowerApp> createState() => _TailPowerAppState();
}

class _TailPowerAppState extends State<TailPowerApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.viewModel.initialize();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.viewModel.resumePolling();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      widget.viewModel.pausePolling();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        return MaterialApp(
          title: 'TailPower',
          debugShowCheckedModeBanner: false,
          themeMode: widget.viewModel.flutterThemeMode,
          theme: buildTailPowerTheme(Brightness.light),
          darkTheme: buildTailPowerTheme(Brightness.dark),
          home: switch (widget.viewModel.stage) {
            AppStage.loading => const Scaffold(
              body: AmbientBackdrop(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PowerBrandMark(size: 62, iconSize: 30),
                      SizedBox(height: 14),
                      Text('TailPower'),
                    ],
                  ),
                ),
              ),
            ),
            AppStage.login => LoginView(viewModel: widget.viewModel),
            AppStage.control => ControlView(viewModel: widget.viewModel),
          },
        );
      },
    );
  }
}
