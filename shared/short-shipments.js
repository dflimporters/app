/* Short shipments: one component for any hub. Data: short_ship_data() (who may see it: can_view_short_shipments()).

     DFL_SHORTS.mount(el, { rpc: (part, p) => Promise<data>, compact: true })

   compact: a "today" card (still on the floor + gone short today) with a link to the full page.
   otherwise: the full screen (on the floor, short shipments, repeat items).
   Styles and data attributes are all prefixed dflss- so a host page's handlers never catch them. */
(function () {
  'use strict';
  const PAGE = '/management/short-shipments.html';
  /* The look of the Sales Centre's Sales pages (sxcard + gxHead), copied here so it is the same in any hub. */
  const CSS = `
.dflss{--b:#2F5FD0;--l:#E1E6EF;--i:#1A2340;--i2:#4A5578;--i3:#8A95B0;--r:#D63B3B;--head:'Montserrat',system-ui,'Segoe UI',Arial,sans-serif;color:var(--i);font-size:13px;margin:0 auto 16px;font-family:'Open Sans',system-ui,'Segoe UI',Arial,sans-serif}
.dflss *{box-sizing:border-box}
.dflss-card{background:#fff;border:1px solid #E8ECF3;border-radius:16px;box-shadow:inset 0 4px 0 var(--b),0 1px 2px rgba(13,27,62,.06),0 4px 14px rgba(13,27,62,.06);padding:0 20px 20px;display:flex;flex-direction:column;gap:14px;min-width:0}
.dflss-hd{display:flex;align-items:center;flex-wrap:wrap;gap:12px;padding-top:22px}
.dflss-ic{width:34px;height:34px;border-radius:10px;display:grid;place-items:center;flex:none;color:var(--b);background:#E6ECF9}
.dflss-ic svg{width:18px;height:18px}
.dflss-hd>div{flex:1 1 200px;min-width:0}
.dflss-hd h2{margin:0;font-family:var(--head);font-size:14.5px;font-weight:800}
.dflss-hd p{margin:2px 0 0;font-size:12px;color:var(--i3)}
.dflss-more{font-family:var(--head);font-size:12px;font-weight:700;color:var(--b);background:#fff;border:1px solid var(--l);border-radius:10px;padding:8px 13px;text-decoration:none;white-space:nowrap}
.dflss-bar{display:flex;gap:12px;flex-wrap:wrap}
.dflss-seg{display:inline-flex;flex-wrap:wrap;gap:2px;background:#EEF1F8;border-radius:14px;padding:4px;max-width:100%}
.dflss-seg button{border:0;background:none;border-radius:11px;padding:8px 14px;font-family:var(--head);font-size:13px;font-weight:700;color:var(--i2);cursor:pointer}
.dflss-seg button[aria-pressed=true]{background:#fff;color:var(--i);box-shadow:0 1px 3px rgba(13,27,62,.12)}
.dflss-box{border:1px solid #E8ECF3;border-radius:16px;overflow:hidden;box-shadow:0 1px 2px rgba(13,27,62,.06)}
.dflss-band{display:flex;align-items:center;flex-wrap:wrap;gap:14px;padding:16px 22px;color:#fff;background:linear-gradient(135deg,var(--b),#22448F)}
.dflss-vi{width:40px;height:40px;border-radius:12px;background:rgba(255,255,255,.2);display:grid;place-items:center;font-family:var(--head);font-weight:800;font-size:13px;flex:none}
.dflss-band h3{margin:0;font-family:var(--head);font-weight:800;font-size:17px;color:#fff}
.dflss-band p{margin:2px 0 0;font-size:12.5px;opacity:.9}
.dflss-st{margin-left:auto;display:flex;flex-wrap:wrap;gap:10px;justify-content:flex-end}
.dflss-st span{display:flex;flex-direction:column;gap:1px;min-width:112px;padding:9px 14px;border-radius:12px;background:rgba(255,255,255,.14)}
.dflss-st small{font-size:10.5px;letter-spacing:.6px;font-weight:700;text-transform:uppercase;opacity:.85}
.dflss-st b{font-family:var(--head);font-size:20px;font-weight:800;line-height:1.15}
.dflss-st em{font-style:normal;font-size:12px;font-weight:600}
.dflss-sec{display:flex;align-items:baseline;flex-wrap:wrap;gap:4px 10px;padding:14px 18px 10px;border-top:1px solid var(--l)}
.dflss-band+.dflss-sec{border-top:0}
.dflss-sec h4{margin:0;font-family:var(--head);font-weight:800;font-size:13.5px}
.dflss-sec span{font-size:12px;color:var(--i3)}
.dflss-row,.dflss-th{display:grid;grid-template-columns:minmax(0,1fr) 150px 120px;gap:14px;align-items:center;width:100%;padding:11px 18px;border:0;border-top:1px solid var(--l);text-align:left}
.dflss-th{background:#FAFBFD;padding-block:9px;font-family:var(--head);font-size:10px;font-weight:700;letter-spacing:.9px;text-transform:uppercase;color:var(--i3)}
.dflss-th span:nth-child(2){text-align:center}
.dflss-th span:nth-child(3){text-align:right}
.dflss-row{background:none;font:inherit;color:inherit}
button.dflss-row{cursor:pointer}
button.dflss-row:hover{background:#E8F0FC}
.dflss-row>span:nth-child(2){justify-self:center}
.dflss-row b{display:block;font-weight:600;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.dflss-row small{display:block;color:var(--i3);font-size:12px;font-weight:400}
.dflss-num{font-variant-numeric:tabular-nums;font-weight:700;text-align:right;white-space:nowrap}
.dflss-pill{font-family:var(--head);font-size:10px;font-weight:700;text-transform:uppercase;letter-spacing:.6px;border-radius:12px;padding:3px 9px;background:#E8F0FC;color:var(--b);white-space:nowrap}
.dflss-pill.r{background:#FBE9E9;color:var(--r)}
.dflss-lines{background:#F4F6FA;border-top:1px solid var(--l);padding:4px 0}
.dflss-lines .dflss-row{border-top:0;padding:6px 18px 6px 34px}
.dflss-empty{padding:14px 18px;color:var(--i2);border-top:1px solid var(--l)}
.dflss-card>.dflss-empty{border:0;padding-top:20px}
.dflss-row.s4,.dflss-th.s4{grid-template-columns:minmax(0,1fr) 80px 100px 150px 120px}
.dflss-th.s4 span:nth-child(2),.dflss-th.s4 span:nth-child(3),.dflss-th.s4 span:nth-child(4){text-align:center}
.dflss-th.s4 span:nth-child(5){text-align:right}
.dflss-row.s4>span:nth-child(4){justify-self:center}
.dflss-stock{text-align:center;font-weight:700;white-space:nowrap;font-variant-numeric:tabular-nums}
.dflss-stock.none{color:var(--r)}
.dflss-stock.dash{color:var(--i3);font-weight:400}
.dflss-note{margin:0;padding:10px 18px;border-top:1px solid var(--l);font-size:12px;color:var(--i3)}
@media (max-width:640px){.dflss-row.s4,.dflss-th.s4{grid-template-columns:auto minmax(0,1fr) auto}.dflss-th.s4 span:nth-child(2),.dflss-th.s4 span:nth-child(3),.dflss-th.s4 span:nth-child(4){display:none}.dflss-th.s4 span:first-child{grid-column:1/3}
.dflss-row.s4>span:first-child{grid-column:1/3;grid-row:1}.dflss-row.s4>span:nth-child(4){display:none}.dflss-row.s4>span:last-child{grid-column:3;grid-row:1}
.dflss-row.s4>.dflss-stock{display:block;grid-row:2;justify-self:start;text-align:left}.dflss-row.s4>.dflss-stock:nth-child(2){grid-column:1}.dflss-row.s4>.dflss-stock:nth-child(3){grid-column:2/-1}.dflss-row.s4>.dflss-stock.dash:nth-child(3){display:none}.dflss-row.s4>.dflss-stock:nth-child(2)::before{content:'At 71: ';font-weight:400;color:var(--i3)}.dflss-row.s4>.dflss-stock small{display:inline;margin-left:4px}
.dflss-card{padding:0 10px 12px}.dflss-band{padding:14px}.dflss-st{margin-left:0;display:grid;grid-template-columns:repeat(2,minmax(0,1fr));width:100%}.dflss-st span{min-width:0;padding:8px 10px}.dflss-st b{font-size:17px}
.dflss-row,.dflss-th{grid-template-columns:minmax(0,1fr) auto;gap:10px;padding-inline:12px}.dflss-row>span:nth-child(2),.dflss-th span:nth-child(2){display:none}}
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
  /* a section heading and its column names, like the tables on the Sales pages */
  const sec = (title, note) => `<div class="dflss-sec"><h4>${title}</h4>${note ? `<span>${note}</span>` : ''}</div>`;
  const th = (...h) => `<div class="dflss-th${h.length > 3 ? ' s4' : ''}">${h.map((x) => `<span>${x}</span>`).join('')}</div>`;
  /* two cells: what 71 (the main warehouse) has, and what is elsewhere: Ash first, then Bell Road (the data comes in that order).
     Hover shows every location. */
  const WH = { ASHENHIEM: 'Ash', BELL: 'Bell Road', 70: 'Showroom', CPARK: 'Clarendon Park', 'HILL RUN': 'Hill Run', MEZMOBAY: 'Mo Bay' };
  function stockCells(list) {
    if (!list) return '<span class="dflss-stock dash">-</span><span class="dflss-stock dash">-</span>';
    const main = list.find((w) => w.wh === '71'), rest = list.filter((w) => w.wh !== '71');
    const tip = rest.length ? ` title="${rest.map((w) => `${qty(w.qty)} at ${esc(WH[w.wh] || w.wh)}`).join(', ')}"` : '';
    return (main ? `<span class="dflss-stock">${qty(main.qty)}</span>` : '<span class="dflss-stock none">0</span>') +
      (rest.length ? `<span class="dflss-stock"${tip}>${qty(rest[0].qty)}<small>${esc(WH[rest[0].wh] || rest[0].wh)}${rest.length > 1 ? ' +' + (rest.length - 1) : ''}</small></span>` : '<span class="dflss-stock dash">-</span>');
  }
  const ICON = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M2 6h12v10H2zM14 9h4.5L22 12.5V16h-8"/><circle cx="6.5" cy="17.5" r="2"/><circle cx="17.5" cy="17.5" r="2"/></svg>';
  const head = (desc, extra) => `<header class="dflss-hd"><span class="dflss-ic">${ICON}</span><div><h2>Short shipments</h2><p>${desc}</p></div>${extra || ''}</header>`;
  const band = (title, sub, stats) => `<div class="dflss-band"><span class="dflss-vi">SS</span><div><h3>${title}</h3><p>${sub}</p></div><div class="dflss-st">${stats.map(([l, v, n]) => `<span><small>${l}</small><b>${v}</b><em>${n}</em></span>`).join('')}</div></div>`;

  function floorRow(f) {
    const keys = f.customers.filter((c) => c.key);
    const names = [...new Set((keys.length ? keys : f.customers).map((c) => c.name))];
    return `<div class="dflss-row s4"><span><b>${esc(f.item || f.sku)}</b><small>${esc(names.slice(0, 3).join(', '))}${names.length > 3 ? ' +' + (names.length - 3) + ' more' : ''} &middot; load ${esc(f.load)}, ${esc(day(f.date))}</small></span>` +
      `${stockCells(f.stock)}<span class="dflss-pill${f.key ? ' r' : ''}">${num(f.got) === 0 ? 'none' : 'short'} &middot; ${esc(f.stage)}</span>` +
      `<span class="dflss-num">${qty(f.got)} of ${qty(f.need)}<small>${money(f.value)} short</small></span></div>`;
  }
  const shipRow = (s) => `<button type="button" class="dflss-row" data-dflss-ship="${esc(s.shipment)}" aria-expanded="false"><span><b>${esc(s.customer)}</b><small>${esc(day(s.date))} &middot; order ${esc(s.order)} &middot; shipment ${esc(s.shipment)}</small></span>` +
    `<span class="dflss-pill${s.is_key ? ' r' : ''}">${s.short_lines} of ${s.lines} lines short</span><span class="dflss-num">${money(s.value)}</span></button><div class="dflss-lines" hidden></div>`;
  const lineRow = (l) => `<div class="dflss-row s4"><span><b>${esc(l.item || l.sku)}</b><small>order ${esc(l.order)}${l.open == null ? '' : num(l.open) > 0 ? ' &middot; ' + qty(l.open) + ' still open on the order' : ' &middot; no longer open on the order'}${l.note ? ' &middot; ' + esc(l.note) : ''}</small></span>` +
    `${stockCells(l.stock)}<span></span><span class="dflss-num">${qty(l.went)} of ${qty(l.planned)}<small>${money(l.value)}</small></span></div>`;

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
      const floor = S.all ? S.floor : S.floor.filter((f) => f.key), t = totals(S.sum, !S.all);
      const floorV = floor.reduce((a, f) => a + num(f.value), 0), ships = S.sum.shipments || [];
      const when = S.days === 1 ? 'today' : 'last ' + S.days + ' days';
      const stats = [
        ['On the floor', floor.length, floor.length ? money(floorV) + ' to fix' : 'nothing short'],
        ['Gone short', t.shortShips, 'of ' + t.ships + ' shipments'],
        ['Left off', money(t.short), t.pct + '% of value']];
      const whoLong = S.all ? 'All customers' : 'Key and Chain customers';
      const top = (title) => band(title, `${when.charAt(0).toUpperCase() + when.slice(1)} &middot; from the Logistics Hub`, stats);
      const floorHTML = (list) => list.length ? th('Item and customer', 'At 71', 'Elsewhere', 'Status', 'Picked') + list.map(floorRow).join('') : '<div class="dflss-empty">Nothing recorded short on loads waiting to be confirmed.</div>';
      const shipHTML = (list) => list.length ? th('Customer', 'Lines', 'Value short') + list.map(shipRow).join('') : '<div class="dflss-empty">No confirmed shipments left short in this period.</div>';

      const at = S.sum.stock_at ? new Date(S.sum.stock_at).toLocaleString('en-GB', { weekday: 'short', hour: 'numeric', minute: '2-digit', hour12: true, timeZone: 'America/Jamaica' }) : '';
      const note = at ? `<p class="dflss-note">Stock is what Acumatica shows as available now (updated ${esc(at)}), not at the time of picking.</p>` : '';

      if (compact) {
        el.innerHTML = `<section class="dflss-card">${head('What was ordered but did not go on the truck', `<a class="dflss-more" href="${PAGE}">See all &rarr;</a>`)}` +
          `<div class="dflss-box">${top(whoLong)}` +
          (floor.length ? sec('Can still be fixed', 'load not yet confirmed') + floorHTML(floor.slice(0, 4)) : '') +
          sec('Biggest gone short today') + shipHTML(ships.slice(0, 4)) + note + '</div></section>';
        return;
      }
      const btn = (attr, val, label, on) => `<button type="button" data-dflss-${attr}="${val}" aria-pressed="${on}">${label}</button>`;
      const seg = (inner) => `<div class="dflss-seg">${inner}</div>`;
      const bar = '<div class="dflss-bar">' + seg([[1, 'Today'], [7, '7 days'], [30, '30 days']].map((d) => btn('days', d[0], d[1], S.days === d[0])).join('')) +
        seg(btn('all', '0', 'Key &amp; Chain', !S.all) + btn('all', '1', 'All customers', S.all)) +
        seg(btn('view', 'ships', 'Shipments', S.view === 'ships') + btn('view', 'items', 'Repeat items', S.view === 'items')) + '</div>';
      let body;
      if (S.view === 'items') {
        const items = (S.sum.items || []).map((i) => `<div class="dflss-row s4"><span><b>${esc(i.item || i.sku)}</b><small>${esc(i.sku)} &middot; ${i.key_times} of these on Key &amp; Chain</small></span>${stockCells(i.stock)}<span class="dflss-pill">short ${i.times} times</span><span class="dflss-num">${money(i.value)}</span></div>`).join('');
        body = sec('Items to count', 'most often short, all customers') + (items ? th('Item', 'At 71', 'Elsewhere', 'How often', 'Value short') + items : '<div class="dflss-empty">Nothing short in this period.</div>');
      } else {
        body = sec('Still on the floor', 'load not yet confirmed: find stock or call the customer') + floorHTML(floor) +
          sec('Gone short', 'biggest value first, click a shipment for the items') + shipHTML(ships);
      }
      el.innerHTML = `<section class="dflss-card">${head('What was ordered but did not go on the truck')}${bar}<div class="dflss-box">${top(whoLong)}${body}${note}</div></section>`;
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
        try { box.innerHTML = th('Item', 'At 71', 'Elsewhere', '', 'Went') + (await opts.rpc('lines', { days: S.days, shipment: d.dflssShip })).map(lineRow).join(''); box.dataset.loaded = '1'; }
        catch (err) { box.innerHTML = '<div class="dflss-empty">Could not load the items. Click again to retry.</div>'; }
      }
    });
    load();
    return { reload: load };
  }
  window.DFL_SHORTS = { mount };
})();
