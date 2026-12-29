import 'package:aerove_concord/common/app_ports.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/pages/home.dart';
import 'package:aerove_concord/providers/providers.dart';
import 'package:aerove_concord/state.dart';
import 'package:aerove_concord/ui/icons/icons.dart';
import 'package:aerove_concord/views/navigation.dart';
import 'package:aerove_concord/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

void main() {
  setUp(() {
    navigationPort = navigation;
    addTearDown(() => navigationPort = null);
  });

  for (final floating in [false, true]) {
    testWidgets(
      'the last row clears the ${floating ? 'floating' : 'fixed'} bar',
      (tester) async {
        const size = Size(400, 800);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.view.padding = const FakeViewPadding(bottom: 34);
        addTearDown(tester.view.reset);
        final container = ProviderContainer(
          overrides: [
            profilesProvider.overrideWithValue([
              const Profile(id: 1, autoUpdateDuration: Duration.zero),
            ]),
            suspendProvider.overrideWithValue(false),
            navigationItemsStateProvider.overrideWithValue(
              NavigationItemsState(
                value: [
                  NavigationItem(
                    glyph: AppGlyphs.dashboard,
                    label: PageLabel.dashboard,
                    builder: (_) => const Scaffold(
                      title: 'Dashboard',
                      body: _ScrollingPage(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        globalState.container = container;
        container.read(viewSizeProvider.notifier).value = size;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const TestApp(
              includeNavigatorKey: false,
              child: LiquidGlassScope(
                enabled: true,
                quality: LiquidGlassQuality.standard,
                child: HomePage(),
              ),
            ),
          ),
        );
        container
            .read(appSettingProvider.notifier)
            .update((state) => state.copyWith(floatingNavigationBar: floating));
        await tester.pumpAndSettle();

        final page = find.byType(_ScrollingPage);
        final scrollable = find.descendant(
          of: page,
          matching: find.byType(Scrollable),
        );
        final position = tester.state<ScrollableState>(scrollable).position;
        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();

        final bar = find.byType(
          floating ? FloatingNavigationBar : NavigationBar,
        );
        final last = tester.getRect(find.text('Last row'));
        expect(last.bottom, lessThanOrEqualTo(tester.getRect(bar).top));
        expect(tester.takeException(), isNull);
      },
    );
  }
}

class _ScrollingPage extends StatelessWidget {
  const _ScrollingPage();

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.only(bottom: context.bottomInset),
    child: const Column(children: [SizedBox(height: 900), Text('Last row')]),
  );
}
