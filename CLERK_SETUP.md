# Clerk Setup Guide

This guide explains how to configure Clerk authentication for the Link Saver App. Clerk handles user sign-in via Google OAuth.

---

## 1. Create a Clerk Account and Application

1. Go to [https://clerk.com](https://clerk.com) and create an account
2. Click **"Add Application"** and name it (e.g., `Link Saver App`)
3. In the application dashboard, go to **API Keys**
4. Copy your **Publishable Key** — it starts with `pk_test_` (development) or `pk_live_` (production)

---

## 2. Configure Google OAuth

1. In the Clerk dashboard, go to **User & Authentication** → **Social Connections**
2. Enable **Google**
3. Clerk will provide a redirect URL — add it to your Google OAuth credentials:
   - Go to [Google Cloud Console](https://console.cloud.google.com)
   - Create or select a project
   - Enable the **Google+ API** (or People API)
   - Under **APIs & Services → Credentials**, create an **OAuth 2.0 Client ID**
   - Set the authorized redirect URI to the one provided by Clerk

---

## 3. Add the Clerk Key to Your Environment

Add your Publishable Key to the `.env` file (see `.env.example`):

```env
CLERK_PUBLISHABLE_KEY=pk_test_your_key_here
```

The app reads this value automatically at startup from `lib/main.dart` using compile-time environment variables:

```dart
publishableKey: const String.fromEnvironment('CLERK_PUBLISHABLE_KEY'),
```

**Do NOT hardcode the publishable key directly in the source code.**

To run the app with your keys, use:
```bash
flutter run --dart-define-from-file=.env
```

---

## 4. Database Architecture

> **Note:** Supabase is the **active, primary database** for this project. Any setup guide referring to "removing Supabase" is outdated and incorrect.

The app uses both Clerk and Supabase together:

| Responsibility | Service |
|---|---|
| Authentication (sign in / out) | Clerk |
| User data, links, folders | Supabase (PostgreSQL) |
| AI suggestions | Supabase Edge Function → Gemini API |

After a user signs in with Clerk, their Clerk user ID is synced to the `user_mapping` table in Supabase. This is handled automatically by `_EnsureUserMapping` in `lib/main.dart`.

See `README.md` and `COMPLETE_SETUP_GUIDE.md` for full database setup instructions.

---

## 5. Testing the Auth Flow

1. Run `flutter pub get`
2. Copy `.env.example` → `.env` and fill in your Clerk key and Supabase credentials
3. Run `flutter run`
4. Tap **Sign in with Google** — you should be redirected to the Google OAuth consent screen
5. After auth, the app should proceed to the **HomePage**

---

## 6. Granting Admin Access

After deployment, promote a user to admin in the Supabase SQL Editor:

```sql
UPDATE user_mapping
SET is_admin = true
WHERE email = 'admin@yourorganization.com';
```

The admin user will see the **Admin Dashboard** instead of the regular home screen.

---

## 7. Notes

- Use `pk_test_` keys for development/staging
- Use `pk_live_` keys for production Play Store release
- Clerk session tokens are validated by the Flutter app — no server-side token verification is currently implemented
