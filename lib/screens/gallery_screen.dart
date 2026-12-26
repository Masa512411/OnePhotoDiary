import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import '../providers/diary_provider.dart';
import '../theme.dart';
import 'entry_actions.dart';

class GalleryScreen extends ConsumerStatefulWidget {
  const GalleryScreen({super.key});

  @override
  ConsumerState<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends ConsumerState<GalleryScreen> {
  @override
  void initState() {
    super.initState();
    initializeDateFormatting('ja_JP');
  }

  @override
  Widget build(BuildContext context) {
    final entriesAsync = ref.watch(allDiaryEntriesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('フォトギャラリー'),
        centerTitle: true,
      ),
      body: entriesAsync.when(
        data: (entries) {
          if (entries.isEmpty) return _buildEmptyState();
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 32),
            itemCount: entries.length,
            itemBuilder: (context, index) => _buildEntryCard(entries[index]),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, st) => Center(child: Text('読み込みエラー: $e')),
      ),
    );
  }

  Widget _buildEntryCard(DiaryEntry entry) {
    final date = DateTime.parse(entry.date);
    final dateLabel = DateFormat('yyyy年MM月dd日 (E)', 'ja_JP').format(date);
    final colors = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  dateLabel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: colors.secondaryText,
                  ),
                ),
              ),
              EntryActionsMenu(entry: entry, color: colors.secondaryText),
            ],
          ),
          GestureDetector(
            onTap: () => _openFullscreen(entry),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                entry.photo,
                width: double.infinity,
                height: 280,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  width: double.infinity,
                  height: 280,
                  color: colors.photoPlaceholder,
                  alignment: Alignment.center,
                  child: Icon(Icons.broken_image_outlined,
                      color: colors.photoPlaceholderIcon, size: 48),
                ),
              ),
            ),
          ),
          if (entry.caption.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              entry.caption,
              style: TextStyle(
                fontSize: 15,
                height: 1.6,
                color: colors.onSurface,
              ),
            ),
          ],
          const SizedBox(height: 8),
          const Divider(),
        ],
      ),
    );
  }

  void _openFullscreen(DiaryEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => _FullscreenPhotoScreen(entry: entry),
      ),
    );
  }

  Widget _buildEmptyState() {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.photo_library_outlined,
            size: 64,
            color: colors.placeholderIcon,
          ),
          const SizedBox(height: 16),
          Text(
            'まだ記録がありません',
            style: TextStyle(color: colors.hintText, fontSize: 16),
          ),
        ],
      ),
    );
  }
}

class _FullscreenPhotoScreen extends StatelessWidget {
  const _FullscreenPhotoScreen({required this.entry});

  final DiaryEntry entry;

  static const _overlayStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarBrightness: Brightness.dark,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Colors.black,
    systemNavigationBarIconBrightness: Brightness.light,
  );

  @override
  Widget build(BuildContext context) {
    final date = DateTime.parse(entry.date);
    final dateLabel = DateFormat('yyyy年MM月dd日 (E)', 'ja_JP').format(date);

    // 写真を見やすくするため、テーマによらず黒い背景・白い文字で表示する
    // （ステータスバー・ナビゲーションバーもテーマの設定のままだと、
    // ライトでは暗いアイコンになり黒い背景で見えなくなるため明るいアイコンにする）
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _overlayStyle,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          systemOverlayStyle: _overlayStyle,
          title: Text(dateLabel, style: const TextStyle(fontSize: 15)),
          centerTitle: true,
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: InteractiveViewer(
                  child: Center(
                    child: Image.file(
                      entry.photo,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.broken_image_outlined,
                        color: Colors.white38,
                        size: 64,
                      ),
                    ),
                  ),
                ),
              ),
              if (entry.caption.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  color: Colors.black87,
                  child: Text(
                    entry.caption,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      height: 1.6,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
