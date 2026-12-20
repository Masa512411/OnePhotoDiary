import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:table_calendar/table_calendar.dart';

/// 週の始まりの曜日（TableCalendar の表示と「今日を表示中か」の判定で共通に使う）
const calendarStartingDayOfWeek = StartingDayOfWeek.sunday;

const _calendarFormatKey = 'calendar_format';

const _defaultCalendarStorage = FlutterSecureStorage(
  aOptions: AndroidOptions(encryptedSharedPreferences: true),
);

/// 表示形式の保存に使うストレージ（テストで差し替えられるようProviderにしている）
final calendarStorageProvider = Provider<FlutterSecureStorage>(
  (ref) => _defaultCalendarStorage,
);

/// 現在時刻（テストで日付を固定できるようProviderにしている）
final calendarClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// 起動時の表示形式
/// 初回フレームから保存済みの形式で表示するため、main で [loadSavedCalendarFormat] の結果で上書きする
final initialCalendarFormatProvider = Provider<CalendarFormat>(
  (ref) => CalendarFormat.month,
);

/// 前回選んだ表示形式を読み込む（読み込み失敗や月・週以外の値は月表示として扱う）
Future<CalendarFormat> loadSavedCalendarFormat([
  FlutterSecureStorage storage = _defaultCalendarStorage,
]) async {
  try {
    final value = await storage.read(key: _calendarFormatKey);
    return value == CalendarFormat.week.name
        ? CalendarFormat.week
        : CalendarFormat.month;
  } catch (e) {
    debugPrint('カレンダー表示形式の読み込みに失敗しました: $e');
    return CalendarFormat.month;
  }
}

/// カレンダーの状態を保持するクラス
class CalendarState {
  final CalendarFormat calendarFormat;
  final DateTime focusedDay;
  final DateTime? selectedDay;

  const CalendarState({
    this.calendarFormat = CalendarFormat.month,
    required this.focusedDay,
    this.selectedDay,
  });

  CalendarState copyWith({
    CalendarFormat? calendarFormat,
    DateTime? focusedDay,
    DateTime? selectedDay,
  }) {
    return CalendarState(
      calendarFormat: calendarFormat ?? this.calendarFormat,
      focusedDay: focusedDay ?? this.focusedDay,
      selectedDay: selectedDay ?? this.selectedDay,
    );
  }

  /// 今日を選択していて、表示中のページ（月 or 週）に今日が含まれているか
  bool isShowingToday(DateTime today) {
    if (!isSameDay(selectedDay, today)) return false;
    if (calendarFormat == CalendarFormat.week) {
      // ページ送り後の focusedDay は週の先頭とは限らないため、週の始まりの日で比べる
      return isSameDay(_startOfWeek(focusedDay), _startOfWeek(today));
    }
    return focusedDay.year == today.year && focusedDay.month == today.month;
  }

  static DateTime _startOfWeek(DateTime day) {
    final offset =
        (day.weekday - getWeekdayNumber(calendarStartingDayOfWeek)) % 7;
    return DateTime.utc(day.year, day.month, day.day - offset);
  }
}

/// カレンダー状態を管理するNotifier
class CalendarNotifier extends Notifier<CalendarState> {
  FlutterSecureStorage get _storage => ref.read(calendarStorageProvider);

  /// 表示形式の保存を直列に実行するためのキュー（素早く切り替えても最後の値が残る）
  Future<void> _saveQueue = Future.value();

  @override
  CalendarState build() {
    final today = _today();
    return CalendarState(
      calendarFormat: ref.read(initialCalendarFormatProvider),
      focusedDay: today,
      selectedDay: today,
    );
  }

  /// カレンダーで選ぶ日と同じく、今日をUTCの0時で表す
  DateTime _today() => normalizeDate(ref.read(calendarClockProvider)());

  /// 日付を選択する
  void selectDay(DateTime selectedDay, DateTime focusedDay) {
    state = state.copyWith(
      selectedDay: selectedDay,
      focusedDay: focusedDay,
    );
  }

  /// 今月（今週）を表示して今日を選択する
  void goToToday() {
    final today = _today();
    state = state.copyWith(selectedDay: today, focusedDay: today);
  }

  /// カレンダーフォーマットを変更し、次回起動時のために保存する
  Future<void> changeFormat(CalendarFormat format) {
    state = state.copyWith(calendarFormat: format);
    return _saveQueue = _saveQueue.then((_) => _saveFormat(format));
  }

  Future<void> _saveFormat(CalendarFormat format) async {
    try {
      await _storage.write(key: _calendarFormatKey, value: format.name);
    } catch (e) {
      debugPrint('カレンダー表示形式の保存に失敗しました: $e');
    }
  }

  /// ページ変更時にfocusedDayを更新する
  void changePage(DateTime focusedDay) {
    state = state.copyWith(focusedDay: focusedDay);
  }
}

/// カレンダー状態のProvider
final calendarProvider = NotifierProvider<CalendarNotifier, CalendarState>(
  () => CalendarNotifier(),
);
