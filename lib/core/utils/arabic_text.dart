/// الحركات والتنوين والشدة والسكون والمدة والهمزة الصغيرة، والألف الخنجرية والتطويل
final _diacritics = RegExp(r'[ً-ٰٟـ]');

/// توحيد النص العربي للبحث: حذف التشكيل والتطويل وتوحيد الهمزات والتاء المربوطة
String normalizeArabic(String text) {
  return text
      .replaceAll(_diacritics, '')
      .replaceAll(RegExp('[إأآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll(RegExp(r'\s+'), ' ');
}
