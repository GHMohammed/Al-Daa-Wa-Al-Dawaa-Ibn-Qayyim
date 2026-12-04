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
    expect(defaults.font, ReaderFont.thmanyah);
    expect(defaults.tashkeel, isTrue);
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

  test('an unknown saved font falls back to the default', () async {
    SharedPreferences.setMockInitialValues({'reader_font': 'removed_font'});
    final c = ProviderContainer();
    expect((await loaded(c)).font, ReaderFont.thmanyah);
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
}
