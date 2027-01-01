import 'package:flutter/material.dart';

import '../theme/hop_theme.dart';

/// 状态圆点：连接中/已连接时呼吸，系统开启减少动态效果时静止。
class StatusDot extends StatefulWidget {
  const StatusDot({super.key, required this.state, this.size = 14});

  final HopConnectionState state;
  final double size;

  @override
  State<StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<StatusDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: HopMotion.connectionGlow,
  );

  bool get _shouldBreathe =>
      widget.state == HopConnectionState.connecting ||
      widget.state == HopConnectionState.connected;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(StatusDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_shouldBreathe && !reduceMotion) {
      if (!_controller.isAnimating) _controller.repeat(reverse: true);
    } else {
      _controller.stop();
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final alpha = 0.45 + 0.55 * _controller.value;
        return Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color:
                (widget.state == HopConnectionState.connected
                        ? Theme.of(context).colorScheme.primary
                        : widget.state.color)
                    .withValues(alpha: alpha),
          ),
        );
      },
    );
  }
}
