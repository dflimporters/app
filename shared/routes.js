// ============================================================
// DFL Staff Portal — Routes
// ============================================================
// THE single source of truth for "who is allowed where" and "where does each
// role belong". Pure data and pure functions — no side effects, no network, no
// DOM. Safe to load on any page, guarded or not.
//
// ------------------------------------------------------------
// WHY THIS FILE EXISTS
// ------------------------------------------------------------
// This knowledge used to live in FOUR places at once:
//
//   1. window.PAGE_ALLOWED_ROLES, declared separately on every page
//   2. a page-roles table inside auth-guard.js
//   3. a `roles:` list on every nav item in side-nav.js
//   4. a role -> landing map duplicated in login.html
//
// They drifted, and the drift caused a real outage: login.html's copy sent
// `warehouse` to /index.html, a page that rejects `warehouse`. The guard
// bounced them back, login sent them again, and the two ping-ponged forever
// behind a blank screen. Every merchandiser and team leader hit the same thing
// via the bare domain, because dflhq.com serves index.html.
//
// One table now. If a page's access rules change, they change HERE, once, and
// the guard, the sign-in redirect and the nav all follow automatically.
//
// ------------------------------------------------------------
// HOW TO USE IT
// ------------------------------------------------------------
// Load it BEFORE auth-guard.js and/or side-nav.js:
//
//     <script src="/shared/routes.js"></script>
//     <script src="/shared/auth-guard.js"></script>
//
// Pages do NOT declare their own allow-list any more. To change who can open a
// page, edit DFL_PAGE_ROLES below.
// ============================================================

// Every role the portal knows about. `pending` is the pre-approval holding
// state; the rest come from reps.role.
const DFL_ROLES = [
  'rep', 'merchandiser', 'team_leader', 'tl_merch', 'manager', 'admin', 'warehouse', 'pending',
  'relief_merchandiser', 'management', 'rep_management', 'hr', 'fleet', 'sales_support', 'supplier',
  'ask_user'
];

// Roles that may open ONLY the pages that explicitly list them. For everyone
// else an unlisted page is open (see DFL_PAGE_ROLES); for these it's closed.
// `hr` (Monique) is meant to see the HR Leave portal and nothing else.
// `fleet` (Ordette Hamilton) sees the Fleet page and nothing else.
// `sales_support` (Alecia, Jenelle, Althia) sees the Sales Support Hub and nothing else.
// `supplier` is an outside company login (supplier_users) — it must never fall
// through to an unlisted staff page, so it is listed-only too.
// `ask_user` (Stephen Decasseres, Dec 2026) sees Ask DFL and nothing else.
const DFL_LISTED_ONLY_ROLES = ['hr', 'fleet', 'sales_support', 'supplier', 'ask_user'];

// ------------------------------------------------------------
// Where each role belongs when it has nowhere more specific to be.
// Used for post-sign-in landing, the clickable logo, and as the destination
// when the guard turns someone away.
// ------------------------------------------------------------
// INVARIANT: every value here MUST accept its own key in DFL_PAGE_ROLES below.
// If a role's home rejects that role, you get an infinite redirect loop. That
// is not hypothetical — it is exactly the bug this file was created to kill.
// There's a self-check at the bottom that shouts in the console if it breaks.
const DFL_HOME_BY_ROLE = {
  rep:          '/index.html',
  merchandiser: '/merch.html',
  team_leader:  '/merch.html',
  tl_merch:     '/merch.html',
  manager:      '/hub.html',
  admin:        '/hub.html',
  warehouse:    '/warehouse.html',
  pending:      '/pending.html',
  relief_merchandiser: '/merch.html',
  management:   '/morning-brief.html',
  rep_management: '/index.html',
  hr:           '/hr/index.html',
  fleet:        '/management/fleet.html',
  sales_support: '/management/sales-support-hub.html',
  supplier:     '/supplier/index.html',
  ask_user:     '/ask.html'
};

