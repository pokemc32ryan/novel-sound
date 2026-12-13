import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader_content_config.dart';

/// App-wide Chinese script variant.
enum AppChineseVariant {
  simplified(
    storageValue: 'zh_Hans',
    label: '简体中文',
    locale: Locale('zh', 'CN'),
  ),
  traditional(
    storageValue: 'zh_Hant',
    label: '繁體中文',
    locale: Locale.fromSubtags(
      languageCode: 'zh',
      scriptCode: 'Hant',
      countryCode: 'TW',
    ),
  );

  const AppChineseVariant({
    required this.storageValue,
    required this.label,
    required this.locale,
  });

  final String storageValue;
  final String label;
  final Locale locale;

  static AppChineseVariant fromStorage(Object? raw) {
    if (raw is String) {
      for (final value in AppChineseVariant.values) {
        if (value.storageValue == raw) return value;
      }
    }
    return AppChineseVariant.simplified;
  }
}

/// Persists the selected Chinese script variant and provides cached
/// Simplified-to-Traditional conversion for UI text and [InlineSpan] trees.
class AppLanguagePreferences {
  AppLanguagePreferences._();

  static const preferenceKey = 'app_chinese_variant';
  static const int _maxCacheEntries = 4096;

  static final AppLanguagePreferences instance = AppLanguagePreferences._();

  final ValueNotifier<AppChineseVariant> variant =
      ValueNotifier<AppChineseVariant>(AppChineseVariant.simplified);

  /// Bumped once the S2T dictionary finishes loading so any UI rendered before
  /// the dictionary became ready can re-convert immediately.
  final ValueNotifier<int> dictionaryRevision = ValueNotifier<int>(0);

  final Map<String, String> _s2tCache = <String, String>{};
  Future<void>? _dictionaryLoadFuture;

  bool get isTraditional => variant.value == AppChineseVariant.traditional;

  Locale get locale => variant.value.locale;

  /// Synchronous load for startup prewarming where a [SharedPreferences]
  /// instance is already open.
  void loadSync(SharedPreferences prefs) {
    final next = AppChineseVariant.fromStorage(prefs.get(preferenceKey));
    variant.value = next;
    if (next == AppChineseVariant.traditional &&
        !ReaderChineseConverter.isLoaded) {
      unawaited(ensureDictionaryLoaded());
    }
  }

  /// Loads the persisted variant and ensures the S2T dictionary is ready when
  /// Traditional Chinese is active.
  Future<void> load([SharedPreferences? prefs]) async {
    final sp = prefs ?? await SharedPreferences.getInstance();
    final next = AppChineseVariant.fromStorage(sp.get(preferenceKey));
    if (next == AppChineseVariant.traditional &&
        !ReaderChineseConverter.isLoaded) {
      await ensureDictionaryLoaded();
    }
    variant.value = next;
  }

  /// Ensures [ReaderChineseConverter] is loaded and notifies listeners once
  /// ready. Safe to call concurrently.
  Future<void> ensureDictionaryLoaded() {
    if (ReaderChineseConverter.isLoaded) return Future<void>.value();
    return _dictionaryLoadFuture ??= ReaderChineseConverter.load()
        .then((_) {
          _s2tCache.clear();
          dictionaryRevision.value++;
        })
        .whenComplete(() {
          _dictionaryLoadFuture = null;
        });
  }

  /// Switches the app Chinese variant, persists it, and optionally aligns the
  /// reader's `chineseConverterType` (0 <-> 2) without overriding an explicit
  /// Traditional-to-Simplified (`1`) choice.
  Future<void> setVariant(
    AppChineseVariant next, {
    bool syncReaderConverter = true,
  }) async {
    if (next == AppChineseVariant.traditional &&
        !ReaderChineseConverter.isLoaded) {
      await ensureDictionaryLoaded();
    }
    final sp = await SharedPreferences.getInstance();
    if (!await sp.setString(preferenceKey, next.storageValue)) {
      throw StateError('语言偏好保存失败');
    }
    variant.value = next;

    if (syncReaderConverter) {
      await _syncReaderConverter(next);
    }
  }

