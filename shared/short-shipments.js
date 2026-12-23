/* Short shipments: one component for any hub. Data: short_ship_data() (who may see it: can_view_short_shipments()).

     DFL_SHORTS.mount(el, { rpc: (part, p) => Promise<data>, compact: true })

   compact: a "today" card (still on the floor + gone short today) with a link to the full page.
   otherwise: the full screen (on the floor, short shipments, repeat items).
   Styles and data attributes are all prefixed dflss- so a host page's handlers never catch them. */
(function () {
  'use strict';
  const PAGE = '/management/short-shipments.html';
  const CSS = `
.dflss{--n:#0D1B3E;--b:#326BD3;--l:#E1E6EF;--i:#1A2340;--i2:#4A5578;--i3:#8A95B0;--r:#D63B3B;--a:#C47A1A;color:var(--i);font-size:13px;margin:0 auto 16px}
.dflss *{box-sizing:border-box}
.dflss>.dflss-tiles{padding:0}
.dflss-card{background:#fff;border:1px solid var(--l);border-radius:12px;box-shadow:0 1px 2px rgba(13,27,62,.06),0 4px 14px rgba(13,27,62,.06);overflow:hidden;margin-bottom:16px}
.dflss-h{display:flex;justify-content:space-between;gap:10px;align-items:flex-start;flex-wrap:wrap;padding:14px 18px 10px}
.dflss-h h2{margin:0;font-size:15px;font-weight:800}
.dflss-h p{margin:2px 0 0;font-size:12px;color:var(--i3)}
.dflss-h a{font-size:12px;font-weight:700;color:var(--b);text-decoration:none;white-space:nowrap}
.dflss-tiles{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:10px;padding:0 18px 12px}
.dflss-tile{border:1px solid var(--l);border-top:4px solid var(--r);border-radius:10px;padding:10px 12px}
.dflss-tile.a{border-top-color:var(--a)}
.dflss-tile span{display:block;font-size:11.5px;color:var(--i2)}
.dflss-tile b{display:block;font-size:22px;line-height:1.25;font-variant-numeric:tabular-nums}
.dflss-tile small{color:var(--i3);font-size:11.5px}
.dflss-sec{padding:8px 18px;background:#F7F9FC;border-top:1px solid var(--l);font-size:10.5px;font-weight:700;letter-spacing:.8px;text-transform:uppercase;color:var(--i3)}
.dflss-row{display:grid;grid-template-columns:minmax(0,1fr) auto auto;gap:12px;align-items:center;width:100%;text-align:left;background:none;border:0;border-top:1px solid var(--l);padding:9px 18px;font:inherit;color:inherit}
button.dflss-row{cursor:pointer}
button.dflss-row:hover{background:#E8F0FC}
.dflss-row b{display:block;font-weight:600;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.dflss-row small{display:block;color:var(--i3);font-size:12px}
.dflss-num{font-variant-numeric:tabular-nums;font-weight:700;text-align:right;white-space:nowrap}
.dflss-pill{font-size:10px;font-weight:700;text-transform:uppercase;letter-spacing:.5px;border-radius:12px;padding:3px 8px;background:#E8F0FC;color:var(--b);white-space:nowrap}
.dflss-pill.r{background:#FBE9E9;color:var(--r)}
.dflss-lines{background:#F4F6FA;border-top:1px solid var(--l);padding:4px 0}
.dflss-lines .dflss-row{border-top:0;padding:6px 18px 6px 34px}
.dflss-bar{display:flex;gap:6px;flex-wrap:wrap;margin-bottom:12px}
.dflss-bar button{font-family:inherit;font-size:12px;font-weight:600;border:1px solid var(--l);background:#fff;color:var(--i2);border-radius:16px;padding:6px 14px;cursor:pointer}
.dflss-bar button[aria-pressed=true]{background:var(--n);border-color:var(--n);color:#fff}
.dflss-bar i{width:12px}
.dflss-empty{padding:12px 18px;color:var(--i2);border-top:1px solid var(--l)}
@media (max-width:640px){.dflss-tiles{grid-template-columns:minmax(0,1fr)}.dflss-row{grid-template-columns:minmax(0,1fr) auto}.dflss-row .dflss-pill{display:none}}
`;
  const esc = (s) => String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const num = (v) => Number(v || 0);
  const money = (v) => { v = num(v); return v >= 1e6 ? 'J$' + (v / 1e6).toFixed(1) + 'M' : v >= 1e3 ? 'J$' + Math.round(v / 1e3) + 'K' : 'J$' + Math.round(v); };
  const day = (d) => new Date(String(d).slice(0, 10) + 'T12:00:00').toLocaleDateString('en-GB', { weekday: 'short', day: 'numeric', month: 'short' });
  const qty = (v) => num(v).toLocaleString('en-US');

  function totals(sum, keyOnly) {
    const rows = ((sum && sum.totals) || []).filter((t) => !keyOnly || t.is_key);
    const add = (k) => rows.reduce((a, t) => a + num(t[k]), 0);
    const planned = add('planned_value'), short = add('short_value');
    return { ships: add('shipments'), shortShips: add('short_shipments'), short, pct: planned ? Math.round(short / planned * 100) : 0 };
  }
  const tile = (label, big, small, cls) => `<div class="dflss-tile ${cls || ''}"><span>${label}</span><b>${big}</b><small>${small}</small></div>`;

  function floorRow(f) {
    const keys = f.customers.filter((c) => c.key);
    const names = [...new Set((keys.length ? keys : f.customers).map((c) => c.name))];
    return `<div class="dflss-row"><span><b>${esc(f.item || f.sku)}</b><small>${esc(names.slice(0, 3).join(', '))}${names.length > 3 ? ' +' + (names.length - 3) + ' more' : ''} &middot; load ${esc(f.load)}, ${esc(day(f.date))}</small></span>` +
      `<span class="dflss-pill${f.key ? ' r' : ''}">${num(f.got) === 0 ? 'none' : 'short'} &middot; ${esc(f.stage)}</span>` +
      `<span class="dflss-num">${qty(f.got)} of ${qty(f.need)}<small>${money(f.value)} short</small></span></div>`;
  }
  const shipRow = (s) => `<button type="button" class="dflss-row" data-dflss-ship="${esc(s.shipment)}" aria-expanded="false"><span><b>${esc(s.customer)}</b><small>${esc(day(s.date))} &middot; order ${esc(s.order)} &middot; shipment ${esc(s.shipment)}</small></span>` +
    `<span class="dflss-pill${s.is_key ? ' r' : ''}">${s.short_lines} of ${s.lines} lines short</span><span class="dflss-num">${money(s.value)}</span></button><div class="dflss-lines" hidden></div>`;
  const lineRow = (l) => `<div class="dflss-row"><span><b>${esc(l.item || l.sku)}</b><small>order ${esc(l.order)}${l.open == null ? '' : num(l.open) > 0 ? ' &middot; ' + qty(l.open) + ' still open on the order' : ' &middot; no longer open on the order'}${l.note ? ' &middot; ' + esc(l.note) : ''}</small></span>` +
    `<span></span><span class="dflss-num">${qty(l.went)} of ${qty(l.planned)}<small>${money(l.value)}</small></span></div>`;

  function mount(el, opts) {
    if (!document.getElementById('dflss-css')) {
      const st = document.createElement('style'); st.id = 'dflss-css'; st.textContent = CSS; document.head.appendChild(st);
    }
    const compact = !!opts.compact;
    const S = { days: compact ? 1 : 7, all: false, view: 'ships', floor: null, sum: null, seq: 0 };
    el.classList.add('dflss');

    async function load() {
      const seq = ++S.seq;
      el.innerHTML = '<div class="dflss-card"><div class="dflss-empty">Checking for short shipments…</div></div>';
      try {
        const [floor, sum] = await Promise.all([opts.rpc('floor', {}), opts.rpc('summary', { days: S.days, all: S.all })]);
        if (seq !== S.seq) return;
        S.floor = floor || []; S.sum = sum; draw();
      } catch (e) {
        if (seq !== S.seq) return;
        /* A failed load must never read as "nothing short". */
        el.innerHTML = '<div class="dflss-card"><div class="dflss-empty">Could not load short shipments. <button type="button" data-dflss-retry>Try again</button></div></div>';
      }
    }

    function draw() {
      const floor = S.all ? S.floor : S.floor.filter((f) => f.key), t = totals(S.sum, !S.all), who = S.all ? '' : 'Key &amp; Chain ';
      const floorV = floor.reduce((a, f) => a + num(f.value), 0), ships = S.sum.shipments || [];
      const when = S.days === 1 ? 'today' : 'last ' + S.days + ' days';
      const tiles = '<div class="dflss-tiles">' +
        tile('Short on the floor now', floor.length, floor.length ? money(floorV) + ' · items not yet confirmed, can still be fixed' : 'nothing recorded short', 'a') +
        tile(who + 'shipments gone short, ' + when, t.shortShips, 'of ' + t.ships + ' confirmed') +
        tile('Value left off, ' + when, money(t.short), t.pct + '% of what was due to ship') + '</div>';
      const floorHTML = (list) => list.map(floorRow).join('') || '<div class="dflss-empty">Nothing recorded short on loads waiting to be confirmed.</div>';
      const shipHTML = (list) => list.map(shipRow).join('') || '<div class="dflss-empty">No confirmed shipments left short in this period.</div>';

      if (compact) {
        el.innerHTML = `<section class="dflss-card"><div class="dflss-h"><div><h2>Short shipments</h2><p>Key and Chain customers, from the Logistics Hub</p></div><a href="${PAGE}">See all &rarr;</a></div>` +
          tiles + (floor.length ? '<div class="dflss-sec">Can still be fixed</div>' + floor.slice(0, 4).map(floorRow).join('') : '') +
          '<div class="dflss-sec">Biggest gone short today</div>' + shipHTML(ships.slice(0, 4)) + '</section>';
        return;
      }
      const btn = (attr, val, label, on) => `<button type="button" data-dflss-${attr}="${val}" aria-pressed="${on}">${label}</button>`;
      const bar = '<div class="dflss-bar">' + [[1, 'Today'], [7, '7 days'], [30, '30 days']].map((d) => btn('days', d[0], d[1], S.days === d[0])).join('') +
        '<i></i>' + btn('all', '0', 'Key &amp; Chain', !S.all) + btn('all', '1', 'All customers', S.all) +
        '<i></i>' + btn('view', 'ships', 'Shipments', S.view === 'ships') + btn('view', 'items', 'Repeat items', S.view === 'items') + '</div>';
      let body;
      if (S.view === 'items') {
        const items = (S.sum.items || []).map((i) => `<div class="dflss-row"><span><b>${esc(i.item || i.sku)}</b><small>${esc(i.sku)} &middot; ${i.key_times} of these on Key &amp; Chain</small></span><span class="dflss-pill">short ${i.times} times</span><span class="dflss-num">${money(i.value)}</span></div>`).join('');
        body = `<section class="dflss-card"><div class="dflss-h"><div><h2>Items to count</h2><p>Most often short, all customers. If the system keeps showing stock that isn't there, count these.</p></div></div>${items || '<div class="dflss-empty">Nothing short in this period.</div>'}</section>`;
      } else {
        body = `<section class="dflss-card"><div class="dflss-h"><div><h2>Still on the floor</h2><p>Picked or checked short, load not yet confirmed. Find stock or call the customer now.</p></div></div>${floorHTML(floor)}</section>` +
          `<section class="dflss-card"><div class="dflss-h"><div><h2>Gone short</h2><p>Confirmed loads, biggest value first. Click a shipment for the items.</p></div></div>${shipHTML(ships)}</section>`;
      }
      el.innerHTML = bar + tiles + body;
    }

    el.addEventListener('click', async (e) => {
      const b = e.target.closest('button'); if (!b || !el.contains(b)) return;
      const d = b.dataset;
      if (d.dflssRetry !== undefined) return load();
      if (d.dflssDays) { S.days = Number(d.dflssDays); return load(); }
      if (d.dflssAll !== undefined) { S.all = d.dflssAll === '1'; return load(); }
      if (d.dflssView) { S.view = d.dflssView; return draw(); }
      if (d.dflssShip) {
        const box = b.nextElementSibling, open = box.hidden;
        box.hidden = !open; b.setAttribute('aria-expanded', String(open));
        if (!open || box.dataset.loaded) return;
        box.innerHTML = '<div class="dflss-empty">Loading items…</div>';
        try { box.innerHTML = (await opts.rpc('lines', { days: S.days, shipment: d.dflssShip })).map(lineRow).join(''); box.dataset.loaded = '1'; }
        catch (err) { box.innerHTML = '<div class="dflss-empty">Could not load the items. Click again to retry.</div>'; }
      }
    });
    load();
    return { reload: load };
  }
  window.DFL_SHORTS = { mount };
})();