// ------------------------------------------------------------
// Who can open each page.
// ------------------------------------------------------------
// A path that is NOT listed here has no role restriction — any signed-in,
// provisioned staff member can open it. That means a NEW guarded page is open
// to all roles until you add it here.
const DFL_PAGE_ROLES = {
  // Team leaders are admitted so one can cover a rep's territory (rep_cover /
  // get_my_rep_cover()). Without an active cover the page shows its
  // "no personal sales numbers" state — their home stays /merch.html.
  '/index.html':           ['admin', 'manager', 'rep', 'rep_management', 'team_leader', 'tl_merch'],
  '/merch.html':           ['merchandiser', 'team_leader', 'tl_merch', 'manager', 'admin', 'relief_merchandiser'],
  // Training course (merch / TL workbook + completion log). Data via training_* RPCs.
  '/training/course.html': ['merchandiser', 'relief_merchandiser', 'team_leader', 'tl_merch', 'manager', 'admin'],
  // Quarterly Brand Ambassador evaluation form, framed by merch.html (the guard
  // no-ops in the frame; this entry decides who can open it directly).
  '/merch-eval.html':      ['team_leader', 'tl_merch', 'manager', 'admin'],
  '/hub.html':             ['manager', 'admin'],
  '/warehouse.html':       ['warehouse', 'manager', 'admin'],
  '/admin/index.html':     ['admin'],
  '/admin/approvals.html': ['admin'],
  '/admin/events.html':    ['admin', 'manager'],
  '/specials-upload.html': ['admin', 'manager'],
  '/bad-goods.html':       ['rep', 'rep_management', 'admin', 'manager'],
  '/stock.html':           ['rep', 'rep_management', 'admin', 'manager', 'team_leader', 'tl_merch'],
  // Deal sheet: everyone who sells can read it; uploading is limited to the
  // can_manage_deals() roles (admin, manager, rep_management) — the page shows
  // the upload panel only to those, and save_deal_sheet() re-checks server-side.
  // Catalogue: open to every role that can sign in (the PDF itself is a public file).
  '/catalogue.html':       ['rep', 'rep_management', 'admin', 'manager', 'merchandiser', 'team_leader', 'tl_merch', 'relief_merchandiser', 'warehouse', 'management'],
  '/deal-sheet.html':      ['rep', 'rep_management', 'admin', 'manager', 'team_leader', 'tl_merch'],
  '/planograms.html':      ['merchandiser', 'team_leader', 'tl_merch', 'relief_merchandiser', 'rep', 'rep_management', 'manager', 'admin'],
  '/specials.html':        ['admin', 'manager', 'rep', 'merchandiser', 'team_leader', 'tl_merch', 'warehouse', 'relief_merchandiser', 'rep_management'],
  '/pending.html':         ['pending'],
  '/budget-explorer.html': ['manager', 'admin', 'management', 'rep_management'],
  '/morning-brief.html':   ['management', 'manager', 'admin', 'rep_management'],
  '/gondola-rentals.html':  ['manager', 'admin', 'management', 'rep_management'],
  '/gondola-analysis.html': ['manager', 'admin', 'management', 'rep_management'],
  '/hot-list.html':         ['admin', 'manager', 'rep', 'rep_management'],
  // A rep's own AR. Rows are filtered in Postgres by ar_my_rep_code(); this list
  // only decides who can open the page. Keep roles that can carry a salesperson code.
  // team_leader / tl_merch have no code of their own: they get AR only while covering a rep (rep_cover),
  // when ar_my_rep_code() returns the covered rep's code. Without a cover they see "no AR on your account".
  // They must be listed here or the guard bounces them to /merch.html when they tap My AR in the cover view.
  '/my-ar.html':            ['admin', 'manager', 'rep', 'rep_management', 'team_leader', 'tl_merch'],
  // A rep's live commission. Who is ON the plan is decided in Postgres (rep_commission_eligible, read by
  // get_my_commission()); this list only decides who can open the page, so anyone else gets a "not set up" note.
  '/my-commission.html':    ['admin', 'manager', 'rep', 'rep_management'],
  // A rep's own back orders (Close it / Re-enter it). Data is limited in Postgres by rep_my_backorders(); support and managers can open one rep's list with ?rep=Name.
  // team_leader / tl_merch get it only while covering a rep (rep_cover): the Back Order box in the cover view opens it with ?rep=<covered rep>.
  '/my-backorders.html':    ['admin', 'manager', 'rep', 'rep_management', 'sales_support', 'team_leader', 'tl_merch'],
  '/calendar.html':         ['admin', 'manager', 'rep', 'rep_management'],
  '/debrief.html':          ['admin', 'manager', 'rep', 'rep_management'],
  '/customer.html':         ['admin', 'manager', 'rep', 'rep_management'],

  // ---- Price change requests ----
  // Who may SUBMIT is enforced again in Postgres by can_request_price(), which
  // must list the same roles. The approval page admits any admin here, but the
  // data and decisions are limited to public.price_approvers (Scott) —
  // is_price_approver() — because Travis is also an admin and must not approve.
  '/price-requests.html':        ['admin', 'manager', 'rep_management'],
  '/admin/price-approvals.html': ['admin'],

  // ---- Ask DFL ----
  // Plain-English questions over sales, prices and budgets. Management only for now
  // (Scott, 2026-11-10): management, Category Managers and the KAMs. The ask-dfl edge
  // function checks the same roles (ALLOWED_ROLES) — change both together.
  '/ask.html':                   ['admin', 'management', 'manager', 'rep_management', 'ask_user'],

  // ---- 2027 category budget ----
  // Shared by direct link only (not in the rail or the rep app). The guard admits these roles so every
  // Category Manager can open it (Phobea is a 'rep'); what each person SEES is decided in Postgres —
  // budget27_* RPCs return only the caller's own categories (by profile id in budget27_cm), everything
  // for is_price_approver(), and nothing for anyone else.
  '/category-budget.html':       ['admin', 'manager', 'rep_management', 'rep'],
  // Category Manager Dashboard. The page list only decides who can open it; the data is limited in Postgres by
  // can_view_cmd() (Scott = everything; a category manager, or someone in cmd_access, = their own categories only)
  // on every cmd_* table and in cmd_open_orders().
  '/category-manager-dashboard.html': ['admin', 'manager', 'rep_management', 'rep'], // the guard admits these roles; can_view_cmd() decides who gets data and limits each person to their own categories
  '/category-manager-dashboard-preview.html': ['admin'], // temporary preview of the redesigned Today view; same data gate (can_view_cmd, Scott only)

  // ---- Management ----
  // These used to sit behind a hardcoded plaintext password in
  // management/index.html (MGMT_PASSWORD), while the eight dashboards it embeds
  // had no protection at all and were readable by anyone who guessed the URL.
  // The password is gone; being a signed-in manager or admin IS the gate now.
  // Every child is listed, not just the shell, because each is a real page that
  // can be opened directly.
  '/management/index.html':                 ['manager', 'admin'],
  '/management/category-intel.html':        ['manager', 'admin'],
  '/management/key-account-management.html':['manager', 'admin'],
  '/management/merch-dashboard.html':       ['manager', 'admin'],
  '/management/relief-coverage.html':       ['manager', 'admin'],
  '/management/rep-performance.html':       ['manager', 'admin'],
  // Sales Explorer (customers, products and reps, any period against any other): sales_explorer_data()
  // checks sales_explorer_can() itself: the price approver (Scott) only, for now. Side-nav: approverOnly.
  '/management/sales-explorer.html':        ['admin'],
  // DFL Sales Centre (Scott's one page for the day): sales_hub_data() checks is_price_approver() itself, so Scott only.
  // Side-nav: approverOnly.
  '/management/sales-centre.html':             ['admin'],
  '/management/short-shipments.html':          ['admin'],
  '/management/stock-outage-tracker.html':  ['manager', 'admin'],
  // `fleet` can view, search, export and print. Document upload/approve still
  // needs is_manager() in Postgres, so those actions fail for her by design.
  '/management/fleet.html':                 ['manager', 'admin', 'fleet'],
  // Head of Sales tabbed view. Admins get through this door, but the page itself
  // then requires is_price_approver() (Scott only) — same pattern as
  // /admin/price-approvals.html, because Travis is also an admin.
  '/management/head-of-sales.html':         ['admin'],
  // Chain Store Hub (Andrea Skelton's 44 chain accounts). Data comes from
  // chain_hub_data(), which itself requires is_manager(); the side-nav link
  // is shown only to Andrea and the price approver (Scott) — see chainHub.
  '/management/chain-hub.html':             ['manager', 'admin'],
  // Key Account Hub (Shallet Marsh's 35 key accounts): key_hub_data() requires is_manager();
  // the side-nav link is shown only to Shallet and the price approver (Scott) — see keyHub.
  '/management/key-hub.html':               ['manager', 'admin'],
  // Sales Support Hub (the support people behind the field reps): ss_hub_data() checks access itself
  // (Scott, admins, or the support person named in ss_hub_support). The side-nav link is shown only to
  // the support people and the price approver (Scott) — see ssHub. Their role is sales_support (a listed-only role: this page and nothing else).
  '/management/sales-support-hub.html':     ['manager', 'admin', 'sales_support'],
  // Leave & Coverage Tracker (sales-team leave). Same roles as is_manager(),
  // which gates writes on leave_tracker_* — reads also allow HR/management.
  '/management/leave-tracker.html':         ['manager', 'admin'],
  // Product price simulator — shows cost and GP. Must stay in step with
  // is_manager(), which get_product_price_master() checks server-side.
  '/dfl_product_price_dashboard.html':      ['manager', 'admin'],

  // ---- Supplier portal ----
  // Outside suppliers (role 'supplier', provisioned from supplier_users) see
  // only their own items: supplier_dashboard() resolves the supplier from the
  // login server-side. Staff here can preview any supplier with ?s=<id>; keep
  // in step with supplier_staff_viewer() (admin, manager, management,
  // rep_management). Editing shipments/logins is supplier_staff_editor().
  '/supplier/index.html': ['supplier', 'admin', 'manager', 'management', 'rep_management'],

  // ---- Weekly Reports ----
  // Shell + the two pages it embeds — each listed individually, same reason
  // as the /management/** entries above: every child is a real page that can
  // be opened directly, not just through the shell's iframe tabs.
  //
  // Being listed here only gets you through the door. Actually *uploading* is
  // gated separately in Postgres by can_manage_weekly_reports() on
  // weekly_reports, weekly_report_submissions and the weekly-reports bucket.
  // If you add a role here and upload still fails silently, that function is
  // why — it deliberately does NOT reuse is_manager(), which also guards
  // specials, org_chart and field_intel. Keep the two lists in step.
  '/weekly-reports.html': ['manager', 'admin', 'management', 'rep_management'],
  '/report-upload.html':  ['manager', 'admin', 'management', 'rep_management'],
  '/report-viewer.html':  ['manager', 'admin', 'management', 'rep_management'],
  // CM & KAM weekly plan/update/recap tool — the shell's third tab.
  '/DFL_Weekly_CM_KAM_Reports.html': ['manager', 'admin', 'management', 'rep_management'],

  // ---- HR ----
  // Every leave request from both leave systems. The data itself is gated in
  // Postgres by is_hr() (admins, role 'hr', and anyone in public.hr_staff —
  // Paula, who is 'management'), so other management users get through this
  // door but see a "not set up for HR" message.
  '/hr-leave.html':       ['admin', 'management', 'hr'],
  // Sister pages — evaluations and store audits, gated the same way (is_hr()).
  '/hr-evaluations.html': ['admin', 'management', 'hr'],
  '/hr-audits.html':      ['admin', 'management', 'hr'],
  '/hr-issues.html':      ['admin', 'management', 'hr'],

  // HR records (_staging/sql/2026-10-14_hr_records.sql). The hub admits
  // managers for the Document Library tab; the People tab and every employee
  // file are gated in Postgres by is_hr(), so managers never get file data.
  '/hr/index.html':    ['admin', 'manager', 'management', 'hr'],
  '/hr/employee.html': ['admin', 'management', 'hr'],
  // Each employee's own file — every signed-in staff role (gated below by
  // DFL_MY_HR_LIVE until launch).
  '/my-hr.html': ['rep', 'rep_management', 'merchandiser', 'team_leader', 'tl_merch', 'relief_merchandiser',
                  'warehouse', 'manager', 'admin', 'management', 'hr'],
  // Library documents published as portal pages. Match the roles the
  // hr_documents row is published to (applies_to_roles), plus HR/managers.
  '/hr/library/brand-ambassador-profile.html': ['merchandiser', 'relief_merchandiser', 'tl_merch', 'team_leader',
                                                 'manager', 'admin', 'management', 'hr']
};

