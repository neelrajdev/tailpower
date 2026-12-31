import 'package:material_ui/material_ui.dart';

import '../../../data/models/tailpower_models.dart';
import '../../core/app_theme.dart';
import '../../core/glass_widgets.dart';
import '../pairing/pair_scanner_view.dart';
import 'control_view_model.dart';
import 'widgets/horizontal_sleep_slider.dart';
import 'widgets/vertical_power_slider.dart';

class ControlView extends StatefulWidget {
  const ControlView({super.key, required this.viewModel});

  final ControlViewModel viewModel;

  @override
  State<ControlView> createState() => _ControlViewState();
}

class _ControlViewState extends State<ControlView> {
  final _tsCtrl = TextEditingController();
  final _wifiCtrl = TextEditingController();
  final _hotspotCtrl = TextEditingController();
  final _relayCtrl = TextEditingController();
  final _wolNameCtrl = TextEditingController();
  final _wolMacCtrl = TextEditingController();
  final _wolBcastCtrl = TextEditingController(text: '255.255.255.255');
  final _customMinCtrl = TextEditingController(text: '45');
  bool _customDelayOpen = false;
  int _lastToastSeq = 0;

  @override
  void initState() {
    super.initState();
    _syncControllers();
  }

  void _syncControllers() {
    final cfg = widget.viewModel.config;
    _tsCtrl.text = cfg.tailscaleUrl;
    _wifiCtrl.text = cfg.wifiUrl;
    _hotspotCtrl.text = cfg.hotspotUrl;
    _relayCtrl.text = cfg.relayUrl;
  }

  @override
  void dispose() {
    _tsCtrl.dispose();
    _wifiCtrl.dispose();
    _hotspotCtrl.dispose();
    _relayCtrl.dispose();
    _wolNameCtrl.dispose();
    _wolMacCtrl.dispose();
    _wolBcastCtrl.dispose();
    _customMinCtrl.dispose();
    super.dispose();
  }

