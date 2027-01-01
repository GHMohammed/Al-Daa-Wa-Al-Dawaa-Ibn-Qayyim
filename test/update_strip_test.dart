import 'dart:async';
import 'dart:convert';

import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/domain/providers/update_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'readable.dart';

void main() {
  setUpAll(useTempDatabase);

  String release(String version, {String url = 'https://example.test/a.apk'}) =>
      jsonEncode({
        'version': version,
        'apk_url': url,
        'notes': 'الجديد: قوالب لصورة المشاركة',
      });

  final strip = find.text('الإصدار 99.0.0 متاح');

  Future<void> open(
    WidgetTester tester, {
    FutureOr<String?> Function()? fetch,
    Map<String, Object> prefs = const {},
    bool dark = true,
  }) async {
    await usePhone(tester);
    // تطبيق جديد لا الذي قبله
    await tester.pumpWidget(const SizedBox());
    await pumpApp(
      tester,
      home: const HomeScreen(),
      prefs: prefs,
      dark: dark,
      overrides: [
        updateFetchProvider.overrideWithValue(
          () async => await (fetch ?? () => release('99.0.0'))(),
        ),
      ],
    );
    await tester.pumpAndSettle();
  }

  /// ما حفظه التطبيق، ليُفتح به مرة أخرى
  Future<Map<String, Object>> saved() async {
    final prefs = await SharedPreferences.getInstance();
    return {for (final key in prefs.getKeys()) key: prefs.get(key)!};
  }

  testWidgets('إصدار أحدث: شريط في الرئيسية، لا نافذة تقطع المستخدم',
      (tester) async {
    await open(tester);
    expect(strip, findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  for (final (name, body) in [
    ('الإصدار نفسه', release(AppConstants.appVersion)),
    ('إصدار أقدم', release('1.0.0')),
    ('بلا رابط تحميل', release('99.0.0', url: '')),
    ('رد غير مفهوم', '<html>'),
  ]) {
    testWidgets('لا شريط: $name', (tester) async {
      await open(tester, fetch: () => body);
      expect(find.textContaining('متاح'), findsNothing);
    });
  }

  testWidgets('«لاحقاً» تخفيه أسبوعاً ثم يعود', (tester) async {
    await open(tester);
    await tester.tap(find.text('لاحقاً'));
    await tester.pumpAndSettle();
    expect(strip, findsNothing);

    final prefs = await saved();
    await open(tester, prefs: prefs);
    expect(strip, findsNothing);

    String ago(Duration time) =>
        DateTime.now().subtract(time).toIso8601String();
    prefs['update_later_at'] = ago(const Duration(days: 6, hours: 23));
    await open(tester, prefs: prefs);
    expect(strip, findsNothing);

    prefs['update_later_at'] = ago(const Duration(days: 7));
    await open(tester, prefs: prefs);
    expect(strip, findsOneWidget);
  });

  testWidgets('في الفتحات التالية يظهر فوراً، فلا تتحرك القائمة بعد فتحها',
      (tester) async {
    await open(tester);
    await open(
      tester,
      prefs: await saved(),
      fetch: () => Completer<String?>().future,
    );
    expect(strip, findsOneWidget);
  });

  testWidgets('يختفي بعد تثبيت الإصدار الجديد، ولو بلا اتصال', (tester) async {
    await open(
      tester,
      prefs: {'update_info': release(AppConstants.appVersion)},
      fetch: () => null,
    );
    expect(find.textContaining('متاح'), findsNothing);
  });

  group('الضغط عليه', () {
    final links = <String>[];
    late bool browser;

    setUp(() {
      links.clear();
      browser = true;
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            ..setMockMethodCallHandler(channel, (call) async {
              links.add((call.arguments as Map)['url'] as String);
              return browser;
            });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    });

    Future<void> update(WidgetTester tester) async {
      await open(tester);
      await tester.tap(strip);
      await tester.pumpAndSettle();
      expect(find.text('الجديد: قوالب لصورة المشاركة'), findsOneWidget);
      await tester.tap(find.text('تحديث الآن'));
      await tester.pumpAndSettle();
    }

    testWidgets('يعرض الجديد، و«تحديث الآن» يفتح رابط التحميل', (tester) async {
      await update(tester);
      expect(links, ['https://example.test/a.apk']);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.textContaining('تعذّر'), findsNothing);
    });

    testWidgets('إن لم يُفتح الرابط قيل ذلك', (tester) async {
      browser = false;
      await update(tester);
      expect(find.text('تعذّر فتح رابط التحديث'), findsOneWidget);
    });

    testWidgets('«لاحقاً» من التفاصيل تخفيه أيضاً', (tester) async {
      await open(tester);
      await tester.tap(strip);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('لاحقاً'),
        ),
      );
      await tester.pumpAndSettle();
      expect(strip, findsNothing);
      expect((await saved()).keys, contains('update_later_at'));
    });
  });

  for (final dark in [true, false]) {
    testWidgets('نصه مقروء في المظهر ${dark ? 'الداكن' : 'الفاتح'}',
        (tester) async {
      await open(tester, dark: dark);
      expect(strip, findsOneWidget);
      expect(unreadable(tester), isEmpty);
    });
  }
}
