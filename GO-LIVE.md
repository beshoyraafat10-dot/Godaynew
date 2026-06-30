# GoDay — Go-Live Gate

**Purpose:** Run this document top-to-bottom on staging, then repeat the
cutover checklist on production. Every checkbox must be ticked and every
automated test must print PASS before real users or real money touch the
system.

---

## Important notes before you start

- **Never run `supabase/seed.sql` against any real project** — it creates
  `admin@goday.app` demo accounts.
- Migrations are applied in strict ascending order: `000` → `001` → … → `009`.
- `pg_net` and `pg_cron` must be enabled in Supabase Dashboard →
  Database → Extensions **before** running `000_foundational_schema.sql`.
- All SQL blocks below are meant to be pasted into the Supabase SQL Editor
  (which runs as the `postgres` superuser).

---

## Part 1 — Automated security test suite (staging)

Apply migrations `000`–`009` to a clean staging project, then run the three
test files in order. Any FAIL = stop and fix before continuing.

### How to apply migrations

```bash
# In your local repo (Supabase CLI must be logged in and linked to staging):
supabase db push --linked
# — or paste each migration file into SQL Editor in order —
```

### 1A. Run `supabase/tests/007_verify_security.sql`

Paste the full contents of
[supabase/tests/007_verify_security.sql](supabase/tests/007_verify_security.sql)
into SQL Editor and execute. Expected output (15 tests):

```
NOTICE: TEST 1  PASS: handle_new_user ignores metadata role — role = user
NOTICE: TEST 2  PASS: non-admin REST PATCH of role raises insufficient_privilege
NOTICE: TEST 3  PASS: non-admin REST PATCH of permissions raises insufficient_privilege
NOTICE: TEST 4  PASS: non-admin REST PATCH of blocked raises insufficient_privilege
NOTICE: TEST 5  PASS: non-admin REST PATCH of wallet_balance raises RLS violation
NOTICE: TEST 6  PASS: wallet RPC still works after trigger (regression)
NOTICE: TEST 7  PASS: set_user_blocked RPC works for admin
NOTICE: TEST 8  PASS: update_user_permissions RPC works for admin
NOTICE: TEST 9  PASS: non-admin cannot call set_user_blocked
NOTICE: TEST 10 PASS: non-admin cannot call update_user_permissions
NOTICE: TEST 11 PASS: user cannot self-confirm booking (status → confirmed blocked)
NOTICE: TEST 12 PASS: user cannot self-approve payment (status → completed blocked)
NOTICE: TEST 13 PASS: uploadReceipt transition allowed (pending_payment → pending_payment_review)
NOTICE: TEST 14 PASS: all 4 disallowed booking status jumps blocked
NOTICE: TEST 15 PASS: admin can approve and reject normally
```

### 1B. Run `supabase/tests/009_verify_vault_security.sql`

Paste the full contents of
[supabase/tests/009_verify_vault_security.sql](supabase/tests/009_verify_vault_security.sql)
into SQL Editor. Expected output (7 tests):

```
NOTICE: TEST V1 PASS: supabase_service_role_key is not present in app_settings
NOTICE: TEST V2 PASS: guard trigger blocked re-insertion — ...
NOTICE: TEST V3 PASS: anon user sees 0 rows for supabase_service_role_key
NOTICE: TEST V4 PASS: authenticated role has no access to vault.decrypted_secrets
NOTICE: TEST V5 PASS: Vault secret readable as postgres, length = NNN chars  ← after vault.create_secret()
NOTICE: TEST V6 PASS: invoke_send_email() reads key from vault.decrypted_secrets
NOTICE: TEST V7 INFO: N non-secret app_settings rows readable by anon
```

### 1C. REST spot-check (from browser or curl)

```bash
# Replace <ref> and <anon-key> with staging values.
# Must return [] (empty array) — row was deleted by migration 009.
curl "https://<ref>.supabase.co/rest/v1/app_settings?key=eq.supabase_service_role_key" \
  -H "apikey: <anon-key>"
# Expected: []
```

**All 22 automated checks must show PASS/INFO before continuing.**

---

## Part 2 — End-to-end smoke test (staging)

Run each journey in order. Use the staging Supabase dashboard (Table Editor /
SQL Editor) to verify the DB side effects at each step.

> **Setup first:** Create one trip in the dashboard with `available_seats = 5`,
> a trip date at least 7 days out, and `price_per_person = 100`.

---

### Journey 1 — Signup / auth

```sql
-- After registering through the app (email + password):
SELECT id, email, role, blocked
FROM public.users
WHERE email = 'smoke-test@example.com';
-- Expected: role = 'user', blocked = false
```

- [ ] Profile row created with `role = 'user'` regardless of any metadata passed
- [ ] Login by email works
- [ ] Block the user via admin RPC: `SELECT public.set_user_blocked('<id>', true);`
- [ ] Blocked user receives 400 / "User is blocked" on next login attempt
- [ ] Unblock: `SELECT public.set_user_blocked('<id>', false);`

---

### Journey 2 — Wallet booking

**2a. Admin creates a topup request manually (simulating the app flow):**

```sql
-- Create a topup row as if the user submitted it
INSERT INTO public.topups (user_id, amount, status, payment_method)
VALUES ('<user-id>', 500, 'pending', 'bank_transfer')
RETURNING id;
```

**2b. Admin approves the topup (use the admin UI or the approveTopup RPC).**

```sql
-- Verify wallet balance increased
SELECT wallet_balance FROM public.users WHERE id = '<user-id>';
-- Expected: 500
```

- [ ] `topup_approved` email arrives in inbox

