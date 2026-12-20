import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:one_photo_diary/providers/calendar_provider.dart';
import 'package:one_photo_diary/screens/home_screen.dart';

import 'helpers/fake_documents.dart';
import 'helpers/fake_secure_storage.dart';

void main() {
  late ProviderContainer container;

  /// テストの「今」（2026-12-17 木曜日）。日付をまたいでも結果が変わらないよう固定する
  late DateTime now;

  Future<void> pumpHome(
    WidgetTester tester,
    DateTime selectedDay, {
    double textScale = 1.0,
    CalendarFormat initialFormat = CalendarFormat.month,
    bool settle = true,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    container = ProviderContainer(
      overrides: [
        calendarClockProvider.overrideWithValue(() => now),
        initialCalendarFormatProvider.overrideWithValue(initialFormat),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(calendarProvider.notifier)
        .selectDay(selectedDay, selectedDay);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const HomeScreen(),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  /// カレンダーと同じく、日付をUTCの0時で表す
  DateTime dayOffset(int days) =>
      DateTime.utc(now.year, now.month, now.day + days);

  setUp(() {
    now = DateTime(2026, 12, 17, 9);
    setUpFakeDocumentsDirectory();
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('AppBarにアプリ名を表示する', (tester) async {
    await pumpHome(tester, dayOffset(0));

    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('しおり日記')),
      findsOneWidget,
    );
  });

  testWidgets('記録の無い過去の日は「この日を記録する」を表示する', (tester) async {
    await pumpHome(tester, dayOffset(-1));

    expect(find.text('この日の記録はありません'), findsOneWidget);
    expect(find.text('この日を記録する'), findsOneWidget);
    expect(find.text('写真を撮る'), findsNothing);
  });

  testWidgets('今日は従来どおり撮影ボタンを表示する', (tester) async {
    await pumpHome(tester, dayOffset(0));

    expect(find.text('写真を撮る'), findsOneWidget);
    expect(find.text('この日を記録する'), findsNothing);
  });

  testWidgets('未来の日は記録できない', (tester) async {
    await pumpHome(tester, dayOffset(1));

    expect(find.text('この日の記録はありません'), findsOneWidget);
    expect(find.text('写真を撮る'), findsNothing);
    expect(find.text('この日を記録する'), findsNothing);
  });

  testWidgets('記録のある日は編集・削除のメニューから削除できる', (tester) async {
    final day = dayOffset(-1);
    final dateKey = day.toIso8601String().substring(0, 10);
    FlutterSecureStorage.setMockInitialValues({
      'diary_dates': jsonEncode([dateKey]),
      'diary_$dateKey': jsonEncode({
        'photo': 'a.jpg',
        'caption': '昨日の一言',
        'date': dateKey,
      }),
    });
    await pumpHome(tester, day);
    expect(find.text('昨日の一言'), findsOneWidget);

    await tester.tap(find.byTooltip('メニュー'));
    await tester.pumpAndSettle();
    expect(find.text('編集'), findsOneWidget);
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    expect(find.text('この日の日記を削除しますか？'), findsOneWidget);
    await tester.tap(find.text('削除する'));
    // 写真ファイルの確認・削除は実際のファイルI/Oのため、実時間で完了を待つ
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();

    expect(find.text('日記を削除しました'), findsOneWidget);
    expect(find.text('昨日の一言'), findsNothing);
    expect(find.text('この日を記録する'), findsOneWidget);
  });

  /// 記録済みの日をストレージに入れておく（写真ファイルは無くてもよい）
  Map<String, String> entryValues(DateTime day) {
    final dateKey = day.toIso8601String().substring(0, 10);
    return {
      'diary_dates': jsonEncode([dateKey]),
      'diary_$dateKey': jsonEncode({
        'photo': 'a.jpg',
        'caption': '記録',
        'date': dateKey,
      }),
    };
  }

  /// eventLoader の型推論に左右されないよう、型引数を問わず探す
  final calendarFinder = find.byWidgetPredicate((w) => w is TableCalendar);

  IconButton todayButton(WidgetTester tester) => tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.today),
      );

  void simulateResume() {
    final binding = TestWidgetsFlutterBinding.instance;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
  }

  group('今日へ戻る', () {
    testWidgets('今日を表示中は無効', (tester) async {
      await pumpHome(tester, dayOffset(0));

      expect(find.byTooltip('今日へ戻る'), findsOneWidget);
      expect(todayButton(tester).onPressed, isNull);
    });

    testWidgets('別の月を表示中は今月を表示して今日を選択する', (tester) async {
      // 40日前（11/7）は別の月
      await pumpHome(tester, dayOffset(-40));
      expect(todayButton(tester).onPressed, isNotNull);
      expect(find.text('この日を記録する'), findsOneWidget);

      await tester.tap(find.byTooltip('今日へ戻る'));
      await tester.pumpAndSettle();

      // カレンダーで選ぶ日と同じく、UTCの0時で保持する
      final state = container.read(calendarProvider);
      expect(state.selectedDay, DateTime.utc(2026, 12, 17));
      expect(state.focusedDay, DateTime.utc(2026, 12, 17));
      expect(find.text('写真を撮る'), findsOneWidget);
      expect(todayButton(tester).onPressed, isNull);
    });

    testWidgets('同じ月で別の日を選択中も今日へ戻れる', (tester) async {
      await pumpHome(tester, DateTime.utc(2026, 12, 1));
      expect(todayButton(tester).onPressed, isNotNull);

      await tester.tap(find.byTooltip('今日へ戻る'));
      await tester.pumpAndSettle();

      expect(
        container.read(calendarProvider).selectedDay,
        DateTime.utc(2026, 12, 17),
      );
      expect(todayButton(tester).onPressed, isNull);
    });

    testWidgets('週表示で別の週を表示中は今週に戻る', (tester) async {
      await pumpHome(
        tester,
        dayOffset(0),
        initialFormat: CalendarFormat.week,
      );
      expect(todayButton(tester).onPressed, isNull);

      // 前の週へ送ると、今日は選択中のままでも表示中のページに無い
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();
      expect(todayButton(tester).onPressed, isNotNull);

      await tester.tap(find.byTooltip('今日へ戻る'));
      await tester.pumpAndSettle();

      final state = container.read(calendarProvider);
      expect(state.calendarFormat, CalendarFormat.week);
      expect(state.focusedDay, DateTime.utc(2026, 12, 17));
      expect(todayButton(tester).onPressed, isNull);
    });

    testWidgets('復帰時に日付が変わっていれば今日へ戻れるようになる', (tester) async {
      await pumpHome(tester, dayOffset(0));
      expect(todayButton(tester).onPressed, isNull);

      // バックグラウンド中に日付が変わり、昨日を選んだまま復帰した
      now = DateTime(2026, 12, 18, 0, 5);
      simulateResume();
      await tester.pumpAndSettle();
      expect(todayButton(tester).onPressed, isNotNull);

      await tester.tap(find.byTooltip('今日へ戻る'));
      await tester.pumpAndSettle();
      expect(
        container.read(calendarProvider).selectedDay,
        DateTime.utc(2026, 12, 18),
      );
      expect(find.text('写真を撮る'), findsOneWidget);
    });
  });

  group('CalendarState.isShowingToday', () {
    // 2026-12-17 は木曜日。日曜始まりの週は 12/13〜12/19
    final today = DateTime(2026, 12, 17, 9);

    test('週の始まりはTableCalendarと共通の日曜日', () {
      expect(calendarStartingDayOfWeek, StartingDayOfWeek.sunday);
    });

    test('月表示は同じ年月のページなら今日を表示中', () {
      final state = CalendarState(
        focusedDay: DateTime.utc(2026, 12, 1),
        selectedDay: DateTime.utc(2026, 12, 17),
      );
      expect(state.isShowingToday(today), isTrue);
      expect(
        state.copyWith(focusedDay: DateTime.utc(2026, 11, 1))
            .isShowingToday(today),
        isFalse,
      );
      expect(
        state.copyWith(selectedDay: DateTime.utc(2026, 12, 16))
            .isShowingToday(today),
        isFalse,
      );
    });

    test('週表示は同じ週なら今日を表示中', () {
      final state = CalendarState(
        calendarFormat: CalendarFormat.week,
        focusedDay: DateTime.utc(2026, 12, 13),
        selectedDay: DateTime.utc(2026, 12, 17),
      );
      expect(state.isShowingToday(today), isTrue);
      expect(
        state.copyWith(focusedDay: DateTime.utc(2026, 12, 19))
            .isShowingToday(today),
        isTrue,
      );
      expect(
        state.copyWith(focusedDay: DateTime.utc(2026, 12, 12))
            .isShowingToday(today),
        isFalse,
      );
      expect(
        state.copyWith(focusedDay: DateTime.utc(2026, 12, 20))
            .isShowingToday(today),
        isFalse,
      );
    });
  });

  group('月/週表示の切り替え', () {
    testWidgets('フォーマットボタンで週表示に切り替えて保存し、月表示に戻せる', (tester) async {
      await pumpHome(tester, dayOffset(0));
      expect(
        container.read(calendarProvider).calendarFormat,
        CalendarFormat.month,
      );
      final monthHeight = tester.getSize(calendarFinder).height;

      // ボタンには切り替え先の形式が表示される
      await tester.tap(find.text('週表示'));
      await tester.pumpAndSettle();

      expect(
        container.read(calendarProvider).calendarFormat,
        CalendarFormat.week,
      );
      expect(await loadSavedCalendarFormat(), CalendarFormat.week);
      // 週表示ではカレンダーが縮み、下の記録表示エリアが広がる
      expect(tester.getSize(calendarFinder).height, lessThan(monthHeight));
      expect(find.text('写真を撮る'), findsOneWidget);

      await tester.tap(find.text('月表示'));
      await tester.pumpAndSettle();

      expect(
        container.read(calendarProvider).calendarFormat,
        CalendarFormat.month,
      );
      expect(await loadSavedCalendarFormat(), CalendarFormat.month);
    });

    testWidgets('上スワイプで週表示、下スワイプで月表示に切り替わる', (tester) async {
      await pumpHome(tester, dayOffset(0));

      await tester.fling(calendarFinder, const Offset(0, -300), 1000);
      await tester.pumpAndSettle();
      expect(
        container.read(calendarProvider).calendarFormat,
        CalendarFormat.week,
      );

      await tester.fling(calendarFinder, const Offset(0, 300), 1000);
      await tester.pumpAndSettle();
      expect(
        container.read(calendarProvider).calendarFormat,
        CalendarFormat.month,
      );
    });

    testWidgets('起動時の表示形式で初回フレームから表示する', (tester) async {
      await pumpHome(
        tester,
        dayOffset(-1),
        initialFormat: CalendarFormat.week,
        settle: false,
      );

      final state = container.read(calendarProvider);
      expect(state.calendarFormat, CalendarFormat.week);
      expect(state.selectedDay, dayOffset(-1));
      expect(find.text('週表示'), findsNothing);
      expect(find.text('月表示'), findsOneWidget);
    });
  });

  group('表示形式の保存と読み込み', () {
    test('保存した値を読み込み、不明な値や読み込み失敗は月表示にする', () async {
      FlutterSecureStorage.setMockInitialValues({'calendar_format': 'week'});
      expect(await loadSavedCalendarFormat(), CalendarFormat.week);

      FlutterSecureStorage.setMockInitialValues({'calendar_format': 'month'});
      expect(await loadSavedCalendarFormat(), CalendarFormat.month);

      FlutterSecureStorage.setMockInitialValues({
        'calendar_format': 'twoWeeks',
      });
      expect(await loadSavedCalendarFormat(), CalendarFormat.month);

      FlutterSecureStorage.setMockInitialValues({});
      expect(await loadSavedCalendarFormat(), CalendarFormat.month);

      FlutterSecureStorage.setMockInitialValues({'calendar_format': 'week'});
      final failing = FakeSecureStorage()..failRead('calendar_format');
      expect(await loadSavedCalendarFormat(failing), CalendarFormat.month);
    });

    test('素早く切り替えても最後に選んだ形式が保存される', () async {
      final storage = _SlowWeekStorage();
      final c = ProviderContainer(
        overrides: [calendarStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(c.dispose);
      final notifier = c.read(calendarProvider.notifier);

      // 週表示の書き込みが遅れても、後から選んだ月表示で上書きされる
      final first = notifier.changeFormat(CalendarFormat.week);
      final last = notifier.changeFormat(CalendarFormat.month);
      await Future.wait([first, last]);

      expect(c.read(calendarProvider).calendarFormat, CalendarFormat.month);
      expect(await loadSavedCalendarFormat(), CalendarFormat.month);
    });

    test('保存に失敗しても表示形式は切り替わり、後続の保存は続く', () async {
      final storage = FakeSecureStorage()..writeFailures.add('calendar_format');
      final c = ProviderContainer(
        overrides: [calendarStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(c.dispose);
      final notifier = c.read(calendarProvider.notifier);

      await notifier.changeFormat(CalendarFormat.week);
      expect(c.read(calendarProvider).calendarFormat, CalendarFormat.week);

      storage.writeFailures.clear();
      await notifier.changeFormat(CalendarFormat.month);
      expect(storage.writtenKeys, ['calendar_format']);
    });
  });

  group('文字サイズを大きくしても崩れない', () {
    for (final format in [CalendarFormat.month, CalendarFormat.week]) {
      testWidgets('${format.name} 表示で記録済みマークと曜日行が収まる', (tester) async {
        final today = dayOffset(0);
        FlutterSecureStorage.setMockInitialValues(entryValues(today));
        await pumpHome(tester, today, textScale: 2.0, initialFormat: format);

        // ヘッダーや日付行がはみ出すと RenderFlex のオーバーフローで例外になる
        expect(tester.takeException(), isNull);
        expect(find.byTooltip('今日へ戻る'), findsOneWidget);

        final marker = find.descendant(
          of: calendarFinder,
          matching: find.byIcon(Icons.check_circle),
        );
        expect(marker, findsOneWidget);
        expect(
          tester.getRect(marker).bottom,
          lessThanOrEqualTo(tester.getRect(calendarFinder).bottom),
        );

        // 曜日行の文字が行の高さに収まっている
        final dow =
            find.descendant(of: calendarFinder, matching: find.text('日'));
        final dowRow = find.ancestor(of: dow, matching: find.byType(SizedBox));
        expect(
          tester.getRect(dow).bottom,
          lessThanOrEqualTo(tester.getRect(dowRow.first).bottom),
        );
      });
    }
  });
}

/// 週表示の書き込みだけ遅れて完了するストレージ（直列化されていないと後勝ちにならない）
class _SlowWeekStorage extends FakeSecureStorage {
  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == CalendarFormat.week.name) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return super.write(key: key, value: value);
  }
}
