import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

enum FloxPlanTier {
  free,
  proMonthly,
  proAnnual;

  String get wireId => switch (this) {
        FloxPlanTier.free => 'free',
        FloxPlanTier.proMonthly => 'pro_monthly',
        FloxPlanTier.proAnnual => 'pro_annual',
      };

  String get label => switch (this) {
        FloxPlanTier.free => 'Free',
        FloxPlanTier.proMonthly => 'FLOX Pro Monthly',
        FloxPlanTier.proAnnual => 'FLOX Pro Annual',
      };

  static FloxPlanTier fromWire(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'pro_monthly':
      case 'monthly':
        return FloxPlanTier.proMonthly;
      case 'pro_annual':
      case 'annual':
      case 'yearly':
        return FloxPlanTier.proAnnual;
      default:
        return FloxPlanTier.free;
    }
  }
}

enum FloxEntitlementStatus {
  inactive,
  active,
  grace,
  expired;

  static FloxEntitlementStatus fromWire(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'active':
        return FloxEntitlementStatus.active;
      case 'grace':
        return FloxEntitlementStatus.grace;
      case 'expired':
        return FloxEntitlementStatus.expired;
      default:
        return FloxEntitlementStatus.inactive;
    }
  }
}

class FloxEntitlement {
  final FloxPlanTier tier;
  final FloxEntitlementStatus status;
  final DateTime? expiresAt;
  final String provider;
  final DateTime? updatedAt;

  const FloxEntitlement({
    this.tier = FloxPlanTier.free,
    this.status = FloxEntitlementStatus.inactive,
    this.expiresAt,
    this.provider = 'none',
    this.updatedAt,
  });

  bool get isActive {
    if (status != FloxEntitlementStatus.active &&
        status != FloxEntitlementStatus.grace) {
      return false;
    }
    if (expiresAt != null && expiresAt!.isBefore(DateTime.now().toUtc())) {
      return false;
    }
    return true;
  }

  factory FloxEntitlement.fromMap(Map<String, dynamic>? map) {
    if (map == null || map.isEmpty) return const FloxEntitlement();
    DateTime? parseTs(dynamic v) {
      if (v is Timestamp) return v.toDate().toUtc();
      if (v is String && v.trim().isNotEmpty) {
        return DateTime.tryParse(v.trim())?.toUtc();
      }
      if (v is int && v > 0) {
        return DateTime.fromMillisecondsSinceEpoch(v, isUtc: true);
      }
      return null;
    }

    return FloxEntitlement(
      tier: FloxPlanTier.fromWire(map['tier']?.toString()),
      status: FloxEntitlementStatus.fromWire(map['status']?.toString()),
      expiresAt: parseTs(map['expiresAt']),
      provider: (map['provider'] ?? 'none').toString(),
      updatedAt: parseTs(map['updatedAt']),
    );
  }
}

class FloxCheckoutSessionResult {
  final bool ok;
  final bool previewOnly;
  final String checkoutUrl;
  final String message;

  const FloxCheckoutSessionResult({
    required this.ok,
    this.previewOnly = false,
    this.checkoutUrl = '',
    this.message = '',
  });
}

/// Server-verified subscription entitlement service.
///
/// Reads strictly from `users/{uid}/entitlements/current` (written only by
/// trusted Firebase Cloud Functions / Admin SDK; client writes are denied in
/// `firestore.rules`).
class FloxEntitlementService extends ChangeNotifier {
  FloxEntitlementService._();
  static final FloxEntitlementService instance = FloxEntitlementService._();

  /// Master billing gate. Kept `false` until commercial licensing and live
  /// payment merchant keys are activated. While `false`, no user is locked out.
  static const bool billingEnforced = false;

  /// Optional Cloud Functions v2 HTTPS endpoint for `createCheckoutSession`.
  /// Leave empty until `functions/` is deployed.
  static const String checkoutEndpointUrl = '';

  FloxEntitlement _entitlement = const FloxEntitlement();
  bool _loading = false;
  String? _lastError;
  bool _initialized = false;
  StreamSubscription<User?>? _authSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _docSub;

  FloxEntitlement get entitlement => _entitlement;
  bool get isLoading => _loading;
  String? get lastError => _lastError;

  bool get hasServerProEntitlement => _entitlement.isActive;

  /// True when features are unlocked (always true while `billingEnforced` is
  /// `false`, otherwise requires a server-verified active entitlement).
  bool get isProUnlocked => !billingEnforced || hasServerProEntitlement;

