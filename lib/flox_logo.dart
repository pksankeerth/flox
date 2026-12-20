import 'package:flutter/material.dart';

/// Refined FLOX brand palette matching matte black `#010102`,
/// soft blue `#5f96c6`, and mint `#a7c6b1`.
class FloxBrandColors {
  static const Color matteBlack = Color(0xFF010102);
  static const Color softBlue = Color(0xFF5F96C6);
  static const Color mint = Color(0xFFA7C6B1);
}

class FloxBrandLogo extends StatelessWidget {
  final double iconSize;
  final double fontSize;
  final double letterSpacing;
  final bool showWordmark;
  final bool isFocused;

  const FloxBrandLogo({
    super.key,
    this.iconSize = 56,
    this.fontSize = 36,
    this.letterSpacing = 5.5,
    this.showWordmark = true,
    this.isFocused = false,
  });

  @override
  Widget build(BuildContext context) {
    final radius = iconSize * 0.24;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheDim = (iconSize * dpr).round().clamp(32, 256);
    final assetPath = iconSize <= 48
        ? 'assets/images/omiatv_icon_128.png'
        : 'assets/images/omiatv_icon_256.png';

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: iconSize,
          height: iconSize,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0xFF03060D),
            borderRadius: BorderRadius.circular(radius),
            border: isFocused
                ? Border.all(color: const Color(0xFFFF7A6B), width: 2.0)
                : (iconSize > 44
                    ? Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                        width: 1.0,
                      )
                    : null),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.65),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(
              isFocused || iconSize > 44
                  ? (radius - 1.0).clamp(2.0, radius)
                  : radius,
            ),
            child: Image.asset(
              assetPath,
              width: iconSize,
              height: iconSize,
              cacheWidth: cacheDim,
              cacheHeight: cacheDim,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
              isAntiAlias: true,
              errorBuilder: (_, _, _) => const Padding(
                padding: EdgeInsets.all(4),
                child: CustomPaint(painter: FloxPlayMonogramPainter()),
              ),
            ),
          ),
        ),
        if (showWordmark) ...[
          SizedBox(width: iconSize * 0.28),
          FloxWordmark(
            fontSize: fontSize,
            letterSpacing: letterSpacing,
          ),
        ],
      ],
    );
  }
}

class FloxWordmark extends StatelessWidget {
  final double fontSize;
  final double letterSpacing;

  const FloxWordmark({
    super.key,
    this.fontSize = 32,
    this.letterSpacing = 4.0,
  });

  @override
  Widget build(BuildContext context) {
    final gap = (letterSpacing * 0.18).clamp(0.5, 2.0);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0.0, 0.36, 0.37, 1.0],
            colors: [
              FloxBrandColors.softBlue,
              FloxBrandColors.softBlue,
              Colors.white,
              Colors.white,
            ],
          ).createShader(bounds),
          child: Text(
            'O',
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w900,
              height: 1.0,
              color: Colors.white,
            ),
          ),
        ),
        Text(
          'mia',
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
            letterSpacing: gap,
            height: 1.0,
            color: Colors.white,
          ),
        ),
        SizedBox(width: gap * 0.6),
        ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFFF8E6E),
              Color(0xFFEA4C89),
              Color(0xFF934CFF),
            ],
          ).createShader(bounds),
          child: Text(
            'TV',
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w900,
              letterSpacing: gap,
              height: 1.0,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}

/// Vector geometric folded play-monogram (`#5f96c6` upper triangle fold +
/// `#a7c6b1` lower mint interlocking ribbon & play tip).
class FloxPlayMonogramPainter extends CustomPainter {
  final double shimmer;

  const FloxPlayMonogramPainter({this.shimmer = 0.0});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final strokeW = (w * 0.105).clamp(2.2, 16.0);

    // Glow backdrop subtle highlight
    final bluePaint = Paint()
      ..color = Color.lerp(
        FloxBrandColors.softBlue,
        const Color(0xFF7CB2DF),
        shimmer * 0.45,
      )!
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final mintPaint = Paint()
      ..color = Color.lerp(
        FloxBrandColors.mint,
        const Color(0xFFC0DCC9),
        shimmer * 0.45,
      )!
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Upper soft-blue prism frame (`F`/play top angle)
    final upperBlue = Path()
      ..moveTo(w * 0.16, h * 0.56)
      ..lineTo(w * 0.16, h * 0.14)
      ..lineTo(w * 0.56, h * 0.35);
    canvas.drawPath(upperBlue, bluePaint);

    // Lower mint interlocking play-tip & angled stem (`L`/`O`/`X` flow ribbon)
    final lowerMint = Path()
      ..moveTo(w * 0.16, h * 0.72)
      ..lineTo(w * 0.16, h * 0.88)
      ..lineTo(w * 0.86, h * 0.50)
      ..lineTo(w * 0.62, h * 0.37)
      ..quadraticBezierTo(w * 0.45, h * 0.44, w * 0.36, h * 0.60)
      ..lineTo(w * 0.16, h * 0.72);
    canvas.drawPath(lowerMint, mintPaint);
  }

  @override
  bool shouldRepaint(covariant FloxPlayMonogramPainter oldDelegate) =>
      oldDelegate.shimmer != shimmer;
}
