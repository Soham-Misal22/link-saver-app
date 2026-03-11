# QUICKSTART — Setting Up the Link Saver App

This guide is for the **receiving organization**. Follow every step in order.
Estimated time: **1–2 hours** (mostly account setup, not coding).

---

## What You Need Before Starting

- A computer with [Flutter SDK](https://flutter.dev/docs/get-started/install) installed
- [Android Studio](https://developer.android.com/studio) or VS Code
- [Node.js](https://nodejs.org) installed (for Firebase CLI)
- An Android device or emulator for testing
- Credit/debit card for Supabase (free tier is fine, card required for signup)

---

## Step 1 — Get the Code

```bash
git clone <repository-url>
cd link_saver_app
flutter pub get
```

---

## Step 2 — Create a Supabase Project

Supabase is the database that stores all users, folders, and links.

1. Go to [https://supabase.com](https://supabase.com) and create an account
2. Click **"New Project"**, give it a name (e.g., `link-saver`), set a database password, choose a region
3. Wait ~2 minutes for the project to be ready
4. Go to **Settings → API**
5. Copy and save these two values — you'll need them shortly:
   - **Project URL** (looks like `https://xyzxyz.supabase.co`)
   - **anon / public key** (long JWT token)

---

## Step 3 — Set Up the Database

Run the migration SQL files **in order** in the Supabase SQL Editor:

Go to: **Supabase Dashboard → SQL Editor → New Query**

**Run file 1** — paste the entire contents of:
```
supabase/migrations/00000000000000_initial_schema.sql
```
Click **Run**. This creates the `user_mapping`, `folders`, and `saved_links` tables.

**Run file 2** — paste the entire contents of:
```
supabase/migrations/20260118_add_is_admin_to_user_mapping.sql
```
Click **Run**. This adds indexes and documentation to the tables.

> ✅ You should see "Success. No rows returned" for both — that means it worked.

---

## Step 4 — Create a Clerk Account

Clerk handles user login (Google Sign-In).

1. Go to [https://clerk.com](https://clerk.com) and create an account
2. Click **"Add Application"**, name it (e.g., `Link Saver`)
3. Enable **Google** as a sign-in option
4. Go to **API Keys**
5. Copy your **Publishable Key** (starts with `pk_test_...`)

### Configure Google OAuth in Clerk:
1. In Clerk dashboard → **User & Authentication → Social Connections → Google**
2. Copy the **Authorized redirect URI** that Clerk shows you
3. Go to [Google Cloud Console](https://console.cloud.google.com)
4. Create a project → **APIs & Services → Credentials → Create OAuth 2.0 Client ID**
5. Paste the Clerk redirect URI into **Authorized redirect URIs**
6. Copy the **Client ID** and **Client Secret** back into Clerk

---

## Step 5 — Fill in the `.env` File

In the project root, open `.env` (copy from `.env.example` if it doesn't exist):

```bash
cp .env.example .env
```

Fill in your values:

```env
SUPABASE_URL=https://your-project-ref.supabase.co
SUPABASE_ANON_KEY=your_supabase_anon_key_here
CLERK_PUBLISHABLE_KEY=pk_test_your_clerk_key_here
ADMIN_EMAIL=admin@yourorganization.com
```

> ⚠️ Never add `SUPABASE_SERVICE_ROLE_KEY` or `GEMINI_API_KEY` here — those go in Supabase (Step 6).

---

## Step 6 — Set Up AI Suggestions (Gemini)

The AI folder suggestion feature uses Google Gemini, running inside a Supabase Edge Function.

### Get a Gemini API Key:
1. Go to [https://aistudio.google.com](https://aistudio.google.com)
2. Click **"Get API Key"** → **"Create API key"**
3. Copy the key

### Set the secret in Supabase:
Go to **Supabase Dashboard → Edge Functions → Manage secrets** and add:

| Secret Name | Value |
|---|---|
| `GEMINI_API_KEY` | Your Gemini API key |
| `SUPABASE_SERVICE_ROLE_KEY` | From Supabase Settings → API → **service_role** key |

### Deploy the Edge Functions:

Install the Supabase CLI first if you haven't:
```bash
npm install -g supabase
```

Then deploy:
```bash
supabase login
supabase link --project-ref your-project-ref
supabase functions deploy suggest-folders
supabase functions deploy classify-folder
supabase functions deploy backfill-classifications
```

> Your project ref is the part of your Supabase URL before `.supabase.co`
> e.g. if URL is `https://xyzabc.supabase.co` then ref is `xyzabc`

---

## Step 7 — Set Up Firebase

Firebase is required for the app to start up.

### Install the CLIs:
```bash
npm install -g firebase-tools
dart pub global activate flutterfire_cli
```

### Connect your Firebase project:
1. Go to [https://console.firebase.google.com](https://console.firebase.google.com)
2. Create a new project (e.g., `Link Saver`)
3. Add an **Android app** with package name `com.example.link_saver_app`
4. Back in the terminal, inside the project folder:

```bash
firebase login
flutterfire configure
```

This command will:
- Ask you to select your Firebase project
- Auto-generate `lib/firebase_options.dart` ✅
- Auto-update `android/app/google-services.json` ✅

---

## Step 8 — Run the App

Connect an Android device (USB debugging on) or start an emulator, then run with the environment configuration flag:

```bash
flutter run --dart-define-from-file=.env
```

The app should launch, show the login screen, and let you sign in with Google.

---

## Step 9 — Grant Admin Access

After signing in for the first time, promote your admin user.

Go to **Supabase Dashboard → SQL Editor** and run:

```sql
UPDATE user_mapping
SET is_admin = true
WHERE email = 'admin@yourorganization.com';
```

Replace the email with the Google account you signed in with.

On next app launch, that user will see the **Admin Dashboard** instead of the regular home screen.

---

## ✅ Final Checklist

- [ ] `flutter pub get` completed without errors
- [ ] Supabase project created
- [ ] Both SQL migration files run successfully
- [ ] Clerk application created, Google OAuth enabled
- [ ] `.env` filled in with all 3 values
- [ ] `GEMINI_API_KEY` and `SUPABASE_SERVICE_ROLE_KEY` set in Supabase Edge Function secrets
- [ ] All 3 Edge Functions deployed
- [ ] `flutterfire configure` run (replaces Firebase files)
- [ ] `flutter run` launches the app
- [ ] Google Sign-In works
- [ ] Admin access granted to your admin user

---

## Troubleshooting

**`flutter run` fails immediately with Firebase error**
→ Re-run `flutterfire configure` — the Firebase files may not have been updated

**Login works but no folders/links appear**
→ Check that the SQL migrations ran successfully — open Supabase Table Editor and verify the `folders` table exists

**AI suggestions not working**
→ Check that `GEMINI_API_KEY` is set in Supabase Edge Function secrets and the Edge Functions are deployed

**"Invalid Clerk key" error**
→ Check `CLERK_PUBLISHABLE_KEY` in `.env` — must start with `pk_test_` or `pk_live_`

**Share from other apps not working**
→ Test on a physical device, not an emulator — Android share intents don't work reliably on emulators

---

## Files Reference

| File | Purpose |
|---|---|
| `.env` | Your local credentials — never commit this |
| `.env.example` | Template showing all required variables |
| `supabase/migrations/` | SQL files to set up the database |
| `supabase/functions/` | Edge Function source code |
| `lib/firebase_options.dart` | Auto-generated by `flutterfire configure` |
| `android/app/google-services.json` | Auto-generated by `flutterfire configure` |
| `industry_readiness.md` | Full security audit report |
| `handover_changes.md` | All changes made for this handover |

---

*For any questions about the codebase, refer to `industry_readiness.md` and `DEPLOYMENT.md`.*
