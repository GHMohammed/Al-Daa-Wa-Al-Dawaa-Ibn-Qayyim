import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// حفظ ملف النسخة في الهاتف واختياره منه، يبدأ كلاهما في مجلد التنزيلات
abstract final class BackupFiles {
  static const _channel = MethodChannel('al_daa_wal_dawaa/backup_files');

  /// مجلد التنزيلات كما يفهمه منتقي ملفات أندرويد
  static const _downloads =
      'content://com.android.externalstorage.documents/document/primary%3ADownload';

  static bool get _android => !kIsWeb && Platform.isAndroid;

  /// يفتح نافذة الحفظ في التنزيلات باسم الملف. true إن حُفظ، false إن ألغى
  static Future<bool> save(File file) async {
    final uri = await FilePicker.saveFile(
      fileName: p.basename(file.path),
      bytes: await file.readAsBytes(),
      mimeType: 'application/zip',
      dialogTitle: 'حفظ النسخة الاحتياطية',
      initialDirectory: _android ? _downloads : null,
    );
    return uri != null;
  }

  /// يفتح نافذة اختيار ملف على التنزيلات ويُعيد محتواه، أو null إن ألغى
  static Future<Uint8List?> pick() async {
    if (_android) {
      try {
        return await _channel.invokeMethod<Uint8List>('pickFromDownloads');
      } on MissingPluginException {
        // نشاط قديم بلا القناة: المنتقي العام
      }
    }
    final picked = await FilePicker.pickFile(type: FileType.any);
    return picked?.readAsBytes();
  }
}
