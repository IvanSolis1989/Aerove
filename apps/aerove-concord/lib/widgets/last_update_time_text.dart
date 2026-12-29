import 'package:aerove_concord/common/common.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' show GlassText;

import 'active_polling.dart';

class LastUpdateTimeText extends StatelessWidget {
  final DateTime? lastUpdateDate;
  final TextStyle? style;
  final bool compact;

  const LastUpdateTimeText({
    super.key,
    required this.lastUpdateDate,
    this.style,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    if (lastUpdateDate == null) {
      return Text('', style: style);
    }
    return TickBuilder(
      duration: const Duration(minutes: 1),
      builder: (context, _) {
        return GlassText(
          lastUpdateDate!.getLastUpdateTimeDesc(context, compact: compact),
          style: style,
        );
      },
    );
  }
}
