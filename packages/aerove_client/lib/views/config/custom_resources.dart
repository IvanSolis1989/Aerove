import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/config/filters.dart';
import 'package:fl_clash/views/config/icon_sets.dart';
import 'package:fl_clash/views/config/providers.dart';
import 'package:fl_clash/views/config/rules.dart';
import 'package:fl_clash/views/config/scripts.dart';
import 'package:fl_clash/views/profiles/custom/custom_proxies.dart';
import 'package:material_ui/material_ui.dart';

class CustomResourcesView extends StatelessWidget {
  const CustomResourcesView({super.key, this.includeBasics = false});

  final bool includeBasics;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final items = [
      ListItem.open(
        title: GlassText(appLocalizations.proxies),
        leading: const GlyphIcon(AppGlyphs.proxies),
        widget: const CustomProxiesView(),
      ),
      ListItem.open(
        title: GlassText(appLocalizations.ruleProviders),
        leading: const GlyphIcon(AppGlyphs.resources),
        widget: const ClashProvidersView(),
      ),
      ListItem.open(
        title: GlassText(appLocalizations.filters),
        leading: const GlyphIcon(AppGlyphs.filter),
        widget: const FiltersView(),
      ),
      ListItem.open(
        title: GlassText(appLocalizations.iconSets),
        leading: const GlyphIcon(AppGlyphs.photos),
        widget: const IconSetsView(),
      ),
    ];
    return BaseScaffold(
      title: includeBasics
          ? appLocalizations.profileResources
          : appLocalizations.customProfileResources,
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
          top: context.contentTopPadding,
          bottom: 16 + context.bottomInset,
        ),
        children: [
          if (includeBasics)
            generateSection(
              title: appLocalizations.resourcesBasic,
              items: [
                ListItem.open(
                  title: GlassText(appLocalizations.addedRules),
                  leading: const GlyphIcon(AppGlyphs.rules),
                  widget: const AddedRulesView(),
                ),
                ListItem.open(
                  title: GlassText(appLocalizations.script),
                  leading: const GlyphIcon(AppGlyphs.code),
                  widget: const ScriptsView(),
                ),
              ],
            ),
          generateSection(
            title: includeBasics ? appLocalizations.resourcesAdvanced : null,
            items: items,
          ),
        ],
      ),
    );
  }
}
