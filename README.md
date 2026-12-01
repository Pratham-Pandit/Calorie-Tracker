# Calorie & Macro Tracker (AI Vision + Indian Nutrition Grounding)

A cross-platform Flutter calorie and macro tracking application engineered for **real-world Indian and global diets**, combining **Gemini 3.8 Flash Vision**, **barcode scanning with strict edibility gating**, **Nutrition Facts label OCR**, and an **offline ICMR-NIN IFCT 2017** Indian food database.

## Key Features

### 1. Multi-Modal Food & Package Scanning

* **AI Plate Vision with Dietary Context (`Veg` / `Non-Veg` / `Mix`):** Select your plate type before capturing a meal photo so Gemini Vision accurately distinguishes visually similar Indian dishes (e.g., *Paneer Tikka* vs. *Chicken Tikka*, *Soya Chaap* vs. meat curries) and splits composite thalis into individual components.
* **Three-Tier Nutrition Grounding:**
  1. **Offline ICMR-NIN IFCT 2017 (`assets/data/ifct2017.json`):** Instantly grounds native Indian staples, dals, breads, dairy, meats, and fruits with zero network latency.
  2. **USDA FoodData Central API:** Secondary grounding for global foods and international items.
  3. **Gemini Vision Portion Estimation:** Per-100g fallback estimation when an item is unindexed in both datasets.
* **Barcode Scanner with Multi-Database Edibility Gating:**
  * Scans EAN-13 / UPC barcodes via live camera, gallery image upload, or manual digit entry.
  * Fetches verified nutrition data from **Open Food Facts**.
  * Cross-checks unknown barcodes against **Open Products Facts**, **Open Beauty Facts**, and **UPCitemdb** plus AI edibility classification (`EdibilityVerdict`) to **block non-edible items** (such as AAA batteries, electronics, or toiletries) from entering the macro log.
  * Unlocks manual macro entry or label scanning for verified unindexed supplements (e.g., creatine, whey).
* **Direct Nutrition Facts Label OCR:** Reads printed *Nutritional Information* tables directly from regional Indian packaged foods and extracts exact `kcal` (filtering out `kJ`), protein, carbs, and fat without generic database overrides.
* **Android Camera State Recovery:** Automatically recovers captured photos via `retrieveLostData()` if Android destroys the background activity during camera capture.

### 2. Personalized Targets & Daily Tracking

* **Maintenance Calorie (TDEE) & Macro Calculator:** Computes Basal Metabolic Rate (Mifflin-St Jeor), Total Daily Energy Expenditure (TDEE), and goal-adjusted macro targets (*Fat Loss*, *Mild Cut*, *Maintenance*, *Lean Bulk*) with optional custom target overrides.
* **Manual Food Search & 1-Tap Favorites:** Search the offline IFCT 2017 dataset as you type (or query USDA online) and save recurring daily staples (e.g., whey scoop, oats, boiled egg whites) for one-tap logging.
* **7-Day Calorie & Protein Trend Chart:** Visualizes daily calorie intake against your target alongside daily protein totals on the **Week** view.
* **Period Filtering & Local Persistence:** Filter logged entries by **Day**, **Week**, **Month**, or **Year** with local storage via `shared_preferences`.

## Tech Stack

| Layer | Technology |
| :--- | :--- |
| **Framework** | Flutter (Dart) — Android, iOS, Web, Desktop |
| **AI Vision & OCR** | Google Gemini API (`gemini-3.8-flash` with live fallback discovery) |
| **Nutrition Grounding** | Offline ICMR-NIN IFCT 2017 JSON, Open Food Facts API, USDA FoodData Central API |
| **Edibility Verification** | Open Products Facts, Open Beauty Facts, UPCitemdb + Gemini Classifier |
| **Scanning & Media** | `mobile_scanner`, `image_picker` (with Android `retrieveLostData`) |
| **Local Storage & Config** | `shared_preferences`, `flutter_dotenv` |

## Project Structure

```text
Calorie-Tracker/
├── android/                                     # Android native config, Gradle & release signing setup
├── assets/
│   └── data/
│       └── ifct2017.json                        # Bundled Indian food composition dataset
├── ios/                                         # iOS platform runner
├── lib/
│   ├── main.dart                                # App entry, dashboard UI, camera recovery & scan orchestration
│   ├── models/
│   │   └── meal_entry.dart                      # MealEntry & MacroSummary data models
│   ├── screens/
│   │   └── barcode_scanner_screen.dart          # Live camera, gallery & manual barcode scanner
│   ├── services/
│   │   ├── gemini_vision_service.dart           # Gemini Vision meal analysis, label OCR & edibility classifier
│   │   ├── ifct_nutrition_service.dart          # Offline ICMR-NIN IFCT 2017 search & scoring engine
│   │   ├── nutrition_api_service.dart           # Open Food Facts, USDA & multi-catalog barcode lookup
│   │   ├── storage_service.dart                 # Local meal persistence & Day/Week/Month/Year filters
│   │   └── user_profile_service.dart            # Mifflin-St Jeor BMR/TDEE calculator & 1-tap meal presets
│   └── widgets/
│       ├── food_search_presets_sheet.dart       # Interactive IFCT/USDA search & Favorites bottom sheet
│       ├── maintenance_calculator_sheet.dart    # TDEE & macro target calculator UI
│       ├── scan_result_sheet.dart               # Portion weight editor & macro breakdown confirmation
│       └── weekly_trend_chart.dart              # 7-day calorie & protein bar chart
├── linux/                                       # Linux platform runner
├── macos/                                       # macOS platform runner
├── test/                                        # Widget & unit tests
├── web/                                         # Web platform runner
├── windows/                                     # Windows platform runner
├── analysis_options.yaml                        # Dart linter rules
├── pubspec.yaml                                 # Project dependencies & asset declarations
└── README.md                                    # Project documentation
```

## Getting Started

### Prerequisites

* [Flutter SDK](https://docs.flutter.dev/get-started/install) (3.x+)
* Android Studio / Android SDK (for Android builds)
* A **Google Gemini API Key** from [Google AI Studio](https://aistudio.google.com/)
* A **USDA FoodData Central API Key** from [fdc.nal.usda.gov](https://fdc.nal.usda.gov/api-key-signup.html)

### 1. Clone the Repository

```bash
git clone https://github.com/Pratham-Pandit/Calorie-Tracker.git
cd Calorie-Tracker
```

### 2. Configure Environment Variables

Create a `.env` file in the root directory of the project:

```env
GEMINI_API_KEY=your_gemini_api_key_here
USDA_API_KEY=your_usda_api_key_here
```

*(Note: `.env`, `android/key.properties`, and `*.jks` are excluded in `.gitignore` to protect your credentials.)*

### 3. Install Dependencies & Run

```bash
flutter pub get
flutter run --release
```

## Building for Android Release

To generate a signed Android App Bundle (`.aab`) for Google Play Console or a standalone `.apk`:

```bash
flutter build appbundle --release
flutter build apk --release
```

* **Play Store Bundle:** `build/app/outputs/bundle/release/app-release.aab`
* **Direct-Install APK:** `build/app/outputs/flutter-apk/app-release.apk`

## Privacy & Safety Guardrails

* **Non-Food Protection:** Non-edible items (batteries, electronics, cosmetics, household goods) are flagged and blocked from macro logging.
* **Local-First User Data:** All meal logs, TDEE calculations, and saved meal presets are stored locally on the user's device.

## License

This project is built for personal fitness tracking and portfolio demonstration.