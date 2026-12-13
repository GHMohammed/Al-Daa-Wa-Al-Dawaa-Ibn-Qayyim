/// أسماء الأيام والأشهر الميلادية بالعربية، بأرقام 0–9 كبقية التطبيق
library;

const _weekdays = {
  DateTime.monday: 'الاثنين',
  DateTime.tuesday: 'الثلاثاء',
  DateTime.wednesday: 'الأربعاء',
  DateTime.thursday: 'الخميس',
  DateTime.friday: 'الجمعة',
  DateTime.saturday: 'السبت',
  DateTime.sunday: 'الأحد',
};

const _months = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

String weekdayName(DateTime d) => _weekdays[d.weekday]!;

String monthName(DateTime d) => _months[d.month - 1];

/// «الأحد 14 ديسمبر 2026»
String fullArabicDate(DateTime d) =>
    '${weekdayName(d)} ${d.day} ${monthName(d)} ${d.year}';

/// عنوان يوم في الخط الزمني: «اليوم»، «أمس»، ثم «السبت 13 ديسمبر»،
/// ومع السنة إن لم تكن سنة [now]
String dayHeading(DateTime day, DateTime now) {
  final d = DateTime(day.year, day.month, day.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(d).inDays;
  final date = '${weekdayName(d)} ${d.day} ${monthName(d)}'
      '${d.year == now.year ? '' : ' ${d.year}'}';
  return switch (diff) {
    0 => 'اليوم · $date',
    1 => 'أمس · $date',
    _ => date,
  };
}
