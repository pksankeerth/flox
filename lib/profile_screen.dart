import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'addons_screen.dart';
import 'flox_logo.dart';
import 'flox_platform_io.dart' as flox_io;
import 'flox_typography.dart';
import 'flox_version_service.dart';
import 'home_screen.dart';
import 'iptv_ingestion.dart';
import 'iptv_service.dart';
import 'profile_storage.dart';
import 'services/parental_control_service.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';
import 'widgets/initial_sync_screen.dart';

enum _AvatarCategory {
  characters('Characters'),
  stylized('Stylized'),
  icons('Icons');

  final String label;
  const _AvatarCategory(this.label);
}

bool _isRemoteAvatarUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return false;
  final uri = Uri.tryParse(trimmed);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

class _ProfileAvatarPreset {
  final String id;
  final String label;
  final IconData icon;
  final _AvatarCategory category;
  final String? imageUrl;
  final String fallbackPainterId;
  final bool isIconAvatar;

  const _ProfileAvatarPreset({
    required this.id,
    required this.label,
    required this.icon,
    required this.category,
    this.imageUrl,
    this.fallbackPainterId = 'fox',
    this.isIconAvatar = false,
  });
}

String _diceBearPng(String style, String seed) =>
    'https://api.dicebear.com/9.x/$style/png?seed=$seed&size=256';

/// Curated open-license DiceBear v9 illustrated character avatars (26 total)
/// plus 10 clean Cinema & Minimal Icon fallbacks.
final List<_ProfileAvatarPreset> kFloxAvatarPresets = [
  // ---- Characters (12: stylized adventurer & lorelei personas) ----
  _ProfileAvatarPreset(
    id: 'adv_nova',
    label: 'Nova',
    icon: Icons.auto_awesome_rounded,
    category: _AvatarCategory.characters,
    imageUrl: _diceBearPng('adventurer', 'NovaCinema'),
    fallbackPainterId: 'spark',
  ),
  _ProfileAvatarPreset(
    id: 'adv_kai',
    label: 'Kai',
    icon: Icons.rocket_launch_rounded,
    category: _AvatarCategory.characters,
    imageUrl: _diceBearPng('adventurer', 'KaiVoyager'),
    fallbackPainterId: 'astro',
  ),
  _ProfileAvatarPreset(
    id: 'adv_maya',
    label: 'Maya',
    icon: Icons.movie_filter_rounded,
    category: _AvatarCategory.characters,
    imageUrl: _diceBearPng('adventurer', 'MayaStarlight'),
    fallbackPainterId: 'cat',
  ),
  _ProfileAvatarPreset(
    id: 'adv_orion',
    label: 'Orion',
    icon: Icons.nightlight_round,
    category: _AvatarCategory.characters,
    imageUrl: _diceBearPng('adventurer', 'OrionNight'),
    fallbackPainterId: 'owl',
  ),
  _ProfileAvatarPreset(
    id: 'adv_zara',
    label: 'Zara',
    icon: Icons.bolt_rounded,
    category: _AvatarCategory.characters,
    imageUrl: _diceBearPng('adventurer', 'ZaraPulse'),
    fallbackPainterId: 'fox',
  ),
  _ProfileAvatarPreset(
    id: 'adv_leo',
    label: 'Leo',
    icon: Icons.explore_rounded,
    category: _AvatarCategory.characters,
    imageUrl: _diceBearPng('adventurer', 'LeoHorizon'),
    fallbackPainterId: 'bear',
  ),
  _ProfileAvatarPreset(
    id: 'lor_aria',
    label: 'Aria',
    icon: Icons.music_note_rounded,
    category: _AvatarCategory.characters,
    imageUrl: _diceBearPng('lorelei', 'AriaVelvet'),
    fallbackPainterId: 'cat',
  ),
  _ProfileAvatarPreset(
    id: 'lor_kieran',
    label: 'Kieran',
    icon: Icons.live_tv_rounded,
    category: _AvatarCategory.characters,
    imageUrl: _diceBearPng('lorelei', 'KieranNeon'),
    fallbackPainterId: 'fox',
  ),
  _ProfileAvatarPreset(
    id: 'lor_elena',
    label: 'Elena',
    icon: Icons.lens_blur_rounded,
    category: _AvatarCategory.characters,
    imageUrl: _diceBearPng('lorelei', 'ElenaPrism'),
    fallbackPainterId: 'spark',
  ),
  _ProfileAvatarPreset(
    id: 'lor_devon',
    label: 'Devon',
    icon: Icons.directions_run_rounded,
    category: _AvatarCategory.characters,
    imageUrl: _diceBearPng('lorelei', 'DevonDrift'),
    fallbackPainterId: 'owl',
  ),
  _ProfileAvatarPreset(
    id: 'lor_sora',
    label: 'Sora',
    icon: Icons.cloud_rounded,
    category: _AvatarCategory.characters,
    imageUrl: _diceBearPng('lorelei', 'SoraCloud'),
    fallbackPainterId: 'panda',
  ),
  _ProfileAvatarPreset(
    id: 'lor_nadia',
    label: 'Nadia',
    icon: Icons.flare_rounded,
    category: _AvatarCategory.characters,
    imageUrl: _diceBearPng('lorelei', 'NadiaSpark'),
    fallbackPainterId: 'astro',
  ),

  // ---- Stylized (14: sci-fi bottts, avataaars & fun-emoji mascots) ----
  _ProfileAvatarPreset(
    id: 'bot_atlas',
    label: 'Atlas',
    icon: Icons.smart_toy_rounded,
    category: _AvatarCategory.stylized,
    imageUrl: _diceBearPng('bottts', 'AtlasBot'),
    fallbackPainterId: 'bot',
  ),
  _ProfileAvatarPreset(
    id: 'bot_vega',
    label: 'Vega',
    icon: Icons.memory_rounded,
    category: _AvatarCategory.stylized,
    imageUrl: _diceBearPng('bottts', 'VegaUnit'),
    fallbackPainterId: 'bot',
  ),
  _ProfileAvatarPreset(
    id: 'bot_cipher',
    label: 'Cipher',
    icon: Icons.hub_rounded,
    category: _AvatarCategory.stylized,
    imageUrl: _diceBearPng('bottts', 'CipherCore'),
    fallbackPainterId: 'bot',
  ),
  _ProfileAvatarPreset(
    id: 'bot_echo',
    label: 'Echo',
    icon: Icons.graphic_eq_rounded,
    category: _AvatarCategory.stylized,
    imageUrl: _diceBearPng('bottts', 'EchoDrive'),
    fallbackPainterId: 'astro',
  ),
  _ProfileAvatarPreset(
    id: 'bot_nimbus',
    label: 'Nimbus',
    icon: Icons.satellite_alt_rounded,
    category: _AvatarCategory.stylized,
    imageUrl: _diceBearPng('bottts', 'NimbusAI'),
    fallbackPainterId: 'bot',
  ),
  _ProfileAvatarPreset(
    id: 'bot_pixel',
    label: 'Pixel',
    icon: Icons.videogame_asset_rounded,
    category: _AvatarCategory.stylized,
    imageUrl: _diceBearPng('bottts', 'PixelMech'),
    fallbackPainterId: 'bot',
  ),
  _ProfileAvatarPreset(
    id: 'ava_ace',
    label: 'Ace',
    icon: Icons.theaters_rounded,
    category: _AvatarCategory.stylized,
    imageUrl: _diceBearPng('avataaars', 'AceStream'),
    fallbackPainterId: 'fox',
  ),
  _ProfileAvatarPreset(
    id: 'ava_ruby',
    label: 'Ruby',
    icon: Icons.diamond_rounded,
    category: _AvatarCategory.stylized,
    imageUrl: _diceBearPng('avataaars', 'RubyWave'),
    fallbackPainterId: 'spark',
  ),
  _ProfileAvatarPreset(
    id: 'ava_theo',
    label: 'Theo',
    icon: Icons.cast_rounded,
    category: _AvatarCategory.stylized,
    imageUrl: _diceBearPng('avataaars', 'TheoCast'),
    fallbackPainterId: 'bear',
  ),
  _ProfileAvatarPreset(
    id: 'ava_iris',
    label: 'Iris',
    icon: Icons.visibility_rounded,
    category: _AvatarCategory.stylized,
    imageUrl: _diceBearPng('avataaars', 'IrisGlow'),
    fallbackPainterId: 'cat',
  ),
  _ProfileAvatarPreset(
    id: 'fun_popcorn',
    label: 'Popcorn',
    icon: Icons.local_movies_rounded,
    category: _AvatarCategory.stylized,
    imageUrl: _diceBearPng('fun-emoji', 'MovieNight'),
    fallbackPainterId: 'panda',
  ),
  _ProfileAvatarPreset(
    id: 'fun_comet',
    label: 'Comet',
    icon: Icons.star_rounded,
    category: _AvatarCategory.stylized,
    imageUrl: _diceBearPng('fun-emoji', 'CometSmile'),
    fallbackPainterId: 'spark',
  ),
  _ProfileAvatarPreset(
    id: 'fun_groove',
    label: 'Groove',
    icon: Icons.headphones_rounded,
    category: _AvatarCategory.stylized,
    imageUrl: _diceBearPng('fun-emoji', 'GrooveBeat'),
    fallbackPainterId: 'bear',
  ),
  _ProfileAvatarPreset(
    id: 'fun_breeze',
    label: 'Breeze',
    icon: Icons.air_rounded,
    category: _AvatarCategory.stylized,
    imageUrl: _diceBearPng('fun-emoji', 'BreezeFun'),
    fallbackPainterId: 'owl',
  ),

  // ---- Icons (10: Cinema & Minimal Icons fallback row) ----
  const _ProfileAvatarPreset(
    id: 'cinema',
    label: 'Cinema',
    icon: Icons.movie_filter_rounded,
    category: _AvatarCategory.icons,
    isIconAvatar: true,
  ),
  const _ProfileAvatarPreset(
    id: 'admin',
    label: 'Guardian',
    icon: Icons.admin_panel_settings_rounded,
    category: _AvatarCategory.icons,
    isIconAvatar: true,
  ),
  const _ProfileAvatarPreset(
    id: 'gamer',
    label: 'Arcade',
    icon: Icons.sports_esports_rounded,
    category: _AvatarCategory.icons,
    isIconAvatar: true,
  ),
  const _ProfileAvatarPreset(
    id: 'kid',
    label: 'Family',
    icon: Icons.child_care_rounded,
    category: _AvatarCategory.icons,
    isIconAvatar: true,
  ),
  const _ProfileAvatarPreset(
    id: 'crown',
    label: 'VIP',
    icon: Icons.workspace_premium_rounded,
    category: _AvatarCategory.icons,
    isIconAvatar: true,
  ),
  const _ProfileAvatarPreset(
    id: 'music',
    label: 'Audio',
    icon: Icons.headphones_rounded,
    category: _AvatarCategory.icons,
    isIconAvatar: true,
  ),
  const _ProfileAvatarPreset(
    id: 'bolt',
    label: 'Flash',
    icon: Icons.bolt_rounded,
    category: _AvatarCategory.icons,
    isIconAvatar: true,
  ),
  const _ProfileAvatarPreset(
    id: 'live',
    label: 'Live TV',
    icon: Icons.live_tv_rounded,
    category: _AvatarCategory.icons,
    isIconAvatar: true,
  ),
  const _ProfileAvatarPreset(
    id: 'star',
    label: 'Star',
    icon: Icons.auto_awesome_rounded,
    category: _AvatarCategory.icons,
    isIconAvatar: true,
  ),
  const _ProfileAvatarPreset(
    id: 'globe',
    label: 'World',
    icon: Icons.public_rounded,
    category: _AvatarCategory.icons,
    isIconAvatar: true,
  ),
];

/// Legacy vector mascot IDs kept so older saved profiles keep their look.
const Map<String, IconData> _kLegacyVectorAvatarIcons = {
  'fox': Icons.pets_rounded,
  'astro': Icons.rocket_launch_rounded,
  'owl': Icons.nightlight_round,
  'bear': Icons.cruelty_free_rounded,
  'bot': Icons.smart_toy_rounded,
  'cat': Icons.catching_pokemon_rounded,
  'panda': Icons.face_retouching_natural,
  'spark': Icons.auto_awesome_rounded,
};

_ProfileAvatarPreset _resolveAvatarPreset(String avatarId, int iconCodePoint) {
  for (final a in kFloxAvatarPresets) {
    if (a.id == avatarId) return a;
  }
  final legacyIcon = _kLegacyVectorAvatarIcons[avatarId];
  if (legacyIcon != null) {
    return _ProfileAvatarPreset(
      id: avatarId,
      label: avatarId,
      icon: legacyIcon,
      category: _AvatarCategory.characters,
      fallbackPainterId: avatarId,
    );
  }
  for (final a in kFloxAvatarPresets) {
    if (a.icon.codePoint == iconCodePoint) return a;
  }
  return kFloxAvatarPresets.first;
}

class _ProfileSwatchPair {
  final String label;
  final int c1;
  final int c2;
  const _ProfileSwatchPair(this.label, this.c1, this.c2);
}

