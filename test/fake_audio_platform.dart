import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// المكالمات ونزع السماعة كما يبلّغ بها النظام
class FakeAudioSession implements AudioSession {
  final _interruptions = StreamController<AudioInterruptionEvent>.broadcast();
  final _noisy = StreamController<void>.broadcast();

  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream =>
      _interruptions.stream;

  @override
  Stream<void> get becomingNoisyEventStream => _noisy.stream;

  void callStarts() => _interruptions
      .add(AudioInterruptionEvent(true, AudioInterruptionType.pause));

  void callEnds() => _interruptions
      .add(AudioInterruptionEvent(false, AudioInterruptionType.pause));

  /// تطبيق آخر شغّل صوته: لا يعود الصوت إلينا وحده
  void soundTaken() => _interruptions
      .add(AudioInterruptionEvent(true, AudioInterruptionType.unknown));

  void unplugHeadphones() => _noisy.add(null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// أندرويد كما يراه just_audio: المشغّل والمكتبة حقيقيان، والوهمي ما وراء
/// القناة وحده. منقول من AudioPlayer.java في الإصدار 0.10.6: ترتيب الرسائل،
/// وما يجيب عنه وما لا يجيب
class FakeAudioPlatform {
  FakeAudioPlatform() {
    _messenger
      ..setMockMethodCallHandler(
        const MethodChannel('com.ryanheise.audio_session'),
        (_) async => null,
      )
      // قفل الواي فاي
      ..setMockMethodCallHandler(
        const MethodChannel('al_daa_wal_dawaa/device'),
        (_) async => null,
      )
      ..setMockMethodCallHandler(
        const MethodChannel('com.ryanheise.just_audio.methods'),
        (call) async {
          await _turn();
          switch (call.method) {
            case 'init':
              await Future<void>.delayed(opening);
              _open((call.arguments as Map)['id'] as String);
            case 'disposePlayer':
              _abortLoad();
          }
          return <dynamic, dynamic>{};
        },
      );
  }

  static final _messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  static const _idle = 0, _loading = 1, _buffering = 2;
  static const _ready = 3, _completed = 4;
  static const _length = Duration(seconds: 3259);

  /// لا اتصال: كل درس يُطلب تحميله أو إعادته من أوله يفشل
  bool offline = false;

  /// ما يأخذه فتح مشغّل جديد، وما يأخذه تحميل الدرس فيه
  Duration opening = Duration.zero;
  Duration loading = Duration.zero;

  /// ما تأخذه كل رسالة على هاتف مشغول. تُعالج واحدة بعد أخرى
  Duration latency = Duration.zero;
  Future<void> _last = Future.value();

  Future<void> _turn() => latency == Duration.zero
      ? Future.value()
      : _last = _last.then((_) => Future.delayed(latency));

  /// الموضع الذي طُلب البدء منه في كل مرة
  final starts = <Duration>[];

  /// رابط آخر ملف تسلّمه المشغّل
  String? uri;

  MockStreamHandlerEventSink? _events, _data;
  int _state = _idle;
  bool _hadSource = false;
  bool _playing = false;
  Duration _position = Duration.zero;
  DateTime _at = DateTime.now();
  Duration? _duration;
  Completer<Map<dynamic, dynamic>>? _loadResult;
  Completer<void>? _playResult;

  /// مشغّل جديد من أوله: تفتحه المكتبة في أول تشغيل وبعد كل خطأ
  void _open(String id) {
    _state = _idle;
    _hadSource = false;
    _position = Duration.zero;
    _duration = null;
    _messenger
      ..setMockMethodCallHandler(
        MethodChannel('com.ryanheise.just_audio.methods.$id'),
        (call) async {
          await _turn();
          return _onCall(call);
        },
      )
      ..setMockStreamHandler(
        EventChannel('com.ryanheise.just_audio.events.$id'),
        MockStreamHandler.inline(onListen: (_, events) => _events = events),
      )
      ..setMockStreamHandler(
        EventChannel('com.ryanheise.just_audio.data.$id'),
        MockStreamHandler.inline(onListen: (_, data) => _data = data),
      );
    // تُغلق القناة بانتهاء الاختبار، والمشغّل قد يرسل بعدها
    addTearDown(() => _events = _data = null);
  }

  /// رجع المشغّل عن التشغيل وحده، دون أي خبر آخر عن الدرس
  void refuseSound() => _data?.success(<dynamic, dynamic>{'playing': false});

  /// انقطاع الشبكة في أثناء الاستماع، بعد أن يفرغ المخزن. يصل الخطأ بموضع آخر
  /// تغيّر في المشغّل (بدء أو تقديم) لا بالموضع الذي بلغه الاستماع
  void loseConnection() {
    offline = true;
    _fail();
  }

  void _fail() {
    _state = _idle;
    _duration = null;
    _emit(error: 0);
  }

  /// فرغ المخزن وينتظر الشبكة
  void stall() {
    _moveTo(_now);
    _state = _buffering;
    _emit();
  }

  /// بلغ الدرس آخره
  void finish() {
    _moveTo(_duration!);
    _state = _completed;
    _emit();
    _playResult?.complete();
    _playResult = null;
  }

  Future<Map<dynamic, dynamic>> _onCall(MethodCall call) async {
    final args = call.arguments as Map;
    switch (call.method) {
      case 'load':
        _abortLoad();
        final start =
            Duration(microseconds: args['initialPosition'] as int? ?? 0);
        starts.add(start);
        final source = args['audioSource'] as Map;
        uri = ((source['children'] as List).first as Map)['uri'] as String;
        // قبل أن يتسلّم الملف الجديد: موضع ما قبله، وصفر إن لم يكن قبله شيء
        _moveTo(_now);
        _state = _loading;
        _duration = null;
        _emit();
        if (_hadSource) {
          _moveTo(start);
          _emit();
        }
        _hadSource = true;
        final result = _loadResult = Completer<Map<dynamic, dynamic>>();
        Timer(loading, () {
          if (identical(result, _loadResult)) _loaded(start);
        });
        return result.future;
      case 'play':
        _moveTo(_now);
        _playing = true;
        _emit();
        if (_state != _completed) {
          await (_playResult = Completer<void>()).future;
        }
      case 'pause':
        _moveTo(_now);
        _playing = false;
        _emit();
        _playResult?.complete();
        _playResult = null;
      case 'seek' when _state != _idle && _state != _loading:
        _moveTo(Duration(microseconds: args['position'] as int));
        if (offline) {
          // ليس في المخزن، فيُطلب ويفشل. ولا يجيب أندرويد عن التقديم حينها
          _fail();
          return Completer<Map<dynamic, dynamic>>().future;
        }
        _settle();
    }
    return <dynamic, dynamic>{};
  }

  void _loaded(Duration start) {
    final result = _loadResult!;
    _loadResult = null;
    if (offline) {
      _fail();
      result.completeError(
        PlatformException(code: '0', message: 'Source error'),
      );
      return;
    }
    _moveTo(start);
    _duration = _length;
    _settle();
    result.complete(
      <dynamic, dynamic>{'duration': _length.inMicroseconds},
    );
  }

  /// عند آخر الدرس ينتهي فوراً، ولو بدأ منه: ينتهي حينها قبل أن يُجيب
  void _settle() {
    _state = _position < _length ? _ready : _completed;
    _emit();
  }

  /// يُلغى التحميل الجاري بطلب ملف بعده، وبإغلاق المشغّل
  void _abortLoad() {
    final result = _loadResult;
    if (result == null) return;
    _loadResult = null;
    _emit(error: 10000000);
    result.completeError(
      PlatformException(code: '10000000', message: 'Connection aborted'),
    );
  }

  Duration get _now => _playing && _state == _ready
      ? _position + DateTime.now().difference(_at)
      : _position;

  void _moveTo(Duration position) {
    _position = position;
    _at = DateTime.now();
  }

  void _emit({int? error}) => _events?.success(<dynamic, dynamic>{
        'processingState': _state,
        'updatePosition': _position.inMicroseconds,
        'updateTime': _at.millisecondsSinceEpoch,
        'bufferedPosition': _position.inMicroseconds,
        'duration': _duration?.inMicroseconds,
        'currentIndex': 0,
        'errorCode': error,
        'errorMessage': error == null ? null : 'Source error',
      });
}
