part of 'flow.dart';

const _roomWait = Duration(milliseconds: 260);
const _presenceDuration = Duration(milliseconds: 200);
const _collapseDuration = Duration(milliseconds: 250);
const _appearScale = 0.92;

/// The row of a card just added closes in place and its slot takes no tap
/// until it has, so the row below that moves up under the finger is not
/// pressed by a second tap meant for the one that went.
class _Collapse extends StatelessWidget {
  const _Collapse({
    super.key,
    required this.collapsing,
    required this.vertical,
    required this.onCollapsed,
    required this.child,
  });

  final bool collapsing;
  final bool vertical;
  final VoidCallback onCollapsed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: collapsing ? 0 : 1),
      duration: context.motionDuration(_collapseDuration),
      curve: Curves.easeOutCubic,
      onEnd: collapsing ? onCollapsed : null,
      builder: (_, open, child) => vertical
          ? ClipRect(
              clipBehavior: open == 1 ? Clip.none : Clip.hardEdge,
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: open,
                child: child,
              ),
            )
          : Transform.scale(scale: open, child: child),
      child: child,
    );
  }
}

class _Presence extends StatelessWidget {
  const _Presence({
    required this.held,
    required this.entering,
    required this.leaving,
    required this.shape,
    required this.onSettled,
    required this.child,
  });

  final bool held;
  final bool entering;
  final bool leaving;
  final ShapeBorder? shape;
  final VoidCallback onSettled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final waitsForRoom = entering && !leaving;
    final whole = waitsForRoom
        ? _roomWait + _presenceDuration
        : _presenceDuration;
    return IgnorePointer(
      ignoring: leaving,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: entering ? 0 : 1, end: leaving ? 0 : 1),
        duration: context.motionDuration(whole),
        curve: waitsForRoom
            ? Interval(
                _roomWait.inMicroseconds / whole.inMicroseconds,
                1,
                curve: Curves.easeOutCubic,
              )
            : Curves.easeOutCubic,
        onEnd: onSettled,
        builder: (_, presence, child) => Opacity(
          opacity: presence,
          child: Transform.scale(
            scale: lerpDouble(_appearScale, 1, presence),
            child: child,
          ),
        ),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: held ? 1 : 0),
          duration: context.motionDuration(_liftDuration),
          curve: Curves.easeOut,
          builder: (_, lift, child) =>
              DashboardEditLift(lift: lift, shape: shape, child: child!),
          child: child,
        ),
      ),
    );
  }
}
