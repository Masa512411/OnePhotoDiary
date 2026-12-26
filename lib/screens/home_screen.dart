import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import '../app_info.dart';
import '../providers/diary_provider.dart';
import '../providers/photo_provider.dart';
import '../providers/calendar_provider.dart';
import '../theme.dart';
import 'camera_screen.dart';
import 'editor_screen.dart';
import 'entry_actions.dart';
import 'gallery_screen.dart';
import 'selection_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  static const double _daysOfWeekFontSize = 14.0;
  static const double _dayFontSize = 16.0;

  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    initializeDateFormatting('ja_JP');
    // バックグラウンド中に日付が変わった場合に、今日の表示と「今日へ戻る」を更新する
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  List<String> _getEventsForDay(DateTime day, DiaryState diaryState) {
    return diaryState.hasEntry(day) ? ['photo'] : [];
  }

  void _openCamera() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const CameraScreen(),
      ),
    );
    ref.read(pendingPhotosProvider.notifier).reload();
  }

  /// 記録の無い過去の日を、取り込んだ写真で記録する
  void _recordPastDay(String dateKey) async {
    final photo = await pickEntryPhoto(context, ref);
    if (photo == null || !mounted) return;
    // 保存されなかった場合、取り込んだ写真は編集画面を閉じるときに削除される
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => EditorScreen(
          selectedPhoto: photo,
          date: dateKey,
          photoIsImported: true,
        ),
      ),
    );
  }

  void _openSelection(List<File> photos) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => SelectionScreen(photos: photos),
      ),
    );
    ref.read(pendingPhotosProvider.notifier).reload();
  }

  @override
  Widget build(BuildContext context) {
    final pendingPhotos = ref.watch(pendingPhotosProvider);
    final calendarState = ref.watch(calendarProvider);
    final diaryState = ref.watch(diaryProvider);
    // 日本語フォントは行の高さが大きく、端末の文字サイズ設定でも拡大されるため、
    // TableCalendar の固定値(曜日行 16 / 日付行 52)では文字の下側が見切れる。
    // 実際の文字サイズから高さを算出する。
    final textScaler = MediaQuery.textScalerOf(context);
    final daysOfWeekHeight = textScaler.scale(_daysOfWeekFontSize) * 1.6;
    final rowHeight = max(52.0, textScaler.scale(_dayFontSize) * 1.6 + 12.0);

    // 日付をまたいでも正しく判定できるよう、ビルドのたびに今日を取り直す
    final now = ref.read(calendarClockProvider)();
    final isShowingToday = calendarState.isShowingToday(now);

    final colors = Theme.of(context).colorScheme;

    final events = calendarState.selectedDay != null
        ? _getEventsForDay(calendarState.selectedDay!, diaryState)
        : [];

    return Scaffold(
      appBar: AppBar(
        title: const Text(appName),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.photo_library_outlined),
            tooltip: 'ギャラリー',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (context) => const GalleryScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: '設定',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (context) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildStreakBanner(diaryState),
          if (pendingPhotos.isNotEmpty)
            GestureDetector(
              onTap: () => _openSelection(pendingPhotos),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.accentContainer,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.accentBorder),
                ),
                child: Row(
                  children: [
                    Icon(Icons.photo_library, color: colors.onAccentContainer),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        '今日の写真が未選択です\nタップして「今日の一枚」を選びましょう',
                        style: TextStyle(color: colors.onAccentContainer),
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_ios,
                      size: 16,
                      color: colors.onAccentContainer,
                    ),
                  ],
                ),
              ),
            ),
          TableCalendar(
            locale: 'ja_JP',
            firstDay: DateTime.utc(2020, 1, 1),
            lastDay: DateTime.utc(2030, 12, 31),
            focusedDay: calendarState.focusedDay,
            currentDay: now,
            startingDayOfWeek: calendarStartingDayOfWeek,
            calendarFormat: calendarState.calendarFormat,
            // 上下スワイプでも切り替わるため、大きい形式から順に並べる。
            // フォーマットボタンには次の形式の名前が表示される
            availableCalendarFormats: const {
              CalendarFormat.month: '月表示',
              CalendarFormat.week: '週表示',
            },
            selectedDayPredicate: (day) =>
                isSameDay(calendarState.selectedDay, day),
            onDaySelected: (selectedDay, focusedDay) {
              if (!isSameDay(calendarState.selectedDay, selectedDay)) {
                ref
                    .read(calendarProvider.notifier)
                    .selectDay(selectedDay, focusedDay);
              }
            },
            eventLoader: (day) => _getEventsForDay(day, diaryState),
            onFormatChanged: (format) {
              if (calendarState.calendarFormat != format) {
                ref.read(calendarProvider.notifier).changeFormat(format);
              }
            },
            onPageChanged: (focusedDay) {
              ref.read(calendarProvider.notifier).changePage(focusedDay);
            },
            daysOfWeekHeight: daysOfWeekHeight,
            rowHeight: rowHeight,
            // TableCalendar の既定の色はライト背景向けに固定されているため、
            // ダークでも読めるようテーマの色で指定し直す
            daysOfWeekStyle: DaysOfWeekStyle(
              weekdayStyle: TextStyle(
                fontSize: _daysOfWeekFontSize,
                color: colors.onSurface.withValues(alpha: 0.72),
              ),
              weekendStyle: TextStyle(
                fontSize: _daysOfWeekFontSize,
                color: colors.onSurface.withValues(alpha: 0.62),
              ),
            ),
            headerStyle: HeaderStyle(
              titleCentered: true,
              formatButtonTextStyle: TextStyle(
                fontSize: 14.0,
                color: colors.onSurface,
              ),
              formatButtonDecoration: BoxDecoration(
                border: Border.fromBorderSide(
                  BorderSide(color: colors.outline),
                ),
                borderRadius: const BorderRadius.all(Radius.circular(12.0)),
              ),
            ),
            calendarStyle: CalendarStyle(
              defaultTextStyle: TextStyle(color: colors.onSurface),
              weekendTextStyle: TextStyle(
                color: colors.onSurface.withValues(alpha: 0.72),
              ),
              outsideTextStyle: TextStyle(
                color: colors.onSurface.withValues(alpha: 0.38),
              ),
              disabledTextStyle: TextStyle(
                color: colors.onSurface.withValues(alpha: 0.3),
              ),
              // 今日は薄い丸、選択中の日は強調色の丸で区別する
              todayTextStyle: TextStyle(
                color: colors.onSurface,
                fontSize: _dayFontSize,
              ),
              todayDecoration: BoxDecoration(
                color: colors.onSurface.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              selectedTextStyle: TextStyle(
                color: colors.onAccent,
                fontSize: _dayFontSize,
              ),
              selectedDecoration: BoxDecoration(
                color: colors.accent,
                shape: BoxShape.circle,
              ),
              markerDecoration: BoxDecoration(
                color: colors.accent,
                shape: BoxShape.circle,
              ),
            ),
            calendarBuilders: CalendarBuilders(
              headerTitleBuilder: (context, day) =>
                  _buildHeaderTitle(day, isShowingToday),
              markerBuilder: (context, date, events) {
                if (events.isNotEmpty) {
                  return Positioned(
                    right: 1,
                    bottom: 1,
                    child: Icon(
                      Icons.check_circle,
                      size: 12.0,
                      color: colors.accent,
                    ),
                  );
                }
                return null;
              },
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: calendarState.selectedDay != null && events.isNotEmpty
                ? _buildPhotoDetail(calendarState.selectedDay!)
                : _buildEmptyState(calendarState.selectedDay, now),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _openCamera,
        backgroundColor: colors.accent,
        foregroundColor: colors.onAccent,
        child: const Icon(Icons.camera_alt),
      ),
    );
  }

  /// カレンダーヘッダーの年月と「今日へ戻る」ボタン
  /// 文字サイズを大きくしても左右の矢印・フォーマットボタンと重ならないよう、年月は縮小して収める
  Widget _buildHeaderTitle(DateTime day, bool isShowingToday) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              DateFormat.yMMMM('ja_JP').format(day),
              style: const TextStyle(fontSize: 17.0),
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.today),
          tooltip: '今日へ戻る',
          color: Theme.of(context).colorScheme.accent,
          visualDensity: VisualDensity.compact,
          onPressed: isShowingToday
              ? null
              : () => ref.read(calendarProvider.notifier).goToToday(),
        ),
      ],
    );
  }

  Widget _buildPhotoDetail(DateTime selectedDay) {
    final dateKey = selectedDay.toIso8601String().substring(0, 10);
    final entryAsync = ref.watch(diaryEntryProvider(dateKey));
    final colors = Theme.of(context).colorScheme;
    return entryAsync.when(
      data: (entry) {
        if (entry == null) {
          return _buildEmptyState(selectedDay, ref.read(calendarClockProvider)());
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      DateFormat('yyyy年MM月dd日 (E)', 'ja_JP')
                          .format(selectedDay),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: colors.secondaryText,
                      ),
                    ),
                  ),
                  EntryActionsMenu(entry: entry, color: colors.secondaryText),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(
                  entry.photo,
                  width: double.infinity,
                  height: 250,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    width: double.infinity,
                    height: 250,
                    color: colors.photoPlaceholder,
                    alignment: Alignment.center,
                    child: Icon(Icons.broken_image_outlined,
                        color: colors.photoPlaceholderIcon, size: 48),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                entry.caption,
                style: TextStyle(
                  fontSize: 16,
                  height: 1.6,
                  color: colors.onSurface,
                ),
              ),
            ],
          ),
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, st) =>
          _buildEmptyState(selectedDay, ref.read(calendarClockProvider)()),
    );
  }

  Widget _buildStreakBanner(DiaryState diaryState) {
    final streak = diaryState.currentStreak;
    final hasToday = diaryState.hasEntryToday;

    if (streak == 0) return const SizedBox.shrink();

    // 色付きのグラデーションの上に白い文字を置くため、テーマによらず固定の色にする
    // （ダークでも背景が十分に濃く、白い文字が読める）
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: streak >= 7
              ? [Colors.orange.shade400, Colors.deepOrange.shade400]
              : [Colors.blueGrey.shade300, Colors.blueGrey.shade500],
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Text(
            streak >= 7 ? '🔥' : '✨',
            style: const TextStyle(fontSize: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$streak日連続記録中！',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                if (!hasToday)
                  const Text(
                    '今日も記録して継続しよう',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 記録が無い日の表示
  /// 今日は撮影、過去の日はその日の記録ができる。未来の日は記録できない
  Widget _buildEmptyState(DateTime? selectedDay, DateTime now) {
    final todayKey = now.toIso8601String().substring(0, 10);
    final dateKey = selectedDay?.toIso8601String().substring(0, 10) ?? todayKey;
    // カレンダーの日付はUTCの0時で渡されるため、時刻ではなく日付の文字列で比べる
    final order = dateKey.compareTo(todayKey);
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.photo_library_outlined,
            size: 48,
            color: colors.placeholderIcon,
          ),
          const SizedBox(height: 16),
          Text(
            'この日の記録はありません',
            style: TextStyle(color: colors.hintText),
          ),
          const SizedBox(height: 8),
          if (order == 0)
            TextButton(
              onPressed: _openCamera,
              child: const Text('写真を撮る'),
            )
          else if (order < 0)
            TextButton(
              onPressed: () => _recordPastDay(dateKey),
              child: const Text('この日を記録する'),
            ),
        ],
      ),
    );
  }
}
