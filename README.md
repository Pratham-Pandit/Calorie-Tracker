# Calorie & Macro Tracker

An offline-first Flutter mobile and web application for tracking daily calories and macronutrients (protein, carbohydrates, and fat). Built for Indian and global diets, the application combines on-device ICMR-NIN IFCT 2017 nutrition datasets with Gemini Vision meal recognition, Google Search nutrition grounding, Nutrition Facts label OCR, 5-stage barcode edibility verification, and milestone-based macro coaching.

---

## Key Features

### 1. Three-Tier AI Meal Scan & Post-Scan Verification
* **Plate Classifier (Veg / Non-Veg / Mix):** Pre-classifies meals before scanning to improve accuracy on Indian gravies, curries, and mixed plates.
* **Portion & Count Estimation:** Uses visual utensil and plate heuristics (standard dinner plates, katoris, and individual piece counts) to estimate gram weights and piece quantities.
* **Interactive Scan Verification (`ScanResultSheet`):** Allows reviewing every detected item before logging—users can delete misidentified items individually, toggle Veg/Non-Veg status, adjust gram weights with `-25g` / `+25g` quick steppers, or adjust piece counts with `-` / `+` steppers.
* **Nutrition Facts Label OCR:** Extracts exact per-serving calories, protein, carbs, and fat directly from packaged food and supplement nutrition tables.

### 2. Five-Stage Barcode Scanner with Edibility Gating
* **Multi-Modal Input:** Supports live rear-camera barcode scanning (`mobile_scanner`), gallery barcode photo decoding, manual barcode digit lookup, and low-light torch toggle.
* **Five-Stage Verification Pipeline:**
  1. Queries **Open Food Facts** (India and Global endpoints) with automatic kJ-to-kcal conversion and serving-size extraction.
  2. Checks non-food registries (**Open Beauty Facts** and **Open Products Facts**) alongside local non-food keyword filters to block cosmetics, batteries, electronics, and household items.
  3. Queries **UPCitemdb** for retail product titles and categories.
  4. Runs name-matched lookups against Open Food Facts when a barcode returns a title without macros.
  5. Uses **Gemini with Google Search grounding** to resolve regional and Indian (`890...`) barcodes.
* **Verified Supplement Support:** Allows manual macro entry or label OCR for verified ingestible supplements (such as whey protein or creatine) not yet indexed in public databases.

### 3. Indian Cuisine Count Tracking & Hybrid Search
* **Offline Indian Food Catalog:** Bundles ICMR-NIN IFCT 2017 data (`assets/data/ifct2017.json`) and common home-cooked Indian dishes for instant offline search.
* **Count-Based Tracking for Indian Staples:** Treats roti, chapati, phulka, paratha, naan, poori, idli, dosa, vada, samosa, and boiled eggs by piece count (with `1, 2, 3, 4` quick selectors) rather than raw grams.
* **Online Google & USDA Search:** Supports live Google Search nutrition lookup and USDA FoodData Central fallback for unindexed regional or international foods.
* **1-Tap Favorites:** Saves frequently logged meals and supplements locally for single-tap logging.
* **Veg & Non-Veg Indicators:** Displays standard green (Vegetarian) and red (Non-Vegetarian) square-dot indicators across logged entries, search results, scan verification cards, and coach suggestions.

### 4. Macro Milestone Notifications, Post-Meal Feedback & Smart Coach
* **Milestone & Limit Notifications:** Fires Android system notifications at **50%**, **75%**, and **>100% Limit Exceeded** thresholds for Calories, Protein, Carbs, and Fat.
* **On-Screen Post-Meal Feedback:** Displays an immediate summary banner after every logged meal—complimenting disciplined macro balance or alerting when any daily target is exceeded.
* **Rotating Smart Meal Coach:** Recommends time-of-day Indian foods tailored to remaining calorie and macro completion percentages, rotating motivational messages each time the app is opened or resumed.

