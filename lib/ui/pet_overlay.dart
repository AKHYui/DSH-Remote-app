/// Floating "大肥鱼" companion pet overlay, ported from `PC2005-cloud/dsh-pet`.
///
/// Mirrors the original trigger rules rather than blindly cycling animations:
///   * Default state: `idle` breathing loop.
///   * Event-driven work linkage: `waiting` (pending approval) -> `thinking`/`busy`
///     (agent running) -> one-shot `success`/`error` on turn completion -> `idle`.
///   * Tap: plays one random reaction from `clicks` (never repeating the last one)
///     for a single cycle, then settles back to `idle` / active work state.
///   * Drag: switches to `drag` (suspended pose) with subtle tilt following
///     horizontal velocity, glides to a clamped stop on release, then settles.
///   * Low-frequency idle spice: every 28-45s of uninterrupted idle, plays one
///     random leisure action once, then returns to `idle`.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

enum _PetMood {
  idle('assets/pet/idle.webp'),
  drag('assets/pet/drag.webp'),
  clickHappy('assets/pet/click_happy.webp'),
  clickShy('assets/pet/click_shy.webp'),
  clickWave('assets/pet/click_wave.webp'),
  workThinking('assets/pet/work_thinking.webp'),
  workBusy('assets/pet/work_busy.webp'),
  workWaiting('assets/pet/work_waiting.webp'),
  workSuccess('assets/pet/work_success.webp'),
  workError('assets/pet/work_error.webp'),
  actHum('assets/pet/act_hum.webp'),
  actCube('assets/pet/act_cube.webp'),
  actRice('assets/pet/act_rice.webp');

  const _PetMood(this.asset);
  final String asset;
}

class PetOverlay extends StatefulWidget {
  const PetOverlay({
    super.key,
    required this.enabled,
    required this.size,
    required this.sessionRunning,
    required this.hasPendingApproval,
    required this.hasError,
  });

  final bool enabled;
  final double size;
  final bool sessionRunning;
  final bool hasPendingApproval;
  final bool hasError;

  @override
  State<PetOverlay> createState() => _PetOverlayState();
}

class _PetOverlayState extends State<PetOverlay> with SingleTickerProviderStateMixin {
  static const List<_PetMood> _clickPool = [
    _PetMood.clickHappy,
    _PetMood.clickShy,
    _PetMood.clickWave,
  ];
  static const List<_PetMood> _idleActionPool = [
    _PetMood.actHum,
    _PetMood.actCube,
    _PetMood.actRice,
  ];

  final math.Random _rng = math.Random();

  Offset? _position; // top-left within parent Stack; null = default bottom-right
  bool _dragging = false;
  double _tiltRad = 0;

  _PetMood _mood = _PetMood.idle;
  _PetMood? _lastClick;
  _PetMood? _lastIdleAction;
  bool _oneShotActive = false;

  Timer? _oneShotTimer;
  Timer? _idleSpiceTimer;
  late final AnimationController _glideCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  Offset _glideFrom = Offset.zero;
  Offset _glideTo = Offset.zero;

  @override
  void initState() {
    super.initState();
    _glideCtrl.addListener(_onGlideTick);
    _syncStateMachine();
    _scheduleIdleSpice();
  }

  @override
  void didUpdateWidget(covariant PetOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) {
      _oneShotTimer?.cancel();
      _idleSpiceTimer?.cancel();
      _oneShotActive = false;
      return;
    }
    if (!oldWidget.enabled && widget.enabled) {
      _scheduleIdleSpice();
    }

    final finishedTurn = oldWidget.sessionRunning && !widget.sessionRunning;
    if (finishedTurn && !_dragging) {
      _triggerOneShot(
        widget.hasError ? _PetMood.workError : _PetMood.workSuccess,
        const Duration(milliseconds: 5200),
      );
      return;
    }

