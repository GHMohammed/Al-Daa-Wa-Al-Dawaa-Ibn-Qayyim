import 'dart:async';

import 'package:al_daa_wal_dawaa/data/remote/update_service.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// من أين يُقرأ وصف آخر إصدار
final updateFetchProvider =
    Provider<Future<String?> Function()>((_) => UpdateService.fetch);

/// إصدار أحدث من المثبّت. null إن لم يوجد، أو قال المستخدم «لاحقاً»
final updateProvider = StateNotifierProvider<UpdateNotifier, UpdateInfo?>(
  (ref) => UpdateNotifier(
    ref.watch(sharedPrefsProvider),
    ref.watch(updateFetchProvider),
  ),
);

class UpdateNotifier extends StateNotifier<UpdateInfo?> {
  UpdateNotifier(this._prefs, Future<String?> Function() fetch) : super(null) {
    // ما عُرف في فتح سابق يظهر من أول إطار، فلا تتحرك الصفحة بعد فتحها
    _show(_prefs.getString(_infoKey));
    unawaited(_refresh(fetch));
  }

  static const _infoKey = 'update_info';
  static const _laterKey = 'update_later_at';

  /// المدة التي تسكتها «لاحقاً»
  static const _rest = Duration(days: 7);

  final SharedPreferences _prefs;

  Future<void> _refresh(Future<String?> Function() fetch) async {
    final release = await fetch();
    if (release == null || !mounted) return;
    unawaited(_prefs.setString(_infoKey, release));
    _show(release);
  }

  void _show(String? release) =>
      state = release == null || _resting ? null : UpdateService.parse(release);

  bool get _resting {
    final at = DateTime.tryParse(_prefs.getString(_laterKey) ?? '');
    if (at == null) return false;
    final since = DateTime.now().difference(at);
    // سالب: كانت ساعة الهاتف متقدمة ثم ضُبطت
    return !since.isNegative && since < _rest;
  }

  Future<void> later() async {
    state = null;
    await _prefs.setString(_laterKey, DateTime.now().toIso8601String());
  }
}
