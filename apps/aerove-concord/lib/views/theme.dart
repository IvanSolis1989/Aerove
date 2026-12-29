import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/providers/config.dart';
import 'package:aerove_concord/providers/state.dart';
import 'package:aerove_concord/ui/aurora_wallpaper.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'aurora_settings.dart';
import 'font_family.dart';
import 'theme_color.dart';
import 'theme_preview.dart';
import 'theme_text_scale.dart';

class ThemeView extends ConsumerWidget {
  const ThemeView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final auroraEnabled = ref.watch(
      themeSettingProvider.select((state) => state.auroraEnabled),
    );
    return BaseScaffold(
      title: appLocalizations.theme,
      body: ListView(
        padding: EdgeInsets.only(
          top: context.appBarInset,
          bottom: 32 + context.bottomInset,
        ),
        children: [
          const ThemeLivePreview(),
          const SizedBox(height: infoSectionSpacing),
          const _LiquidGlassItem(),
          const SizedBox(height: infoSectionSpacing),
          const _WallpaperItem(),
          const AuroraSettings(),
          const SizedBox(height: infoSectionSpacing),
          const _ThemeModeItem(),
          const SizedBox(height: infoSectionSpacing),
          const _PureBlackItem(),
          const SizedBox(height: infoSectionSpacing),
          if (!auroraEnabled) ...const [
            ThemePrimaryColorItem(),
            SizedBox(height: infoSectionSpacing),
          ],
          const _NavigationBarItem(),
          const SizedBox(height: infoSectionSpacing),
          const _TabAnimationItem(),
          const SizedBox(height: infoSectionSpacing),
          if (system.isMacOS || system.isWindows) ...const [
            _SidebarBlurItem(),
            SizedBox(height: infoSectionSpacing),
          ],
          const _FilledPrefixIconsItem(),
          const SizedBox(height: infoSectionSpacing),
          const _FontFamilyItem(),
          const SizedBox(height: infoSectionSpacing),
          const ThemeTextScaleItem(),
        ],
      ),
    );
  }
}

class _ThemeModeItem extends ConsumerWidget {
  const _ThemeModeItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final theme = ref.watch(themeSettingProvider);
    final themeMode = theme.themeMode;
    final floatingBar = ref.watch(themeFloatingBarProvider);
    final material = ref.watch(themeMaterialProvider);
    final light = MiniScreen(
      colorScheme: ref.watch(genColorSchemeProvider(Brightness.light)),
      floatingBar: floatingBar,
      material: material,
      wallpaper: auroraThemePreview(context, theme, Brightness.light),
    );
    final dark = MiniScreen(
      colorScheme: ref
          .watch(genColorSchemeProvider(Brightness.dark))
          .toPureBlack(
            theme.auroraEnabled &&
                theme.pureBlack &&
                MediaQuery.highContrastOf(context),
          ),
      floatingBar: floatingBar,
      material: material,
      wallpaper: auroraThemePreview(context, theme, Brightness.dark),
    );
    return PreviewChoiceGroup<ThemeMode>(
      info: Info(label: appLocalizations.themeMode, glyph: AppGlyphs.sun),
      value: themeMode,
      choices: [
        PreviewChoice(
          value: ThemeMode.system,
          label: appLocalizations.auto,
          pictogram: MiniScreenThumb(
            screen: MiniSplitScreen(light: light, dark: dark),
          ),
        ),
        PreviewChoice(
          value: ThemeMode.light,
          label: appLocalizations.light,
          pictogram: MiniScreenThumb(screen: light),
        ),
        PreviewChoice(
          value: ThemeMode.dark,
          label: appLocalizations.dark,
          pictogram: MiniScreenThumb(screen: dark),
        ),
      ],
      onChanged: (value) {
        ref
            .read(themeSettingProvider.notifier)
            .update((state) => state.copyWith(themeMode: value));
      },
    );
  }
}

class _PureBlackItem extends ConsumerWidget {
  const _PureBlackItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final theme = ref.watch(themeSettingProvider);
    final pureBlack = theme.pureBlack;
    final floatingBar = ref.watch(themeFloatingBarProvider);
    final material = ref.watch(themeMaterialProvider);
    Widget preview(bool pureBlack) => MiniScreenThumb(
      screen: MiniScreen(
        colorScheme: ref
            .watch(
              genColorSchemeProvider(Brightness.dark, pureBlack: pureBlack),
            )
            .toPureBlack(
              theme.auroraEnabled &&
                  pureBlack &&
                  MediaQuery.highContrastOf(context),
            ),
        floatingBar: floatingBar,
        material: material,
        wallpaper: auroraThemePreview(
          context,
          theme,
          Brightness.dark,
          pureBlack: pureBlack,
        ),
      ),
    );
    return PreviewChoiceGroup<bool>(
      info: Info(
        label: appLocalizations.pureBlackMode,
        glyph: AppGlyphs.pureBlack,
      ),
      value: pureBlack,
      choices: [
        PreviewChoice(
          value: false,
          label: appLocalizations.standard,
          pictogram: preview(false),
        ),
        PreviewChoice(
          value: true,
          label: appLocalizations.pureBlack,
          pictogram: preview(true),
        ),
      ],
      onChanged: (value) {
        ref
            .read(themeSettingProvider.notifier)
            .update((state) => state.copyWith(pureBlack: value));
      },
    );
  }
}

