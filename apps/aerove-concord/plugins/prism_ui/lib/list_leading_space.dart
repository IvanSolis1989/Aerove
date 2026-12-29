import 'package:flutter/widgets.dart';
import 'package:prism_ui/metrics.dart';

/// [ink] is the leading's invisible margin per side. [titleGap] starts at its visible edge.
class ListLeadingFit {
  const ListLeadingFit.ink(this.ink) : titleGap = listLeadingTitleGap;

  const ListLeadingFit.lineIcon(this.ink) : titleGap = 14;

  const ListLeadingFit.badge() : ink = 0, titleGap = listBadgeTitleGap;

  final double ink;
  final double titleGap;
}

/// Pass this directly to the row so it aligns the visible edge with the inset.
/// A wrapper uses the default gap and is treated as visible edge to edge.
abstract interface class ListLeadingSpace {
  /// Logical pixels under the row's [IconTheme].
  ListLeadingFit leadingFitIn(BuildContext context);
}

const ListLeadingFit listLeadingSolid = ListLeadingFit.ink(0);

ListLeadingFit listLeadingFitOf(Widget? widget, BuildContext context) =>
    switch (widget) {
      final ListLeadingSpace space => space.leadingFitIn(context),
      _ => listLeadingSolid,
    };
