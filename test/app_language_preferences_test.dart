import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/services/app_language_preferences.dart';
import 'package:fqapp/services/chinese_render_binding.dart';
import 'package:fqapp/services/reader_config_values.dart';
import 'package:fqapp/services/reader_content_config.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AppLanguagePreferences.instance.resetForTest();
    ReaderChineseConverter.resetForTest();
    ReaderChineseConverter.loadTableForTest(
      2,
      '简=簡\n体=體\n设=設\n置=置\n语=語\n言=言\n外观=外觀\n阅读=閱讀\n书架=書架\n界面=介面',
    );
    ReaderChineseConverter.loadTableForTest(
      1,
      '簡=简\n體=体\n設=设\n語=语\n外觀=外观\n閱讀=阅读\n書架=书架\n介面=界面',
    );
    ReaderContentConfig.global = const ReaderConfigValues();
  });

  tearDown(() {
    AppLanguagePreferences.instance.resetForTest();
    ReaderChineseConverter.resetForTest();
  });

  test('defaults to Simplified Chinese and persists Traditional switch', () async {
    final prefs = AppLanguagePreferences.instance;
    expect(prefs.variant.value, AppChineseVariant.simplified);
    expect(prefs.isTraditional, isFalse);
    expect(prefs.locale, const Locale('zh', 'CN'));

    await prefs.setVariant(AppChineseVariant.traditional);
    expect(prefs.isTraditional, isTrue);
    expect(prefs.locale.languageCode, 'zh');
    expect(prefs.locale.scriptCode, 'Hant');
    expect(prefs.locale.countryCode, 'TW');
    expect(
      ReaderContentConfig.global.integer('chineseConverterType'),
      2,
    );

    final sp = await SharedPreferences.getInstance();
    expect(sp.getString(AppLanguagePreferences.preferenceKey), 'zh_Hant');

    prefs.resetForTest();
    await prefs.load(sp);
    expect(prefs.variant.value, AppChineseVariant.traditional);
  });

  test('switching back to Simplified resets synced reader converter only', () async {
    final prefs = AppLanguagePreferences.instance;
    await prefs.setVariant(AppChineseVariant.traditional);
    expect(ReaderContentConfig.global.integer('chineseConverterType'), 2);

    await prefs.setVariant(AppChineseVariant.simplified);
    expect(ReaderContentConfig.global.integer('chineseConverterType'), 0);

    // Explicit T2S (1) chosen in reader must be preserved.
    await ReaderContentConfig.saveGlobal({'chineseConverterType': 1});
    await prefs.setVariant(AppChineseVariant.traditional);
    expect(ReaderContentConfig.global.integer('chineseConverterType'), 1);
  });

  test('convert and convertSpan preserve styles, recognizers, and ASCII', () async {
    final prefs = AppLanguagePreferences.instance;
    await prefs.setVariant(
      AppChineseVariant.traditional,
      syncReaderConverter: false,
    );

    expect(prefs.convert('外观设置'), '外觀設置');
    expect(prefs.convert('ABC-123'), 'ABC-123');

    final recognizer = TapGestureRecognizer();
    addTearDown(recognizer.dispose);
    final original = TextSpan(
      text: '阅读',
      style: const TextStyle(fontSize: 16),
      recognizer: recognizer,
      children: const [
        TextSpan(text: '书架'),
        TextSpan(text: '123'),
      ],
    );

    final converted = prefs.convertSpan(original) as TextSpan;
    expect(converted.text, '閱讀');
    expect(converted.style?.fontSize, 16);
    expect(identical(converted.recognizer, recognizer), isTrue);
    expect((converted.children![0] as TextSpan).text, '書架');
    expect((converted.children![1] as TextSpan).text, '123');

    final asciiSpan = const TextSpan(text: 'NO.001');
    expect(identical(prefs.convertSpan(asciiSpan), asciiSpan), isTrue);
  });

  test('matchesQuery supports searching in both Traditional and Simplified', () {
    final prefs = AppLanguagePreferences.instance;
    expect(prefs.matchesQuery('外观设置', '外观'), isTrue);
    expect(prefs.matchesQuery('外观设置', '外觀'), isTrue);
    expect(prefs.matchesQuery('界面语言', '介面'), isTrue);
    expect(prefs.matchesQuery('界面语言', '音樂'), isFalse);
  });

  testWidgets(
    'TraditionalChineseRenderConverter converts and restores RenderParagraph',
    (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Text('外观设置'),
        ),
      );

      final renderParagraph = tester.renderObject<RenderParagraph>(
        find.byType(RichText),
      );
      expect(renderParagraph.text.toPlainText(), '外观设置');

      await AppLanguagePreferences.instance.setVariant(
        AppChineseVariant.traditional,
        syncReaderConverter: false,
      );
      final converted = TraditionalChineseRenderConverter.instance
          .syncRenderTree(renderParagraph);
      expect(converted, isTrue);
      expect(renderParagraph.text.toPlainText(), '外觀設置');

      // Second pass on already-converted paragraph is a no-op.
      expect(
        TraditionalChineseRenderConverter.instance.syncRenderTree(
          renderParagraph,
        ),
        isFalse,
      );

      // Switching back to Simplified restores the original Simplified span.
      await AppLanguagePreferences.instance.setVariant(
        AppChineseVariant.simplified,
        syncReaderConverter: false,
      );
      final restored = TraditionalChineseRenderConverter.instance
          .syncRenderTree(renderParagraph);
      expect(restored, isTrue);
      expect(renderParagraph.text.toPlainText(), '外观设置');
    },
  );
}
