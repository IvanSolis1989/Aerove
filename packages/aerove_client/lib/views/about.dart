import 'package:fl_clash/common/candidate_build_identity.dart';
import 'package:flutter/services.dart';
import 'package:fl_clash/common/product_core_copy.dart';
import 'package:fl_clash/product.dart';

import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AboutView extends ConsumerWidget {
  const AboutView({super.key, this.product});

  final ProductSpec? product;

  Future<void> _checkUpdate(BuildContext context, WidgetRef ref) async {
    if (ref.read(loadingProvider(LoadingTag.checkUpdate))) return;
    final commonAction = ref.read(commonActionProvider.notifier);
    final result = await globalState.loadingRun(
      () async => (release: await request.checkForUpdate()),
      title: context.appLocalizations.checkUpdate,
      tag: LoadingTag.checkUpdate,
    );
    if (result == null) return;
    unawaited(
      commonAction.checkUpdateResultHandle(data: result.release, isUser: true),
    );
  }

  Widget _buildLeading(BuildContext context, Glyph glyph) {
    if (ListLeadingStyle.maybeOf(context)?.toneOf != null) {
      return GlyphIcon(glyph);
    }
    return _LinkBadge(glyph: glyph);
  }

  Widget _buildLinkItem(
    BuildContext context, {
    required Glyph glyph,
    required String title,
    required String url,
    required String label,
  }) {
    return ListItem(
      leading: _buildLeading(context, glyph),
      title: GlassText(title),
      subtitle: GlassText(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const GlyphIcon(AppGlyphs.openExternal),
      onTap: () {
        dialogs.openUrl(url);
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final isLoading = ref.watch(loadingProvider(LoadingTag.checkUpdate));
    final product = this.product ?? ClientProduct.current;
    final coreSource = Uri.parse(product.coreSourceUrl);
    return CommonScaffold(
      isLoading: isLoading,
      title: appLocalizations.about,
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
          top: context.contentTopPadding,
          bottom: 32 + context.bottomInset,
        ),
        children: [
          _AboutHero(
            product: product,
            isCheckingUpdate: isLoading,
            onCheckUpdate: () {
              _checkUpdate(context, ref);
            },
            onEnterDeveloperMode: () {
              ref
                  .read(appSettingProvider.notifier)
                  .update((state) => state.copyWith(developerMode: true));
              context.showNotifier(
                appLocalizations.developerModeEnableTip,
                level: MessageLevel.success,
              );
            },
          ),
          const SizedBox(height: 8),
          generateSection(
            title: appLocalizations.update,
            items: [
              ConfigToggleItem(
                leading: _buildLeading(context, AppGlyphs.autoCheckUpdate),
                title: (l) => l.autoCheckUpdate,
                selector: appSettingProvider.select(
                  (state) => state.autoCheckUpdate,
                ),
                onChanged: (ref, value) => ref
                    .read(appSettingProvider.notifier)
                    .update((state) => state.copyWith(autoCheckUpdate: value)),
              ),
            ],
          ),
          generateSection(
            title: appLocalizations.more,
            items: [
              _buildLinkItem(
                context,
                glyph: AppGlyphs.code,
                title: appLocalizations.project,
                url: 'https://github.com/$repository',
                label: 'github.com/$repository',
              ),
              _buildLinkItem(
                context,
                glyph: AppGlyphs.code,
                title: appLocalizations.source,
                url:
                    'https://github.com/IvanSolis1989/Aerove/blob/main/docs/development/upstreams.md#开源来源与鸣谢',
                label: 'docs/development/upstreams.md',
              ),
              _buildLinkItem(
                context,
                glyph: AppGlyphs.cpu,
                title: appLocalizations.core,
                url: product.coreSourceUrl,
                label: coreSource.host + coreSource.path,
              ),
              _buildLinkItem(
                context,
                glyph: AppGlyphs.send,
                title: appLocalizations.aboutTelegramChannel,
                url: 'https://t.me/IvanSolis89',
                label: 't.me/IvanSolis89',
              ),
              _buildLinkItem(
                context,
                glyph: AppGlyphs.send,
                title: appLocalizations.aboutTelegramGroup,
                url: 'https://t.me/Olympus_Habitue',
                label: 't.me/Olympus_Habitue',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AboutHero extends StatelessWidget {
  final ProductSpec product;
  final bool isCheckingUpdate;
  final VoidCallback onCheckUpdate;
  final VoidCallback onEnterDeveloperMode;

  const _AboutHero({
    required this.product,
    required this.isCheckingUpdate,
    required this.onCheckUpdate,
    required this.onEnterDeveloperMode,
  });

  static const _logoSize = 96.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    final resources = product.resources;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Column(
        children: [
          _DeveloperModeDetector(
            onEnterDeveloperMode: onEnterDeveloperMode,
            child: ClipRSuperellipse(
              borderRadius: AppRadius.all(AppCorner.fit(_logoSize)),
              child: ColoredBox(
                color: Color(resources.iconBackgroundColor),
                child: Image.asset(
                  resources.iconAsset,
                  width: _logoSize,
                  height: _logoSize,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          GlassText(
            product.displayName,
            style: AppTextStyle.title2.of(context, emphasized: true),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              _Pill(
                label: 'v${globalState.packageInfo.version}',
                color: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
              ),
              _Pill(
                label: 'GPL-3.0',
                color: LiquidGlassScope.surfaceColorOf(
                  context,
                  context.raisedSurfaceLevel.colorOf(colorScheme),
                ),
                foregroundColor: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
          if (product.id == 'aerove-lite') const CandidateIdentityPanel(),
          const SizedBox(height: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: GlassText(
              productCoreCopy(
                product.expectedCoreId,
                appLocalizations,
              ).description,
              textAlign: TextAlign.center,
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant, height: 1.5),
            ),
          ),
          const SizedBox(height: 12),
          GlassText(
            appLocalizations.aboutUsageNotice,
            textAlign: TextAlign.center,
            style: AppTextStyle.caption1.of(context),
          ),
          const SizedBox(height: 20),
          TonalButton(
            size: TonalButtonSize.bar,
            glyph: AppGlyphs.sync,
            label: appLocalizations.checkUpdate,
            onPressed: isCheckingUpdate ? null : onCheckUpdate,
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final Color color;
  final Color foregroundColor;

  const _Pill({
    required this.label,
    required this.color,
    required this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(color: color, shape: AppShape.full),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: GlassText(
          label,
          style: AppTextStyle.caption1
              .of(context, emphasized: true)
              .copyWith(color: foregroundColor),
        ),
      ),
    );
  }
}

class _LinkBadge extends StatelessWidget {
  final Glyph glyph;

  const _LinkBadge({required this.glyph});

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: LiquidGlassScope.surfaceColorOf(
          context,
          context.raisedSurfaceLevel.colorOf(colorScheme),
        ),
        shape: AppShape.md,
      ),
      child: SizedBox.square(
        dimension: 40,
        child: Center(
          child: GlyphIcon(
            glyph,
            size: 20,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _DeveloperModeDetector extends StatefulWidget {
  final Widget child;
  final VoidCallback onEnterDeveloperMode;

  const _DeveloperModeDetector({
    required this.child,
    required this.onEnterDeveloperMode,
  });

  @override
  State<_DeveloperModeDetector> createState() => _DeveloperModeDetectorState();
}

class _DeveloperModeDetectorState extends State<_DeveloperModeDetector> {
  int _counter = 0;
  Timer? _timer;

  void _handleTap() {
    _counter++;
    if (_counter >= 5) {
      widget.onEnterDeveloperMode();
      _resetCounter();
    } else {
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 1), _resetCounter);
    }
  }

  void _resetCounter() {
    _counter = 0;
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(onTap: _handleTap, child: widget.child);
  }
}

class CandidateIdentityPanel extends StatefulWidget {
  const CandidateIdentityPanel({super.key});

  @override
  State<CandidateIdentityPanel> createState() => CandidateIdentityPanelState();
}

class CandidateIdentityPanelState extends State<CandidateIdentityPanel> {
  late final Future<CandidateBuildIdentity?> _identity =
      CandidateBuildIdentity.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<CandidateBuildIdentity?>(
    future: _identity,
    builder: (context, snapshot) {
      final identity = snapshot.data;
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          children: [
            SelectableText(
              '${context.appLocalizations.preview} · '
              '${identity?.label ?? context.appLocalizations.unknown}',
              contextMenuBuilder: glassEditableTextContextMenu,
              magnifierConfiguration: glassTextMagnifierConfiguration,
              textAlign: TextAlign.center,
              style: AppTextStyle.caption1.of(context),
            ),
            if (identity != null)
              TonalButton(
                size: TonalButtonSize.compact,
                label: context.appLocalizations.copy,
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: identity.details)),
              ),
          ],
        ),
      );
    },
  );
}
