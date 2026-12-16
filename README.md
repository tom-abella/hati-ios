# Hati for iPhone (native app + Home Screen widget)

Native SwiftUI companion app for the Hati budget web app (`~/Documents/GitHub/Hati`), plus a
WidgetKit extension that puts your monthly budget on the Home Screen (small, medium and large).

## Local setup (API keys are not committed)

`Shared/HatiConfig.swift` reads the Supabase URL and publishable key from
`Shared/HatiConfig.local.swift`, which is git-ignored. Before building:

```sh
cp Shared/HatiConfig.local.swift.example Shared/HatiConfig.local.swift
# edit Shared/HatiConfig.local.swift with your Supabase project URL + publishable/anon key
```

Project rules for coding agents live in `AGENTS.md`.

It talks to the same Supabase project as the PWA, using the publishable key and your Hati
account (email + password). No backend changes are needed.

## Sections

- **Overview** — month switcher; net after expenses, income, expenses, savings rate, in
  accounts; cash-flow bar chart with 1 / 3 / 6 / 12 month range; where-it-goes category
  bars; account balances; savings goals with progress; expandable monthly breakdown tables;
  Export CSV (ShareLink).
- **Plan** — recurring bills and salary plans: next-30-days forecast, add/edit/delete,
  skip occurrence, pause/resume, Mark paid (records the expense with the same deterministic
  occurrence ID as the web app and advances the next date), salary auto-post on or after
  the cutoff date, optional local alert time for bills.
- **Accounts** — total across accounts; add/edit/remove accounts (cash, e-wallet, bank,
  savings with target); Add money / Withdraw (create income/expense transactions linked to
  the account); Transfer between accounts; recent transfers with delete.
- **Transactions** — list for the selected month, add new income/expense (account or credit
  card funding) or **Repay card** (pick the card to repay + the funding account; the amount is
  added back to the card's available credit and deducted from that account, and is not counted
  as income or spending). If the chosen card has active installment plans, the Repay card
  sheet adds an **Apply to installment** picker: "Plain repayment" (default) or
  "Pay <plan> · 3/6 – ₱X". Picking a plan pre-fills that month's exact total and shows the
  next due period (with "auto-pays on the due date" for auto-post plans); pay an amount equal
  to one period to pay exactly that installment, or enter more to cover consecutive periods
  oldest-first (each posts its normal payment + interest rows) with any leftover recorded as
  a plain card repayment row. Too-small amounts are rejected before anything changes.
  Tap to edit (card purchases only allow category/note; repayments
  allow amount/date/account/note), swipe to delete (tombstone), Export CSV. Requires running
  `sql/20261215110000_card_repayment_transactions.sql` once in Supabase (relaxes the
  `transactions_type_check` constraint to allow `card_payment`); until then repayments stay
  queued on the phone.
- **Cards** — add/edit/remove credit cards, estimated available credit per card (limit −
  card expenses + paid reminders / statement allocations + card repayments) and Outstanding
  (purchases not yet paid or repaid). **Installments**: New installment turns a card purchase
  into N monthly payments (interest: none, monthly add-on %, or total ₱; funding account;
  optional auto-post). The purchase is recorded today as a card expense; each Pay / auto-post
  posts a card repayment row (funding account → card) plus a monthly "Installment interest"
  card expense, so available credit is restored by the principal and the account is debited
  the full monthly payment. Plans show paid x of N, next due date, progress bar, remaining
  principal and interest; swipe for Pay / Edit / Cancel. Requires running
  `sql/20261215120000_card_installments.sql` once in Supabase (plus the repayment migration);
  until then installment changes stay queued on the phone.
