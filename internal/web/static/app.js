(() => {
  'use strict';

  const STORAGE_TOKEN = 'tailpower_session_token';
  const STORAGE_PATHS = 'tailpower_paths_v2';
  const STORAGE_THEME = 'tailpower_theme';
  const PATH_ORDER = ['tailscale', 'wifi', 'hotspot'];

  const state = {
    authenticated: false,
    sessionToken: sessionStorage.getItem(STORAGE_TOKEN) || '',
    mode: 'laptop',
    deviceName: 'Laptop',
    dryRun: false,
    relayURL: '',
    online: false,
    pending: null,
    pollTimer: null,
    countdownTimer: null,
    probeTimer: null,
    selfLAN: null,
    toastQueue: [],
    lastFocusedBeforeToast: null,
    activePath: 'tailscale',
    manualPath: null,
    paths: {
      tailscale: { url: '', up: false, latencyMs: null },
      wifi: { url: '', up: false, latencyMs: null },
      hotspot: { url: '', up: false, latencyMs: null },
    },
  };

  const el = {
    dragTint: document.getElementById('drag-tint'),
    loading: document.getElementById('view-loading'),
    login: document.getElementById('view-login'),
    app: document.getElementById('view-app'),
    loginForm: document.getElementById('login-form'),
    loginDeviceLabel: document.getElementById('login-device-label'),
    loginNetInfo: document.getElementById('login-net-info'),
    loginError: document.getElementById('login-error'),
    pinInput: document.getElementById('pin-input'),
    loginSubmit: document.getElementById('login-submit'),
    deviceTitle: document.getElementById('device-title'),
    connDot: document.getElementById('conn-dot'),
    connLabel: document.getElementById('conn-label'),
    dryRunBadge: document.getElementById('dry-run-badge'),
    relayBadge: document.getElementById('relay-badge'),
    btnRefresh: document.getElementById('btn-refresh'),
    btnTheme: document.getElementById('btn-theme'),
    btnLogout: document.getElementById('btn-logout'),
    pathPills: {
      tailscale: document.getElementById('path-tailscale'),
      wifi: document.getElementById('path-wifi'),
      hotspot: document.getElementById('path-hotspot'),
    },
    pathMetas: {
      tailscale: document.getElementById('meta-tailscale'),
      wifi: document.getElementById('meta-wifi'),
      hotspot: document.getElementById('meta-hotspot'),
    },
    offlineBanner: document.getElementById('offline-banner'),
    relayJumpLink: document.getElementById('relay-jump-link'),
    pendingBanner: document.getElementById('pending-banner'),
    pendingActionLabel: document.getElementById('pending-action-label'),
    pendingTimer: document.getElementById('pending-timer'),
    btnCancelScheduled: document.getElementById('btn-cancel-scheduled'),
    powerSection: document.getElementById('power-section'),
    telemetrySection: document.getElementById('telemetry-section'),
    statBattery: document.getElementById('stat-battery'),
    statBatterySub: document.getElementById('stat-battery-sub'),
    progBattery: document.getElementById('prog-battery'),
    statCPU: document.getElementById('stat-cpu'),
    progCPU: document.getElementById('prog-cpu'),
    statRAM: document.getElementById('stat-ram'),
    statRAMSub: document.getElementById('stat-ram-sub'),
    progRAM: document.getElementById('prog-ram'),
    statUptime: document.getElementById('stat-uptime'),
    statUser: document.getElementById('stat-user'),
    statOS: document.getElementById('stat-os'),
    lastEventText: document.getElementById('last-event-text'),
    vTrack: document.getElementById('vslider-track'),
    vPuck: document.getElementById('vslider-puck'),
    vHint: document.getElementById('vslider-status-hint'),
    labelCapUp: document.getElementById('label-cap-up'),
    labelCapDown: document.getElementById('label-cap-down'),
    hTrack: document.getElementById('hslider-track'),
    hPuck: document.getElementById('hslider-puck'),
    hLabel: document.getElementById('hslider-label'),
    btnShutdown: document.getElementById('btn-shutdown'),
    btnRestart: document.getElementById('btn-restart'),
    btnSleep: document.getElementById('btn-sleep'),
    btnLock: document.getElementById('btn-lock'),
    customDelayRow: document.getElementById('custom-delay-row'),
    customMinutes: document.getElementById('custom-minutes'),
    forceToggle: document.getElementById('force-toggle'),
    pathsForm: document.getElementById('paths-form'),
    pathsSummaryMeta: document.getElementById('paths-summary-meta'),
    cfgWiFiURL: document.getElementById('cfg-wifi-url'),
    cfgHotspotURL: document.getElementById('cfg-hotspot-url'),
    cfgRelayURL: document.getElementById('cfg-relay-url'),
    wolDetails: document.getElementById('wol-details'),
    wolSummaryMeta: document.getElementById('wol-summary-meta'),
    selfLanBox: document.getElementById('self-lan-box'),
    selfMAC: document.getElementById('self-mac'),
    selfBcast: document.getElementById('self-bcast'),
    btnCopyWoL: document.getElementById('btn-copy-wol'),
    wolList: document.getElementById('wol-list'),
    wolAddForm: document.getElementById('wol-add-form'),
    wolName: document.getElementById('wol-name'),
    wolMAC: document.getElementById('wol-mac'),
    wolBcast: document.getElementById('wol-bcast'),
    wolHostURL: document.getElementById('wol-hosturl'),
    footerActivePath: document.getElementById('footer-active-path'),
    footerUpdated: document.getElementById('footer-updated'),
    confirmDialog: document.getElementById('confirm-dialog'),
    confirmIcon: document.getElementById('confirm-icon'),
    confirmTitle: document.getElementById('confirm-title'),
    confirmDesc: document.getElementById('confirm-desc'),
    confirmWarning: document.getElementById('confirm-warning'),
    confirmOkBtn: document.getElementById('confirm-ok-btn'),
    toastRegion: document.getElementById('toast-region'),
    srAnnouncer: document.getElementById('sr-announcer'),
  };

  let pendingConfirmAction = null;

  function vibrate(pattern) {
    if (typeof navigator.vibrate === 'function') {
      try { navigator.vibrate(pattern); } catch (_) {}
    }
  }

  // Theme support
  function initTheme() {
    const saved = localStorage.getItem(STORAGE_THEME);
    if (saved === 'light' || saved === 'dark') {
      document.documentElement.setAttribute('data-theme', saved);
    }
    window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => {
      if (!localStorage.getItem(STORAGE_THEME)) {
        document.documentElement.removeAttribute('data-theme');
      }
    });
  }

  function cycleTheme() {
    const cur = document.documentElement.getAttribute('data-theme');
    const prefersDark = window.matchMedia('(prefers-color-scheme: dark)').matches;
    const next = !cur ? (prefersDark ? 'light' : 'dark') : (cur === 'dark' ? 'light' : 'dark');
    document.documentElement.setAttribute('data-theme', next);
    localStorage.setItem(STORAGE_THEME, next);
    showToast(`Switched to ${next} theme`, 'ok', 2000);
  }

  function initSwitchFallback() {
    if (!('switch' in HTMLInputElement.prototype)) {
      el.forceToggle.classList.add('is-fallback');
      el.forceToggle.setAttribute('role', 'switch');
    }
  }

  function initDialogFallback() {
    const dlg = el.confirmDialog;
    if (!('closedBy' in HTMLDialogElement.prototype)) {
      dlg.addEventListener('click', (event) => {
        if (event.target !== dlg) return;
        const rect = dlg.getBoundingClientRect();
        const inside = (
          rect.top <= event.clientY &&
          event.clientY <= rect.top + rect.height &&
          rect.left <= event.clientX &&
          event.clientX <= rect.left + rect.width
        );
        if (!inside) dlg.close('cancel');
      });
    }
    dlg.addEventListener('close', () => {
      const choice = dlg.returnValue;
      const action = pendingConfirmAction;
      pendingConfirmAction = null;
      if (choice === 'confirm' && action) {
        executePowerAction(action.type, action.delaySeconds, action.force);
      }
      if (state.toastQueue.length > 0) {
        const queued = state.toastQueue.shift();
        renderToast(queued.message, queued.kind, queued.timeoutMs);
      }
    });
  }

  function announce(message) {
    if (typeof document.ariaNotify === 'function') {
      try {
        document.ariaNotify(message);
        return;
      } catch (_) {}
    }
    el.srAnnouncer.textContent = '';
    requestAnimationFrame(() => {
      el.srAnnouncer.textContent = message;
    });
  }

  function showToast(message, kind = 'info', timeoutMs = 3800) {
    if (el.confirmDialog.open) {
      state.toastQueue.push({ message, kind, timeoutMs });
      return;
    }
    renderToast(message, kind, timeoutMs);
  }

  function renderToast(message, kind, timeoutMs) {
    const toast = document.createElement('div');
    toast.setAttribute('popover', 'manual');
    toast.className = 'toast-item';
    if (kind === 'error') toast.classList.add('is-error');
    if (kind === 'ok') toast.classList.add('is-ok');
    const toastId = 'toast-' + Math.random().toString(36).slice(2, 9);
    toast.id = toastId;

    const text = document.createElement('span');
    text.textContent = message;

    const closeBtn = document.createElement('button');
    closeBtn.type = 'button';
    closeBtn.className = 'toast-close';
    closeBtn.setAttribute('popovertarget', toastId);
    closeBtn.setAttribute('popovertargetaction', 'hide');
    closeBtn.setAttribute('aria-label', 'Dismiss notification');
    closeBtn.textContent = '×';

    let timer = null;
    const removeToast = () => {
      if (timer) clearTimeout(timer);
      const wasFocused = toast.contains(document.activeElement);
      try {
        if (toast.matches(':popover-open')) toast.hidePopover();
      } catch (_) {}
      toast.remove();
      if (wasFocused && state.lastFocusedBeforeToast && document.contains(state.lastFocusedBeforeToast)) {
        state.lastFocusedBeforeToast.focus();
      }
    };

    closeBtn.addEventListener('click', (e) => {
      e.preventDefault();
      removeToast();
    });

    toast.appendChild(text);
    toast.appendChild(closeBtn);
    el.toastRegion.appendChild(toast);

    state.lastFocusedBeforeToast = document.activeElement;
    if (typeof toast.showPopover === 'function') {
      toast.showPopover();
    } else {
      toast.classList.add(':popover-open');
    }
    announce(message);

    if (timeoutMs > 0) {
      const schedule = () => {
        timer = setTimeout(() => {
          if (toast.contains(document.activeElement)) {
            schedule();
            return;
          }
          removeToast();
        }, timeoutMs);
      };
      schedule();
    }
  }

  // ---- 3-Path Smart Connection Manager (Tailscale -> Same Wi-Fi -> Phone Hotspot) ----

  function loadSavedPaths() {
    if (isLoopbackOrigin()) return;
    try {
      const saved = JSON.parse(localStorage.getItem(STORAGE_PATHS) || '{}');
      for (const key of PATH_ORDER) {
        if (typeof saved[key] === 'string' && saved[key]) {
          state.paths[key].url = saved[key].replace(/\/+$/, '');
        }
      }
    } catch (_) {}
  }

  function persistPaths() {
    const out = {};
    for (const key of PATH_ORDER) {
      if (state.paths[key].url) out[key] = state.paths[key].url;
    }
    try { localStorage.setItem(STORAGE_PATHS, JSON.stringify(out)); } catch (_) {}
  }

  function classifyOrigin(urlStr) {
    try {
      const host = new URL(urlStr).hostname;
      if (host.startsWith('100.') || host.endsWith('.ts.net')) return 'tailscale';
      if (host.startsWith('172.20.10.') || host.startsWith('192.168.43.') || host.startsWith('192.168.137.')) return 'hotspot';
      if (host.startsWith('192.168.') || host.startsWith('10.') || host.startsWith('172.') || host.endsWith('.local')) return 'wifi';
      if (host === 'localhost' || host === '127.0.0.1') return 'wifi';
    } catch (_) {}
    return 'wifi';
  }

  function isLoopbackOrigin() {
    const h = window.location.hostname;
    return h === 'localhost' || h === '127.0.0.1' || h === '[::1]';
  }

  function mergeDiscoveredEndpoints(ep) {
    if (!ep) return;
    const selfOrigin = window.location.origin;
    const selfBucket = classifyOrigin(selfOrigin);

    if (ep.tailscale) state.paths.tailscale.url = ep.tailscale.replace(/\/+$/, '');
    if (ep.wifi && !isLoopbackOrigin()) {
      state.paths.wifi.url = ep.wifi.replace(/\/+$/, '');
    } else if (!state.paths.wifi.url && ep.wifi) {
      state.paths.wifi.url = isLoopbackOrigin() ? selfOrigin : ep.wifi.replace(/\/+$/, '');
    }
    if (ep.hotspot) state.paths.hotspot.url = ep.hotspot.replace(/\/+$/, '');

    if (!state.paths[selfBucket].url) {
      state.paths[selfBucket].url = selfOrigin;
    }
    persistPaths();
    syncPathInputs();
  }

  function syncPathInputs() {
    if (document.activeElement !== el.cfgWiFiURL && !el.cfgWiFiURL.value) {
      el.cfgWiFiURL.placeholder = state.paths.wifi.url || 'http://192.168.1.42:9473';
    }
    if (document.activeElement !== el.cfgHotspotURL && !el.cfgHotspotURL.value) {
      el.cfgHotspotURL.placeholder = state.paths.hotspot.url || 'http://172.20.10.3:9473';
    }
    if (document.activeElement !== el.cfgRelayURL && !el.cfgRelayURL.value) {
      el.cfgRelayURL.placeholder = state.relayURL || 'http://100.x.y.z:9473';
    }
  }

  function isCrossOriginTarget(baseURL) {
    return Boolean(baseURL) && baseURL !== window.location.origin;
  }

  function buildRequestURL(baseURL, path) {
    if (!baseURL || baseURL === window.location.origin) return path;
    return baseURL.replace(/\/+$/, '') + path;
  }

  function makeFetchOptions(baseURL, options = {}) {
    const cross = isCrossOriginTarget(baseURL);
    const headers = {
      'Content-Type': 'application/json',
      ...(options.headers || {}),
    };
    if (state.sessionToken && (cross || !document.cookie)) {
      headers.Authorization = `Bearer ${state.sessionToken}`;
    }
    const fetchOpts = {
      ...options,
      headers,
      mode: cross ? 'cors' : 'same-origin',
      credentials: cross ? 'omit' : 'same-origin',
    };
    // Declare local targetAddressSpace when HTTPS page probes local HTTP LAN/Hotspot IP.
    if (cross && window.location.protocol === 'https:' && baseURL.startsWith('http://')) {
      fetchOpts.targetAddressSpace = 'local';
    }
    return fetchOpts;
  }

  async function probeSinglePath(key) {
    const info = state.paths[key];
    const url = info.url;
    if (!url) {
      info.up = false;
      info.latencyMs = null;
      return false;
    }
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 950);
    const start = performance.now();
    try {
      const res = await fetch(buildRequestURL(url, '/api/health'), {
        ...makeFetchOptions(url, { method: 'GET' }),
        signal: ctrl.signal,
      });
      clearTimeout(timer);
      if (!res.ok) {
        info.up = false;
        info.latencyMs = null;
        return false;
      }
      info.up = true;
      info.latencyMs = Math.max(1, Math.round(performance.now() - start));
      const data = await res.json().catch(() => null);
      if (data && data.endpoints && !isLoopbackOrigin()) {
        if (data.endpoints.tailscale && !state.paths.tailscale.url) state.paths.tailscale.url = data.endpoints.tailscale;
        if (data.endpoints.wifi && !state.paths.wifi.url) state.paths.wifi.url = data.endpoints.wifi;
        if (data.endpoints.hotspot && !state.paths.hotspot.url) state.paths.hotspot.url = data.endpoints.hotspot;
      }
      return true;
    } catch (_) {
      clearTimeout(timer);
      info.up = false;
      info.latencyMs = null;
      return false;
    }
  }

  async function probeAllPaths() {
    await Promise.all(PATH_ORDER.map((k) => probeSinglePath(k)));
    // Choose active path: manual override if still up; otherwise priority Tailscale -> Wi-Fi -> Hotspot.
    if (state.manualPath && state.paths[state.manualPath].up) {
      state.activePath = state.manualPath;
    } else {
      const next = PATH_ORDER.find((k) => state.paths[k].up);
      if (next) state.activePath = next;
    }
    renderPathBar();
  }

  function renderPathBar() {
    const labels = { tailscale: 'Tailscale', wifi: 'Wi-Fi', hotspot: 'Hotspot' };
    for (const k of PATH_ORDER) {
      const p = state.paths[k];
      const pill = el.pathPills[k];
      pill.classList.toggle('is-active', state.activePath === k && p.up);
      pill.classList.toggle('is-up', p.up);
      pill.classList.toggle('is-down', Boolean(p.url) && !p.up);
      if (p.up) {
        el.pathMetas[k].textContent = `${p.latencyMs}ms`;
      } else if (p.url) {
        el.pathMetas[k].textContent = 'Off';
      } else {
        el.pathMetas[k].textContent = '—';
      }
      pill.title = p.url ? `${labels[k]}: ${p.url}` : `${labels[k]} not detected yet`;
    }

    const active = state.paths[state.activePath];
    if (active && active.up) {
      el.footerActivePath.textContent = `Via ${labels[state.activePath]} · ${active.latencyMs}ms`;
      el.pathsSummaryMeta.textContent = `${labels[state.activePath]} active`;
    } else {
      el.footerActivePath.textContent = 'Searching paths…';
      el.pathsSummaryMeta.textContent = 'Auto fallback';
    }
  }

  function orderedCandidatePaths() {
    const list = [];
    if (state.activePath) list.push(state.activePath);
    for (const k of PATH_ORDER) {
      if (!list.includes(k)) list.push(k);
    }
    return list;
  }

  async function api(path, options = {}, allowFailover = true) {
    const candidates = allowFailover
      ? orderedCandidatePaths().filter((k) => state.paths[k].url || k === state.activePath)
      : [state.activePath];

    // Guarantee current origin is always attempted even before discovery completes.
    const tryTargets = candidates.map((k) => ({ key: k, url: state.paths[k].url || window.location.origin }));
    if (allowFailover && !tryTargets.some((t) => t.url === window.location.origin)) {
      tryTargets.push({ key: classifyOrigin(window.location.origin), url: window.location.origin });
    }

    let lastErr = null;
    for (const target of tryTargets) {
      const ctrl = new AbortController();
      const timeout = setTimeout(() => ctrl.abort(), 2400);
      try {
        const res = await fetch(buildRequestURL(target.url, path), {
          ...makeFetchOptions(target.url, options),
          signal: ctrl.signal,
        });
        clearTimeout(timeout);
        const data = await res.json().catch(() => ({}));
        if (res.status === 401 && path !== '/api/login') {
          state.authenticated = false;
          state.sessionToken = '';
          sessionStorage.removeItem(STORAGE_TOKEN);
          stopPolling();
          showLoginView();
          throw new Error(data.error || 'Session expired');
        }
        if (!res.ok) {
          throw new Error(data.error || `Request failed (${res.status})`);
        }
        if (state.activePath !== target.key) {
          state.activePath = target.key;
          state.paths[target.key].up = true;
          renderPathBar();
        }
        return data;
      } catch (err) {
        clearTimeout(timeout);
        lastErr = err;
        // Do not retry other paths on explicit auth/validation errors from server.
        if (err && err.name !== 'AbortError' && err.name !== 'TypeError' && !/Failed to fetch/i.test(err.message)) {
          throw err;
        }
        if (state.paths[target.key]) state.paths[target.key].up = false;
      }
    }
    renderPathBar();
    throw lastErr || new Error('Unable to reach laptop on Tailscale, Wi-Fi, or Hotspot');
  }

  // ---- View & Telemetry Rendering ----

  function showView(name) {
    el.loading.hidden = name !== 'loading';
    el.login.hidden = name !== 'login';
    el.app.hidden = name !== 'app';
  }

  function showLoginView() {
    el.loginDeviceLabel.textContent = state.deviceName
      ? `${state.deviceName}${state.mode === 'relay' ? ' · WoL Relay' : ''}`
      : 'Private laptop remote';
    el.loginNetInfo.textContent = 'Tailscale · Same Wi-Fi · Phone Hotspot';
    el.loginError.hidden = true;
    showView('login');
  }

  function applyModeLayout() {
    const isRelay = state.mode === 'relay';
    el.deviceTitle.textContent = state.deviceName || 'TailPower';
    el.dryRunBadge.hidden = !state.dryRun;
    el.relayBadge.hidden = !isRelay;
    el.powerSection.hidden = isRelay;
    if (isRelay) {
      el.wolDetails.open = true;
      el.wolSummaryMeta.textContent = 'Relay host';
    }
    if (state.relayURL) {
      el.relayJumpLink.href = state.relayURL;
      el.relayJumpLink.hidden = false;
    } else {
      el.relayJumpLink.hidden = true;
    }
  }

  function getSelectedDelaySeconds() {
    const checked = document.querySelector('input[name="delay"]:checked');
    if (!checked) return 0;
    if (checked.value === 'custom') {
      const mins = Math.max(1, Math.min(10080, parseInt(el.customMinutes.value, 10) || 1));
      return mins * 60;
    }
    return parseInt(checked.value, 10) || 0;
  }

  function formatDelayLabel(sec) {
    if (sec <= 0) return 'Now';
    if (sec < 60) return `in ${sec}s`;
    const m = Math.round(sec / 60);
    if (m < 60) return `in ${m}m`;
    const h = Math.floor(m / 60);
    const remM = m % 60;
    return remM === 0 ? `in ${h}h` : `in ${h}h ${remM}m`;
  }

  function formatCountdown(sec) {
    const s = Math.max(0, Math.floor(sec));
    const h = Math.floor(s / 3600);
    const m = Math.floor((s % 3600) / 60);
    const r = s % 60;
    const pad = (n) => String(n).padStart(2, '0');
    return h > 0 ? `${h}:${pad(m)}:${pad(r)}` : `${pad(m)}:${pad(r)}`;
  }

  function formatUptime(sec) {
    if (!sec || sec < 60) return `${sec || 0}s`;
    const d = Math.floor(sec / 86400);
    const h = Math.floor((sec % 86400) / 3600);
    const m = Math.floor((sec % 3600) / 60);
    if (d > 0) return `${d}d ${h}h`;
    if (h > 0) return `${h}h ${m}m`;
    return `${m}m`;
  }

  function updateActionHints() {
    const delay = getSelectedDelaySeconds();
    const force = el.forceToggle.checked;
    const forceText = force ? ' (Force)' : '';
    el.vHint.textContent = delay > 0
      ? `↓ off · ↑ restart (${formatDelayLabel(delay).replace(/^in\s+/, '')})`
      : `↓ off · ↑ restart${forceText}`;
    el.hLabel.textContent = delay > 0 ? `Slide to Sleep (${formatDelayLabel(delay)})` : 'Slide right to Sleep';
  }

  function updateConnectionUI(online, hasPending) {
    state.online = online;
    el.offlineBanner.hidden = online;
    el.connDot.classList.toggle('is-offline', !online);
    el.connDot.classList.toggle('is-pending', online && hasPending);
    el.connLabel.textContent = !online ? 'Offline' : (hasPending ? 'Action scheduled' : 'Online');
    el.vTrack.classList.toggle('is-disabled', !online);
    el.hTrack.classList.toggle('is-disabled', !online);
    el.btnLock.disabled = !online;
  }

  function renderTelemetry(snap) {
    state.deviceName = snap.device_name || state.deviceName;
    state.dryRun = Boolean(snap.dry_run);
    state.relayURL = snap.relay_url || '';
    if (snap.endpoints) mergeDiscoveredEndpoints(snap.endpoints);
    applyModeLayout();

    if (snap.battery && snap.battery.present && snap.battery.percent >= 0) {
      el.statBattery.textContent = `${snap.battery.percent}%`;
      el.statBatterySub.textContent = snap.battery.charging ? 'Charging' : (snap.battery.on_ac ? 'AC' : 'Battery');
      el.progBattery.value = snap.battery.percent;
      el.progBattery.style.setProperty(
        '--bar-color',
        snap.battery.percent <= 20 && !snap.battery.charging
          ? 'var(--danger)'
          : (snap.battery.charging ? 'var(--green)' : 'var(--blue)')
      );
    } else {
      el.statBattery.textContent = 'AC';
      el.statBatterySub.textContent = snap.battery ? snap.battery.status : 'Plugged in';
      el.progBattery.value = 100;
      el.progBattery.style.setProperty('--bar-color', 'var(--green)');
    }

    const cpu = Number(snap.cpu_percent || 0);
    el.statCPU.textContent = `${cpu.toFixed(cpu >= 10 ? 0 : 1)}%`;
    el.progCPU.value = Math.min(100, cpu);
    el.progCPU.style.setProperty('--bar-color', cpu >= 85 ? 'var(--amber)' : 'var(--blue)');

    if (snap.memory && snap.memory.total_mb > 0) {
      const usedGB = (snap.memory.used_mb / 1024).toFixed(1);
      const totalGB = (snap.memory.total_mb / 1024).toFixed(0);
      el.statRAM.textContent = `${snap.memory.percent.toFixed(0)}%`;
      el.statRAMSub.textContent = `${usedGB}/${totalGB} GB`;
      el.progRAM.value = Math.min(100, snap.memory.percent);
      el.progRAM.style.setProperty('--bar-color', snap.memory.percent >= 88 ? 'var(--amber)' : 'var(--blue)');
    }

    el.statUptime.textContent = formatUptime(snap.uptime_seconds);
    el.statUser.textContent = snap.active_user || '—';
    el.statOS.textContent = snap.os || '';
    if (snap.last_message) el.lastEventText.textContent = snap.last_message;

    state.pending = snap.pending_action || null;
    updatePendingBanner();
    updateConnectionUI(true, Boolean(state.pending));

    const now = new Date();
    el.footerUpdated.textContent = now.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' });
  }

  function updatePendingBanner() {
    if (!state.pending || !state.pending.execute_at) {
      el.pendingBanner.hidden = true;
      return;
    }
    const targetMs = new Date(state.pending.execute_at).getTime();
    const remSec = Math.max(0, Math.round((targetMs - Date.now()) / 1000));
    const forceTag = state.pending.force ? ' (Force)' : '';
    el.pendingActionLabel.textContent = `Scheduled ${state.pending.action}${forceTag}`;
    el.pendingTimer.textContent = formatCountdown(remSec);
    el.pendingBanner.hidden = false;
  }

  async function refreshStatus() {
    if (!state.authenticated) return;
    try {
      const snap = await api('/api/status');
      renderTelemetry(snap);
    } catch (_) {
      if (state.authenticated) updateConnectionUI(false, false);
    }
  }

  async function refreshWoL() {
    if (!state.authenticated) return;
    try {
      const data = await api('/api/wol/targets');
      state.selfLAN = data.self_lan || null;
      if (state.selfLAN && state.selfLAN.mac && state.mode === 'laptop') {
        el.selfLanBox.hidden = false;
        el.selfMAC.textContent = state.selfLAN.mac;
        el.selfBcast.textContent = state.selfLAN.broadcast || '255.255.255.255';
      } else {
        el.selfLanBox.hidden = true;
      }
      renderWoLList(data.targets || []);
    } catch (_) {}
  }

  function renderWoLList(targets) {
    el.wolList.textContent = '';
    if (!targets.length) {
      const p = document.createElement('p');
      p.className = 'wol-empty';
      p.textContent = state.mode === 'relay'
        ? 'No saved devices yet. Add your laptop below using its MAC address.'
        : 'Add your laptop on an always-on home LAN relay (e.g., Raspberry Pi) to wake it from anywhere.';
      el.wolList.appendChild(p);
      return;
    }
    for (const t of targets) {
      const row = document.createElement('div');
      row.className = 'wol-item';

      const info = document.createElement('div');
      info.className = 'wol-item-info';

      const nameRow = document.createElement('div');
      nameRow.className = 'wol-item-name';
      if (t.host_url) {
        const dot = document.createElement('span');
        dot.className = 'status-dot' + (t.online ? '' : ' is-offline');
        dot.setAttribute('aria-hidden', 'true');
        nameRow.appendChild(dot);
      }
      const nameText = document.createElement('span');
      nameText.textContent = t.name;
      nameRow.appendChild(nameText);

      const meta = document.createElement('div');
      meta.className = 'wol-item-meta';
      meta.textContent = `${t.mac} · ${t.broadcast || '255.255.255.255'}`;
      info.appendChild(nameRow);
      info.appendChild(meta);

      const actions = document.createElement('div');
      actions.className = 'wol-item-actions';
      if (t.host_url && t.online) {
        const openLink = document.createElement('a');
        openLink.className = 'btn btn-sm btn-secondary';
        openLink.href = t.host_url;
        openLink.textContent = 'Control';
        actions.appendChild(openLink);
      }
      const wakeBtn = document.createElement('button');
      wakeBtn.type = 'button';
      wakeBtn.className = 'btn btn-sm btn-wake';
      wakeBtn.textContent = 'Wake';
      wakeBtn.addEventListener('click', () => sendWake(t.id, t.name));
      actions.appendChild(wakeBtn);

      const delBtn = document.createElement('button');
      delBtn.type = 'button';
      delBtn.className = 'btn-icon-del';
      delBtn.setAttribute('aria-label', `Remove ${t.name}`);
      delBtn.textContent = '×';
      delBtn.addEventListener('click', () => deleteWoLTarget(t.id, t.name));
      actions.appendChild(delBtn);

      row.appendChild(info);
      row.appendChild(actions);
      el.wolList.appendChild(row);
    }
  }

  async function sendWake(targetID, name) {
    try {
      const res = await api('/api/wol/wake', { method: 'POST', body: JSON.stringify({ target_id: targetID }) });
      showToast(res.message || `Magic packet sent to ${name}`, 'ok');
    } catch (err) {
      showToast(err.message || 'Failed sending Wake-on-LAN packet', 'error');
    }
  }

  async function deleteWoLTarget(id, name) {
    try {
      await api(`/api/wol/targets/${encodeURIComponent(id)}`, { method: 'DELETE' });
      showToast(`Removed ${name}`, 'ok');
      refreshWoL();
    } catch (err) {
      showToast(err.message || 'Could not remove device', 'error');
    }
  }

  // ---- Interactive Glass Power Sliders ----

  function setDragTint(color, opacity, xPct = 50, yPct = 50) {
    el.dragTint.style.setProperty('--tint-color', color);
    el.dragTint.style.setProperty('--tint-opacity', String(opacity));
    el.dragTint.style.setProperty('--tint-x', `${xPct}%`);
    el.dragTint.style.setProperty('--tint-y', `${yPct}%`);
  }

  function initVerticalPowerSlider() {
    const track = el.vTrack;
    const puck = el.vPuck;
    let dragging = false;
    let startY = 0;
    let maxTravel = 95;
    let armed = null;

    const reset = () => {
      dragging = false;
      armed = null;
      puck.classList.remove('is-dragging');
      puck.style.setProperty('--puck-y', '0px');
      puck.style.setProperty('--puck-scale', '1');
      track.style.setProperty('--up-p', '0');
      track.style.setProperty('--down-p', '0');
      track.dataset.state = 'idle';
      puck.setAttribute('aria-valuenow', '0');
      puck.setAttribute('aria-valuetext', 'Centered');
      el.labelCapUp.textContent = 'Restart';
      el.labelCapDown.textContent = 'Power Off';
      setDragTint('transparent', 0);
      updateActionHints();
    };

    puck.addEventListener('pointerdown', (e) => {
      if (!state.online) return;
      dragging = true;
      startY = e.clientY;
      maxTravel = Math.max(76, (track.clientHeight - puck.offsetHeight) / 2 - 12);
      puck.classList.add('is-dragging');
      puck.setPointerCapture(e.pointerId);
    });

    puck.addEventListener('pointermove', (e) => {
      if (!dragging) return;
      const rawDy = e.clientY - startY;
      const dy = Math.max(-maxTravel, Math.min(maxTravel, rawDy));
      const norm = dy / maxTravel; // -1 (up/restart) .. +1 (down/shutdown)
      puck.style.setProperty('--puck-y', `${dy}px`);
      puck.style.setProperty('--puck-scale', String(1 + Math.abs(norm) * 0.06));
      puck.setAttribute('aria-valuenow', String(Math.round(norm * 100)));

      if (norm > 0) {
        track.style.setProperty('--down-p', String(norm));
        track.style.setProperty('--up-p', '0');
        setDragTint('rgba(240, 82, 86, 0.34)', norm * 0.9, 32, 86);
        if (norm >= 0.74) {
          if (armed !== 'shutdown') { vibrate(14); armed = 'shutdown'; }
          track.dataset.state = 'armed-down';
          el.labelCapDown.textContent = 'Release!';
          el.vHint.textContent = 'Release to Shut Down';
          puck.setAttribute('aria-valuetext', 'Release to shut down');
        } else {
          armed = null;
          track.dataset.state = 'dragging-down';
          el.labelCapDown.textContent = 'Power Off';
          el.vHint.textContent = 'Keep sliding down…';
        }
      } else if (norm < 0) {
        const up = -norm;
        track.style.setProperty('--up-p', String(up));
        track.style.setProperty('--down-p', '0');
        setDragTint('rgba(244, 173, 49, 0.3)', up * 0.9, 32, 18);
        if (up >= 0.74) {
          if (armed !== 'restart') { vibrate(14); armed = 'restart'; }
          track.dataset.state = 'armed-up';
          el.labelCapUp.textContent = 'Release!';
          el.vHint.textContent = 'Release to Restart';
          puck.setAttribute('aria-valuetext', 'Release to restart');
        } else {
          armed = null;
          track.dataset.state = 'dragging-up';
          el.labelCapUp.textContent = 'Restart';
          el.vHint.textContent = 'Keep sliding up…';
        }
      } else {
        armed = null;
        track.dataset.state = 'idle';
        setDragTint('transparent', 0);
      }
    });

    const finishDrag = () => {
      if (!dragging) return;
      const action = armed;
      reset();
      if (action) {
        vibrate([22, 35, 22]);
        // Slide gesture itself acts as confirmation -> fire instantaneously!
        executePowerAction(action, getSelectedDelaySeconds(), el.forceToggle.checked);
      }
    };

    puck.addEventListener('pointerup', finishDrag);
    puck.addEventListener('pointercancel', reset);

    // Keyboard accessibility on the vertical slider puck
    puck.addEventListener('keydown', (e) => {
      if (!state.online) return;
      if (e.key === 'ArrowDown') {
        e.preventDefault();
        promptConfirmPower('shutdown');
      } else if (e.key === 'ArrowUp') {
        e.preventDefault();
        promptConfirmPower('restart');
      }
    });
  }

  function initHorizontalSleepSlider() {
    const track = el.hTrack;
    const puck = el.hPuck;
    let dragging = false;
    let startX = 0;
    let maxTravel = 220;
    let armed = false;

    const reset = () => {
      dragging = false;
      armed = false;
      puck.classList.remove('is-dragging');
      puck.style.setProperty('--puck-x', '0px');
      track.style.setProperty('--h-p', '0');
      track.dataset.state = 'idle';
      puck.setAttribute('aria-valuenow', '0');
      puck.setAttribute('aria-valuetext', 'Ready');
      setDragTint('transparent', 0);
      updateActionHints();
    };

    puck.addEventListener('pointerdown', (e) => {
      if (!state.online) return;
      dragging = true;
      startX = e.clientX;
      maxTravel = Math.max(120, track.clientWidth - puck.offsetWidth - 14);
      puck.classList.add('is-dragging');
      puck.setPointerCapture(e.pointerId);
    });

    puck.addEventListener('pointermove', (e) => {
      if (!dragging) return;
      const dx = Math.max(0, Math.min(maxTravel, e.clientX - startX));
      const norm = dx / maxTravel;
      puck.style.setProperty('--puck-x', `${dx}px`);
      track.style.setProperty('--h-p', String(norm));
      puck.setAttribute('aria-valuenow', String(Math.round(norm * 100)));
      setDragTint('rgba(96, 165, 250, 0.3)', norm * 0.85, 72, 62);

      if (norm >= 0.74) {
        if (!armed) { vibrate(14); armed = true; }
        track.dataset.state = 'armed';
        el.hLabel.textContent = 'Release to Sleep';
        puck.setAttribute('aria-valuetext', 'Release to sleep');
      } else {
        armed = false;
        track.dataset.state = 'dragging';
        el.hLabel.textContent = 'Slide right to Sleep';
      }
    });

    const finishDrag = () => {
      if (!dragging) return;
      const trigger = armed;
      reset();
      if (trigger) {
        vibrate([20, 30]);
        executePowerAction('sleep', getSelectedDelaySeconds(), false);
      }
    };

    puck.addEventListener('pointerup', finishDrag);
    puck.addEventListener('pointercancel', reset);

    puck.addEventListener('keydown', (e) => {
      if (!state.online) return;
      if (e.key === 'ArrowRight' || e.key === 'Enter') {
        e.preventDefault();
        promptConfirmPower('sleep');
      }
    });
  }

  // ---- Power Execution & Accessible Confirm Modal (for button clicks / keyboard) ----

  function promptConfirmPower(type) {
    const delaySeconds = getSelectedDelaySeconds();
    const force = el.forceToggle.checked;

    if (type === 'lock' && delaySeconds === 0) {
      vibrate(12);
      executePowerAction('lock', 0, false);
      return;
    }

    const labelMap = { shutdown: 'Shut down', restart: 'Restart', sleep: 'Put to sleep', lock: 'Lock' };
    el.confirmTitle.textContent = `${labelMap[type] || type} ${state.deviceName}?`;
    const when = delaySeconds > 0 ? formatDelayLabel(delaySeconds) : 'immediately';
    el.confirmDesc.textContent = state.dryRun
      ? `DRY-RUN mode: simulates ${type} ${when} without affecting your laptop.`
      : `Your laptop will ${type === 'shutdown' ? 'power off' : type} ${when}.`;

    el.confirmIcon.className = 'dialog-icon';
    el.confirmOkBtn.className = 'btn btn-danger';
    el.confirmIcon.textContent = '';
    el.confirmIcon.appendChild(buildActionIcon(type));

    if (type === 'restart') {
      el.confirmIcon.classList.add('is-amber');
      el.confirmOkBtn.className = 'btn btn-amber';
    } else if (type === 'sleep' || type === 'lock') {
      el.confirmIcon.classList.add('is-blue');
      el.confirmOkBtn.className = 'btn btn-blue';
    }

    el.confirmOkBtn.textContent = delaySeconds > 0
      ? `Schedule ${formatDelayLabel(delaySeconds).replace(/^in\s+/, '')}`
      : labelMap[type];

    if (force && (type === 'shutdown' || type === 'restart')) {
      el.confirmWarning.textContent = 'Force close is enabled. Open apps with unsaved work will be terminated.';
      el.confirmWarning.hidden = false;
    } else {
      el.confirmWarning.hidden = true;
    }

    pendingConfirmAction = { type, delaySeconds, force };
    el.confirmDialog.returnValue = 'cancel';
    el.confirmDialog.showModal();
  }

  function buildActionIcon(type) {
    const ns = 'http://www.w3.org/2000/svg';
    const svg = document.createElementNS(ns, 'svg');
    svg.setAttribute('viewBox', '0 0 24 24');
    svg.setAttribute('width', '22');
    svg.setAttribute('height', '22');
    svg.setAttribute('fill', 'none');
    svg.setAttribute('stroke', 'currentColor');
    svg.setAttribute('stroke-width', '2.2');
    svg.setAttribute('stroke-linecap', 'round');
    svg.setAttribute('stroke-linejoin', 'round');
    const paths = {
      shutdown: ['M12 2v10', 'M18.4 6.6a9 9 0 1 1-12.77.04'],
      restart: ['M3 12a9 9 0 1 0 3-6.7L3 8', 'M3 3v5h5'],
      sleep: ['M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z'],
      lock: ['M8 11V7a4 4 0 0 1 8 0v4'],
    };
    if (type === 'lock') {
      const rect = document.createElementNS(ns, 'rect');
      rect.setAttribute('x', '4');
      rect.setAttribute('y', '11');
      rect.setAttribute('width', '16');
      rect.setAttribute('height', '10');
      rect.setAttribute('rx', '2');
      svg.appendChild(rect);
    }
    for (const d of (paths[type] || paths.shutdown)) {
      const p = document.createElementNS(ns, 'path');
      p.setAttribute('d', d);
      svg.appendChild(p);
    }
    return svg;
  }

  async function executePowerAction(action, delaySeconds, force) {
    try {
      const res = await api('/api/power', {
        method: 'POST',
        body: JSON.stringify({ action, delay_seconds: delaySeconds, force }),
      });
      state.pending = res.pending_action || null;
      updatePendingBanner();
      showToast(res.message || `${action} sent`, 'ok');
      if (delaySeconds > 0 || state.dryRun || action === 'lock') {
        refreshStatus();
      }
    } catch (err) {
      showToast(err.message || `Failed to run ${action}`, 'error');
    }
  }

  async function cancelScheduled() {
    try {
      const res = await api('/api/power/cancel', { method: 'POST', body: '{}' });
      state.pending = null;
      updatePendingBanner();
      showToast(res.message || 'Scheduled action cancelled', 'ok');
      refreshStatus();
    } catch (err) {
      showToast(err.message || 'Failed to cancel action', 'error');
    }
  }

  function startPolling() {
    stopPolling();
    refreshStatus();
    refreshWoL();
    probeAllPaths();
    state.pollTimer = setInterval(refreshStatus, 4000);
    state.countdownTimer = setInterval(updatePendingBanner, 1000);
    state.probeTimer = setInterval(probeAllPaths, 12000);
  }

  function stopPolling() {
    if (state.pollTimer) { clearInterval(state.pollTimer); state.pollTimer = null; }
    if (state.countdownTimer) { clearInterval(state.countdownTimer); state.countdownTimer = null; }
    if (state.probeTimer) { clearInterval(state.probeTimer); state.probeTimer = null; }
  }

  async function boot() {
    initTheme();
    initSwitchFallback();
    initDialogFallback();
    initVerticalPowerSlider();
    initHorizontalSleepSlider();
    loadSavedPaths();

    // Seed active path with current page origin immediately.
    const selfBucket = classifyOrigin(window.location.origin);
    state.activePath = selfBucket;
    state.paths[selfBucket].url = window.location.origin;

    if ('serviceWorker' in navigator) {
      navigator.serviceWorker.register('/sw.js').catch(() => {});
    }

    try {
      const sess = await api('/api/session');
      state.authenticated = Boolean(sess.authenticated);
      state.mode = sess.mode || 'laptop';
      state.deviceName = sess.device_name || 'Laptop';
      state.dryRun = Boolean(sess.dry_run);
      state.relayURL = sess.relay_url || '';
      if (sess.endpoints) mergeDiscoveredEndpoints(sess.endpoints);

      if (state.authenticated) {
        applyModeLayout();
        showView('app');
        startPolling();
      } else {
        showLoginView();
      }
    } catch (err) {
      showLoginView();
      el.loginError.textContent = err.message || 'Unable to reach TailPower daemon';
      el.loginError.hidden = false;
    }
  }

  // Event Listeners
  el.loginForm.addEventListener('submit', async (e) => {
    e.preventDefault();
    const pin = el.pinInput.value;
    if (!pin || pin.length < 4) {
      el.loginError.textContent = 'Enter your PIN (at least 4 characters).';
      el.loginError.hidden = false;
      return;
    }
    el.loginSubmit.disabled = true;
    el.loginError.hidden = true;
    try {
      const res = await api('/api/login', {
        method: 'POST',
        body: JSON.stringify({ pin }),
      }, true);
      if (res.session_token) {
        state.sessionToken = res.session_token;
        sessionStorage.setItem(STORAGE_TOKEN, res.session_token);
      }
      if (res.endpoints) mergeDiscoveredEndpoints(res.endpoints);
      el.pinInput.value = '';
      state.authenticated = true;
      applyModeLayout();
      showView('app');
      startPolling();
    } catch (err) {
      el.loginError.textContent = err.message || 'Invalid PIN';
      el.loginError.hidden = false;
      el.pinInput.focus();
    } finally {
      el.loginSubmit.disabled = false;
    }
  });

  document.querySelector('.keypad').addEventListener('click', (e) => {
    const btn = e.target.closest('button[data-key]');
    if (!btn) return;
    const key = btn.dataset.key;
    if (key === 'clear') el.pinInput.value = '';
    else if (key === 'back') el.pinInput.value = el.pinInput.value.slice(0, -1);
    else if (el.pinInput.value.length < 64) el.pinInput.value += key;
    el.loginError.hidden = true;
  });

  // Path pill manual switcher
  for (const k of PATH_ORDER) {
    el.pathPills[k].addEventListener('click', async () => {
      if (!state.paths[k].url) {
        document.getElementById('paths-details').open = true;
        showToast(`Enter your laptop's ${k} URL below to save it`, 'info');
        return;
      }
      const ok = await probeSinglePath(k);
      if (ok) {
        state.manualPath = k;
        state.activePath = k;
        renderPathBar();
        refreshStatus();
        showToast(`Using ${k} (${state.paths[k].latencyMs}ms)`, 'ok', 2200);
      } else {
        renderPathBar();
        showToast(`${k} is not reachable right now`, 'error');
      }
    });
  }

  el.pathsForm.addEventListener('submit', async (e) => {
    e.preventDefault();
    const wifiURL = el.cfgWiFiURL.value.trim();
    const hotspotURL = el.cfgHotspotURL.value.trim();
    const relayURL = el.cfgRelayURL.value.trim();
    try {
      const res = await api('/api/settings/network', {
        method: 'POST',
        body: JSON.stringify({ wifi_url: wifiURL, hotspot_url: hotspotURL, relay_url: relayURL }),
      });
      if (wifiURL) state.paths.wifi.url = wifiURL.replace(/\/+$/, '');
      if (hotspotURL) state.paths.hotspot.url = hotspotURL.replace(/\/+$/, '');
      if (res.endpoints) mergeDiscoveredEndpoints(res.endpoints);
      persistPaths();
      await probeAllPaths();
      showToast('Connection paths updated', 'ok');
    } catch (err) {
      showToast(err.message || 'Could not save paths', 'error');
    }
  });

  el.btnRefresh.addEventListener('click', async () => {
    await Promise.all([probeAllPaths(), refreshStatus(), refreshWoL()]);
    showToast('Refreshed status & paths', 'info', 1800);
  });

  el.btnTheme.addEventListener('click', cycleTheme);

  el.btnLogout.addEventListener('click', async () => {
    try { await api('/api/logout', { method: 'POST', body: '{}' }, false); } catch (_) {}
    state.authenticated = false;
    state.sessionToken = '';
    sessionStorage.removeItem(STORAGE_TOKEN);
    stopPolling();
    showLoginView();
    showToast('Signed out', 'ok', 2000);
  });

  for (const btn of [el.btnShutdown, el.btnRestart, el.btnSleep, el.btnLock]) {
    btn.addEventListener('click', () => promptConfirmPower(btn.dataset.action));
  }

  el.btnCancelScheduled.addEventListener('click', cancelScheduled);

  document.querySelectorAll('input[name="delay"]').forEach((radio) => {
    radio.addEventListener('change', () => {
      el.customDelayRow.hidden = radio.value !== 'custom' || !radio.checked;
      updateActionHints();
    });
  });

  el.customMinutes.addEventListener('input', updateActionHints);
  el.forceToggle.addEventListener('change', updateActionHints);

  el.btnCopyWoL.addEventListener('click', async () => {
    if (!state.selfLAN || !state.selfLAN.mac) return;
    const cmd = `tailpower wol --mac ${state.selfLAN.mac} --broadcast ${state.selfLAN.broadcast || '255.255.255.255'}`;
    try {
      await navigator.clipboard.writeText(cmd);
      showToast('Copied Wake-on-LAN command', 'ok');
    } catch (_) {
      showToast(cmd, 'info', 6000);
    }
  });

  el.wolAddForm.addEventListener('submit', async (e) => {
    e.preventDefault();
    const payload = {
      name: el.wolName.value.trim(),
      mac: el.wolMAC.value.trim(),
      broadcast: el.wolBcast.value.trim() || '255.255.255.255',
      host_url: el.wolHostURL.value.trim(),
      port: 9,
    };
    try {
      await api('/api/wol/targets', { method: 'POST', body: JSON.stringify(payload) });
      el.wolAddForm.reset();
      el.wolBcast.value = '255.255.255.255';
      showToast(`Saved ${payload.name}`, 'ok');
      refreshWoL();
    } catch (err) {
      showToast(err.message || 'Could not save device', 'error');
    }
  });

  document.addEventListener('visibilitychange', () => {
    if (!state.authenticated) return;
    if (document.hidden) stopPolling();
    else startPolling();
  });

  updateActionHints();
  boot();
})();
