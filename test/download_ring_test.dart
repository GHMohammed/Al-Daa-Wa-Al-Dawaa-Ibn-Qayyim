import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/download_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(
      theme: AppTheme.darkTheme,
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  testWidgets('shows the percentage and stops on tap', (tester) async {
    var cancelled = 0;
    await tester.pumpWidget(
      _app(DownloadProgressRing(progress: 0.456, onCancel: () => cancelled++)),
    );
    expect(find.text('45%'), findsOneWidget);
    final ring = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(ring.value, closeTo(0.456, 0.001));

    await tester.tap(find.byType(DownloadProgressRing));
    expect(cancelled, 1);
  });

  testWidgets('spins without a number until the size is known',
      (tester) async {
    await tester.pumpWidget(
      _app(DownloadProgressRing(progress: 0, onCancel: () {})),
    );
    expect(find.textContaining('%'), findsNothing);
    final ring = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(ring.value, isNull);
  });

  testWidgets('never shows more than 100%', (tester) async {
    await tester.pumpWidget(
      _app(DownloadProgressRing(progress: 1.2, onCancel: () {})),
    );
    expect(find.text('100%'), findsOneWidget);
  });
}