  Future<void> _syncReaderConverter(AppChineseVariant next) async {
    try {
      final currentMode = ReaderContentConfig.global.integer(
        'chineseConverterType',
      );
      if (next == AppChineseVariant.traditional && currentMode == 0) {
        await ReaderContentConfig.saveGlobal({'chineseConverterType': 2});
      } else if (next == AppChineseVariant.simplified && currentMode == 2) {
        await ReaderContentConfig.saveGlobal({'chineseConverterType': 0});
      }
    } catch (_) {
      // Reader preference sync is best-effort and must not block UI language.
    }
  }

  /// Converts [text] to Traditional Chinese when [isTraditional] is active.
  String convert(String text) {
    if (!isTraditional || text.isEmpty || !_mayContainCjk(text)) {
      return text;
    }
    final cached = _s2tCache[text];
    if (cached != null) return cached;
    if (!ReaderChineseConverter.isLoaded) return text;

    final converted = ReaderChineseConverter.convert(text, 2);
    if (_s2tCache.length >= _maxCacheEntries) {
      _s2tCache.clear();
    }
    _s2tCache[text] = converted;
    return converted;
  }

  /// Recursively converts [TextSpan] nodes in [span] to Traditional Chinese
  /// while preserving styles, gesture recognizers, mouse cursors, and
  /// [WidgetSpan] children. Returns the exact [span] instance when unchanged.
  InlineSpan convertSpan(InlineSpan span) {
    if (!isTraditional || !ReaderChineseConverter.isLoaded) return span;
    if (span is! TextSpan) return span;

    final oldText = span.text;
    final newText = oldText == null ? null : convert(oldText);
    final oldSemantics = span.semanticsLabel;
    final newSemantics = oldSemantics == null ? null : convert(oldSemantics);

    var changed = newText != oldText || newSemantics != oldSemantics;
    List<InlineSpan>? newChildren;
    final oldChildren = span.children;
    if (oldChildren != null && oldChildren.isNotEmpty) {
      for (var i = 0; i < oldChildren.length; i++) {
        final child = oldChildren[i];
        final convertedChild = convertSpan(child);
        if (!identical(convertedChild, child)) {
          newChildren ??= List<InlineSpan>.of(oldChildren);
          newChildren[i] = convertedChild;
          changed = true;
        }
      }
    }

    if (!changed) return span;

    return TextSpan(
      text: newText,
      children: newChildren ?? oldChildren,
      style: span.style,
      recognizer: span.recognizer,
      mouseCursor: span.mouseCursor,
      onEnter: span.onEnter,
      onExit: span.onExit,
      semanticsLabel: newSemantics,
      locale: span.locale,
      spellOut: span.spellOut,
    );
  }

  /// Returns whether [source] matches [lowerQuery] in either its original
  /// Simplified form or its Traditional Chinese form.
  bool matchesQuery(String source, String lowerQuery) {
    if (source.toLowerCase().contains(lowerQuery)) return true;
    if (!ReaderChineseConverter.isLoaded) return false;
    final traditional = ReaderChineseConverter.convert(source, 2).toLowerCase();
    if (traditional.contains(lowerQuery)) return true;
    final simplifiedQuery = ReaderChineseConverter.convert(
      lowerQuery,
      1,
    ).toLowerCase();
    return source.toLowerCase().contains(simplifiedQuery);
  }

  static bool _mayContainCjk(String text) {
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) >= 0x2E80) return true;
    }
    return false;
  }

  @visibleForTesting
  void resetForTest() {
    variant.value = AppChineseVariant.simplified;
    dictionaryRevision.value = 0;
    _s2tCache.clear();
    _dictionaryLoadFuture = null;
  }
}