**2c. User books the trip via the app (wallet payment path).**

```sql
-- Record seats_before
SELECT available_seats FROM public.trip_dates WHERE id = '<date-id>';

-- After booking:
SELECT status, payment_source, total_price
FROM public.bookings
WHERE user_id = '<user-id>'
ORDER BY created_at DESC LIMIT 1;
-- Expected: status = 'confirmed', payment_source = 'wallet', total_price = 100

SELECT available_seats FROM public.trip_dates WHERE id = '<date-id>';
-- Expected: seats_before - 1

SELECT wallet_balance FROM public.users WHERE id = '<user-id>';
-- Expected: 400  (500 - 100)

SELECT * FROM public.audit_logs WHERE action = 'create_wallet'
ORDER BY created_at DESC LIMIT 1;
-- Expected: 1 row, metadata shows wallet_deducted = 100
```

- [ ] Seat count decremented exactly once (no double-decrement)
- [ ] Wallet balance decremented by exactly `total_price`
- [ ] `booking_confirmed` email arrives in inbox
- [ ] Audit log row present

---

### Journey 3 — Bank-transfer booking

**3a. User books the trip via the app (bank transfer path).**

```sql
SELECT status, payment_source FROM public.bookings
WHERE user_id = '<user-id>'
ORDER BY created_at DESC LIMIT 1;
-- Expected: status = 'pending_payment', payment_source = 'bank_transfer'

SELECT status FROM public.payments
WHERE booking_id = '<booking-id>';
-- Expected: status = 'awaiting_receipt'
```

- [ ] Payment instructions email received

**3b. User attempts to self-confirm (must fail):**

```bash
# As the authenticated user (use their JWT):
curl -X PATCH "https://<ref>.supabase.co/rest/v1/bookings?id=eq.<booking-id>" \
  -H "Authorization: Bearer <user-jwt>" \
  -H "apikey: <anon-key>" \
  -H "Content-Type: application/json" \
  -d '{"status": "confirmed"}'
# Expected: HTTP 400 or 403, "new row violates row-level security policy"
```

**3c. User uploads receipt (normal path) via the app.**

```sql
SELECT status FROM public.bookings WHERE id = '<booking-id>';
-- Expected: pending_payment_review

SELECT status FROM public.payments WHERE booking_id = '<booking-id>';
-- Expected: pending_review
```

**3d. User attempts to self-approve payment (must fail):**

```bash
curl -X PATCH "https://<ref>.supabase.co/rest/v1/payments?booking_id=eq.<booking-id>" \
  -H "Authorization: Bearer <user-jwt>" \
  -H "apikey: <anon-key>" \
  -H "Content-Type: application/json" \
  -d '{"status": "completed"}'
# Expected: HTTP 400 or 403, RLS violation
```

**3e. Admin approves the payment via the admin UI.**

```sql
SELECT status FROM public.bookings WHERE id = '<booking-id>';
-- Expected: confirmed

SELECT status FROM public.payments WHERE booking_id = '<booking-id>';
-- Expected: completed
```

- [ ] `booking_confirmed` email arrives in inbox
- [ ] Seat count unchanged (seats were already decremented at booking creation)

---

### Journey 4 — Expiry

**4a. Create a bank-transfer booking (Journey 3 step a).**

**4b. Trigger expiry manually (no need to wait 48 h on staging):**

```sql
-- Backdate the booking to simulate 48+ hours ago
UPDATE public.bookings
SET created_at = now() - interval '49 hours'
WHERE id = '<booking-id>';

-- Run the expiry job
SELECT public.expire_pending_bookings();
-- Expected: 1  (one booking expired)
```

```sql
SELECT status FROM public.bookings WHERE id = '<booking-id>';
-- Expected: cancelled

SELECT available_seats FROM public.trip_dates WHERE id = '<date-id>';
-- Expected: original count restored

SELECT * FROM public.audit_logs WHERE entity_id = '<booking-id>'::uuid
ORDER BY created_at DESC LIMIT 1;
-- Expected: action = 'expire', new_status = 'cancelled'
```

- [ ] `booking_expired` email arrives in inbox
- [ ] Seat restored

---

### Journey 5 — Cancellation / refund (wallet booking)

**5a. Create a wallet booking (Journey 2).**

**5b. Ensure the trip date is MORE than `cancellation_policy_hours` away.**

```sql
-- Set policy if not set (e.g., 24 hours)
UPDATE public.trips SET cancellation_policy_hours = 24
WHERE id = '<trip-id>';
```

**5c. User cancels via the app (cancel_booking RPC).**

```sql
SELECT status FROM public.bookings WHERE id = '<booking-id>';
-- Expected: cancelled

SELECT wallet_balance FROM public.users WHERE id = '<user-id>';
-- Expected: restored to pre-booking amount

SELECT available_seats FROM public.trip_dates WHERE id = '<date-id>';
-- Expected: original count restored

SELECT * FROM public.audit_logs WHERE action = 'cancel_wallet'
ORDER BY created_at DESC LIMIT 1;
-- Expected: 1 row with refund_amount = total_price
```

- [ ] `booking_cancelled` email arrives in inbox
- [ ] Wallet refund is exactly `total_price` (comes from DB, not caller-controlled)

**5d. Test cancellation INSIDE policy window (no refund):**

```sql
UPDATE public.trip_dates
SET trip_date = (now() AT TIME ZONE 'Africa/Cairo')::date
WHERE id = '<date-id>';
-- Trip is today → inside any policy window

-- Cancel again with a fresh wallet booking
```

