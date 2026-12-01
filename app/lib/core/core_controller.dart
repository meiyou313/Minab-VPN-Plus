import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app_settings.dart';
import 'core_api.dart';
import 'remote_flags.dart';
import 'models.dart';
import 'ports.dart';
import 'tun_service.dart';

/// Connects to the core, polls its status and accounts, and runs the
/// user's actions. It holds no VPN logic: every decision is the core's.
class CoreController extends ChangeNotifier {
  CoreController(
    this._connect, {
    this.pollInterval = const Duration(seconds: 2),
    this.moveStoppedCore,
    this.retryStoppedCore,
    this.turnOn,
    this.tunService,
  });

  /// Installs and removes the TUN mode's service (Windows); null elsewhere.
  final TunService? tunService;

  /// The TUN service is being installed or removed: Windows may be showing
  /// its administrator prompt.
  bool installingTun = false;
  bool removingTun = false;

  /// Turns the proxy on or off where the app has a switch for the whole
  /// proxy (Android, which has no system proxy); null elsewhere.
  final Future<void> Function(bool on)? turnOn;

  /// Moves a core that could not start to another API port (it edits the
  /// core's config.json, since the core is not there to ask); null where
  /// the app does not start the core.
  final Future<void> Function(int port)? moveStoppedCore;

  /// Lets a core that stopped right after starting start again.
  final Future<void> Function()? retryStoppedCore;

  /// Opens a client; it throws [CoreUnavailable] while there is no core.
  final Future<CoreApi> Function() _connect;
  final Duration pollInterval;

  CoreApi? _api;
  Timer? _timer;

  /// A quick retry while the core is starting, so the app shows it as soon
  /// as its API answers rather than at the next poll.
  Timer? _quick;
  bool _polling = false;
  int _tick = 0;

  /// Failed reads in a row while the core answered before; the first one
  /// is retried at once instead of showing the core as lost.
  int _failures = 0;
  bool _disposed = false;

  CoreStatus? status;
  AccountList? accounts;

  /// Why the core cannot be reached; null while it answers.
  CoreUnavailable? unavailable;

  /// The system proxy mode, or the proxy's power, is being changed.
  bool switchingProxy = false;
  bool testing = false;

  /// The app is on the screen (main.dart): what it does for the user to see
  /// waits while it is not.
  bool onScreen = true;

  /// The latest connection test, ours or the core's automatic one.
  ConnectionTest? get lastTest => _test ?? status?.lastTest;
  ConnectionTest? _test;

  /// When the phone may test the connection again (_retestUnconfirmed).
  DateTime? _retestAt;

  /// The wait before the next unconfirmed test: it doubles from 5 seconds
  /// to a minute while tests keep failing, so an unreachable Mozilla is not
  /// asked for a pass every few seconds.
  Duration _retestDelay = _retestFirst;
  static const _retestFirst = Duration(seconds: 5);
  static const _retestMax = Duration(minutes: 1);

  /// What the last poll showed of the connection: a new one (the proxy
  /// started again, the network changed, the phase came back to running)
  /// is tested soon again, not after an old backoff.
  String? _seenConnection;

  /// The last log entry the logs page had read when it was cleared, and
  /// when: the page starts after that entry and leaves out anything logged
  /// before the moment, for as long as the app runs.
  int logsClearedAfter = 0;
  DateTime? logsClearedAt;

  /// The last connection the Connections tab listed when it was cleared:
  /// it lists only later ones, for as long as the app runs.
  int connectionsClearedAfter = 0;

  /// Accounts with an action in progress.
  final Set<String> busyAccounts = {};

  CoreApi? get api => _api;
  bool get connected => _api != null && unavailable == null;

  void start() {
    _timer ??= Timer.periodic(pollInterval, (_) => refresh());
    refresh();
  }

