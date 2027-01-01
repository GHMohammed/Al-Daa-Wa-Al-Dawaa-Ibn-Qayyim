import 'package:flutter/material.dart';

/// ما يخص الصوت يسير من اليسار إلى اليمين ولو كانت الصفحة من اليمين، لأن
/// رموزه (التالي، تقديم 30، التشغيل) تشير إلى اليمين في كل اللغات
class PlaybackDirection extends StatelessWidget {
  const PlaybackDirection({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Directionality(textDirection: TextDirection.ltr, child: child);
}
