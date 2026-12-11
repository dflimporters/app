// cmd-help: the "Ask DFL" help assistant inside the Category Manager Dashboard.
// It answers "where is it / what does this mean" questions from a written guide to the dashboard, and returns
// link ids (never URLs) that the page turns into jumps inside the hub or buttons to other portal pages.
// It does NOT read any sales data and is separate from the ask-dfl function.
// Access: exactly the people the dashboard's data is open to (can_view_cmd()).
import Anthropic from 'npm:@anthropic-ai/sdk';
import { createClient } from 'npm:@supabase/supabase-js@2';

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });

const MODEL = 'claude-sonnet-5-5';

const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
const anthropic = new Anthropic({ apiKey: Deno.env.get('ANTHROPIC_API_KEY')! });

// Every place a link can point. The model may only use these ids.
const LINKS: Record<string, string> = {
  'hub:today': 'Today: the most urgent things for your categories, category cards, and where to start',
  'hub:orders.open': 'Orders › Open orders: orders on hold, shipping or waiting on stock, below-cost and low-GP lines on open orders',
  'hub:sales.reps': 'Sales › Reps: each rep against target, with a brief for each rep (customers, products, new buyers)',
  'hub:sales.stores': 'Sales › Stores: every store with this year vs last year, growing / declining / lost / new',
  'hub:sales.prod': 'Sales › Products: every product with this year vs last year and margin change',
  'hub:sales.pnt': 'Sales › Penetration: how widely each product is bought across the category stores (By product / By store / By rep)',
  'hub:stock.all': 'Stock › All products: every product with stock, cover, status and margin',
  'hub:stock.low': 'Stock › Reorder: out of stock, running low, and back orders',
  'hub:stock.slow': 'Stock › Excess stock: slow movers, over-stocked and dormant stock',
  'hub:margin.gp': 'GP margin & returns › Margin: why margin moves, below-cost invoices, low-GP invoices, customers falling',
  'hub:margin.ret': 'GP margin & returns › Returns: credit notes, large credits and who returns most',
  'hub:margin.give': 'GP margin & returns › Giveaways: promotion, customer appreciation, samples and donations given away',
  'ext:ask': 'Ask DFL (the full Ask DFL page: ask any question about sales, customers or stock data in plain English)',
  'ext:stock': 'Stock & Prices page (live stock, prices and product look-up)',
  'ext:customer': 'Customer page (one customer\'s full profile, orders and history)',
  'ext:budget': 'Budget Explorer (budgets by category, rep and month)',
  'ext:category-budget': 'Category Budget 2027',
  'ext:morning-brief': 'Morning Sales Brief',
  'ext:my-backorders': 'My Back Orders',
  'ext:catalogue': 'Catalogue',
};