  /// Reads the status, and the accounts every third tick (the core reads
  /// them from disk). [accountsToo] reads them now.
  Future<void> refresh({bool accountsToo = false}) async {
    if (_polling || _disposed) return;
    _polling = true;
    try {
      final api = _api ??= await _connect();
      // Flags the app does not carry come from this core.
      RemoteFlags.use(api);
      final next = await api.status();
      final readAccounts = accountsToo || accounts == null || _tick % 3 == 0;
      _tick++;
      status = next;
      // The phone's VPN while on; the computer's proxy, which always runs,
      // in either mode.
      if (turnOn != null || next.systemProxySupported) {
        _retestUnconfirmed(next);
      }
      _refreshDelay(next);
      if (_test != null &&
          next.lastTest?.at != null &&
          _test!.at != null &&
          next.lastTest!.at!.isAfter(_test!.at!)) {
        _test = null;
      }
      if (readAccounts) accounts = await api.accounts();
      unavailable = null;
      _failures = 0;
    } on CoreUnavailable catch (e) {
      // One failed read while the core answered is tried again at once:
      // Android closes the app's open connections, the one to the core
      // included, when the phone's network goes away.
      if (unavailable == null && status != null && _failures == 0) {
        _failures++;
      } else {
        _lost(e);
      }
    } on CoreApiException catch (e) {
      // 401/403: the token changed (another core took the address); find
      // the core again. Other errors are passing.
      if (e.statusCode == 401 || e.statusCode == 403) {
        _lost(CoreUnavailable(CoreProblem.refused, e.message));
      }
    } finally {
      _polling = false;
      if (!_disposed) {
        notifyListeners();
        if ((unavailable?.problem == CoreProblem.starting || _failures > 0) &&
            _timer != null) {
          _quick?.cancel();
          _quick = Timer(const Duration(milliseconds: 250), refresh);
        }
      }
    }
  }

  void _lost(CoreUnavailable problem) {
    _failures = 0;
    _api?.close();
    _api = null;
    unavailable = problem;
  }

  Future<void> runTest() => _act(() async {
    testing = true;
    notifyListeners();
    try {
      _test = await _require().test();
    } finally {
      testing = false;
      // Any test, the user's too, puts the next unconfirmed one off by the
      // current step, counted from its end: a slow failing test is not
      // followed by another at once.
      _retestAt = DateTime.now().add(
        _retestAt == null ? _retestFirst : _retestDelay ~/ 2,
      );
    }
  });

  Future<void> restartProxy() => _act(() => _require().restartProxy());

  /// Sets the system proxy mode: set (Windows uses the VPN) or clear.
  Future<void> setSystemProxy(String mode) => _act(() async {
    switchingProxy = true;
    notifyListeners();
    try {
      await _require().setSystemProxy(mode);
    } finally {
      switchingProxy = false;
    }
  });

  /// Installs the TUN service, with the system's administrator prompt;
  /// [prompt] is its reason on macOS.
  Future<TunServiceResult> installTunService({String? prompt}) =>
      _tunService(() => tunService!.install(prompt: prompt), installing: true);

  /// Removes the TUN service; [prompt] is the reason macOS' administrator
  /// prompt shows when the service does not run.
  Future<TunServiceResult> removeTunService({String? prompt}) => _tunService(
    () => tunService!.uninstall(prompt: prompt),
    installing: false,
  );

  Future<TunServiceResult> _tunService(
    Future<TunServiceResult> Function() run, {
    required bool installing,
  }) async {
    if (tunService == null) {
      return const TunServiceFailed('the TUN mode is not available here');
    }
    if (installing) {
      installingTun = true;
    } else {
      removingTun = true;
    }
    notifyListeners();
    try {
      return await run();
    } finally {
      installingTun = removingTun = false;
      if (!_disposed) {
        notifyListeners();
        unawaited(refresh());
      }
    }
  }