```sql
SELECT wallet_balance FROM public.users WHERE id = '<user-id>';
-- Expected: unchanged (no refund)

SELECT action FROM public.audit_logs WHERE entity_id = '<booking-id>'::uuid
ORDER BY created_at DESC LIMIT 1;
-- Expected: action = 'cancel_no_refund'
```

---

### Journey 6 — Company dashboard isolation

**6a. Create a company account:**

```bash
curl -X POST "https://<ref>.supabase.co/functions/v1/admin-create-user" \
  -H "Authorization: Bearer <admin-jwt>" \
  -H "Content-Type: application/json" \
  -d '{
    "email": "company@example.com",
    "password": "secure-password-123",
    "full_name": "Example Corp",
    "phone": "+201000000001",
    "role": "company"
  }'
# Expected: HTTP 200, { "user": { ... } }
```

**6b. Create two trips: one owned by this company, one not.**

```sql
-- company_id must match the users.id of the company account
```

**6c. Log in as the company account and visit the dashboard.**

- [ ] Only trips/bookings for this company's trips are visible
- [ ] No other users' data visible

---

### Journey 7 — Admin operations

**7a. Create staff account:**

```bash
curl -X POST "https://<ref>.supabase.co/functions/v1/admin-create-user" \
  -H "Authorization: Bearer <admin-jwt>" \
  -H "Content-Type: application/json" \
  -d '{
    "email": "staff@yourcompany.com",
    "password": "secure-staff-password",
    "full_name": "Staff Member",
    "phone": "+201000000002",
    "role": "staff",
    "permissions": [
      "approve_topups","approve_payments","manage_trips","manage_bookings",
      "manage_users","manage_categories","view_reports","manage_settings"
    ]
  }'
# Expected: HTTP 200
```

```sql
SELECT role, permissions FROM public.users WHERE email = 'staff@yourcompany.com';
-- Expected: role = 'staff', permissions = full 8-value array
```

**7b. Block/unblock a user via RPC:**

```sql
SELECT public.set_user_blocked('<user-id>', true);
SELECT blocked FROM public.users WHERE id = '<user-id>';
-- Expected: true

SELECT public.set_user_blocked('<user-id>', false);
SELECT blocked FROM public.users WHERE id = '<user-id>';
-- Expected: false
```

**7c. Approve then reject a payment via admin UI** — confirm booking status
transitions correctly and emails land.

**7d. Reports page:**

- [ ] Revenue, booking counts, user counts all populate
- [ ] Date filters work

---

### Journey 8 — i18n / RTL

- [ ] Switch language to Arabic in user settings
- [ ] All labels, buttons, and navigation switch to Arabic text
- [ ] Page layout flips to RTL (`dir="rtl"` on root element)
- [ ] Emails sent after language switch use Arabic templates

---

## Part 3 — Concurrency test (W3-OR4)

This test fires two simultaneous booking requests for the same trip date with
**exactly 1 seat remaining**. Only one must succeed.

### Setup

```sql
-- Create a trip date with exactly 1 seat
INSERT INTO public.trip_dates (trip_id, trip_date, start_time, available_seats)
VALUES ('<trip-id>', (now() + interval '10 days')::date, '09:00:00', 1)
RETURNING id;
-- Note the id as <date-id>

-- Update trips.available_seats to match
UPDATE public.trips SET available_seats = 1 WHERE id = '<trip-id>';
```

You need **two authenticated user JWTs** (`USER_JWT_A` and `USER_JWT_B`).

### Run the concurrent test

```bash
#!/bin/bash
# save as test_concurrency.sh — run from a Unix shell or Git Bash

SUPABASE_URL="https://<ref>.supabase.co"
ANON_KEY="<anon-key>"
TRIP_ID="<trip-id>"
DATE_ID="<date-id>"
USER_JWT_A="<jwt-user-a>"
USER_JWT_B="<jwt-user-b>"
USER_ID_A="<user-id-a>"
USER_ID_B="<user-id-b>"

PAYLOAD_A=$(cat <<EOF
{
  "p_user_id":"$USER_ID_A","p_trip_id":"$TRIP_ID","p_trip_date_id":"$DATE_ID",
  "p_seats_count":1,"p_pickup_point_id":null,"p_main_contact_phone":"+201000000001",
  "p_email":"user-a@example.com","p_user_notes":"","p_emergency_contact":"",
  "p_passengers":[]
}
EOF
)

PAYLOAD_B=$(cat <<EOF
{
  "p_user_id":"$USER_ID_B","p_trip_id":"$TRIP_ID","p_trip_date_id":"$DATE_ID",
  "p_seats_count":1,"p_pickup_point_id":null,"p_main_contact_phone":"+201000000002",
  "p_email":"user-b@example.com","p_user_notes":"","p_emergency_contact":"",
  "p_passengers":[]
}
EOF
)

# Fire both requests simultaneously using background jobs
curl -s -X POST "$SUPABASE_URL/rest/v1/rpc/create_wallet_booking" \
  -H "Authorization: Bearer $USER_JWT_A" \
  -H "apikey: $ANON_KEY" \
  -H "Content-Type: application/json" \
  -d "$PAYLOAD_A" &
PID_A=$!

curl -s -X POST "$SUPABASE_URL/rest/v1/rpc/create_wallet_booking" \
  -H "Authorization: Bearer $USER_JWT_B" \
  -H "apikey: $ANON_KEY" \
  -H "Content-Type: application/json" \
  -d "$PAYLOAD_B" &
PID_B=$!

wait $PID_A; RESULT_A=$?
wait $PID_B; RESULT_B=$?

echo "User A exit: $RESULT_A"
echo "User B exit: $RESULT_B"
```

