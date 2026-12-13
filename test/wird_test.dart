import 'dart:convert';
import 'dart:io';

import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:al_daa_wal_dawaa/domain/wird.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<WirdPassage> _passages(int n) => [
      for (var i = 0; i < n; i++)
        WirdPassage(text: 'مقطع $i', section: 0, paragraph: i),
    ];

void main() {
  group('wird asset', () {
    late List<WirdPassage> passages;
    late BookModel book;

    setUpAll(() async {
      final wird = jsonDecode(await File(wirdAssetPath).readAsString())
          as Map<String, dynamic>;
      passages = [
        for (final p in wird['passages'] as List)
          WirdPassage.fromJson(p as Map<String, dynamic>),
      ];
      book = BookModel.fromJson(
        jsonDecode(await File('assets/data/book.json').readAsString())
            as Map<String, dynamic>,
      );
    });

    test('every passage points at a real paragraph', () {
      expect(passages, isNotEmpty);
      for (final p in passages) {
        expect(p.section, lessThan(book.sections.length));
        expect(
          p.paragraph,
          lessThan(book.sections[p.section].paragraphs.length),
        );
      }
    });

    test('passages are short and unvowelled outside Quran verses', () {
      final tashkeel = RegExp('[ً-ْٰ]');
      for (final p in passages) {
        final outsideVerses = p.text.replaceAll(RegExp('﴿[^﴾]*﴾'), '');
        expect(tashkeel.hasMatch(outsideVerses), isFalse, reason: p.text);
        expect(p.text.replaceAll(tashkeel, '').length, lessThanOrEqualTo(200));
      }
    });

    test('every hadith of the Prophet names its source', () {
      for (final p in passages) {
        if (p.text.contains('رسول الله ﷺ: «')) {
          expect(p.source, isNotNull, reason: p.text);
        }
      }
    });
  });

  test('the passage changes daily and cycles through all of them', () {
    final seen = <int>{};
    for (var d = 0; d < 10; d++) {
      seen.add(wirdIndexFor(DateTime(2026, 12, 20 + d), 10));
    }
    expect(seen.length, 10);
    expect(
      wirdIndexFor(DateTime(2026, 12, 20, 23, 59), 10),
      wirdIndexFor(DateTime(2026, 12, 20), 10),
    );
  });

  test('reminders: two weeks ahead, today only if its time is still to come',
      () {
    final passages = _passages(5);
    final morning = wirdReminders(DateTime(2026, 12, 20, 6), 7 * 60, passages);
    expect(morning.length, 14);
    expect(morning.first.at, DateTime(2026, 12, 20, 7));

    final later = wirdReminders(DateTime(2026, 12, 20, 9), 7 * 60, passages);
    expect(later.first.at, DateTime(2026, 12, 21, 7));

    for (final r in later) {
      final p = passages[wirdIndexFor(r.at, passages.length)];
      expect(r.body, p.body);
      expect(r.route, '/book/read?s=0&p=${p.paragraph}&w=1');
      expect(r.title, 'فائدة اليوم');
    }
  });

  test('lead becomes the title, source goes under the text', () {
    const p = WirdPassage(
      text: 'نص',
      section: 1,
      paragraph: 2,
      source: 'رواه مسلم',
      lead: 'من عقوبات المعاصي',
    );
    final r = wirdReminders(DateTime(2026, 12, 20, 6), 7 * 60, const [p]);
    expect(r.first.title, 'من عقوبات المعاصي');
    expect(r.first.body, 'نص\n(رواه مسلم)');
  });

  test('daily wird is off by default at 7:00, and remembered', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);
    expect(c.read(appSettingsProvider).wird, isFalse);
    expect(c.read(appSettingsProvider).wirdMinutes, 7 * 60);
    await c.read(appSettingsProvider.notifier).setWird(true);
    await c.read(appSettingsProvider.notifier).setWirdMinutes(6 * 60 + 30);

    final again = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(again.dispose);
    expect(again.read(appSettingsProvider).wird, isTrue);
    expect(again.read(appSettingsProvider).wirdMinutes, 6 * 60 + 30);
  });

  test('while paused, nothing is scheduled even if it was turned on', () async {
    SharedPreferences.setMockInitialValues({'daily_wird': true});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);
    expect(c.read(appSettingsProvider).wird, isTrue);
    if (!AppConstants.dailyBenefitEnabled) {
      expect(c.read(wirdPlanProvider)?.reminders, isEmpty);
    }
  });
}
