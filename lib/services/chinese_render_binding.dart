import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'app_language_preferences.dart';
import 'reader_content_config.dart';

/// Walks the Flutter render tree to convert [RenderParagraph] spans to
/// Traditional Chinese when [AppLanguagePreferences.instance.isTraditional] is
/// enabled, and cleanly restores the original Simplified spans when switched
/// back.
///
/// [RenderEditable] (editable text fields) is intentionally skipped so user
/// input, URLs, regular expressions, and API keys are never mutated.
class TraditionalChineseRenderConverter {
  TraditionalChineseRenderConverter._();

  static final TraditionalChineseRenderConverter instance =
      TraditionalChineseRenderConverter._();

  final Expando<InlineSpan> _convertedSpans = Expando<InlineSpan>(
    'tcConvertedSpan',
  );
  final Expando<InlineSpan> _originalSpans = Expando<InlineSpan>(
    'tcOriginalSpan',
  );

  bool _hasConvertedAny = false;

  bool get hasConvertedAny => _hasConvertedAny;

  /// Converts or restores all [RenderParagraph] nodes under [roots].
  /// Returns `true` if at least one [RenderParagraph] span was updated.
  bool syncRenderViews(Iterable<RenderObject> roots) {
    final isTraditional = AppLanguagePreferences.instance.isTraditional;
    if (isTraditional) {
      if (!ReaderChineseConverter.isLoaded) return false;
      var changed = false;
      for (final root in roots) {
        if (_convertSubtree(root)) changed = true;
      }
      return changed;
    }

    if (!_hasConvertedAny) return false;
    var changed = false;
    for (final root in roots) {
      if (_restoreSubtree(root)) changed = true;
    }
    _hasConvertedAny = false;
    return changed;
  }

  /// Convenience wrapper for a single render tree root (used in tests).
  bool syncRenderTree(RenderObject root) => syncRenderViews([root]);

  bool _convertSubtree(RenderObject root) {
    var changed = false;
    void visit(RenderObject object) {
      if (!object.attached) return;
      if (object is RenderEditable) return;
      if (object is RenderParagraph) {
        final current = object.text;
        if (!identical(current, _convertedSpans[object])) {
          final converted = AppLanguagePreferences.instance.convertSpan(
            current,
          );
          if (!identical(converted, current)) {
            _originalSpans[object] = current;
            _convertedSpans[object] = converted;
            object.text = converted;
            _hasConvertedAny = true;
            changed = true;
          } else {
            _originalSpans[object] = null;
            _convertedSpans[object] = current;
          }
        }
      }
      object.visitChildren(visit);
    }

    visit(root);
    return changed;
  }

  bool _restoreSubtree(RenderObject root) {
    var changed = false;
    void visit(RenderObject object) {
      if (!object.attached) return;
      if (object is RenderEditable) return;
      if (object is RenderParagraph) {
        if (identical(object.text, _convertedSpans[object])) {
          final original = _originalSpans[object];
          if (original != null) {
            object.text = original;
            changed = true;
          }
        }
        _originalSpans[object] = null;
        _convertedSpans[object] = null;
      }
      object.visitChildren(visit);
    }

    visit(root);
    return changed;
  }
}

/// Production [WidgetsFlutterBinding] that runs
/// [TraditionalChineseRenderConverter] right after the widget build phase and
/// before layout/paint so static and rebuilt UI renders in Traditional Chinese
/// on the very first frame without flicker.
class AppWidgetsFlutterBinding extends WidgetsFlutterBinding {
  static bool _initialized = false;

  static WidgetsBinding ensureInitialized() {
    if (!_initialized) {
      AppWidgetsFlutterBinding();
      _initialized = true;
    }
    return WidgetsBinding.instance;
  }

  @override
  void drawFrame() {
    final converter = TraditionalChineseRenderConverter.instance;
    final isTraditionalReady =
        AppLanguagePreferences.instance.isTraditional &&
        ReaderChineseConverter.isLoaded;
    final needsPreLayoutSync = isTraditionalReady || converter.hasConvertedAny;

    if (needsPreLayoutSync && rootElement != null && buildOwner != null) {
      // Flush dirty widget builds first (idempotent: WidgetsBinding.drawFrame
      // will see an empty dirty list immediately after) so RenderParagraphs
      // are converted before PipelineOwner.flushLayout() runs.
      buildOwner!.buildScope(rootElement!);
      converter.syncRenderViews(renderViews);
    }

    super.drawFrame();

    // Catch any RenderParagraphs built lazily during flushLayout() (e.g.
    // off-screen SliverList cacheExtent items or LayoutBuilder subtrees).
    if (AppLanguagePreferences.instance.isTraditional &&
        ReaderChineseConverter.isLoaded) {
      converter.syncRenderViews(renderViews);
    }
  }
}