  /// Turns the proxy on or off ([turnOn] on the phone, the core's API on the
  /// computer) and waits, briefly, until the core reports it.
  Future<void> setOn(bool on) => _act(() async {
    switchingProxy = true;
    notifyListeners();
    try {
      await (turnOn ?? _require().setPower)(on);
      final api = _require();
      for (var i = 0; i < 20; i++) {
        final next = await api.status();
        status = next;
        if (next.proxyOn == on || (on && next.connectFailure.isNotEmpty)) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    } finally {
      switchingProxy = false;
      // A manual disconnect stops the background monitoring cleanly; a
      // disconnect inside a recovery keeps it (see [_inRecovery]).
      if (!on && !_inRecovery) stopMonitoring();
    }
  });

  /// The user is looking (the app came to the front): the core tries the
  /// next connection at once instead of waiting after a failure. At most
  /// every few seconds.
  Future<void> retryNow() async {
    _cameToFront = true;
    final now = DateTime.now();
    if (_retriedAt != null && now.difference(_retriedAt!) < _retryGap) return;
    _retriedAt = now;
    try {
      await _api?.retry();
    } on Exception {
      // Not answering: the next poll says so.
    }
  }

  DateTime? _retriedAt;
  static const _retryGap = Duration(seconds: 5);

  /// Turns the proxy on by itself, for an app started with the computer.
  Future<void> autoConnect() => _act(() => _require().autoConnect());

  /// Starts downloading [version] of the app (the Windows app's core).
  Future<void> downloadUpdate(String version, {Map<String, Object?>? source}) =>
      _act(() => _require().downloadUpdate(version, source: source));

  /// Installs the downloaded [version]; the app ([pid]) quits once this
  /// returns, and starts again with [args].
  Future<void> installUpdate(String version, int pid, List<String> args) =>
      _act(() => _require().installUpdate(version, pid, args));

  /// The core's config.json as raw JSON.
  Future<Map<String, Object?>> settings() => _require().settings();

  /// Changes the core's config: [edit] changes the raw JSON in place.
  Future<void> editSettings(void Function(Map<String, Object?> config) edit) =>
      _act(() async {
        final api = _require();
        final config = await api.settings();
        edit(config);
        await api.saveSettings(config);
      });

  Future<void> openFolder() => _act(() => _require().openFolder());

  /// A fresh sign-in link to the web dashboard.
  Future<Uri> dashboardLink() => _require().loginLink();

  /// Tries the core again at once, also one that stopped right after
  /// starting.
  Future<void> retry() async {
    await retryStoppedCore?.call();
    await refresh(accountsToo: true);
  }

  /// Moves the core's API to [port]: through the core while it runs, or in
  /// its config.json when it could not start.
  Future<void> setAppPort(int port) async {
    if (_api != null) {
      await editSettings((config) {
        final dashboard = config['dashboard'];
        if (dashboard is Map<String, Object?>) {
          dashboard['listen'] = withPort(
            dashboard['listen'] as String? ?? '',
            port,
          );
        }
      });
      return;
    }
    await moveStoppedCore?.call(port);
    await refresh(accountsToo: true);
  }

  /// Moves the proxy (SOCKS5 and HTTP) to [port]; the core restarts it.
  Future<void> setProxyPort(int port) => editSettings((config) {
    final proxy = config['proxy'];
    if (proxy is Map<String, Object?>) {
      proxy['listen'] = withPort(proxy['listen'] as String? ?? '', port);
    }
  });

  /// Runs a request for a page (servers, logs, routing tools) with the
  /// connection's error handling; errors reach the caller.
  Future<T> call<T>(Future<T> Function(CoreApi api) request) async {
    try {
      return await request(_require());
    } on CoreUnavailable catch (e) {
      _lost(e);
      if (!_disposed) notifyListeners();
      rethrow;
    }
  }

  /// Chooses the location (a country code, `fastest`, or empty for the
  /// recommended one); the proxy restarts on it.
  Future<void> setLocation(String country) {
    _currentCountry = country;
    return _act(() => _require().setLocation(country));
  }

  /// The location the Servers page read from the core's config, so the
  /// monitor knows which server is "the current one" before the user
  /// picks another.
  void noteCurrentCountry(String country) {
    _currentCountry = country;
  }

  /// Stops polling, before the app quits.
  void stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> activate(Account a) =>
      _account(a.id, () => _require().activateAccount(a.id));

  Future<void> setEnabled(Account a, bool enabled) =>
      _account(a.id, () => _require().setAccountEnabled(a.id, enabled));

  Future<void> refreshQuota(Account a) =>
      _account(a.id, () => _require().refreshAccount(a.id));

  /// Reads the quota again for every account whose figure is [after] old or
  /// more, which the accounts page asks for when it opens. An account that is
  /// not in use is never read otherwise, so its figure keeps the limit that
  /// was in force when it was last used, long after that limit changed.
  /// Failures are passed over: this runs on its own, with nobody to tell.
  Future<void> refreshStaleQuotas({
    Duration after = const Duration(days: 1),
  }) async {
    if (_refreshingQuotas) return;
    _refreshingQuotas = true;
    try {
      final now = DateTime.now();
      for (final a in [...?accounts?.accounts]) {
        if (_disposed) return;
        // An account that needs its user to sign in again, or that has a
        // problem, would only fail and spin its card. One turned off is
        // read like any other: its figure still shows.
        if (a.status == AccountStatus.reauthRequired ||
            a.status == AccountStatus.unavailable) {
          continue;
        }
        final checked = a.usage?.checkedAt;
        if (checked != null && now.difference(checked) < after) continue;
        try {
          await refreshQuota(a);
        } catch (_) {
          // An account that cannot be read keeps the figure it had.
        }
      }
    } finally {
      _refreshingQuotas = false;
    }
  }

  bool _refreshingQuotas = false;

  Future<void> remove(Account a) =>
      _account(a.id, () => _require().removeAccount(a.id));

  /// Moves [a] by [delta] places in the priority order.
  Future<void> move(Account a, int delta) {
    final list = [...?accounts?.accounts];
    final from = list.indexWhere((x) => x.id == a.id);
    final to = from + delta;
    if (from < 0 || to < 0 || to >= list.length) return Future.value();
    list.insert(to, list.removeAt(from));
    return _act(() => _require().setAccountOrder([for (final x in list) x.id]));
  }

  Future<void> _account(String id, Future<void> Function() action) async {
    busyAccounts.add(id);
    notifyListeners();
    try {
      await _act(action);
    } finally {
      busyAccounts.remove(id);
      if (!_disposed) notifyListeners();
    }
  }

  /// Runs [action], then reads the status and accounts again. Errors reach
  /// the caller, which shows them.
  Future<void> _act(Future<void> Function() action) async {
    try {
      await action();
    } on CoreUnavailable catch (e) {
      _lost(e);
      rethrow;
    } finally {
      if (!_disposed) {
        notifyListeners();
        unawaited(refresh(accountsToo: true));
      }
    }
  }

  /// The home page shows "Connecting" until a test confirms the connection
  /// (CoreStatus.confirmedBy); until then it tests again after 5 seconds,
  /// then less often (up to once a minute) while tests keep failing.
  void _retestUnconfirmed(CoreStatus s) {
    final connection = s.state.phase == Phase.running
        ? '${s.proxy?.startedAt}|${s.networkChangedAt}'
        : null;
    if (connection != _seenConnection) {
      _seenConnection = connection;
      _retestAt = null;
      _retestDelay = _retestFirst;
    }
    if (!s.proxyOn ||
        s.state.phase != Phase.running ||
        testing ||
        switchingProxy) {
      return;
    }
    if (s.noNetwork) return;
    // The core owns both kinds of connection attempts.
    if (s.autoConnecting || s.connectPending) return;
    if (s.confirmedBy(lastTest)) {
      _retestAt = null;
      _retestDelay = _retestFirst;
      return;
    }
    final now = DateTime.now();
    if (_retestAt != null && now.isBefore(_retestAt!)) return;
    _retestAt = now.add(_retestDelay);
    final doubled = _retestDelay * 2;
    _retestDelay = doubled > _retestMax ? _retestMax : doubled;
    unawaited(runTest().catchError((Object _) {}));
  }

  /// The delay on the home page is one moment's, and stays until the next
  /// test: one that is high may be a passing queue, such as the apps' rush
  /// when the VPN comes on, so it is measured again while the app is on the
  /// screen; another one when the app comes back to the front.
  void _refreshDelay(CoreStatus s) {
    final looked = _cameToFront;
    _cameToFront = false;
    final test = lastTest;
    final at = test?.at;
    if (!onScreen || _measuringDelay || testing || switchingProxy) return;
    if (at == null || !s.confirmedBy(test)) return;
    final age = DateTime.now().difference(at);
    final due = test!.responseMs >= delayGoodMs
        ? age >= _highDelayAgain
        : looked && age >= _oldDelay;
    if (!due) return;
    _measuringDelay = true;
    unawaited(_measureDelay());
  }

  Future<void> _measureDelay() async {
    try {
      await _require().delay();
    } on Exception {
      // The next poll says what is wrong.
    } finally {
      _measuringDelay = false;
    }
  }

  bool _cameToFront = false;
  bool _measuringDelay = false;

  // --- Minab VPN Plus: automatic monitoring (ServersPage) ---------------
  // Smart Auto-Failover + Auto-Reconnect. One owner (this controller), one
  // timer, one guard: a 1-second tick checks whether either feature is due
  // and runs at most one cycle at a time. A cycle only starts while the
  // proxy is on and the phase is running; a manual disconnect
  // ([setOn(false)]) stops the timer and cancels the running ping stream.
  // [_monitorRunId] is bumped on every start/stop, so a cycle that was
  // overtaken by a stop finds its awaits stale and does nothing after them.

  AppSettings? _monitorSettings;
  Timer? _monitorTimer;

  /// Bumped whenever monitoring starts or stops; a cycle checks it after
  /// every await.
  int _monitorRunId = 0;

  /// A cycle (ping round, connection test, or recovery) is running.
  bool _monitoringBusy = false;

  /// A recovery is disconnecting/reconnecting on purpose: [setOn(false)]
  /// must not stop the monitoring then.
  bool _inRecovery = false;

  /// The running background ping stream, cancelled by [stopMonitoring].
  StreamSubscription<PingEvent>? _monitorPingSub;

  DateTime? _lastFailoverAt;
  DateTime? _lastReconnectAt;

  /// Failed ping rounds in a row, per server code (lower-case).
  final Map<String, int> _failoverFailures = {};

  /// The latest real delay per server code (lower-case), from the
  /// background ping rounds.
  final Map<String, Location> _lastPing = {};

  /// Failed connection tests in a row (Auto-Reconnect counts 2).
  int _reconnectFailures = 0;

  /// The connected location: a country code, `fastest`, or '' (recommended).
  String _currentCountry = '';

  /// A short human-readable line for the Servers page: what the monitor
  /// did last (switched, reconnected, or is watching).
  String monitoringStatus = '';

  bool get monitoringActive => _monitorTimer != null;

  int failoverFailuresFor(String code) =>
      _failoverFailures[code.toLowerCase()] ?? 0;

  int? lastPingMsFor(String code) =>
      _lastPing[code.toLowerCase()]?.answered == true
      ? _lastPing[code.toLowerCase()]!.pingMs
      : null;

  /// Arms the background monitoring with the user's [settings]. The timer
  /// itself does nothing until the proxy is connected; see [_monitorTick].
  void startMonitoring(AppSettings settings) {
    _monitorSettings = settings;
    _monitorRunId++;
    _monitorTimer?.cancel();
    _monitorTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(_monitorTick()),
    );
    if (!_disposed) notifyListeners();
  }