class _NavigationBarItem extends ConsumerWidget {
  const _NavigationBarItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final floatingBar = ref.watch(themeFloatingBarProvider);
    final material = ref.watch(themeMaterialProvider);
    final colorScheme = context.colorScheme;
    final theme = ref.watch(themeSettingProvider);
    final wallpaper = auroraThemePreview(
      context,
      theme,
      colorScheme.brightness,
    );
    return PreviewChoiceGroup<bool>(
      info: Info(
        label: appLocalizations.navigationBarStyle,
        glyph: AppGlyphs.appsList,
      ),
      value: floatingBar,
      choices: [
        PreviewChoice(
          value: true,
          label: appLocalizations.floating,
          pictogram: MiniScreenThumb(
            screen: MiniScreen(
              colorScheme: colorScheme,
              floatingBar: true,
              material: material,
              wallpaper: wallpaper,
            ),
          ),
        ),
        PreviewChoice(
          value: false,
          label: appLocalizations.docked,
          pictogram: MiniScreenThumb(
            screen: MiniScreen(
              colorScheme: colorScheme,
              floatingBar: false,
              material: material,
              wallpaper: wallpaper,
            ),
          ),
        ),
      ],
      onChanged: (value) {
        ref
            .read(appSettingProvider.notifier)
            .update((state) => state.copyWith(floatingNavigationBar: value));
      },
    );
  }
}

class _TabAnimationItem extends ConsumerWidget {
  const _TabAnimationItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final tabAnimation = ref.watch(
      appSettingProvider.select((state) => state.tabAnimation),
    );
    final floatingBar = ref.watch(themeFloatingBarProvider);
    final material = ref.watch(themeMaterialProvider);
    final colorScheme = context.colorScheme;
    final theme = ref.watch(themeSettingProvider);
    final wallpaper = auroraThemePreview(
      context,
      theme,
      colorScheme.brightness,
    );
    Widget switching(TabAnimation tabAnimation) => MiniScreenThumb(
      screen: MiniScreen(
        colorScheme: colorScheme,
        floatingBar: floatingBar,
        material: material,
        wallpaper: wallpaper,
        selected: 1,
        previous: 0,
        progress: 0.55,
        tabAnimation: tabAnimation,
      ),
    );
    return PreviewChoiceGroup<TabAnimation>(
      info: Info(label: appLocalizations.tabAnimation, glyph: AppGlyphs.motion),
      value: tabAnimation,
      choices: [
        PreviewChoice(
          value: TabAnimation.slide,
          label: appLocalizations.slide,
          pictogram: switching(TabAnimation.slide),
        ),
        PreviewChoice(
          value: TabAnimation.fade,
          label: appLocalizations.fade,
          pictogram: switching(TabAnimation.fade),
        ),
      ],
      onChanged: (value) {
        ref
            .read(appSettingProvider.notifier)
            .update((state) => state.copyWith(tabAnimation: value));
      },
    );
  }
}

class _LiquidGlassItem extends ConsumerWidget {
  const _LiquidGlassItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final theme = ref.watch(themeSettingProvider);
    final colorScheme = context.colorScheme;
    final wallpaper = auroraThemePreview(
      context,
      theme,
      colorScheme.brightness,
    );
    final clearPreviewFallsBack =
        effectiveSurfaceMaterial(
          LiquidGlassMode.ultra,
          highContrast: MediaQuery.highContrastOf(context),
        ) ==
        LiquidGlassMode.standard;
    Widget preview(LiquidGlassMode material) => MiniScreenThumb(
      screen: MiniScreen(
        colorScheme: colorScheme,
        floatingBar: true,
        material: material,
        wallpaper: wallpaper,
        selected: 1,
      ),
    );
    return PreviewChoiceGroup<LiquidGlassMode>(
      info: Info(
        label: appLocalizations.surfaceMaterial,
        glyph: AppGlyphs.liquidGlass,
      ),
      value: theme.liquidGlass,
      choices: [
        PreviewChoice(
          value: LiquidGlassMode.none,
          label: appLocalizations.liquidGlassModeNone,
          pictogram: preview(LiquidGlassMode.none),
        ),
        PreviewChoice(
          value: LiquidGlassMode.standard,
          label: appLocalizations.liquidGlassModeStandard,
          pictogram: preview(LiquidGlassMode.standard),
        ),
        PreviewChoice(
          value: LiquidGlassMode.ultra,
          label: appLocalizations.liquidGlassModeUltra,
          subtitle: clearPreviewFallsBack
              ? appLocalizations.liquidGlassModeUltraFallback
              : null,
          pictogram: preview(LiquidGlassMode.ultra),
        ),
      ],
      onChanged: (value) {
        ref
            .read(themeSettingProvider.notifier)
            .update((state) => state.copyWith(liquidGlass: value));
      },
    );
  }
}

