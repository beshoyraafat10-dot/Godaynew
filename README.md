# GO Day

GO Day is a mobile-first daily trips booking app for Egypt. It was rebuilt from the supplied Sign Up and Home screenshots as the official design reference, then extended into a full user booking flow and admin dashboard.

## Design system extracted from the screenshots

The app uses the screenshots as the visual source of truth:

- **Primary brand color:** bright yellow, used for main CTAs, bottom navigation, footer, badges, and active states.
- **Secondary colors:** teal/blue for GO Day identity and travel illustration accents; orange/gold for Egypt/desert imagery; black for borders and primary text.
- **Typography:** bold rounded sans-serif for headings/buttons; small compact metadata; a serif accent for the auth subtitle/footer links to match the sign-up screenshot.
- **Borders:** black 2px borders on inputs, buttons, admin cards, and key panels.
- **Radius:** rounded input fields, pill buttons, circular category cards, rounded image cards.
- **Buttons:** yellow filled primary buttons with white bold text; white outlined secondary buttons with black border.
- **Inputs:** white background, black border, rounded rectangle, compact placeholder style.
- **Cards:** image-led trip cards with rounded image, heart badge, small location/date metadata, and yellow Book Now pill.
- **Navigation:** mobile bottom yellow tab bar, simple top header, logo, language switcher, profile/login action.
- **Tone:** clean, cheerful, Egyptian trip-booking focused, not a generic travel template.

## Implemented pages

### User pages

- Sign Up
- Login
- Forgot Password
- Home
- Trips Listing
- Trip Details
- Booking
- Booking Review
- Bank Transfer Payment Instructions
- Upload Payment Receipt
- Booking Pending Review
- My Bookings
- Booking Details
- User Profile
- Notifications
- Help / FAQ
- Contact Us
- About GO Day
- Terms and Conditions
- Privacy Policy

### Admin pages

- Admin Login
- Dashboard Overview
- Manage Trips
- Create Trip
- Edit Trip
- Manage Trip Dates
- Manage Bookings
- Booking Details
- Payment Review
- Manage Users
- Manage Homepage Content
- Manage Categories and Destinations
- Manage Pickup Points
- Manage Bank Account Details
- Manage App Settings
- Manage Translations
- Reports and Analytics
- Admin Profile

## Core flows

### Booking flow

1. User selects a trip.
2. User selects date, seats, passenger details, and pickup point.
3. User reviews the booking summary.
4. App generates a unique booking code, such as `GODAY-2026-0001`.
5. User receives bank transfer instructions.
6. User uploads JPG, PNG, or PDF receipt.
7. Booking becomes pending payment review.
8. Admin reviews the receipt.
9. Admin confirms or rejects the booking.
10. User sees the final booking status in My Bookings and Notifications.

### Payment method

The first version supports **bank account transfer only**, with copy buttons for:

- Account number
- IBAN
- Total amount
- Booking code

### Language and direction

- English uses LTR layout.
- Arabic uses RTL layout.
- All user-facing labels, actions, statuses, admin labels, and common messages are stored in `src/lib/translations.ts`.

## Tech stack

- React
- TypeScript
- Tailwind CSS
- Supabase-ready client and database schema
- LocalStorage demo mode for immediate local testing without Supabase credentials

## Run locally

```bash
npm install
npm run dev
```

Then open:

```text
http://localhost:5173
```

## Demo credentials

Regular user:

```text
user@goday.app
user123
```

Admin:

```text
admin@goday.app
admin123
```

The demo auth layer accepts any password with 4+ characters for non-admin users. For production, wire it to Supabase Auth.

## Supabase setup

1. Create a Supabase project.
2. Copy `.env.example` to `.env`.
3. Add your project URL and anon key:

```bash
VITE_SUPABASE_URL=https://your-project.supabase.co
VITE_SUPABASE_ANON_KEY=your-public-anon-key
```

4. Run `supabase/schema.sql` in the Supabase SQL editor.
5. Confirm the storage buckets exist:
   - `trip-images`
   - `receipt-uploads`

The schema includes tables, role-based policies, booking/payment relationships, notifications, app settings, homepage sections, and private receipt storage rules.

## Project structure

```text
src/
  App.tsx
  main.tsx
  styles.css
  components/ui.tsx
  contexts/AuthContext.tsx
  contexts/DataContext.tsx
  lib/i18n.tsx
  lib/mockData.ts
  lib/supabase.ts
  lib/translations.ts
  pages/userPages.tsx
  pages/adminPages.tsx
supabase/
  schema.sql
public/
  brand/
  trips/
```

## Notes for production

The current package is built to run immediately in demo mode and is Supabase-ready. To make it production-live:

1. Replace the demo AuthContext with Supabase Auth calls.
2. Replace LocalStorage DataContext methods with Supabase queries/mutations.
3. Upload receipt files to the private `receipt-uploads` bucket instead of storing preview data URLs.
4. Add server-side seat locking with transactions or RPC functions.
5. Add email/WhatsApp notifications if needed.
6. Connect analytics to real booking data in Supabase.

## Future-ready features prepared in structure

- Vodafone Cash
- InstaPay
- Fawry
- Card payments
- Promo codes
- Reviews and ratings
- Referral system
- WhatsApp notifications
- QR code ticket
- Bus seat selection
- Group booking discounts
