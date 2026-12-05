import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:minab_vpn_plus/app_settings.dart';
import 'package:minab_vpn_plus/core/core_api.dart';
import 'package:minab_vpn_plus/core/core_controller.dart';
import 'package:minab_vpn_plus/core/models.dart';
import 'package:minab_vpn_plus/l10n/app_localizations.dart';
import 'package:minab_vpn_plus/ui/app.dart';
import 'package:minab_vpn_plus/ui/servers_page.dart';

class _MonitorFakeApi implements CoreApi {
  String selection = 'de';
  bool active = false;
  String monitorStatus = '';
  String switchedTo = '';
  Map<String, int> pings = const {};
  MonitorConfig monitorConfig = const MonitorConfig();

  final List<MonitorConfig> monitorUpdates = [];

  @override
  CoreEndpoint get endpoint =>
      CoreEndpoint(Uri.parse('http://127.0.0.1:9'), 'test');

  @override
  void close() {}

  @override
  Future<CoreStatus> status() async {
    final now = DateTime.now().toUtc();
    return CoreStatus.fromJson({
      'state': {'phase': 'running', 'message': 'Proxy running'},
      'system_proxy': 'clear',
      'system_proxy_supported': false,
      'accounts': {'total': 1, 'ready': 1},
      'selection': selection,
      'proxy': {
        'listen': '127.0.0.1:10810',
        'country_code': selection.toUpperCase(),
        'country_name': selection.toUpperCase(),
        'started_at': now
            .subtract(const Duration(seconds: 10))
            .toIso8601String(),
      },
      'last_test': {
        'at': now.toIso8601String(),
        'ok': true,
        'http_status': 204,
        'tunnel_ms': 60,
        'tls_ms': 50,
        'response_ms': 40,
        'total_ms': 150,
      },
      'monitor': {
        'active': active,
        'status': monitorStatus,
        'switched_to': switchedTo,
        'pings': pings,
        'config': monitorConfig.toJson(),
      },
    });
  }

  @override
  Future<AccountList> accounts() async => AccountList.fromJson({
    'accounts': [
      {
        'id': 'alice',
        'name': 'alice@example.com',
        'email': 'alice@example.com',
        'enabled': true,
        'active': true,
        'status': 'ready',
      },
    ],
  });

  @override
  Future<LocationList> locations() async => LocationList.fromJson({
    'pinged_at': DateTime.now().toUtc().toIso8601String(),
    'locations': [
      {
        'code': 'REC',
        'name': 'Recommended',
        'city': 'Recommended',
        'recommended': true,
        'ping_ms': 85,
      },
      {'code': 'DE', 'name': 'Germany', 'city': 'Frankfurt', 'ping_ms': 60},
      {'code': 'NL', 'name': 'Netherlands', 'city': 'Amsterdam', 'ping_ms': 95},
      {'code': 'FR', 'name': 'France', 'city': 'Paris', 'ping_ms': 110},
    ],
  });

  @override
  Future<Map<String, Object?>> settings() async => {
    'proxy': {'country': selection},
  };

  @override
  Future<MonitorStatus> setMonitor(MonitorConfig config) async {
    monitorConfig = config;
    monitorUpdates.add(config);
    active = config.anyEnabled;
    if (active && monitorStatus.isEmpty) {
      monitorStatus = 'watching';
    } else if (!active) {
      monitorStatus = '';
    }
    return MonitorStatus(
      active: active,
      status: monitorStatus,
      switchedTo: switchedTo,
      pings: pings,
      config: config,
    );
  }

  @override
  Future<void> setLocation(String country) async {
    selection = country;
  }

  @override
  Future<ConnectionTest> test() async => ConnectionTest.fromJson({
    'at': DateTime.now().toUtc().toIso8601String(),
    'ok': true,
    'response_ms': 40,
  });

  @override
  Future<void> delay() async {}

  @override
  Future<void> retry() async {}

