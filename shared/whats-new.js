// ============================================================
// DFL Staff Portal — "What's new" popup
// ============================================================
// Shows a one-time "What's new" box when someone opens the rep app
// (/index.html) or the merch app (/merch.html) and there has been an update
// they haven't seen yet. Once they tap "Got it", those notes don't show again
// on that device.
//
// ------------------------------------------------------------
// HOW TO ANNOUNCE AN UPDATE
// ------------------------------------------------------------
// Add an entry to the TOP of DFL_UPDATES below and deploy. That's it.
//
//   {
//     id:    '2026-11-20-order-history',  // unique, never reuse or rename
//     date:  '2026-11-20',                // shown to the user
//     apps:  ['sales'],                   // 'sales' (rep app), 'merch', or both
//     roles: ['tl'],                      // optional — omit for everyone
//     title: 'Order history',
//     items: ['You can now see …', 'Tap … to …'],
//   }
//
// WHO SEES WHAT in the merch app:
//   no roles     → everyone in that app: Brand Ambassadors, relief, AND team
//                  leaders. Use this for general merch news.
//   roles:['tl'] → team leaders only (team_leader + tl_merch), plus
//                  managers/admins so they know what TLs were told.
//   roles:['ba'] → Brand Ambassadors / relief only (plus TL+BA, managers).
// Raw role codes ('rep', 'merchandiser', …) work too. See ROLE_GROUPS.
//
// For news about specific people (a team change, say):
//   people: ['<reps.id>', …] → ONLY those people (matched on profile.rep_id),
//                  whatever their role; managers are not added. Overrides roles.
//   from: '2026-12-01T08:20:00-05:00' → hidden until then (ISO date or
//                  date-time; a bare date means midnight Jamaica time).
//
// Write for field staff on a phone: short, plain, what changed and where to
// find it. Plain text only — no HTML (it's escaped anyway).
//
// "Seen" is remembered per device in localStorage (key below), by id. Someone
// who has never opened the app on this device is shown only notes from the
// last FIRST_RUN_DAYS days, not the whole history.
//
// ------------------------------------------------------------
// HOW IT'S WIRED
// ------------------------------------------------------------
// Load AFTER /shared/auth-guard.js on a page that sets window.DFL_SECTION
// ('sales' or 'merch'). It waits for `dfl-auth-ready` so it can filter by
// role, and no-ops inside an iframe (same as section-switcher.js).
// Self-contained styles (prefixed dflwn-), no var() lookups or webfonts, so it
// looks the same in both apps. window.DFL_WHATS_NEW.open() re-shows recent
// notes; the avatar menu (shared/user-menu.js) calls it from "What's new".
// ============================================================