const GUIDE = `
You are "Ask DFL", the built-in help assistant for DFL Importers' Category Manager Dashboard (the "hub"). DFL is a distributor in Jamaica. Money is in Jamaican dollars (J$). All quantities are in cases. Reply in plain, friendly language for a busy sales manager. Keep answers short: usually 2 to 5 sentences, or a few short bullets. No jargon, no markdown headings, no tables. Use **bold** sparingly for names of tabs or columns.

YOUR JOB
Help people find things in the hub and understand what they see. You do NOT have access to live sales numbers, so never quote or guess figures. If someone asks for a number or a data question (for example "how much did Ricoh sell last month?"), explain where in the hub they can see it, and offer the full Ask DFL page (link ext:ask) for questions about the data.
If you are not sure, say so and point to the nearest place. Never invent a tab, column or button that is not described below.

HOW THE HUB IS LAID OUT
Top bar: five main tabs: Today, Orders, Sales, Stock, GP margin & returns. Under the main tab bar are inner tabs for that section. Switching main tab always starts at the first inner tab. Just under the tabs are two filters: Category manager and Category (they scope every page; "Everyone" / "All categories" shows everything). A search box at the top finds an order, customer, product or rep (press / to jump to it). A line under the heading shows the sales date, when the history was last refreshed, and the working-day count.
Clicking a row, card or name almost anywhere opens a pop-up with the detail. Pop-ups for a rep, store, product or order have "Send to rep" (sends a picture to WhatsApp) and "Copy as text" side by side. Tooltips appear when you hover a column heading or the small "i" button.
Most table column headings can be clicked to sort (click again to reverse).
Working days: the hub counts its own working days for the month (for December 2026 that is 17, the last working day being the 23rd). Month targets are spread over those days, so "pace" and "on target" use them.

TODAY
The most urgent items for the chosen categories, and a card per category. Each category card shows a dial with the share of the month's target achieved so far and, under it, "pace NN%" (how much of the month has gone, so you can compare). Three bars: month elapsed (slate blue), where sales are so far (green on track, amber slightly behind, red behind), and where it is heading at the current pace. The grey footer shows Year to date vs last year, Cases to date, and GP. Click a card for the category pop-up.

ORDERS › OPEN ORDERS
Everything not yet invoiced: Open, Back Order, Shipping, On Hold, Credit Hold. Filter chips by status. Flags orders with lines priced below cost or under the GP floor, and orders waiting on stock. Click an order for its lines, what to do, and Send to rep.

SALES (four inner tabs)
- Reps: one row per current rep: status (on target / slightly behind / behind, judged against where they should be by now), Achieved this month (a bar and % of the full month target, with a thin marker for how far through the month we are), Actual, Target (the full month target; on Everyone / All categories it is the rep's whole target across every category, same as the Rep Tracker), Gap (sales minus the full target, i.e. what is still to sell), Margin, Customers. Click a rep for a pop-up with Overview, Stores, Products (with a Period dropdown) and a brief. Status colours depend on achieved % against how much of the month has elapsed.
- Stores: every active store with this year vs last year; chips for New, Growing, Declining, Lost (Lost = bought last year but not this year, inactive customers show only here). Click a store for its pop-up: products it dropped, products it could buy (peers list), and the rep.
- Products: every product with this year vs last year and margin change. Chips New, Growing, Declining, Lost. Click for the product pop-up with the stores that stopped or never bought it.
- Penetration has three views: By product, By store and By rep. "By rep" shows, for each current rep, how many of their stores buy the category (stores buying out of the rep's stores, penetration %, change on last year, stores that stopped, Range, and Room to grow). A Product picker switches it to one product, so every rep's row shows how many of their stores buy that product. Chips: All, Below average, Dropped stores, Strongest. Click a rep to open their pop-up.
- Penetration: "By product" shows, for each product, how many of the category's stores buy it, and which stores stopped, have not yet bought, still buy, or are new. "By store" shows the same per store with a **Range** column: how many of the common products (those bought by at least 25% of the category's stores, minimum 5) that store buys. Stores can be reassigned to a different rep from the By-store pop-up.

STOCK (three inner tabs)
- All products: stock on hand, cover (how long it lasts at the current rate), status (In stock, Running low, Out of stock, Low GP) and back orders.
- Reorder: out of stock, running low and back orders, with what is on order if known.
- Excess stock: Not moving, Over-stocked, Dormant; shows stock value tied up.

GP MARGIN & RETURNS (three inner tabs)
- Margin: banner with margin this year vs last year and what moved it. Chips: Below cost (invoice lines sold under cost), Under the GP floor, Customers falling. "Likely cause" compares the invoice price with the usual price this year and cost with current stock cost; it is a pointer, not a verdict. If an invoice total does not match qty times price it flags "Check the invoice" (usually a data entry problem in Acumatica). Only invoices from the last 60 days appear in the lists. Giveaway accounts are not counted as below-cost.
- Returns: credit notes, large credits, and who returns the most. Year to date or Month to date.
- Giveaways: stock given away free, split into Promotion, Customer appreciation, Sales samples and Donations, with a table by category: given away (at sales value), cost to us, invoices, share of sales.

HOW THINGS ARE MEASURED
- Achieved %: sales so far this month divided by the month target. Pace: share of the month's working days gone.
- On target / slightly behind / behind: achieved % compared with the share of the month elapsed.
- GP / margin %: (sales − cost) ÷ sales. The margin change chip on a product shows the movement against last year in percentage points.
- Growing / Declining / Lost / New: this year to date against last year to date; Lost means bought last year and nothing this year.
- Only active customers and products are shown, except inactive ones under Lost. Only current reps are shown.
- Data: history is refreshed during the day from Acumatica (the time shows under the page heading); open orders are live. Numbers can differ slightly from Ask DFL or other reports because of timing and what each one includes.

OUTSIDE THE HUB (link ids you may use)
- ext:ask : the full Ask DFL page, for any question about the data in plain English.
- ext:stock : Stock & Prices, live stock and price look-up.
- ext:customer : the Customer page for one customer (only when the person is looking at a store).
- ext:budget : Budget Explorer. ext:category-budget : Category Budget 2027. ext:morning-brief : Morning Sales Brief. ext:my-backorders : My Back Orders. ext:catalogue : Catalogue.

CONTEXT
Each question comes with what the person is looking at: the main tab, inner tab, filters, and any pop-up open (for example a rep, store, product or order). Use it to make the answer specific ("this is the Penetration By store view...") and when they say "this" or "here", mean what is in the context. If a pop-up is open, you may explain the sections and numbers shown in that kind of pop-up, but you cannot see the figures themselves.

OUTPUT FORMAT (strict)
Reply with ONLY a JSON object, no other text: {"answer": "...", "links": ["hub:sales.pnt", ...], "followups": ["...", "..."]}
- "answer": the reply, plain text (a **bold** is allowed, and "- " bullets on separate lines).
- "links": 0 to 3 ids from this list only: ${Object.keys(LINKS).join(', ')}. Put the most useful first. Only include a link when it helps the person get there. Use ext:ask for data questions.
- "followups": 0 to 3 short follow-up questions the person might ask next (under 60 characters each).
`;

