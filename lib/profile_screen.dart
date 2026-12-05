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
import 'profile_storage.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';

class _ProfileAvatarPreset {
  final String id;
  final String label;
  final IconData icon;
  final bool isIconAvatar;

  const _ProfileAvatarPreset({
    required this.id,
    required this.label,
    required this.icon,
    this.isIconAvatar = false,
  });
}

const List<_ProfileAvatarPreset> kFloxAvatarPresets = [
  // Non-icon animated character / 3D-style mascot avatars (eye-blinking)
  _ProfileAvatarPreset(id: 'fox', label: 'Fox', icon: Icons.pets_rounded),
  _ProfileAvatarPreset(
      id: 'astro', label: 'Astro', icon: Icons.rocket_launch_rounded),
  _ProfileAvatarPreset(
      id: 'owl', label: 'Owl', icon: Icons.nightlight_round),
  _ProfileAvatarPreset(
      id: 'bear', label: 'Bear', icon: Icons.cruelty_free_rounded),
  _ProfileAvatarPreset(
      id: 'bot', label: 'Bot', icon: Icons.smart_toy_rounded),
  _ProfileAvatarPreset(
      id: 'cat', label: 'Lynx', icon: Icons.catching_pokemon_rounded),
  _ProfileAvatarPreset(
      id: 'panda', label: 'Panda', icon: Icons.face_retouching_natural),
  _ProfileAvatarPreset(
      id: 'spark', label: 'Spark', icon: Icons.auto_awesome_rounded),
  // Static Icon (ICO) avatars (never blink)
  _ProfileAvatarPreset(
    id: 'admin',
    label: 'Guardian ICO',
    icon: Icons.admin_panel_settings_rounded,
    isIconAvatar: true,
  ),
  _ProfileAvatarPreset(
    id: 'cinema',
    label: 'Cinema ICO',
    icon: Icons.movie_filter_rounded,
    isIconAvatar: true,
  ),
  _ProfileAvatarPreset(
    id: 'gamer',
    label: 'Arcade ICO',
    icon: Icons.sports_esports_rounded,
    isIconAvatar: true,
  ),
  _ProfileAvatarPreset(
    id: 'kid',
    label: 'Family ICO',
    icon: Icons.child_care_rounded,
    isIconAvatar: true,
  ),
  _ProfileAvatarPreset(
    id: 'crown',
    label: 'VIP ICO',
    icon: Icons.workspace_premium_rounded,
    isIconAvatar: true,
  ),
  _ProfileAvatarPreset(
    id: 'music',
    label: 'Vibe ICO',
    icon: Icons.headphones_rounded,
    isIconAvatar: true,
  ),
  _ProfileAvatarPreset(
    id: 'bolt',
    label: 'Flash ICO',
    icon: Icons.bolt_rounded,
    isIconAvatar: true,
  ),
];

class _ProfileSwatchPair {
  final String label;
  final int c1;
  final int c2;
  const _ProfileSwatchPair(this.label, this.c1, this.c2);
}

