# Joss Steel Mobile

Flutter companion for the Joss Steel Fabrication Services Material Costing and Quotation Management System. The Android and iOS project is separate from the Avalonia desktop solution. The mobile interface uses the desktop navy, steel-gray, and amber palette with a bottom navigation bar and stacked forms for phone screens.

## Run

From this folder, with Flutter 3.50 / Dart 3.14 or a compatible SDK and an Android device or emulator:

```powershell
flutter pub get
flutter devices
flutter run
```

Build a local Android test APK with `flutter build apk --debug`. Its output is `build/app/outputs/flutter-apk/app-debug.apk`. A signed production release requires a release keystore. On a Mac with Xcode, start an iOS simulator or connect a configured device, then run `flutter run -d <device-id>` with the ID shown by `flutter devices`. Physical iOS builds and distribution require an Apple signing setup.

To make the smaller test-signed APK for an ARM64 Android phone, run `flutter build apk --release --target-platform android-arm64 --split-per-abi`. Copy `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` to your phone and open it there. The current Android signing configuration uses the development key for local testing.

## Try the bakery

1. Open **Settings → Open sample workspace**. **Projects** includes **Harbor Crumb Storefront** and **Workshop service bay**.
2. Open the bakery quote. R0 is ₱9,544.50, R1 is ₱9,244.50 after the discount, and R2 is ₱9,344.50 after the after-hours labor revision. These are fictional test prices.
3. Tap **New Quotation** for an empty draft. Choose the project, enter the panel sizes, and add any extras. Tap **Save draft** to finish later or **Review / Save** to calculate and confirm. The workshop sample draft demonstrates manual spring selection.
4. In the saved quote, record customer feedback, apply a discount, or revise the estimate. A price revision returns the quote to **Awaiting feedback**.
5. In **Preview PDF**, open the native **Print / Save PDF** sheet or use **Share PDF**. Android's print sheet can save to PDF. On iOS, use **Share PDF → Save to Files** where available. Earlier revisions have their own PDF actions.

## Data and rules

The phone stores work records in `joss-steel.sqlite` and sample records in `joss-steel-sample.sqlite` inside the platform's app database directory. Mobile data persists on that device. There is no desktop database import, sharing, or sync. The normal workspace starts with an unpriced material catalog. Enter shop prices in **Materials** before reviewing an estimate.

`lib/costing.dart` implements the roll-up v9 rules adapted from desktop commit `70e2893`. It uses integer thousandths for dimensions and quantities and integer centavos for money. Markup applies to materials only. The spring lookup uses the desktop matrix. Door rules, price rates, and quantities remain provisional until the workshop confirms them. Run the parity tests when changing a desktop or mobile rule.

`lib/store.dart` owns the SQLite schema and its version. Customers have projects, projects have drafts and immutable estimates, and quotations link their original and current estimates. Estimate snapshots retain material quantities and prices. Pricing revisions write the quotation and its history in one transaction. Add a migration to `onUpgrade` and bump the version before changing an installed schema.

## Verify

```powershell
flutter analyze
flutter test
```

The tests use disposable SQLite databases, including an injected revision-write failure. They also exercise startup recovery, navigation at phone width, the bakery total, historical prices, approval, and generation of original and revised PDFs.

The current build passed all 11 automated tests and `flutter analyze`. Both Android APK variants built successfully. The ARM64 APK signature was verified. Installation, launch, and the native print/share flow remain unverified because the local Android emulator stalled during boot. The iOS project requires a build and device test on macOS.
