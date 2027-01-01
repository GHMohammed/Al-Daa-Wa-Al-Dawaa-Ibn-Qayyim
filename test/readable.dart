import 'package:al_daa_wal_dawaa/ui/widgets/lesson_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// نسبة التباين كما تعرّفها WCAG: من 1 (لا فرق) إلى 21
double contrast(Color a, Color b) {
  final l = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (l[1] + 0.05) / (l[0] + 0.05);
}

/// ما خلف العنصر من الأسطح الملوّنة، مركّباً بعضه فوق بعض
Color surfaceBehind(Element element) {
  final layers = <Color>[];
  element.visitAncestorElements((e) {
    final color = switch (e.widget) {
      ColoredBox(:final color) => color,
      PhysicalModel(:final color) => color,
      PhysicalShape(:final color) => color,
      DecoratedBox(decoration: BoxDecoration(:final color?)) => color,
      DecoratedBox(decoration: ShapeDecoration(:final color?)) => color,
      Ink(decoration: ShapeDecoration(:final color?)) => color,
      _ => null,
    };
    if (color != null && color.a > 0) layers.add(color);
    return color == null || color.a < 1;
  });
  return layers.reversed
      .reduce((below, above) => Color.alphaBlend(above, below));
}

/// النصوص الظاهرة التي يقل تباينها عن 4.5، والرموز التي يقل تباينها عن 3.
/// ما كان معطّلاً مستثنى (لا يُقرأ ليُضغط)، وكذلك رقم الدرس لأن دائرته مرسومة
List<String> unreadable(WidgetTester tester) {
  final faults = <String>[];
  for (final element in find.byType(RichText).evaluate()) {
    final root = (element.widget as RichText).text;
    var skip = false;
    element.visitAncestorElements((e) {
      final w = e.widget;
      skip = w is LessonNumberRing || w is ButtonStyleButton && !w.enabled;
      return !skip;
    });
    if (skip) continue;
    final behind = surfaceBehind(element);
    root.visitChildren((span) {
      if (span is! TextSpan || (span.text ?? '').trim().isEmpty) return true;
      final style = (root.style ?? const TextStyle()).merge(span.style);
      final color = style.color;
      if (color == null) return true;
      final icon = style.fontFamily == 'MaterialIcons';
      final on = style.backgroundColor == null
          ? behind
          : Color.alphaBlend(style.backgroundColor!, behind);
      final ratio = contrast(Color.alphaBlend(color, on), on);
      if (ratio < (icon ? 3 : 4.5)) {
        final what = icon
            ? 'رمز ${span.text!.runes.first.toRadixString(16)}'
            : '«${span.text!.trim().split('\n').first}»';
        faults.add('$what ${ratio.toStringAsFixed(2)}');
      }
      return true;
    });
  }
  return faults.toSet().toList();
}
