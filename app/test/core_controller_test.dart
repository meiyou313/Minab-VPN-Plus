import 'package:flutter_test/flutter_test.dart';
import 'package:minab_vpn_plus/core/core_api.dart';
import 'package:minab_vpn_plus/core/core_controller.dart';
import 'package:minab_vpn_plus/core/models.dart';

/// A core whose next [failNext] reads fail as if the connection dropped.
class _FlakyApi implements CoreApi {
  int failNext = 0;

  @override
  Future<CoreStatus> status() async {
    if (failNext > 0) {
      failNext--;
      throw const CoreUnavailable(CoreProblem.notAnswering, 'connection reset');
    }
    return CoreStatus.fromJson({
      'state': {'phase': 'off', 'message': 'Proxy off'},
    });
  }

  @override
  Future<AccountList> accounts() async => AccountList.fromJson({});

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A running core whose auto-connect tests the connection; it counts the
/// app's own tests.
class _AutoConnectingApi implements CoreApi {
  int tests = 0;
  bool autoConnecting = true;

  @override
  Future<CoreStatus> status() async => CoreStatus.fromJson({
    'state': {'phase': 'running', 'message': 'Proxy running'},
    'system_proxy': 'set',
    'system_proxy_supported': true,
    'auto_connecting': autoConnecting,
  });

  @override
  Future<ConnectionTest> test() async {
    tests++;
    return ConnectionTest.fromJson({'ok': false});
  }

  @override
  Future<AccountList> accounts() async => AccountList.fromJson({});

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A running core whose last test passed [age] ago; it counts the measurements
/// of the delay.
class _DelayApi implements CoreApi {
  _DelayApi(this.responseMs, this.age);

  final int responseMs;
  final Duration age;
  bool passed = true;
  int delays = 0;

  @override
  Future<CoreStatus> status() async => CoreStatus.fromJson({
    'state': {'phase': 'running', 'message': 'Proxy running'},
    'proxy': <String, Object?>{},
    'last_test': {
      'ok': passed,
      'at': DateTime.now().subtract(age).toUtc().toIso8601String(),
      'response_ms': responseMs,
    },
  });

  @override
  Future<void> delay() async => delays++;

  @override
  Future<void> retry() async {}