const List<_ProfileSwatchPair> kFloxProfileSwatches = [
  _ProfileSwatchPair('OmiaTV Crimson', 0xFFF43F5E, 0xFFFB7185),
  _ProfileSwatchPair('OmiaTV Cyan', 0xFF0284C7, 0xFF38BDF8),
  _ProfileSwatchPair('Emerald', 0xFF059669, 0xFF34D399),
  _ProfileSwatchPair('Amber Gold', 0xFFD97706, 0xFFFBBF24),
  _ProfileSwatchPair('Ultraviolet', 0xFF7C3AED, 0xFFA78BFA),
  _ProfileSwatchPair('Cobalt Slate', 0xFF2563EB, 0xFF60A5FA),
];

class _FloxAnimatedAvatar extends StatefulWidget {
  final String avatarId;
  final int color1Value;
  final int color2Value;
  final int iconCodePoint;
  final String customAvatarPath;
  final double size;
  final BorderRadius? borderRadius;

  const _FloxAnimatedAvatar({
    required this.avatarId,
    required this.color1Value,
    required this.color2Value,
    required this.iconCodePoint,
    this.customAvatarPath = '',
    this.size = 76,
    this.borderRadius,
  });

  @override
  State<_FloxAnimatedAvatar> createState() => _FloxAnimatedAvatarState();
}

class _FloxAnimatedAvatarState extends State<_FloxAnimatedAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _blinkCtrl;
  Timer? _blinkTimer;

  _ProfileAvatarPreset get _resolvedPreset =>
      _resolveAvatarPreset(widget.avatarId, widget.iconCodePoint);

  bool get _hasRemoteCustomUrl =>
      _isRemoteAvatarUrl(widget.customAvatarPath);

  bool get _hasCustomLocalFile =>
      !kIsWeb &&
      !_hasRemoteCustomUrl &&
      widget.customAvatarPath.trim().isNotEmpty &&
      flox_io.localFileExistsSync(widget.customAvatarPath.trim());

  bool get _shouldAnimateBlink =>
      !_hasRemoteCustomUrl &&
      !_hasCustomLocalFile &&
      _resolvedPreset.imageUrl == null &&
      !_resolvedPreset.isIconAvatar;

  @override
  void initState() {
    super.initState();
    _blinkCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 110),
      reverseDuration: const Duration(milliseconds: 130),
    );
    _syncBlinkSchedule();
  }

  @override
  void didUpdateWidget(covariant _FloxAnimatedAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarId != widget.avatarId ||
        oldWidget.customAvatarPath != widget.customAvatarPath) {
      _syncBlinkSchedule();
    }
  }

  void _syncBlinkSchedule() {
    _blinkTimer?.cancel();
    _blinkTimer = null;
    if (!_shouldAnimateBlink) {
      _blinkCtrl.value = 0.0;
      return;
    }
    final seedDelayMs =
        2400 + (widget.avatarId.hashCode.abs() % 1800);
    _blinkTimer = Timer.periodic(
      Duration(milliseconds: seedDelayMs),
      (_) async {
        if (!mounted || !_shouldAnimateBlink) return;
        try {
          await _blinkCtrl.forward();
          if (!mounted) return;
          await _blinkCtrl.reverse();
        } catch (_) {}
      },
    );
  }

  @override
  void dispose() {
    _blinkTimer?.cancel();
    _blinkTimer = null;
    _blinkCtrl.dispose();
    super.dispose();
  }

  Widget _buildPresetFallback(
    _ProfileAvatarPreset preset,
    Color c1,
    Color c2,
  ) {
    if (preset.isIconAvatar) {
      return Center(
        child: Icon(
          preset.icon,
          color: Colors.white,
          size: widget.size * 0.48,
        ),
      );
    }
    return AnimatedBuilder(
      animation: _blinkCtrl,
      builder: (_, __) => CustomPaint(
        size: Size.square(widget.size),
        painter: _CharacterAvatarPainter(
          avatarId: preset.fallbackPainterId,
          primaryColor: c1,
          highlightColor: c2,
          blinkAmount: Curves.easeInOut.transform(_blinkCtrl.value),
        ),
      ),
    );
  }

  Widget _buildPresetVisual(
    _ProfileAvatarPreset preset,
    Color c1,
    Color c2,
    BorderRadius? radius,
  ) {
    final url = preset.imageUrl;
    if (url != null && url.isNotEmpty) {
      final img = Image.network(
        url,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        cacheWidth: 256,
        cacheHeight: 256,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        frameBuilder: (_, child, frame, wasSyncLoaded) {
          if (wasSyncLoaded || frame != null) return child;
          return _buildPresetFallback(preset, c1, c2);
        },
        errorBuilder: (_, __, ___) => _buildPresetFallback(preset, c1, c2),
      );
      return radius != null
          ? ClipRRect(borderRadius: radius, child: img)
          : ClipOval(child: img);
    }
    return _buildPresetFallback(preset, c1, c2);
  }

  @override
  Widget build(BuildContext context) {
    final c1 = Color(widget.color1Value);
    final c2 = Color(widget.color2Value);
    final preset = _resolvedPreset;
    final trimmedCustom = widget.customAvatarPath.trim();
    final radius = widget.borderRadius;

    Widget inner;
    if (_hasRemoteCustomUrl) {
      final netImg = Image.network(
        trimmedCustom,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        cacheWidth: 256,
        cacheHeight: 256,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        frameBuilder: (_, child, frame, wasSyncLoaded) {
          if (wasSyncLoaded || frame != null) return child;
          return _buildPresetFallback(preset, c1, c2);
        },
        errorBuilder: (_, __, ___) => _buildPresetVisual(preset, c1, c2, radius),
      );
      inner = radius != null
          ? ClipRRect(borderRadius: radius, child: netImg)
          : ClipOval(child: netImg);
    } else if (_hasCustomLocalFile) {
      final customImg = flox_io.buildLocalFileImage(
        trimmedCustom,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _buildPresetVisual(preset, c1, c2, radius),
      );
      inner = customImg != null
          ? (radius != null
              ? ClipRRect(borderRadius: radius, child: customImg)
              : ClipOval(child: customImg))
          : _buildPresetVisual(preset, c1, c2, radius);
    } else {
      inner = _buildPresetVisual(preset, c1, c2, radius);
    }

    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: radius == null ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: radius,
        gradient: RadialGradient(
          center: const Alignment(-0.25, -0.3),
          radius: 1.05,
          colors: [
            Color.lerp(c1, const Color(0xFF162032), 0.28)!,
            Color.lerp(c1, const Color(0xFF0A0F1C), 0.56)!,
            const Color(0xFF070A12),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: c1.withValues(alpha: 0.26),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: inner,
    );
  }
}

class _CharacterAvatarPainter extends CustomPainter {
  final String avatarId;
  final Color primaryColor;
  final Color highlightColor;
  final double blinkAmount;

  const _CharacterAvatarPainter({
    required this.avatarId,
    required this.primaryColor,
    required this.highlightColor,
    required this.blinkAmount,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w * 0.5;
    final cy = h * 0.52;

    // Subtle top specular highlight (no white wash)
    final glossPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.45),
        radius: 0.65,
        colors: [
          highlightColor.withValues(alpha: 0.24),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawCircle(Offset(cx, h * 0.48), w * 0.44, glossPaint);

    final earPaint = Paint()
      ..color = Color.lerp(primaryColor, highlightColor, 0.55)!
          .withValues(alpha: 0.65);
    final facePaint = Paint()
      ..color = Color.lerp(highlightColor, Colors.white, 0.28)!
          .withValues(alpha: 0.94);

    if (avatarId == 'fox' || avatarId == 'cat') {
      // Pointed ears
      final leftEar = Path()
        ..moveTo(w * 0.22, h * 0.38)
        ..lineTo(w * 0.28, h * 0.14)
        ..lineTo(w * 0.44, h * 0.28)
        ..close();
      final rightEar = Path()
        ..moveTo(w * 0.78, h * 0.38)
        ..lineTo(w * 0.72, h * 0.14)
        ..lineTo(w * 0.56, h * 0.28)
        ..close();
      canvas.drawPath(leftEar, earPaint);
      canvas.drawPath(rightEar, earPaint);
    } else if (avatarId == 'bear' || avatarId == 'panda') {
      canvas.drawCircle(Offset(w * 0.26, h * 0.24), w * 0.11, earPaint);
      canvas.drawCircle(Offset(w * 0.74, h * 0.24), w * 0.11, earPaint);
    } else if (avatarId == 'astro') {
      // Helmet rim
      final rimPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.8, w * 0.045)
        ..color = Colors.white.withValues(alpha: 0.48);
      canvas.drawCircle(Offset(cx, cy), w * 0.36, rimPaint);
    } else if (avatarId == 'bot') {
      final antPaint = Paint()
        ..strokeWidth = math.max(1.5, w * 0.04)
        ..color = Colors.white70;
      canvas.drawLine(Offset(cx, h * 0.14), Offset(cx, h * 0.24), antPaint);
      canvas.drawCircle(Offset(cx, h * 0.13), w * 0.055, facePaint);
    }

    // Head base
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, cy), width: w * 0.58, height: h * 0.52),
      facePaint,
    );

    // Visor / dark panda eye patches for Panda or Astro/Bot
    if (avatarId == 'panda') {
      final patchPaint = Paint()..color = const Color(0xFF0F172A);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(w * 0.38, cy - h * 0.03),
          width: w * 0.15,
          height: h * 0.17,
        ),
        patchPaint,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(w * 0.62, cy - h * 0.03),
          width: w * 0.15,
          height: h * 0.17,
        ),
        patchPaint,
      );
    } else if (avatarId == 'astro' || avatarId == 'bot') {
      final visorPaint = Paint()..color = const Color(0xFF0B1220);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(cx, cy - h * 0.02),
            width: w * 0.44,
            height: h * 0.21,
          ),
          Radius.circular(w * 0.09),
        ),
        visorPaint,
      );
    }

    // Blinking Eyes
    final openRatio = (1.0 - blinkAmount).clamp(0.08, 1.0);
    final eyeWidth = w * 0.095;
    final eyeHeight = math.max(1.6, h * 0.115 * openRatio);
    final eyeColor = (avatarId == 'astro' || avatarId == 'bot')
        ? const Color(0xFF38BDF8)
        : (avatarId == 'panda' ? Colors.white : const Color(0xFF090B10));
    final eyePaint = Paint()..color = eyeColor;
    final sparklePaint = Paint()..color = Colors.white;

    for (final ex in [w * 0.39, w * 0.61]) {
      final ey = cy - h * 0.03;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(ex, ey), width: eyeWidth, height: eyeHeight),
        eyePaint,
      );
      if (openRatio > 0.45) {
        canvas.drawCircle(
          Offset(ex - eyeWidth * 0.2, ey - eyeHeight * 0.22),
          math.max(1.0, w * 0.022),
          sparklePaint,
        );
      }
    }

    // Smile / Beak / Nose
    final accentPaint = Paint()
      ..color = const Color(0xFF0F172A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.4, w * 0.032)
      ..strokeCap = StrokeCap.round;
    if (avatarId == 'owl') {
      final beak = Path()
        ..moveTo(cx - w * 0.05, cy + h * 0.03)
        ..lineTo(cx + w * 0.05, cy + h * 0.03)
        ..lineTo(cx, cy + h * 0.10)
        ..close();
      canvas.drawPath(beak, Paint()..color = const Color(0xFFF59E0B));
    } else if (avatarId != 'astro' && avatarId != 'bot') {
      final smile = Path()
        ..moveTo(cx - w * 0.08, cy + h * 0.08)
        ..quadraticBezierTo(cx, cy + h * 0.15, cx + w * 0.08, cy + h * 0.08);
      canvas.drawPath(smile, accentPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _CharacterAvatarPainter oldDelegate) =>
      oldDelegate.avatarId != avatarId ||
      oldDelegate.blinkAmount != blinkAmount ||
      oldDelegate.primaryColor != primaryColor ||
      oldDelegate.highlightColor != highlightColor;
}

class _ProfileOrbAvatar extends StatelessWidget {
  final FloxProfile profile;
  final double size;
  final BorderRadius? borderRadius;