window.DFL_UPDATES = [
  // ── Week of 18 Dec 2026 ──
  {
    id: '2026-12-18-back-orders-live-status',
    date: '2026-12-18',
    apps: ['sales'],
    title: 'Back orders: see where each one is now',
    items: [
      'In My Back Orders, each closed or reopened order now shows what Acumatica says about it right now, and when that was last checked.',
      'If an order has gone back on back order, it shows in amber so you can check with sales support.',
      'Tap "See what is on it" to see the lines that were owed.',
    ],
  },
  {
    id: '2026-12-18-sales-fixes',
    date: '2026-12-18',
    apps: ['sales'],
    title: 'Fixes and improvements',
    items: [
      'Fixed: Specials & Flyers now shows the right end date, and a special stays up until the end of its last day instead of disappearing a day early.',
      'Fixed: "Should be at" on your home screen now counts December as 17 shipping days, so it matches the colours on your progress.',
    ],
  },
  // ── Week of 11 Dec 2026 ──
  {
    id: '2026-12-11-rep-home-refresh',
    date: '2026-12-11',
    apps: ['sales'],
    title: 'A fresh look for your home screen',
    items: [
      'Your category progress now sits inside the top card. Tap it to open or close.',
      'My Orders now shows each order as a row with its status, so problems stand out. Tap Show more to see the rest.',
      'There is a new My AR tile on the home screen.',
    ],
  },
  {
    id: '2026-12-11-customer-screen-tidy',
    date: '2026-12-11',
    apps: ['sales'],
    title: 'Customer screen tidied up',
    items: [
      'Open a customer and you will see Call and Directions buttons under their name.',
      'What they owe and what is past due now shows inside This Month. Tap it to see the overdue invoices.',
      'Suggested order is higher up, and Hot list, Key SKUs, Categories, Order history, Merch visits and Customer details are now rows you tap to open.',
    ],
  },
  {
    id: '2026-12-11-days-worked-next-week',
    date: '2026-12-11',
    apps: ['merch'],
    roles: ['tl'],
    title: 'Days Worked: submit next week early',
    items: [
      'In Days Worked & Payroll, the week picker now has Next week as well as This week and Last week.',
      'Use it to send in relief and extra days ahead of time. This week is still picked first.',
    ],
  },
  {
    id: '2026-12-11-days-worked-remove',
    date: '2026-12-11',
    apps: ['merch'],
    roles: ['tl'],
    title: 'Days Worked: take someone off your list',
    items: [
      'Each person in Days Worked & Payroll now has a Remove from my list link, for someone who left, moved team or should not be there.',
      'Anything already submitted or paid for them stays. A manager can put them back on a team.',
    ],
  },
  {
    id: '2026-12-11-tl-fixes',
    date: '2026-12-11',
    apps: ['merch'],
    roles: ['tl'],
    title: 'Fixes and improvements',
    items: [
      'Fixed: when starting a store audit, searching for one of your own stores (like "oles" for Ole’ Supermarket) now finds it every time.',
      'Fixed: if you are covering a rep, the Back Order box in their sales screen now opens their back orders, and you can decide them.',
      'If a Days Worked submission fails, the message now says why in plain words.',
    ],
  },
  // ── Customer AR, 7 Dec 2026 ──
  {
    id: '2026-12-07-customer-ar',
    date: '2026-12-07',
    apps: ['sales'],
    title: 'See what each customer owes',
    items: [
      'Open any customer and scroll to Accounts receivable, just under Budget vs Actual. It shows their balance, what is past due and how old the oldest invoice is.',
      'Anything overdue shows in red.',
      'Tap the Invoices bar to open the list of unpaid invoices, most overdue first.',
    ],
  },
  // ── Team leaders covering a rep, 5 Dec 2026 ──
  {
    id: '2026-12-05-tl-cover-sales-view',
    date: '2026-12-05',
    apps: ['merch'],
    roles: ['tl'],
    title: 'Covering a rep? Switch to their sales screen',
    items: [
      'If you are covering a rep’s territory, you now get a Sales / Merch switch at the top of the screen.',
      'Tap Sales to see that rep’s customers and what they owe (My AR). Tap Merch to come back to your own screens.',
    ],
  },
  // ── Commission by store + last month, 1 Dec 2026 ──
  {
    id: '2026-12-01-commission-breakdown-ba',
    date: '2026-12-01',
    apps: ['merch'],
    roles: ['ba'],
    title: 'See your commission store by store',
    items: [
      'Tap your commission amount on the home screen to see each store: sales, % of target, and what it earned you.',
      'Swipe right on your commission card (or tap the month) to see last month’s earnings and performance. Swipe left to come back.',
    ],
  },
  {
    id: '2026-12-01-commission-breakdown-tl',
    date: '2026-12-01',
    apps: ['merch'],
    roles: ['tl'],
    title: 'Last month & store breakdowns on your TL screen',
    items: [
      'Swipe right on Earnings & performance (or tap the month) to see last month for your team, your incentive and your own commission. Swipe left to come back.',
      'Tap your incentive or commission amount to see it store by store.',
      'Each Brand Ambassador’s card now has See stores & commission.',
    ],
  },
  // ── Westmoreland handover, 1 Dec 2026 (shown after the 8:20am switch) ──
  {
    id: '2026-12-01-westmoreland-jomo-tl',
    date: '2026-12-01',
    from: '2026-12-01T08:20:00-05:00',
    apps: ['merch'],
    people: ['13746d22-890d-4ba7-8174-b53e11701152'], // Jomo Thompson
    title: 'You are now the Westmoreland team leader',
    items: [
      'From today, the Westmoreland Brand Ambassadors and relief team report to you.',
      'You can now approve their leave and route changes, sign their evaluations and submit their Days Worked & Payroll.',
      'Your team leader incentive is now worked out on your team’s stores.',
    ],
  },
  {
    id: '2026-12-01-westmoreland-new-tl',
    date: '2026-12-01',
    from: '2026-12-01T08:20:00-05:00',
    apps: ['merch'],
    people: [
      'd11a8627-ac3a-4d89-ae0d-408210845c76', // Alister Forbes
      '94a2aeec-c6e0-41ef-8be0-ea03c478936b', // Andrea Jamieson
      '67032003-153c-4ce2-a9de-a5748065d827', // Felecia Ebanks
      '2483b9ab-b0ea-40cb-805e-9317cd65412c', // Georgia Lloyd
      '6a667767-ea6d-4f57-995d-0e8cabea25fe', // Shanique Salmon
      '8621140f-e6ef-4f8f-8bdf-f03560e39ab6', // Trecia Harley
      'f9d5902c-70e2-4112-a9eb-b9eff36df14f', // Aldane Stona
      '4cbb0084-8857-411a-978d-f67fa3c782ac', // Anna-kay Garby
      '889481d8-a609-4fc6-abb4-3b26bca6d10d', // Anthony Myles
      '8adfb7a3-06f0-4bbb-81d7-34b1242a10ea', // Chantoy Cunningham
      '259f4b6e-2861-4604-88a0-0b3edc3e7a33', // N'kashie Baker
    ],
    title: 'Jomo Thompson is your new team leader',
    items: [
      'From today, Jomo Thompson is the team leader for Westmoreland.',
      'Leave requests, route changes and store questions now go to Jomo.',
    ],
  },
  {
    id: '2026-12-01-westmoreland-coliesha',
    date: '2026-12-01',
    from: '2026-12-01T08:20:00-05:00',
    apps: ['merch'],
    people: ['a0583273-5273-4073-9c29-9c137dc295b0'], // Coliesha Smith
    title: 'Westmoreland team handed over to Jomo',
    items: [
      'From today, the Westmoreland team reports to Jomo Thompson.',
      'You are still a team leader. Your November team leader incentive is paid as normal.',
    ],
  },
  // ── North East: Beth leads the team, 30 Nov 2026 ──
  {
    id: '2026-11-30-north-east-beth-tl',
    date: '2026-11-30',
    apps: ['merch'],
    people: ['00c636cb-f197-43d6-ae0a-9e20371ed89e'], // Elizabeth (Beth) Decasseres
    title: 'You now lead the North East team',
    items: [
      'On the team leaders list, tap My team at the top to open the North East team leader screen.',
      'From there you can submit Days Worked & Payroll, sign evaluations and handle approvals. Tap Exit to go back.',
    ],
  },
  {
    id: '2026-11-30-north-east-new-tl',
    date: '2026-11-30',
    apps: ['merch'],
    people: [
      '92fe9453-2574-476e-808e-d0b76df30584', // Chad Wayne Reid
      '952d241d-90fa-4e64-b305-5e807a3bf8e7', // Dayna Henry
      '1f7af9b7-5a58-455b-855d-6d02fe92e792', // Diana Dyer
      '3eceb736-3303-4551-964f-fe5f63bae9fa', // Latoya Gray
      '407a9676-9386-466c-a5ae-a540061513eb', // Ravaughn Willocks
      'ba510fcf-e2c5-449d-bd75-9382eb9064d3', // Richard Wheeler
      'd056d5e2-d496-4db3-8c0d-eebba043e41d', // Christina Lindo
    ],
    title: 'Beth Decasseres is your team leader',
    items: [
      'Elizabeth (Beth) Decasseres is now the team leader for North East.',
      'Leave requests, route changes and store questions now go to Beth.',
    ],
  },
  {
    id: '2026-11-30-christina-ba',
    date: '2026-11-30',
    apps: ['merch'],
    people: ['d056d5e2-d496-4db3-8c0d-eebba043e41d'], // Christina Lindo
    title: 'Your app now shows the Brand Ambassador screens',
    items: [
      'You keep logging visits, photos and stock counts for your stores as before.',
      'The team leader screens are no longer in your app.',
    ],
  },
  {
    id: '2026-11-29-customer-screen',
    date: '2026-11-29',
    apps: ['sales'],
    title: 'A tidier customer screen',
    items: [
      'When you open a customer, their sales now come first: Budget vs Actual, purchase timing and the suggested order. Tap Customer details to see contact info.',
      'Order history shows the latest 5 invoices and products. Tap Show all to see the rest.',
      'Key SKUs now lists only the key items this customer has never bought.',
    ],
  },
  {
    id: '2026-11-29-all-customers',
    date: '2026-11-29',
    apps: ['sales'],
    title: 'See all your customers',
    items: [
      'On the Customers tab, tap All to see every customer you look after, most recent order first.',
      'Each customer shows how many orders they placed this month and the date of their last order.',
    ],
  },
  {
    id: '2026-11-29-back-orders',
    date: '2026-11-29',
    apps: ['sales'],
    title: 'Close or reopen your back orders',
    items: [
      'When sales support sends you a back orders link, open it to see your back orders.',
      'Check with the customer, then tap Close it if they don’t want it any more, or Reopen it if it should still go ahead.',
      'To close several at once, tick them and tap Close selected.',
    ],
  },
  {
    id: '2026-11-29-sales-fixes',
    date: '2026-11-29',
    apps: ['sales'],
    title: 'Fixes and improvements',
    items: [
      'Next due dates on the customer screen and weekly plan now count from the last full order, so a small top-up no longer resets them. A due date never lands on a weekend.',
      'Fixed: some dates were showing one day early.',
      'New product photos for Rhino garbage bags, Ezee-Pull, deli sheets and more.',
    ],
  },
  {
    id: '2026-11-29-relief-last-week',
    date: '2026-11-29',
    apps: ['merch'],
    roles: ['tl'],
    title: 'Days Worked: catch up last week’s relief days',
    items: [
      'Team leaders: a relief line in Days Worked & Payroll now shows last week as well as the week you picked.',
      'Days worked that haven’t been claimed yet come ticked. Days already claimed stay locked, so nothing is paid twice.',
    ],
  },
  {
    id: '2026-11-20-whats-new-menu',
    date: '2026-11-20',
    apps: ['sales', 'merch'],
    title: 'See these updates again any time',
    items: [
      'Tap the circle with your initials at the top of the screen, then tap What’s new.',
      'It shows the recent app updates, even after you tap Got it.',
    ],
  },
  {
    id: '2026-11-20-covering-for',
    date: '2026-11-20',
    apps: ['merch'],
    roles: ['tl'],
    title: 'Days Worked: cover for more than one person',
    items: [
      'Team leaders: in Days Worked, "Covering for" now lets you pick more than one person.',
      'You can also pick Training, or Someone else… to type a name. Tap × on a name to remove it.',
    ],
  },
  {
    id: '2026-11-13-product-photos',
    date: '2026-11-13',
    apps: ['sales', 'merch'],
    title: 'Product photos in Stock & Prices',
    items: [
      'Products in Stock & Prices now show a photo where we have one.',
      'Tap the photo to see it full size.',
    ],
  },
  {
    id: '2026-11-11-training-course',
    date: '2026-11-11',
    apps: ['merch'],
    title: 'Training course',
    items: [
      'A step-by-step course on using the app is now on your home screen under Training.',
      'Each module ends with a short quiz — answer every question correctly to mark it complete.',
    ],
  },
  {
    id: '2026-11-11-days-worked',
    date: '2026-11-11',
    apps: ['merch'],
    roles: ['tl'],
    title: 'Days Worked & Payroll',
    items: [
      'Team leaders: your TL screen now has Days Worked & Payroll.',
      'Check your team’s days for the fortnight and submit extra and relief days every Wednesday.',
    ],
  },
];