### Expected outcome

```
Exactly one response is a UUID (success).
The other contains: "Seat availability changed"

Verify in DB:
SELECT available_seats FROM public.trip_dates WHERE id = '<date-id>';
-- Expected: 0

SELECT COUNT(*) FROM public.bookings
WHERE trip_date_id = '<date-id>' AND status = 'confirmed';
-- Expected: 1  (not 2)
```

The `FOR UPDATE` lock in `create_wallet_booking` serializes concurrent calls;
the second caller finds `available_seats = 0` and raises `Seat availability
changed`. If you get two successful bookings, the lock is not working — stop
and investigate before going live.

---

## Part 4 — Production cutover checklist

Run this **only after staging has a clean bill of health** (all Part 1–3
checks green).

### Infrastructure

- [ ] **1.** Supabase project is on the **Pro plan** (required for PITR and
      higher connection limits)
- [ ] **2.** **PITR enabled:** Dashboard → Database → Backups → Point in Time
      Recovery → Enable (7-day minimum recommended)
- [ ] **3.** Note your project ref: `https://app.supabase.com/project/<ref>`

### Database

- [ ] **4.** Enable extensions in Dashboard → Database → Extensions:
  - [ ] `pg_net` — required for `invoke_send_email()` 
  - [ ] `pg_cron` — required for automated expiry / reminder jobs
  - [ ] `pgsodium` — required for Vault (usually pre-enabled on hosted projects)

- [ ] **5.** Apply migrations in order (do **not** run `seed.sql`):
  ```bash
  supabase db push --linked   # or paste each file into SQL Editor
  ```
  Confirm each one completes without errors. If any fails, fix before continuing.

- [ ] **6.** Add the project URL to `app_settings` (not a secret — safe for
      public read):
  ```sql
  INSERT INTO public.app_settings (key, value_en)
  VALUES ('supabase_project_url', 'https://<ref>.supabase.co')
  ON CONFLICT (key) DO UPDATE SET value_en = EXCLUDED.value_en;
  ```

- [ ] **7.** Store the service-role key in Vault (**SQL Editor only**, runs as
      postgres superuser):
  ```sql
  -- First check if secret already exists:
  SELECT id FROM vault.secrets WHERE name = 'supabase_service_role_key';

  -- If no row, create it:
  SELECT vault.create_secret(
    'eyJ<your-actual-service-role-key>',
    'supabase_service_role_key',
    'Service role key for send-email Edge Function authorization'
  );

  -- Verify:
  SELECT name, length(decrypted_secret) AS key_len
  FROM vault.decrypted_secrets
  WHERE name = 'supabase_service_role_key';
  -- Expected: 1 row, key_len ~ 200-250
  ```
  **Never put this key in `app_settings`.** Migration 009 guard trigger will
  reject it, but don't even try.

- [ ] **8.** Seed `payment_channels` rows are present (migration 004 inserts them;
      confirm with `SELECT * FROM public.payment_channels;` — 5 rows expected).

### Cron jobs

- [ ] **9.** Verify all 4 cron jobs and their backing functions exist.

  **Step 9a — jobs:**
  ```sql
  SELECT jobname, schedule, active FROM cron.job ORDER BY jobname;
  ```
  Expected: **4 rows, all `active = t`**

  | jobname | schedule |
  |---|---|
  | `expire-pending-bookings` | `*/15 * * * *` (every 15 min) |
  | `send-booking-recovery` | `0 */2 * * *` (every 2 h) |
  | `send-review-requests` | `0 9 * * *` (daily 09:00 UTC) |
  | `send-trip-reminders` | `*/30 * * * *` (every 30 min) |

  Note: `expire-pending-bookings` is registered twice in schema.sql — first at `0 * * * *`, then immediately rescheduled to `*/15 * * * *`. The final schedule is every 15 minutes.

  **Step 9b — backing functions:**
  ```sql
  SELECT proname
  FROM pg_proc
  WHERE proname IN (
    'expire_pending_bookings',
    'send_trip_reminders',
    'send_review_requests',
    'send_booking_recovery_emails'
  )
  ORDER BY proname;
  ```
  Expected: **4 rows** — all four names returned. If any are missing, the
  cron job fires but silently errors every run.

  **Gate: both queries must return 4 rows before launch.**

  If jobs are missing, register them:
  ```sql
  -- expire-pending-bookings (unschedule first in case it exists with wrong schedule)
  DO $$ BEGIN
    IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'expire-pending-bookings') THEN
      PERFORM cron.unschedule('expire-pending-bookings');
    END IF;
    PERFORM cron.schedule('expire-pending-bookings', '*/15 * * * *',
      'select public.expire_pending_bookings()');
  END $$;

  -- send-trip-reminders (cron.schedule upserts on duplicate name in pg_cron ≥1.4)
  SELECT cron.schedule('send-trip-reminders',  '*/30 * * * *',
    'select public.send_trip_reminders()');

  -- send-review-requests
  SELECT cron.schedule('send-review-requests', '0 9 * * *',
    'select public.send_review_requests()');

  -- send-booking-recovery
  DO $$ BEGIN
    IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'send-booking-recovery') THEN
      PERFORM cron.unschedule('send-booking-recovery');
    END IF;
    PERFORM cron.schedule('send-booking-recovery', '0 */2 * * *',
      'select public.send_booking_recovery_emails()');
  END $$;
  ```

  Sanity-check expiry function (should return 0 on a fresh prod DB):
  ```sql
  SELECT public.expire_pending_bookings();
  -- Expected: 0
  ```

### Storage