class _WallpaperItem extends ConsumerWidget {
  const _WallpaperItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.appLocalizations;
    final theme = ref.watch(themeSettingProvider);
    final colors = context.colorScheme;
    Widget thumbnail(bool aurora) => SizedBox(
      width: 42,
      height: 30,
      child: ClipRSuperellipse(
        borderRadius: AppRadius.sm,
        child: aurora
            ? SeededAuroraWallpaper(
                colors: [for (final color in theme.auroraColors) Color(color)],
                seed: theme.auroraSeed,
                brightness: colors.brightness,
                pureBlack: theme.pureBlack,
              )
            : ColoredBox(color: SurfaceLevel.page.colorOf(colors)),
      ),
    );
    return PreviewChoiceGroup<bool>(
      info: Info(label: strings.wallpaper, glyph: AppGlyphs.sparkle),
      value: theme.auroraEnabled,
      choices: [
        PreviewChoice(
          value: false,
          label: strings.classicWallpaper,
          pictogram: thumbnail(false),
        ),
        PreviewChoice(
          value: true,
          label: strings.auroraWallpaper,
          pictogram: thumbnail(true),
        ),
      ],
      onChanged: (aurora) => ref
          .read(themeSettingProvider.notifier)
          .update((theme) => theme.copyWith(auroraEnabled: aurora)),
    );
  }
}

class _SidebarBlurItem extends StatelessWidget {
  const _SidebarBlurItem();

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InfoHeader(
          info: Info(label: appLocalizations.sidebar, glyph: AppGlyphs.blur),
        ),
        Padding(
          padding: context.listInsets.page(top: infoSectionContentGap),
          child: generateGroup([
            ConfigToggleItem(
              title: (l) => l.backgroundBlur,
              selector: themeSettingProvider.select(
                (state) => state.sidebarBlur,
              ),
              onChanged: (ref, value) => ref
                  .read(themeSettingProvider.notifier)
                  .update((state) => state.copyWith(sidebarBlur: value)),
            ),
          ]),
        ),
      ],
    );
  }
}

class _FilledPrefixIconsItem extends StatelessWidget {
  const _FilledPrefixIconsItem();

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InfoHeader(
          info: Info(
            label: appLocalizations.listIcons,
            glyph: AppGlyphs.iconTile,
          ),
        ),
        Padding(
          padding: context.listInsets.page(top: infoSectionContentGap),
          child: generateGroup([
            ConfigToggleItem(
              title: (l) => l.filledIcons,
              selector: themeSettingProvider.select(
                (state) => state.filledPrefixIcons,
              ),
              onChanged: (ref, value) => ref
                  .read(themeSettingProvider.notifier)
                  .update((state) => state.copyWith(filledPrefixIcons: value)),
            ),
          ]),
        ),
      ],
    );
  }
}

class _FontFamilyItem extends ConsumerWidget {
  const _FontFamilyItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final fontFamily = ref.watch(
      themeSettingProvider.select((state) => state.fontFamily),
    );
    final preview = Padding(
      padding: ListItem.chevronPaddingOf(
        context,
      ).copyWith(top: listRowVerticalPadding, bottom: listRowVerticalPadding),
      child: Row(
        spacing: 12,
        children: [
          GlassText(
            'Aa',
            style: AppTextStyle.headline
                .of(context)
                .copyWith(fontFamily: fontFamily),
          ),
          Expanded(
            child: GlassText(
              fontFamily ?? appLocalizations.defaultText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(
                    fontFamily: fontFamily,
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
          GlyphIcon(
            AppGlyphs.chevronForward,
            color: colorScheme.onSurfaceVariant,
          ),
        ],
      ),
    );
    Widget card(VoidCallback onTap) =>
        Card(shape: AppShape.lg, onPressed: onTap, child: preview);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InfoHeader(
          info: Info(label: appLocalizations.fontFamily, glyph: AppGlyphs.font),
        ),
        Padding(
          padding: context.listInsets.page(top: infoSectionContentGap),
          child: context.isMobileView
              ? OpenContainer<void>(
                  closedShape: AppShape.lg,
                  closedBuilder: (_, open) => card(open),
                  openBuilder: (_, _) => const FontFamilyView(),
                )
              : card(
                  () => showNestedSheet<void>(
                    context,
                    builder: (_) => const FontFamilyView(),
                  ),
                ),
        ),
      ],
    );
  }
}
