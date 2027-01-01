class LessonModel {
  final int id;
  final String title;

  /// المدة بالثواني، مقروءة من الملف الصوتي نفسه
  final int duration;

  /// حجم الملف بالميغابايت
  final double sizeMB;
  final String fileUrl;

  const LessonModel({
    required this.id,
    required this.title,
    required this.duration,
    required this.sizeMB,
    required this.fileUrl,
  });

  int get sizeBytes => (sizeMB * 1024 * 1024).round();

  factory LessonModel.fromJson(Map<String, dynamic> json) => LessonModel(
        id: json['id'] as int,
        title: json['title'] as String,
        duration: json['duration'] as int,
        sizeMB: (json['sizeMB'] as num).toDouble(),
        fileUrl: json['fileUrl'] as String,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'duration': duration,
        'sizeMB': sizeMB,
        'fileUrl': fileUrl,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LessonModel &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}
