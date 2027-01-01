/// الحركات والتنوين والشدة والسكون والمدة والهمزة الصغيرة، والألف الخنجرية والتطويل
final _diacritics = RegExp(r'[ً-ٰٟـ]');

/// النص بلا تشكيل ولا تطويل، وحروفه كما كُتبت
String plainArabic(String text) =>
    text.replaceAll(_diacritics, '').replaceAll(RegExp(r'\s+'), ' ');

/// توحيد النص العربي للبحث: حذف التشكيل والتطويل وتوحيد الهمزات والتاء المربوطة.
/// يبدّل حرفاً بحرف من [plainArabic]، فمواضع الحروف فيهما واحدة
String normalizeArabic(String text) {
  return plainArabic(text)
      .replaceAll(RegExp('[إأآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه');
}
