import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:flutter/material.dart';

/// رسالة في وسط العرض مكان المحتوى: تلميح البحث، أو «لا نتائج»، أو خطأ
/// ومعه زر إعادة المحاولة
class PageMessage extends StatelessWidget {
  const PageMessage(this.message, {super.key, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      // بعرض الصفحة: النص القصير وحده يلتصق بطرفها
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: context.colors.textMuted),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('أعد المحاولة')),
        ],
      ),
    );
  }
}
