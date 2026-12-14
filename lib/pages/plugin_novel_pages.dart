import 'package:material_ui/material_ui.dart';

import '../models/media_item.dart';
import '../services/library_store.dart';
import '../services/plugin_manager.dart';
import '../services/plugin_media_router.dart';
import '../services/shelf_store.dart';
import '../widgets/home/home_design.dart';
import '../widgets/home/home_media_card.dart';
import '../widgets/home/home_shelf.dart';
import 'plugin_source_pages.dart';
import 'reader_page.dart';

String _formatWordCount(int words) {
  if (words <= 0) return '';
  if (words >= 10000) {
    return '${(words / 10000).toStringAsFixed(1)}万字';
  }
  return '$words字';
}

String _statusLabel(String raw) {
  final s = raw.trim().toLowerCase();
  if (s == 'completed' || s == '完结' || s == '已完结') return '已完结';
  if (s == 'ongoing' || s == '连载' || s == '连载中') return '连载中';
  return '';
}

/// Search page for an active WASM book source plugin, reusing native
/// [StoryCover] horizontal book cards with graceful degradation when a
/// third-party plugin omits optional fields.
class PluginNovelSearchPage extends StatefulWidget {
  const PluginNovelSearchPage({
    super.key,
    required this.plugin,
    this.initialQuery = '',
    this.searchLoader,
  });

  final InstalledPlugin plugin;
  final String initialQuery;
  final Future<List<PluginDiscoverItem>> Function(
    InstalledPlugin plugin,
    String query,
  )?
  searchLoader;

  @override
  State<PluginNovelSearchPage> createState() => _PluginNovelSearchPageState();
}