  /// Stops the timer, cancels the running ping stream, and forgets the
  /// failure counts. A cycle already awaiting finds [_monitorRunId] stale
  /// and stops after its await instead of acting.
  void stopMonitoring() {
    _monitorRunId++;
    _monitorTimer?.cancel();
    _monitorTimer = null;
    unawaited(_monitorPingSub?.cancel());
    _monitorPingSub = null;
    _failoverFailures.clear();
    _reconnectFailures = 0;
    if (!_disposed) notifyListeners();
  }

  Future<void> _monitorTick() async {
    final settings = _monitorSettings;
    if (settings == null ||
        _monitorTimer == null ||
        _monitoringBusy ||
        _disposed) {
      return;
    }
    final s = status;
    if (s == null || !s.proxyOn || s.state.phase != Phase.running) return;
    if (!settings.smartFailoverEnabled && !settings.autoReconnectEnabled) {
      return;
    }
    final now = DateTime.now();
    final failoverDue =
        settings.smartFailoverEnabled &&
        (_lastFailoverAt == null ||
            now.difference(_lastFailoverAt!) >=
                Duration(seconds: settings.failoverIntervalSec));
    final reconnectDue =
        settings.autoReconnectEnabled &&
        (_lastReconnectAt == null ||
            now.difference(_lastReconnectAt!) >=
                Duration(seconds: settings.autoReconnectIntervalSec));
    if (!failoverDue && !reconnectDue) return;
    _monitoringBusy = true;
    final runId = _monitorRunId;
    try {
      var failoverOutage = false;
      var reconnectOutage = false;
      if (failoverDue && runId == _monitorRunId) {
        _lastFailoverAt = now;
        failoverOutage = await _failoverRound(settings, runId);
      }
      // A confirmed failover outage goes straight to recovery (which, when
      // both features are on, tries the reconnect first); no extra test
      // round is needed before it.
      if (!failoverOutage && reconnectDue && runId == _monitorRunId) {
        _lastReconnectAt = now;
        reconnectOutage = await _reconnectRound(runId);
      }
      if ((failoverOutage || reconnectOutage) && runId == _monitorRunId) {
        await _recover(
          settings,
          failoverOutage: failoverOutage,
          reconnectOutage: reconnectOutage,
          runId: runId,
        );
      }
    } finally {
      _monitoringBusy = false;
    }
  }

