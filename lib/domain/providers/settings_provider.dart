import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// يُعيَّن من main بعد تحميل SharedPreferences، حتى تُطبَّق السمة من أول إطار
final sharedPrefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError(
    'يجب تهيئة sharedPrefsProvider من main عبر override',
  ),
);

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.dark,
    this.autoplayNext = true,
    this.reminder = false,
    this.reminderMinutes = 20 * 60,
    this.downloadWifiOnly = true,
  });

  /// مظهر التطبيق — الداكن افتراضياً
  final ThemeMode themeMode;

  /// تشغيل الدرس التالي تلقائياً عند انتهاء الدرس الحالي
  final bool autoplayNext;

  /// تذكير يومي بالاستماع — معطّل حتى يفعّله المستخدم
  final bool reminder;

  /// وقت التذكير بالدقائق من منتصف الليل — الثامنة مساءً افتراضياً
  final int reminderMinutes;

  /// تحميل الدروس عبر الواي فاي فقط — مفعّل افتراضياً حفاظاً على باقة الجوال
  final bool downloadWifiOnly;

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? autoplayNext,
    bool? reminder,
    int? reminderMinutes,
    bool? downloadWifiOnly,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        autoplayNext: autoplayNext ?? this.autoplayNext,
        reminder: reminder ?? this.reminder,
        reminderMinutes: reminderMinutes ?? this.reminderMinutes,
        downloadWifiOnly: downloadWifiOnly ?? this.downloadWifiOnly,
      );
}

final appSettingsProvider =
    StateNotifierProvider<AppSettingsNotifier, AppSettings>(
  (ref) => AppSettingsNotifier(ref.watch(sharedPrefsProvider)),
);

class AppSettingsNotifier extends StateNotifier<AppSettings> {
  AppSettingsNotifier(this._prefs)
      : super(
          AppSettings(
            themeMode:
                ThemeMode.values.asNameMap()[_prefs.getString(_themeKey)] ??
                    const AppSettings().themeMode,
            autoplayNext: _prefs.getBool(_autoplayKey) ?? true,
            reminder: _prefs.getBool(_reminderKey) ?? false,
            reminderMinutes: _prefs.getInt(_reminderTimeKey) ??
                const AppSettings().reminderMinutes,
            downloadWifiOnly: _prefs.getBool(_wifiOnlyKey) ?? true,
          ),
        );

  static const _themeKey = 'theme_mode';
  static const _autoplayKey = 'autoplay_next';
  static const _reminderKey = 'daily_reminder';
  static const _reminderTimeKey = 'daily_reminder_minutes';
  static const _wifiOnlyKey = 'download_wifi_only';

  final SharedPreferences _prefs;

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await _prefs.setString(_themeKey, mode.name);
  }

  Future<void> setAutoplayNext(bool value) async {
    state = state.copyWith(autoplayNext: value);
    await _prefs.setBool(_autoplayKey, value);
  }

  Future<void> setReminder(bool value) async {
    state = state.copyWith(reminder: value);
    await _prefs.setBool(_reminderKey, value);
  }

  Future<void> setReminderMinutes(int minutes) async {
    state = state.copyWith(reminderMinutes: minutes);
    await _prefs.setInt(_reminderTimeKey, minutes);
  }

  Future<void> setDownloadWifiOnly(bool value) async {
    state = state.copyWith(downloadWifiOnly: value);
    await _prefs.setBool(_wifiOnlyKey, value);
  }
}