    if (oldWidget.sessionRunning != widget.sessionRunning ||
        oldWidget.hasPendingApproval != widget.hasPendingApproval ||
        oldWidget.hasError != widget.hasError) {
      _syncStateMachine();
    }
  }

  @override
  void dispose() {
    _oneShotTimer?.cancel();
    _idleSpiceTimer?.cancel();
    _glideCtrl.dispose();
    super.dispose();
  }

  void _onGlideTick() {
    if (!mounted) return;
    final t = Curves.easeOutCubic.transform(_glideCtrl.value);
    setState(() {
      _position = Offset.lerp(_glideFrom, _glideTo, t);
      _tiltRad = _tiltRad * (1 - t);
    });
  }

  _PetMood _baseMoodForState() {
    if (widget.hasPendingApproval) return _PetMood.workWaiting;
    if (widget.sessionRunning) {
      return _rng.nextBool() ? _PetMood.workThinking : _PetMood.workBusy;
    }
    return _PetMood.idle;
  }

  void _syncStateMachine() {
    if (!widget.enabled || _dragging || _oneShotActive) return;
    final next = _baseMoodForState();
    if (_mood != next) {
      setState(() => _mood = next);
    }
  }

  void _triggerOneShot(_PetMood mood, Duration duration) {
    _oneShotTimer?.cancel();
    _oneShotActive = true;
    setState(() => _mood = mood);
    _oneShotTimer = Timer(duration, () {
      if (!mounted) return;
      _oneShotActive = false;
      _syncStateMachine();
    });
  }

  void _scheduleIdleSpice() {
    _idleSpiceTimer?.cancel();
    if (!widget.enabled) return;
    final delaySec = 28 + _rng.nextInt(18); // 28..45s
    _idleSpiceTimer = Timer(Duration(seconds: delaySec), () {
      if (!mounted) return;
      if (widget.enabled &&
          !_dragging &&
          !_oneShotActive &&
          !widget.sessionRunning &&
          !widget.hasPendingApproval) {
        final chosen = _pickWithoutRepeat(_idleActionPool, _lastIdleAction);
        _lastIdleAction = chosen;
        _triggerOneShot(chosen, const Duration(seconds: 9));
      }
      _scheduleIdleSpice();
    });
  }

  _PetMood _pickWithoutRepeat(List<_PetMood> pool, _PetMood? last) {
    if (pool.length <= 1) return pool.first;
    final candidates = pool.where((m) => m != last).toList(growable: false);
    return candidates[_rng.nextInt(candidates.length)];
  }

  void _onTap() {
    if (_dragging) return;
    final chosen = _pickWithoutRepeat(_clickPool, _lastClick);
    _lastClick = chosen;
    _triggerOneShot(chosen, const Duration(milliseconds: 4500));
  }

  Offset _clampPosition(Offset raw, Size area, double width, double height) {
    const pad = 6.0;
    final maxX = math.max(pad, area.width - width - pad);
    final maxY = math.max(pad, area.height - height - pad);
    return Offset(
      raw.dx.clamp(pad, maxX),
      raw.dy.clamp(pad, maxY),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return const SizedBox.shrink();

    final width = widget.size;
    final height = width * 9 / 16;

    return LayoutBuilder(
      builder: (context, constraints) {
        final area = Size(constraints.maxWidth, constraints.maxHeight);
        final defaultPos = Offset(
          math.max(8.0, area.width - width - 12),
          math.max(8.0, area.height - height - 132),
        );
        final current = _clampPosition(_position ?? defaultPos, area, width, height);

        return Stack(
          children: [
            Positioned(
              left: current.dx,
              top: current.dy,
              width: width,
              height: height,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _onTap,
                onPanStart: (_) {
                  _glideCtrl.stop();
                  _oneShotTimer?.cancel();
                  _oneShotActive = false;
                  setState(() {
                    _dragging = true;
                    _position ??= current;
                    _mood = _PetMood.drag;
                  });
                },
                onPanUpdate: (details) {
                  setState(() {
                    final base = _position ?? current;
                    _position = _clampPosition(base + details.delta, area, width, height);
                    _tiltRad = (details.delta.dx * 0.015).clamp(-0.18, 0.18);
                  });
                },
                onPanEnd: (details) {
                  final base = _position ?? current;
                  final velocity = details.velocity.pixelsPerSecond;
                  final target = _clampPosition(
                    base + Offset(velocity.dx * 0.09, velocity.dy * 0.09),
                    area,
                    width,
                    height,
                  );
                  _dragging = false;
                  _glideFrom = base;
                  _glideTo = target;
                  _glideCtrl.forward(from: 0);
                  _syncStateMachine();
                },
                child: Transform.rotate(
                  angle: _tiltRad,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 160),
                    child: Image.asset(
                      _mood.asset,
                      key: ValueKey(_mood.asset),
                      width: width,
                      height: height,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