- [ ] **10.** Create storage buckets in Dashboard → Storage:
  - `receipts` — private (authenticated upload, admin read)
  - `trip-images` — public (optional: admin upload, public read)
  
  Or via SQL:
  ```sql
  INSERT INTO storage.buckets (id, name, public)
  VALUES ('receipts', 'receipts', false)
  ON CONFLICT (id) DO NOTHING;
  ```

### Edge Functions

- [ ] **11.** Deploy Edge Functions:
  ```bash
  supabase functions deploy admin-create-user --project-ref <ref>
  supabase functions deploy send-email --project-ref <ref>
  ```

- [ ] **12.** Set Edge Function secrets (Dashboard → Edge Functions → Secrets,
      or CLI). **Do NOT set `SUPABASE_ANON_KEY` or `SUPABASE_SERVICE_ROLE_KEY`
      or `SUPABASE_URL` — they are auto-injected. The `SUPABASE_` prefix is
      reserved and the CLI command will fail for those names.**
  ```bash
  supabase secrets set RESEND_API_KEY=re_xxxxxxxxxxxxxxxxxxxxxxxxxxxx
  # Optional:
  supabase secrets set EMAIL_FROM="GoDay <noreply@yourdomain.com>"
  ```

- [ ] **13.** Smoke-test `admin-create-user` is reachable:
  ```bash
  curl -s -o /dev/null -w "%{http_code}" \
    "https://<ref>.supabase.co/functions/v1/admin-create-user" \
    -H "Authorization: Bearer <random-token>"
  # Expected: 401 (unauthorized — function is running, just rejecting bad token)
  ```

- [ ] **14.** Smoke-test `send-email` is reachable:
  ```bash
  curl -s -o /dev/null -w "%{http_code}" \
    "https://<ref>.supabase.co/functions/v1/send-email"
  # Expected: 401 (function running, no auth provided)
  ```

### Email / Resend

- [ ] **15.** In Resend dashboard:
  - [ ] Add your sending domain (e.g., `goday.app`)
  - [ ] Add SPF record: `v=spf1 include:_spf.resend.com ~all`
  - [ ] Add DKIM records (Resend provides the exact DNS entries)
  - [ ] Add DMARC record: `v=DMARC1; p=none; rua=mailto:dmarc@yourdomain.com`
  - [ ] Wait for DNS propagation and confirm "Verified" in Resend dashboard
  - [ ] Set `EMAIL_FROM` secret to match your verified domain:
        `"GoDay <noreply@goday.app>"`

- [ ] **16.** Send a test email end-to-end:
  ```sql
  -- Triggers invoke_send_email → pg_net POST → send-email Edge Function → Resend
  -- Use a real booking_id from a staging confirmed booking:
  SELECT public.invoke_send_email(
    jsonb_build_object('type', 'booking_confirmed', 'booking_id', '<any-confirmed-booking-id>')
  );
  -- Check email_delivery_logs:
  SELECT success, error_message FROM public.email_delivery_logs
  ORDER BY created_at DESC LIMIT 1;
  -- Expected: success = true, error_message = null
  ```

### Frontend deployment (Netlify)

- [ ] **17.** In Netlify → Site Settings → Environment Variables, set:
  ```
  VITE_SUPABASE_URL        = https://<ref>.supabase.co
  VITE_SUPABASE_ANON_KEY   = eyJ...   (anon/public key — safe to expose)
  ```
  No other secrets in Netlify env vars. Service-role key never touches Netlify.

- [ ] **18.** Trigger production deploy:
  ```bash
  git push origin main   # or click "Deploy site" in Netlify
  ```

- [ ] **19.** Verify [netlify.toml](netlify.toml) redirect rule is active:
  direct-navigate to any deep link (e.g., `/trips/some-id`) — must load the app,
  not 404.

### First admin account (never use seed.sql)

- [ ] **20.** Create the first admin account directly in Supabase Auth:
  ```
  Dashboard → Authentication → Users → Invite User
  Email: admin@yourcompany.com
  ```

- [ ] **21.** After the user accepts the invite and sets a password, set their
      role to admin in SQL Editor:
  ```sql
  UPDATE public.users
  SET role = 'admin'
  WHERE email = 'admin@yourcompany.com';
  -- Verify:
  SELECT id, email, role FROM public.users WHERE email = 'admin@yourcompany.com';
  -- Expected: role = 'admin'
  ```
  The `guard_user_self_update` trigger will not fire here because this is a
  direct postgres-role UPDATE (not a REST PATCH from an authenticated session).

- [ ] **22.** Log in as the admin in the production app; confirm the admin
      dashboard is accessible.

### Pre-launch RLS audit

- [ ] **23.** Run Part 1 automated test suite against the production DB (same SQL
      files). All 22 checks must pass.

- [ ] **24.** REST spot-check the key leak is closed on production:
  ```bash
  curl "https://<prod-ref>.supabase.co/rest/v1/app_settings?key=eq.supabase_service_role_key" \
    -H "apikey: <anon-key>"
  # Expected: []
  ```

---

## Part 5 — Production smoke test (real accounts, real money)

Run every step below before declaring launch. Use a real email address you
control for the test-customer account. Use the smallest booking amount available
on your cheapest trip.

> **Do NOT use `supabase/seed.sql` or demo accounts. All accounts in this
> section must be freshly registered on the live production site.**

---

### Step 5.1 — Register test-customer account

**Do:** Sign up on the live production site with a new email you control
(e.g., your personal Gmail). Complete signup normally.