  void _maybeShowToast(BuildContext context, ControlViewModel vm) {
    final msg = vm.toastMessage;
    if (msg == null || vm.toastSeq == _lastToastSeq) return;
    _lastToastSeq = vm.toastSeq;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final c = TailPowerColors.of(context);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            backgroundColor: c.glassStrong,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: vm.toastIsError ? c.danger : c.green,
                width: 1,
              ),
            ),
            content: Text(
              msg,
              style: TextStyle(color: c.text, fontWeight: FontWeight.w600),
            ),
          ),
        );
      vm.consumeToast();
    });
  }

  Future<void> _confirmAction(String action) async {
    final vm = widget.viewModel;
    final c = TailPowerColors.of(context);
    if (action == 'lock' && vm.delaySeconds == 0) {
      await vm.triggerPowerAction('lock');
      return;
    }
    final titleMap = {
      'shutdown': 'Shut down ${vm.config.deviceName}?',
      'restart': 'Restart ${vm.config.deviceName}?',
      'sleep': 'Sleep ${vm.config.deviceName}?',
    };
    final color = action == 'shutdown'
        ? c.danger
        : action == 'restart'
        ? c.amber
        : c.blue;
    final when = vm.delaySeconds > 0
        ? _formatDelay(vm.delaySeconds)
        : 'immediately';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.glassStrong,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: c.border),
        ),
        title: Text(titleMap[action] ?? action, style: TextStyle(color: c.text)),
        content: Text(
          'Your laptop will ${action == 'shutdown' ? 'power off' : action} $when.'
          '${vm.forceClose && (action == 'shutdown' || action == 'restart') ? '\n\nForce close is enabled — unsaved work may be lost.' : ''}',
          style: TextStyle(color: c.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: TextStyle(color: c.muted)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: color,
              foregroundColor: action == 'restart'
                  ? const Color(0xFF14110B)
                  : Colors.white,
            ),
            child: Text(
              vm.delaySeconds > 0
                  ? 'Schedule ${_compactDelay(vm.delaySeconds)}'
                  : action == 'shutdown'
                  ? 'Shut Down'
                  : action == 'restart'
                  ? 'Restart'
                  : 'Sleep',
            ),
          ),
        ],
      ),
    );
    if (ok == true) {
      await vm.triggerPowerAction(action);
    }
  }

  Future<void> _repairQR() async {
    final payload = await Navigator.of(context).push<PairPayload>(
      MaterialPageRoute(builder: (_) => const PairScannerView()),
    );
    if (payload != null) {
      await widget.viewModel.applyPairingPayload(payload);
      _syncControllers();
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final c = TailPowerColors.of(context);
    _maybeShowToast(context, vm);

    final snap = vm.snapshot;
    final pending = vm.pendingAction;
    final activePathHealth = vm.pathHealth[vm.activePath];
    final delayHint = vm.delaySeconds > 0
        ? '↓ off · ↑ restart (${_compactDelay(vm.delaySeconds)})'
        : '↓ off · ↑ restart${vm.forceClose ? ' (Force)' : ''}';

    return Scaffold(
      body: AmbientBackdrop(
        tintColor: vm.dragTintColor,
        tintOpacity: vm.dragTintOpacity,
        tintAlignment: vm.dragTintAlignment,
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: () async {
              await vm.probePaths();
              await vm.refreshStatus();
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
              children: [
                // Header
                Row(
                  children: [
                    const PowerBrandMark(size: 38, iconSize: 19),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            vm.config.deviceName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: c.text,
                            ),
                          ),
                          Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: !vm.online
                                      ? c.danger
                                      : pending != null
                                      ? c.amber
                                      : c.green,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                !vm.online
                                    ? 'Offline'
                                    : pending != null
                                    ? 'Action scheduled'
                                    : 'Online',
                                style: TextStyle(fontSize: 12, color: c.muted),
                              ),
                              if (snap?.dryRun == true) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.amberSoft,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'Dry Run',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: c.amber,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    _headerIcon(
                      c,
                      Icons.refresh_rounded,
                      'Refresh paths & status',
                      () async {
                        await vm.probePaths();
                        await vm.refreshStatus();
                      },
                    ),
                    const SizedBox(width: 6),
                    _headerIcon(
                      c,
                      c.isDark
                          ? Icons.light_mode_outlined
                          : Icons.dark_mode_outlined,
                      'Switch theme',
                      vm.cycleTheme,
                    ),
                    const SizedBox(width: 6),
                    _headerIcon(
                      c,
                      Icons.logout_rounded,
                      'Lock & sign out',
                      () => vm.signOut(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // 3-Way Connection Switcher Bar
                GlassSurface(
                  borderRadius: 15,
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    children: [
                      for (final kind in const [
                        ConnectionPathKind.tailscale,
                        ConnectionPathKind.wifi,
                        ConnectionPathKind.hotspot,
                      ])
                        Expanded(
                          child: _PathPill(
                            health: vm.pathHealth[kind]!,
                            active: vm.activePath == kind &&
                                vm.pathHealth[kind]!.up,
                            onTap: () => vm.selectPath(kind),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Pending Countdown Banner
                if (pending != null) ...[
                  GlassSurface(
                    borderRadius: 16,
                    backgroundColor: c.amberSoft,
                    borderColor: c.amber.withValues(alpha: 0.4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Scheduled ${pending.action}${pending.force ? ' (Force)' : ''}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: c.amber,
                                ),
                              ),
                              Text(
                                _formatCountdown(
                                  pending.executeAt
                                      .difference(DateTime.now())
                                      .inSeconds,
                                ),
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: c.text,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        FilledButton(
                          onPressed: vm.cancelScheduled,
                          style: FilledButton.styleFrom(
                            backgroundColor: c.text,
                            foregroundColor: c.bg,
                          ),
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Offline Quick Wake Banner
                if (!vm.online) ...[
                  GlassSurface(
                    borderRadius: 16,
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Laptop unreachable',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  color: c.text,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Wake it straight from your phone on Wi-Fi, or connect hotspot.',
                                style: TextStyle(fontSize: 12, color: c.muted),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: () => vm.wakeLaptop(),
                          style: FilledButton.styleFrom(
                            backgroundColor: c.greenSoft,
                            foregroundColor: c.green,
                          ),
                          child: const Text('Wake'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Above-the-fold Glass Gesture Deck
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 146,
                      child: VerticalPowerSlider(
                        enabled: vm.online,
                        hint: delayHint,
                        onShutdown: () => vm.triggerPowerAction('shutdown'),
                        onRestart: () => vm.triggerPowerAction('restart'),
                        onTapShutdown: () => _confirmAction('shutdown'),
                        onTapRestart: () => _confirmAction('restart'),
                        onDragTintChanged: (col, op, align) => vm.setDragTint(
                          color: col,
                          opacity: op,
                          alignment: align,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        children: [
                          GlassSurface(
                            borderRadius: 22,
                            child: Column(
                              children: [
                                _MetricRow(
                                  label: 'Battery',
                                  sub: snap?.battery.present == true
                                      ? (snap!.battery.charging
                                            ? 'Charging'
                                            : snap.battery.onAc
                                            ? 'AC'
                                            : 'Battery')
                                      : 'AC Power',
                                  value: snap?.battery.present == true &&
                                          snap!.battery.percent >= 0
                                      ? '${snap.battery.percent}%'
                                      : 'AC',
                                  progress: snap?.battery.present == true &&
                                          snap!.battery.percent >= 0
                                      ? snap.battery.percent / 100
                                      : 1.0,
                                  barColor: snap?.battery.present == true &&
                                          snap!.battery.percent <= 20 &&
                                          !snap.battery.charging
                                      ? c.danger
                                      : (snap?.battery.charging == true ||
                                            snap?.battery.present != true)
                                      ? c.green
                                      : c.blue,
                                ),
                                _divider(c),
                                _MetricRow(
                                  label: 'CPU',
                                  sub: snap?.os ?? '',
                                  value: snap == null
                                      ? '—'
                                      : '${snap.cpuPercent.toStringAsFixed(snap.cpuPercent >= 10 ? 0 : 1)}%',
                                  progress: (snap?.cpuPercent ?? 0) / 100,
                                  barColor: (snap?.cpuPercent ?? 0) >= 85
                                      ? c.amber
                                      : c.blue,
                                ),
                                _divider(c),
                                _MetricRow(
                                  label: 'Memory',
                                  sub: snap != null && snap.memory.totalMb > 0
                                      ? '${(snap.memory.usedMb / 1024).toStringAsFixed(1)}/${(snap.memory.totalMb / 1024).round()} GB'
                                      : '—',
                                  value: snap == null
                                      ? '—'
                                      : '${snap.memory.percent.round()}%',
                                  progress: (snap?.memory.percent ?? 0) / 100,
                                  barColor: (snap?.memory.percent ?? 0) >= 88
                                      ? c.amber
                                      : c.blue,
                                ),
                                _divider(c),
                                _MetricRow(
                                  label: 'Uptime',
                                  sub: snap?.activeUser ?? '—',
                                  value: snap == null
                                      ? '—'
                                      : _formatUptime(snap.uptimeSeconds),
                                  progress: null,
                                  barColor: c.blue,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          GlassSurface(
                            borderRadius: 16,
                            onTap: vm.online
                                ? () => vm.triggerPowerAction('lock')
                                : null,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Opacity(
                              opacity: vm.online ? 1 : 0.45,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.lock_outline_rounded,
                                    size: 19,
                                    color: c.green,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Lock Screen',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: c.text,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Horizontal Glass Sleep Slider
                HorizontalSleepSlider(
                  enabled: vm.online,
                  label: vm.delaySeconds > 0
                      ? 'Slide to Sleep (${_compactDelay(vm.delaySeconds)})'
                      : 'Slide right to Sleep',
                  onSleep: () => vm.triggerPowerAction('sleep'),
                  onTapSleep: () => _confirmAction('sleep'),
                  onDragTintChanged: (col, op, align) => vm.setDragTint(
                    color: col,
                    opacity: op,
                    alignment: align,
                  ),
                ),
                const SizedBox(height: 12),

                // Execution Options
                GlassSurface(
                  borderRadius: 20,
                  padding: const EdgeInsets.all(15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'EXECUTION OPTIONS',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: c.muted,
                        ),
                      ),
                      if (snap != null && snap.lastMessage.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          snap.lastMessage,
                          style: TextStyle(fontSize: 12, color: c.muted),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final opt in const [
                            (0, 'Now'),
                            (300, '5m'),
                            (900, '15m'),
                            (1800, '30m'),
                            (3600, '1h'),
                          ])
                            ChoiceChip(
                              label: Text(opt.$2),
                              selected:
                                  !_customDelayOpen && vm.delaySeconds == opt.$1,
                              onSelected: (_) {
                                setState(() => _customDelayOpen = false);
                                vm.setDelaySeconds(opt.$1);
                              },
                            ),
                          ChoiceChip(
                            label: const Text('Custom'),
                            selected: _customDelayOpen,
                            onSelected: (_) {
                              setState(() => _customDelayOpen = true);
                              final mins =
                                  int.tryParse(_customMinCtrl.text) ?? 45;
                              vm.setDelaySeconds(mins.clamp(1, 10080) * 60);
                            },
                          ),
                        ],
                      ),
                      if (_customDelayOpen) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            SizedBox(
                              width: 90,
                              child: TextField(
                                controller: _customMinCtrl,
                                keyboardType: TextInputType.number,
                                textAlign: TextAlign.center,
                                onChanged: (v) {
                                  final mins = int.tryParse(v) ?? 1;
                                  vm.setDelaySeconds(mins.clamp(1, 10080) * 60);
                                },
                                decoration: InputDecoration(
                                  isDense: true,
                                  filled: true,
                                  fillColor: c.well,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(color: c.border),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'minutes before executing',
                              style: TextStyle(fontSize: 13, color: c.muted),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 6),
                      Divider(color: c.border, height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Force close apps',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: c.text,
                                  ),
                                ),
                                Text(
                                  'Kills unresponsive programs immediately.',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: c.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch.adaptive(
                            value: vm.forceClose,
                            activeTrackColor: c.danger,
                            onChanged: vm.setForceClose,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Direct Phone Wake-on-LAN Card
                GlassSurface(
                  borderRadius: 20,
                  child: Theme(
                    data: Theme.of(context).copyWith(
                      dividerColor: Colors.transparent,
                    ),
                    child: ExpansionTile(
                      title: Text(
                        'WAKE-ON-LAN (DIRECT FROM PHONE)',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: c.muted,
                        ),
                      ),
                      subtitle: Text(
                        vm.config.wolMac.isNotEmpty
                            ? vm.config.wolMac
                            : 'Tap to wake over Wi-Fi or relay',
                        style: TextStyle(fontSize: 12, color: c.text),
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(15, 0, 15, 15),
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: () =>
                                    vm.wakeLaptop(preferRelay: false),
                                style: FilledButton.styleFrom(
                                  backgroundColor: c.greenSoft,
                                  foregroundColor: c.green,
                                ),
                                icon: const Icon(Icons.wifi_rounded, size: 18),
                                label: const Text('Wake (Wi-Fi)'),
                              ),
                            ),
                            if (vm.config.relayUrl.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: FilledButton.tonalIcon(
                                  onPressed: () =>
                                      vm.wakeLaptop(preferRelay: true),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: c.blueSoft,
                                    foregroundColor: c.blue,
                                  ),
                                  icon: const Icon(
                                    Icons.cloud_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Wake (Relay)'),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),
                        for (final dev in vm.config.localWolDevices)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        dev.name,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: c.text,
                                        ),
                                      ),
                                      Text(
                                        '${dev.mac} · ${dev.broadcast}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: c.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => vm.wakeCustomTarget(dev),
                                  child: const Text('Wake'),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () =>
                                      vm.removeLocalWolDevice(dev.id),
                                ),
                              ],
                            ),
                          ),
                        _compactField(c, _wolNameCtrl, 'Add Device Name', 'Gaming PC'),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: _compactField(
                                c,
                                _wolMacCtrl,
                                'MAC',
                                'AA:BB:CC:DD:EE:FF',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _compactField(
                                c,
                                _wolBcastCtrl,
                                'Broadcast',
                                '192.168.1.255',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          onPressed: () async {
                            if (_wolNameCtrl.text.trim().isEmpty ||
                                _wolMacCtrl.text.trim().isEmpty) {
                              return;
                            }
                            await vm.addLocalWolDevice(
                              name: _wolNameCtrl.text,
                              mac: _wolMacCtrl.text,
                              broadcast: _wolBcastCtrl.text,
                            );
                            _wolNameCtrl.clear();
                            _wolMacCtrl.clear();
                          },
                          child: const Text('Save WoL Device'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Settings: Connection Paths, Biometrics & QR Pairing
                GlassSurface(
                  borderRadius: 20,
                  child: Theme(
                    data: Theme.of(context).copyWith(
                      dividerColor: Colors.transparent,
                    ),
                    child: ExpansionTile(
                      title: Text(
                        'CONNECTION PATHS & SECURITY',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: c.muted,
                        ),
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(15, 0, 15, 15),
                      children: [
                        _compactField(c, _tsCtrl, 'Tailscale URL', 'http://100.x.y.z:9473'),
                        const SizedBox(height: 8),
                        _compactField(c, _wifiCtrl, 'Same Wi-Fi URL', 'http://192.168.1.42:9473'),
                        const SizedBox(height: 8),
                        _compactField(c, _hotspotCtrl, 'Phone Hotspot URL', 'http://172.20.10.3:9473'),
                        const SizedBox(height: 8),
                        _compactField(c, _relayCtrl, 'WoL Relay URL (optional)', 'http://100.x.y.z:9473'),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.tonal(
                            onPressed: () => vm.saveConnectionPaths(
                              tailscaleUrl: _tsCtrl.text,
                              wifiUrl: _wifiCtrl.text,
                              hotspotUrl: _hotspotCtrl.text,
                              relayUrl: _relayCtrl.text,
                            ),
                            child: const Text('Save Paths & Probe Now'),
                          ),
                        ),
                        if (vm.biometricsSupported) ...[
                          const SizedBox(height: 8),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Biometric unlock',
                              style: TextStyle(fontSize: 14, color: c.text),
                            ),
                            subtitle: Text(
                              'Require fingerprint or face on launch',
                              style: TextStyle(fontSize: 12, color: c.muted),
                            ),
                            value: vm.config.biometricEnabled,
                            onChanged: vm.setBiometricEnabled,
                          ),
                        ],
                        const SizedBox(height: 6),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _repairQR,
                            icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                            label: const Text('Re-pair with Laptop QR'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Center(
                  child: Text(
                    activePathHealth != null && activePathHealth.up
                        ? 'Via ${vm.activePath.label} · ${activePathHealth.latencyMs}ms · Android Widgets Ready'
                        : 'Searching Tailscale, Wi-Fi & Hotspot…',
                    style: TextStyle(fontSize: 11.5, color: c.muted),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _headerIcon(
    TailPowerColors c,
    IconData icon,
    String tooltip,
    VoidCallback onTap,
  ) {
    return GlassSurface(
      borderRadius: 11,
      onTap: onTap,
      child: Tooltip(
        message: tooltip,
        child: SizedBox(
          width: 36,
          height: 36,
          child: Icon(icon, size: 18, color: c.muted),
        ),
      ),
    );
  }

  Widget _divider(TailPowerColors c) => Divider(height: 1, color: c.border);

  Widget _compactField(
    TailPowerColors c,
    TextEditingController ctrl,
    String label,
    String hint,
  ) {
    return TextField(
      controller: ctrl,
      style: TextStyle(fontSize: 13, color: c.text),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        filled: true,
        fillColor: c.well,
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

  String _formatDelay(int sec) {
    if (sec <= 0) return 'immediately';
    if (sec < 60) return 'in ${sec}s';
    final m = (sec / 60).round();
    if (m < 60) return 'in ${m}m';
    final h = m ~/ 60;
    final rem = m % 60;
    return rem == 0 ? 'in ${h}h' : 'in ${h}h ${rem}m';
  }

  String _compactDelay(int sec) => _formatDelay(sec).replaceFirst('in ', '');

  String _formatCountdown(int sec) {
    final s = sec < 0 ? 0 : sec;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final r = s % 60;
    String p(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${p(m)}:${p(r)}' : '${p(m)}:${p(r)}';
  }

  String _formatUptime(int sec) {
    if (sec < 60) return '${sec}s';
    final d = sec ~/ 86400;
    final h = (sec % 86400) ~/ 3600;
    final m = (sec % 3600) ~/ 60;
    if (d > 0) return '${d}d ${h}h';
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }
}

class _PathPill extends StatelessWidget {
  const _PathPill({
    required this.health,
    required this.active,
    required this.onTap,
  });

  final PathHealth health;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = TailPowerColors.of(context);
    final meta = health.up
        ? '${health.latencyMs ?? 1}ms'
        : (health.url.isNotEmpty ? 'Off' : '—');
    return Material(
      color: active ? c.glassStrong : Colors.transparent,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: active ? Border.all(color: c.border) : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: health.up
                      ? c.green
                      : (health.url.isNotEmpty ? c.danger : c.muted.withValues(alpha: 0.45)),
                ),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  health.kind.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: active ? c.text : c.muted,
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Text(
                meta,
                style: TextStyle(
                  fontSize: 10,
                  color: c.muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({
    required this.label,
    required this.sub,
    required this.value,
    required this.progress,
    required this.barColor,
  });

  final String label;
  final String sub;
  final String value;
  final double? progress;
  final Color barColor;

  @override
  Widget build(BuildContext context) {
    final c = TailPowerColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                label.toUpperCase(),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: c.muted,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  sub,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: c.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: c.text,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (progress != null) ...[
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress!.clamp(0.0, 1.0),
                minHeight: 4,
                backgroundColor: c.well,
                valueColor: AlwaysStoppedAnimation(barColor),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
