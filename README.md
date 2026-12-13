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
3. Tap **+** for a new quotation. Choose the project and enter up to five panel sizes in **Door setup**. For multiple panels, enter the measured opening width and height and compare them to the sum of panel widths and tallest panel height. In **Costs**, assign extras to a panel or the whole quotation. Tap **Save draft** to finish later, or open **Review** to see the cost breakdown, stock cut plans, and prices by panel before saving.
4. In the saved quote, record customer feedback, apply a discount, or revise the estimate. A price revision sets status and remarks to **Revised**. Use **Quotation actions** to record later customer feedback.
5. In **Preview PDF**, open the native **Print / Save PDF** sheet or use **Share PDF**. Android's print sheet can save to PDF. On iOS, use **Share PDF → Save to Files** where available. Earlier revisions have their own PDF actions.

## Data and rules

New quotations default to 10% material-only markup, which remains editable. Existing drafts retain their saved markup.

The phone stores work records in `joss-steel.sqlite` and sample records in `joss-steel-sample.sqlite` inside the platform's app database directory. Work records seed 17 workshop-confirmed rates documented by DAD, including the four slat specifications. Enter approved unit prices for remaining materials in **Materials** before issuing a work quotation. Existing fictional rates in Work records are marked **Unverified price** and block issuance until replaced. The sample workspace keeps its separate fictional catalog and historical fixtures.

`lib/costing.dart` uses the desktop spring matrix and lets the user override its selection. It deducts 30 mm per curtain slat and uses the full panel width for cover slats. Shared center quantities are combined by catalog item. Material-only markup and price snapshots use integer centavos.

The stock planner uses the panel width for one barrel-pipe cut and two square-bar cuts. Required cut-count overrides still pool by material. Assign each custom stock cut to a panel and use a 6 m material priced per piece (pc). Whole stock added in Costs is a separate purchase and can be assigned to a panel or shared across the quotation. For older drafts, clear saved standard cut lengths, assign shared cuts to an existing panel, and replace unsupported stock sizes or units before reviewing. A previous reserved quantity can still contribute additional whole pieces. Saved estimates keep their original cutting plans and prices.

The planner splits panel-width cuts longer than 6 m for estimating and assumes zero cutting loss. Confirm stock joins and cutting allowances with the workshop. It packs up to 16 residual cuts exactly and uses best fit for larger batches. Review shows required length, purchased pieces, and remainders. Common material costs use frozen direct-panel cost weights, with opening area as the fallback. Pooled stock is assigned by each panel's required cut length. The final quotation uses those material shares and reconciles rounding to the centavo. Legacy LOCK lines remain readable and are excluded from the new-extra picker.

SQLite schema version 6 handles both earlier version 5 database layouts, preserves saved estimates, replaces missing or unverified rates for the 17 confirmed codes, and retains converted drafts with their saved versions under **Converted draft history**. Older document snapshots created during the version 3 upgrade reflect the contact and project information available at that upgrade. Historic values predating that snapshot cannot be recovered. New estimates and estimate revisions snapshot display details at save time. Discount revisions retain the saved estimate.

If a Work quotation contains unverified prices, enter the approved rates in **Materials**, then use **Revise estimate** to review and save a new revision before applying a discount. The historical PDF preview labels the unverified snapshot outside the document.

Use **Project actions** to edit project details. Customer create and edit require a valid phone number. Existing customer records with a missing phone remain readable until edited.

The one-lock Harbor Crumb benchmark remains an optional full-width calculation in the sample workspace. The separate synthetic two-lock fixture uses the 30 mm deduction and totals ₱9,592.15. New standard estimates are tagged `roll-up-mobile-2026-12-12`. Historical rule identifiers are preserved.

## Verify

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

The tests use disposable SQLite databases and cover migration, legacy stock rejection, project edits, historical PDF details, discounts, the one-lock and two-lock bakery fixtures, stock packing, and an injected revision-write failure. Responsive widget tests cover 320, 390 and 430 dp at 1.0× and 1.5× text in both themes.

The unequal-panel tests use identical synthetic catalog prices in Flutter and desktop commit `2c6ce6c`. The baseline reconciles to ₱15,380.50. The stock override and custom cut case reconciles to ₱16,231.30. Both compare BOM quantities, line totals, and each panel's original and discounted amount. The published ₱13,483.00 desktop acceptance case still requires its exact archived catalog prices.

Earlier Android smoke checks used an isolated build on an Infinix X670 running Android 13 and covered project editing, quotation retrieval, and opening the native print and share sheets. These checks preceded the consolidated review changes.

On December 13, 2026, the merged GitHub and DAD-alignment changes passed all 44 automated tests and code analysis reported no issues. Tests include upgrades from both version 5 database layouts. The app was not launched during this merge verification.