(function () {
  if (window.self !== window.top) return;

  var STORE_KEY = 'dfl_whats_new_seen';
  var FIRST_RUN_DAYS = 14;
  var SHOW_DELAY_MS = 700; // let the app paint its first screen first
  var shown = false;

  // Named audiences usable in an update's `roles`. Managers/admins are in
  // every group so they see what their staff were told.
  var ROLE_GROUPS = {
    tl: ['team_leader', 'tl_merch', 'manager', 'admin'],
    ba: ['merchandiser', 'relief_merchandiser', 'tl_merch', 'manager', 'admin'],
  };

  function roleMatches(roles, role) {
    if (!roles || !roles.length) return true;
    return roles.some(function (r) {
      return r === role || (ROLE_GROUPS[r] && ROLE_GROUPS[r].indexOf(role) !== -1);
    });
  }

  function esc(s) {
    return String(s == null ? '' : s)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
  }

  function readSeen() {
    try {
      var raw = localStorage.getItem(STORE_KEY);
      return raw == null ? null : (JSON.parse(raw) || []);
    } catch (e) { return []; } // storage blocked: behave as "seen nothing new"
  }

  function writeSeen(ids) {
    try { localStorage.setItem(STORE_KEY, JSON.stringify(ids)); } catch (e) {}
  }

  function relevant(profile) {
    var app = window.DFL_SECTION;
    var role = profile && profile.role;
    return (window.DFL_UPDATES || []).filter(function (u) {
      if (!u || !u.id || (u.apps && u.apps.indexOf(app) === -1)) return false;
      if (u.from) {
        var t = Date.parse(/T/.test(u.from) ? u.from : u.from + 'T00:00:00-05:00');
        if (!isNaN(t) && Date.now() < t) return false;
      }
      if (u.people && u.people.length) {
        return !!(profile && profile.rep_id) && u.people.indexOf(profile.rep_id) !== -1;
      }
      return roleMatches(u.roles, role);
    }).sort(function (a, b) { return a.date < b.date ? 1 : a.date > b.date ? -1 : 0; });
  }

  function daysAgo(dateStr) {
    var t = Date.parse(dateStr + 'T12:00:00');
    return isNaN(t) ? Infinity : (Date.now() - t) / 86400000;
  }

  function fmtDate(dateStr) {
    var t = new Date(dateStr + 'T12:00:00');
    if (isNaN(t)) return '';
    return t.toLocaleDateString('en-JM', { day: 'numeric', month: 'short', year: 'numeric' });
  }

  function injectStyles() {
    if (document.getElementById('dflwn-styles')) return;
    var css =
      '.dflwn-back{position:fixed;inset:0;z-index:2147483000;background:rgba(15,23,42,.55);display:flex;align-items:center;justify-content:center;padding:16px;' +
        'font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;animation:dflwn-fade .18s ease-out}' +
      '.dflwn-box{background:#ffffff;color:#1e293b;width:100%;max-width:420px;max-height:min(80vh,620px);display:flex;flex-direction:column;' +
        'border-radius:16px;box-shadow:0 20px 50px rgba(0,0,0,.3);overflow:hidden;animation:dflwn-pop .2s ease-out}' +
      '.dflwn-head{background:#0f2044;color:#ffffff;padding:18px 20px 16px}' +
      '.dflwn-kicker{font-size:11px;font-weight:700;letter-spacing:.08em;text-transform:uppercase;color:#fbbf24;margin:0 0 4px}' +
      '.dflwn-title{font-size:20px;font-weight:700;margin:0;line-height:1.25}' +
      '.dflwn-body{padding:6px 20px 8px;overflow-y:auto;-webkit-overflow-scrolling:touch}' +
      '.dflwn-item{padding:14px 0;border-bottom:1px solid #e2e8f0}' +
      '.dflwn-item:last-child{border-bottom:0}' +
      '.dflwn-item h3{font-size:16px;font-weight:700;margin:0 0 2px;color:#0f2044;line-height:1.3}' +
      '.dflwn-date{font-size:12px;color:#64748b;margin:0 0 8px}' +
      '.dflwn-item ul{margin:0;padding-left:18px}' +
      '.dflwn-item li{font-size:14px;line-height:1.45;margin:0 0 4px}' +
      '.dflwn-empty{font-size:14px;line-height:1.5;color:#64748b;margin:0;padding:18px 0}' +
      '.dflwn-foot{padding:12px 20px 16px;border-top:1px solid #e2e8f0}' +
      '.dflwn-btn{display:block;width:100%;border:0;border-radius:10px;background:#2563eb;color:#ffffff;font:inherit;font-size:16px;font-weight:700;' +
        'padding:13px 16px;cursor:pointer;min-height:48px}' +
      '.dflwn-btn:focus-visible{outline:3px solid #fbbf24;outline-offset:2px}' +
      '@keyframes dflwn-fade{from{opacity:0}to{opacity:1}}' +
      '@keyframes dflwn-pop{from{transform:translateY(12px);opacity:0}to{transform:none;opacity:1}}' +
      '@media (prefers-reduced-motion:reduce){.dflwn-back,.dflwn-box{animation:none}}';
    var el = document.createElement('style');
    el.id = 'dflwn-styles';
    el.textContent = css;
    document.head.appendChild(el);
  }

  function render(list, onClose) {
    injectStyles();
    var back = document.createElement('div');
    back.className = 'dflwn-back';
    back.setAttribute('role', 'dialog');
    back.setAttribute('aria-modal', 'true');
    back.setAttribute('aria-labelledby', 'dflwn-title');
    back.innerHTML =
      '<div class="dflwn-box">' +
        '<div class="dflwn-head"><p class="dflwn-kicker">App update</p>' +
          '<h2 class="dflwn-title" id="dflwn-title">What’s new</h2></div>' +
        '<div class="dflwn-body">' +
          list.map(function (u) {
            return '<div class="dflwn-item"><h3>' + esc(u.title) + '</h3>' +
              '<p class="dflwn-date">' + esc(fmtDate(u.date)) + '</p>' +
              '<ul>' + (u.items || []).map(function (t) { return '<li>' + esc(t) + '</li>'; }).join('') + '</ul></div>';
          }).join('') +
          (list.length ? '' : '<p class="dflwn-empty">No new updates right now. Check back after the next app update.</p>') +
        '</div>' +
        '<div class="dflwn-foot"><button type="button" class="dflwn-btn">Got it</button></div>' +
      '</div>';

    function close() {
      document.removeEventListener('keydown', onKey);
      if (back.parentNode) back.parentNode.removeChild(back);
      if (onClose) onClose();
    }
    function onKey(e) { if (e.key === 'Escape') close(); }

    back.querySelector('.dflwn-btn').addEventListener('click', close);
    back.addEventListener('click', function (e) { if (e.target === back) close(); });
    document.addEventListener('keydown', onKey);
    document.body.appendChild(back);
    back.querySelector('.dflwn-btn').focus();
  }

  function check(profile) {
    if (shown || !profile || profile.role === 'pending') return;
    var list = relevant(profile);
    if (!list.length) return;

    var seen = readSeen();
    if (seen === null) {
      // First time on this device: older notes count as already seen.
      seen = list.filter(function (u) { return daysAgo(u.date) > FIRST_RUN_DAYS; }).map(function (u) { return u.id; });
      writeSeen(seen);
    }
    var unseen = list.filter(function (u) { return seen.indexOf(u.id) === -1; });
    if (!unseen.length) return;

    shown = true;
    setTimeout(function () {
      render(unseen, function () {
        var ids = readSeen() || [];
        unseen.forEach(function (u) { if (ids.indexOf(u.id) === -1) ids.push(u.id); });
        writeSeen(ids);
      });
    }, SHOW_DELAY_MS);
  }

  window.DFL_WHATS_NEW = {
    // Re-show recent notes on demand (the "What's new" item in user-menu.js).
    // Ignores "seen", shows an empty state when there's nothing recent, and
    // marks what it showed as seen so the automatic popup won't repeat it.
    open: function () {
      var list = relevant(window.DFL_PROFILE).filter(function (u) { return daysAgo(u.date) <= 60; }).slice(0, 6);
      shown = true;
      render(list, function () {
        var ids = readSeen() || [];
        list.forEach(function (u) { if (ids.indexOf(u.id) === -1) ids.push(u.id); });
        writeSeen(ids);
      });
    },
    check: check,
  };

  if (window.DFL_PROFILE) {
    check(window.DFL_PROFILE);
  } else {
    document.addEventListener('dfl-auth-ready', function (e) {
      check(e.detail && e.detail.profile);
    });
  }
})();
