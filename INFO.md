# Project Architecture & File Directory Guide

This document is your cheat sheet for the **Link Saver App** (internally "I_Like_It"). When the new organization asks you "Where is X functionality handled?", you can use this guide to confidently point them to the exact file.

---

## 🏗️ 1. App Entry & Core UI

These files handle what the user actually sees on their screen and how they navigate between pages.

| Feature / Question | File Location | Explanation |
|---|---|---|
| **App Starts Here** | `lib/main.dart` | The true entry point of the app (`void main()`). It initializes Firebase, Supabase, and runs the app. |
| **Authentication Logic** | `lib/main.dart` | Handles checking if a user is logged in via Clerk (`ClerkAuth`). If not, it shows the login screen. |
| **Home Page (Folders)** | `lib/main.dart` | The `HomePage` widget displays the grid of folders the user has created. |
| **Admin Dashboard** | `lib/main.dart` | The `AdminDashboard` widget. It queries total links, active users, and shows the pie chart (Content Insights). |
| **Folder View (Links inside)** | `lib/main.dart` | The `FolderViewPage` widget displays the list of saved links inside a specific folder and handles deleting/editing links. |
| **Adding a New Link manually** | `lib/main.dart` | The `_showAddLinkDialog()` function handles manual pasting of links and fetching Gemini AI suggestions. |

---

## 🧠 2. Deep Services (The Brains)

These files handle communication with outside services (AI, databases, etc.) silently in the background.

| Feature / Question | File Location | Explanation |
|---|---|---|
| **AI Folder Suggestions (Gemini)** | `lib/services/suggestion_service.dart` | Calls your Supabase Edge function (`suggest-folders`), which then talks to Google Gemini to magically suggest what folder a shared link belongs in. |
| **AI Auto-Categorization (Background)** | `lib/services/classification_service.dart` | Runs behind the scenes. It batches uncategorized folders and asks the AI to put them into standard categories (like 'Tech', 'Entertainment') for the pie chart. |
| **Fetching Website Titles & Icons** | `lib/services/metadata_service.dart` | When a user saves a link like `youtube.com`, this service secretly visits the site to grab its `<title>` and favicon image so it looks pretty in the UI. |

---

## 🔗 3. Sharing Intent (Android Share Menu)

How the app wakes up when a user clicks "Share" in another app (like Instagram or Chrome).

| Feature / Question | File Location | Explanation |
|---|---|---|
| **Native Android Share Receiver** | `android/app/src/main/kotlin/.../ShareReceiverActivity.kt` | The deep Android Kotlin code that actually catches the "Share" action from the Android OS. |
| **Flutter Share Handler** | `lib/share_receiver_service.dart` | The Dart code that receives the raw URL from the Kotlin side, figures out who the user is, and pops open the "Save Link" dialog box over whatever app they were currently in. |

---

## 🎨 4. Theme & Designing

Where the colors and visual rules live.

| Feature / Question | File Location | Explanation |
|---|---|---|
| **Colors & Gradients** | `lib/theme/colors.dart` | Contains the `AppColors` class. All exactly matched hex codes (like the blue/green Admin gradient) are defined here. |
| **Fonts & Text Sizes** | `lib/theme/typography.dart` | Uses `google_fonts` to apply the 'Inter' modern font family to all headers and bodies. |
| **Corner Radiuses** | `lib/theme/shapes.dart` | Defines the standard curves (like `AppShapes.cardRadius`) so all cards and buttons look uniform. |

---

## ☁️ 5. Supabase & Backend

Where the cloud logic happens.

| Feature / Question | File Location | Explanation |
|---|---|---|
| **Database Structure / Tables** | `supabase/migrations/` | The SQL files here define the exact rules for the `folders`, `saved_links`, and `user_mapping` tables in the Postgres database. |
| **Server-Side AI Code** | `supabase/functions/suggest-folders/index.ts` | The TypeScript (Deno) code living on the Supabase server. **Flutter does not talk to Gemini directly!** Flutter talks to this TypeScript file, and this file talks to Gemini. This hides your API key from hackers. |

---

## 🔧 6. Tools & Utilities

| Feature / Question | File Location | Explanation |
|---|---|---|
| **Development Logging** | `lib/utils/logger.dart` | Contains `AppLogger`. It replaces `print()` so debug logs are hidden when the app is packaged for the Play Store. |
| **Web Link Checking** | `lib/utils/validators.dart` | Contains regex math to check if a user typed a real URL (like `google.com`) or just nonsense. |
| **Local Offline Cache** | `lib/database_helper.dart` | Code setup for `sqflite` (SQLite). Allows the app to potentially cache links locally for offline reading. |

---

## 📝 7. Environment & Config

| Feature / Question | File Location | Explanation |
|---|---|---|
| **Packages Installed** | `pubspec.yaml` | The list of all dependencies (like `supabase_flutter`, `clerk_flutter`, `share_plus`). |
| **Environment Keys** | `.env` | Where physical API keys currently sit. Read securely via `--dart-define-from-file=.env` during app launch. |
| **Firebase Setup** | `lib/firebase_options.dart` | Auto-generated by Firebase. Used for analytics and crashlytics. |

---

### 💡 Quick Tip for the Handover Call:
If they ask you: *"We want to change the AI to use ChatGPT instead of Gemini. Where do we do that?"*

**Your Answer:** "You don't need to touch the Flutter mobile app at all! You just need to rewrite the Supabase Edge Function located inside `supabase/functions/suggest-folders/index.ts` to call the OpenAI API instead. The mobile app just expects a JSON list of suggestions back."