  @override
  Future<Uint8List?> flag(String code) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pumpServersPage(
  WidgetTester tester,
  CoreController core,
  AppSettings settings, {
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: VpnApp.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ServersPage(core: core, settings: settings),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(
  WidgetTester tester,
  Finder finder, {
  double delta = 180,
}) async {
  await tester.scrollUntilVisible(
    finder,
    delta,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> _scrollAndTap(WidgetTester tester, Finder finder) async {
  await _scrollTo(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  for (final locale in const [Locale('en'), Locale('fa')]) {
    testWidgets(
      'ServersPage monitor controls work without overflow in ${locale.languageCode}',
      (tester) async {
        final api = _MonitorFakeApi();
        final core = CoreController(
          () async => api,
          pollInterval: const Duration(hours: 1),
        );
        addTearDown(core.dispose);
        await core.refresh();
        final settings = AppSettings();

        await _pumpServersPage(tester, core, settings, locale: locale);

        // Toggle Smart Auto-Failover ON.
        await _scrollAndTap(tester, find.byType(Switch).first);
        expect(api.monitorUpdates.last.smartFailoverEnabled, isTrue);

        // Select DE and increment its confirmation test count from 2 -> 3.
        await _scrollAndTap(tester, find.byType(Checkbox).at(0));
        expect(api.monitorUpdates.last.failoverServers, {'de'});
        await _scrollAndTap(tester, find.byIcon(Icons.add_rounded).first);
        expect(api.monitorUpdates.last.failoverTestsFor('de'), 3);

        // Select NL as a second failover candidate.
        await _scrollAndTap(tester, find.byType(Checkbox).at(1));
        expect(api.monitorUpdates.last.failoverServers, {'de', 'nl'});

        // Toggle Auto-Reconnect ON as well.
        await _scrollAndTap(tester, find.byType(Switch).last);
        expect(api.monitorUpdates.last.autoReconnectEnabled, isTrue);

        // Scroll to the status text at the bottom of monitoring section to verify zero overflow.
        final l = await AppLocalizations.delegate.load(locale);
        final statusFinder = find.text(l.monitorWatching);
        await _scrollTo(tester, statusFinder);
        expect(statusFinder, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'places monitoring above Locations and keeps delays and order identical',
    (tester) async {
      final api = _MonitorFakeApi()
        ..active = true
        ..monitorStatus = 'testing'
        ..pings = {'nl': 35, 'fr': 125, 'de': -1}
        ..monitorConfig = const MonitorConfig(
          smartFailoverEnabled: true,
          failoverServers: {'de', 'nl', 'fr'},
          autoReconnectEnabled: true,
        );
      final core = CoreController(
        () async => api,
        pollInterval: const Duration(hours: 1),
      );
      addTearDown(core.dispose);
      await core.refresh();
      final settings = AppSettings();

      await _pumpServersPage(tester, core, settings);
      final l = await AppLocalizations.delegate.load(const Locale('en'));

      // Smart Auto-Failover / Automatic monitoring must appear ABOVE Locations.
      final monitorHeader = find.text(l.autoMonitorSection);
      final locationsHeader = find.text(l.locationsSection);
      await _scrollTo(tester, monitorHeader);
      final monitorY = tester.getTopLeft(monitorHeader).dy;
      await _scrollTo(tester, locationsHeader);
      final locationsY = tester.getTopLeft(locationsHeader).dy;
      expect(monitorY, lessThan(locationsY));

      // Identical ping values and sort order across BOTH sections (NL 35ms, FR 125ms, DE No answer).
      await _scrollTo(tester, monitorHeader, delta: -240);
      expect(find.text(l.milliseconds(35)), findsWidgets);
      final nlFailoverY = tester.getTopLeft(find.text('Netherlands').first).dy;
      final frFailoverY = tester.getTopLeft(find.text('France').first).dy;
      final deFailoverY = tester.getTopLeft(find.text('Germany').first).dy;
      expect(nlFailoverY, lessThan(frFailoverY));
      expect(frFailoverY, lessThan(deFailoverY));

      await _scrollTo(tester, find.text('Amsterdam'));
      final nlLocY = tester.getTopLeft(find.text('Netherlands').last).dy;
      final frLocY = tester.getTopLeft(find.text('France').last).dy;
      final deLocY = tester.getTopLeft(find.text('Germany').last).dy;
      expect(nlLocY, lessThan(frLocY));
      expect(frLocY, lessThan(deLocY));
      expect(find.text(l.milliseconds(35)), findsWidgets);
    },
  );

  testWidgets(
    'displays live pings, monitor statuses, selection changes, and keeps running after dispose',
    (tester) async {
      final api = _MonitorFakeApi()
        ..active = true
        ..monitorStatus = 'testing'
        ..pings = {'de': 44, 'nl': -1, 'fr': 125}
        ..monitorConfig = const MonitorConfig(
          smartFailoverEnabled: true,
          failoverServers: {'de', 'nl', 'fr'},
          autoReconnectEnabled: true,
        );
      final core = CoreController(
        () async => api,
        pollInterval: const Duration(hours: 1),
      );
      addTearDown(core.dispose);
      await core.refresh();
      final settings = AppSettings();

      await _pumpServersPage(tester, core, settings);
      final l = await AppLocalizations.delegate.load(const Locale('en'));

      // Live background ping ms and failure chips appear in failover rows.
      await _scrollTo(tester, find.text(l.milliseconds(44)));
      expect(find.text(l.milliseconds(44)), findsOneWidget);
      await _scrollTo(tester, find.text(l.noAnswer));
      expect(find.text(l.noAnswer), findsOneWidget);

      // Monitor status label transitions: testing -> reconnecting -> switched.
      await _scrollTo(tester, find.text(l.monitorTesting));
      expect(find.text(l.monitorTesting), findsOneWidget);

      api.monitorStatus = 'reconnecting';
      await core.refresh();
      await tester.pumpAndSettle();
      expect(find.text(l.monitorReconnecting), findsOneWidget);

      // Background switch to NL updates status text and radio selection.
      api.selection = 'nl';
      api.monitorStatus = 'switched';
      api.switchedTo = 'NL';
      await core.refresh();
      await tester.pumpAndSettle();
      expect(find.text(l.monitorSwitchedTo('Netherlands')), findsOneWidget);

      final nlRow = find.ancestor(
        of: find.text('Amsterdam'),
        matching: find.byType(InkWell),
      );
      final deRow = find.ancestor(
        of: find.text('Frankfurt'),
        matching: find.byType(InkWell),
      );
      await _scrollTo(tester, find.text('Amsterdam'), delta: -180);
      await _scrollTo(tester, find.text('Frankfurt'), delta: -180);
      expect(
        find.descendant(
          of: nlRow,
          matching: find.byIcon(Icons.radio_button_checked_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: deRow,
          matching: find.byIcon(Icons.radio_button_unchecked_rounded),
        ),
        findsOneWidget,
      );

      // Transition to no_healthy_server.
      api.monitorStatus = 'no_healthy_server';
      await core.refresh();
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text(l.monitorNoHealthyServer));
      expect(find.text(l.monitorNoHealthyServer), findsOneWidget);

      // Disposing/leaving ServersPage must NOT stop or change core monitor config.
      final updatesBeforeDispose = api.monitorUpdates.length;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(api.monitorUpdates.length, updatesBeforeDispose);
    },
  );

  testWidgets('migrates legacy AppSettings monitor config to core once', (
    tester,
  ) async {
    final api = _MonitorFakeApi();
    final core = CoreController(
      () async => api,
      pollInterval: const Duration(hours: 1),
    );
    addTearDown(core.dispose);
    await core.refresh();

    final settings = AppSettings()
      ..smartFailoverEnabled = true
      ..failoverServers = {'de', 'fr'}
      ..failoverTestCounts = {'fr': 4}
      ..failoverIntervalSec = 15
      ..autoReconnectEnabled = true
      ..autoReconnectIntervalSec = 20;

    await _pumpServersPage(tester, core, settings);

    expect(api.monitorUpdates.length, 1);
    final migrated = api.monitorUpdates.single;
    expect(migrated.smartFailoverEnabled, isTrue);
    expect(migrated.failoverServers, {'de', 'fr'});
    expect(migrated.failoverTestsFor('fr'), 4);
    expect(migrated.failoverIntervalSec, 15);
    expect(migrated.autoReconnectEnabled, isTrue);
    expect(migrated.autoReconnectIntervalSec, 20);
  });
}
