import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  testWidgets('changes the popup value immediately with reduced motion', (
    tester,
  ) async {
    Widget value(String text) => MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: PopupValueText(
            text,
            alignment: AlignmentDirectional.centerEnd,
          ),
        ),
      ),
    );

    await tester.pumpWidget(value('short'));
    final popup = find.byType(PopupValueText);
    final oldWidth = tester.getSize(popup).width;

    await tester.pumpWidget(value('a much longer value'));
    expect(tester.takeException(), isNull);
    expect(find.text('short'), findsNothing);
    expect(find.text('a much longer value'), findsOneWidget);
    expect(tester.getSize(popup).width, greaterThan(oldWidth));
  });
}