class _PluginNovelSearchPageState extends State<PluginNovelSearchPage> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialQuery,
  );
  List<PluginDiscoverItem> _results = const [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _nextCursor;
  String _activeQuery = '';
  String? _error;
  bool _searched = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _doSearch());
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _doSearch() async {
    final q = _ctrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _hasMore = false;
      _nextCursor = null;
      _activeQuery = q;
      _error = null;
      _searched = true;
    });
    try {
      if (widget.searchLoader != null) {
        final items = await widget.searchLoader!(widget.plugin, q);
        if (!mounted || _activeQuery != q) return;
        setState(() {
          _results = items;
          _loading = false;
        });
      } else {
        final page = await PluginManager.instance.searchPage(
          widget.plugin,
          q,
          limit: 20,
        );
        if (!mounted || _activeQuery != q) return;
        setState(() {
          _results = page.items;
          _nextCursor = page.nextCursor;
          _hasMore = page.hasMore && page.nextCursor != null;
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted || _activeQuery != q) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading ||
        _loadingMore ||
        !_hasMore ||
        _nextCursor == null ||
        widget.searchLoader != null) {
      return;
    }
    final q = _activeQuery;
    final cursor = _nextCursor;
    setState(() => _loadingMore = true);
    try {
      final page = await PluginManager.instance.searchPage(
        widget.plugin,
        q,
        cursor: cursor,
        limit: 20,
      );
      if (!mounted || _activeQuery != q) return;
      final existingIds = _results.map((e) => e.bookId).toSet();
      final appended = [
        ..._results,
        for (final item in page.items)
          if (existingIds.add(item.bookId)) item,
      ];
      final grew = appended.length > _results.length;
      setState(() {
        _results = appended;
        _nextCursor = page.nextCursor;
        _hasMore = grew && page.hasMore && page.nextCursor != null;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || _activeQuery != q) return;
      setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(title: Text('${widget.plugin.name} · 搜索')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(homeGutter, 12, homeGutter, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _doSearch(),
                    decoration: InputDecoration(
                      hintText: '输入关键词搜索小说',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _loading ? null : _doSearch,
                  child: const Text('搜索'),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        '搜索失败：$_error',
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  )
                : _results.isEmpty
                ? Center(
                    child: Text(
                      _searched ? '未找到结果' : '输入关键词后点击搜索',
                      style: TextStyle(color: palette.muted),
                    ),
                  )
                : NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification.metrics.pixels >=
                          notification.metrics.maxScrollExtent - 240) {
                        _loadMore();
                      }
                      return false;
                    },
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        homeGutter,
                        8,
                        homeGutter,
                        24,
                      ),
                      itemCount: _results.length + (_hasMore || _loadingMore ? 1 : 0),
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (ctx, i) {
                        if (i >= _results.length) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Center(
                              child: _loadingMore
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : TextButton(
                                      onPressed: _loadMore,
                                      child: const Text('加载更多'),
                                    ),
                            ),
                          );
                        }
                        final item = _results[i];
                      final media = item.toMediaItem(source: widget.plugin.id);
                      final words = _formatWordCount(item.wordCount);
                      final st = _statusLabel(item.status);
                      return Material(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {
                            Navigator.of(ctx).push(
                              MaterialPageRoute<void>(
                                builder: (_) => PluginNovelDetailPage(
                                  plugin: widget.plugin,
                                  bookId: item.bookId,
                                  initialTitle: item.title,
                                  initialItem: item,
                                ),
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: palette.line),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(
                                    width: 72,
                                    height: 98,
                                    child: StoryCover(
                                      item: media,
                                      cacheWidth: 216,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w600,
                                          color: palette.ink,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        [
                                          if (item.author.isNotEmpty)
                                            item.author,
                                          if (item.category.isNotEmpty)
                                            item.category,
                                          if (st.isNotEmpty) st,
                                          if (words.isNotEmpty) words,
                                          if (item.hot.isNotEmpty) item.hot,
                                        ].join(' · '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: palette.muted,
                                        ),
                                      ),
                                      if (item.intro.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Text(
                                          item.intro,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            height: 1.35,
                                            color: palette.muted,
                                          ),
                                        ),
                                      ],
                                      if (item.tags.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            for (final tag in item.tags.take(3))
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: palette.canvas,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                    color: palette.line,
                                                  ),
                                                ),
                                                child: Text(
                                                  tag,
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    color: palette.muted,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Plugin detail page visually aligned with the built-in DetailPage:
/// cover artwork hero, status/category/wordCount/heat badges, expandable
/// synopsis, primary action bar, chapter directory with sort toggle, and
/// capability-driven comments sheet.
class PluginNovelDetailPage extends StatefulWidget {
  const PluginNovelDetailPage({
    super.key,
    required this.plugin,
    required this.bookId,
    required this.initialTitle,
    this.initialItem,
    this.channelId = 'novel',
    this.detailLoader,
    this.chaptersLoader,
  });

  final InstalledPlugin plugin;
  final String bookId;
  final String initialTitle;
  final PluginDiscoverItem? initialItem;
  final String channelId;
  final Future<PluginBookDetail> Function(
    InstalledPlugin plugin,
    String bookId,
  )?
  detailLoader;
  final Future<List<PluginChapterItem>> Function(
    InstalledPlugin plugin,
    String bookId,
  )?
  chaptersLoader;

  @override
  State<PluginNovelDetailPage> createState() => _PluginNovelDetailPageState();
}

class _PluginNovelDetailPageState extends State<PluginNovelDetailPage> {
  PluginBookDetail? _detail;
  List<PluginChapterItem> _chapters = const [];
  bool _loading = true;
  bool _inShelf = false;
  bool _expandIntro = false;
  bool _reverseOrder = false;
  String? _error;

  String get _scopedBookId =>
      historyStorageKeyFor(widget.bookId, 'book', source: widget.plugin.id);

  String get _kind => pluginChannelToKind(widget.channelId);

  String get _coverUrl {
    final fromDetail = _detail?.coverUrl.trim() ?? '';
    if (fromDetail.isNotEmpty) return fromDetail;
    return widget.initialItem?.coverUrl.trim() ?? '';
  }

  MediaItem _buildShelfItem() {
    final d = _detail;
    final init = widget.initialItem;
    return MediaItem(
      id: widget.bookId,
      title: (d != null && d.title.isNotEmpty) ? d.title : widget.initialTitle,
      cover: _coverUrl,
      author: (d != null && d.author.isNotEmpty)
          ? d.author
          : (init?.author ?? ''),
      badge: (d != null && d.category.isNotEmpty)
          ? d.category
          : (init?.category ?? widget.plugin.name),
      ep: (d != null && d.latestChapter.isNotEmpty)
          ? d.latestChapter
          : (init?.latestChapter ?? ''),
      kind: _kind,
      source: widget.plugin.id,
    );
  }

  @override
  void initState() {
    super.initState();
    _inShelf = ShelfStore.instance.contains(
      _kind,
      widget.bookId,
      source: widget.plugin.id,
    );
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = widget.detailLoader != null
          ? await widget.detailLoader!(widget.plugin, widget.bookId)
          : await PluginManager.instance.detail(widget.plugin, widget.bookId);
      final ch = widget.chaptersLoader != null
          ? await widget.chaptersLoader!(widget.plugin, widget.bookId)
          : (widget.plugin.supportsChapters
                ? await PluginManager.instance.chapters(
                    widget.plugin,
                    widget.bookId,
                  )
                : const <PluginChapterItem>[]);
      if (!mounted) return;
      setState(() {
        _detail = d;
        _chapters = ch;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _toggleShelf() async {
    final added = await ShelfStore.instance.toggle(_buildShelfItem());
    if (!mounted) return;
    setState(() => _inShelf = added);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(added ? '已加入书架' : '已移出书架')));
  }

  void _openInMainReader(int index) {
    if (!widget.plugin.supportsContent) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('当前书源「${widget.plugin.name}」未声明「正文」能力（已降级）')),
      );
      return;
    }
    final readerChapters = _chapters
        .map(
          (c) => Chapter(
            itemId: c.chapterId,
            title: c.title,
            volumeName: c.volume,
          ),
        )
        .toList(growable: false);

    final isOfficial =
        widget.plugin.id == PluginManager.defaultOfficialPluginId;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReaderPage(
          bookId: _scopedBookId,
          title: _detail?.title ?? widget.initialTitle,
          cover: _coverUrl,
          chapters: readerChapters,
          startIndex: index,
          localOnly: !isOfficial,
          shelfItem: _buildShelfItem(),
          chapterLoader: (chapter) async {
            final res = await PluginManager.instance.content(
              widget.plugin,
              widget.bookId,
              chapter.itemId,
            );
            return res.paragraphs.join('\n');
          },
        ),
      ),
    );
  }

  String get _primaryActionLabel => switch (_kind) {
    'audio' => '立即听书',
    'video' || 'manju' => '立即观看',
    'manga' => '开始看漫',
    _ => '开始阅读',
  };

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final d = _detail;
    final init = widget.initialItem;
    final title = (d != null && d.title.isNotEmpty)
        ? d.title
        : widget.initialTitle;
    final author = (d != null && d.author.isNotEmpty)
        ? d.author
        : (init?.author ?? '');
    final category = (d != null && d.category.isNotEmpty)
        ? d.category
        : (init?.category ?? '');
    final intro = (d != null && d.intro.isNotEmpty)
        ? d.intro
        : (init?.intro ?? '');
    final status = _statusLabel(d?.status ?? init?.status ?? '');
    final words = _formatWordCount(d?.wordCount ?? init?.wordCount ?? 0);
    final score = (d != null && d.score.isNotEmpty)
        ? d.score
        : (init?.hot ?? '');
    final tags = (d != null && d.tags.isNotEmpty)
        ? d.tags
        : (init?.tags ?? const <String>[]);
    final media = _buildShelfItem();

    final displayChapters = _reverseOrder
        ? _chapters.reversed.toList(growable: false)
        : _chapters;

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(title: Text(title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _detail == null && init == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('加载详情失败：$_error', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed: _load,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            )
          : CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(homeGutter),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Hero book card matching built-in DetailPage visual language
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: palette.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: palette.line),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 96,
                                height: 132,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.12,
                                      ),
                                      blurRadius: 10,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: StoryCover(
                                    item: media,
                                    cacheWidth: 288,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        color: palette.ink,
                                      ),
                                    ),
                                    if (author.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        author,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          color: palette.muted,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        for (final pill in [
                                          if (category.isNotEmpty) category,
                                          if (status.isNotEmpty) status,
                                          if (words.isNotEmpty) words,
                                          if (score.isNotEmpty) score,
                                          widget.plugin.name,
                                        ])
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: palette.canvas,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              border: Border.all(
                                                color: palette.line,
                                              ),
                                            ),
                                            child: Text(
                                              pill,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: palette.muted,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (tags.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          for (final tag in tags.take(4))
                                            Text(
                                              '#$tag',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: Theme.of(
                                                  context,
                                                ).colorScheme.primary,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        // Primary action bar
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            if (_chapters.isNotEmpty)
                              FilledButton.icon(
                                onPressed: () {
                                  if (_kind == 'book') {
                                    _openInMainReader(0);
                                  } else {
                                    openPluginMediaCard(
                                      context,
                                      plugin: widget.plugin,
                                      item:
                                          widget.initialItem ??
                                          PluginDiscoverItem(
                                            bookId: widget.bookId,
                                            title: title,
                                            author: author,
                                            category: category,
                                            intro: intro,
                                            latestChapter:
                                                d?.latestChapter ?? '',
                                            status: d?.status ?? '',
                                            tags: tags,
                                            coverUrl: _coverUrl,
                                            hot: score,
                                            wordCount: d?.wordCount ?? 0,
                                          ),
                                      channelId: widget.channelId,
                                    );
                                  }
                                },
                                icon: Icon(homeKindIcon(_kind), size: 18),
                                label: Text(_primaryActionLabel),
                              ),
                            OutlinedButton.icon(
                              onPressed: _toggleShelf,
                              icon: Icon(
                                _inShelf
                                    ? Icons.bookmark
                                    : Icons.bookmark_border,
                                size: 18,
                              ),
                              label: Text(_inShelf ? '已在书架' : '加入书架'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () {
                                showModalBottomSheet<void>(
                                  context: context,
                                  showDragHandle: true,
                                  isScrollControlled: true,
                                  builder: (_) => SafeArea(
                                    child: SingleChildScrollView(
                                      child: PluginBookCommentsSection(
                                        plugin: widget.plugin,
                                        bookId: widget.bookId,
                                      ),
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(
                                Icons.comment_outlined,
                                size: 18,
                              ),
                              label: const Text('评论'),
                            ),
                          ],
                        ),
                        if (intro.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          GestureDetector(
                            onTap: () =>
                                setState(() => _expandIntro = !_expandIntro),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: palette.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: palette.line),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '作品简介',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: palette.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    intro,
                                    maxLines: _expandIntro ? null : 4,
                                    overflow: _expandIntro
                                        ? TextOverflow.visible
                                        : TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      height: 1.5,
                                      color: palette.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Text(
                              '目录（共 ${_chapters.length} 章）',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: palette.ink,
                              ),
                            ),
                            const Spacer(),
                            if (_chapters.isNotEmpty)
                              TextButton.icon(
                                onPressed: () => setState(
                                  () => _reverseOrder = !_reverseOrder,
                                ),
                                icon: const Icon(Icons.swap_vert, size: 17),
                                label: Text(_reverseOrder ? '倒序' : '正序'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (_chapters.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: homeGutter,
                        vertical: 20,
                      ),
                      child: Text(
                        widget.plugin.supportsChapters
                            ? '暂无章节目录'
                            : '当前书源未声明「目录」能力（已降级）',
                        style: TextStyle(color: palette.muted),
                      ),
                    ),
                  )
                else
                  SliverList.separated(
                    itemCount: displayChapters.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: palette.line),
                    itemBuilder: (_, i) {
                      final ch = displayChapters[i];
                      final realIndex = _reverseOrder
                          ? (_chapters.length - 1 - i)
                          : i;
                      return ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: homeGutter,
                        ),
                        title: Text(
                          ch.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: palette.ink, fontSize: 14),
                        ),
                        trailing: Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: palette.muted,
                        ),
                        onTap: () => _openInMainReader(realIndex),
                      );
                    },
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 32)),
              ],
            ),
    );
  }
}