**Verify (SQL Editor on production):**
```sql
SELECT id, email, role, wallet_balance, blocked
FROM   public.users
WHERE  email = 'your-test@gmail.com';
-- Expected: role = 'user', wallet_balance = 0, blocked = false
```

- [ ] `role = 'user'` — if anything else, `handle_new_user()` trigger is broken. **STOP.**
- [ ] `wallet_balance = 0`
- [ ] `blocked = false`

---

### Step 5.2 — Bank-transfer booking (critical path)

#### 5.2a — Create the booking

**Do:** As the test-customer, book 1 seat on an active trip via bank transfer.
Note the booking code shown on the confirmation screen.

**Verify seats decremented and statuses correct:**
```sql
SELECT
  b.id,
  b.booking_code,
  b.status            AS booking_status,
  b.payment_source,
  b.total_price,
  p.status            AS payment_status,
  td.available_seats
FROM   public.bookings b
JOIN   public.payments  p  ON p.booking_id  = b.id
JOIN   public.trip_dates td ON td.id = b.trip_date_id
WHERE  b.user_id = (SELECT id FROM public.users WHERE email = 'your-test@gmail.com')
ORDER BY b.created_at DESC
LIMIT  1;
```

Expected:
| Column | Value |
|---|---|
| `booking_status` | `pending_payment` |
| `payment_status` | `awaiting_receipt` |
| `payment_source` | `bank_transfer` |
| `available_seats` | pre-booking value **− 1** (seats lock immediately on booking creation) |

- [ ] Booking status = `pending_payment`
- [ ] Payment status = `awaiting_receipt`
- [ ] Seats decremented by 1 on the trip date row
- [ ] Payment-instructions screen shows **real** bank name / IBAN / account number
      (from `app_settings` — not placeholder text)
- [ ] "Booking instructions" email received in inbox (check spam if not in inbox)

#### 5.2b — Upload receipt

**Do:** On the booking detail page, upload any image as the payment receipt.

**Verify:**
```sql
SELECT b.status, p.status AS payment_status, p.receipt_url IS NOT NULL AS has_receipt
FROM   public.bookings b
JOIN   public.payments p ON p.booking_id = b.id
WHERE  b.booking_code = '<your-booking-code>';
-- Expected: b.status = 'pending_payment_review', p.status = 'pending_review', has_receipt = true
```

- [ ] `booking_status = 'pending_payment_review'`
- [ ] `payment_status = 'pending_review'`
- [ ] `has_receipt = true`

#### 5.2c — Admin approves payment

**Do:** Log in as admin. Find the booking. Approve the payment.

**Verify booking confirmed and email logged:**
```sql
-- Booking and payment final status
SELECT b.status, p.status AS payment_status
FROM   public.bookings b
JOIN   public.payments p ON p.booking_id = b.id
WHERE  b.booking_code = '<your-booking-code>';
-- Expected: b.status = 'confirmed', p.status = 'completed'

-- Email delivery log — must have a success row for this booking
SELECT event_type, success, error_message, created_at
FROM   public.email_delivery_logs
WHERE  entity_id = (SELECT id FROM public.bookings WHERE booking_code = '<your-booking-code>')
ORDER BY created_at;
-- Expected: at least one row with event_type = 'booking_confirmed', success = true
```

- [ ] `booking_status = 'confirmed'`
- [ ] `payment_status = 'completed'`
- [ ] `email_delivery_logs` has `success = true` row for `booking_confirmed`
- [ ] Confirmation email physically landed in test-customer inbox (not just log)

#### 5.2d — Seat-count integrity check

```sql
-- available_seats must be consistent with active bookings
SELECT
  td.total_seats,
  td.available_seats                               AS db_available,
  td.total_seats
    - COUNT(b.id) FILTER (
        WHERE b.status IN ('confirmed', 'pending_payment', 'pending_payment_review')
      )                                            AS expected_available
FROM  public.trip_dates td
LEFT JOIN public.bookings b ON b.trip_date_id = td.id
WHERE td.id = '<your-trip-date-id>'
GROUP BY td.id, td.total_seats, td.available_seats;
-- db_available must equal expected_available.
-- Any mismatch = seat accounting bug. DO NOT launch until resolved.
```

- [ ] `db_available = expected_available` — if they differ, **STOP**

---

### Step 5.3 — Wallet path (launch-day scope: YES)

Wallet is fully launched. Run this quick check end-to-end.

#### 5.3a — Submit top-up request

**Do:** As the test-customer, submit a top-up request for a small amount
(e.g., 100 EGP) via the app.

**Verify:**
```sql
SELECT amount, status FROM public.topups
WHERE  user_id = (SELECT id FROM public.users WHERE email = 'your-test@gmail.com')
ORDER BY created_at DESC LIMIT 1;
-- Expected: status = 'pending_review'
```

- [ ] Top-up row at `status = 'pending_review'`

#### 5.3b — Admin approves top-up

**Do:** Approve the top-up in the admin panel.

**Verify balance and email:**
```sql
SELECT wallet_balance FROM public.users
WHERE  email = 'your-test@gmail.com';
-- Expected: 100 (or whatever amount you submitted)
```

- [ ] `wallet_balance` equals the approved amount
- [ ] `topup_approved` email received in test-customer inbox

#### 5.3c — Wallet booking

**Do:** As the test-customer, book 1 seat on a trip using the wallet
(ensure trip price ≤ wallet balance).

**Verify atomic deduction and auto-confirm:**
```sql
SELECT
  b.status,
  b.payment_source,
  b.total_price,
  u.wallet_balance,
  td.available_seats
FROM  public.bookings b
JOIN  public.users u      ON u.id = b.user_id
JOIN  public.trip_dates td ON td.id = b.trip_date_id
WHERE u.email = 'your-test@gmail.com'
  AND b.payment_source = 'wallet'
ORDER BY b.created_at DESC LIMIT 1;
```

