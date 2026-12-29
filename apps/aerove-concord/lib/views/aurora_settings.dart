import 'dart:math' as math;

import 'package:aerove_concord/common/aurora_rotation.dart';
import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/providers/config.dart';
import 'package:aerove_concord/ui/aurora_wallpaper.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AuroraSettings extends ConsumerWidget {
  const AuroraSettings({super.key});

  static const _remove = -1;

  Future<void> _edit(BuildContext context, WidgetRef ref, int? index) async {
    final theme = ref.read(themeSettingProvider);
    final oldColors = theme.auroraColors;
    final result = await showNestedSheet<int>(
      context,
      detents: const [0.9],
      builder: (_) => _AuroraColorEditor(
        colors: oldColors,
        seed: theme.auroraSeed,
        pureBlack: theme.pureBlack,
        index: index,
      ),
    );
    if (!context.mounted || result == null) return;
    ref.read(themeSettingProvider.notifier).update((state) {
      if (!state.auroraEnabled || !listEquals(state.auroraColors, oldColors)) {
        return state;
      }
      final colors = [...oldColors];
      if (index == null) {
        colors.add(result);
      } else if (result == _remove) {
        colors.removeAt(index);
      } else {
        colors[index] = result;
      }
      return state.copyWith(auroraColors: colors);
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(themeSettingProvider);
    if (!settings.auroraEnabled) return const SizedBox.shrink();
    final strings = context.appLocalizations;
    return Padding(
      padding: context.listInsets.page(top: infoSectionContentGap),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (var index = 0; index < settings.auroraColors.length; index++)
            IconButton(
              tooltip: strings.auroraEditColor(index + 1),
              onPressed: () => _edit(context, ref, index),
              icon: SizedBox.square(
                dimension: 22,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: Color(settings.auroraColors[index]),
                    shape: AppShape.sm,
                  ),
                ),
              ),
            ),
          if (settings.auroraColors.length < 3)
            IconButton(
              tooltip: strings.add,
              onPressed: () => _edit(context, ref, null),
              icon: const GlyphIcon(AppGlyphs.addCircle),
            ),
          TextButton.icon(
            onPressed: () => ref
                .read(themeSettingProvider.notifier)
                .update((theme) => shuffleAuroraWallpaper(theme)),
            icon: const GlyphIcon(AppGlyphs.shuffle),
            label: GlassText(strings.auroraRegenerate),
          ),
        ],
      ),
    );
  }
}

class _AuroraColorEditor extends StatefulWidget {
  const _AuroraColorEditor({
    required this.colors,
    required this.index,
    required this.seed,
    required this.pureBlack,
  });

  final List<int> colors;
  final int? index;
  final int seed;
  final bool pureBlack;

  @override
  State<_AuroraColorEditor> createState() => _AuroraColorEditorState();
}

class _AuroraColorEditorState extends State<_AuroraColorEditor> {
  late final _color = ValueNotifier(
    Color(widget.index == null ? 0xFFB9CCD1 : widget.colors[widget.index!]),
  );

  @override
  void dispose() {
    _color.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.appLocalizations;
    final insets = MediaQuery.systemGestureInsetsOf(context);
    return Scaffold(
      title: strings.auroraColors,
      iconActions: [
        if (widget.index != null && widget.colors.length > 1)
          IconButtonData(
            glyph: AppGlyphs.delete,
            tooltip: strings.delete,
            onPressed: () => Navigator.of(context).pop(AuroraSettings._remove),
          ),
      ],
      confirmationAction: IconButtonData(
        glyph: AppGlyphs.check,
        tooltip: strings.confirm,
        onPressed: () => Navigator.of(context).pop(_color.value.toARGB32()),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          math.max(context.listInsets.margin, insets.left),
          context.contentTopPadding,
          math.max(context.listInsets.margin, insets.right),
          20 + context.bottomInset,
        ),
        children: [
          ValueListenableBuilder(
            valueListenable: _color,
            builder: (context, color, _) {
              final colors = [for (final color in widget.colors) Color(color)];
              if (widget.index case final index?) {
                colors[index] = color;
              } else {
                colors.add(color);
              }
              return Semantics(
                label: strings.preview,
                image: true,
                child: AspectRatio(
                  aspectRatio: 2.6,
                  child: ClipRSuperellipse(
                    borderRadius: AppRadius.lg,
                    child: SeededAuroraWallpaper(
                      colors: colors,
                      seed: widget.seed,
                      brightness: Theme.of(context).brightness,
                      pureBlack: widget.pureBlack,
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: infoSectionSpacing),
          Palette(controller: _color),
        ],
      ),
    );
  }
}