  @override
  Future<AccountList> accounts() async => AccountList.fromJson({});

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MonitorApi implements CoreApi {
  MonitorConfig config = const MonitorConfig();
  MonitorStatus? lastReturned;
  int setMonitorCalls = 0;

  @override
  Future<CoreStatus> status() async => CoreStatus.fromJson({
    'state': {'phase': 'off', 'message': 'Proxy off'},
    'monitor': {
      'active': config.anyEnabled,
      'status': config.anyEnabled ? 'watching' : '',
      'pings': {'de': 55, 'nl': -1},
      'config': config.toJson(),
    },
  });

  @override
  Future<MonitorStatus> setMonitor(MonitorConfig next) async {
    setMonitorCalls++;
    config = next;
    lastReturned = MonitorStatus(
      active: next.anyEnabled,
      status: next.anyEnabled ? 'watching' : '',
      pings: const {'de': 55, 'nl': -1},
      config: next,
    );
    return lastReturned!;
  }

  @override
  Future<AccountList> accounts() async => AccountList.fromJson({});

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('the delay is measured again', () {
    Future<int> measured(
      _DelayApi api, {
      bool onScreen = true,
      bool cameToFront = false,
    }) async {
      final core = CoreController(
        () async => api,
        pollInterval: const Duration(hours: 1),
      )..onScreen = onScreen;
      await core.refresh();
      if (cameToFront) {
        await core.retryNow();
        await core.refresh();
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
      core.dispose();
      return api.delays;
    }

    const old = Duration(minutes: 2);

    test('while a high one is on the screen', () async {
      expect(await measured(_DelayApi(1500, const Duration(seconds: 15))), 1);
    });

    test('not at once', () async {
      expect(await measured(_DelayApi(1500, const Duration(seconds: 1))), 0);
    });

    test('not while the app is off the screen', () async {
      final api = _DelayApi(1500, old);
      expect(await measured(api, onScreen: false), 0);
    });

    test('a good one only when the app comes back to the front', () async {
      expect(await measured(_DelayApi(150, old)), 0);
      expect(await measured(_DelayApi(150, old), cameToFront: true), 1);
      final fresh = _DelayApi(150, const Duration(seconds: 15));
      expect(await measured(fresh, cameToFront: true), 0);
    });

    test('not after a failed test', () async {
      final api = _DelayApi(1500, old)..passed = false;
      expect(await measured(api), 0);
    });
  });

  // The core's auto-connect tests by itself; the app adds none meanwhile.
  test('no tests of its own while the core auto-connects', () async {
    final api = _AutoConnectingApi();
    final core = CoreController(
      () async => api,
      pollInterval: const Duration(hours: 1),
    );
    await core.refresh();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(core.status?.autoConnecting, isTrue);
    expect(api.tests, 0);

    api.autoConnecting = false;
    await core.refresh();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(api.tests, 1, reason: 'unconfirmed once auto-connect is over');
    core.dispose();
  });

  // Android closes the app's connections when the phone's network goes
  // away; one failed read must not show the core as lost.
  test('one failed read is retried before the core counts as lost', () async {
    final api = _FlakyApi();
    final core = CoreController(
      () async => api,
      pollInterval: const Duration(hours: 1),
    );
    await core.refresh();
    expect(core.unavailable, isNull);

    api.failNext = 1;
    await core.refresh();
    expect(core.unavailable, isNull, reason: 'a single failure is retried');
    await core.refresh();
    expect(core.unavailable, isNull);

    api.failNext = 2;
    await core.refresh();
    await core.refresh();
    expect(core.unavailable?.problem, CoreProblem.notAnswering);
    await core.refresh();
    expect(core.unavailable, isNull, reason: 'it answers again');
    core.dispose();
  });

  group('background monitor state', () {
    test('CoreStatus parses and clamps MonitorConfig and MonitorStatus', () {
      final status = CoreStatus.fromJson({
        'state': {'phase': 'running', 'message': 'ok'},
        'monitor': {
          'active': true,
          'status': 'switched',
          'switched_to': 'FR',
          'current_failures': 2,
          'pings': {'FR': 48, 'DE': -1},
          'config': {
            'smart_failover_enabled': true,
            'failover_servers': ['DE', 'fr', ''],
            'failover_test_counts': {'FR': 9, 'DE': 0},
            'failover_interval_sec': 999,
            'auto_reconnect_enabled': true,
            'auto_reconnect_interval_sec': 2,
          },
        },
      });
      final m = status.monitor!;
      expect(m.active, isTrue);
      expect(m.status, 'switched');
      expect(m.switchedTo, 'FR');
      expect(m.currentFailures, 2);
      expect(m.pingMsFor('fr'), 48);
      expect(m.pingMsFor('de'), isNull);
      expect(m.config.failoverServers, {'de', 'fr'});
      expect(m.config.failoverTestsFor('fr'), MonitorConfig.maxFailoverTests);
      expect(m.config.failoverTestsFor('de'), MonitorConfig.minFailoverTests);
      expect(m.config.failoverTestsFor('nl'), MonitorConfig.defaultFailoverTests);
      expect(m.config.failoverIntervalSec, MonitorConfig.maxIntervalSec);
      expect(m.config.autoReconnectIntervalSec, MonitorConfig.minIntervalSec);
    });

    test('CoreController.setMonitor calls PUT /api/monitor and refreshes status', () async {
      final api = _MonitorApi();
      final core = CoreController(
        () async => api,
        pollInterval: const Duration(hours: 1),
      );
      await core.refresh();
      expect(core.monitor?.active, isFalse);

      await core.setMonitor(
        const MonitorConfig(
          smartFailoverEnabled: true,
          failoverServers: {'de', 'nl'},
          failoverTestCounts: {'de': 4},
          failoverIntervalSec: 20,
          autoReconnectEnabled: true,
          autoReconnectIntervalSec: 15,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(api.setMonitorCalls, 1);
      expect(core.monitor?.active, isTrue);
      expect(core.monitor?.config.smartFailoverEnabled, isTrue);
      expect(core.monitor?.config.autoReconnectEnabled, isTrue);
      expect(core.monitor?.config.failoverServers, {'de', 'nl'});
      expect(core.monitor?.config.failoverTestsFor('de'), 4);
      expect(core.monitor?.pingMsFor('de'), 55);
      core.dispose();
    });
  });
}
