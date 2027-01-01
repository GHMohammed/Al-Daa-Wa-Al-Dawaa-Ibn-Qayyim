/// ما يُعدّ في التطبيق: المفرد وجمعه. والمثنى والمنصوب يُشتقان منه
enum Noun {
  lesson('درس', 'دروس'),
  item('عنصر', 'عناصر'),
  result('نتيجة', 'نتائج'),
  bookmark('علامة', 'علامات'),
  note('ملاحظة', 'ملاحظات'),
  minute('دقيقة', 'دقائق'),
  hour('ساعة', 'ساعات'),
  day('يوم', 'أيام'),
  week('أسبوع', 'أسابيع'),
  month('شهر', 'أشهر'),
  year('سنة', 'سنوات');

  const Noun(this.singular, this.plural);

  final String singular;
  final String plural;

  bool get _feminine => singular.endsWith('ة');
}

/// العدد ومعدوده: «درس واحد»، «درسان»، «3 دروس»، «11 درساً»، «100 درس».
/// [oblique] بعد حرف جر أو مضاف: «قبل يومين» لا «قبل يومان»
String counted(int n, Noun noun, {bool oblique = false}) {
  final Noun(:singular, :plural, :_feminine) = noun;
  return switch (n) {
    1 => '$singular ${_feminine ? 'واحدة' : 'واحد'}',
    2 => '${_feminine ? singular.replaceFirst('ة', 'ت') : singular}'
        '${oblique ? 'ين' : 'ان'}',
    // ما بعد المئات يتبع آخر خانتين: «103 دروس»، «111 درساً»
    _ => switch (n % 100) {
        >= 3 && <= 10 => '$n $plural',
        >= 11 => '$n $singular${_feminine ? '' : 'اً'}',
        _ => '$n $singular',
      },
  };
}
