import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import '../theme/app_colors.dart';
import '../utils/formatters.dart';

/// Full-screen celebration: Lottie check mark + streamers falling from the top.
class PaymentSuccess extends StatefulWidget {
  final int amount;
  final String? method; // 'qr' | 'cash'
  final VoidCallback onDone;
  const PaymentSuccess({
    super.key,
    required this.amount,
    required this.method,
    required this.onDone,
  });

  @override
  State<PaymentSuccess> createState() => _PaymentSuccessState();
}

class _PaymentSuccessState extends State<PaymentSuccess> {
  final _confetti = ConfettiController(
    duration: const Duration(milliseconds: 1700),
  );

  final _player = AudioPlayer();
  late final Future<bool> _ready;
  Timer? _chime;
  bool _started = false;
  int _replay = 0;

  @override
  void initState() {
    super.initState();
    _ready = _prepareSound();
  }

  Future<bool> _prepareSound() async {
    try {
      await _player.setReleaseMode(ReleaseMode.stop);
      if (!mounted) return false;
      await _player.setSource(AssetSource('audio/payment_confirmed.wav'));
      return true;
    } catch (error) {
      debugPrint('Payment sound unavailable: $error');
      return false;
    }
  }

  Future<void> _playSound() async {
    final replay = _replay;
    if (!await _ready ||
        !mounted ||
        replay != _replay ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    try {
      await _player.resume();
    } catch (error) {
      debugPrint('Payment sound failed: $error');
    }
  }

  void _syncSound(LottieComposition composition) {
    _chime?.cancel();
    // The second note lands on frame 86, when the check completes.
    _chime = Timer(
      composition.duration * (86 / 180) - const Duration(milliseconds: 300),
      _playSound,
    );
  }

  Future<void> _releaseSound() async {
    try {
      await _player.dispose();
    } catch (error) {
      debugPrint('Payment sound cleanup failed: $error');
    }
  }

  void _playAgain() {
    _chime?.cancel();
    if (_player.state == PlayerState.playing) unawaited(_player.stop());
    _confetti.stop();
    setState(() => _replay++);
    _confetti.play();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _chime = Timer(Duration.zero, _playSound);
    } else {
      _confetti.play();
    }
  }

  @override
  void dispose() {
    _chime?.cancel();
    unawaited(_releaseSound());
    _confetti.dispose();
    super.dispose();
  }

  /// Long thin strips = streamers ("băng rôn") rather than square confetti.
  Widget _emitter(Alignment at, double direction) => Align(
    alignment: at,
    child: ConfettiWidget(
      confettiController: _confetti,
      blastDirection: direction,
      blastDirectionality: BlastDirectionality.directional,
      emissionFrequency: 0.06,
      numberOfParticles: 3,
      maxBlastForce: 18,
      minBlastForce: 6,
      gravity: 0.25,
      particleDrag: 0.04,
      minimumSize: const Size(3, 9),
      maximumSize: const Size(6, 18),
      colors: const [
        AppColors.primary,
        AppColors.secondary,
        Color(0xFF4DDDC2),
        Color(0xFFF7BE51),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (reduceMotion)
                      Icon(
                        Icons.check_circle_rounded,
                        size: 96,
                        color: colors.successFg,
                      )
                    else
                      Lottie.asset(
                        'assets/animations/payment_success.json',
                        key: ValueKey(_replay),
                        width: 272,
                        height: 272,
                        repeat: false,
                        onLoaded: _syncSound,
                        errorBuilder: (_, _, _) => Icon(
                          Icons.check_circle_rounded,
                          size: 96,
                          color: colors.successFg,
                        ),
                      ),
                    Semantics(
                      liveRegion: true,
                      header: true,
                      child: Text(
                        'Thanh toán thành công',
                        textAlign: TextAlign.center,
                        style: t.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      formatVnd(widget.amount),
                      style: t.headlineMedium?.copyWith(
                        color: colors.successFg,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (widget.method != null)
                      Text(
                        widget.method == 'qr'
                            ? 'Chuyển khoản VietQR'
                            : 'Tiền mặt',
                        style: t.bodyLarge?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    const SizedBox(height: 32),
                    SizedBox(
                      width: 280,
                      child: FilledButton(
                        onPressed: widget.onDone,
                        child: const Text('Hoàn tất'),
                      ),
                    ),
                    if (!reduceMotion) ...[
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _playAgain,
                        icon: const Icon(Icons.replay_rounded, size: 19),
                        label: const Text('Xem lại hiệu ứng'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (!reduceMotion)
              IgnorePointer(
                child: Stack(
                  children: [
                    _emitter(Alignment.topCenter, pi / 2),
                    _emitter(Alignment.topLeft, pi / 3),
                    _emitter(Alignment.topRight, 2 * pi / 3),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