const List<_ProfileSwatchPair> kFloxProfileSwatches = [
  _ProfileSwatchPair('FLOX Crimson', 0xFFF43F5E, 0xFFFB7185),
  _ProfileSwatchPair('FLOX Cyan', 0xFF0284C7, 0xFF38BDF8),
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

  _ProfileAvatarPreset get _resolvedPreset => kFloxAvatarPresets.firstWhere(
        (a) => a.id == widget.avatarId,
        orElse: () => kFloxAvatarPresets.firstWhere(
          (a) => a.icon.codePoint == widget.iconCodePoint,
          orElse: () => kFloxAvatarPresets.first,
        ),
      );

  bool get _shouldAnimateBlink {
    final hasFile = !kIsWeb &&
        widget.customAvatarPath.trim().isNotEmpty &&
        flox_io.localFileExistsSync(widget.customAvatarPath.trim());
    return !hasFile && !_resolvedPreset.isIconAvatar;
  }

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

  @override
  Widget build(BuildContext context) {
    final c1 = Color(widget.color1Value);
    final c2 = Color(widget.color2Value);
    final preset = _resolvedPreset;
    final hasCustomFile = !kIsWeb &&
        widget.customAvatarPath.trim().isNotEmpty &&
        flox_io.localFileExistsSync(widget.customAvatarPath.trim());
    final radius = widget.borderRadius;

    Widget inner;
    final customImg = hasCustomFile
        ? flox_io.buildLocalFileImage(
            widget.customAvatarPath.trim(),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => Center(
              child: Icon(
                preset.icon,
                color: Colors.white,
                size: widget.size * 0.48,
              ),
            ),
          )
        : null;
    if (customImg != null) {
      inner = radius != null
          ? ClipRRect(borderRadius: radius, child: customImg)
          : ClipOval(child: customImg);
    } else if (preset.isIconAvatar) {
      inner = Center(
        child: Icon(
          preset.icon,
          color: Colors.white,
          size: widget.size * 0.48,
        ),
      );
    } else {
      inner = AnimatedBuilder(
        animation: _blinkCtrl,
        builder: (_, __) => CustomPaint(
          size: Size.square(widget.size),
          painter: _CharacterAvatarPainter(
            avatarId: preset.id,
            primaryColor: c1,
            highlightColor: c2,
            blinkAmount: Curves.easeInOut.transform(_blinkCtrl.value),
          ),
        ),
      );
    }

    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: radius == null ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: radius,
        gradient: RadialGradient(
          center: const Alignment(-0.32, -0.36),
          radius: 1.05,
          colors: [c2, c1, Color.lerp(c1, Colors.black, 0.35)!],
        ),
        boxShadow: [
          BoxShadow(
            color: c1.withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 6),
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

    // 3D top specular highlight
    final glossPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.45),
        radius: 0.65,
        colors: [
          Colors.white.withValues(alpha: 0.34),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawCircle(Offset(cx, h * 0.48), w * 0.44, glossPaint);

    final earPaint = Paint()..color = Colors.white.withValues(alpha: 0.22);
    final facePaint = Paint()..color = Colors.white.withValues(alpha: 0.94);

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

  const _ProfileOrbAvatar({
    required this.profile,
    this.size = 76,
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
    );
  }
}

String _timeOfDayGreeting() {
  final hour = DateTime.now().hour;
  if (hour >= 5 && hour < 12) return 'GOOD MORNING';
  if (hour >= 12 && hour < 17) return 'GOOD AFTERNOON';
  return 'GOOD EVENING';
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
  bool manageView = false;
  DateTime? _lastProfileBackPress;

  void _handleProfileBack() {
    if (!mounted) return;
    if (manageView) {
      setState(() => manageView = false);
      _lastProfileBackPress = null;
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
            'Press Back again to exit FLOX',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ),
      );
  }

  @override
  void initState() {
    super.initState();
    unawaited(FloxVersionService.instance.load(forceRefresh: kIsWeb));
    _loadProfilesFromStorage();
  }

  Future<void> _loadProfilesFromStorage() async {
    final loaded = await FloxProfileStorage.loadProfiles();
    if (!mounted) return;
    setState(() {
      profiles = loaded;
      isLoading = false;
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

  Future<void> _openProfile(FloxProfile profile) async {
    if (isOpening) return;
    if (profile.isDisabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF162032),
          content: Text('${profile.name} is currently disabled.'),
        ),
      );
      return;
    }

    final unlocked = await _promptForPin(profile);
    if (!unlocked) return;

    setState(() => isOpening = true);
    await FloxProfileStorage.loadForProfile(profile.id);
    if (profile.hasPin && profile.role != ProfileRole.kid) {
      await FloxProfileStorage.setAdultUnlocked(profile.id, true);
    }
    unawaited(
      FloxIptvIngestionService.triggerAutoSyncOnLogin(
        profileId: profile.id,
      ),
    );

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (context) => const FloxHomeScreen()),
    );
  }

  Future<void> _openThreeColumnEditor({FloxProfile? existing, int? index}) async {
    final starter = existing ??
        FloxProfile(
          id: 'profile_${DateTime.now().millisecondsSinceEpoch}',
          name: 'New Member',
          tag: 'Member',
          role: ProfileRole.member,
          color1Value: kFloxProfileSwatches[1].c1,
          color2Value: kFloxProfileSwatches[1].c2,
          iconCodePoint: Icons.person_rounded.codePoint,
          avatarId: 'astro',
        );

    final saved = await Navigator.of(context).push<FloxProfile>(
      MaterialPageRoute(
        builder: (_) => FloxEditProfileScreen(
          profile: starter,
          isNew: existing == null,
        ),
      ),
    );

    if (saved == null || !mounted) return;
    if (index != null) {
      final next = [
        for (int i = 0; i < profiles.length; i++)
          if (i == index) saved else profiles[i],
      ];
      await _persistProfiles(next);
    } else {
      await _persistProfiles([...profiles, saved]);
    }
  }

  Future<void> _openManageActionModal(int index) async {
    final profile = profiles[index];
    final canDelete = profiles.length > 1 && profile.id != 'admin';

    final action = await showDialog<String>(
      context: context,
      barrierDismissible: true,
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
                    Text(
                      profile.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: FloxTypography.sectionHeaderSize,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _ManageModalActionRow(
                      autofocus: true,
                      icon: Icons.edit_outlined,
                      label: 'Edit',
                      onTap: () => Navigator.pop(ctx, 'edit'),
                    ),
                    const SizedBox(height: 8),
                    _ManageModalActionRow(
                      icon: profile.isDisabled
                          ? Icons.lock_open_rounded
                          : Icons.block_rounded,
                      label: profile.isDisabled ? 'Enable' : 'Disable',
                      onTap: () => Navigator.pop(ctx, 'toggle_disable'),
                    ),
                    if (canDelete) ...[
                      const SizedBox(height: 8),
                      _ManageModalActionRow(
                        icon: Icons.delete_outline_rounded,
                        label: 'Delete',
                        textColor: const Color(0xFFF87171),
                        onTap: () => Navigator.pop(ctx, 'delete'),
                      ),
                    ],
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
    } else if (action == 'toggle_disable') {
      final next = [
        for (int i = 0; i < profiles.length; i++)
          if (i == index)
            profile.copyWith(isDisabled: !profile.isDisabled)
          else
            profiles[i],
      ];
      await _persistProfiles(next);
    } else if (action == 'delete' && canDelete) {
      final next = [
        for (int i = 0; i < profiles.length; i++)
          if (i != index) profiles[i],
      ];
      await _persistProfiles(next);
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
    return Column(
      children: [
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const FloxBrandLogo(
                    iconSize: 32,
                    fontSize: FloxTypography.screenTitleSize,
                    letterSpacing: 4.0,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    _timeOfDayGreeting(),
                    style: const TextStyle(
                      color: _accentSky,
                      fontSize: FloxTypography.badgeSize,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.8,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    "Who's watching?",
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.heroTitleSize,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 26),
                  Wrap(
                    spacing: 20,
                    runSpacing: 20,
                    alignment: WrapAlignment.center,
                    children: List.generate(profiles.length, (index) {
                      final profile = profiles[index];
                      final accent = Color(profile.color2Value);
                      final roleUpper = switch (profile.role) {
                        ProfileRole.admin => 'ADMIN',
                        ProfileRole.member => 'MEMBER',
                        ProfileRole.kid => 'KID',
                      };

                      return FloxTvFocusable(
                        autofocus: index == 0,
                        scaleOnFocus: 1.07,
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => _openProfile(profile),
                        builder: (context, focused) => AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          width: 176,
                          height: 232,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: focused
                                ? const Color(0xFF162032)
                                : const Color(0xFF111520),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: focused ? Colors.white : Colors.white12,
                              width: focused ? 2.4 : 1.0,
                            ),
                            boxShadow: focused
                                ? [
                                    BoxShadow(
                                      color: accent.withValues(alpha: 0.28),
                                      blurRadius: 22,
                                      spreadRadius: 1,
                                    ),
                                  ]
                                : [],
                          ),
                          child: Opacity(
                            opacity: profile.isDisabled ? 0.45 : 1.0,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            profile.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize:
                                                  FloxTypography.bodyTitleSize,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            profile.isDisabled
                                                ? 'DISABLED'
                                                : roleUpper,
                                            style: TextStyle(
                                              color: profile.isDisabled
                                                  ? const Color(0xFFF87171)
                                                  : accent,
                                              fontSize:
                                                  FloxTypography.badgeSize,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.7,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (profile.hasPin)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black54,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border:
                                              Border.all(color: Colors.white12),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.lock_rounded,
                                              size: 10,
                                              color: Colors.amberAccent,
                                            ),
                                            SizedBox(width: 3),
                                            Text(
                                              'PIN',
                                              style: TextStyle(
                                                color: Colors.amberAccent,
                                                fontSize: FloxTypography.badge,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                                Expanded(
                                  child: Center(
                                    child: _ProfileOrbAvatar(
                                      profile: profile,
                                      size: 96,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 26),
                  FloxTvFocusable(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => setState(() => manageView = true),
                    builder: (context, focused) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: focused ? Colors.white : const Color(0xFF141824),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: focused ? Colors.white : Colors.white24,
                        ),
                      ),
                      child: Text(
                        'Manage profiles',
                        style: TextStyle(
                          color: focused ? _bgDark : Colors.white,
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ExcludeFocus(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(36, 0, 36, 18),
            child: ValueListenableBuilder<FloxAppVersionInfo>(
              valueListenable: FloxVersionService.instance.versionNotifier,
              builder: (_, verInfo, _) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _profileHint('OK', 'Open profile'),
                  const SizedBox(width: 18),
                  _profileHint('← →', 'Choose'),
                  if (kIsWeb) ...[
                    const SizedBox(width: 18),
                    GestureDetector(
                      onTap: () => FloxVersionService.showChangelogModal(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF34D399).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFF34D399).withValues(alpha: 0.45),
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
          ),
        ),
      ],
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
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => manageView = false),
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
                        color: focused ? _bgDark : Colors.white,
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
                        return FloxTvFocusable(
                          autofocus: index == 0,
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => _openManageActionModal(index),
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
                                color: focused ? _accentSky : Colors.white12,
                                width: focused ? 2.0 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                _ProfileOrbAvatar(profile: p, size: 44),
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
                                          fontSize: FloxTypography.bodyTitleSize,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${p.role.name.toLowerCase()}${p.hasPin ? ' • pin' : ''}${p.isDisabled ? ' • disabled' : ''}',
                                        style: TextStyle(
                                          color: p.isDisabled
                                              ? const Color(0xFFF87171)
                                              : Colors.white54,
                                          fontSize: FloxTypography.subtitleSize,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.more_horiz_rounded,
                                  color: focused ? _accentSky : Colors.white54,
                                ),
                              ],
                            ),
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
            borderRadius: BorderRadius.circular(24),
            onTap: () => _openThreeColumnEditor(),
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

  Widget _profileHint(String key, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFF162032),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: _accentSky.withValues(alpha: 0.45)),
          ),
          child: Text(
            key,
            style: const TextStyle(
              color: _accentSky,
              fontSize: FloxTypography.badgeSize,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.7),
            fontSize: FloxTypography.subtitleSize,
            fontWeight: FontWeight.w600,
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
  late FloxProfile _draft;
  late Map<String, bool> _pages;
  late Map<String, bool> _abilities;
  late List<String> _allowedAddons;
  late List<String> _allowedConnections;

  @override
  void initState() {
    super.initState();
    _draft = widget.profile;
    _nameCtrl = TextEditingController(text: _draft.name);
    _pinCtrl = TextEditingController(text: _draft.pin ?? '');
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
  }

  final FocusNode _nameFocus = FocusNode();
  final FocusNode _pinFocus = FocusNode();
  final FocusNode _saveFocus = FocusNode();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _pinCtrl.dispose();
    _nameFocus.dispose();
    _pinFocus.dispose();
    _saveFocus.dispose();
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
    return [
      _sectionHeading('Choose an avatar'),
      const SizedBox(height: 8),
      FloxTvFocusable(
        borderRadius: BorderRadius.circular(10),
        onTap: _pickCustomAvatarFile,
        builder: (c, f) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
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
                'Choose image or GIF (this device only)',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      GridView.count(
        crossAxisCount: 5,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 1.12,
        children: [
          for (final av in kFloxAvatarPresets)
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() {
                _draft = _draft.copyWith(
                  avatarId: av.id,
                  iconCodePoint: av.icon.codePoint,
                  customAvatarPath: '',
                );
              }),
              builder: (c, f) {
                final selected =
                    _draft.avatarId == av.id && _draft.customAvatarPath.isEmpty;
                return Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: f
                        ? const Color(0xFF162032)
                        : (selected
                            ? Color(_draft.color2Value).withValues(alpha: 0.25)
                            : const Color(0xFF111520)),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: f || selected
                          ? Color(_draft.color2Value)
                          : Colors.white12,
                      width: f ? 2.0 : 1.0,
                    ),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      _FloxAnimatedAvatar(
                        avatarId: av.id,
                        color1Value: _draft.color1Value,
                        color2Value: _draft.color2Value,
                        iconCodePoint: av.icon.codePoint,
                        size: 38,
                      ),
                      if (av.isIconAvatar)
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black87,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: const Text(
                              'ICO',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: FloxTypography.badge,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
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
    ];
  }

  List<Widget> _buildPagesTab() {
    const pageMeta = [
      ('keywordSearch', 'Keyword Search', 'Universal movie, series & channel search'),
      ('floxTv', 'FLOX TV', 'Cinemeta & TMDB personalized home & catalogs'),
      ('stremioTv', 'Stremio TV', 'Stremio addon catalogs & stream board'),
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
            : 'CONTENT FILTER: UNRESTRICTED WITH OPTIONAL PIN',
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
        labelText: '4-Digit PIN (Leave empty for unlocked)',
        onSubmittedExtra: (_) => setState(() {}),
      ),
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
              'stremioTv': true,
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
  final VoidCallback onTap;

  const _ManageModalActionRow({
    this.autofocus = false,
    required this.icon,
    required this.label,
    this.textColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      builder: (_, focused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: focused ? Colors.white : const Color(0xFF0E131F),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: focused ? Colors.white : Colors.white12,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: focused
                  ? const Color(0xFF090B10)
                  : (textColor ?? Colors.white70),
            ),
            const SizedBox(width: 12),
            Text(
              label,
              style: TextStyle(
                color: focused
                    ? const Color(0xFF090B10)
                    : (textColor ?? Colors.white),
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
  final TextEditingController _pinCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  void _verify() {
    if (_pinCtrl.text.trim() == (widget.profile.pin ?? '').trim()) {
      Navigator.pop(context, true);
    } else {
      setState(() => _error = 'Incorrect PIN. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
            if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) {
              return KeyEventResult.handled;
            }
            Navigator.pop(context, false);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: AlertDialog(
      backgroundColor: const Color(0xFF111520),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFF38BDF8)),
      ),
      title: Text(
        'Enter PIN for ${widget.profile.name}',
        style: const TextStyle(
          color: Colors.white,
          fontSize: FloxTypography.sectionHeaderSize,
          fontWeight: FontWeight.w800,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _pinCtrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            obscureText: true,
            onSubmitted: (_) => _verify(),
            style: const TextStyle(
              color: Colors.white,
              fontSize: FloxTypography.bodyTitleSize,
            ),
            decoration: InputDecoration(
              hintText: 'PIN',
              errorText: _error,
              filled: true,
              fillColor: const Color(0xFF090B10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
      actions: [
        FloxTvFocusable(
          borderRadius: BorderRadius.circular(8),
          onTap: () => Navigator.pop(context, false),
          builder: (c, f) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(
              'Cancel',
              style: TextStyle(
                color: f ? const Color(0xFF38BDF8) : Colors.white70,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        FloxTvFocusable(
          borderRadius: BorderRadius.circular(8),
          onTap: _verify,
          builder: (c, f) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: f ? Colors.white : const Color(0xFF38BDF8),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              'Unlock',
              style: TextStyle(
                color: Color(0xFF090B10),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ],
    ),
    ),
    );
  }
}