  String get displayPlanLabel {
    if (!billingEnforced) {
      return hasServerProEntitlement
          ? '${_entitlement.tier.label} (Preview)'
          : 'Early Access (Billing Off)';
    }
    return hasServerProEntitlement ? _entitlement.tier.label : 'Free';
  }

  String get displayStatusSubtitle {
    if (!billingEnforced) {
      return 'All features unlocked while billing is in preview mode.';
    }
    if (hasServerProEntitlement) {
      final exp = _entitlement.expiresAt;
      if (exp != null) {
        final local = exp.toLocal();
        final y = local.year.toString().padLeft(4, '0');
        final m = local.month.toString().padLeft(2, '0');
        final d = local.day.toString().padLeft(2, '0');
        return 'Active until $y-$m-$d (${_entitlement.provider})';
      }
      return 'Active (${_entitlement.provider})';
    }
    return 'Upgrade to FLOX Pro to unlock all features.';
  }

  void ensureInitialized() {
    if (_initialized) return;
    _initialized = true;
    try {
      _authSub = FirebaseAuth.instance.authStateChanges().listen(
        (user) => _bindUserDoc(user?.uid),
        onError: (_) {},
      );
      _bindUserDoc(FirebaseAuth.instance.currentUser?.uid);
    } catch (_) {
      // Firebase may not be initialized in unit tests or offline edge cases.
    }
  }

  void _bindUserDoc(String? uid) {
    _docSub?.cancel();
    _docSub = null;
    if (uid == null || uid.trim().isEmpty) {
      _entitlement = const FloxEntitlement();
      _lastError = null;
      notifyListeners();
      return;
    }
    try {
      _docSub = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('entitlements')
          .doc('current')
          .snapshots()
          .listen(
        (snap) {
          _entitlement = FloxEntitlement.fromMap(snap.data());
          _lastError = null;
          notifyListeners();
        },
        onError: (Object err) {
          _lastError = err.toString();
          notifyListeners();
        },
      );
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    ensureInitialized();
    User? user;
    try {
      user = FirebaseAuth.instance.currentUser;
    } catch (_) {
      user = null;
    }
    if (user == null) {
      _entitlement = const FloxEntitlement();
      _lastError = null;
      notifyListeners();
      return;
    }

    _loading = true;
    _lastError = null;
    notifyListeners();
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('entitlements')
          .doc('current')
          .get();
      _entitlement = FloxEntitlement.fromMap(snap.data());
    } catch (e) {
      _lastError = e.toString();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<FloxCheckoutSessionResult> createCheckoutSession({
    required FloxPlanTier plan,
    String gateway = 'auto',
  }) async {
    if (plan == FloxPlanTier.free) {
      return const FloxCheckoutSessionResult(
        ok: false,
        message: 'Select a paid plan to generate a checkout session.',
      );
    }
    if (!billingEnforced || checkoutEndpointUrl.trim().isEmpty) {
      return FloxCheckoutSessionResult(
        ok: true,
        previewOnly: true,
        checkoutUrl:
            'https://flox-tv.web.app/checkout-preview?plan=${plan.wireId}',
        message:
            'Preview mode: billingEnforced is false. Live checkout is not active yet.',
      );
    }

    User? user;
    try {
      user = FirebaseAuth.instance.currentUser;
    } catch (_) {
      user = null;
    }
    if (user == null) {
      return const FloxCheckoutSessionResult(
        ok: false,
        message: 'Sign in with your Cloud Vault account first to subscribe.',
      );
    }

    try {
      final idToken = await user.getIdToken();
      final res = await http
          .post(
            Uri.parse(checkoutEndpointUrl.trim()),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $idToken',
            },
            body: jsonEncode({
              'plan': plan.wireId,
              'gateway': gateway,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final decoded = jsonDecode(res.body);
      if (res.statusCode >= 200 && res.statusCode < 300 && decoded is Map) {
        final url = (decoded['checkoutUrl'] ?? '').toString().trim();
        if (url.isNotEmpty) {
          return FloxCheckoutSessionResult(
            ok: true,
            checkoutUrl: url,
            message: 'Scan the QR code with your phone to complete checkout.',
          );
        }
      }
      final errMsg = decoded is Map
          ? (decoded['error'] ?? decoded['message'] ?? 'Checkout unavailable.')
              .toString()
          : 'Checkout request failed (${res.statusCode}).';
      return FloxCheckoutSessionResult(ok: false, message: errMsg);
    } catch (e) {
      return FloxCheckoutSessionResult(
        ok: false,
        message: 'Could not reach checkout server: $e',
      );
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _docSub?.cancel();
    super.dispose();
  }
}