// ------------------------------------------------------------
// Feature gates
// ------------------------------------------------------------
// My Employment (/my-hr.html) is built but not launched. Until this is true,
// only admins can open it; everyone else sees its tile/link greyed out as
// "Coming soon" (merch.html, index.html More tab, side-nav.js) and the page
// itself shows a coming-soon message. Flip to true to go live for all staff.
const DFL_MY_HR_LIVE = false;
function dflMyHrOpen(role) {
  return DFL_MY_HR_LIVE || role === 'admin';
}

// '/', '/foo/' and '/foo/index.html' all name the same page. Query strings and
// hashes are stripped so '/index.html?denied=1' matches '/index.html'.
//
// GitHub Pages also serves 'foo.html' at '/foo', and decodes '/hub%2Ehtml', so
// both are mapped back to the '.html' entry — otherwise '/hub' would miss the
// table and fall through to "unlisted, so allowed" (FE-A-05).
function dflNormalisePath(path) {
  let p = (path || '/').split('?')[0].split('#')[0];
  try { p = decodeURIComponent(p); } catch (e) {}
  p = p.replace(/\/{2,}/g, '/');
  if (p === '' || p === '/') return '/index.html';
  if (p.charAt(p.length - 1) === '/') p += 'index.html';
  else if (!/\.[A-Za-z0-9]+$/.test(p.split('/').pop())) p += '.html';
  return p;
}

