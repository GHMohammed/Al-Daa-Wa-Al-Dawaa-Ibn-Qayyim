import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// نوع الاتصال الحالي. unknown حين تعذّر السؤال (لا يمنع التحميل)
enum NetworkKind { none, unmetered, metered, unknown }

/// ما يحتاجه التحميل والبث من الجهاز (DeviceChannel.kt في أندرويد)
class DeviceService {
  const DeviceService();

  static const _channel = MethodChannel('al_daa_wal_dawaa/device');

  Future<NetworkKind> network() async {
    try {
      final kind = await _channel.invokeMethod<String>('network');
      return NetworkKind.values.asNameMap()[kind] ?? NetworkKind.unknown;
    } catch (e) {
      debugPrint('[Device] network: $e');
      return NetworkKind.unknown;
    }
  }

  /// المساحة الحرة بالبايت، أو null إن تعذّر معرفتها
  Future<int?> freeBytes() async {
    try {
      return await _channel.invokeMethod<int>('freeBytes');
    } catch (e) {
      debugPrint('[Device] freeBytes: $e');
      return null;
    }
  }

  Future<void> setWifiLock(bool on) async {
    try {
      await _channel.invokeMethod<void>('wifiLock', on);
    } catch (e) {
      debugPrint('[Device] wifiLock: $e');
    }
  }
}

final deviceServiceProvider = Provider<DeviceService>(
  (ref) => const DeviceService(),
);