  const _ProfileOrbAvatar({
    required this.profile,
    this.size = 76,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    return _FloxAnimatedAvatar(
      avatarId: profile.avatarId,
      color1Value: profile.color1Value,
      color2Value: profile.color2Value,
      iconCodePoint: profile.iconCodePoint,
      customAvatarPath: profile.customAvatarPath,
      size: size,
      borderRadius: borderRadius,
    );
  }
}

/// Shared D-pad-friendly confirmation dialog used by both Manage Profiles
/// action modal and Edit Profile screen before deleting any profile.
Future<bool> _showDeleteProfileConfirmDialog({
  required BuildContext context,
  required FloxProfile profile,
  required bool isLastProfile,
}) async {
  final result = await showFloxDialogWithFocusRestore<bool>(
    context: context,
    builder: (ctx) => PopScope(
      canPop: true,
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
            Navigator.pop(ctx, false);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: AlertDialog(
          backgroundColor: const Color(0xFF0E131D),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: const Color(0xFFEF4444).withValues(alpha: 0.72),
              width: 1.4,
            ),
          ),
          title: const Row(
            children: [
              Icon(
                Icons.delete_outline_rounded,
                color: Color(0xFFF87171),
                size: 22,
              ),
              SizedBox(width: 10),
              Text(
                'Delete Profile?',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.sectionHeaderSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          content: Text(
            isLastProfile
                ? 'Permanently delete "${profile.name}"? This is your last remaining profile — you will be taken to Create Profile setup right after.'
                : 'Permanently delete "${profile.name}" and its local preferences? This will also sync the removal to your Cloud Vault.',
            style: const TextStyle(
              color: Colors.white70,
              fontSize: FloxTypography.bodyTitleSize,
              height: 1.4,
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          actions: [
            FloxTvFocusable(
              autofocus: true,
              borderRadius: BorderRadius.circular(10),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              idleFillColor: const Color(0xFF151C2C),
              focusFillColor: kFloxTvFocusFill,
              idleBorderColor: Colors.white12,
              focusBorderColor: kFloxTvAccent,
              onTap: () => Navigator.pop(ctx, false),
              child: const Text(
                'Cancel',
                style: TextStyle(
                  fontSize: FloxTypography.bodyTitleSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(10),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              idleFillColor: const Color(0xFF45121B),
              focusFillColor: const Color(0xFFDC2626),
              idleBorderColor:
                  const Color(0xFFEF4444).withValues(alpha: 0.65),
              focusBorderColor: const Color(0xFFFCA5A5),
              onTap: () => Navigator.pop(ctx, true),
              child: const Text(
                'Delete Profile',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  return result == true;
}

class ProfileSelectionScreen extends StatefulWidget {
  const ProfileSelectionScreen({super.key});

  @override
  State<ProfileSelectionScreen> createState() => _ProfileSelectionScreenState();
}

class _ProfileSelectionScreenState extends State<ProfileSelectionScreen> {
  static const Color _bgDark = Color(0xFF090B10);
  static const Color _accentSky = Color(0xFF38BDF8);

  List<FloxProfile> profiles = [];
  bool isLoading = true;
  bool isOpening = false;
  bool _isSelecting = false;
  String? _pressedProfileId;
  bool manageView = false;
  DateTime? _lastProfileBackPress;

  final FocusNode _deckFocusNode = FocusNode(debugLabel: 'profile_deck');
  final FocusNode _addProfileFocusNode = FocusNode(debugLabel: 'add_profile_pill');
  final FocusNode _manageProfilesFocusNode = FocusNode(debugLabel: 'manage_profiles_pill');
  final FocusNode _manageBackNode = FocusNode(debugLabel: 'manage_back');
  final FocusNode _manageCreateNode = FocusNode(debugLabel: 'manage_create');
  final Map<String, FocusNode> _rowNodes = <String, FocusNode>{};
  final Map<String, FocusNode> _upNodes = <String, FocusNode>{};
  final Map<String, FocusNode> _downNodes = <String, FocusNode>{};

  int _selectedIndex = 0;
  bool _deckFocused = true;
  Timer? _clockTimer;
  String _clockLabel = '';

  FocusNode _rowNodeFor(String id) =>
      _rowNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'profile_row_$id'));
  FocusNode _upNodeFor(String id) =>
      _upNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'profile_up_$id'));
  FocusNode _downNodeFor(String id) =>
      _downNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'profile_down_$id'));

  void _pruneProfileNodes(List<FloxProfile> list) {
    final ids = {for (final p in list) p.id};
    for (final map in [_rowNodes, _upNodes, _downNodes]) {
      final stale = map.keys.where((k) => !ids.contains(k)).toList();
      for (final k in stale) {
        map.remove(k)?.dispose();
      }
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _deckFocusNode.dispose();
    _addProfileFocusNode.dispose();
    _manageProfilesFocusNode.dispose();
    _manageBackNode.dispose();
    _manageCreateNode.dispose();
    for (final map in [_rowNodes, _upNodes, _downNodes]) {
      for (final n in map.values) {
        n.dispose();
      }
      map.clear();
    }
    super.dispose();
  }

  void _handleProfileBack() {
    if (!mounted) return;
    if (manageView) {
      setState(() => manageView = false);
      _lastProfileBackPress = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (profiles.isNotEmpty) {
          _focusNodeSafe(_deckFocusNode);
        } else {
          _focusNodeSafe(_addProfileFocusNode);
        }
      });
      return;
    }
    final now = DateTime.now();
    if (_lastProfileBackPress != null &&
        now.difference(_lastProfileBackPress!) <= const Duration(seconds: 2)) {
      _lastProfileBackPress = null;
      SystemNavigator.pop();
      return;
    }
    _lastProfileBackPress = now;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          backgroundColor: Color(0xFF1E293B),
          content: Text(
            'Press Back again to exit OmiaTV',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ),
      );
  }

  String _formatClockNow() {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  void initState() {
    super.initState();
    _clockLabel = _formatClockNow();
    _clockTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      final next = _formatClockNow();
      if (next != _clockLabel) {
        setState(() => _clockLabel = next);
      }
    });
    // Show cached profiles immediately on frame 1 (zero splash→profiles spinner).
    if (FloxProfileStorage.cachedProfiles.isNotEmpty) {
      profiles = List<FloxProfile>.from(FloxProfileStorage.cachedProfiles);
      isLoading = false;
    }
    unawaited(_loadProfilesFromStorage(silent: !isLoading));
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (mounted) {
        unawaited(
          FloxVersionService.instance
              .load(forceRefresh: kIsWeb)
              .timeout(const Duration(seconds: 5))
              .then<void>((_) {}, onError: (Object _) {}),
        );
      }
    });
  }

  Future<void> _loadProfilesFromStorage({bool silent = false}) async {
    final loaded = await FloxProfileStorage.loadProfiles(allowEmpty: true);
    if (!mounted) return;
    _pruneProfileNodes(loaded);
    if (silent &&
        loaded.length == profiles.length &&
        List.generate(loaded.length, (i) => loaded[i].id == profiles[i].id && loaded[i].name == profiles[i].name && loaded[i].avatarId == profiles[i].avatarId && loaded[i].isDisabled == profiles[i].isDisabled && loaded[i].hasPin == profiles[i].hasPin && loaded[i].customAvatarPath == profiles[i].customAvatarPath)
            .every((eq) => eq)) {
      return;
    }
    setState(() {
      profiles = loaded;
      isLoading = false;
      if (loaded.isEmpty) {
        manageView = false;
        _selectedIndex = 0;
      } else if (_selectedIndex >= loaded.length) {
        _selectedIndex = loaded.length - 1;
      }
    });
  }

  Future<void> _persistProfiles(List<FloxProfile> nextList) async {
    await FloxProfileStorage.saveProfiles(nextList);
    if (!mounted) return;
    setState(() => profiles = nextList);
  }

  Future<bool> _promptForPin(FloxProfile profile) async {
    if (!profile.hasPin) return true;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => _PinPromptDialog(profile: profile),
    );
    return result == true;
  }

