import 'dart:math';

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
  final _confetti = ConfettiController(duration: const Duration(seconds: 3));

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _confetti.stop();
    } else if (!_started) {
      _started = true;
      _confetti.play();
    }
  }

  @override
  void dispose() {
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
      numberOfParticles: 5,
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
                        width: 168,
                        height: 168,
                        repeat: false,
                        errorBuilder: (_, _, _) => Icon(
                          Icons.check_circle_rounded,
                          size: 96,
                          color: colors.successFg,
                        ),
                      ),
                    const SizedBox(height: 8),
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
