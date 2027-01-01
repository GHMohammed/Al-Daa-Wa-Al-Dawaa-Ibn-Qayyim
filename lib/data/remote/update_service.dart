import 'dart:convert';
import 'dart:io';

import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';

/// بيانات التحديث المُعاد من الخادم
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.apkUrl,
    required this.notes,
  });

  final String version;
  final String apkUrl;
  final String notes;
}

/// خدمة التحقق من وجود تحديث جديد
class UpdateService {
  UpdateService._();

  /// نص version.json من الرابط الثابت، أو null عند أي خطأ (ومنه أن يرد Drive
  /// بصفحة بدل الملف): لا يُعطّل التطبيق
  static Future<String?> fetch() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      // المهلة تشمل الطلب وقراءة الرد، لا الاتصال وحده
      final body = await () async {
        final request =
            await client.getUrl(Uri.parse(AppConstants.updateCheckUrl));
        final response = await request.close();
        if (response.statusCode != 200) return '';
        return response.transform(utf8.decoder).join();
      }()
          .timeout(const Duration(seconds: 20));
      json.decode(body);
      return body;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// يقرأ version.json. null إن لم يكن الإصدار فيه أحدث من المثبّت، أو لم
  /// يكن له رابط تحميل، أو لم يُفهم النص
  static UpdateInfo? parse(String body) {
    try {
      final map = json.decode(body) as Map<String, dynamic>;
      final remoteVersion = (map['version'] as String?)?.trim() ?? '';
      final apkUrl = (map['apk_url'] as String?)?.trim() ?? '';
      final notes = (map['notes'] as String?)?.trim() ?? '';

      if (apkUrl.isEmpty) return null;
      if (!_isNewer(remoteVersion, AppConstants.appVersion)) return null;

      return UpdateInfo(
        version: remoteVersion,
        apkUrl: apkUrl,
        notes: notes,
      );
    } catch (_) {
      return null;
    }
  }

  /// يُعيد true إذا كان [remote] أحدث من [current] (مقارنة semver بسيطة)
  static bool _isNewer(String remote, String current) {
    final r = _parts(remote);
    final c = _parts(current);
    for (var i = 0; i < 3; i++) {
      final rv = i < r.length ? r[i] : 0;
      final cv = i < c.length ? c[i] : 0;
      if (rv > cv) return true;
      if (rv < cv) return false;
    }
    return false;
  }

  static List<int> _parts(String v) =>
      v.split('.').map((s) => int.tryParse(s) ?? 0).toList();
}