  Future<FloxProfileSyncGateResult> _prepareProfileInBackground(
    FloxProfile profile,
    bool allowAdult,
  ) async {
    try {
      await FloxProfileStorage.loadForProfile(profile.id)
          .timeout(const Duration(seconds: 4));
    } catch (e) {
      debugPrint('loadForProfile bounded warning: $e');
    }
    try {
      await FloxProfileStorage.setAdultUnlocked(profile.id, allowAdult)
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
    ParentalControlService.instance.setAdultUnlocked(allowAdult);
    FloxIptvIngestionStore.hydrateFromSources(FloxSettingsStore.iptvSources);
    unawaited(FloxIptvIngestionStore.loadCachedIntoStoreIfNeeded(profile.id));

    final gate = FloxIptvDatabase.instance.evaluatePostProfileSyncGate();
    switch (gate.mode) {
      case 'no_playlist':
        return (
          mode: FloxInitialSyncMode.noPlaylist,
          onlySourceIds: null,
          playlistLabel: 'Add a playlist in Settings to start watching Live TV',
        );
      case 'up_to_date':
        return (
          mode: FloxInitialSyncMode.upToDate,
          onlySourceIds: null,
          playlistLabel: gate.targetSources.length == 1
              ? gate.targetSources.first.name
              : '${gate.targetSources.length} playlists cached',
        );
      default:
        // If cached local SQLite data already exists, open straight into Home
        // and refresh stale playlists/EPG silently in the background.
        bool hasCachedData = FloxIptvIngestionStore.effectiveLiveCount > 0 ||
            FloxIptvIngestionStore.effectiveVodCount > 0 ||
            FloxIptvIngestionStore.effectiveSeriesCount > 0;
        if (!hasCachedData) {
          try {
            final counts = await FloxIptvDatabase.instance
                .getCounts()
                .timeout(const Duration(seconds: 2));
            hasCachedData =
                counts.live > 0 || counts.movies > 0 || counts.series > 0;
          } catch (_) {}
        }
        if (hasCachedData) {
          unawaited(
            FloxIptvDatabase.instance.syncConfiguredSources(
              includeEpg: true,
              force: false,
              onlySourceIds: [for (final p in gate.targetSources) p.id],
              silentBackground: true,
            ),
          );
          return (
            mode: FloxInitialSyncMode.upToDate,
            onlySourceIds: null,
            playlistLabel: gate.targetSources.length == 1
                ? '${gate.targetSources.first.name} • Updating in background'
                : '${gate.targetSources.length} playlists cached • Updating in background',
          );
        }
        return (
          mode: FloxInitialSyncMode.needsSync,
          onlySourceIds: [for (final p in gate.targetSources) p.id],
          playlistLabel: gate.targetSources.length == 1
              ? 'Syncing "${gate.targetSources.first.name}"'
              : 'Syncing ${gate.targetSources.length} playlists',
        );
    }
  }

  void _navigateToProfileSyncGate(FloxProfile profile, bool allowAdult) {
    FloxProfileStorage.setActiveProfileInMemory(
      profile,
      allowAdult: allowAdult,
    );
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (syncCtx) => FloxInitialSyncScreen(
          playlistLabel: 'Welcome, ${profile.name}',
          onPrepareProfile: () =>
              _prepareProfileInBackground(profile, allowAdult),
          onDone: () {
            Navigator.of(syncCtx).pushReplacement(
              MaterialPageRoute(builder: (_) => const FloxHomeScreen()),
            );
          },
          onConfigurePlaylist: () {
            final nav = Navigator.of(syncCtx);
            nav.pushReplacement(
              MaterialPageRoute(builder: (_) => const FloxHomeScreen()),
            );
            unawaited(
              nav.push(
                MaterialPageRoute(
                  builder: (_) => const FloxIptvPlaylistsScreen(),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _openProfile(FloxProfile profile) {
    if (_isSelecting || isOpening) return;
    if (profile.isDisabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF162032),
          content: Text('${profile.name} is currently disabled.'),
        ),
      );
      return;
    }

    if (profile.hasPin) {
      setState(() {
        _isSelecting = true;
        _pressedProfileId = profile.id;
      });
      unawaited(
        _promptForPin(profile).then((unlocked) {
          if (!mounted) return;
          if (!unlocked) {
            setState(() {
              _isSelecting = false;
              _pressedProfileId = null;
            });
            return;
          }
          setState(() => isOpening = true);
          final allowAdult = profile.role != ProfileRole.kid;
          _navigateToProfileSyncGate(profile, allowAdult);
        }),
      );
      return;
    }

    setState(() {
      _isSelecting = true;
      isOpening = true;
      _pressedProfileId = profile.id;
    });
    // Navigate immediately on the tap frame — zero awaits before pushReplacement.
    _navigateToProfileSyncGate(profile, false);
  }

  Future<void> _openThreeColumnEditor({FloxProfile? existing, int? index}) async {
    final starter = existing ??
        FloxProfile(
          id: 'profile_${DateTime.now().millisecondsSinceEpoch}',
          name: 'New Member',
          tag: 'Member',
          role: profiles.isEmpty ? ProfileRole.admin : ProfileRole.member,
          color1Value: kFloxProfileSwatches[1].c1,
          color2Value: kFloxProfileSwatches[1].c2,
          iconCodePoint: Icons.auto_awesome_rounded.codePoint,
          avatarId: 'adv_nova',
        );

    final saved = await Navigator.of(context).push<FloxProfile>(
      MaterialPageRoute(
        builder: (_) => FloxEditProfileScreen(
          profile: starter,
          isNew: existing == null,
        ),
      ),
    );

    if (!mounted) return;
    if (saved == null) {
      // Reload in case the profile was deleted inside FloxEditProfileScreen.
      await _loadProfilesFromStorage();
      return;
    }
    if (index != null) {
      final next = [
        for (int i = 0; i < profiles.length; i++)
          if (i == index) saved else profiles[i],
      ];
      await _persistProfiles(next);
    } else {
      final next = [...profiles, saved];
      if (next.length == 1) {
        FloxProfileStorage.activeProfileId = saved.id;
      }
      await _persistProfiles(next);
    }
  }

  void _focusNodeSafe(FocusNode? node) {
    if (mounted && node != null && node.context != null && node.canRequestFocus) {
      node.requestFocus();
    }
  }

  Future<void> _moveProfile(
    int index,
    int delta, {
    String focusTarget = 'row',
  }) async {
    final target = index + delta;
    if (index < 0 ||
        index >= profiles.length ||
        target < 0 ||
        target >= profiles.length) {
      return;
    }
    final next = List<FloxProfile>.from(profiles);
    final moved = next.removeAt(index);
    next.insert(target, moved);

    // Update UI immediately on the same frame and persist cleanly.
    setState(() => profiles = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !manageView) return;
      final canMoveUpNow = target > 0;
      final canMoveDownNow = target < profiles.length - 1;
      if (focusTarget == 'up') {
        _focusNodeSafe(
          canMoveUpNow
              ? _upNodeFor(moved.id)
              : (canMoveDownNow ? _downNodeFor(moved.id) : _rowNodeFor(moved.id)),
        );
      } else if (focusTarget == 'down') {
        _focusNodeSafe(
          canMoveDownNow
              ? _downNodeFor(moved.id)
              : (canMoveUpNow ? _upNodeFor(moved.id) : _rowNodeFor(moved.id)),
        );
      } else {
        _focusNodeSafe(_rowNodeFor(moved.id));
      }
    });
    await FloxProfileStorage.saveProfiles(next, triggerCloudSync: true);
  }

  Future<void> _configureProfilePin(int index) async {
    final profile = profiles[index];
    final newPin = await showDialog<String?>(
      context: context,
      builder: (ctx) => _PinSetupDialog(profile: profile),
    );
    if (newPin == null || !mounted) return;
    final trimmed = newPin.trim();
    final next = [
      for (int i = 0; i < profiles.length; i++)
        if (i == index)
          profile.copyWith(
            pin: trimmed.isEmpty ? null : trimmed,
            clearPin: trimmed.isEmpty,
            isAdultUnlocked: false,
          )
        else
          profiles[i],
    ];
    await _persistProfiles(next);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF162032),
        content: Text(
          trimmed.isEmpty
              ? 'PIN removed for ${profile.name} (Parental Safe).'
              : '4-digit PIN saved for ${profile.name}.',
        ),
      ),
    );
  }

  Future<void> _openManageActionModal(int index) async {
    final profile = profiles[index];
    final canMoveUp = index > 0;
    final canMoveDown = index < profiles.length - 1;

    final action = await showFloxDialogWithFocusRestore<String>(
      context: context,
      barrierDismissible: true,
      returnFocusNode: _rowNodeFor(profile.id),
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              Navigator.pop(ctx);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: 380,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFF131824),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white12),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _ProfileOrbAvatar(
                          profile: profile,
                          size: 40,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            profile.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.sectionHeaderSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _ManageModalActionRow(
                      autofocus: true,
                      icon: Icons.edit_outlined,
                      label: 'Edit',
                      onTap: () => Navigator.pop(ctx, 'edit'),
                    ),
                    const SizedBox(height: 8),
                    _ManageModalActionRow(
                      icon: profile.hasPin
                          ? Icons.lock_reset_rounded
                          : Icons.lock_outline_rounded,
                      label: profile.hasPin ? 'Change / Remove PIN' : 'Set 4-Digit PIN',
                      onTap: () => Navigator.pop(ctx, 'pin'),
                    ),
                    if (canMoveUp) ...[
                      const SizedBox(height: 8),
                      _ManageModalActionRow(
                        icon: Icons.arrow_upward_rounded,
                        label: 'Move Up',
                        onTap: () => Navigator.pop(ctx, 'move_up'),
                      ),
                    ],
                    if (canMoveDown) ...[
                      const SizedBox(height: 8),
                      _ManageModalActionRow(
                        icon: Icons.arrow_downward_rounded,
                        label: 'Move Down',
                        onTap: () => Navigator.pop(ctx, 'move_down'),
                      ),
                    ],
                    const SizedBox(height: 8),
                    _ManageModalActionRow(
                      icon: profile.isDisabled
                          ? Icons.lock_open_rounded
                          : Icons.block_rounded,
                      label: profile.isDisabled ? 'Enable' : 'Disable',
                      onTap: () => Navigator.pop(ctx, 'toggle_disable'),
                    ),
                    const SizedBox(height: 8),
                    _ManageModalActionRow(
                      icon: Icons.delete_outline_rounded,
                      label: 'Delete',
                      textColor: const Color(0xFFF87171),
                      isDanger: true,
                      onTap: () => Navigator.pop(ctx, 'delete'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (!mounted || action == null) return;
    if (action == 'edit') {
      await _openThreeColumnEditor(existing: profile, index: index);
    } else if (action == 'pin') {
      await _configureProfilePin(index);
    } else if (action == 'move_up') {
      await _moveProfile(index, -1, focusTarget: 'row');
    } else if (action == 'move_down') {
      await _moveProfile(index, 1, focusTarget: 'row');
    } else if (action == 'toggle_disable') {
      final next = [
        for (int i = 0; i < profiles.length; i++)
          if (i == index)
            profile.copyWith(isDisabled: !profile.isDisabled)
          else
            profiles[i],
      ];
      await _persistProfiles(next);
    } else if (action == 'delete') {
      final isLast = profiles.length <= 1;
      final confirmed = await _showDeleteProfileConfirmDialog(
        context: context,
        profile: profile,
        isLastProfile: isLast,
      );
      if (!confirmed || !mounted) return;
      final deleted = await FloxProfileStorage.deleteProfile(profile.id);
      if (!mounted) return;
      if (!deleted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF7F1D1D),
            content: Text('Could not delete "${profile.name}". Please try again.'),
          ),
        );
        return;
      }
      final remaining = List<FloxProfile>.from(FloxProfileStorage.cachedProfiles);
      _pruneProfileNodes(remaining);
      setState(() {
        profiles = remaining;
        if (remaining.isEmpty) {
          manageView = false;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF162032),
          content: Text('Deleted profile "${profile.name}".'),
        ),
      );
      if (remaining.isEmpty) {
        await _openThreeColumnEditor();
      } else {
        final focusIdx = index < remaining.length ? index : remaining.length - 1;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && manageView) {
            _focusNodeSafe(_rowNodeFor(remaining[focusIdx].id));
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = FloxExtendedSettingsStore.effectiveBackground;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleProfileBack();
      },
      child: Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          child: isLoading
              ? const Center(child: CircularProgressIndicator(color: _accentSky))
              : FocusTraversalGroup(
                  policy: OrderedTraversalPolicy(),
                  child: manageView ? _buildManageView() : _buildStageChooser(),
                ),
        ),
      ),
    );
  }

  Widget _buildStageChooser() {
    const auroraCyan = Color(0xFF00D4FF);
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF060A17),
            Color(0xFF0C152E),
            Color(0xFF131E42),
          ],
        ),
      ),
      child: Column(
        children: [
          // Top Aurora Split Header: OmiaTV wordmark (left) + Wi-Fi & live clock (right)
          Padding(
            padding: const EdgeInsets.fromLTRB(40, 22, 40, 8),
            child: Row(
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.asset(
                        'assets/images/omiatv_icon.png',
                        width: 34,
                        height: 34,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox(
                          width: 34,
                          height: 34,
                          child: CustomPaint(painter: FloxPlayMonogramPainter()),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    RichText(
                      text: const TextSpan(
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.2,
                        ),
                        children: [
                          TextSpan(
                            text: 'Omia',
                            style: TextStyle(color: Colors.white),
                          ),
                          TextSpan(
                            text: 'TV',
                            style: TextStyle(color: auroraCyan),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.wifi_rounded,
                        color: auroraCyan,
                        size: 16,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _clockLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text(
                    'Who’s Watching?',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 34,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 22),
                  if (profiles.isEmpty)
                    Container(
                      constraints: const BoxConstraints(maxWidth: 420),
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: const Color(0xFF101830),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: auroraCyan.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.person_add_alt_1_rounded,
                            color: auroraCyan,
                            size: 40,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'No profiles yet',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.sectionHeaderSize,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Create a profile to choose your avatar and start watching.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white60,
                              fontSize: FloxTypography.bodyTitleSize,
                            ),
                          ),
                          const SizedBox(height: 18),
                          FloxTvFocusable(
                            autofocus: true,
                            borderRadius: BorderRadius.circular(14),
                            scaleOnFocus: 1.05,
                            onTap: () => _openThreeColumnEditor(),
                            builder: (_, focused) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 22,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: focused ? Colors.white : auroraCyan,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: focused ? auroraCyan : Colors.transparent,
                                  width: 2.0,
                                ),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.add_rounded,
                                    color: _bgDark,
                                    size: 18,
                                  ),
                                  SizedBox(width: 6),
                                  Text(
                                    'Create Profile',
                                    style: TextStyle(
                                      color: _bgDark,
                                      fontSize: FloxTypography.bodyTitleSize,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    _buildDeckFanCarousel(auroraCyan),
                  const SizedBox(height: 22),
                  // Bottom Action Pills: + Add Profile & Manage Profiles
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FloxTvFocusable(
                        focusNode: _addProfileFocusNode,
                        borderRadius: BorderRadius.circular(24),
                        scaleOnFocus: 1.05,
                        onTap: () => _openThreeColumnEditor(),
                        onKeyEvent: (_, event) {
                          if (event is KeyDownEvent) {
                            if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
                                profiles.isNotEmpty) {
                              _focusNodeSafe(_deckFocusNode);
                              return KeyEventResult.handled;
                            }
                            if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                              _focusNodeSafe(_manageProfilesFocusNode);
                              return KeyEventResult.handled;
                            }
                          }
                          return KeyEventResult.ignored;
                        },
                        builder: (_, focused) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: focused
                                ? auroraCyan.withValues(alpha: 0.22)
                                : Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: focused
                                  ? auroraCyan
                                  : Colors.white.withValues(alpha: 0.18),
                              width: focused ? 2.0 : 1.0,
                            ),
                            boxShadow: focused
                                ? [
                                    BoxShadow(
                                      color: auroraCyan.withValues(alpha: 0.35),
                                      blurRadius: 16,
                                    ),
                                  ]
                                : [],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.add_rounded,
                                size: 18,
                                color: focused ? auroraCyan : Colors.white,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Add Profile',
                                style: TextStyle(
                                  color: focused ? Colors.white : Colors.white70,
                                  fontSize: FloxTypography.bodyTitleSize,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      FloxTvFocusable(
                        focusNode: _manageProfilesFocusNode,
                        borderRadius: BorderRadius.circular(24),
                        scaleOnFocus: 1.05,
                        onTap: () => setState(() => manageView = true),
                        onKeyEvent: (_, event) {
                          if (event is KeyDownEvent) {
                            if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
                                profiles.isNotEmpty) {
                              _focusNodeSafe(_deckFocusNode);
                              return KeyEventResult.handled;
                            }
                            if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                              _focusNodeSafe(_addProfileFocusNode);
                              return KeyEventResult.handled;
                            }
                          }
                          return KeyEventResult.ignored;
                        },
                        builder: (_, focused) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: focused
                                ? auroraCyan.withValues(alpha: 0.22)
                                : Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: focused
                                  ? auroraCyan
                                  : Colors.white.withValues(alpha: 0.18),
                              width: focused ? 2.0 : 1.0,
                            ),
                            boxShadow: focused
                                ? [
                                    BoxShadow(
                                      color: auroraCyan.withValues(alpha: 0.35),
                                      blurRadius: 16,
                                    ),
                                  ]
                                : [],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.settings_rounded,
                                size: 18,
                                color: focused ? auroraCyan : Colors.white,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Manage Profiles',
                                style: TextStyle(
                                  color: focused ? Colors.white : Colors.white70,
                                  fontSize: FloxTypography.bodyTitleSize,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          ExcludeFocus(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(36, 0, 36, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ValueListenableBuilder<FloxAppVersionInfo>(
                    valueListenable: FloxVersionService.instance.versionNotifier,
                    builder: (_, verInfo, _) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '◄► Move • OK Select',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.72),
                            fontSize: FloxTypography.subtitleSize,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                        if (kIsWeb) ...[
                          const SizedBox(width: 18),
                          GestureDetector(
                            onTap: () =>
                                FloxVersionService.showChangelogModal(context),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF34D399)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: const Color(0xFF34D399)
                                      .withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                '${verInfo.fullLabel} • Release Notes',
                                style: const TextStyle(
                                  color: Color(0xFF34D399),
                                  fontSize: FloxTypography.badgeSize,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'OmiaTV is free for private testing only — not for sale. Anyone asking for payment or activation fees is unauthorized.',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.56),
                      fontSize: FloxTypography.badgeSize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeckFanCarousel(Color auroraCyan) {
    final safeSelected = _selectedIndex.clamp(0, profiles.length - 1);
    final visibleIndices = <int>[];
    for (int i = 0; i < profiles.length; i++) {
      if ((i - safeSelected).abs() <= 2) {
        visibleIndices.add(i);
      }
    }
    // Paint farthest cards first so offset == 0 sits cleanly on top.
    visibleIndices.sort((a, b) {
      final da = (a - safeSelected).abs();
      final db = (b - safeSelected).abs();
      if (da != db) return db.compareTo(da);
      return a.compareTo(b);
    });

    return Focus(
      focusNode: _deckFocusNode,
      autofocus: true,
      onFocusChange: (focused) {
        if (mounted && _deckFocused != focused) {
          setState(() => _deckFocused = focused);
        }
      },
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent || profiles.isEmpty) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          if (_selectedIndex > 0) {
            setState(() => _selectedIndex = _selectedIndex - 1);
          }
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          if (_selectedIndex < profiles.length - 1) {
            setState(() => _selectedIndex = _selectedIndex + 1);
          }
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          _focusNodeSafe(_addProfileFocusNode);
          return KeyEventResult.handled;
        }
        if (isTvSelectKey(event.logicalKey)) {
          _openProfile(profiles[safeSelected]);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: SizedBox(
        height: 310,
        width: double.infinity,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            for (final index in visibleIndices)
              _buildDeckCard(
                profile: profiles[index],
                index: index,
                offset: index - safeSelected,
                auroraCyan: auroraCyan,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeckCard({
    required FloxProfile profile,
    required int index,
    required int offset,
    required Color auroraCyan,
  }) {
    final absOff = offset.abs();
    final isCenter = offset == 0;
    final isPressed = isCenter && _pressedProfileId == profile.id;
    final scale = isPressed
        ? 1.08
        : isCenter
            ? 1.12
            : (absOff == 1 ? 0.88 : 0.76);
    final angle = isCenter
        ? 0.0
        : (offset.sign * (absOff == 1 ? 0.085 : 0.122));
    final opacity = profile.isDisabled
        ? 0.42
        : isCenter
            ? 1.0
            : (absOff == 1 ? 0.72 : 0.48);
    final dx = offset == 0
        ? 0.0
        : offset * (absOff == 1 ? 152.0 : 138.0);
    final dy = absOff == 0 ? 0.0 : (absOff == 1 ? 14.0 : 28.0);
    final showGlow = isCenter && _deckFocused;

    return AnimatedPositioned(
      key: ValueKey('deck_card_${profile.id}'),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      left: 0,
      right: 0,
      top: 22 + dy,
      child: Center(
        child: Transform.translate(
          offset: Offset(dx, 0),
          child: AnimatedScale(
            scale: scale,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            child: AnimatedRotation(
              turns: angle / (2 * math.pi),
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: opacity,
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                child: GestureDetector(
                  onTap: () {
                    if (isCenter) {
                      _openProfile(profile);
                    } else {
                      _focusNodeSafe(_deckFocusNode);
                      setState(() => _selectedIndex = index);
                    }
                  },
                  child: RepaintBoundary(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      width: 196,
                      height: 246,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: showGlow
                              ? [
                                  const Color(0xFF142447),
                                  const Color(0xFF0D1730),
                                ]
                              : [
                                  const Color(0xFF101933),
                                  const Color(0xFF0A1124),
                                ],
                        ),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: showGlow
                              ? auroraCyan
                              : Colors.white.withValues(alpha: 0.14),
                          width: showGlow ? 2.6 : 1.0,
                        ),
                        boxShadow: showGlow
                            ? [
                                BoxShadow(
                                  color: auroraCyan.withValues(alpha: 0.42),
                                  blurRadius: 28,
                                  spreadRadius: 2,
                                ),
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.65),
                                  blurRadius: 20,
                                  offset: const Offset(0, 10),
                                ),
                              ]
                            : [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.55),
                                  blurRadius: 16,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                      ),
                      child: Column(
                        children: [
                          Expanded(
                            child: _ProfileOrbAvatar(
                              profile: profile,
                              size: 146,
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            profile.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.2,
                            ),
                          ),
                          if (profile.hasPin) ...[
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFFBBF24)
                                      .withValues(alpha: 0.5),
                                ),
                              ),
                              child: const Text(
                                '🔒 PIN Required',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Color(0xFFFBBF24),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ] else if (profile.isDisabled) ...[
                            const SizedBox(height: 6),
                            const Text(
                              'DISABLED',
                              style: TextStyle(
                                color: Color(0xFFF87171),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildManageView() {
    return Stack(
      children: [
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 20, 32, 8),
              child: Row(
                children: [
                  FloxTvFocusable(
                    focusNode: _manageBackNode,
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      setState(() => manageView = false);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        _focusNodeSafe(
                          profiles.isNotEmpty
                              ? _deckFocusNode
                              : _addProfileFocusNode,
                        );
                      });
                    },
                    onKeyEvent: (_, event) {
                      if (event is KeyDownEvent &&
                          event.logicalKey == LogicalKeyboardKey.arrowDown &&
                          profiles.isNotEmpty) {
                        _focusNodeSafe(_rowNodeFor(profiles.first.id));
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    builder: (_, focused) => Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: focused
                            ? kFloxTvFocusFill
                            : Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: focused ? kFloxTvAccent : Colors.white12,
                          width: focused ? 2.0 : 1.0,
                        ),
                        boxShadow: focused ? kFloxTvDoubleRingShadows : null,
                      ),
                      child: Icon(
                        Icons.arrow_back_rounded,
                        size: 18,
                        color: focused ? kFloxTvInvertedText : Colors.white,
                      ),
                    ),
                  ),
                  const Expanded(
                    child: Center(
                      child: Text(
                        'Profiles',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.screenTitleSize,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.admin_panel_settings_outlined,
                      size: 18,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 12, 28, 72),
                    child: ListView.separated(
                      itemCount: profiles.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final p = profiles[index];
                        final canMoveUp = index > 0;
                        final canMoveDown = index < profiles.length - 1;
                        return KeyedSubtree(
                          key: ValueKey('manage_profile_${p.id}'),
                          child: Row(
                            children: [
                              Expanded(
                                child: FloxTvFocusable(
                                  focusNode: _rowNodeFor(p.id),
                                  autofocus: index == 0,
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () => _openManageActionModal(index),
                                  onKeyEvent: (_, event) {
                                    if (event is! KeyDownEvent &&
                                        event is! KeyRepeatEvent) {
                                      return KeyEventResult.ignored;
                                    }
                                    if (event.logicalKey ==
                                        LogicalKeyboardKey.arrowRight) {
                                      if (canMoveUp) {
                                        _focusNodeSafe(_upNodeFor(p.id));
                                      } else if (canMoveDown) {
                                        _focusNodeSafe(_downNodeFor(p.id));
                                      }
                                      return KeyEventResult.handled;
                                    }
                                    if (event.logicalKey ==
                                        LogicalKeyboardKey.arrowUp) {
                                      if (index > 0) {
                                        _focusNodeSafe(
                                          _rowNodeFor(profiles[index - 1].id),
                                        );
                                      } else {
                                        _focusNodeSafe(_manageBackNode);
                                      }
                                      return KeyEventResult.handled;
                                    }
                                    if (event.logicalKey ==
                                        LogicalKeyboardKey.arrowDown) {
                                      if (index + 1 < profiles.length) {
                                        _focusNodeSafe(
                                          _rowNodeFor(profiles[index + 1].id),
                                        );
                                      } else {
                                        _focusNodeSafe(_manageCreateNode);
                                      }
                                      return KeyEventResult.handled;
                                    }
                                    return KeyEventResult.ignored;
                                  },
                                  builder: (context, focused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: focused
                                          ? const Color(0xFF162032)
                                          : const Color(0xFF111520),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: focused
                                            ? _accentSky
                                            : Colors.white12,
                                        width: focused ? 2.0 : 1.0,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        _ProfileOrbAvatar(
                                          profile: p,
                                          size: 46,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                p.name,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: FloxTypography
                                                      .bodyTitleSize,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                '${p.role.name.toUpperCase()} • ${p.hasPin ? 'PIN Locked • Full Access' : 'No PIN • Parental Safe'}${p.isDisabled ? ' • DISABLED' : ''}',
                                                style: TextStyle(
                                                  color: p.isDisabled
                                                      ? const Color(0xFFF87171)
                                                      : (p.hasPin
                                                          ? const Color(
                                                              0xFFFBBF24)
                                                          : const Color(
                                                              0xFF34D399)),
                                                  fontSize: FloxTypography
                                                      .subtitleSize,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Icon(
                                          Icons.more_horiz_rounded,
                                          color: focused
                                              ? _accentSky
                                              : Colors.white54,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FloxTvFocusable(
                                focusNode: _upNodeFor(p.id),
                                borderRadius: BorderRadius.circular(10),
                                onTap: canMoveUp
                                    ? () => _moveProfile(
                                          index,
                                          -1,
                                          focusTarget: 'up',
                                        )
                                    : null,
                                onKeyEvent: (_, event) {
                                  if (event is! KeyDownEvent &&
                                      event is! KeyRepeatEvent) {
                                    return KeyEventResult.ignored;
                                  }
                                  if (event.logicalKey ==
                                      LogicalKeyboardKey.arrowLeft) {
                                    _focusNodeSafe(_rowNodeFor(p.id));
                                    return KeyEventResult.handled;
                                  }
                                  if (event.logicalKey ==
                                      LogicalKeyboardKey.arrowRight) {
                                    if (canMoveDown) {
                                      _focusNodeSafe(_downNodeFor(p.id));
                                    } else {
                                      _focusNodeSafe(_manageCreateNode);
                                    }
                                    return KeyEventResult.handled;
                                  }
                                  if (event.logicalKey ==
                                      LogicalKeyboardKey.arrowUp) {
                                    for (int j = index - 1; j >= 0; j--) {
                                      if (j > 0) {
                                        _focusNodeSafe(
                                          _upNodeFor(profiles[j].id),
                                        );
                                        return KeyEventResult.handled;
                                      }
                                    }
                                    _focusNodeSafe(_manageBackNode);
                                    return KeyEventResult.handled;
                                  }
                                  if (event.logicalKey ==
                                      LogicalKeyboardKey.arrowDown) {
                                    if (index + 1 < profiles.length) {
                                      final nextId = profiles[index + 1].id;
                                      _focusNodeSafe(_upNodeFor(nextId));
                                    } else {
                                      _focusNodeSafe(_manageCreateNode);
                                    }
                                    return KeyEventResult.handled;
                                  }
                                  return KeyEventResult.ignored;
                                },
                                builder: (_, focused) => Container(
                                  width: 40,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: focused
                                        ? kFloxTvFocusFill
                                        : const Color(0xFF111520),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: focused
                                          ? _accentSky
                                          : Colors.white12,
                                      width: focused ? 2.0 : 1.0,
                                    ),
                                    boxShadow: focused
                                        ? kFloxTvDoubleRingShadows
                                        : null,
                                  ),
                                  child: Icon(
                                    Icons.arrow_upward_rounded,
                                    size: 18,
                                    color: !canMoveUp
                                        ? (focused
                                            ? kFloxTvInvertedText
                                                .withValues(alpha: 0.35)
                                            : Colors.white12)
                                        : (focused
                                            ? kFloxTvInvertedText
                                            : Colors.white70),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              FloxTvFocusable(
                                focusNode: _downNodeFor(p.id),
                                borderRadius: BorderRadius.circular(10),
                                onTap: canMoveDown
                                    ? () => _moveProfile(
                                          index,
                                          1,
                                          focusTarget: 'down',
                                        )
                                    : null,
                                onKeyEvent: (_, event) {
                                  if (event is! KeyDownEvent &&
                                      event is! KeyRepeatEvent) {
                                    return KeyEventResult.ignored;
                                  }
                                  if (event.logicalKey ==
                                      LogicalKeyboardKey.arrowLeft) {
                                    if (canMoveUp) {
                                      _focusNodeSafe(_upNodeFor(p.id));
                                    } else {
                                      _focusNodeSafe(_rowNodeFor(p.id));
                                    }
                                    return KeyEventResult.handled;
                                  }
                                  if (event.logicalKey ==
                                      LogicalKeyboardKey.arrowRight) {
                                    _focusNodeSafe(_manageCreateNode);
                                    return KeyEventResult.handled;
                                  }
                                  if (event.logicalKey ==
                                      LogicalKeyboardKey.arrowUp) {
                                    if (index > 0) {
                                      _focusNodeSafe(
                                        _downNodeFor(profiles[index - 1].id),
                                      );
                                    } else {
                                      _focusNodeSafe(_manageBackNode);
                                    }
                                    return KeyEventResult.handled;
                                  }
                                  if (event.logicalKey ==
                                      LogicalKeyboardKey.arrowDown) {
                                    for (int j = index + 1;
                                        j < profiles.length;
                                        j++) {
                                      if (j < profiles.length - 1) {
                                        _focusNodeSafe(
                                          _downNodeFor(profiles[j].id),
                                        );
                                        return KeyEventResult.handled;
                                      }
                                    }
                                    _focusNodeSafe(_manageCreateNode);
                                    return KeyEventResult.handled;
                                  }
                                  return KeyEventResult.ignored;
                                },
                                builder: (_, focused) => Container(
                                  width: 40,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: focused
                                        ? kFloxTvFocusFill
                                        : const Color(0xFF111520),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: focused
                                          ? _accentSky
                                          : Colors.white12,
                                      width: focused ? 2.0 : 1.0,
                                    ),
                                    boxShadow: focused
                                        ? kFloxTvDoubleRingShadows
                                        : null,
                                  ),
                                  child: Icon(
                                    Icons.arrow_downward_rounded,
                                    size: 18,
                                    color: !canMoveDown
                                        ? (focused
                                            ? kFloxTvInvertedText
                                                .withValues(alpha: 0.35)
                                            : Colors.white12)
                                        : (focused
                                            ? kFloxTvInvertedText
                                            : Colors.white70),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        Positioned(
          right: 32,
          bottom: 24,
          child: FloxTvFocusable(
            focusNode: _manageCreateNode,
            borderRadius: BorderRadius.circular(24),
            onTap: () => _openThreeColumnEditor(),
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                return KeyEventResult.ignored;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowUp ||
                  event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                if (profiles.isNotEmpty) {
                  final last = profiles.last;
                  if (profiles.length > 1) {
                    _focusNodeSafe(_upNodeFor(last.id));
                  } else {
                    _focusNodeSafe(_rowNodeFor(last.id));
                  }
                } else {
                  _focusNodeSafe(_manageBackNode);
                }
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
                  event.logicalKey == LogicalKeyboardKey.arrowRight) {
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            builder: (_, focused) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              decoration: BoxDecoration(
                color: focused ? Colors.white : const Color(0xFFF43F5E),
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFF43F5E).withValues(alpha: 0.35),
                    blurRadius: 16,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.add_rounded,
                    size: 17,
                    color: focused ? _bgDark : Colors.white,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Create',
                    style: TextStyle(
                      color: focused ? _bgDark : Colors.white,
                      fontSize: FloxTypography.bodyTitleSize,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// =========================================================================
// 3-COLUMN EDIT PROFILE SCREEN (PROFILE / PAGES / ACCESS / LOCK / DATA + SAVE)
// =========================================================================
class FloxEditProfileScreen extends StatefulWidget {
  final FloxProfile profile;
  final bool isNew;

  const FloxEditProfileScreen({
    super.key,
    required this.profile,
    this.isNew = false,
  });

  @override
  State<FloxEditProfileScreen> createState() => _FloxEditProfileScreenState();
}

class _FloxEditProfileScreenState extends State<FloxEditProfileScreen> {
  static const List<String> _tabs = ['PROFILE', 'PAGES', 'ACCESS', 'LOCK', 'DATA'];
  int _selectedTab = 0;

  late final TextEditingController _nameCtrl;
  late final TextEditingController _pinCtrl;
  late final TextEditingController _customUrlCtrl;
  late FloxProfile _draft;
  late Map<String, bool> _pages;
  late Map<String, bool> _abilities;
  late List<String> _allowedAddons;
  late List<String> _allowedConnections;
  _AvatarCategory _avatarCategory = _AvatarCategory.characters;
  String? _customUrlStatus;
  bool _customUrlError = false;
  bool _canDelete = true;
  List<FloxProfile> _allProfiles = const [];

  @override
  void initState() {
    super.initState();
    _draft = widget.profile;
    _nameCtrl = TextEditingController(text: _draft.name);
    _pinCtrl = TextEditingController(text: _draft.pin ?? '');
    _customUrlCtrl = TextEditingController(
      text: _isRemoteAvatarUrl(_draft.customAvatarPath)
          ? _draft.customAvatarPath.trim()
          : '',
    );
    _avatarCategory =
        _resolveAvatarPreset(_draft.avatarId, _draft.iconCodePoint).category;
    _pages = Map<String, bool>.from(_draft.pagesConfig);
    _abilities = Map<String, bool>.from(_draft.abilities);
    _allowedAddons = _draft.allowedAddonIds.isNotEmpty
        ? List<String>.from(_draft.allowedAddonIds)
        : AddonsRegistry.sharedStremioAddons
            .where((a) => a.isInstalled)
            .map((a) => a.id)
            .toList();
    _allowedConnections = _draft.allowedConnectionIds.isNotEmpty
        ? List<String>.from(_draft.allowedConnectionIds)
        : FloxSettingsStore.connections.map((c) => c.id).toList();
    if (!widget.isNew) {
      unawaited(_loadDeleteEligibility());
    }
  }

  Future<void> _loadDeleteEligibility() async {
    final all = await FloxProfileStorage.loadProfiles(allowEmpty: true);
    if (!mounted) return;
    setState(() {
      _allProfiles = all;
      _canDelete = true;
    });
  }

  Future<void> _handleDeleteProfile() async {
    if (widget.isNew || !_canDelete) return;
    final all = _allProfiles.isNotEmpty
        ? _allProfiles
        : await FloxProfileStorage.loadProfiles(allowEmpty: true);
    if (!mounted) return;

    final confirmed = await _showDeleteProfileConfirmDialog(
      context: context,
      profile: widget.profile,
      isLastProfile: all.length <= 1,
    );
    if (!confirmed || !mounted) return;

    final deleted = await FloxProfileStorage.deleteProfile(widget.profile.id);
    if (deleted && mounted) {
      Navigator.of(context).pop(null);
    }
  }

  final FocusNode _nameFocus = FocusNode();
  final FocusNode _customUrlFocus = FocusNode();
  final FocusNode _pinFocus = FocusNode();
  final FocusNode _saveFocus = FocusNode();
  final FocusNode _deleteFocus = FocusNode();

  void _applyCustomAvatarUrl([String? rawInput]) {
    final raw = (rawInput ?? _customUrlCtrl.text).trim();
    if (raw.isEmpty) {
      setState(() {
        _draft = _draft.copyWith(customAvatarPath: '');
        _customUrlStatus = 'Using selected illustrated avatar.';
        _customUrlError = false;
      });
      return;
    }
    if (!_isRemoteAvatarUrl(raw)) {
      setState(() {
        _customUrlStatus = 'Enter a valid http:// or https:// image URL.';
        _customUrlError = true;
      });
      return;
    }
    setState(() {
      _draft = _draft.copyWith(customAvatarPath: raw);
      _customUrlStatus =
          'Custom URL applied (falls back to selected avatar if load fails).';
      _customUrlError = false;
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _pinCtrl.dispose();
    _customUrlCtrl.dispose();
    _nameFocus.dispose();
    _customUrlFocus.dispose();
    _pinFocus.dispose();
    _saveFocus.dispose();
    _deleteFocus.dispose();
    super.dispose();
  }

  FloxProfile _buildUpdatedProfile() {
    final name = _nameCtrl.text.trim().isEmpty ? _draft.name : _nameCtrl.text.trim();
    final pin = _pinCtrl.text.trim();
    final roleLabel = switch (_draft.role) {
      ProfileRole.admin => 'Admin • Full Access',
      ProfileRole.member => 'Member',
      ProfileRole.kid => 'Kid • PG & Family',
    };
    return _draft.copyWith(
      name: name,
      tag: roleLabel,
      pin: pin.isEmpty ? null : pin,
      clearPin: pin.isEmpty,
      pagesConfig: _pages,
      abilities: _abilities,
      allowedAddonIds: _allowedAddons,
      allowedConnectionIds: _allowedConnections,
    );
  }

  Future<void> _pickCustomAvatarFile() async {
    final files = <FloxTvOption<String>>[
      const FloxTvOption(
        value: '',
        label: 'Use Vector Preset Avatar',
        subtitle: 'Clear custom image / GIF override',
      ),
    ];

    if (!kIsWeb) {
      final found = flox_io.listLocalFiles(
        const [
          '/sdcard/Download',
          '/storage/emulated/0/Download',
          '/sdcard/Pictures',
          '/storage/emulated/0/Pictures',
        ],
        const ['.png', '.jpg', '.jpeg', '.gif', '.webp'],
      );
      for (final f in found) {
        files.add(
          FloxTvOption(
            value: f.path,
            label: f.name,
            subtitle: f.path,
          ),
        );
      }
    }

    final chosen = await showFloxTvPickerModal<String>(
      context: context,
      title: 'Custom Avatar Image / GIF',
      currentValue: _draft.customAvatarPath,
      options: files.take(20).toList(),
    );
    if (chosen != null && mounted) {
      setState(() {
        _draft = _draft.copyWith(customAvatarPath: chosen);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _buildUpdatedProfile();
    final accent = Color(preview.color2Value);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) return;
        Navigator.of(context).pop();
      },
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
            if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) {
              return KeyEventResult.handled;
            }
            Navigator.of(context).pop();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Scaffold(
      backgroundColor: FloxExtendedSettingsStore.effectiveBackground,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 22, 28, 18),
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    FloxTvFocusable(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => Navigator.of(context).pop(),
                      builder: (_, focused) => Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: focused
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.arrow_back_rounded,
                          size: 18,
                          color: focused ? const Color(0xFF090B10) : Colors.white,
                        ),
                      ),
                    ),
                    const Expanded(
                      child: Center(
                        child: Text(
                          'Edit profile',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.screenTitleSize,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 38),
                  ],
                ),
                const SizedBox(height: 18),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // COLUMN 1: CATEGORY TABS + SAVE BUTTON
                      SizedBox(
                        width: 175,
                        child: Column(
                          children: [
                            for (int i = 0; i < _tabs.length; i++) ...[
                              FloxTvFocusable(
                                autofocus: i == 0,
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => setState(() => _selectedTab = i),
                                builder: (context, focused) {
                                  final selected = _selectedTab == i;
                                  return Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 11,
                                    ),
                                    decoration: BoxDecoration(
                                      color: focused
                                          ? Colors.white
                                          : (selected
                                              ? accent.withValues(alpha: 0.16)
                                              : const Color(0xFF111520)),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: focused
                                            ? Colors.white
                                            : (selected
                                                ? accent.withValues(alpha: 0.5)
                                                : Colors.white12),
                                        width: focused ? 2.0 : 1.0,
                                      ),
                                    ),
                                    child: Text(
                                      _tabs[i],
                                      style: TextStyle(
                                        color: focused
                                            ? const Color(0xFF090B10)
                                            : (selected
                                                ? Colors.white
                                                : Colors.white70),
                                        fontSize: FloxTypography.bodyTitleSize,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.9,
                                      ),
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 7),
                            ],
                            const Spacer(),
                            FloxTvFocusable(
                              focusNode: _saveFocus,
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => Navigator.of(context).pop(preview),
                              builder: (context, focused) => Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                decoration: BoxDecoration(
                                  color: focused ? Colors.white : accent,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                      color: Color(0xFF090B10),
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      'SAVE',
                                      style: TextStyle(
                                        color: Color(0xFF090B10),
                                        fontSize: FloxTypography.bodyTitleSize,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 1.2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (!widget.isNew) ...[
                              const SizedBox(height: 8),
                              FloxTvFocusable(
                                focusNode: _deleteFocus,
                                autofocus: false,
                                borderRadius: BorderRadius.circular(10),
                                onTap: _canDelete ? _handleDeleteProfile : null,
                                builder: (context, focused) {
                                  const danger = Color(0xFFEF4444);
                                  final borderColor = !_canDelete
                                      ? Colors.white12
                                      : (focused
                                          ? const Color(0xFFFCA5A5)
                                          : danger.withValues(alpha: 0.65));
                                  final bgColor = !_canDelete
                                      ? const Color(0xFF111520)
                                      : (focused
                                          ? danger.withValues(alpha: 0.28)
                                          : danger.withValues(alpha: 0.12));
                                  final fgColor = !_canDelete
                                      ? Colors.white30
                                      : (focused
                                          ? Colors.white
                                          : const Color(0xFFF87171));
                                  return Container(
                                    width: double.infinity,
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 10),
                                    decoration: BoxDecoration(
                                      color: bgColor,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: borderColor,
                                        width: focused && _canDelete ? 2.0 : 1.0,
                                      ),
                                      boxShadow: focused && _canDelete
                                          ? [
                                              BoxShadow(
                                                color: danger.withValues(
                                                    alpha: 0.45),
                                                blurRadius: 12,
                                              ),
                                            ]
                                          : null,
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.delete_outline_rounded,
                                          size: 15,
                                          color: fgColor,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          'Delete Profile',
                                          style: TextStyle(
                                            color: fgColor,
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.4,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 18),
                      // COLUMN 2: CLEAN PREVIEW CARD (NO LIVE PREVIEW HEADER)
                      ExcludeFocus(
                        child: Container(
                          width: 215,
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: const Color(0xFF111520),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: Colors.white12,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _FloxAnimatedAvatar(
                                avatarId: preview.avatarId,
                                color1Value: preview.color1Value,
                                color2Value: preview.color2Value,
                                iconCodePoint: preview.iconCodePoint,
                                customAvatarPath: preview.customAvatarPath,
                                size: 108,
                                borderRadius: BorderRadius.circular(22),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                preview.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: FloxTypography.sectionHeaderSize,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  switch (preview.role) {
                                    ProfileRole.admin => 'Admin',
                                    ProfileRole.member => 'Member',
                                    ProfileRole.kid => 'Kid',
                                  },
                                  style: TextStyle(
                                    color: accent,
                                    fontSize: FloxTypography.subtitleSize,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 18),
                      // COLUMN 3: TAB-SPECIFIC CONTROLS
                      Expanded(
                        child: ListView(
                          children: switch (_selectedTab) {
                            0 => _buildProfileTab(),
                            1 => _buildPagesTab(),
                            2 => _buildAccessTab(),
                            3 => _buildLockTab(),
                            _ => _buildDataTab(preview),
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    ),
    );
  }

  List<Widget> _buildProfileTab() {
    final categoryAvatars = kFloxAvatarPresets
        .where((a) => a.category == _avatarCategory)
        .toList(growable: false);

    return [
      _sectionHeading('Choose an avatar'),
      const SizedBox(height: 8),
      // Category tabs: Characters / Stylized / Icons
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(
          children: [
            for (final cat in _AvatarCategory.values) ...[
              FloxTvFocusable(
                borderRadius: BorderRadius.circular(18),
                onTap: () => setState(() => _avatarCategory = cat),
                builder: (_, focused) {
                  final selected = _avatarCategory == cat;
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? const Color(0xFF38BDF8)
                              .withValues(alpha: focused ? 0.34 : 0.22)
                          : (focused
                              ? const Color(0xFF1A2438)
                              : const Color(0xFF111520)),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: focused
                            ? const Color(0xFF38BDF8)
                            : (selected
                                ? const Color(0xFF38BDF8)
                                    .withValues(alpha: 0.72)
                                : Colors.white12),
                        width: focused ? 2.2 : 1.0,
                      ),
                    ),
                    child: Text(
                      cat.label,
                      style: TextStyle(
                        color: selected || focused
                            ? Colors.white
                            : Colors.white70,
                        fontSize: FloxTypography.subtitleSize,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
      const SizedBox(height: 12),
      GridView.count(
        crossAxisCount: 5,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.88,
        children: [
          for (final av in categoryAvatars)
            FloxTvFocusable(
              scaleOnFocus: 1.06,
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() {
                _draft = _draft.copyWith(
                  avatarId: av.id,
                  iconCodePoint: av.icon.codePoint,
                  customAvatarPath: '',
                );
                _customUrlCtrl.clear();
                _customUrlStatus = null;
                _customUrlError = false;
              }),
              builder: (_, f) {
                final selected =
                    _draft.avatarId == av.id && _draft.customAvatarPath.isEmpty;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: f
                        ? const Color(0xFF162032)
                        : (selected
                            ? const Color(0xFF38BDF8).withValues(alpha: 0.16)
                            : const Color(0xFF111520)),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: f || selected
                          ? const Color(0xFF38BDF8)
                          : Colors.white12,
                      width: f ? 2.4 : (selected ? 1.8 : 1.0),
                    ),
                    boxShadow: f
                        ? [
                            BoxShadow(
                              color: const Color(0xFF38BDF8)
                                  .withValues(alpha: 0.3),
                              blurRadius: 12,
                            ),
                          ]
                        : null,
                  ),
                  child: Column(
                    children: [
                      Expanded(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: _FloxAnimatedAvatar(
                            avatarId: av.id,
                            color1Value: _draft.color1Value,
                            color2Value: _draft.color2Value,
                            iconCodePoint: av.icon.codePoint,
                            size: 64,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        av.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected || f ? Colors.white : Colors.white70,
                          fontSize: 10.5,
                          fontWeight:
                              selected || f ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
      const SizedBox(height: 14),
      _sectionHeading('Color & Gradient'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final sw in kFloxProfileSwatches)
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(20),
              onTap: () => setState(() {
                _draft = _draft.copyWith(
                  color1Value: sw.c1,
                  color2Value: sw.c2,
                );
              }),
              builder: (_, focused) {
                final active =
                    _draft.color1Value == sw.c1 && _draft.color2Value == sw.c2;
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(sw.c1), Color(sw.c2)],
                    ),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: focused || active ? Colors.white : Colors.white24,
                      width: focused || active ? 2.0 : 1.0,
                    ),
                  ),
                  child: Text(
                    sw.label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.subtitleSize,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                );
              },
            ),
        ],
      ),
      const SizedBox(height: 16),
      _sectionHeading('IDENTITY'),
      const SizedBox(height: 6),
      FloxTvDialogTextField(
        controller: _nameCtrl,
        focusNode: _nameFocus,
        nextFocusNode: _saveFocus,
        textInputAction: TextInputAction.done,
        labelText: 'Name',
        onSubmittedExtra: (_) => setState(() {}),
      ),
      const SizedBox(height: 16),
      _sectionHeading('ROLE'),
      const SizedBox(height: 8),
      for (final roleSpec in const [
        (role: ProfileRole.admin, title: 'Admin', desc: 'Full control'),
        (
          role: ProfileRole.member,
          title: 'Member',
          desc: 'No profile management',
        ),
        (role: ProfileRole.kid, title: 'Kid', desc: 'Limited content'),
      ]) ...[
        FloxTvFocusable(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _draft = _draft.copyWith(role: roleSpec.role)),
          builder: (c, f) {
            final active = _draft.role == roleSpec.role;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: f
                    ? const Color(0xFF162032)
                    : (active
                        ? Color(_draft.color2Value).withValues(alpha: 0.16)
                        : const Color(0xFF111520)),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: f || active
                      ? Color(_draft.color2Value)
                      : Colors.white12,
                  width: f ? 2.0 : 1.0,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          roleSpec.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.bodyTitleSize,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          roleSpec.desc,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: FloxTypography.subtitleSize,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (active)
                    Icon(
                      Icons.check_circle_rounded,
                      size: 17,
                      color: Color(_draft.color2Value),
                    ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 6),
      ],
      const SizedBox(height: 14),
      _sectionHeading('Custom Avatar URL (Optional)'),
      const SizedBox(height: 6),
      Row(
        children: [
          Expanded(
            child: FloxTvDialogTextField(
              controller: _customUrlCtrl,
              focusNode: _customUrlFocus,
              nextFocusNode: _saveFocus,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              hintText: 'https://example.com/avatar.png',
              prefixIcon: Icons.link_rounded,
              onSubmittedExtra: _applyCustomAvatarUrl,
            ),
          ),
          const SizedBox(width: 8),
          FloxTvFocusable(
            borderRadius: BorderRadius.circular(10),
            onTap: _applyCustomAvatarUrl,
            builder: (_, focused) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              decoration: BoxDecoration(
                color: focused
                    ? const Color(0xFF38BDF8)
                    : const Color(0xFF162032),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: const Color(0xFF38BDF8).withValues(alpha: 0.7),
                ),
              ),
              child: Text(
                'Apply',
                style: TextStyle(
                  color: focused ? const Color(0xFF090B10) : Colors.white,
                  fontSize: FloxTypography.subtitleSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          if (_draft.customAvatarPath.trim().isNotEmpty ||
              _customUrlCtrl.text.trim().isNotEmpty) ...[
            const SizedBox(width: 6),
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                _customUrlCtrl.clear();
                _applyCustomAvatarUrl('');
              },
              builder: (_, focused) => Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
                decoration: BoxDecoration(
                  color: focused
                      ? const Color(0xFF7F1D1D)
                      : const Color(0xFF141824),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: focused
                        ? const Color(0xFFFCA5A5)
                        : Colors.white24,
                  ),
                ),
                child: const Text(
                  'Clear',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: FloxTypography.subtitleSize,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
      if (_customUrlStatus != null) ...[
        const SizedBox(height: 5),
        Text(
          _customUrlStatus!,
          style: TextStyle(
            color: _customUrlError
                ? const Color(0xFFF87171)
                : const Color(0xFF34D399),
            fontSize: FloxTypography.badgeSize,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
      if (!kIsWeb) ...[
        const SizedBox(height: 10),
        FloxTvFocusable(
          borderRadius: BorderRadius.circular(10),
          onTap: _pickCustomAvatarFile,
          builder: (c, f) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: f ? const Color(0xFF162032) : const Color(0xFF111520),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: f ? const Color(0xFF38BDF8) : Colors.white24,
              ),
            ),
            child: const Row(
              children: [
                Icon(Icons.image_search_rounded, size: 17, color: Colors.white),
                SizedBox(width: 8),
                Text(
                  'Choose local image or GIF (this device only)',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: FloxTypography.subtitleSize,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ];
  }

  List<Widget> _buildPagesTab() {
    const pageMeta = [
      ('keywordSearch', 'Keyword Search', 'Universal movie, series & channel search'),
      ('floxTv', 'OmiaTV', 'Cinemeta & TMDB personalized home & catalogs'),
      ('liveTv', 'Live TV', 'IPTV channels, Xtream, Stalker & EPG guide'),
      ('youtube', 'YouTube Trailers', 'In-app & external trailer launch integration'),
    ];
    return [
      _sectionHeading('VISIBLE NAVIGATION PAGES'),
      const SizedBox(height: 8),
      for (final p in pageMeta) ...[
        _boolRow(
          title: p.$2,
          subtitle: p.$3,
          value: _pages[p.$1] ?? true,
          onToggle: () => setState(() => _pages[p.$1] = !(_pages[p.$1] ?? true)),
        ),
        const SizedBox(height: 8),
      ],
    ];
  }

  List<Widget> _buildAccessTab() {
    const abilitiesMeta = [
      ('downloadRecord', 'Download & Record', 'Save streams or DVR live channels'),
      ('remote', 'Remote Phone Config', 'Allow mobile QR pairing overrides'),
      ('manageOwnSources', 'Manage Own Sources', 'Edit playlists, debrid & addons'),
      ('cloudFiles', 'Cloud Files Access', 'Browse WebDAV / media server mounts'),
    ];
    final installedAddons =
        AddonsRegistry.sharedStremioAddons.where((a) => a.isInstalled).toList();

    return [
      _sectionHeading('ABILITIES & PERMISSIONS'),
      const SizedBox(height: 8),
      for (final a in abilitiesMeta) ...[
        _boolRow(
          title: a.$2,
          subtitle: a.$3,
          value: _abilities[a.$1] ?? true,
          onToggle: () =>
              setState(() => _abilities[a.$1] = !(_abilities[a.$1] ?? true)),
        ),
        const SizedBox(height: 8),
      ],
      const SizedBox(height: 6),
      _sectionHeading(
        _draft.role == ProfileRole.kid
            ? 'CONTENT FILTER: PG / FAMILY SAFE ENFORCED'
            : (_pinCtrl.text.trim().length == 4
                ? 'CONTENT FILTER: PIN LOCKED • FULL ACCESS ON UNLOCK'
                : 'CONTENT FILTER: NO PIN • PARENTAL SAFE ENFORCED'),
      ),
      const SizedBox(height: 10),
      if (installedAddons.isNotEmpty) ...[
        _sectionHeading('ALLOWED ADDONS'),
        const SizedBox(height: 6),
        for (final addon in installedAddons) ...[
          _boolRow(
            title: addon.name,
            subtitle: addon.categoryLabel,
            value: _allowedAddons.contains(addon.id),
            onToggle: () => setState(() {
              if (_allowedAddons.contains(addon.id)) {
                _allowedAddons.remove(addon.id);
              } else {
                _allowedAddons.add(addon.id);
              }
            }),
          ),
          const SizedBox(height: 6),
        ],
      ],
      const SizedBox(height: 6),
      _sectionHeading('ALLOWED CONNECTIONS'),
      const SizedBox(height: 6),
      for (final conn in FloxSettingsStore.connections.take(5)) ...[
        _boolRow(
          title: conn.name,
          subtitle: conn.subtitle,
          value: _allowedConnections.contains(conn.id),
          onToggle: () => setState(() {
            if (_allowedConnections.contains(conn.id)) {
              _allowedConnections.remove(conn.id);
            } else {
              _allowedConnections.add(conn.id);
            }
          }),
        ),
        const SizedBox(height: 6),
      ],
    ];
  }

  List<Widget> _buildLockTab() {
    return [
      _sectionHeading('PIN PROTECTION & RESUME LOCK'),
      const SizedBox(height: 8),
      FloxTvDialogTextField(
        controller: _pinCtrl,
        focusNode: _pinFocus,
        nextFocusNode: _saveFocus,
        keyboardType: TextInputType.number,
        obscureText: true,
        textInputAction: TextInputAction.done,
        labelText: '4-Digit Numeric PIN (Leave empty for Parental Safe)',
        onSubmittedExtra: (_) => setState(() {}),
      ),
      if (_pinCtrl.text.trim().isNotEmpty) ...[
        const SizedBox(height: 8),
        FloxTvFocusable(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _pinCtrl.clear()),
          builder: (_, focused) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: focused
                  ? const Color(0xFF7F1D1D)
                  : const Color(0xFF141824),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFF87171)),
            ),
            child: const Text(
              'Remove PIN (Switch to Parental Safe)',
              style: TextStyle(
                color: Color(0xFFF87171),
                fontSize: FloxTypography.subtitleSize,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
      const SizedBox(height: 10),
      _boolRow(
        title: 'Lock Profile on App Resume',
        subtitle: 'Require PIN again whenever Fire TV wakes from sleep',
        value: _draft.lockOnResume,
        onToggle: () => setState(
          () => _draft = _draft.copyWith(lockOnResume: !_draft.lockOnResume),
        ),
      ),
      const SizedBox(height: 10),
      _sectionHeading('AUTO-LOCK DELAY'),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [0, 5, 15, 30, 60].map((mins) {
          final active = _draft.autoLockMinutes == mins;
          return FloxTvFocusable(
            borderRadius: BorderRadius.circular(8),
            onTap: () =>
                setState(() => _draft = _draft.copyWith(autoLockMinutes: mins)),
            builder: (c, f) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: f
                    ? const Color(0xFF162032)
                    : (active
                        ? const Color(0xFF38BDF8).withValues(alpha: 0.2)
                        : const Color(0xFF111520)),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: f || active ? const Color(0xFF38BDF8) : Colors.white12,
                ),
              ),
              child: Text(
                mins == 0 ? 'Off' : '$mins min',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.subtitleSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    ];
  }

  List<Widget> _buildDataTab(FloxProfile preview) {
    return [
      _sectionHeading('Profile data'),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF111520),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Diagnostics: Registry, generation and lease state',
              style: TextStyle(
                color: Colors.white,
                fontSize: FloxTypography.bodyTitleSize,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Profile ID: ${preview.id}\n'
              'Registry Revision: r${FloxExtendedSettingsStore.revision.value + 1}\n'
              'Session Lease: Active • Auto-Lock ${preview.autoLockMinutes == 0 ? 'Off' : '${preview.autoLockMinutes}m'}\n'
              'Allowed Addons: ${_allowedAddons.length}\n'
              'Allowed Connections: ${_allowedConnections.length}\n'
              'Active IPTV Playlists: ${FloxSettingsStore.iptvSources.length}\n'
              'Device Label: ${FloxSettingsStore.linkedDeviceLabel}',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.78),
                fontSize: FloxTypography.bodyTitleSize,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      FloxTvFocusable(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          setState(() {
            _pages = {
              'keywordSearch': true,
              'floxTv': true,
              'liveTv': true,
              'youtube': _draft.role != ProfileRole.kid,
            };
            _abilities = {
              'downloadRecord': true,
              'remote': true,
              'manageOwnSources': true,
              'cloudFiles': true,
            };
          });
        },
        builder: (c, f) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: f ? const Color(0xFF7F1D1D) : const Color(0xFF141824),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFF87171)),
          ),
          child: const Text(
            'Reset Profile Pages & Permissions to Defaults',
            style: TextStyle(
              color: Color(0xFFF87171),
              fontSize: FloxTypography.bodyTitleSize,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    ];
  }

  Widget _sectionHeading(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: Color(0xFF38BDF8),
        fontSize: FloxTypography.badgeSize,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.2,
      ),
    );
  }

  Widget _boolRow({
    required String title,
    required String subtitle,
    required bool value,
    required VoidCallback onToggle,
  }) {
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(11),
      onTap: onToggle,
      builder: (c, f) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: f ? const Color(0xFF162032) : const Color(0xFF111520),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: f ? const Color(0xFF38BDF8) : Colors.white12,
            width: f ? 2.0 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.bodyTitleSize,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: FloxTypography.subtitleSize,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: value
                    ? const Color(0xFF38BDF8).withValues(alpha: 0.18)
                    : Colors.white10,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                value ? 'ON' : 'OFF',
                style: TextStyle(
                  color: value ? const Color(0xFF38BDF8) : Colors.white54,
                  fontSize: FloxTypography.badgeSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ManageModalActionRow extends StatelessWidget {
  final bool autofocus;
  final IconData icon;
  final String label;
  final Color? textColor;
  final bool isDanger;
  final VoidCallback onTap;

  const _ManageModalActionRow({
    this.autofocus = false,
    required this.icon,
    required this.label,
    this.textColor,
    this.isDanger = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const danger = Color(0xFFEF4444);
    return FloxTvFocusable(
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      builder: (_, focused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: isDanger
              ? (focused
                  ? const Color(0xFFDC2626)
                  : danger.withValues(alpha: 0.14))
              : (focused ? kFloxTvFocusFill : const Color(0xFF0E131F)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isDanger
                ? (focused
                    ? const Color(0xFFFCA5A5)
                    : danger.withValues(alpha: 0.6))
                : (focused ? kFloxTvAccent : Colors.white12),
            width: focused ? 2.2 : 1.0,
          ),
          boxShadow: focused
              ? (isDanger
                  ? [
                      BoxShadow(
                        color: danger.withValues(alpha: 0.35),
                        blurRadius: 12,
                      ),
                    ]
                  : kFloxTvDoubleRingShadows)
              : null,
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: isDanger
                  ? (focused ? Colors.white : const Color(0xFFF87171))
                  : (focused
                      ? kFloxTvInvertedText
                      : (textColor ?? Colors.white70)),
            ),
            const SizedBox(width: 12),
            Text(
              label,
              style: TextStyle(
                color: isDanger
                    ? (focused ? Colors.white : const Color(0xFFF87171))
                    : (focused
                        ? kFloxTvInvertedText
                        : (textColor ?? Colors.white)),
                fontSize: FloxTypography.bodyTitleSize,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PinPromptDialog extends StatefulWidget {
  final FloxProfile profile;
  const _PinPromptDialog({required this.profile});

  @override
  State<_PinPromptDialog> createState() => _PinPromptDialogState();
}

class _PinPromptDialogState extends State<_PinPromptDialog> {
  String _pin = '';
  String? _error;

  void _appendDigit(String d) {
    if (_pin.length >= 4) return;
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length == 4 && (widget.profile.pin ?? '').trim().length == 4) {
      _verify();
    }
  }

  void _backspace() {
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _error = null;
    });
  }

  void _clear() {
    setState(() {
      _pin = '';
      _error = null;
    });
  }

  void _verify() {
    if (_pin.trim() == (widget.profile.pin ?? '').trim()) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _error = 'Incorrect PIN. Please try again.';
        _pin = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          final key = event.logicalKey;
          if (isTvBackKey(key)) {
            Navigator.pop(context, false);
            return KeyEventResult.handled;
          }
          if (key == LogicalKeyboardKey.backspace) {
            _backspace();
            return KeyEventResult.handled;
          }
          if (key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.numpadEnter) {
            _verify();
            return KeyEventResult.handled;
          }
          final char = event.character;
          if (char != null && RegExp(r'^[0-9]$').hasMatch(char)) {
            _appendDigit(char);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 340,
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: const Color(0xFF111520),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFF38BDF8), width: 1.4),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.lock_rounded,
                    color: Color(0xFFFBBF24),
                    size: 28,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Enter PIN for ${widget.profile.name}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.sectionHeaderSize,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    '4-digit PIN unlocks full profile access',
                    style: TextStyle(
                      color: Colors.white54,
                      fontSize: FloxTypography.subtitleSize,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(4, (i) {
                      final filled = i < _pin.length;
                      return Container(
                        width: 44,
                        height: 48,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF090B10),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _error != null
                                ? const Color(0xFFF87171)
                                : (filled
                                    ? const Color(0xFF38BDF8)
                                    : Colors.white24),
                            width: 1.5,
                          ),
                        ),
                        child: Center(
                          child: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color:
                                  filled ? Colors.white : Colors.transparent,
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: Color(0xFFF87171),
                        fontSize: FloxTypography.subtitleSize,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  _PinKeypadGrid(
                    onDigit: _appendDigit,
                    onBackspace: _backspace,
                    onClear: _clear,
                    autofocusFirstDigit: true,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FloxTvFocusable(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => Navigator.pop(context, false),
                          builder: (_, f) => Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: f
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Center(
                              child: Text(
                                'Cancel',
                                style: TextStyle(
                                  color: f
                                      ? const Color(0xFF090B10)
                                      : Colors.white70,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FloxTvFocusable(
                          borderRadius: BorderRadius.circular(10),
                          onTap: _verify,
                          builder: (_, f) => Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: f
                                  ? Colors.white
                                  : const Color(0xFF38BDF8),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Center(
                              child: Text(
                                'Unlock',
                                style: TextStyle(
                                  color: Color(0xFF090B10),
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PinSetupDialog extends StatefulWidget {
  final FloxProfile profile;
  const _PinSetupDialog({required this.profile});

  @override
  State<_PinSetupDialog> createState() => _PinSetupDialogState();
}

class _PinSetupDialogState extends State<_PinSetupDialog> {
  String _pin = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = (widget.profile.pin ?? '').trim();
    if (RegExp(r'^\d{4}$').hasMatch(existing)) {
      _pin = existing;
    }
  }

  void _appendDigit(String d) {
    if (_pin.length >= 4) return;
    setState(() {
      _pin += d;
      _error = null;
    });
  }

  void _backspace() {
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _error = null;
    });
  }

  void _clear() {
    setState(() {
      _pin = '';
      _error = null;
    });
  }

  void _save() {
    if (_pin.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(_pin)) {
      setState(() => _error = 'Enter a 4-digit PIN or tap Remove PIN.');
      return;
    }
    Navigator.pop(context, _pin);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          final key = event.logicalKey;
          if (isTvBackKey(key)) {
            Navigator.pop(context);
            return KeyEventResult.handled;
          }
          if (key == LogicalKeyboardKey.backspace) {
            _backspace();
            return KeyEventResult.handled;
          }
          final char = event.character;
          if (char != null && RegExp(r'^[0-9]$').hasMatch(char)) {
            _appendDigit(char);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 350,
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: const Color(0xFF111520),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFF38BDF8), width: 1.4),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.profile.hasPin
                        ? 'Change / Remove PIN • ${widget.profile.name}'
                        : 'Create 4-Digit PIN • ${widget.profile.name}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.bodyTitleSize,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(4, (i) {
                      final ch = i < _pin.length ? _pin[i] : '';
                      return Container(
                        width: 44,
                        height: 48,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF090B10),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: ch.isNotEmpty
                                ? const Color(0xFF38BDF8)
                                : Colors.white24,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            ch,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: Color(0xFFF87171),
                        fontSize: FloxTypography.subtitleSize,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  _PinKeypadGrid(
                    onDigit: _appendDigit,
                    onBackspace: _backspace,
                    onClear: _clear,
                    autofocusFirstDigit: true,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      if (widget.profile.hasPin) ...[
                        Expanded(
                          child: FloxTvFocusable(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => Navigator.pop(context, ''),
                            builder: (_, f) => Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: f
                                    ? const Color(0xFFF87171)
                                    : const Color(0xFF7F1D1D)
                                        .withValues(alpha: 0.4),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Center(
                                child: Text(
                                  'Remove PIN',
                                  style: TextStyle(
                                    color: f
                                        ? const Color(0xFF090B10)
                                        : const Color(0xFFF87171),
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: FloxTvFocusable(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => Navigator.pop(context),
                          builder: (_, f) => Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: f
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Center(
                              child: Text(
                                'Cancel',
                                style: TextStyle(
                                  color: f
                                      ? const Color(0xFF090B10)
                                      : Colors.white70,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FloxTvFocusable(
                          borderRadius: BorderRadius.circular(10),
                          onTap: _save,
                          builder: (_, f) => Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: f
                                  ? Colors.white
                                  : const Color(0xFF38BDF8),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Center(
                              child: Text(
                                'Save PIN',
                                style: TextStyle(
                                  color: Color(0xFF090B10),
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PinKeypadGrid extends StatelessWidget {
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onClear;
  final bool autofocusFirstDigit;

  const _PinKeypadGrid({
    required this.onDigit,
    required this.onBackspace,
    required this.onClear,
    this.autofocusFirstDigit = false,
  });

  @override
  Widget build(BuildContext context) {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['CLR', '0', 'DEL'],
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: 8),
          Row(
            children: [
              for (int c = 0; c < rows[r].length; c++) ...[
                if (c > 0) const SizedBox(width: 8),
                Expanded(
                  child: _buildKey(
                    rows[r][c],
                    autofocus: autofocusFirstDigit && r == 0 && c == 0,
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildKey(String label, {bool autofocus = false}) {
    final isAction = label == 'CLR' || label == 'DEL';
    return FloxTvFocusable(
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        if (label == 'CLR') {
          onClear();
        } else if (label == 'DEL') {
          onBackspace();
        } else {
          onDigit(label);
        }
      },
      builder: (_, focused) => Container(
        height: 42,
        decoration: BoxDecoration(
          color: focused
              ? const Color(0xFF38BDF8)
              : (isAction ? const Color(0xFF1A2233) : const Color(0xFF141B29)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: focused ? Colors.white : Colors.white12,
          ),
        ),
        child: Center(
          child: label == 'DEL'
              ? Icon(
                  Icons.backspace_outlined,
                  size: 16,
                  color: focused ? const Color(0xFF090B10) : Colors.white70,
                )
              : Text(
                  label,
                  style: TextStyle(
                    color: focused
                        ? const Color(0xFF090B10)
                        : (isAction ? Colors.white70 : Colors.white),
                    fontSize: isAction ? 12 : 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
        ),
      ),
    );
  }
}