  /// One background ping round over the connected server and the whole
  /// failover set. Returns true when the current server's failure count
  /// reached its configured number of tests.
  Future<bool> _failoverRound(AppSettings settings, int runId) async {
    final current = _currentCountry.toLowerCase();
    final codes = <String>{
      if (current.isNotEmpty && current != 'fastest') current,
      ...settings.failoverServers,
    }.toList();
    if (codes.isEmpty) return false;
    try {
      final events = await call(
        (api) async => api.pingLocationsLive(codes, fresh: false),
      );
      if (runId != _monitorRunId || _disposed) return false;
      final done = Completer<bool>();
      _monitorPingSub = events.listen(
        (event) {
          if (event.location != null) {
            _lastPing[event.location!.code.toLowerCase()] = event.location!;
          }
          if (event.result != null) {
            for (final loc in event.result!.locations) {
              _lastPing[loc.code.toLowerCase()] = loc;
            }
          }
        },
        onError: (_) {
          if (!done.isCompleted) done.complete(false);
        },
        onDone: () {
          if (!done.isCompleted) done.complete(true);
        },
      );
      await done.future;
      _monitorPingSub = null;
      if (runId != _monitorRunId || _disposed) return false;
      if (current.isEmpty || current == 'fastest') {
        // The core picked the server: its health is judged by a connection
        // test through the tunnel instead of a ping of a named country.
        return await _mainServerDownByTest(settings, runId);
      }
      final loc = _lastPing[current];
      if (loc != null && loc.answered) {
        _failoverFailures[current] = 0;
        return false;
      }
      _failoverFailures[current] = (_failoverFailures[current] ?? 0) + 1;
      return _failoverFailures[current]! >= settings.failoverTestsFor(current);
    } on CoreUnavailable {
      return false;
    } on CoreApiException {
      return false;
    }
  }

