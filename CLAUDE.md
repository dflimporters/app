# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

DFL Staff Portal — a static, no-build multi-page site for DFL Importers & Distributors (Decasseres Farms Limited), a Jamaican FMCG importer/distributor. Deployed to `dflhq.com` via GitHub Pages (see `CNAME`); the repo root **is** the site root, so there is no `/app/` prefix in URLs.

There is no `package.json`, no bundler, no framework and no test suite. Every page is a self-contained `.html` file with inline `<style>` and `<script>` tags. Backend is entirely Supabase (Postgres via PostgREST, Auth, Storage, occasionally Realtime). Project ref `hzagwndglwhcepsirafi`.

Mobile breakpoint is **640px** and it matters — most users are field staff on phones.

## Working locally / "running" the app

There is no build or dev-server command. `.claude/launch.json` defines a `dfl-portal` config that serves the repo root on port 3000 (`npx http-server . -p 3000 -c-1`); any static file server works. Do **not** open pages via `file://` — it breaks Supabase auth redirects, and every page uses root-relative paths (`/shared/...`) that only resolve when served from a root.

There is no lint or test command. Verify by loading the page and exercising the feature.

### Testing auth-gated pages without a session

Both `shared/auth-guard.js` and `shared/section-switcher.js` deliberately **no-op inside an iframe**. That gives you a way to exercise a guarded page locally: load it in an iframe, then drive it manually — dispatch a `dfl-auth-ready` CustomEvent with a fake profile, or call the page's own init function. Note `sb` is declared with `const` in a classic script, so it is a *lexical* binding, not a property of `window`: reach it with `frame.contentWindow.eval('sb')`, not `frame.contentWindow.sb`.

For database work, wrap test writes in a `DO $$ ... $$` block that `raise`s on every path — the exception aborts the block, so nothing persists whichever branch runs. To read back a row you just wrote as a non-owner role, `execute 'reset role'` first or RLS will hide it from you.

## Auth

Two sign-in paths, both landing on `/login.html`, which is also the OAuth callback receiver (supabase-js auto-detects tokens in the URL, so there is no separate callback page).

1. **Microsoft SSO** via Azure/Entra — office staff with a DFL email.
2. **Phone + SMS one-time code** — field staff, who mostly have no email address. `signInWithOtp` then `verifyOtp`. There is no password and no separate sign-up: an unrecognised number gets an account automatically (`shouldCreateUser` defaults true).

Azure redirect URI and the Supabase redirect allow-list are both configured for `https://dflhq.com/login.html`. Don't change them.

**SMS delivery needs a provider configured in Supabase.** Without one, only numbers in the dashboard's test-number list receive a code. A "not set up for that number" error is a provider problem, not a code problem.

### Provisioning: `handle_new_user()`

A trigger on `auth.users` insert creates the `profiles` row on first sign-in, in this order:

1. Email in `admin_emails` → role `admin`.
2. Email matches an **active** `reps` row → copy its role, `salesperson_id`, `rep_id`.
3. Phone matches an active `reps` row (both sides run through `normalize_jm_phone`) → same.
4. Phone signup with no match → **`role='pending'`, `active=false`**, parked on `/pending.html` until an admin approves.
5. Email signup with no match → **no profile at all**, treated as "not provisioned". Self-signup is phone-only by design.

`normalize_jm_phone` maps every plausible format to E.164 (`+1876…`/`+1658…`). This matters: Supabase stores `auth.users.phone` **without** a leading `+`, so comparing raw values would silently miss.

### Routing tables: `shared/routes.js`

**One table decides who can open what.** `DFL_PAGE_ROLES` maps path → allowed roles, and `DFL_HOME_BY_ROLE` maps role → landing page. The guard enforces the first, `login.html` uses both to validate `?redirect=`, and `side-nav.js` derives which links to draw from the first. Pure data plus `dflHome()` / `dflCanAccess()` / `dflRolesFor()` — no side effects, safe to load anywhere.

To change who can reach a page, edit that table. **A path not listed has no role restriction** (any signed-in, provisioned user), so a new guarded page is open to all roles until you add it.

This replaced four copies of the same knowledge — a per-page `PAGE_ALLOWED_ROLES`, a table in the guard, `roles:` on every nav item, and a `ROLE_LANDING` map in `login.html`. They drifted: `login.html`'s copy sent `warehouse` to `/index.html`, which rejects `warehouse`, so the guard bounced it back and the two ping-ponged forever behind a blank screen. Every merchandiser and team leader hit it via the bare domain, since `dflhq.com` serves `index.html`.

`routes.js` self-checks on load that every role's home accepts that role, and `console.error`s if not.

### The guard: `shared/auth-guard.js`

Usage contract — note there is **no per-page role list**:

```html
<style>body { visibility: hidden; }</style>          <!-- FIRST style rule -->
<script src="https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2"></script>
<script src="/shared/supabase-client.js"></script>
<script src="/shared/routes.js"></script>
<script src="/shared/auth-guard.js"></script>
```

A rejected user goes to **their own** `dflHome()`, never a hardcoded page — and the guard never redirects to the page it's already on, showing an access-denied panel instead. That loop-breaker is what makes the bug above structurally impossible.

It fires `dfl-auth-ready` on success and exposes `window.DFL_PROFILE`:

```js
document.addEventListener('dfl-auth-ready', (e) => {
  const p = e.detail.profile;  // { id, full_name, role, salesperson_id, rep_id, active }
});
```

It also defines a global `logout()`. **Never define a second `logout()` on a page** — function declarations clobber each other silently, and you'd get a button that clears local state while the user stays signed in.

It no-ops when framed, on the assumption the parent already passed. Prefer simply *not* adding the guard to embedded-only pages (`rep-weekly-plan.html` has none).

### Roles and routing

Roles: `rep`, `manager`, `admin`, `merchandiser`, `team_leader`, `tl_merch`, `relief_merchandiser`, `warehouse`, `management`, `pending`. One role per person. `admin` and `manager` see the same things for now, except `/admin/**`, which is admin-only. `management` is a read-only executive role (Mark Decasseres, Heather Walker-Boyd, Kyle Decasseres) that only lands on the Morning Brief — it's not a superset or subset of `manager`.

**Display name vs. role code (as of 2026-09-24):** the `merchandiser` role is now branded "Brand Ambassador" everywhere it's shown to a user (merch app labels, admin dropdowns, the events feature, the management merch dashboard, training docs) — `tl_merch` displays as "Team Leader + Brand Ambassador". Only the **display text** changed; the role codes (`merchandiser`, `relief_merchandiser`, `tl_merch`) are untouched in the DB, routes.js, RPCs and every table/column name — renaming those is a much bigger, deliberately deferred task (same shape as the `reps`→`staff` rename noted below). Don't assume a grep for "Brand Ambassador" will find the role logic — it won't; grep for `merchandiser`.

| Role | Lands on | Sees Sales/Merch switcher |
|---|---|---|
| `rep` | `/index.html` | No |
| `merchandiser`, `team_leader`, `tl_merch`, `relief_merchandiser` | `/merch.html` | No |
| `manager`, `admin` | `/hub.html` | Yes |
| `warehouse` | `/warehouse.html` | No |
| `management` | `/morning-brief.html` | No |
| `pending` | `/pending.html` | No |
| `hr` | `/hr-leave.html` | No |

**`hr` is a listed-pages-only role** (`DFL_LISTED_ONLY_ROLES` in `routes.js`): unlike every other role, an *unlisted* page is closed to it, so it can open the two HR pages (`/hr-leave.html`, `/hr-evaluations.html`) and nothing else. First holder: Monique Deleon (roster row in `reps`, provisioned on her first Microsoft sign-in).

`login.html` honours `?redirect=` (set by the guard when it bounces someone) over role-based landing, and shows messages for `?reason=not-provisioned|inactive`.

## Pages

