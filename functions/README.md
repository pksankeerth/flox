# FLOX Billing Cloud Functions v2 Scaffold

Gateway-agnostic Firebase Cloud Functions v2 (`nodejs24`) scaffold for server-verified FLOX Pro entitlements.

## Architecture
- **Client read-only entitlements:** `users/{uid}/entitlements/current` is readable by the signed-in owner and **non-writable** by clients (`firestore.rules`).
- **Checkout session creation (`createCheckoutSession`):** Verifies the caller's Firebase ID Token (`Authorization: Bearer <token>`), checks `BILLING_ENFORCED`, and returns a checkout URL for QR scanning on TV.
- **Webhook receiver (`billingWebhook`):** Verifies Stripe (`stripe-signature`) or Razorpay (`x-razorpay-signature`) HMAC-SHA256 signatures, enforces idempotency via `webhook_events`, and atomically updates `users/{uid}/entitlements/current`.

## Environment / Secrets (Never commit real values)
- `BILLING_ENFORCED`: `'false'` (default) or `'true'` when live billing goes active.
- `PAYMENT_PROVIDER`: `'stripe'` or `'razorpay'`.
- `CHECKOUT_BASE_URL`: Checkout gateway base URL.
- `STRIPE_SECRET_KEY` / `STRIPE_WEBHOOK_SECRET` (when using Stripe).
- `RAZORPAY_KEY_SECRET` / `RAZORPAY_WEBHOOK_SECRET` (when using Razorpay).

## Manual Review & Deploy (Not run automatically in Wave 29)
1. Review `../firestore.rules` and ensure `firebase.json` references `"firestore": { "rules": "firestore.rules" }` and `"functions": { "source": "functions" }` when ready.
2. `cd functions && npm install`
3. `firebase deploy --only firestore:rules,functions --project my-streaming-apps-cloud`
