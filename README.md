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
3. Tap **+** for a new quotation. Choose the project and enter up to five panel sizes in **Door setup**. In **Costs**, assign extras to a panel or the whole quotation. Tap **Save draft** to finish later, or open **Review** to see the cost breakdown, stock cut plans, and prices by panel before saving.
4. In the saved quote, record customer feedback, apply a discount, or revise the estimate. A successful price revision sets the quote to **Revised**.
5. In **Preview PDF**, open the native **Print / Save PDF** sheet or use **Share PDF**. Android's print sheet can save to PDF. On iOS, use **Share PDF → Save to Files** where available. Earlier revisions have their own PDF actions.

## Data and rules

Customer name and a valid phone number (7–15 digits) are required; email is optional. New quotations default to 10% material-only markup, which remains editable. Existing draft markup is retained. New quotations start at **Awaiting feedback**; successful estimate or discount revisions become **Revised**. Existing saved statuses are retained.

The phone stores work records in `joss-steel.sqlite` and sample records in `joss-steel-sample.sqlite` inside the platform's app database directory. Work records start with the workshop-confirmed rates documented by the DAD project where available. Other rates remain fictional and are marked **Sample price**. The sample workspace retains its fictional benchmark rates. Update rates in **Materials** as needed. Each workspace keeps its own records and price edits.

`lib/costing.dart` uses the desktop spring matrix and lets the user override its selection. It deducts 30 mm per curtain slat and uses the full panel width for cover slats. Shared center quantities are combined by catalog item. Material-only markup and price snapshots use integer centavos.

The stock planner uses the panel width for one barrel-pipe length and two square-bar lengths unless an explicit cut length is entered. It pools stock by material, splits longer default lengths for estimating, and assumes zero cutting loss. It packs up to 16 residual cuts exactly and uses best fit for larger batches. For custom stock, enter its full stock length and price per piece in **Materials**, then enter cut sizes in **Costs**. Review shows required length, purchased pieces, and remainders. Panel amounts divide the final quotation in proportion to saved material costs and pooled shares, with centavo remainders distributed deterministically.

`lib/store.dart` upgrades databases to version 5. Version 5 replaces sample or missing work prices with the available workshop-confirmed rates while preserving manually edited prices and saved estimates. Sample workspace prices remain unchanged. The earlier version 4 upgrade fills missing built-in work prices by material code and preserves existing prices. Earlier schema upgrades add stock lengths, rule identifiers, and customer/project display snapshots while preserving estimate amounts. New estimates and estimate revisions capture display details at save time. Discount revisions use the retained estimate snapshot. Edit a project's name, company, and address from its **Project actions** menu.

New estimates use the report's 30 mm curtain deduction by default. In a single-panel Harbor Crumb sample, turn on **Use the Harbor Crumb benchmark** to reproduce the earlier one-lock, full-width test. The separate two-lock sample fixture with the deduction totals ₱9,592.15. The mobile costing rules retain the `roll-up-v13-report` identifier; sample totals use the fictional sample catalog rather than current work prices.

## Verify

```powershell
flutter analyze
flutter test
```

The tests use disposable SQLite databases and cover migration, project edits, historical PDF details, discounts, the one-lock and two-lock bakery fixtures, stock packing, and an injected revision-write failure.

On December 11, 2026, `flutter analyze --no-pub` reported no issues, all 26 tests passed, and the ARM64 Android test APK built successfully.

On December 12, 2026, after alignment with DAD's default markup, required phone, revision status, and documented workshop rates, code analysis reported no issues and all 28 automated tests passed. The updated app was not launched or manually verified in this pass.

An isolated build on an Infinix X670 running Android 13 opened the sample workspace, saved a project rename, and reopened the linked quotation and PDF afterward. Android's Save as PDF screen and share chooser both opened from the sample document.
