import 'dart:async';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'flox_entitlement_service.dart';
import 'flox_typography.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';

class FloxPaywallScreen extends StatefulWidget {
  const FloxPaywallScreen({super.key});

  @override
  State<FloxPaywallScreen> createState() => _FloxPaywallScreenState();
}

class _FloxPaywallScreenState extends State<FloxPaywallScreen> {
  FloxPlanTier _selectedPlan = FloxPlanTier.proAnnual;
  bool _generating = false;
  FloxCheckoutSessionResult? _sessionResult;

  @override
  void initState() {
    super.initState();
    FloxEntitlementService.instance.ensureInitialized();
    unawaited(_generateCheckout(_selectedPlan));
  }

  Future<void> _generateCheckout(FloxPlanTier plan) async {
    setState(() {
      _selectedPlan = plan;
      _generating = true;
    });
    final res = await FloxEntitlementService.instance.createCheckoutSession(
      plan: plan,
    );
    if (!mounted) return;
    setState(() {
      _generating = false;
      _sessionResult = res;
    });
  }

  Future<void> _openCheckoutUrl() async {
    final url = _sessionResult?.checkoutUrl.trim() ?? '';
    if (url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = FloxExtendedSettingsStore.effectiveBackground;
    final surface = FloxExtendedSettingsStore.effectiveSurface;
    final accent = FloxExtendedSettingsStore.effectiveAccent;

    return PopScope(
      canPop: true,
      child: Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      FloxTvFocusable(
                        autofocus: true,
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => Navigator.of(context).maybePop(),
                        builder: (_, focused) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: focused ? kFloxTvFocusFill : surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: focused ? kFloxTvAccent : Colors.white24,
                              width: focused ? 1.8 : 1.0,
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.arrow_back_rounded,
                                  color: Colors.white, size: 18),
                              SizedBox(width: 6),
                              Text(
                                'Back',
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
                      const SizedBox(width: 16),
                      Expanded(
                        child: ListenableBuilder(
                          listenable: FloxEntitlementService.instance,
                          builder: (_, __) {
                            final svc = FloxEntitlementService.instance;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'FLOX Pro Subscription',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.heroTitleSize,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Current Plan: ${svc.displayPlanLabel} — ${svc.displayStatusSubtitle}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.72),
                                    fontSize: FloxTypography.subtitleSize,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      ListenableBuilder(
                        listenable: FloxEntitlementService.instance,
                        builder: (_, __) {
                          final loading =
                              FloxEntitlementService.instance.isLoading;
                          return FloxTvFocusable(
                            borderRadius: BorderRadius.circular(10),
                            onTap: loading
                                ? null
                                : () =>
                                    FloxEntitlementService.instance.refresh(),
                            builder: (_, focused) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: focused ? kFloxTvFocusFill : surface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color:
                                      focused ? kFloxTvAccent : Colors.white24,
                                  width: focused ? 1.8 : 1.0,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    loading
                                        ? Icons.hourglass_top_rounded
                                        : Icons.refresh_rounded,
                                    color: accent,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 6),
                                  const Text(
                                    'Check Activation',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: FloxTypography.bodyTitleSize,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  if (!FloxEntitlementService.billingEnforced)
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: Colors.amber.withValues(alpha: 0.55),
                        ),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.info_outline_rounded,
                              color: Colors.amber, size: 18),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Preview Mode: Billing enforcement is currently OFF. All FLOX features remain unlocked while commercial licensing and merchant checkout are prepared.',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.subtitleSize,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth >= 820;
                        final cards = Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _PlanCard(
                                title: 'FLOX Pro Monthly',
                                badge: 'FLEXIBLE',
                                subtitle: 'Monthly recurring subscription',
                                features: const [
                                  'Unified Live TV, Movies & Series browser',
                                  '2-Screen Multiview & Sports Hub',
                                  'Encrypted Cloud Vault sync across devices',
                                ],
                                selected:
                                    _selectedPlan == FloxPlanTier.proMonthly,
                                surface: surface,
                                accent: accent,
                                onSelect: () =>
                                    _generateCheckout(FloxPlanTier.proMonthly),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: _PlanCard(
                                title: 'FLOX Pro Annual',
                                badge: 'BEST VALUE',
                                subtitle: 'Annual billing with maximum savings',
                                features: const [
                                  'Everything in FLOX Pro Monthly',
                                  'Priority OTA updates & multi-device sync',
                                  'Server-verified entitlement across Fire TV & Web',
                                ],
                                selected:
                                    _selectedPlan == FloxPlanTier.proAnnual,
                                surface: surface,
                                accent: accent,
                                onSelect: () =>
                                    _generateCheckout(FloxPlanTier.proAnnual),
                              ),
                            ),
                          ],
                        );

                        final qrPanel = _buildQrCheckoutPanel(surface, accent);

                        if (isWide) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(flex: 3, child: cards),
                              const SizedBox(width: 18),
                              Expanded(flex: 2, child: qrPanel),
                            ],
                          );
                        }
                        return Column(
                          children: [
                            Expanded(flex: 3, child: cards),
                            const SizedBox(height: 14),
                            Expanded(flex: 2, child: qrPanel),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQrCheckoutPanel(Color surface, Color accent) {
    final res = _sessionResult;
    final url = res?.checkoutUrl ?? '';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'Phone QR Checkout (${_selectedPlan.label})',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: FloxTypography.sectionHeaderSize,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          if (_generating)
            const Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            )
          else if (url.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: QrImageView(
                data: url,
                version: QrVersions.auto,
                size: 148,
                backgroundColor: Colors.white,
              ),
            )
          else
            Icon(Icons.qr_code_2_rounded,
                size: 84, color: Colors.white.withValues(alpha: 0.4)),
          const SizedBox(height: 12),
          Text(
            res?.message ?? 'Select a plan card to generate checkout QR.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: FloxTypography.subtitleSize,
              height: 1.35,
            ),
          ),
          if (url.isNotEmpty && FloxEntitlementService.billingEnforced) ...[
            const SizedBox(height: 12),
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(8),
              onTap: _openCheckoutUrl,
              builder: (_, focused) => Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: focused
                      ? kFloxTvFocusFill
                      : accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: focused ? kFloxTvAccent : accent,
                    width: focused ? 1.8 : 1.0,
                  ),
                ),
                child: const Text(
                  'Open Checkout Link',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: FloxTypography.badgeSize,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  final String title;
  final String badge;
  final String subtitle;
  final List<String> features;
  final bool selected;
  final Color surface;
  final Color accent;
  final VoidCallback onSelect;

  const _PlanCard({
    required this.title,
    required this.badge,
    required this.subtitle,
    required this.features,
    required this.selected,
    required this.surface,
    required this.accent,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(14),
      onTap: onSelect,
      builder: (_, focused) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: focused ? kFloxTvFocusFill : surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: focused
                ? kFloxTvAccent
                : (selected ? accent : Colors.white12),
            width: (focused || selected) ? 2.0 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: accent.withValues(alpha: 0.6)),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  color: accent,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.9,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: FloxTypography.sectionHeaderSize,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.72),
                fontSize: FloxTypography.subtitleSize,
              ),
            ),
            const SizedBox(height: 14),
            for (final f in features)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_circle_outline_rounded,
                        size: 16, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        f,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.86),
                          fontSize: FloxTypography.subtitleSize,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const Spacer(),
            Text(
              selected ? 'Selected — Scan QR to continue' : 'Select Plan',
              style: TextStyle(
                color: selected ? accent : Colors.white.withValues(alpha: 0.7),
                fontSize: FloxTypography.badgeSize,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