// Where should this person go? Accepts a profile object or nothing (in which
// case it reads window.DFL_PROFILE).
function dflHome(profile) {
  const p = profile || window.DFL_PROFILE;
  const role = p && p.role;
  return (role && DFL_HOME_BY_ROLE[role]) || '/hub.html';
}

// Can `role` open `path`? Unlisted paths are permitted — see the note above —
// except for DFL_LISTED_ONLY_ROLES.
function dflCanAccess(role, path) {
  const allowed = DFL_PAGE_ROLES[dflNormalisePath(path)];
  if (!allowed) return DFL_LISTED_ONLY_ROLES.indexOf(role) === -1;
  return allowed.indexOf(role) !== -1;
}

// The allow-list for a page, or null when it isn't restricted.
function dflRolesFor(path) {
  return DFL_PAGE_ROLES[dflNormalisePath(path)] || null;
}

// ------------------------------------------------------------
// Self-check: every role's home must accept that role.
// ------------------------------------------------------------
// Cheap insurance against re-introducing the redirect loop. Console-only — it
// must never break a page for a real user, it just makes the mistake loud the
// first time anyone loads the site after a bad edit.
(function () {
  Object.keys(DFL_HOME_BY_ROLE).forEach(function (role) {
    const home = DFL_HOME_BY_ROLE[role];
    if (!dflCanAccess(role, home)) {
      console.error(
        '[DFL routes] BROKEN INVARIANT: role "' + role + '" is sent home to ' +
        home + ', but that page does not accept "' + role + '". ' +
        'This is the redirect-loop bug. Fix DFL_HOME_BY_ROLE or DFL_PAGE_ROLES ' +
        'in /shared/routes.js.'
      );
    }
  });
})();