| Path | Roles | Notes |
|---|---|---|
| `/login.html` | — | Microsoft SSO + phone OTP; also the OAuth callback |
| `/index.html` | rep, manager, admin | Rep app ("My Numbers"). Bottom tab bar toggles `.hidden` sections; Plan/More tabs load other pages in **iframes** |
| `/merch.html` | merchandiser, team_leader, manager, admin | Merch field app — visits, shelf photos, OOS, stock counts |
| `/merch-eval.html` | team_leader, tl_merch, manager, admin | Quarterly Brand Ambassador evaluation form, framed by `merch.html` (it used to be a base64 `data:` iframe on a hardcoded anon key; now a normal page on the shared client). The guard no-ops while framed |
| `/hub.html` | manager, admin | Landing page: section cards into both apps and the tools |
| `/pending.html` | pending | Holding page; lets them set their own name via `set_pending_name()` |
| `/admin/index.html` | admin | Admin landing |
| `/admin/approvals.html` | admin | Approve pending sign-ups |
| `/admin/events.html` | manager, admin | Create/assign team events & training, gated by `is_manager()`. Deliberate exception to "`/admin/**` is admin-only" (below) — linked from `hub.html`, not from `admin/index.html`. Merch/TL view+sign-in for their own assigned events lives in `merch.html` itself. |
| `/management/**` | manager, admin | Shell + 5 embedded dashboards, all individually guarded |

**Releasing a store** — `merch_release_store()` (the "Remove from route" button in `merch.html`) deletes the caller's `merchandiser_map` row. It used to re-point the row at an `Unassigned` placeholder, which kept re-inflating the merchandised-store count; there should be no `Unassigned` rows in `merchandiser_map`. A store with no row can still be claimed via `merch_add_store()`.

**Stock & Prices** — reps/managers use `/stock.html` (More tab; rep, rep_management, admin, manager). Merchandisers/`tl_merch`/TLs get it inside `merch.html` (home tile / TL dash-link, sheet `pl-modal`). Both mount the same module, `shared/stock-prices.js` (`DFL_STOCK.mount(el, {get, theme})`) — each page passes its own data call (`stock.html` raw-fetches with the publishable key, `merch.html` uses `rest()`) and owns only the header around it. The list reads `stock_items_raw` (`on_hand`, `default_price` list price; synced ~30 min), plus deal-sheet tiers from `current_deal_items` shown as chips with an "On deal" filter — this is how merchandisers see the deal sheet, since `/deal-sheet.html` stays sales-only. `avg_cost` is **column-denied** to `anon`/`authenticated` (RLS on, SELECT granted on every other column; selecting it or `select=*` returns 401). The only client path to cost is the SECURITY DEFINER `get_product_price_master()` (`is_manager()`), used by `/dfl_product_price_dashboard.html` (manager, admin). Writes are service_role only (`sync-stock-items`). **Product photos** (2026-11-13): each row shows a thumbnail (tap → full-size overlay) when the item has one. They are static files in the repo, not a bucket — `/product-images/<inventory_id>.jpg` (800px), `/product-images/t/<inventory_id>.jpg` (160px), and `/product-images/index.json` (codes that have a photo; the module only requests listed codes, all-digit only). Built from Marketing's `09 Marketing & Design/Going Online/PRODUCT IMAGES` folder (files named by item code) with `_staging/scripts/build-product-images.ps1` — re-run it from the repo root and commit `product-images/` to add photos. First load: 467 Active items; `.webp` sources skipped (System.Drawing can't read them). **Photoroom clean-up:** `_staging/scripts/clean-product-images.ps1` sends the originals to Photoroom's `v2/edit` API (white background, padding, soft shadow, 1000×1000) and saves `<code>.png` into `Going Online/PRODUCT IMAGES CLEAN` — originals untouched, already-cleaned items skipped so nothing is paid for twice, `-Codes`/`-All` required and `-Limit` for trial runs. Key is the `PHOTOROOM_API_KEY` environment variable on the PC running it, never in the repo; a `sandbox_` key is free (watermarked) for checking the look. It accepts `.webp`, so it also covers the `.webp`-only items. Then build with the clean folder first: `-Source "<CLEAN>","<PRODUCT IMAGES>"` (cleaned photo wins, original as fallback). The company web filter blocks docs.photoroom.com, but the API host is reachable. Same column-grant lockdown (2026-10-06, `lock_down_cost_columns`) on `stock_snapshots.avg_cost`, `so_ordered_items` (`unit_cost`, `ext_cost`, `*_margin`, `margin_pct`) and `invoiced_items` (`unit_cost`, `unit_profit`, `ext_cost`, `ext_profit`, `raw`); `v_sales_by_sku_month` is not client-readable at all — managers go through `get_sales_by_sku_month(int[])`. On all of these `select=*` now 401s, so always name columns. **Still open:** ~12 anon-executable SECURITY DEFINER RPCs return gp/cost (`report_*_summary`, `cmkam_*_actuals`, `gondola_analysis_2026`, `refresh_gap_closer_*`).

**Order builder** — one implementation, `shared/order-builder.js` (`DFL_ORDER.open({...})`), used by the rep app (`openOrderBuilder()` in `index.html`: prices, deal tiers via `shared/deals.js`, no-charge lines, source chips) and the merch app (`openOrderSummary()` in `merch.html`: no prices, grouped by category, search pinned on top). Pages only supply suggested lines, the search pool and options. Lines are keyed by `inventory_id`, falling back to description only when an id is missing; build suggestion lists through `DFL_ORDER.index()` for the same reason. Both shared modules use `dflo-`/`dfls-` prefixed classes and attach their own handlers — no element ids or global functions to collide with (commit e6d17be is what happens otherwise).

**Area leave** — `get_area_leave()` (SECURITY DEFINER) returns upcoming vacation (pending+approved, sick excluded) across both leave systems for the caller's region, using `jm_region_keys(area)` (NE/NW/SC/SE/SW/HOSP/ALL; Kingston & Portmore fold into SE; admin/manager without an area see all). Surfaces as "Area Leave" on the TL screen in `merch.html` and as "Leave in your area" in `leave-request.html` for reps (merged with their store-overlap leave, with clash detection). Read-only — approval widgets are unchanged.