  /// One connection test for a recommended/fastest location, whose server
  /// has no country code to ping. Counts like a failed ping round.
  Future<bool> _mainServerDownByTest(AppSettings settings, int runId) async {
    final key = _currentCountry.toLowerCase();
    try {
      final test = await _require().test();
      if (runId != _monitorRunId || _disposed) return false;
      if (test.ok) {
        _failoverFailures[key] = 0;
        return false;
      }
    } on CoreApiException catch (e) {
      // 409: the proxy is not running; that is not a failed server.
      if (e.statusCode == 409) return false;
    } on CoreUnavailable {
      return false;
    }
    _failoverFailures[key] = (_failoverFailures[key] ?? 0) + 1;
    return _failoverFailures[key]! >= settings.failoverTestsFor(key);
  }

  /// One connection test for Auto-Reconnect. Returns true after two
  /// failed tests in a row.
  Future<bool> _reconnectRound(int runId) async {
    try {
      final test = await _require().test();
      if (runId != _monitorRunId || _disposed) return false;
      if (test.ok) {
        _reconnectFailures = 0;
        return false;
      }
    } on CoreApiException catch (e) {
      if (e.statusCode == 409) return false;
    } on CoreUnavailable {
      return false;
    }
    _reconnectFailures++;
    return _reconnectFailures >= 2;
  }

