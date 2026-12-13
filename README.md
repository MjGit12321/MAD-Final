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

Dashboard summary counts use saved records. Its All, Approved, Pending, and Drafts chips filter the displayed records; Pending means a quotation whose status is not Approved. The header shortcuts open Settings and the pending quotations view.

Materials uses searchable category chips with matching item counts. Compact cards show each material code, available stock length, and price basis; tap a card or its edit icon to update the price. The floating + adds a material.

Projects groups customer/company, address, contact details, the latest linked quotation, and last saved activity in compact cards. All, With quotes, and No quotes filters use actual quotation links. The latest quote opens directly from its card; no project-progress statuses are inferred from quotation approval.

Quotation details keeps Preview PDF as the primary action, with Print / Save PDF, Share PDF, feedback, revisions, and discounts under More. Saved cost totals stay visible; material groups and stock cut plans expand separately. Price warnings depend on the selected saved estimate, and historical PDF actions retain their revision amounts.

Dashboard and Quotations use compact, always-visible search fields with a clear control. The quotation project filter sits beside search in the same row. Other search fields open from a search icon and close using the X control; closing clears their query. The estimate editor keeps Add extra material in a floating control and scrolls to a newly added extra. Project creation retains the two visible orange buttons.

## Main workflow

1. Add a customer with a valid phone number, then create a project. Projects provides both buttons above the records; Dashboard and Quotes offer them through the expandable **+** menu.
2. Open **Projects → Project actions → New Quotation**. Enter up to five panel sizes in **Door setup**. For multiple panels, enter the opening measurements and compare them with the panel widths and tallest height.
3. In **Costs**, enter extras, labor, expenses, and markup. Save a draft or review the material breakdown, stock plans, and panel prices before issuing the quotation.
4. Quotes shows Saved quotations first, then Drafts and Converted draft history. Each section previews up to five records in a scrollable list; View all expands that section and Show less restores the preview. Search and project filters apply to every section. Retrieve the quotation, record feedback, apply a discount, or revise the estimate. Successful revisions set status and remarks to **Revised**.
5. Use **Preview PDF** to print, save, or share the current or historical quotation.

The app opens only the work database. On first startup of this update, it adds three fictional starter customers (Ana Reyes, Miguel Santos, and Carla Mendoza), each with one project. A second one-time initialization adds one fictional starter quotation per starter project that has no existing quotation, with measurements, labor, expenses, and 10% material markup. Saved price flags are retained; normal issuance and discount verification still apply. Both initializations preserve existing records and do not recreate deleted starter records. Sample/testing workspace controls are not included in the interface. Fictional fixtures remain internal to automated tests; existing sample database files are not deleted or merged into work records.

## Data and rules

New quotations default to 10% material-only markup, which remains editable. Existing drafts retain their saved markup.

The phone stores work records in `joss-steel.sqlite` inside the platform's app database directory. Work records seed the matching DAD catalog rates: 17 workshop-confirmed rates plus 18 rates marked as placeholders in DAD. For example, bottom bar is ₱65/ft, 10/12/14 ft side and center guides are ₱300/₱350/₱400 per piece, and spring H is ₱700 per piece. These transferred placeholder rates remain **Unverified price** until staff confirm them in **Materials**; copying them does not certify workshop approval. Existing fictional rates in Work records are marked **Unverified price** and block issuance until replaced.

`lib/costing.dart` uses the desktop spring matrix and lets the user override its selection. It deducts 30 mm per curtain slat and uses the full panel width for cover slats. Shared center quantities are combined by catalog item. Material-only markup and price snapshots use integer centavos.

The stock planner uses the panel width for one barrel-pipe cut and two square-bar cuts. Required cut-count overrides still pool by material. Assign each custom stock cut to a panel and use a 6 m material priced per piece (pc). Whole stock added in Costs is a separate purchase and can be assigned to a panel or shared across the quotation. For older drafts, clear saved standard cut lengths, assign shared cuts to an existing panel, and replace unsupported stock sizes or units before reviewing. A previous reserved quantity can still contribute additional whole pieces. Saved estimates keep their original cutting plans and prices.

The planner splits panel-width cuts longer than 6 m for estimating and assumes zero cutting loss. Confirm stock joins and cutting allowances with the workshop. It packs up to 16 residual cuts exactly and uses best fit for larger batches. Review shows required length, purchased pieces, and remainders. Common material costs use frozen direct-panel cost weights, with opening area as the fallback. Pooled stock is assigned by each panel's required cut length. The final quotation uses those material shares and reconciles rounding to the centavo. Legacy LOCK lines remain readable and are excluded from the new-extra picker.

SQLite schema version 7 copies missing or unverified matching DAD rates while preserving manually edited prices. It handles both earlier version 5 database layouts, preserves saved estimates, replaces missing or unverified rates for the 17 confirmed codes, and retains converted drafts with their saved versions under **Converted draft history**. Older document snapshots created during the version 3 upgrade reflect the contact and project information available at that upgrade. Historic values predating that snapshot cannot be recovered. New estimates and estimate revisions snapshot display details at save time. Discount revisions retain the saved estimate.

If a Work quotation contains unverified prices, enter the approved rates in **Materials**, then use **Revise estimate** to review and save a new revision before applying a discount. The historical PDF preview labels the unverified snapshot outside the document.

Use **Project actions** to edit project details. Customer create and edit require a valid phone number. Existing customer records with a missing phone remain readable until edited.

Automated tests retain the one-lock Harbor Crumb full-width benchmark. The separate synthetic two-lock fixture uses the 30 mm deduction and totals ₱9,592.15. New standard estimates are tagged `roll-up-mobile-2026-12-12`. Historical rule identifiers are preserved.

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

The subsequent full DAD price transfer passed all 45 automated tests and code analysis. All 35 matching built-in catalog prices were compared against the local DAD work database with no differences. Placeholder flags are retained, and the app was not launched during this verification.
