import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:table_calendar/table_calendar.dart';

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
      // ページ送り後の focusedDay は週の先頭とは限らないため、日曜始まりの週で比べる
      return isSameDay(_startOfWeek(focusedDay), _startOfWeek(today));
    }
    return focusedDay.year == today.year && focusedDay.month == today.month;
  }

  static DateTime _startOfWeek(DateTime day) =>
      DateTime.utc(day.year, day.month, day.day - day.weekday % 7);
}

/// カレンダー状態を管理するNotifier
class CalendarNotifier extends Notifier<CalendarState> {
  static const _formatKey = 'calendar_format';

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  /// 読み込み完了前にユーザーが表示形式を変えた場合は、読み込んだ値で上書きしない
  bool _formatChanged = false;

  @override
  CalendarState build() {
    _load();
    final now = DateTime.now();
    return CalendarState(
      focusedDay: now,
      selectedDay: now,
    );
  }

  /// 前回選んだ表示形式を復元する（月・週以外の値は月表示として扱う）
  Future<void> _load() async {
    try {
      final value = await _storage.read(key: _formatKey);
      if (_formatChanged) return;
      final format = value == CalendarFormat.week.name
          ? CalendarFormat.week
          : CalendarFormat.month;
      // 選択日などは読み込み中に変わっている可能性があるため、表示形式だけ差し替える
      state = state.copyWith(calendarFormat: format);
    } catch (e) {
      debugPrint('カレンダー表示形式の読み込みに失敗しました: $e');
    }
  }

  /// 日付を選択する
  void selectDay(DateTime selectedDay, DateTime focusedDay) {
    state = state.copyWith(
      selectedDay: selectedDay,
      focusedDay: focusedDay,
    );
  }

  /// 今月（今週）を表示して今日を選択する
  void goToToday() {
    final now = DateTime.now();
    state = state.copyWith(selectedDay: now, focusedDay: now);
  }

  /// カレンダーフォーマットを変更し、次回起動時のために保存する
  Future<void> changeFormat(CalendarFormat format) async {
    _formatChanged = true;
    state = state.copyWith(calendarFormat: format);
    try {
      await _storage.write(key: _formatKey, value: format.name);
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
