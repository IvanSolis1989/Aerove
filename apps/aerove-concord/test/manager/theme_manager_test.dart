import 'dart:math';

import 'package:aerove_concord/manager/theme_manager.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/providers/config.dart';
import 'package:aerove_concord/providers/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  testWidgets('a theme setting the theme does not read keeps the same theme', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final themes = <ThemeData>[];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (_, ref, _) {
            ref.watch(themeSettingProvider);
            themes.add(watchAppTheme(ref, Brightness.dark));
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    void update(ThemeProps Function(ThemeProps props) change) {
      final notifier = container.read(themeSettingProvider.notifier);
      notifier.value = change(notifier.value);
    }

    update((props) => props.copyWith(sidebarBlur: !props.sidebarBlur));
    await tester.pump();
    update((props) => props.copyWith(pureBlack: !props.pureBlack));
    await tester.pump();

    expect(themes, hasLength(3));
    expect(themes[1], same(themes[0]));
    expect(themes[2], isNot(same(themes[1])));
  });

  testWidgets('Aurora suspends classic color inputs until it is turned off', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final settings = container.read(themeSettingProvider.notifier);
    final dynamicColors = container.read(dynamicColorProvider.notifier);
    const red = Color(0xffed4b4b);
    const blue = Color(0xff264cf4);
    dynamicColors.seed(lightSeed: red, darkSeed: red, accentColor: red);

    late List<ThemeData> themes;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (_, ref, _) {
            themes = [
              watchAppTheme(ref, Brightness.light),
              watchAppTheme(ref, Brightness.dark),
            ];
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    final classicRed = themes;
    settings.value = settings.value.copyWith(auroraEnabled: true);
    await tester.pump();
    final aurora = themes;
    expect(
      aurora.first.colorScheme.primary,
      isNot(classicRed.first.colorScheme.primary),
    );

    dynamicColors.seed(lightSeed: blue, darkSeed: blue, accentColor: blue);
    await tester.pump();
    expect(themes, orderedEquals(aurora));

    settings.value = settings.value.copyWith(auroraEnabled: false);
    await tester.pump();
    expect(
      themes.first.colorScheme.primary,
      isNot(classicRed.first.colorScheme.primary),
    );
    expect(
      themes.last.colorScheme.primary,
      isNot(classicRed.last.colorScheme.primary),
    );

    settings.value = settings.value.copyWith(
      primaryColor: blue.toARGB32(),
      colorStyle: ColorStyle.tinted,
      pureBlack: true,
    );
    await tester.pump();
    final classicCustom = themes;
    settings.value = settings.value.copyWith(auroraEnabled: true);
    await tester.pump();
    for (var i = 0; i < aurora.length; i++) {
      expect(themes[i].colorScheme, aurora[i].colorScheme);
    }
    settings.value = settings.value.copyWith(auroraEnabled: false);
    await tester.pump();
    for (var i = 0; i < classicCustom.length; i++) {
      expect(themes[i].colorScheme, classicCustom[i].colorScheme);
    }
  });

  test('Aurora previews use neutral roles with separate semantic colors', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final settings = container.read(themeSettingProvider.notifier);
    settings.value = const ThemeProps(auroraEnabled: true);

    for (final brightness in Brightness.values) {
      final scheme = container.read(genColorSchemeProvider(brightness));
      final preview = container.read(
        genColorSchemeProvider(
          brightness,
          color: const Color(0xffed4b4b),
          ignoreConfig: true,
          pureBlack: true,
        ),
      );
      expect(preview, same(scheme));
      for (final role in [
        scheme.primary,
        scheme.onPrimary,
        scheme.primaryContainer,
        scheme.secondary,
        scheme.secondaryContainer,
        scheme.tertiary,
        scheme.tertiaryContainer,
        scheme.surface,
        scheme.onSurface,
        scheme.surfaceContainer,
        for (final tone in GlyphTone.values) scheme.glyphFills.of(tone).$1,
      ]) {
        expect(role.r, closeTo(role.g, 1 / 255));
        expect(role.g, closeTo(role.b, 1 / 255));
      }
      expect(scheme.surface, isNot(scheme.surfaceContainer));
      for (final (foreground, background) in [
        (scheme.onSurface, scheme.surface),
        (scheme.onPrimary, scheme.primary),
        (scheme.onPrimaryContainer, scheme.primaryContainer),
      ]) {
        final first = foreground.computeLuminance();
        final second = background.computeLuminance();
        final ratio = (max(first, second) + 0.05) / (min(first, second) + 0.05);
        expect(ratio, greaterThanOrEqualTo(4.5));
      }
      expect(scheme.successFill, isNot(scheme.warningFill));
      expect(scheme.errorFill, isNot(scheme.warningFill));
    }
  });
}
