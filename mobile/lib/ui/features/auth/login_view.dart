import 'package:material_ui/material_ui.dart';

import '../../../data/models/tailpower_models.dart';
import '../../core/app_theme.dart';
import '../../core/glass_widgets.dart';
import '../control/control_view_model.dart';
import '../pairing/pair_scanner_view.dart';

class LoginView extends StatefulWidget {
  const LoginView({super.key, required this.viewModel});

  final ControlViewModel viewModel;

  @override
  State<LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<LoginView> {
  final _pinController = TextEditingController();
  final _tsController = TextEditingController();
  final _wifiController = TextEditingController();
  final _hotspotController = TextEditingController();
  bool _rememberPin = true;
  bool _showEndpoints = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.viewModel.config;
    _tsController.text = cfg.tailscaleUrl;
    _wifiController.text = cfg.wifiUrl;
    _hotspotController.text = cfg.hotspotUrl;
    _showEndpoints = !cfg.hasAnyEndpoint;
  }

  @override
  void dispose() {
    _pinController.dispose();
    _tsController.dispose();
    _wifiController.dispose();
    _hotspotController.dispose();
    super.dispose();
  }

  Future<void> _openScanner() async {
    final payload = await Navigator.of(context).push<PairPayload>(
      MaterialPageRoute(builder: (_) => const PairScannerView()),
    );
    if (payload != null) {
      await widget.viewModel.applyPairingPayload(payload);
    }
  }

  Future<void> _submit() async {
    if (_showEndpoints) {
      await widget.viewModel.saveConnectionPaths(
        tailscaleUrl: _tsController.text,
        wifiUrl: _wifiController.text,
        hotspotUrl: _hotspotController.text,
      );
    }
    await widget.viewModel.loginWithPin(
      _pinController.text,
      rememberPin: _rememberPin,
    );
  }