- **Reminders** — payment reminders with due dates, optional credit-card amount and
  statement closing date, optional notify time (Asia/Manila); Mark paid / Undo payment
  (via `save_payment_reminder_v3` RPC with optimistic version checks); statement review
  lets you pick which recorded purchases a card statement payment covers; delete.
  Local notifications: an Enable button requests permission and bills/reminders with a
  notify time are scheduled on-device (replaces the web app's web-push cron).
  Monthly reminders: toggle "Repeat every month" in the reminder editor — marking it paid
  shows "Undo payment" and immediately moves the due date to the same day next month
  (clamped; Undo payment restores the previous due date). When that month starts, the next
  refresh/open resets it to unpaid (advancing the alert time and statement closing date too).
  Reminders are listed in groups: this month, next month and later. The
  repeat flag is stored on-device (App Group); if you apply
  `sql/20261215000000_reminder_repeat_monthly.sql` in Supabase (adds `repeat_monthly`),
  the app detects the column automatically and stores the flag in Supabase too.
- Widgets (all in small / medium / large):
  - **Hati Budget** — all six tabs: medium is a 2×3 grid of tiles (Overview, Plan, Accounts,
    Transactions, Cards, Reminders) with the key figure of each; large is the same six tabs as
    detail cards. Tapping a tile opens Hati on that tab.
  - **Hati Overview** — net this month, income, spent, savings rate, accounts with balances
    and top spending categories.
  - **Hati Dues** — upcoming payment reminders with due status (Overdue / Due today / date),
    amounts and a due count badge.
  - **Hati Transactions** — latest transactions (category, note/account or card, amount, date)
    plus this month's spent / income totals.
  Tiles open Hati via `hati://tab/<overview|plan|accounts|transactions|cards|reminders|split>`.
  **Privacy mask**: tap the small Hati logo in any widget header to mask every peso amount on
  all widgets as "₱••••"; tap again to reveal. Because the logo is a plain `hati://privacy/toggle`
  link (not an App Intent button), it also works when the widget sits in a Home Screen stack —
  tapping it opens Hati, flips the App Group flag, reloads all timelines and shows a banner; go
  back to Home to see the masked widget. Labels, names, dates and counts stay visible. Also
  available in the Hati menu as "Hide/Show widget amounts" and in Shortcuts as
  "Toggle Hati Widget Privacy".
  **In-app eye button**: the Hati header has a circular eye button next to refresh (also
  Menu → Hide in-app amounts) that masks every peso amount inside the app as "₱••••"; tap
  again to reveal. Separate from the widget mask; editing fields keep raw numbers.
- Shortcuts / Siri (App Intents in `Hati/HatiIntents.swift`): "Mark Hati Reminder Paid"
  (picks a reminder, monthly ones move to next month), "Add Hati Expense" (amount, **Category**
  pop-up picker from your categories, optional note, and **Paid with** — pick any account or
  credit card), "Refresh Hati" (syncs pending offline changes then reloads),
  "Open Hati Tab" (opens the app on a tab). They appear in the Shortcuts app under Hati and
  as Siri phrases ("Mark a reminder paid in Hati", "Add an expense in Hati", "Refresh Hati").
  Automate them in Shortcuts → Automation (e.g. every payday 9:00 → Add Hati Expense, or
  when opening Hati → Refresh Hati); add "Refresh Hati" to a daily automation so the widget
  stays current, or "Open Hati Tab → Reminders" to a notification-triggered automation.
- Offline use: the phone keeps a full copy of your records (`hati-local-cache.json` in the
  App Group container) and every action is applied locally first, then queued as a pending
  change (`hati-pending-ops.json`). A banner shows "Offline · N changes waiting to sync".
  When the network is back, the next load (open, pull-to-refresh, Refresh button, Sync now)
  sends the queued changes oldest-first, then pulls fresh data. Changes the server rejects
  (e.g. a conflict) are dropped and their message shown. Signing out clears both files.
- **Widget** (small + medium) — net this month, income/spent, accounts total, available
  credit, next bill (or top category), due-reminder badge, updated time. Refreshes its own
  timeline every ~30 minutes by calling Supabase directly and refreshes the session if needed.

- **Split** — expense breakdowns for shared bills/trips. Create a breakdown (name, PHP),
  add people, then keep adding expenses (name, amount, paid by, split among, date). Shows
  each person's paid / fair share / balance and a settlement screen ("who owes whom") with
  a shareable summary. Archive keeps history read-only; reopen to edit again. Centavos are
  distributed deterministically so shares always add up exactly. Requires running
  `sql/20261215100000_expense_breakdowns.sql` once in Supabase (tables + RLS); until then
  changes stay queued on the phone.

### Not ported yet

Supplementary-card invitations / shared-card balances, OCR image entry (Apple Pay / receipt
screenshots), and scale-export of the full report CSV beyond the overview report.

## Layout

- `project.yml` — XcodeGen spec (regenerate with `xcodegen generate`).
- `Hati/` — app target: `HatiApp`, `AppModel` (all reads/writes), `Notifications`,
  `Views/` (MainShell + one file per section + shared components), assets, entitlements.
- `HatiWidget/` — widget extension (`HatiWidget.swift`).
- `Shared/` — compiled into both targets: API client (`HatiAPI.swift`), snapshot builder,
  app-group store, formatting, logo mark, date/recurrence/UUID helpers (`HatiLogic.swift`),
  config.
- `screenshots/` — widget mockups rendered from the real SwiftUI widget views via a macOS
  `ImageRenderer` harness (`widget-small.png`, `widget-medium.png`, `widget-empty.png`).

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

Integration checks for every write path (accounts, transfers, transaction edits, cards,
plans, reminders RPC lifecycle) were run against the live Supabase project with a
temporary user and all passed.

## Adding the widget on iPhone

1. Open **Hati** and sign in with your Hati account.
2. Long-press the Home Screen → **+** → search **Hati** → add the small or medium widget.
3. Tap the **Enable** button in Reminders to turn on local alerts for reminders and bills.
4. Signing out of the app clears the cached snapshot and the widget shows "Sign in to Hati".
