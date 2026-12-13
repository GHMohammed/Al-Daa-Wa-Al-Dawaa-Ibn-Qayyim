import 'package:al_daa_wal_dawaa/data/services/device_service.dart';
import 'package:al_daa_wal_dawaa/domain/providers/bulk_download_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/bulk_download_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _mb = 1024 * 1024;

BulkWait _wait(
  NetworkKind network, {
  bool wifiOnly = true,
  int? free = 5000 * _mb,
  int needed = 30 * _mb,
}) =>
    bulkWaitFor(
      network: network,
      wifiOnly: wifiOnly,
      freeBytes: free,
      neededBytes: needed,
    );

void main() {
  group('bulkWaitFor', () {
    test('downloads on Wi-Fi with room to spare', () {
      expect(_wait(NetworkKind.unmetered), BulkWait.none);
    });

    test('waits for Wi-Fi on mobile data only when Wi-Fi only is on', () {
      expect(_wait(NetworkKind.metered), BulkWait.wifi);
      expect(_wait(NetworkKind.metered, wifiOnly: false), BulkWait.none);
    });

    test('waits for a connection when offline, whatever the setting', () {
      expect(_wait(NetworkKind.none), BulkWait.offline);
      expect(_wait(NetworkKind.none, wifiOnly: false), BulkWait.offline);
    });

    test('an unknown network does not block the download', () {
      expect(_wait(NetworkKind.unknown), BulkWait.none);
    });

    test('stops before the lesson would eat into the margin', () {
      expect(
        _wait(NetworkKind.unmetered, free: 300 * _mb + 29 * _mb),
        BulkWait.space,
      );
      expect(
        _wait(NetworkKind.unmetered, free: 300 * _mb + 30 * _mb),
        BulkWait.none,
      );
    });

    test('unknown free space does not block the download', () {
      expect(_wait(NetworkKind.unmetered, free: null), BulkWait.none);
    });
  });

  test('formatBytes uses MB below 1 GB and one decimal above', () {
    expect(formatBytes(240 * _mb), '240 م.ب');
    expect(formatBytes(1.94 * 1024 * _mb), '1.9 غ.ب');
  });

  test('BulkEstimate.fits keeps the safety margin', () {
    const needed = 1000 * _mb;
    expect(
      const BulkEstimate(count: 3, bytes: needed, freeBytes: needed).fits,
      isFalse,
    );
    expect(
      const BulkEstimate(
        count: 3,
        bytes: needed,
        freeBytes: needed + bulkSpaceMargin,
      ).fits,
      isTrue,
    );
    expect(
      const BulkEstimate(count: 3, bytes: needed, freeBytes: null).fits,
      isTrue,
    );
  });

  test('Wi-Fi only is on by default and remembered', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(container.read(appSettingsProvider).downloadWifiOnly, isTrue);
    await container
        .read(appSettingsProvider.notifier)
        .setDownloadWifiOnly(false);
    expect(prefs.getBool('download_wifi_only'), isFalse);

    final again = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(again.dispose);
    expect(again.read(appSettingsProvider).downloadWifiOnly, isFalse);
  });
}