**Days worked & TL payroll submissions** — one module, `shared/days-worked.js` (`DFL_DAYS.mount(el,{call, mode:'tl'|'manager', readOnly, theme})`), shown as "Days Worked & Payroll" on the TL screen in `merch.html` (own team + any relief BA who logged visits at their team's stores) and the "Days Worked" tab of `management/merch-dashboard.html` (all areas, grouped by TL, submissions + CSV). A day worked = ≥1 `merch_visit_log` row (`user_id` = `reps.id`). Pay fortnights are Mon–Sun ×2 anchored on **Mon 2 Nov 2026** (`dw_fortnight_start()` in SQL, `ANCHOR` in the JS — change both together). 10 paid weekdays; holidays (`public_holidays`) and approved `leave_requests` weekdays reduce the days owed, so a weekday↔Saturday swap is not extra and working a holiday is. TLs submit every Wednesday, so the current fortnight assumes today and the remaining weekdays are worked. Relief BAs have no days owed — every day worked is a relief day, counted per week. A relief line offers the selected week plus the week before (`lineDays()`; `submit_tl_payroll` accepts relief dates `p_week_start - 7 .. +6`, `_staging/sql/2026-11-26_relief_last_week.sql`), so a TL can catch up a missed week; only the selected week is pre-ticked. History: this fortnight + two before. Data via `get_days_worked(p_from,p_to)` (scope enforced server-side: `is_manager`-style admin/manager see all, `team_leader`/`tl_merch` their team) and `submit_tl_payroll(p_week_start,p_lines,p_note)` (TL only; one audit row per TL per week in `tl_payroll_submissions`, RLS on, no client grants). **A submission is paid through Relief Coverage, not separately:** each line is a person + ticked dates + reason + rate per day, and the function writes one payable `relief_coverage` row per date (`coverage_type` `Relief Assigned` for relief BAs, `Extra Day` for a regular BA's extra days; `supervisor` = TL; `daily_rate`, `submission_id`, `rep_id` set), so it lands in the log waiting for the next pay run. Resubmitting the same week deletes that submission's still-unpaid rows and rewrites them; any date already payable in the log (paid, or logged by hand) is locked in the form and skipped by the function, never doubled. Pay runs (`relief_create_pay_run`, `_selected`) now pay each row's `daily_rate`, else `relief_roster.daily_rate`, else 4000 (day-weighted average when a person's rows differ); `relief-coverage.html` mirrors that in `rowRate()`/`avgRate()`. **Every active full-time BA (`reps.role='merchandiser'`) is on `relief_roster`** with `staff_type='full_time'` and `rep_id` (relief workers are `'relief'`), so pay runs find their rate and banking; the Relief team tab tags them "Full-time BA" with a filter. Kept in sync by trigger `reps_sync_relief_roster` → `sync_relief_roster_full_time(rep_id)` (adds/reactivates on becoming an active merchandiser, deactivates otherwise, flips to `relief` on a move to `relief_merchandiser`). Renames are **not** synced — the log links to the roster by name, so rename via the Relief team form, which carries the rename across the log. TLs (`tl_merch`/`team_leader`) are not registered. **Permanent vs temporary relief:** `relief_roster.staff_type` is `relief` (= *temporary* relief: every day payable), `permanent_relief` (Dwayne Granston only — still role `relief_merchandiser`, but treated like a full-time BA in Days Worked: 10 days owed, only extra days claimed; his J$500/relief-visit incentive is separate) or `full_time`. `get_days_worked()` returns `staff_type` per person and the JS uses `isTemp()`/`isPerm()`, never the role, to decide. Making someone else permanent relief = set their roster row's `staff_type`. **Admin/manager "view as" a TL** (merch.html `viewAsTeamLeader`) passes `get_days_worked(..., p_as_rep => TL reps.id)` so the data is that TL's exact scope (refused for anyone but admin/manager); the module shows their form with Submit disabled (`readOnly` + `readOnlyNote`). SQL: `_staging/sql/2026-11-11_days_worked.sql`, `_staging/sql/2026-11-11_permanent_relief.sql`, `_staging/sql/2026-11-11_days_worked_view_as.sql`.
| `/hr-leave.html` | admin, management, hr (page) / **`is_hr()` only** (data) | HR Leave dashboard — every leave request from both systems via `get_hr_leave()` (`source` `field` = `leave_requests`, `sales` = `leave_tracker_records`). KPIs, filters, month calendar, CSV, and HR's own "processed" marker + note via `hr_mark_leave()`. `is_hr()` = admin, role `hr`, or a row in `hr_staff` (Paula, who is `management`). The `hr_*` columns are trigger-protected (`protect_hr_leave_columns`) because both tables have permissive UPDATE policies. Replaced the Resend emails to HR — `merch.html` and `leave-request.html` no longer call `send-leave-approval-email` / `send-rep-leave-checklist-email` (functions still deployed, unused). Rail link is `hrOnly`. |
| `/hr/index.html`, `/hr/employee.html`, `/my-hr.html` | hub: admin, manager, management, hr · file: admin, management, hr · my-hr: every staff role (pages) / **`is_hr()`** for People + files, `is_hr() or is_manager()` for the Document Library, own `profiles.rep_id` for My Employment (data) | HR records. Schema + RPCs in `_staging/sql/2026-10-14_hr_records.sql` (re-runnable). Tables `hr_doc_types` (document kinds are data: add a row for a new kind; `required=true` makes it "awaiting" on every file), `hr_documents` (`rep_id` null = library doc, published to roles via `applies_to_roles`), `hr_employee_profiles`, `hr_credentials`, `hr_assets`, `hr_leave_entitlements`; RLS on, no client grants, all access via `hr_*` / `my_employment()` RPCs. Files in the **private** `hr-documents` bucket, opened by signed URL through `shared/hr-docs.js`; bucket SELECT is `hr_can_read_object(name)`. Leave used = approved days from both leave systems (`hr_leave_used`). Library docs can also be portal pages under `/hr/library/` (list each in `DFL_PAGE_ROLES` with the same roles as its `applies_to_roles`). **My Employment is not launched:** `DFL_MY_HR_LIVE` in `routes.js` is false, so only admins can open it and everyone else sees "Coming soon". |
| `/hr-evaluations.html` | admin, management, hr (page) / **`is_hr()` only** (data) | HR Evaluations — sister page of HR Leave (`.hrnav` switcher on both). Every `merchandiser_evaluations` row via `get_hr_evaluations()` (scores/comments as jsonb), "Who's due" from `get_hr_eval_roster()` (active `merchandiser` + `tl_merch`; relief excluded, matching `merch.html`), per-criterion team averages, CSV, and an HR "filed" marker via `hr_mark_evaluation()` (same `hr_*` columns + `protect_hr_leave_columns` trigger as the leave tables). **Evaluations are linked to the roster by name** — `merch-eval.html` takes `employee_name` as free text — via `hr_norm_name()` (lowercase, letters only, so "Chad-wayne reid" = "Chad Wayne Reid"); unmatched rows show "not on roster". Quarters are by `created_at`, since `review_period` is free text too. |
| `/hr-audits.html` | admin, management, hr (page) / **`is_hr()` only** (data) | HR Store Audits — third page in the HR `.hrnav` switcher (Leave · Evaluations · Store Audits), also linked from the HR hub tabs and the rail (`hrOnly`). Every `merch_store_audits` row via `get_hr_store_audits()` (auditor and BA resolved by `tl_rep_id` / `merchandiser_rep_id`), plus every TL's Win the Week / Win the Quarter from `get_tl_kpi()` (which admits `is_hr()` as well as managers). Filters, detail drawer, CSV. `get_hr_evaluations()` / `get_hr_eval_roster()` now match on `employee_rep_id` first, name only as fallback (`_staging/sql/2026-10-21_hr_audit_log.sql`). |
| `/hr-issues.html` | admin, management, hr | HR Issue Log — fourth page in the HR `.hrnav` switcher, HR hub tabs and rail (`hrOnly`). Every `equipment_issue_reports` row (the merch app's Report an Issue: phone, uniform, tools, transport, other), read with the signed-in client — SELECT is open to `authenticated`, so access is routes.js only. View only: resolving stays with `is_manager()` in `merch.html`. Filters, CSV. |
| `/morning-brief.html` | management, manager, admin | Standalone MTD sales dashboard; raw-fetch against `morning_brief_cache` with the anon key |
| `/weekly-reports.html`, `/report-upload.html`, `/report-viewer.html` | manager, admin, management, rep_management | HOD report tool — tabbed shell (View/Upload) over two independently-guarded pages. Departments upload PDF/HTML as-is into the `hod-reports` bucket; no AI parsing. Writes gated by `can_manage_weekly_reports()`, not `is_manager()` — see Database section below. **Not** the same system as the auto-generated reports in the `weekly-reports` bucket. |
| `/price-requests.html` | admin, manager, rep_management | Category Managers request any price below the YTD avg selling price; "My requests" shows only their own. Linked from the rail's Tools group and the rep app's More tab (`cmOnly`). |
| `/admin/price-approvals.html` | admin (page) / **price approvers only** (data) | Head of Sales approves/discusses/rejects. Every admin passes the guard, but only `price_approvers` members (Scott) get data — Travis is an admin and must NOT approve. Rail link is `approverOnly`. |
| `/category-budget.html` | admin, manager, rep_management, rep (page) / **budget owners only** (data) | 2027 category budget. Shared by direct link only — not in the rail or the rep app. Each Category Manager sees and edits only their own categories; Scott (`is_price_approver()`) sees all owners plus the Summary / Rep targets / Monthly targets tabs and approves. All data via SECURITY DEFINER `budget27_*` RPCs (tables have RLS on and no client grants); owners linked by **profile id** in `budget27_cm`, categories in `budget27_cat_owner`. Snapshot is Jan–Sep 2026, rebuilt only by `budget27_refresh()` (approver) — rebuilding shifts every baseline. |
| `/specials.html`, `/specials-upload.html`, `/rep-weekly-plan.html`, `/field-intel.html` | varies | `rep-weekly-plan.html` is iframe-embedded and has no guard |

## Two parallel Supabase access patterns — check which one a page uses before editing

1. **Shared client** (`shared/supabase-client.js` + `auth-guard.js`): one `sb` client via `supabase.createClient()`, used through its fluent API (`sb.from(...)`, `sb.rpc(...)`, `sb.auth...`). Used by `login.html`, `pending.html`, `hub.html`, `admin/*.html`, `specials-upload.html`, and for auth on `index.html`.
2. **Raw fetch to PostgREST**: most other pages (all of `management/`, `index.html`'s own data calls, `rep-weekly-plan.html`, `specials.html`) declare their own `SUPABASE_URL`/key constants and call `fetch('${SB_URL}/rest/v1/<table>...')`. Constant names and even key *formats* differ per file — some use `sb_publishable_...`, others an older anon JWT.

`merch.html` is a hybrid worth understanding: it kept the raw-fetch idiom but renamed its helpers to `rest()` / `restRpc()`, which pull the **signed-in user's access token** from the shared client. So its requests arrive as role `authenticated`, not `anon`.

`grep` a page for `createClient(` vs an `SB_URL`/`H` fetch pattern before adding calls, and match what's there.

## Conventions and hard-won gotchas

1. **The client variable is `sb`, never `supabase`.** The CDN script creates a global named `supabase` (the library). A page-level `const sb` also collides with any local *function* named `sb` — that was a real bug in the merch app, and a duplicate declaration is a SyntaxError that blanks the whole page with no useful error.
2. **All paths are root-relative:** `/shared/auth-guard.js`, `/login.html`. Never `./`.
3. **`shared/` must NOT start with an underscore.** Jekyll excludes `_`-prefixed folders from the published site. `_staging/` keeps its underscore *on purpose*.
4. **`_staging/` is where un-migrated pages live** — physically out of the site root so they 404 rather than being merely unlinked. Moving a file back to root enables it.
5. **Watch for `const` collisions across `<script>` tags.** Everything shares one global scope. `rep-weekly-plan.html` had to rename its `SUPABASE_URL`/`SUPABASE_KEY` to `PLAN_SB_*` to coexist with the shared client.
6. **`revealPage()` must stay null-safe.** Head scripts run before `<body>` exists; the guard defers to `DOMContentLoaded`. Regressing this produces a blank page that looks like an auth failure.
7. **Beware name-based joins — still live.** `rep_dashboard_cache.salesperson` ↔ `reps.name`, `merchandiser_summary.merchandiser_name`, and the RPCs `get_merch_stores(p_name)` / `get_merch_store_perf(p_name, p_month)` all match on **name text**. A rename or typo breaks them silently, and a duplicate roster row orphans someone's data. Prefer ID joins for anything new.
8. **Legacy anon JWT keys remain in several files.** Both key types work today; consolidating is its own task, not a drive-by.
9. **DDL via `apply_migration`, not ad-hoc `execute_sql`.** After a migration error, verify against `pg_policies` / `pg_proc` directly — errors can mislead, and a migration may have applied despite reporting failure.
10. **Revoking `anon` needs to be explicit.** Supabase grants EXECUTE on public functions to `anon` and `authenticated` *directly*, so `revoke ... from public` does not remove it. Trigger functions like `handle_new_user` are a special case — Postgres refuses to call them directly (`0A000`), so an anon grant on those is unexploitable.
11. **Confirm destructive DB changes before executing.**
12. **Before writing a new RLS policy, check whether a narrower predicate like `is_manager()` is really what the feature needs — grep `pg_proc` for other `can_*`/`is_*` predicates first.** `is_manager()` (admin, manager only) is shared by `specials`, `org_chart` and `field_intel`. The HOD weekly-report writes use a separate, wider predicate, `can_manage_weekly_reports()` (admin, manager, management, rep_management) — added because the actual department heads mostly carry the `management` role, which `is_manager()` excludes. This has already bitten once: splitting the HOD uploads onto their own storage bucket recreated the new bucket's write policies with `is_manager()` (copied from a similar-looking policy elsewhere) instead of `can_manage_weekly_reports()`, silently narrowing storage-layer access back down for `management`/`rep_management` users while the *table* policies — untouched by that change — kept working. Same class of bug as gotcha 7, one layer down: two policies that are supposed to agree on who counts, quietly drifting apart.
13. **Escape at the sink; inline handlers take data, not strings.** Anything from the database (or the URL) that reaches `innerHTML`, an attribute or a Leaflet popup goes through an escape helper that handles `"` and `'` (`escH` / `esc` / `escapeHtml` / `escapeHtmlM` — each page keeps its own; the old `textContent`-trick versions left quotes alone and were unsafe in attributes). A URL going into `href`/`src` must be *restricted* (storage prefix or `https://`), not just escaped — `javascript:` survives escaping. Never build `onclick="f('${value}')"`: `encodeURIComponent` leaves `' ( ) ! * ~` alone. Put the value in `data-*` and read `this.dataset`, or use `encQ()` and decode on the other side. Several tables are still writable with the public key, so treat their text as hostile.
14. **PostgREST paging: the server returns at most 1000 rows per request, whatever `limit`/`Range` you send.** A page size above 1000 makes a "short page means last page" loop stop after page one — that silently truncated the KAM and category dashboards and the merch visit log. Page in 1000s with a unique `order=` tiebreaker (`id`). Build `in.(…)` lists with `pgIn()` (quote + URL-encode each value); never join raw names into a filter.
15. **Never fall back to the anon key when there is no session** (`merch.html`, `planograms.html` and the price dashboard used to). Throw, and redirect to login when online. `merch.html` deliberately does not redirect while offline so its IndexedDB visit queue keeps working. A failed *load* must also never look like an empty record: the CM/KAM report once upserted a blank month over real data after one transient error.

## Database

### Core identity

- **`profiles`** — `id` (→ `auth.users.id`), `full_name`, `role`, `active`, `salesperson_id`, `rep_id`. RLS: users read **only their own row**; there is **no client write path at all**. Anything an admin needs to read or change goes through a `SECURITY DEFINER` RPC.
- **`reps`** — the unified staff roster for *everyone*, not just reps: `id`, `name`, `salesperson_id` (unique, null for non-reps), `email`, `phone`, `area`, `role`, `active`, `initials`, `team_lead_id` (self-FK), `legacy_merch_id`, `pin`. Roughly 22 reps, 47 merchandisers, 4 team leaders, 4 managers.
  - **`reps` currently has RLS DISABLED** — the whole roster, including phone and email, is readable by anyone with the anon key. Known exposure, not yet addressed. New admin code should go through an RPC so it keeps working when this is closed.
  - `profiles.rep_id` → `reps(id)` is the canonical login↔roster link. It has a **partial unique index** (`WHERE rep_id IS NOT NULL`), so one roster row can back only one login.
  - `pin` is vestigial from retired PIN auth. Still `NOT NULL DEFAULT '0000'`, still displayed in the admin team list. Don't assume it's dead.
  - A rename to `staff` is deferred deliberately: 16 Postgres functions and every `/rest/v1/reps` call would have to change in the same deploy.
- **`admin_emails`** — the admin allow-list. RLS on, no policies.
- **`merch_app_users`** — superseded by `reps`, zero dependents, kept as a rollback snapshot. **Read-only. Do not write to it.**

### Admin RPCs (all `SECURITY DEFINER`, all re-check `is_dfl_admin()`)

- `is_dfl_admin()` — caller is an active admin
- `list_pending_signups()` — pending profiles + phone (read from `auth.users`, since `profiles` has no phone column)
- `list_linkable_reps()` — active roster rows not already linked, excluding `admin`/`pending`
- `list_staff_form_options()` — team leads and in-use areas for the create form
- `find_similar_reps(name)` — duplicate guard, `pg_trgm`; searches **all** roster rows including inactive and already-linked
- `approve_pending_user(user_id, rep_id)` — link an existing roster row
- `approve_and_create_staff(user_id, name, role, area, team_lead_id, salesperson_id)` — create a roster row and approve, in one transaction
- `set_pending_name(name)` — the only thing a pending user may write; touches `full_name` only, on their own row, only while `role='pending'`

**The role is always derived from the roster row, never sent by the client**, so `profiles.role` and `reps.role` cannot disagree — and neither approval path can mint an `admin`.

### Other tables in use

- **Rep app caches**: `rep_dashboard_cache`, `rep_customer_cache`, `rep_order_status_cache`, `rep_orders_cache`, `precall_cache`, `precall_budget_cache`, `budget_2026`, `key_skus`
- **Weekly plan**: `weekly_plans`
- **Category intel**: `cat_summary_cache`, `cat_rep_cache`, `cat_cust_cache`, `cat_cust_sku_cache`, `cat_sku_cache`, `cat_sku_cust_cache`, `cat_sku_area_cache`, `cat_sku_not_yet_cache`, `working_days_calendar`
- **Key accounts**: `kam_cust_cache`
- **Merch**: `merchandiser_summary`, `merchandiser_map`, `full_year_dashboard`, `merch_store_dashboard`, `store_targets_actual`, `monthly_actuals`, `merch_visit_log`, `merch_stock_reports`, `merch_stock_counts`, `merchandiser_evaluations`
- **Other**: `rep_followups`, `weekly_reports`, `weekly_report_submissions`, `stock_snapshots`, `specials`, `field_notes`, `rep_visit_log`, `location_test_pings`
- **Storage buckets**: `Assets` (public), `weekly-reports` (auto-generated sales reports — unrelated to the table above despite the name, see below), `hod-reports` (HOD upload tool, backs `weekly_reports`/`weekly_report_submissions`), `shelf-photos`

**Territory cover: `rep_cover`** (`cover_rep_id` → `covered_rep_id`, both `reps.id`; `starts_on`/`ends_on`, null end = open-ended). While a row is active, the cover person opens `/index.html` and sees the covered rep's accounts, targets and customer drilldown under a "Covering for …" banner — loaded as their base view if they have no numbers of their own, or offered as a "View X's accounts" button if they do. `merch.html` shows a team leader a link into it. Read only via `get_my_rep_cover()` (SECURITY DEFINER, keyed on `auth.uid()` → `profiles.rep_id`); the table has no client grants, so add or end a cover in SQL. `team_leader`/`tl_merch` are in `DFL_PAGE_ROLES` for `/index.html`, `/stock.html` and `/deal-sheet.html` for this reason. First row: Orian Bernard covering Sheldon Brown from 2026-10-01. Set `ends_on` when Sheldon is back.

**`rep_customer_cache` is the rep's whole book, not just this month** (since 2026-11-25): every customer with sales or a budget this month, plus any budgeted to the rep in 2026 or invoiced by them in the last 12 months, at $0 for the month. `last_order_date` is the rep's last invoice to that customer (12-month window), not the last one this month. Anything summing MTD figures is unaffected; anything that treated "has a row" as "active this month" is not — `budget27_refresh`'s owner fallback (`rr`) was narrowed back to rows with activity or budget this month for that reason.

**Order cadence in the rep app follows real orders, not top-ups** (since 2026-11-25): `refresh_precall_cadence()` (cron `refresh-precall-cadence`, after the 06:00–06:50 UTC `precall-cache-batch*` jobs and 3× during the day) overwrites `precall_cache.avg_freq_days` with the hubs' rule — a day is a real order when its invoiced value ≥ half the store's 75th-percentile order day (last 120 days); cycle = median of the last 12 real-order gaps, min 2 — and sets `last_real_order_date`. Customers with < 3 real gaps keep the batch's plain average and a null `last_real_order_date`. "Next due" in `index.html` and `rep-weekly-plan.html` = last real order + cycle, weekend → Monday; "Last order" still shows the actual last delivery. The batch jobs rewrite `avg_freq_days` each morning, so don't read it between 06:00 and 07:05 UTC expecting the realistic value.

**Co-team-leaders: `tl_co_leads`** (2026-11-19, `_staging/sql/2026-11-19_co_team_leaders.sql`) — (`co_tl_rep_id`, `tl_rep_id`), RLS on, no client grants; add/remove a co-TL in SQL. A co-TL gets full TL access over the other TL's team without taking it over: BAs keep their `team_lead_id`. Every TL scope check goes through `tl_led_ids(me)` (me + every TL I co-lead; internal) — a person is on my team when `team_lead_id = any(tl_led_ids(me))` and is not me. Used by `dw_scope_ids`/`get_days_worked`, `get_tl_kpi`, `training_log`, `merch_team_route_requests`/`merch_decide_route_request`, `merch_reassign_store`, `my_evaluations_to_sign`/`sign_evaluation`, `_visit_correction_is_approver`; `merch.html` gets the ids from `get_tl_led_ids(p_rep)` via `tlLedIds()`. **New TL-scoped code must use `tl_led_ids`, not `team_lead_id = me`.** **Access only — pay unchanged:** `calc_tl_incentive` gives a co-TL no TL row and keeps them in their own TL's pool, and `sync_relief_roster_full_time` keeps a `tl_merch` co-TL's full-time BA roster row (so Days Worked tracks them as a BA). **Access levels** (`tl_co_leads.access`, `_staging/sql/2026-11-19_co_tl_view_only.sql`): `full` acts as a second TL; `view` sees everything but acts on nothing. Reads use `tl_led_ids`, writes use `tl_write_ids` (full only) — `merch_decide_route_request`, `merch_reassign_store`, `sign_evaluation`/`my_evaluations_to_sign`, `_visit_correction_is_approver` (`_visit_correction_can_see` still uses led ids) and `submit_tl_payroll` (via `_dw_scope(..., tl_write_ids(me))`). Client gets both lists from `get_tl_scope()`; `tlCanActOn()` / `tlTeamViewOnly()` in `merch.html` swap buttons for a "View only" note. **Leave approval is client-side only** for view-only (any active staff can UPDATE `leave_requests` — pre-existing). Evaluating a BA and store audits stay open to every TL, as before. First row: Jomo Thompson (now `tl_merch`) is **view-only** on Coliesha Smith's team, South West (Westmoreland), ahead of a Dec 1 2026 handover where he becomes the team's TL and Coliesha moves to a TL role in Mandeville — at handover move the BAs' `team_lead_id` to Jomo and delete the co-lead row (then he's an ordinary `tl_merch`: TL incentive starts, the full-time BA roster row goes inactive).

**Manager who leads a team** (2026-11-30, `_staging/sql/2026-11-30_manager_leads_team.sql`) — a `manager`/`admin` whose own `reps.id` is some BAs' `team_lead_id` acts as their TL. `acts_as_tl(role, rep)` (internal) = TL role, or admin/manager with active reports; it opens `submit_tl_payroll`, `my_evaluations_to_sign`/`sign_evaluation` and `get_days_worked(p_as_rep => own id)` — each still scoped to `tl_write_ids(me)`, so only their own team. In `merch.html` the admin TL list gets a "My team" card on top → `leadMyTeam()`: the TL screen as themselves (`cu.leadingTeam`, not `viewingAs`, not read-only; TL incentive card hidden). Pay: no TL incentive for a manager-led team (`calc_tl_incentive` pays TL roles only). First case: **Elizabeth (Beth) Decasseres leads North East** — Christina Lindo moved from `tl_merch` to `merchandiser` (BA only) and she plus Chad Wayne Reid, Dayna Henry, Diana Dyer, Latoya Gray, Ravaughn Willocks and Richard Wheeler have `team_lead_id` = Beth. To reverse: Christina back to `tl_merch` (reps + profiles) and the six BAs' `team_lead_id` back to her.

**Rep targets come from `budget_2026.salesperson`, rep actuals from `invoiced_items.salesperson`** (stamped per invoice by Acumatica at the time of sale). So reassigning a customer in Acumatica moves future sales but leaves existing invoices, and the targets, where they were. Moving a target means editing `budget_2026` directly.

**`budget_2026` has a manual edit that a reload would undo — warn the user before any re-sync or bulk rewrite of it.** On 2026-10-03, with Scott's approval, the Oct–Dec budget lines for 20 chain stores moved from Kawayne Evans, Garreth Brown, Antonio Williams, Petronia Tinglin and Everton Green to `Andrea Skelton` (a `manager`, so she doesn't appear on the rep dashboard — intended). The full customer-ID list is in the table's `COMMENT` (`select obj_description('public.budget_2026'::regclass)`). Hi-Lo Basix (`C000001908`) deliberately stayed with Garreth. The table is loaded from outside this repo (last `synced_at` 2026-09-01) — if it's reloaded from the original budget file, re-apply the reassignment afterwards.

**Merch targets follow `budget_2026`.** `refresh_store_targets()` (cron `refresh-store-targets`, :14/:44, just before `daily-merch-summary`) rewrites `store_targets_actual` from the current month onwards: `source='budget_2026_system'` rows get the live budget; `%150k%` sources get `greatest(budget, rule_amount)`; any other source is a fixed merch-only rule and keeps `rule_amount`. Closed months are never touched. To change a store's merch-only rule, edit `rule_amount`/`source`, not `target_amount` — the next refresh overwrites that. `monthly_actuals` floors each store-month at 0; the rep app floors per-customer figures to match but keeps the rep MTD headline as true net.

**Merch payroll: `get_merch_payroll(p_period)`** returns one row per person (Brand Ambassador commission + TL incentive + Dwayne's J$500/relief-visit incentive → `total_payable`), so a TL who also merchandises appears once. It backs the HR Payroll tab in `management/merch-dashboard.html` and the edge function `send-merch-payroll-email` (source in `_staging/edge-functions/`), which cron `send-merch-payroll-email` (`0 13 1 * *`, 8am Jamaica on the 1st) uses to email last month's roll to paula@ and travis@ as "Merch Commission and TL Incentive". It recomputes that month's `merchandiser_summary` first, because `daily-merch-summary` only ever recalculates the current month. Auth is the vault secret `merch_payroll_cron_token` in an `x-cron-token` header. Callable only by `is_manager()` or the service role. Names not on the active roster (including the `Unassigned` placeholder) show up under "needs review" and are left out of the total. **TL and relief incentives have exactly one calculator each (as of 2026-10-05):** `calc_tl_incentive(p_period)` and `calc_relief_incentive(p_period)` — internal, not client-callable, no auth check. `get_merch_payroll()` pays from them; `get_tl_incentive(p_period, p_tl_rep_id)` (managers: all TLs; anyone else: their own row via `profiles.rep_id`, others refused) feeds `merch.html`'s TL card and the dashboard's TL tab (per-BA and per-store breakdown included); `get_relief_incentive(p_period)` feeds Dwayne's relief card. **Payroll roster per period (2026-11-30, `_staging/sql/2026-11-30_payroll_roster_overrides.sql`):** `calc_tl_incentive` and `get_merch_payroll` read `roster_for_period(p_period)` — the live roster with that period's `payroll_roster_overrides` rows (role, team_lead_id) applied, plus `payroll_co_lead_overrides` added to the co-TL set — not `reps` directly. No rows for a period = the live roster, as before. Use it whenever a team changes after a month ends but before its payroll is pulled: pin the old teams for that month and every screen, the email and a later manual pull pay it as it was, without touching the live roster. First rows: **202611** keeps Christina Lindo as North East TL and Coliesha Smith as Westmoreland TL (Jomo as her co-TL), since both teams changed on 30 Nov / 1 Dec. Change TL/relief rules or rates only in those two `calc_*` functions — the `TL_RATE_*` constants left in `merch-dashboard.html` are label text. BA commission tiers still live in `calculate_merchandiser_summary()` plus `storeCommission()` in `merch-dashboard.html`, **and** `calc_merch_store_commission(p_period)` (2026-12-01, `_staging/sql/2026-12-01_merch_store_commission_breakdown.sql`) — the per-store lines behind the BA's tap-to-expand breakdown under "Commission earned so far" in `merch.html` (`get_my_store_commission(p_period, p_name)`: own lines; `p_name` for `is_manager()` view-as or a TL's own team via `tl_led_ids`). Change the tiers in all three, or point the summary at `calc_merch_store_commission()`. **This month / last month:** the BA commission card and the TL screen (team stats, BA cards, TL incentive, own commission — one switch, `loadTLPeriod()`) flip between `_curPeriod` and `_prevPeriod`, by the switch or by swiping (right = last month, left = this month; `attachMonthSwipe()`). Store lines come from `merch_store_commission_lines`, a snapshot written by a statement trigger on `merchandiser_summary` every time `calculate_merchandiser_summary()` runs, so they always add up to the paid figure; only a period with no snapshot (202611) falls back to the live calc, and the breakdown then notes any difference from what was paid. The TL incentive lines are still live (`calc_tl_incentive`). The old `calculate-commissions` edge function (TL 200/500, flat 0.25%) is legacy and unused.

**Team leader KPIs: `get_tl_kpi(p_tl_rep_id, p_date)`** (2026-10-20, `_staging/sql/2026-10-20_tl_audit_kpi.sql`) — Win the Week = 10+ *different* stores audited Mon–Sun (Jamaica time); Win the Quarter = 10 × weeks in the quarter in total (a week belongs to the quarter its Monday falls in, so Q4 2026 = 13 weeks = 130) **and** a supervisor evaluation of every active BA whose `team_lead_id` is the TL. Managers see every TL; anyone else only their own (via `profiles.rep_id`). Drawn by the TL card in `merch.html` (`loadTLKpi()`) and the Store Audits tab in `management/merch-dashboard.html`. Counting is by ID: `merch_store_audits.tl_rep_id` / `merchandiser_rep_id` and `merchandiser_evaluations.reviewer_rep_id` / `employee_rep_id` are stamped by BEFORE INSERT triggers (`stamp_store_audit`, `stamp_evaluation`) — the auditor/reviewer from `auth.uid()`, the BA/employee from the id the client sends or else an exact name match. TLs can audit any active store (`merch_search_stores`), and BAs see audits of their stores on their home screen (`loadMyAudits()`). Change the 10/week target only in `get_tl_kpi`.
**Store audit photos** (2026-10-21, `_staging/sql/2026-10-21_audit_photos.sql`) — each of the 6 audit sections takes up to 3 optional photos (📷 camera or 🖼️ gallery), uploaded to the public `audit-photos` bucket as they're added and saved as `merch_store_audits.criterion_photos` jsonb `{criterion_id: [url,…]}`. The draft keeps uploaded URLs; Submit waits while any upload is in flight. Shown on the BA's audit card, the dashboard's Store Audits detail and `/hr-audits.html` (via `get_hr_store_audits().photos`) — all three render only our own public storage URLs. Delete policy is owner-only, for the × on a just-added photo.
**Store audit edits and N/A** (2026-10-21, `_staging/sql/2026-10-21_audit_edit_na.sql`) — admins/managers (`is_manager()`, UPDATE policy "manager update audits") can edit any audit from the merch admin screen's "Recent store audits" list (`loadAdminAudits()` → `openAuditForEdit()`, same form with the store picker hidden; PATCH with return=representation so an RLS refusal isn't silent). Trigger `protect_store_audit_edit` keeps id, store, auditor, BA, audit_date and created_at fixed and stamps `edited_at` / `edited_by`. Editing never touches the new-audit localStorage draft, and removing a photo while editing only unlinks it (storage delete is owner-only). Criteria with `allowNA:true` in `AUDIT_CRITERIA` (POS) get an N/A button: score left null (so it drops out of the average) and the id goes in `not_applicable text[]`.

Most `*_cache` / `*_summary` tables are precomputed. If a dashboard looks wrong, check whether the cache is stale before assuming the query is broken.

### HOD weekly reports vs. the auto-generated weekly-report pipeline — two unrelated systems, same word

- **`weekly_reports` / `weekly_report_submissions`** back the department-head (HOD) report tool: `/weekly-reports.html` (tabbed shell), `/report-upload.html`, `/report-viewer.html`. Departments upload their own PDF/HTML report as-is, once per department per week — no AI parsing or summarizing. (An earlier version briefly ran uploads through the Anthropic API via an edge function, `compile-weekly-report`; that function and its approach are both gone.) Files live in the **`hod-reports`** bucket: public read, writes gated by `can_manage_weekly_reports()`.
- **The `weekly-reports` bucket is a different, unrelated system.** Cron jobs `generate-weekly-hod-report` (Mondays) and `generate-month-end-report` (1st of the month) call edge functions of the same name, which read the `*_cache` analytics tables (`morning_brief_cache`, `cat_summary_cache`, `kam_cust_cache`, `backorder_weekly_log`, `sales_orders`, …) and write auto-generated HTML sales reports (`latest.html`, `{YYYYMM}/{date}-weekly-report.html`, `month-end/...`). `view-weekly-report` re-serves those files with a correct `Content-Type` for sharing outside the browser — Storage forces `text/plain` on publicly-served `.html` otherwise, an anti-XSS measure that isn't overridable per-file. Something external (an "EA Command Centre" referenced in that function's comments, likely Scott Chambers' own tool) polls `latest.html`. **Don't delete or repoint anything in `weekly-reports` without checking who's consuming it** — the two systems only ever coincidentally shared a bucket name, until the HOD tool was moved onto its own bucket on 2026-09-08.
- **`can_manage_weekly_reports()`** (admin, manager, management, rep_management) gates every HOD-report write — both tables and the `hod-reports` bucket. It exists because `is_manager()` (admin, manager only) excludes `management`/`rep_management`, the roles most real department heads carry. See gotcha 12 for how these two predicates have already drifted apart once.

### Price change requests

- **`price_change_requests`** — RLS: select own rows or `is_price_approver()`; insert only when `can_request_price()` (admin, manager, rep_management — keep in step with `DFL_PAGE_ROLES['/price-requests.html']`). No update/delete policies; decisions only via `decide_price_request(p_id, p_status, p_note)`. A `BEFORE INSERT` trigger forces `requested_by`/`requester_name` from the session and `status='pending'`.
- **`price_approvers`** — who may decide (Scott). RLS on, no policies. Add a row to grant approval; do not gate on the `admin` role.
- **`price_request_sku_cache`** — YTD (Jan 1 → end of last full month) avg price/cost/units per SKU, rebuilt by `refresh_price_request_sku_cache()` via cron `refresh-price-request-skus` (07:30 UTC). >1,000 rows, so the page pages through it. The same function also rebuilds **`price_request_customer_cache`** (customers invoiced YTD, for the customer search). `price_request_customer_sku(customer_id, sku)` returns that customer's YTD avg price and units/month for one SKU (gated like the caches); the form uses it to prefill "Units a month today" and the customer's own price. Requests store `customer_id` when picked from the list.
- **Edge function `price-request-email`** — `kind:'new'` emails approvers (requester-only, once, `notified_at`); `kind:'decision'` emails the requester (approver-only, once per decision, `decision_notified_at`). Uses the Resend key from `get_secret('resend_api_key')`.

### RLS note for merch tables

`merch_visit_log`, `merch_stock_reports`, `merch_stock_counts`, `merchandiser_summary`, `merchandiser_map`, `store_targets_actual` and the `shelf-photos` bucket each carry **both** an `anon` policy (for the older raw-fetch dashboards) and an `authenticated` policy (for `merch.html`). Both are permissive (`USING true`) — they mirror the pre-existing posture rather than tightening it. Don't delete the `anon` ones; `management/` still depends on them.

`shelf-photos` has **no DELETE policy for any role**, so the merch app's "remove photo" silently fails and orphans the object. Pre-existing; fixing it properly needs ownership scoping.

**`merchandiser_evaluations` is locked down (2026-10-14, `lock_down_merchandiser_evaluations`).** It used to have four `public` USING-true policies — anyone with the anon key could read, edit or delete any evaluation (the legacy standalone *Merchandiser Performance Review* dashboard, outside this repo, did all three). Now: **read** = `is_manager() or is_hr()` (`management/merch-dashboard.html` reads it through `sb`, not its anon `supa()` helper); **insert** = `can_submit_evaluation()` (active team_leader/tl_merch/manager/admin — keep in step with `DFL_PAGE_ROLES['/merch-eval.html']`), and the insert can't set the `hr_*` columns; **no client update/delete** — HR's filed marker goes through `hr_mark_evaluation()`. `merch-eval.html` inserts without reading back, which is why a TL can submit but not read. The `evaluation-scans` bucket keeps public read only; anonymous upload/overwrite/delete were dropped. The legacy standalone dashboard no longer works against this table, by design.

## Auth is now uniform — one guard, one table

Every guarded page uses `shared/auth-guard.js` and takes its allow-list from `DFL_PAGE_ROLES` in `shared/routes.js`. There are no per-section auth mechanisms left.

- **`management/**`** — `manager`, `admin`. The old `MGMT_PASSWORD` hardcoded plaintext gate is gone, along with the gap it left: `management/index.html` still loads each dashboard in an iframe tab panel, but **all eight of those files now carry the guard themselves**, so they're protected when opened directly too. The guard no-ops when framed, so embedding still works.
- **`admin/**`** — `admin`, except `admin/events.html` which is `manager`+`admin` (see Pages table).
- **`login.html`** loads `routes.js` only, never the guard — guarding the sign-in page would be circular.
- Genuinely unguarded, on purpose: `rep-weekly-plan.html` (iframe-embedded only) and `field-intel.html` (deliberately standalone).

**Don't add a new auth mechanism.** If a page needs different access, add it to `DFL_PAGE_ROLES`.

## No shared UI components

`shared/` holds JS only, **no CSS files**. Most of it is plumbing (`supabase-client.js`, `routes.js`, `auth-guard.js`) or pure logic (`deals.js`). The UI modules — `side-nav.js`, `section-switcher.js`, `hub-button.js`, `user-menu.js`, `order-builder.js`, `stock-prices.js` — inject their own prefixed styles. Beyond those, the navy/blue palette, nav bar markup and mobile hamburger are copy-pasted independently into most pages with inconsistent exact values — the rep app is `--navy #0D1B3E` with Montserrat/Open Sans, the merch app `#1B2B5E` with a system stack, the portal pages `#0f2044` with Inter. Changing shared-looking UI means repeating the edit per page.

`shared/section-switcher.js` is the one exception and shows the pattern for future shared widgets: it renders the admin/manager Sales↔Merch control into every `[data-dfl-switcher]` mount, and sets **every** visual property explicitly — no `var()` lookups, no webfont dependency — precisely so it renders identically in two apps with different design tokens.

## `_staging/` is mixed — check which kind of file before touching it

- `*_legacy.html` (`index_legacy.html`, `rep-weekly-plan-form_legacy.html`, `specials-upload_legacy.html`) are superseded predecessors, reference only. `index_legacy.html` was the old portal homepage and is the ancestor of `hub.html`.
- The rest (`assets.html`, `dashboards.html`, `dfl-sales-dashboard.html`, `dfl-worldcup.html`, `dispatch-portal.html`, `forms.html`) are not-yet-deployed drafts. `hub.html` renders cards for four of them as disabled "Coming soon" tiles; to ship one, move the file to the repo root and turn its tile back into a link.

## Experimental / retired pages (in `_staging/`)

`driver-broadcast.html` and `live-map-viewer.html` (moved to `_staging/` on 2026-10-07, so they no longer deploy; `merch_index.html` went the same way as `_staging/merch_index_legacy.html`) are feasibility tests, not wired into any nav, using anonymous clients (`persistSession:false`) against `location_test_pings` — plain inserts plus `postgres_changes` Realtime (not Supabase's broadcast feature, despite the filename), rendered with Leaflet. Treat as throwaway unless told otherwise.

## Key constants

```
Site                https://dflhq.com
Supabase URL        https://hzagwndglwhcepsirafi.supabase.co
Supabase project    hzagwndglwhcepsirafi
Publishable key     sb_publishable_5rAinfDT1K9kwEQnqYwlOA_-C5tk_6h
OAuth redirect      https://dflhq.com/login.html
Storage bucket      Assets (subfolders: specials/, brand/)
Logo (white)  https://hzagwndglwhcepsirafi.supabase.co/storage/v1/object/public/Assets/DFL%20Logo%20Blue_White.png
Logo (dark)   https://hzagwndglwhcepsirafi.supabase.co/storage/v1/object/public/Assets/DFL%20Logo%20Blue_Black.png
```

### Brand (portal pages)

```
Primary navy    #0f2044      Accent blue     #2563eb
Secondary navy  #1a3260      Accent bg       #eff6ff
Background      #f0f4f8      Gold (admin)    #fbbf24
Surface         #ffffff      Text            #1e293b
                             Muted text      #64748b
Font: Inter
```

The rep and merch apps use their own palettes and fonts intentionally. Unifying design tokens across all three front ends is an open team decision.

## Deployment

`main` is the published branch; pushing to it deploys to `dflhq.com`. **`main` is protected and requires a pull request** — direct pushes are rejected. Day-to-day work goes on `dev`.

`_config.yml` exists only to keep `CLAUDE.md` and the handoff brief out of the built site. Jekyll's `exclude` **replaces** its default list rather than extending it, which is why the defaults are restated there.

## Known issues / deferred (don't action without asking)

- **`reps` has RLS disabled** — whole roster readable with the anon key.
- **Resend has no verified domain.** Emails send from `onboarding@resend.dev`, which Resend only delivers to the account owner (travis@dflimporters.com) — confirmed 2026-09-28 with a 403. Leave emails to HR were retired in favour of `/hr-leave.html` (2026-10-09); `price-request-email` still doesn't reach their recipients until `dflimporters.com` is verified in Resend and the `from` addresses are switched to that domain.
- **`shelf-photos` has no DELETE policy** — "remove photo" fails silently.
- **Name-keyed joins and RPCs** (gotcha 7) — the largest remaining source of silent breakage.
- **A newly created merchandiser has no stores.** Assignments live in `merchandiser_map` / `store_targets_actual`, keyed by name; creating a roster row grants access but leaves the app empty until those are added.
- **The AI voice-note summariser in `merch.html` is a disabled stub.** It called `api.anthropic.com` from the browser with no key. Re-enabling needs a Supabase Edge Function to hold the key server-side; plain Web Speech voice-to-text still works.
- **Service worker registration is commented out in `merch.html`** (`sw-merch.js` was never brought into the repo). Root `sw.js` is network-first and never populates its cache, so it is effectively a passthrough.
- **`REP_ZONES` / `REP_STORES`** in `rep-weekly-plan.html` are large hardcoded name-keyed JS objects, now stale. Fixing needs a real data model plus current territory assignments.
- **The weekly-plan rep dropdown** is fetched live from `reps`, but any logged-in user can still submit as any rep.
- **`field_notes`** has Acumatica sync columns, 0 rows, no owner. Candidate for deletion after confirmation.
- **`reps.pin`, described in earlier docs as vestigial, no longer exists** — the column was dropped at some point after that note was written. Don't assume other "vestigial but still there" notes here are still accurate either; verify against `information_schema.columns` before relying on one.
- **Legacy anon JWTs** in several files (gotcha 8).
- **The 9am "haven't logged in" SMS nudge is built but not yet live.** Edge function `send-daily-checkin-sms` + cron `daily-checkin-sms-nudge` (`0 14 * * *` UTC = 9am Jamaica) are deployed and scheduled, gated on three Supabase secrets that don't exist yet: `twilio_account_sid`, `twilio_auth_token`, `twilio_from_number`. Without them the function fails soft (200, `skipped:true`) and does nothing — safe to leave scheduled. "Haven't logged in" = no `merch_visit_log` row for today, resolved via `get_daily_checkin_targets()` (covers `merchandiser`/`tl_merch`/`team_leader`, not `relief_merchandiser`) since `reps.phone` is sparse — most field staff's real number only lives on `auth.users.phone`, which that RPC falls back to.

**Training course** — `/training/course.html` (guarded; merch field roles, TLs, manager, admin) is the merch/TL app workbook as a course. Content lives in `/training/course-data.js` (`DFL_COURSE`: tracks `ba` = merchandiser/relief, `tl` = team_leader/tl_merch, which includes the BA modules; each module = lesson sections + a knowledge check). Every question must be answered correctly before **Mark complete** unlocks (`training_mark_complete` re-checks score = total). Completions in `training_completions` (one row per person per module, first completion kept; RLS on, no client grants) via `training_mark_complete` / `training_my_progress` / `training_log` (admin/manager: everyone; TLs: their team + themselves). **Never rename a module key** — completions are stored by key. Linked from the BA home and TL screen (tiles show "x of y modules complete" via `loadTrainingProgress()` in `merch.html`) and the "🎓 Training" tab of `management/merch-dashboard.html` (iframe of `?view=log`; the page loads its own profile when framed). "Print workbook" prints the whole track with the questions as a worksheet and a TL sign-off line. SQL: `_staging/sql/2026-11-11_training_course.sql`.

**"What's new" popup** — `shared/whats-new.js`, loaded by `/index.html` and `/merch.html` (app picked from `window.DFL_SECTION`). To announce a change, add an entry to the top of `DFL_UPDATES` in that file (`id` never reused, `date`, `apps: ['sales'|'merch']`, optional `roles`, `title`, `items`). No `roles` = everyone in that app (in merch that includes TLs); `roles: ['tl']` = team_leader + tl_merch, `['ba']` = BAs/relief (both groups include manager/admin). Seen ids are kept per device in localStorage `dfl_whats_new_seen`; a first visit on a device only shows the last 14 days. No-ops when framed.

**Supplier portal** (2026-11-23, `_staging/sql/2026-11-23_supplier_portal.sql`) — `/supplier/index.html` replaces the monthly stock & sales report suppliers ask for; first supplier ANSA McAL (Clean & White bleach, `suppliers.id = 'ansamcal'`). **Outside logins:** role `supplier` (listed-only in `routes.js`, home `/supplier/index.html`), provisioned by `handle_new_user()` step 2b from `supplier_users` (email → supplier) — after the admin list and staff roster, so a DFL email can never become a supplier, and `supplier_user_add` refuses DFL emails. They sign in on `/login.html?supplier=1` (or the "Supplier partner?" link) with an emailed OTP (`signInWithOtp({email})` / `verifyOtp type:'email'`); the email also carries a magic link back to `/login.html`. Whether the email shows a typed code depends on the Supabase Magic Link template containing `{{ .Token }}`. **Data:** one SECURITY DEFINER call, `supplier_dashboard(p_supplier)` — `supplier_resolve()` takes the supplier from the login for role `supplier` (argument ignored) and from `?s=` for staff (`supplier_staff_viewer()`: admin, manager, management, rep_management — keep in step with `DFL_PAGE_ROLES`). Returns items, monthly sales by SKU/channel (customer class)/area, outlets, like-for-like MTD comparisons (`sales_mtd_prior`), 180 days of `stock_snapshots`, deliveries detected from stock (on-hand rise + that day's sales ≥ 250 cases) and the shipment log. Never returns cost, margin or customer/rep names. **`supplier_items.rollup_to` / `units_per_case`:** by-the-bottle "MOQ" codes are invoiced per unit, not per case, so they roll into their case SKU (quantity ÷ units per case) — add the same for any new supplier's unit codes or totals inflate. **Shipments:** `supplier_shipments` + `_lines`, kept by staff in the page (`supplier_shipment_save/_delete`, `supplier_staff_editor()`: admin, manager, rep_management); Acumatica purchase receipts are not synced yet. Logins managed on the page's Access tab (`supplier_users_list/_user_add/_user_remove`; remove also deactivates the profile). All five tables: RLS on, no client grants. New supplier = a `suppliers` row + its `supplier_items` (+ rollups) + logins.
