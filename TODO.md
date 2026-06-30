# GoDay — Implementation Tracker

> One item in progress at a time. Updated after every completed item.
> Migration files live in `supabase/migrations/`. All SQL goes through staging first.

---

## Wave 3 — Pre-Launch Blockers

### Week 1
- [x] W3-I0 — Foundational schema migration (`000_foundational_schema.sql`) ✓
- [ ] W3-I1 — Supabase Pro upgrade + PITR enabled (dashboard action)
- [x] W3-S3 — Verify `is_admin()` cannot be spoofed ✓ (reads public.users, not JWT — confirmed safe)
- [x] W3-S5 — `trip_dates_unique` partial unique index ✓
- [x] W3-F2 — `cancel_booking` RPC with Africa/Cairo timezone ✓ (delivered in W3-I0)
- [x] W3-F3 — Add audit log to `expire_pending_bookings` ✓

### Week 2
- [x] W3-S2 — Wallet theft guard audit ✓ (refund_wallet_cancellation fixed in W3-I0; both booking RPCs patched)
- [x] W3-COM — Commission snapshot columns on `bookings` ✓
- [x] W3-F1 — Bank transfer amount validation + mismatch warning ✓
- [x] W3-PG1 — Multi-channel payment display + `payment_channel` schema ✓
- [ ] W3-I3 — SPF/DKIM/DMARC via Resend *(separate workstream)*
- [ ] W3-PG1b — Enforce enabled-check in `create_bank_transfer_booking` (`006_booking_channel_enabled_check.sql`) — **low priority, run when convenient**

### Week 3
- [x] W3-PG2 — Admin receipt queue efficiency (channel filter, inline preview, mismatch badge) ✓
- [ ] W3-I2 — Sentry error tracking setup (frontend + Edge Functions)
- [ ] W3-T1 — Manual SQL test scripts (`test_booking_flow.sql`, `test_permissions.sql`)

### Week 4
- [ ] W3-S1 — Convert `approvePayment`, `rejectPayment`, `toggleBlockedUser`, `updateUserPermissions` to SECURITY DEFINER RPCs — **L (5-7 days)**
- [ ] W3-OR4 — Concurrency test for seat double-booking (run on staging)

---

## Wave 4 — First 60 Days Post-Launch

### Bug fixes (week 1 post-launch)
- [ ] W4-BF4 — ManageUsersPage search debounce (350ms)
- [ ] W4-BF1 — `handleBookingRecovery` status guard
- [ ] W4-BF2 — Optimistic wallet update on cancel (gate on `cancel_booking` returning numeric refund amount)
- [ ] W4-BF3 — `window.prompt()` → inline rejection modal

### Operational reliability
- [ ] W4-OR1 — Login and top-up rate limiting
- [ ] W4-OR2 — Email delivery monitoring (pg_cron daily alert)
- [ ] W4-OR3 — Supabase Realtime on PaymentReviewPage

### Admin efficiency
- [ ] W4-WA1 — Wallet adoption tracking (weekly % on Reports page)
- [ ] W4-AE1 — Admin receipt throughput metric (per-day, per-channel)
- [ ] W4-AE2 — Trusted user indicator in receipt queue

---

## Wave 5 — Business Growth

### Commission module
- [ ] W5-C1 — Commission activation in booking RPCs + `company_earnings` table
- [ ] W5-C2 — Monthly payout generation RPC + admin UI
- [ ] W5-C3 — Company financial dashboard

### Operations
- [ ] W5-O1 — Self-serve company onboarding with admin approval
- [ ] W5-O2 — Company-initiated trip cancellation with mass refund
- [ ] W5-O3 — Bulk passenger manifest export (CSV)

### Growth / P3
- [ ] W5-G1 — WhatsApp notifications *(start Business Account application early)*
- [ ] W5-G2 — QR code tickets (generation + scanning UI)
- [ ] W5-G3 — SSR/SSG for trip pages *(defer until month-3 traffic data)*
- [ ] W5-G4 — Referral system *(defer until month-3 acquisition data)*

---

## Migrations index

| File | Item | Status |
|---|---|---|
| `000_foundational_schema.sql` | W3-I0 | ✓ applied |
| `001_trip_dates_unique.sql` | W3-S5 | ✓ applied |
| `002_expire_pending_bookings_audit.sql` | W3-F3 | ✓ applied |
| `003_bookings_commission_columns.sql` | W3-COM | ✓ applied |
| `004_payment_channels.sql` | W3-PG1 | ✓ applied |
| `005_bank_transfer_booking_channel.sql` | W3-PG1 | ✓ applied |
| `006_booking_channel_enabled_check.sql` | W3-PG1b | pending (low priority) |