Expected:
| Column | Value |
|---|---|
| `status` | `confirmed` (wallet bookings auto-confirm) |
| `wallet_balance` | prior balance − `total_price` |
| `available_seats` | decremented by seats_count |

- [ ] `status = 'confirmed'`
- [ ] `wallet_balance` correctly decremented
- [ ] `available_seats` correctly decremented
- [ ] `booking_confirmed` email received in inbox

---

### Step 5.4 — Email deliverability final confirm

Restate as a hard GO gate: the Resend domain-verified test from sub-phase 4
must have produced `success = true` AND physical inbox delivery (not spam).

**Verify the full email log from the smoke test is clean:**
```sql
SELECT event_type, success, error_message, created_at
FROM   public.email_delivery_logs
ORDER BY created_at DESC
LIMIT  20;
-- Every row must have success = true.
-- Any success = false row is a NO-GO until root-caused and fixed.
```

- [ ] All `email_delivery_logs` rows from smoke test have `success = true`
- [ ] No rows missing (edge-function never called → pg_net not working)
- [ ] Emails physically landed in inbox, not spam

---

### Step 5.5 — Clean up smoke-test bookings

Cancel the bank-transfer smoke booking in the admin panel so a fake-receipt
booking doesn't sit in your production data.

```sql
-- Confirm cancellation and seat restoration
SELECT status FROM public.bookings WHERE booking_code = '<booking-code>';
-- Expected: 'cancelled'

SELECT available_seats FROM public.trip_dates WHERE id = '<trip-date-id>';
-- Expected: restored to pre-smoke value
```

For the wallet booking: if it was cheap enough to leave in production as a
real booking — fine. If you want to cancel, do so via admin; wallet refund
fires automatically via `refund_wallet_cancellation()`.

---

## Day-1 watch list

After opening to real customers, monitor these for the first 24 hours:

**Email pipeline health:**
```sql
-- Any failures in the last hour
SELECT event_type, error_message, created_at
FROM   public.email_delivery_logs
WHERE  success = false
  AND  created_at > now() - interval '1 hour'
ORDER BY created_at DESC;
-- Expected: 0 rows. Failures here mean the Edge Function is erroring —
-- check send-email logs in Supabase Dashboard → Edge Functions → Logs.
```

**Cron job execution:**
```sql
-- Last run of each job and its outcome
SELECT jobname, start_time, end_time, status, return_message
FROM   cron.job_run_details
WHERE  start_time > now() - interval '2 hours'
ORDER BY start_time DESC;
-- All status values should be 'succeeded'.
-- 'failed' rows mean the backing function threw an exception —
-- run the function manually (SELECT public.expire_pending_bookings();) to diagnose.
```

**Seat-count sanity sweep (run after first real bookings):**
```sql
SELECT
  t.title_en,
  td.trip_date,
  td.total_seats,
  td.available_seats,
  td.total_seats
    - COUNT(b.id) FILTER (
        WHERE b.status IN ('confirmed','pending_payment','pending_payment_review')
      ) AS expected_available
FROM  public.trip_dates td
JOIN  public.trips t ON t.id = td.trip_id
LEFT JOIN public.bookings b ON b.trip_date_id = td.id
GROUP BY t.title_en, td.trip_date, td.total_seats, td.available_seats, td.id
HAVING td.available_seats != td.total_seats
    - COUNT(b.id) FILTER (
        WHERE b.status IN ('confirmed','pending_payment','pending_payment_review')
      )
ORDER BY t.title_en, td.trip_date;
-- Expected: 0 rows. Any row here = seat accounting discrepancy — investigate immediately.
```

**Pending bookings about to auto-expire:**
```sql
-- Bank-transfer bookings older than 36 h still pending (will expire in < 12 h)
SELECT booking_code, created_at, age(now(), created_at) AS age
FROM   public.bookings
WHERE  status = 'pending_payment'
  AND  payment_source = 'bank_transfer'
  AND  created_at < now() - interval '36 hours'
ORDER BY created_at;
-- These users haven't uploaded receipts. Consider a manual outreach
-- before the 48-hour auto-cancel fires.
```

---

## Rollback plan

If something breaks after launch, act in this order:

**Frontend regression** (bad deploy, JS crash): Netlify → Deploys → find the
last green deploy → "Publish deploy." Takes ~30 seconds. Users are unaffected
while the rollback propagates.

**Edge Function broken** (emails failing): Supabase Dashboard → Edge Functions
→ `send-email` → redeploy previous version. `invoke_send_email()` swallows
exceptions so no booking transaction ever fails because of email — email simply
stops sending until the function is fixed. Users can still book; follow up
manually via admin if needed.

**Payment channel compromise** (wrong bank details published): Admin panel →
Settings → Payment Channels → disable the affected channel immediately. Users
who tried to book via that channel will see "unavailable" rather than wrong
details. Fix `app_settings` bank detail rows via SQL Editor, then re-enable.

**Data corruption / bad migration** (rows wrong, constraints violated): Do NOT
attempt manual fixes on a live DB under load. Dashboard → Settings → Backups →
Point in Time Recovery → choose a timestamp 2 minutes before the incident
began → restore. This is why Pro + PITR is a hard pre-launch gate.

