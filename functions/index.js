'use strict';

const crypto = require('node:crypto');
const { initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { FieldValue, Timestamp, getFirestore } = require('firebase-admin/firestore');
const { onRequest } = require('firebase-functions/v2/https');

initializeApp();
const db = getFirestore();

/**
 * Master server-side billing gate.
 * Keep BILLING_ENFORCED !== 'true' until commercial licensing & merchant keys are active.
 */
function isBillingEnforced() {
  return String(process.env.BILLING_ENFORCED || 'false').toLowerCase() === 'true';
}

function timingSafeHexEqual(expectedHex, actualHex) {
  if (!expectedHex || !actualHex) return false;
  const a = Buffer.from(expectedHex, 'hex');
  const b = Buffer.from(actualHex, 'hex');
  if (a.length === 0 || a.length !== b.length) return false;
  return crypto.timingSafeEqual(a, b);
}

function verifyStripeSignature(rawBody, signatureHeader, secret) {
  if (!signatureHeader || !secret) return false;
  const parts = Object.fromEntries(
    String(signatureHeader)
      .split(',')
      .map((kv) => kv.split('=').map((s) => s.trim()))
      .filter(([k, v]) => k && v)
  );
  if (!parts.t || !parts.v1) return false;
  const signedPayload = `${parts.t}.${rawBody.toString('utf8')}`;
  const expected = crypto
    .createHmac('sha256', secret)
    .update(signedPayload)
    .digest('hex');
  return timingSafeHexEqual(expected, parts.v1);
}

function verifyRazorpaySignature(rawBody, signatureHeader, secret) {
  if (!signatureHeader || !secret) return false;
  const expected = crypto
    .createHmac('sha256', secret)
    .update(rawBody)
    .digest('hex');
  return timingSafeHexEqual(expected, String(signatureHeader).trim());
}

/**
 * Creates a gateway-agnostic checkout session for a signed-in FLOX user.
 * Expects `Authorization: Bearer <Firebase ID Token>` and JSON `{ plan, gateway }`.
 */
exports.createCheckoutSession = onRequest(
  { cors: true, region: 'us-central1' },
  async (req, res) => {
    if (req.method !== 'POST') {
      res.status(405).json({ error: 'Method not allowed' });
      return;
    }

    if (!isBillingEnforced()) {
      res.status(200).json({
        preview: true,
        billingEnforced: false,
        checkoutUrl: '',
        message: 'Billing is not enforced yet; live checkout is disabled.',
      });
      return;
    }

    const authHeader = String(req.headers.authorization || '');
    const match = authHeader.match(/^Bearer\s+(.+)$/i);
    if (!match) {
      res.status(401).json({ error: 'Missing Firebase ID token' });
      return;
    }

    let uid;
    try {
      const decoded = await getAuth().verifyIdToken(match[1]);
      uid = decoded.uid;
    } catch (_) {
      res.status(401).json({ error: 'Invalid Firebase ID token' });
      return;
    }

    const plan = String(req.body?.plan || '').trim();
    if (plan !== 'pro_monthly' && plan !== 'pro_annual') {
      res.status(400).json({ error: 'Invalid plan' });
      return;
    }

    const provider = String(
      req.body?.gateway && req.body.gateway !== 'auto'
        ? req.body.gateway
        : process.env.PAYMENT_PROVIDER || 'stripe'
    ).toLowerCase();

    // Wire your live Stripe Checkout / Razorpay Payment Link API call here
    // using process.env.STRIPE_SECRET_KEY or process.env.RAZORPAY_KEY_SECRET.
    const baseCheckoutUrl = String(process.env.CHECKOUT_BASE_URL || '').trim();
    if (!baseCheckoutUrl) {
      res.status(503).json({
        error: 'Payment gateway not configured yet.',
        provider,
      });
      return;
    }

    const sessionRef = db
      .collection('users')
      .doc(uid)
      .collection('checkout_sessions')
      .doc();

    const checkoutUrl = `${baseCheckoutUrl}?uid=${encodeURIComponent(
      uid
    )}&plan=${encodeURIComponent(plan)}&session=${encodeURIComponent(
      sessionRef.id
    )}`;

    await sessionRef.set({
      plan,
      provider,
      status: 'created',
      createdAt: FieldValue.serverTimestamp(),
    });

    res.status(200).json({
      sessionId: sessionRef.id,
      provider,
      checkoutUrl,
    });
  }
);

/**
 * Gateway-agnostic webhook handler (Stripe / Razorpay).
 * Verifies HMAC-SHA256 signature, enforces idempotency in `webhook_events`,
 * and writes authoritative entitlements to `users/{uid}/entitlements/current`.
 */
exports.billingWebhook = onRequest(
  { cors: false, region: 'us-central1' },
  async (req, res) => {
    if (req.method !== 'POST') {
      res.status(405).send('Method not allowed');
      return;
    }

    const rawBody = req.rawBody || Buffer.from(JSON.stringify(req.body || {}));
    const stripeSig = req.headers['stripe-signature'];
    const razorpaySig = req.headers['x-razorpay-signature'];

    let provider = 'unknown';
    let verified = false;

    if (stripeSig) {
      provider = 'stripe';
      verified = verifyStripeSignature(
        rawBody,
        stripeSig,
        process.env.STRIPE_WEBHOOK_SECRET || ''
      );
    } else if (razorpaySig) {
      provider = 'razorpay';
      verified = verifyRazorpaySignature(
        rawBody,
        razorpaySig,
        process.env.RAZORPAY_WEBHOOK_SECRET || ''
      );
    }

    if (!verified) {
      res.status(401).send('Invalid webhook signature');
      return;
    }

    const payload = req.body || {};
    const eventId = String(payload.id || payload.event_id || '').trim();
    if (!eventId) {
      res.status(400).send('Missing event id');
      return;
    }

    const eventRef = db.collection('webhook_events').doc(`${provider}_${eventId}`);
    const existing = await eventRef.get();
    if (existing.exists) {
      res.status(200).json({ ok: true, duplicate: true });
      return;
    }

    // Extract normalized metadata attached at checkout creation time.
    const meta =
      payload?.data?.object?.metadata ||
      payload?.payload?.payment?.entity?.notes ||
      {};
    const uid = String(meta.uid || '').trim();
    const plan = String(meta.plan || 'pro_monthly').trim();
    const status = String(meta.status || 'active').trim();
    const days = plan === 'pro_annual' ? 365 : 30;
    const expiresAt = Timestamp.fromDate(
      new Date(Date.now() + days * 24 * 60 * 60 * 1000)
    );

    if (!uid) {
      res.status(400).send('Missing uid metadata');
      return;
    }

    await db.runTransaction(async (tx) => {
      tx.set(eventRef, {
        provider,
        eventId,
        uid,
        processedAt: FieldValue.serverTimestamp(),
      });
      tx.set(
        db.collection('users').doc(uid).collection('entitlements').doc('current'),
        {
          tier: plan,
          status,
          provider,
          expiresAt,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
    });

    res.status(200).json({ ok: true });
  }
);
