import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:minab_vpn_plus/app_settings.dart';
import 'package:minab_vpn_plus/core/core_api.dart';
import 'package:minab_vpn_plus/core/core_controller.dart';
import 'package:minab_vpn_plus/core/models.dart';
import 'package:minab_vpn_plus/l10n/app_localizations.dart';
import 'package:minab_vpn_plus/ui/app.dart';
import 'package:minab_vpn_plus/ui/settings_page.dart';

class _CleanDnsFakeApi implements CoreApi {
  bool cleanExitDns = false;

  @override
  CoreEndpoint get endpoint =>
      CoreEndpoint(Uri.parse('http://127.0.0.1:9'), 'test');

  @override
  void close() {}

  @override
  Future<CoreStatus> status() async => CoreStatus.fromJson({
    'state': {'phase': 'running', 'message': 'Proxy running'},
    'system_proxy': 'clear',
    'system_proxy_supported': false,
    'accounts': {'total': 1, 'ready': 1},
    'clean_exit_dns': cleanExitDns,
    'dns': 'Automatic',
  });

  @override
  Future<AccountList> accounts() async => AccountList.fromJson({
    'accounts': const [],
  });

  @override
  Future<Map<String, Object?>> settings() async => {
    'dns': {
      'servers': ['https://1.1.1.1/dns-query'],
      'fallback_to_system': true,
      'clean_exit_dns': cleanExitDns,
    },
  };

  @override
  Future<void> saveSettings(Map<String, Object?> config) async {
    final dns = config['dns'];
    if (dns is Map<String, Object?>) {
      cleanExitDns = dns['clean_exit_dns'] == true;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final locale in const [Locale('en'), Locale('fa')]) {
    testWidgets(
      'Clean Exit DNS featured card renders and toggles in ${locale.languageCode}',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final api = _CleanDnsFakeApi();
        final core = CoreController(
          () async => api,
          pollInterval: const Duration(hours: 1),
        );
        addTearDown(core.dispose);
        await core.refresh();

        final settings = AppSettings();
        final l = await AppLocalizations.delegate.load(locale);

        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            localizationsDelegates: VpnApp.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SettingsPage(core: core, settings: settings),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(l.cleanExitDns), findsOneWidget);
        expect(api.cleanExitDns, isFalse);

        await tester.tap(find.byType(Switch).first);
        await tester.pumpAndSettle();

        expect(api.cleanExitDns, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
