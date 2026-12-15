# Hati for iPhone (native app + Home Screen widget)

Native SwiftUI companion app for the Hati budget web app (`~/Documents/GitHub/Hati`), plus a
WidgetKit extension that puts your monthly budget on the Home Screen (small and medium).

It talks to the same Supabase project as the PWA, using the publishable key and your Hati
account (email + password). No backend changes are needed.

## What it does

- Sign in / create account (Supabase auth, refresh tokens handled).
- Overview: net this month, income, expenses, savings rate, accounts total, available
  credit, top spending categories, account balances (with savings goal progress), card
  balances and recent activity.
- Transactions: full list, swipe to delete (tombstone via `deleted_at`), add new
  income/expense with category, date, account or card, and note.
- Pull to refresh; data is also refreshed on open.
- Widget (small + medium): net this month, income/spent, accounts total, available credit,
  top category, last update time. The widget refreshes its own timeline every ~30 minutes
  by calling Supabase directly (refreshing the session if needed), so it stays current even
  when the app is not opened.

### Not implemented yet (web app parity gaps)

Accounts/cards/reminders/plans management screens, transfers, reports/charts, budgets,
supplementary cards and statement allocations, offline queue, OCR image entry, push
notifications. Deleting is the only edit operation in the native app.

## Layout

- `project.yml` — XcodeGen spec (regenerate with `xcodegen generate`).
- `Hati/` — app target (`HatiApp`, `AppModel`, `Views/`, assets, entitlements).
- `HatiWidget/` — widget extension (`HatiWidget.swift`).
- `Shared/` — code compiled into both targets: API client, snapshot builder, app-group
  store, formatting, logo mark, config.
- `screenshots/` — widget mockups rendered from the real SwiftUI widget views
  (`widget-small.png`, `widget-medium.png`, `widget-empty.png`).

Signing: team `5YX23S56TZ`, bundle IDs `com.abella-tl.hati` / `com.abella-tl.hati.widget`,
App Group `group.com.abella-tl.hati`. `Shared/HatiConfig.swift` holds the Supabase URL and
publishable key (public by design).

## Build and install to the connected iPhone

```sh
cd ~/Documents/GitHub/hati-ios
xcodegen generate   # only needed after editing project.yml or adding/removing files
xcodebuild -project Hati.xcodeproj -scheme Hati -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/DerivedData \
  -allowProvisioningUpdates build
xcrun devicectl device install app --device 00008110-0015450C1179A01E \
  build/DerivedData/Build/Products/Release-iphoneos/Hati.app
xcrun devicectl device process launch --device 00008110-0015450C1179A01E com.abella-tl.hati
```

Debug builds accept `--demo` to show seeded preview data without signing in
(`#if DEBUG` only).

## Adding the widget on iPhone

1. Open **Hati** and sign in with your Hati account (a first refresh writes the snapshot to
   the shared App Group container).
2. Long-press the Home Screen → **+** → search **Hati** → add the small or medium widget.
3. Signing out of the app clears the cached snapshot and the widget shows "Sign in to Hati".
