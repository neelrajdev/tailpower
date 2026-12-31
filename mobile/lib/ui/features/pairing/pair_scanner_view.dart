import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../data/models/tailpower_models.dart';
import '../../core/app_theme.dart';
import '../../core/glass_widgets.dart';

class PairScannerView extends StatefulWidget {
  const PairScannerView({super.key});

  @override
  State<PairScannerView> createState() => _PairScannerViewState();
}

class _PairScannerViewState extends State<PairScannerView> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  final _pasteController = TextEditingController();
  bool _handled = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    _pasteController.dispose();
    super.dispose();
  }

  void _tryPair(String raw) {
    if (_handled) return;
    final payload = PairPayload.tryParse(raw);
    if (payload == null) {
      setState(() {
        _error = 'Not a valid TailPower pairing QR/link. Run `tailpower pair` on your laptop.';
      });
      return;
    }
    _handled = true;
    Navigator.of(context).pop(payload);
  }

  @override
  Widget build(BuildContext context) {
    final c = TailPowerColors.of(context);
    return Scaffold(
      body: AmbientBackdrop(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    GlassSurface(
                      borderRadius: 12,
                      onTap: () => Navigator.of(context).pop(),
                      padding: const EdgeInsets.all(9),
                      child: Icon(Icons.arrow_back_rounded, size: 20, color: c.text),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Pair with Laptop',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: c.text,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        MobileScanner(
                          controller: _controller,
                          onDetect: (capture) {
                            for (final barcode in capture.barcodes) {
                              final raw = barcode.rawValue;
                              if (raw != null && raw.isNotEmpty) {
                                _tryPair(raw);
                                break;
                              }
                            }
                          },
                          errorBuilder: (context, error) {
                            return Container(
                              color: c.well,
                              padding: const EdgeInsets.all(24),
                              child: Center(
                                child: Text(
                                  'Camera unavailable (${error.errorCode.name}).\nPaste the pairing link below instead.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: c.muted, fontSize: 14),
                                ),
                              ),
                            );
                          },
                        ),
                        Center(
                          child: Container(
                            width: 220,
                            height: 220,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.78),
                                width: 2.5,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          bottom: 14,
                          left: 16,
                          right: 16,
                          child: GlassSurface(
                            borderRadius: 14,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Text(
                              'Run `tailpower pair` on your laptop and scan the QR code.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12.5, color: c.text),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                GlassSurface(
                  borderRadius: 18,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _pasteController,
                        style: TextStyle(fontSize: 13, color: c.text),
                        decoration: InputDecoration(
                          labelText: 'Or paste tailpower://pair link',
                          labelStyle: TextStyle(color: c.muted, fontSize: 13),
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
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _error!,
                          style: TextStyle(fontSize: 12.5, color: c.danger),
                        ),
                      ],
                      const SizedBox(height: 10),
                      FilledButton(
                        onPressed: () => _tryPair(_pasteController.text),
                        style: FilledButton.styleFrom(
                          backgroundColor: c.blue,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('Pair via Link'),
                      ),
                    ],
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