  /// The recovery both features share, decided by which of them are on:
  /// only failover switches straight to the lowest-ping healthy selected
  /// server; only reconnect disconnects and reconnects the same server;
  /// both together first try one quick reconnect of the same server and
  /// test it, and only switch when that still fails.
  Future<void> _recover(
    AppSettings settings, {
    required bool failoverOutage,
    required bool reconnectOutage,
    required int runId,
  }) async {
    final both =
        settings.smartFailoverEnabled && settings.autoReconnectEnabled;
    if (both) {
      if (await _reconnectSameServer(runId)) {
        // The proxy reports "on" before its phase is running; testing at
        // once would fail with 409 and switch away for nothing.
        await _waitForRunning(runId);
        try {
          final test = await _require().test();
          if (runId == _monitorRunId && test.ok) {
            _resetOutageCounters();
            _setMonitorStatus('reconnected');
            return;
          }
        } on CoreApiException {
          // Still down: fall through to the failover switch.
        } on CoreUnavailable {
          return;
        }
      }
      final best = _bestFailoverServer(settings);
      if (best != null) {
        await _switchToServer(best, runId);
      } else {
        _setMonitorStatus('reconnectFailedNoHealthyServer');
      }
      return;
    }
    if (failoverOutage) {
      final best = _bestFailoverServer(settings);
      if (best != null) await _switchToServer(best, runId);
      return;
    }
    if (reconnectOutage) {
      await _reconnectSameServer(runId);
    }
  }

  /// Waits, briefly, until the polled status shows the proxy running
  /// again after a reconnect, so a test after it is a real test.
  Future<void> _waitForRunning(int runId) async {
    for (var i = 0; i < 10; i++) {
      if (runId != _monitorRunId || _disposed) return;
      final s = status;
      if (s != null && s.proxyOn && s.state.phase == Phase.running) return;
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (runId != _monitorRunId || _disposed) return;
      await refresh();
    }
  }

  /// The healthy selected server with the lowest real delay, other than
  /// the current one; null when none answered lately.
  String? _bestFailoverServer(AppSettings settings) {
    final current = _currentCountry.toLowerCase();
    String? best;
    var bestMs = 1 << 30;
    for (final code in settings.failoverServers) {
      if (code == current) continue;
      final loc = _lastPing[code];
      if (loc == null || !loc.answered) continue;
      if (loc.pingMs < bestMs) {
        bestMs = loc.pingMs;
        best = code;
      }
    }
    return best;
  }

  /// Disconnects and immediately reconnects the same server. Returns
  /// false when the run was stopped midway.
  Future<bool> _reconnectSameServer(int runId) async {
    _inRecovery = true;
    try {
      await setOn(false);
      if (runId != _monitorRunId || _disposed) return false;
      await setOn(true);
      if (runId != _monitorRunId || _disposed) return false;
      _resetOutageCounters();
      _setMonitorStatus('reconnected');
      return true;
    } on CoreUnavailable {
      return false;
    } on CoreApiException {
      return false;
    } finally {
      _inRecovery = false;
    }
  }

  Future<void> _switchToServer(String code, int runId) async {
    if (runId != _monitorRunId || _disposed) return;
    _inRecovery = true;
    try {
      await setLocation(code);
      if (runId != _monitorRunId || _disposed) return;
      _resetOutageCounters();
      _setMonitorStatus('switchedTo:$code');
    } on CoreUnavailable {
      // The next tick tries again.
    } on CoreApiException {
      // The next tick tries again.
    } finally {
      _inRecovery = false;
    }
  }

  void _resetOutageCounters() {
    _failoverFailures.clear();
    _reconnectFailures = 0;
  }

  void _setMonitorStatus(String value) {
    monitoringStatus = value;
    if (!_disposed) notifyListeners();
  }

  static const _highDelayAgain = Duration(seconds: 10);
  static const _oldDelay = Duration(minutes: 1);

  CoreApi _require() {
    final api = _api;
    if (api == null) {
      throw unavailable ?? const CoreUnavailable(CoreProblem.notAnswering);
    }
    return api;
  }

  @override
  void dispose() {
    _disposed = true;
    stopMonitoring();
    _timer?.cancel();
    _quick?.cancel();
    _api?.close();
    super.dispose();
  }
}