  void _appendKey(String key) {
    widget.viewModel.clearError();
    if (key == 'clear') {
      _pinController.clear();
    } else if (key == 'back') {
      final t = _pinController.text;
      if (t.isNotEmpty) {
        _pinController.text = t.substring(0, t.length - 1);
      }
    } else if (_pinController.text.length < 64) {
      _pinController.text = _pinController.text + key;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = TailPowerColors.of(context);
    final vm = widget.viewModel;
    final canBio =
        vm.biometricsSupported &&
        vm.config.biometricEnabled &&
        (vm.config.token.isNotEmpty || vm.config.savedPin.isNotEmpty);

    return Scaffold(
      body: AmbientBackdrop(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: PowerBrandMark(size: 62, iconSize: 30)),
                    const SizedBox(height: 12),
                    Text(
                      'TailPower',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      vm.config.hasAnyEndpoint
                          ? vm.config.deviceName
                          : 'Connect to your Windows laptop',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: c.muted),
                    ),
                    const SizedBox(height: 18),

                    // One-tap QR Pairing CTA
                    GlassSurface(
                      borderRadius: 16,
                      onTap: _openScanner,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.qr_code_scanner_rounded, color: c.blue),
                          const SizedBox(width: 10),
                          Text(
                            'Scan Laptop QR Code to Pair',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: c.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    GlassSurface(
                      borderRadius: 22,
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InkWell(
                            onTap: () => setState(
                              () => _showEndpoints = !_showEndpoints,
                            ),
                            borderRadius: BorderRadius.circular(10),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'LAPTOP ENDPOINTS',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.6,
                                      color: c.muted,
                                    ),
                                  ),
                                  Icon(
                                    _showEndpoints
                                        ? Icons.expand_less_rounded
                                        : Icons.expand_more_rounded,
                                    color: c.muted,
                                    size: 20,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_showEndpoints) ...[
                            const SizedBox(height: 8),
                            _urlField(
                              c,
                              _tsController,
                              'Tailscale URL',
                              'http://100.x.y.z:9473',
                            ),
                            const SizedBox(height: 8),
                            _urlField(
                              c,
                              _wifiController,
                              'Same Wi-Fi URL',
                              'http://192.168.1.42:9473',
                            ),
                            const SizedBox(height: 8),
                            _urlField(
                              c,
                              _hotspotController,
                              'Phone Hotspot URL',
                              'http://172.20.10.3:9473',
                            ),
                            const SizedBox(height: 12),
                          ],

                          TextField(
                            controller: _pinController,
                            obscureText: true,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 20,
                              letterSpacing: 6,
                              fontWeight: FontWeight.w600,
                              color: c.text,
                            ),
                            onSubmitted: (_) => _submit(),
                            decoration: InputDecoration(
                              hintText: 'Enter PIN',
                              hintStyle: TextStyle(
                                letterSpacing: 1,
                                fontSize: 15,
                                color: c.muted,
                              ),
                              filled: true,
                              fillColor: c.well,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(color: c.border),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(color: c.border),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 12,
                              ),
                            ),
                          ),

                          if (vm.errorMessage != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: c.dangerSoft,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                vm.errorMessage!,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: c.danger,
                                ),
                              ),
                            ),
                          ],

                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Checkbox(
                                value: _rememberPin,
                                onChanged: (v) =>
                                    setState(() => _rememberPin = v ?? true),
                                activeColor: c.blue,
                              ),
                              Expanded(
                                child: Text(
                                  'Remember PIN securely on this phone',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: c.muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),

                          Row(
                            children: [
                              Expanded(
                                child: FilledButton(
                                  onPressed: vm.busy ? null : _submit,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: c.text,
                                    foregroundColor: c.bg,
                                    minimumSize: const Size.fromHeight(48),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                  ),
                                  child: Text(
                                    vm.busy ? 'Connecting…' : 'Unlock Controls',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              if (canBio) ...[
                                const SizedBox(width: 8),
                                IconButton.filledTonal(
                                  onPressed: vm.unlockWithBiometrics,
                                  tooltip: 'Unlock with Fingerprint / Face',
                                  style: IconButton.styleFrom(
                                    minimumSize: const Size(48, 48),
                                    backgroundColor: c.blueSoft,
                                    foregroundColor: c.blue,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                  ),
                                  icon: const Icon(Icons.fingerprint_rounded),
                                ),
                              ],
                            ],
                          ),

                          const SizedBox(height: 12),
                          _NumericKeypad(onKey: _appendKey),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Tailscale · Same Wi-Fi · Phone Hotspot',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: c.muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _urlField(
    TailPowerColors c,
    TextEditingController ctrl,
    String label,
    String hint,
  ) {
    return TextField(
      controller: ctrl,
      keyboardType: TextInputType.url,
      style: TextStyle(fontSize: 13, color: c.text),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: TextStyle(fontSize: 12.5, color: c.muted),
        hintStyle: TextStyle(fontSize: 12, color: c.muted.withValues(alpha: 0.6)),
        filled: true,
        fillColor: c.well,
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(color: c.border),
        ),
      ),
    );
  }
}

class _NumericKeypad extends StatelessWidget {
  const _NumericKeypad({required this.onKey});

  final ValueChanged<String> onKey;

  @override
  Widget build(BuildContext context) {
    final c = TailPowerColors.of(context);
    const keys = [
      '1', '2', '3',
      '4', '5', '6',
      '7', '8', '9',
      'clear', '0', 'back',
    ];
    return GridView.count(
      crossAxisCount: 3,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 2.05,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        for (final k in keys)
          Material(
            color: c.well,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onKey(k),
              child: Center(
                child: k == 'back'
                    ? Icon(Icons.backspace_outlined, size: 19, color: c.muted)
                    : Text(
                        k == 'clear' ? 'Clear' : k,
                        style: TextStyle(
                          fontSize: k == 'clear' ? 13 : 19,
                          fontWeight: FontWeight.w700,
                          color: k == 'clear' ? c.muted : c.text,
                        ),
                      ),
              ),
            ),
          ),
      ],
    );
  }
}