### 5. Maintenance Calorie (TDEE) Calculator & Analytics
* **Mifflin-St Jeor Calculator:** Computes Basal Metabolic Rate (BMR) and Total Daily Energy Expenditure (TDEE) with presets for Fat Loss, Mild Cut, Maintenance, and Lean Bulk, plus custom macro overrides.
* **Time-Period Filtering & Trend Chart:** Filters logs across **Day**, **Week**, **Month**, and **Year** views and renders a 7-day calorie and protein trend chart persisted locally on-device.

---

## Offline vs. Online Architecture

| Feature / Activity | Connectivity | Data Source / Mechanism |
| :--- | :--- | :--- |
| Dashboard, Time Filters & 7-Day Chart | Offline | Local device storage (`SharedPreferences` via `StorageService`) |
| Logging, Editing & Deleting Entries | Offline | Local JSON persistence (`MealEntry` models) |
| Indian Food & Roti Count Search | Offline | Bundled `assets/data/ifct2017.json` and built-in Indian catalog |
| 1-Tap Saved Favorites | Offline | Local preset storage (`UserProfileService`) |
| TDEE & Macro Target Calculator | Offline | On-device Mifflin-St Jeor calculation |
| Macro Milestone Notifications | Offline | On-device threshold evaluation (`flutter_local_notifications`) |
| AI Food Photo & Label OCR Scan | Online | Gemini API (`gemini-3.5-flash` / `gemini-2.5-flash`) + IFCT/USDA grounding |
| Google Food Nutrition Search | Online | Gemini API with Google Search grounding |
| 5-Stage Barcode Lookup | Online | Open Food Facts, Open Beauty/Products Facts, UPCitemdb, Google Search |

---

## Tech Stack

* **Framework:** Flutter (Material 3) & Dart
* **AI & Grounding:** Google Gemini REST API (`generateContent` with Vision and `google_search` tool)
* **Nutrition Databases:** ICMR-NIN IFCT 2017 (Offline JSON), Open Food Facts API, UPCitemdb API, USDA FoodData Central API
* **Packages:**
  * `mobile_scanner` (`^7.0.0`) — Camera and gallery barcode scanning
  * `image_picker` — Camera capture and gallery image selection with Android lost-data recovery
  * `flutter_local_notifications` — Android milestone and limit-exceeded alerts (with Java 8+ core library desugaring)
  * `shared_preferences` — Local storage for meal logs, TDEE targets, notification ledgers, and favorites
  * `http` — REST client for Gemini, Open Food Facts, UPCitemdb, and USDA endpoints
  * `flutter_dotenv` — Environment variable management for API keys

---

## Project Structure

```text
Calorie-Tracker/
├── .vscode/
├── android/
│   └── app/
│       └── build.gradle.kts          # Application ID, release signing, and core library desugaring
├── assets/
│   └── data/
│       └── ifct2017.json             # Offline ICMR-NIN IFCT 2017 Indian food dataset
├── ios/
├── lib/
│   ├── main.dart                     # Dashboard, time filters, lifecycle hooks, and logging pipeline
│   ├── models/
│   │   └── meal_entry.dart           # MealEntry & MacroSummary models with count/gram scaling
│   ├── screens/
│   │   └── barcode_scanner_screen.dart
│   ├── services/
│   │   ├── gemini_vision_service.dart
│   │   ├── ifct_nutrition_service.dart
│   │   ├── meal_coach_service.dart
│   │   ├── notification_service.dart
│   │   ├── nutrition_api_service.dart
│   │   ├── storage_service.dart
│   │   └── user_profile_service.dart
│   └── widgets/
│       ├── food_search_presets_sheet.dart
│       ├── maintenance_calculator_sheet.dart
│       ├── scan_result_sheet.dart
│       ├── veg_nonveg_indicator.dart
│       └── weekly_trend_chart.dart
├── linux/
├── macos/
├── test/
├── web/
├── windows/
├── .gitignore
├── .metadata
├── README.md
├── analysis_options.yaml
├── pubspec.lock
└── pubspec.yaml