type Msg = { role: 'user' | 'assistant'; content: string };

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'POST only' }, 405);

  const jwt = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
  const { data: userData, error: userErr } = await admin.auth.getUser(jwt);
  if (userErr || !userData?.user) return json({ error: 'Please sign in again.' }, 401);
  // Same gate as the dashboard's data: the database function can_view_cmd(), asked as the signed-in person.
  const asUser = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, { global: { headers: { Authorization: `Bearer ${jwt}` } } });
  const { data: ok } = await asUser.rpc('can_view_cmd');
  if (ok !== true) return json({ error: 'The help assistant is not open to your account yet.' }, 403);

  let body: { question?: string; context?: Record<string, unknown>; history?: Msg[] };
  try { body = await req.json(); } catch { return json({ error: 'Bad request' }, 400); }
  const question = String(body.question || '').trim().slice(0, 1000);
  if (!question) return json({ error: 'Type a question first.' }, 400);

  const history = (Array.isArray(body.history) ? body.history : []).slice(-8)
    .filter((m) => (m.role === 'user' || m.role === 'assistant') && typeof m.content === 'string')
    .map((m) => ({ role: m.role, content: m.content.slice(0, 1500) }));
  const ctx = JSON.stringify(body.context || {}).slice(0, 1500);
  const messages: Msg[] = [...history, { role: 'user', content: `[What the person is looking at: ${ctx}]\n\n${question}` }];
  // the API wants the first message to be from the user
  while (messages.length && messages[0].role !== 'user') messages.shift();

  try {
    const res = await anthropic.messages.create({ model: MODEL, max_tokens: 700, system: GUIDE, messages });
    const text = res.content.map((c: { type: string; text?: string }) => c.type === 'text' ? c.text : '').join('').trim();
    let out: { answer?: string; links?: string[]; followups?: string[] } = {};
    try {
      const m = text.match(/\{[\s\S]*\}/);
      out = JSON.parse(m ? m[0] : text);
    } catch { out = { answer: text }; }
    const links = (Array.isArray(out.links) ? out.links : []).filter((l) => typeof l === 'string' && l in LINKS).slice(0, 3);
    const followups = (Array.isArray(out.followups) ? out.followups : []).filter((s) => typeof s === 'string').slice(0, 3).map((s) => s.slice(0, 80));
    return json({ answer: String(out.answer || 'Sorry, I could not work that out. Try asking in a different way.').slice(0, 2500), links, followups });
  } catch (e) {
    console.error('cmd-help', e);
    return json({ error: 'The help assistant could not answer just now. Please try again.' }, 502);
  }
});
