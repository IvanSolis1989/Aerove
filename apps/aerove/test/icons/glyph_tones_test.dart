import 'dart:math' as math;

import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

double _contrast(Color first, Color second) {
  final a = first.computeLuminance();
  final b = second.computeLuminance();
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}

Color _painterColor(WidgetTester tester, Finder icon) {
  final paint = tester.widget<CustomPaint>(
    find.descendant(of: icon, matching: find.byType(CustomPaint)),
  );
  return (paint.painter! as GlyphPainter).color;
}

void main() {
  test('glyphs keep a functional tone across pages', () {
    expect(glyphToneOf(AppGlyphs.language), GlyphTone.settings);
    expect(glyphToneOf(AppGlyphs.wrench), GlyphTone.connection);
    expect(glyphToneOf(AppGlyphs.backupRestore), GlyphTone.data);
    expect(glyphToneOf(AppGlyphs.gavel), GlyphTone.system);
    expect(glyphToneOf(AppGlyphs.radar), GlyphTone.connection);
  });

  for (final brightness in Brightness.values) {
    for (final highContrast in [false, true]) {
      testWidgets(
        'tone colors stay readable in $brightness highContrast=$highContrast',
        (tester) async {
          final scheme = ColorScheme.fromSeed(
            seedColor: const Color(0xFF2F6FED),
            brightness: brightness,
            contrastLevel: highContrast ? 1 : 0,
          );
          final sampled = <(GlyphTone, Color, Color)>[];
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(useMaterial3: true, colorScheme: scheme),
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(highContrast: highContrast),
                  child: Builder(
                    builder: (context) {
                      final colors = Theme.of(context).colorScheme;
                      for (final tone in GlyphTone.values) {
                        sampled.add((
                          tone,
                          glyphToneColor(context, tone),
                          colors.surfaceContainer,
                        ));
                      }
                      return const Scaffold(
                        body: Center(child: GlyphBadge(AppGlyphs.language)),
                      );
                    },
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          expect(sampled, hasLength(GlyphTone.values.length));
          for (final (tone, color, background) in sampled) {
            expect(
              _contrast(color, background),
              greaterThanOrEqualTo(highContrast ? 7 : 4.5),
              reason: '$tone on $brightness',
            );
          }
          final badge = tester.widget<DecoratedBox>(
            find.descendant(
              of: find.byType(GlyphBadge),
              matching: find.byType(DecoratedBox),
            ),
          );
          final shape =
              (badge.decoration as ShapeDecoration).shape
                  as RoundedSuperellipseBorder;
          expect(shape.side.width, highContrast ? 1.5 : 0);
          expect(
            _painterColor(tester, find.byType(GlyphIcon)),
            glyphToneColor(
              tester.element(find.byType(GlyphBadge)),
              GlyphTone.settings,
            ),
          );
        },
      );
    }
  }

  testWidgets('filled prefix icons follow the setting and keep focus', (
    tester,
  ) async {
    final filled = ValueNotifier(false);
    addTearDown(filled.dispose);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final row = Focus(focusNode: focus, child: Text('Backup'));
    await tester.pumpWidget(
      TestApp(
        child: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: filled,
            builder: (context, value, _) => ListLeadingStyle(
              toneOf: value ? glyphToneOf : null,
              child: ListItem(
                leading: const GlyphIcon(AppGlyphs.backupRestore),
                title: row,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(GlyphBadge), findsNothing);
    expect(find.byType(GlyphIcon), findsOneWidget);
    focus.requestFocus();
    await tester.pump();
    expect(focus.hasFocus, isTrue);

    filled.value = true;
    await tester.pumpAndSettle();
    expect(find.byType(GlyphBadge), findsOneWidget);
    expect(
      tester.widget<GlyphBadge>(find.byType(GlyphBadge)).glyph,
      AppGlyphs.backupRestore,
    );
    expect(find.text('Backup'), findsOneWidget);
    expect(focus.hasFocus, isTrue);

    filled.value = false;
    await tester.pumpAndSettle();
    expect(find.byType(GlyphBadge), findsNothing);
    expect(focus.hasFocus, isTrue);
  });

  testWidgets('explicit tone colors glyph and section icons', (tester) async {
    const scheme = ColorScheme.light();
    await tester.pumpWidget(
      TestApp(
        theme: ThemeData(useMaterial3: true, colorScheme: scheme),
        child: Scaffold(
          body: Builder(
            builder: (context) {
              final expected = glyphToneColor(context, GlyphTone.data);
              return Column(
                children: [
                  const GlyphIcon(
                    AppGlyphs.backupRestore,
                    tone: GlyphTone.data,
                  ),
                  const InfoHeader(
                    info: Info(label: 'Backup', glyph: AppGlyphs.backupRestore),
                  ),
                  Text(
                    '${_contrast(expected, scheme.surfaceContainer)}',
                    key: const ValueKey('contrast'),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    final icons = find.byType(GlyphIcon);
    expect(icons, findsNWidgets(2));
    final context = tester.element(icons.first);
    final expected = glyphToneColor(context, GlyphTone.data);
    expect(_painterColor(tester, icons.first), expected);
    expect(_painterColor(tester, icons.last), expected);
    expect(
      _contrast(expected, scheme.surfaceContainer),
      greaterThanOrEqualTo(4.5),
    );
  });
}