**Key invariants — restore these before re-opening after any incident:**
```sql
-- All five must match expected values:
SELECT COUNT(*) FROM vault.secrets WHERE name = 'supabase_service_role_key';           -- 1
SELECT COUNT(*) FROM public.app_settings WHERE key = 'supabase_service_role_key';      -- 0
SELECT COUNT(*) FROM pg_trigger WHERE tgname = 'guard_user_self_update';               -- 1
SELECT COUNT(*) FROM pg_trigger WHERE tgname = 'guard_app_settings_no_secrets';        -- 1
SELECT COUNT(*) FROM pg_extension WHERE extname = 'pg_net';                            -- 1
SELECT COUNT(*) FROM cron.job WHERE active = true;                                     -- 4
```

---

## What is intentionally deferred to post-launch

These items are non-blocking. They are tracked for the first post-launch sprint.

| Item | What | Why deferred |
|---|---|---|
| **Sentry (W3-I2)** | Error monitoring, source maps, frontend error alerting | Add before first marketing push; no user-facing impact at launch |
| **W3-PG1b** | Admin approve/reject payment via SECURITY DEFINER RPCs instead of direct REST | Admin-only surface; RLS already blocks user abuse. Low urgency. |
| **W3-S1** | Staff-scoped RPCs calling `check_permission()` for all write operations | `check_permission()` is live; RPCs need wiring. Frontend uses direct REST for admin actions currently. |
| **W3-I3** | Full SPF/DKIM/DMARC alignment on sending domain | Resend domain verified; emails deliver. Full DNS alignment improves deliverability for high-volume send. |
| **W3-OR4 CI** | Automated concurrency test in CI pipeline | Manual test passed twice. Automate before next seat-booking change. |
| **iOS Capacitor** | App Store submission, push notifications, deep links | Separate release track; web launch is independent. |

---

## GO / NO-GO — Final Checklist

Tick every item. All must be green. One red = **NO-GO**.

### Infrastructure
- [ ] **I-1.** Build deploys clean on Netlify; production URL loads without config-error screen
- [ ] **I-2.** DevTools confirms app hits production Supabase ref (not staging)
- [ ] **I-3.** Supabase Pro plan active; PITR enabled and showing a recovery point
- [ ] **I-4.** `pg_cron` and `pg_net` extensions enabled

### Security
- [ ] **S-1.** All 9 migrations (000–009) applied in order; step-14 sanity check:
      `trigger_007=1, trigger_009=1, vault_secret=1, leaked_key=0, payment_channels=5`
- [ ] **S-2.** Anon-key leak curl returns `[]`:
      `GET /rest/v1/app_settings?key=eq.supabase_service_role_key`
- [ ] **S-3.** `007_verify_security.sql` — all 15 tests PASS on production
- [ ] **S-4.** `009_verify_vault_security.sql` — V1–V6 PASS on production (V4 PASS or WARN)
- [ ] **S-5.** No `SUPABASE_` secrets in Edge Function secrets list

### Edge Functions & Email
- [ ] **E-1.** `admin-create-user` deployed; returns 401 on bad token
- [ ] **E-2.** `send-email` deployed; `RESEND_API_KEY` and `EMAIL_FROM` set
- [ ] **E-3.** Resend domain verified (DNS records confirmed in Resend dashboard)
- [ ] **E-4.** Sub-phase 4 test email delivered with `success = true` in `email_delivery_logs`
      **and** physically landed in inbox (not spam)

### Content & Operations
- [ ] **C-1.** First real admin account created (not from seed); password changed
- [ ] **C-2.** Payment channels: `bank_transfer` enabled with real bank name / IBAN / account
- [ ] **C-3.** At least 1 active trip + active trip date visible to public
- [ ] **C-4.** Pickup points configured for that trip

### Cron Jobs
- [ ] **CR-1.** `SELECT jobname, schedule, active FROM cron.job ORDER BY jobname;`
      returns 4 rows, all `active = t`:
      `expire-pending-bookings (*/15)`, `send-booking-recovery (0 */2)`,
      `send-review-requests (0 9)`, `send-trip-reminders (*/30)`
- [ ] **CR-2.** `SELECT proname FROM pg_proc WHERE proname IN ('expire_pending_bookings',
      'send_trip_reminders', 'send_review_requests', 'send_booking_recovery_emails');`
      returns 4 rows
- [ ] **CR-3.** `SELECT public.expire_pending_bookings();` returns `0` (no error)

### Production Smoke Test (Part 5)
- [ ] **P-1.** Test-customer account registered; `role = 'user'`, `wallet_balance = 0`
- [ ] **P-2.** Bank-transfer booking created; `status = 'pending_payment'`,
      `payment status = 'awaiting_receipt'`, seats decremented immediately
- [ ] **P-3.** Payment instructions screen shows real bank details
- [ ] **P-4.** "Booking instructions" email received in inbox
- [ ] **P-5.** Receipt uploaded; `status = 'pending_payment_review'`
- [ ] **P-6.** Admin approved; `status = 'confirmed'`, `payment status = 'completed'`
- [ ] **P-7.** `email_delivery_logs` has `success = true` for `booking_confirmed`
- [ ] **P-8.** Confirmation email physically in test-customer inbox
- [ ] **P-9.** Seat-count integrity check: `db_available = expected_available`
- [ ] **P-10.** Wallet: top-up approved → balance correct → wallet booking confirmed →
       balance and seats both decremented correctly → confirmation email received
- [ ] **P-11.** All `email_delivery_logs` rows from smoke test have `success = true`
- [ ] **P-12.** Smoke-test booking cancelled; seats restored

---

**If all 24 items above are ticked: GO — open to real customers.**

**If any item is not ticked: NO-GO — fix it, re-run the relevant section,
then re-tick before opening.**
