import 'dart:io';

import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ReaderSettings> loaded(ProviderContainer c) async {
    c.read(readerSettingsProvider);
    // _load يقرأ SharedPreferences بعد الإنشاء
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    return c.read(readerSettingsProvider);
  }

  test('font and tashkeel default, persist and reload', () async {
    SharedPreferences.setMockInitialValues({});

    final first = ProviderContainer();
    final defaults = await loaded(first);
    expect(defaults.font, ReaderFont.scheherazade);
    expect(defaults.spacing, ReaderSpacing.normal);
    expect(defaults.tashkeel, isTrue);
    expect(defaults.colors, ReaderColors.classic);
    expect(defaults.theme, ReaderTheme.dark);
    await first.read(readerSettingsProvider.notifier).setFont(ReaderFont.amiri);
    await first.read(readerSettingsProvider.notifier).setTashkeel(false);
    first.dispose();

    final second = ProviderContainer();
    final reloaded = await loaded(second);
    expect(reloaded.font, ReaderFont.amiri);
    expect(reloaded.tashkeel, isFalse);
    expect(reloaded.textSize, reloaded.fontSize * ReaderFont.amiri.scale);
    second.dispose();
  });

  test('colour style and page colour persist', () async {
    SharedPreferences.setMockInitialValues({});
    final first = ProviderContainer();
    await loaded(first);
    await first
        .read(readerSettingsProvider.notifier)
        .setColors(ReaderColors.quranHadith);
    await first
        .read(readerSettingsProvider.notifier)
        .setTheme(ReaderTheme.sepia);
    first.dispose();

    final second = ProviderContainer();
    final reloaded = await loaded(second);
    expect(reloaded.colors, ReaderColors.quranHadith);
    expect(reloaded.theme, ReaderTheme.sepia);
    second.dispose();
  });

  test('a removed colour style falls back to the default', () async {
    SharedPreferences.setMockInitialValues({'reader_colors': 'calm'});
    final c = ProviderContainer();
    expect((await loaded(c)).colors, ReaderColors.classic);
    c.dispose();
  });

  test('an unknown saved font falls back to the default', () async {
    SharedPreferences.setMockInitialValues({'reader_font': 'removed_font'});
    final c = ProviderContainer();
    expect((await loaded(c)).font, ReaderFont.scheherazade);
    c.dispose();
  });

  test('every bundled reader font is registered with its file and licence', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final f in ReaderFont.values) {
      expect(pubspec, contains('family: ${f.family}'), reason: f.name);
    }
    final assets = RegExp(r'asset: (assets/reader_fonts/\S+)')
        .allMatches(pubspec)
        .map((m) => m.group(1)!)
        .toList();
    expect(assets, hasLength(3));
    for (final path in assets) {
      expect(File(path).existsSync(), isTrue, reason: path);
      final licence =
          path.replaceFirst(RegExp(r'(-Regular)?\.ttf$'), '-OFL.txt');
      expect(File(licence).existsSync(), isTrue, reason: licence);
    }
  });

  test('pinching scales the font in half steps within the limits', () {
    expect(ReaderSettings.pinched(20, 1), 20);
    expect(ReaderSettings.pinched(20, 1.12), 22.5);
    expect(ReaderSettings.pinched(20, 0.9), 18);
    expect(ReaderSettings.pinched(20, 3), ReaderSettings.maxFont);
    expect(ReaderSettings.pinched(20, 0.2), ReaderSettings.minFont);
  });
}
