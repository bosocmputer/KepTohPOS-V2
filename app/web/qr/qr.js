const GUEST_NAME_KEY = 'keptoh_qr_guest_name';
const BASE_POLL_MS = 3500;
const MAX_POLL_MS = 15000;

const SERVICE_OPTIONS = [
  { kind: 'soup', label: 'เติมน้ำซุป', icon: 'flame', fallback: '🍲' },
  { kind: 'grill', label: 'เปลี่ยนเตา/กระทะ', icon: 'sparkles', fallback: '🔥' },
  { kind: 'staff', label: 'เรียกพนักงาน', icon: 'bell-ring', fallback: '🔔' },
  { kind: 'bill', label: 'ขอเช็กบิล', icon: 'receipt-text', fallback: '🧾' },
];

const STATUS_META = {
  pending: { label: 'รอรับออเดอร์', cls: 'pending' },
  preparing: { label: 'กำลังทำ', cls: 'preparing' },
  served: { label: 'เสิร์ฟแล้ว', cls: 'served' },
  cancelled: { label: 'ยกเลิก', cls: 'cancelled' },
};

const app = {
  token: '',
  supabaseUrl: '',
  supabaseAnonKey: '',
  isDemo: false,
  demoState: null,
  state: null,
  serverOffsetMs: 0,
  activeTab: 'order',
  selectedCategory: '__ALL__',
  guestName: '',
  pendingItemIds: new Set(),
  pendingServiceKinds: new Set(),
  recentServiceAt: new Map(),
  isSubmitting: false,
  isFetching: false,
  consecutiveErrors: 0,
  pollTimer: null,
  clockTimer: null,
};

const dom = {};

function $(id) {
  return document.getElementById(id);
}

function escapeHtml(value) {
  if (value === null || value === undefined) return '';
  return String(value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function refreshIcons() {
  if (window.lucide && typeof window.lucide.createIcons === 'function') {
    window.lucide.createIcons();
  }
}

function loadGuestName() {
  try {
    return (window.localStorage.getItem(GUEST_NAME_KEY) || '').trim();
  } catch {
    return '';
  }
}

function saveGuestName(name) {
  const cleaned = String(name || '').trim().slice(0, 24);
  app.guestName = cleaned;
  try {
    if (cleaned) {
      window.localStorage.setItem(GUEST_NAME_KEY, cleaned);
    } else {
      window.localStorage.removeItem(GUEST_NAME_KEY);
    }
  } catch {
    // Ignore storage errors in private browsing mode.
  }
  renderNicknamePill();
}

function resolveTokenAndConfig() {
  const params = new URLSearchParams(window.location.search);
  const pathMatch = window.location.pathname.match(/^\/qr\/([^/]+)\/?$/);
  let pathToken = '';
  if (pathMatch && pathMatch[1]) {
    try {
      pathToken = decodeURIComponent(pathMatch[1]).trim();
    } catch {
      pathToken = pathMatch[1].trim();
    }
    if (/\.[a-zA-Z0-9]+$/.test(pathToken)) {
      pathToken = '';
    }
  }

  const queryToken = (params.get('t') || params.get('token') || '').trim();
  app.token = pathToken || queryToken;

  const globalCfg = (window.KEPTOH_QR_CONFIG && typeof window.KEPTOH_QR_CONFIG === 'object')
    ? window.KEPTOH_QR_CONFIG
    : {};
  let supabaseUrl = String(globalCfg.supabaseUrl || '').trim();
  let supabaseAnonKey = String(globalCfg.supabaseAnonKey || '').trim();

  if (!supabaseUrl && !supabaseAnonKey) {
    supabaseUrl = (params.get('supabaseUrl') || '').trim();
    supabaseAnonKey = (params.get('anonKey') || '').trim();
  }

  app.supabaseUrl = supabaseUrl.replace(/\/+$/, '');
  app.supabaseAnonKey = supabaseAnonKey;

  const demoFlag = params.get('demo') === '1';
  app.isDemo = demoFlag && (!app.token || !app.supabaseUrl || !app.supabaseAnonKey);
}

function createDemoState() {
  const now = Date.now();
  const openedAt = new Date(now - 18 * 60 * 1000).toISOString();
  const eatUntil = new Date(now + 72 * 60 * 1000).toISOString();
  const lastOrderAt = new Date(now + 57 * 60 * 1000).toISOString();
  return {
    valid: true,
    reason: null,
    server_now: new Date(now).toISOString(),
    shop_id: 'demo-shop',
    shop_name: 'ชาบูเก็บโต๊ะ ทองหล่อ',
    session_id: 'demo-session',
    table_name: 'T01',
    package_id: 'pkg-premium',
    package_name: 'บุฟเฟต์พรีเมียม 399',
    opened_at: openedAt,
    time_limit_min: 90,
    eat_until: eatUntil,
    last_order_cutoff_min: 15,
    last_order_at: lastOrderAt,
    last_order_closed: false,
    menu_items: [
      { id: 'm1', category: 'เนื้อวัวพรีเมียม', name: 'เนื้อริบอายสไลซ์', description: 'มันแทรกกำลังดี นุ่มละลายในปาก', image_url: '/images/templates/ribeye-beef-slice.webp', price_extra: 0, max_per_round: 5, available: true, sort_order: 1 },
      { id: 'm2', category: 'หมูและเบคอน', name: 'หมูสามชั้นคุโรบูตะ', description: 'นุ่มฉ่ำ ไม่เหนียว สไลซ์บางกำลังดี', image_url: '/images/templates/pork-belly-slice.webp', price_extra: 0, max_per_round: 6, available: true, sort_order: 2 },
      { id: 'm3', category: 'หมูและเบคอน', name: 'สันคอหมูสไลซ์', description: 'เนื้อนุ่มแทรกมัน จุ่มซุปดำลงตัว', image_url: '/images/templates/pork-neck-slice.webp', price_extra: 0, max_per_round: 6, available: true, sort_order: 3 },
      { id: 'm4', category: 'หมูและเบคอน', name: 'เบคอนรมควัน (สั่งเพิ่ม)', description: 'หอมกลิ่นรมควัน จานพิเศษ', image_url: '/images/templates/smoked-bacon.webp', price_extra: 5900, max_per_round: 3, available: true, sort_order: 4 },
      { id: 'm5', category: 'ทะเลสด', name: 'กุ้งขาวแกะเปลือก', description: 'สดเด้งพร้อมทาน', image_url: '/images/templates/fresh-shrimp.webp', price_extra: 0, max_per_round: 4, available: true, sort_order: 5 },
      { id: 'm6', category: 'ทะเลสด', name: 'ปลาหมึกสด', description: 'ของหมดชั่วคราว', image_url: '/images/templates/fresh-squid.webp', price_extra: 0, max_per_round: 3, available: false, sort_order: 6 },
      { id: 'm7', category: 'ลูกชิ้นและของทานเล่น', name: 'ลูกชิ้นรวม', description: 'ลูกชิ้นหมู ปลา เต้าหู้ปลา', image_url: '/images/templates/mixed-meatballs.webp', price_extra: 0, max_per_round: 4, available: true, sort_order: 7 },
      { id: 'm8', category: 'ลูกชิ้นและของทานเล่น', name: 'เต้าหู้ชีส (สั่งเพิ่ม)', description: 'ไส้ชีสเยิ้มเต็มคำ', image_url: '/images/templates/cheese-tofu.webp', price_extra: 3900, max_per_round: 3, available: true, sort_order: 8 },
      { id: 'm9', category: 'ผักและเส้น', name: 'ชุดผักรวม', description: 'ผักกาดขาว ผักบุ้ง ข้าวโพดหวาน', image_url: '/images/templates/mixed-veggies.webp', price_extra: 0, max_per_round: 4, available: true, sort_order: 9 },
      { id: 'm10', category: 'ผักและเส้น', name: 'เห็ดเข็มทอง', description: 'สดกรอบ ล้างสะอาดพร้อมจุ่ม', image_url: '/images/templates/enoki-mushroom.webp', price_extra: 0, max_per_round: 4, available: true, sort_order: 10 },
      { id: 'm11', category: 'ผักและเส้น', name: 'วุ้นเส้นสด', description: 'เหนียวนุ่ม ซึมน้ำซุปดี', image_url: '/images/templates/glass-noodles.webp', price_extra: 0, max_per_round: 4, available: true, sort_order: 11 },
      { id: 'm12', category: 'น้ำจิ้ม', name: 'น้ำจิ้มสุกี้-ซีฟู้ด', description: 'สูตรเด็ดประจำร้าน พร้อมพริกกระเทียมมะนาว', image_url: '/images/templates/suki-seafood-sauce.webp', price_extra: 0, max_per_round: 4, available: true, sort_order: 12 },
    ],
    cart_items: [
      { menu_item_id: 'm1', name: 'เนื้อริบอายสไลซ์', category: 'เนื้อวัวพรีเมียม', price_extra: 0, qty: 2, updated_by: 'มิน', updated_at: new Date(now - 60000).toISOString() },
    ],
    orders: [
      {
        id: 'ord-1',
        order_no: 1,
        status: 'preparing',
        submitted_by: 'บอส',
        note: 'น้ำซุปดำ + หม่าล่าเผ็ดน้อย',
        created_at: new Date(now - 8 * 60 * 1000).toISOString(),
        updated_at: new Date(now - 5 * 60 * 1000).toISOString(),
        items: [
          { id: 'oi-1', menu_item_id: 'm2', item_name: 'หมูสามชั้นคุโรบูตะ', category: 'หมูและเบคอน', qty: 3, price_extra: 0 },
          { id: 'oi-2', menu_item_id: 'm9', item_name: 'ชุดผักรวม', category: 'ผักและเส้น', qty: 1, price_extra: 0 },
        ],
      },
    ],
    open_service_requests: [],
  };
}

async function handleDemoRpc(fn, body) {
  await new Promise((resolve) => setTimeout(resolve, 180));
  if (!app.demoState) app.demoState = createDemoState();
  const s = app.demoState;
  s.server_now = new Date().toISOString();

  if (fn === 'get_qr_session_state') {
    return JSON.parse(JSON.stringify(s));
  }

  if (fn === 'update_qr_cart_item') {
    const item = s.menu_items.find((m) => m.id === body.p_menu_item_id);
    if (!item || !item.available) {
      throw new Error('รายการนี้หมดชั่วคราว');
    }
    const existing = s.cart_items.find((c) => c.menu_item_id === item.id);
    const nextQty = (existing ? existing.qty : 0) + Number(body.p_delta || 0);
    if (nextQty <= 0) {
      s.cart_items = s.cart_items.filter((c) => c.menu_item_id !== item.id);
    } else {
      const capped = item.max_per_round > 0 ? Math.min(nextQty, item.max_per_round) : nextQty;
      if (existing) {
        existing.qty = capped;
        existing.updated_by = body.p_guest_name || existing.updated_by || null;
        existing.updated_at = new Date().toISOString();
      } else {
        s.cart_items.push({
          menu_item_id: item.id,
          name: item.name,
          category: item.category,
          price_extra: item.price_extra,
          qty: capped,
          updated_by: body.p_guest_name || null,
          updated_at: new Date().toISOString(),
        });
      }
    }
    return { cart_items: JSON.parse(JSON.stringify(s.cart_items)) };
  }

  if (fn === 'submit_qr_cart') {
    if (!s.cart_items.length) throw new Error('ตะกร้าว่างอยู่');
    const nextNo = s.orders.reduce((max, o) => Math.max(max, Number(o.order_no || 0)), 0) + 1;
    const nowIso = new Date().toISOString();
    const created = {
      id: `ord-${nextNo}`,
      order_no: nextNo,
      status: 'pending',
      submitted_by: body.p_guest_name || null,
      note: body.p_note || null,
      created_at: nowIso,
      updated_at: nowIso,
      items: s.cart_items.map((c, idx) => ({
        id: `oi-${nextNo}-${idx}`,
        menu_item_id: c.menu_item_id,
        item_name: c.name,
        category: c.category,
        qty: c.qty,
        price_extra: c.price_extra,
      })),
    };
    s.orders.unshift(created);
    s.cart_items = [];
    return JSON.parse(JSON.stringify(created));
  }

  if (fn === 'request_qr_service') {
    const existing = s.open_service_requests.find((r) => r.kind === body.p_kind);
    if (existing) {
      return { ...existing, deduplicated: true };
    }
    const req = {
      id: `svc-${Date.now()}`,
      kind: body.p_kind,
      status: 'open',
      created_at: new Date().toISOString(),
      deduplicated: false,
    };
    s.open_service_requests.push(req);
    return { ...req };
  }

  throw new Error('ไม่พบคำสั่งที่ต้องการ');
}

function mapFriendlyRpcError(rawMessage) {
  const msg = String(rawMessage || '').toLowerCase();
  if (msg.includes('last_order') || msg.includes('cutoff')) {
    return 'หมดเวลาสั่งอาหาร (Last Order) แล้วครับ';
  }
  if (msg.includes('closed') || msg.includes('expired')) {
    return 'โต๊ะนี้ปิดการสั่งอาหารแล้ว กรุณาติดต่อพนักงาน';
  }
  if (msg.includes('max_per_round') || msg.includes('quota') || msg.includes('limit')) {
    return 'ครบจำนวนสูงสุดต่อรอบสำหรับเมนูนี้แล้วครับ';
  }
  if (msg.includes('unavailable') || msg.includes('sold_out') || msg.includes('available')) {
    return 'รายการนี้หมดชั่วคราวครับ';
  }
  if (msg.includes('empty')) {
    return 'ยังไม่มีรายการอาหารในตะกร้าครับ';
  }
  return 'ไม่สามารถทำรายการได้ในขณะนี้ กรุณาลองใหม่อีกครั้ง';
}

async function callRpc(fn, body) {
  if (app.isDemo) {
    return handleDemoRpc(fn, body);
  }

  const endpoint = `${app.supabaseUrl}/rest/v1/rpc/${fn}`;
  let response;
  try {
    response = await fetch(endpoint, {
      method: 'POST',
      headers: {
        apikey: app.supabaseAnonKey,
        Authorization: `Bearer ${app.supabaseAnonKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(body),
    });
  } catch {
    const err = new Error('ไม่สามารถเชื่อมต่ออินเทอร์เน็ตได้');
    err.isNetwork = true;
    throw err;
  }

  let data = null;
  try {
    data = await response.json();
  } catch {
    data = null;
  }

  if (!response.ok) {
    const rawMsg = (data && (data.message || data.hint || data.error)) || '';
    const err = new Error(mapFriendlyRpcError(rawMsg));
    err.status = response.status;
    throw err;
  }

  return data;
}

function syncedNowMs() {
  return Date.now() + app.serverOffsetMs;
}

function isOrderingClosed() {
  const s = app.state;
  if (!s) return true;
  if (s.last_order_closed) return true;
  const now = syncedNowMs();
  if (s.last_order_at) {
    const cutoff = Date.parse(s.last_order_at);
    if (!Number.isNaN(cutoff) && now >= cutoff) return true;
  }
  if (s.time_limit_min > 0 && s.eat_until) {
    const end = Date.parse(s.eat_until);
    if (!Number.isNaN(end) && now >= end) return true;
  }
  return false;
}

function isTimeExpired() {
  const s = app.state;
  if (!s || !s.time_limit_min || s.time_limit_min <= 0 || !s.eat_until) return false;
  const end = Date.parse(s.eat_until);
  return !Number.isNaN(end) && syncedNowMs() >= end;
}

function formatBaht(satang) {
  const value = Number(satang || 0);
  if (value <= 0) return '0';
  const baht = value / 100;
  return value % 100 === 0
    ? baht.toLocaleString('th-TH', { maximumFractionDigits: 0 })
    : baht.toLocaleString('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
}

function formatDuration(ms) {
  const totalSeconds = Math.max(0, Math.floor(ms / 1000));
  const hrs = Math.floor(totalSeconds / 3600);
  const mins = Math.floor((totalSeconds % 3600) / 60);
  const secs = totalSeconds % 60;
  const pad = (n) => String(n).padStart(2, '0');
  return `${pad(hrs)}:${pad(mins)}:${pad(secs)}`;
}

function formatTimeHHMM(isoString) {
  if (!isoString) return '';
  const dt = new Date(isoString);
  if (Number.isNaN(dt.getTime())) return '';
  return dt.toLocaleTimeString('th-TH', { hour: '2-digit', minute: '2-digit', hour12: false });
}

function showToast(message, variant = 'default') {
  const el = document.createElement('div');
  el.className = `toast${variant !== 'default' ? ` ${variant}` : ''}`;
  el.textContent = message;
  dom.toastContainer.appendChild(el);
  setTimeout(() => {
    el.remove();
  }, 3000);
}

function showErrorScreen(reason, options = {}) {
  stopPolling();
  stopClock();
  dom.loadingView.classList.add('hidden');
  dom.appView.classList.add('hidden');
  dom.errorView.classList.remove('hidden');

  if (reason === 'closed' || reason === 'expired') {
    dom.errorTitle.textContent = 'ปิดการสั่งอาหารแล้ว';
    dom.errorMessage.textContent = 'โต๊ะนี้ปิดการสั่งอาหารแล้ว กรุณาติดต่อพนักงาน';
    dom.errorRetryBtn.classList.add('hidden');
  } else if (reason === 'network') {
    dom.errorTitle.textContent = 'เชื่อมต่อไม่ได้ชั่วคราว';
    dom.errorMessage.textContent = 'กรุณาตรวจสอบสัญญาณอินเทอร์เน็ต แล้วลองใหม่อีกครั้ง';
    dom.errorRetryBtn.classList.remove('hidden');
  } else if (reason === 'unconfigured') {
    dom.errorTitle.textContent = 'ระบบยังไม่พร้อมใช้งาน';
    dom.errorMessage.textContent = 'ระบบสั่งอาหารผ่าน QR ยังไม่ได้ตั้งค่าการเชื่อมต่อ กรุณาติดต่อพนักงาน';
    dom.errorRetryBtn.classList.add('hidden');
  } else {
    dom.errorTitle.textContent = options.title || 'ไม่พบลิงก์สั่งอาหาร';
    dom.errorMessage.textContent = options.message
      || 'ไม่พบลิงก์สั่งอาหาร หรือ QR โค้ดนี้หมดอายุแล้ว กรุณาสแกนใหม่หรือติดต่อพนักงาน';
    dom.errorRetryBtn.classList.add('hidden');
  }
  refreshIcons();
}

function openOverlay(id) {
  const el = $(id);
  if (!el) return;
  el.classList.remove('hidden');
  document.body.style.overflow = 'hidden';
  refreshIcons();
}

function closeOverlay(id) {
  const el = $(id);
  if (!el) return;
  el.classList.add('hidden');
  const anyOpen = ['cart-sheet', 'service-sheet', 'confirm-modal', 'nickname-modal']
    .some((overlayId) => !$(overlayId).classList.contains('hidden'));
  if (!anyOpen) {
    document.body.style.overflow = '';
  }
}

function getCartMap() {
  const map = new Map();
  const items = (app.state && Array.isArray(app.state.cart_items)) ? app.state.cart_items : [];
  for (const item of items) {
    map.set(item.menu_item_id, item);
  }
  return map;
}

function getMenuMap() {
  const map = new Map();
  const items = (app.state && Array.isArray(app.state.menu_items)) ? app.state.menu_items : [];
  for (const item of items) {
    map.set(item.id, item);
  }
  return map;
}

function getSortedMenuItems() {
  const items = (app.state && Array.isArray(app.state.menu_items)) ? [...app.state.menu_items] : [];
  items.sort((a, b) => Number(a.sort_order ?? 0) - Number(b.sort_order ?? 0));
  return items;
}

function getCategories(menuItems) {
  const seen = new Set();
  const cats = [];
  for (const item of menuItems) {
    const cat = String(item.category || 'เมนูอื่นๆ').trim() || 'เมนูอื่นๆ';
    if (!seen.has(cat)) {
      seen.add(cat);
      cats.push(cat);
    }
  }
  return cats;
}

function renderNicknamePill() {
  if (app.guestName) {
    dom.nicknameLabel.textContent = `ชื่อเล่น: ${app.guestName}`;
    dom.nicknameBtn.classList.add('has-name');
  } else {
    dom.nicknameLabel.textContent = 'ตั้งชื่อเล่น';
    dom.nicknameBtn.classList.remove('has-name');
  }
}

function renderHeaderAndTimer() {
  const s = app.state;
  if (!s) return;

  dom.shopName.textContent = s.shop_name || 'ร้านอาหาร';
  dom.tableBadge.textContent = `โต๊ะ ${s.table_name || '-'}`;
  dom.packageName.textContent = s.package_name || 'เมนูสั่งอาหาร';

  const openReqs = Array.isArray(s.open_service_requests) ? s.open_service_requests : [];
  dom.serviceActiveDot.classList.toggle('hidden', openReqs.length === 0);

  const ordersCount = Array.isArray(s.orders) ? s.orders.length : 0;
  dom.ordersCountBadge.textContent = String(ordersCount);
  dom.ordersCountBadge.classList.toggle('hidden', ordersCount === 0);

  renderTimerTick();
}

function renderTimerTick() {
  const s = app.state;
  if (!s) return;

  const prevClosed = dom.cutoffBanner.dataset.closed === '1';
  const closed = isOrderingClosed();
  const expired = isTimeExpired();

  dom.timerPill.classList.remove('warning', 'danger');
  if (!s.time_limit_min || s.time_limit_min <= 0 || !s.eat_until) {
    dom.timerText.textContent = 'ไม่จำกัดเวลา';
  } else {
    const remainingMs = Date.parse(s.eat_until) - syncedNowMs();
    if (remainingMs <= 0) {
      dom.timerText.textContent = 'หมดเวลาทานอาหาร';
      dom.timerPill.classList.add('danger');
    } else {
      dom.timerText.textContent = `เหลือเวลา ${formatDuration(remainingMs)}`;
      if (closed || remainingMs <= 10 * 60 * 1000) {
        dom.timerPill.classList.add('danger');
      } else if (remainingMs <= 20 * 60 * 1000) {
        dom.timerPill.classList.add('warning');
      }
    }
  }

  if (expired) {
    dom.cutoffText.textContent = 'หมดเวลาทานอาหารแล้ว ไม่สามารถสั่งเพิ่มได้';
    dom.cutoffBanner.classList.remove('hidden');
    dom.cutoffBanner.dataset.closed = '1';
  } else if (closed) {
    dom.cutoffText.textContent = 'หมดเวลาสั่งอาหาร (Last Order)';
    dom.cutoffBanner.classList.remove('hidden');
    dom.cutoffBanner.dataset.closed = '1';
  } else {
    dom.cutoffBanner.classList.add('hidden');
    dom.cutoffBanner.dataset.closed = '0';
  }

  // Re-render interactive controls if cutoff flipped mid-session
  if (prevClosed !== closed) {
    renderMenu();
    renderCartBarAndSheet();
  }
}

function renderTabs() {
  const isOrder = app.activeTab === 'order';
  dom.tabOrder.classList.toggle('active', isOrder);
  dom.tabOrder.setAttribute('aria-selected', String(isOrder));
  dom.tabHistory.classList.toggle('active', !isOrder);
  dom.tabHistory.setAttribute('aria-selected', String(!isOrder));

  dom.panelOrder.classList.toggle('hidden', !isOrder);
  dom.panelHistory.classList.toggle('hidden', isOrder);
}

function renderCategories(categories) {
  if (app.selectedCategory !== '__ALL__' && !categories.includes(app.selectedCategory)) {
    app.selectedCategory = '__ALL__';
  }

  const pills = [{ key: '__ALL__', label: 'ทั้งหมด' }, ...categories.map((c) => ({ key: c, label: c }))];
  dom.categoryBar.innerHTML = pills
    .map((pill) => {
      const active = app.selectedCategory === pill.key ? ' active' : '';
      return `<button type="button" class="cat-pill${active}" role="tab" aria-selected="${app.selectedCategory === pill.key}" data-cat="${escapeHtml(pill.key)}">${escapeHtml(pill.label)}</button>`;
    })
    .join('');
}

function resolveThumbUrl(rawUrl) {
  const url = String(rawUrl || '').trim();
  if (!url) return '';
  if (url.startsWith('/') || url.startsWith('https://') || url.startsWith('http://')) {
    return url;
  }
  return '';
}

function getCategoryThumbIcon(category) {
  const cat = String(category || '');
  if (/ทะเล|กุ้ง|หมึก|ปลา/.test(cat)) {
    return { icon: 'fish', fallback: '🦐' };
  }
  if (/ผัก|เห็ด|สลัด/.test(cat)) {
    return { icon: 'salad', fallback: '🥬' };
  }
  if (/น้ำจิ้ม|ซุป/.test(cat)) {
    return { icon: 'soup', fallback: '🍲' };
  }
  if (/เครื่องดื่ม|น้ำ|ชา|กาแฟ/.test(cat)) {
    return { icon: 'cup-soda', fallback: '🥤' };
  }
  return { icon: 'utensils', fallback: '🍽' };
}

function renderMenuCardHtml(item, cartItem, closed) {
  const qty = cartItem ? Number(cartItem.qty || 0) : 0;
  const maxPerRound = Number(item.max_per_round || 0);
  const isPending = app.pendingItemIds.has(item.id);
  const unavailable = item.available === false;
  const atLimit = maxPerRound > 0 && qty >= maxPerRound;
  const disableAdd = unavailable || closed || atLimit || isPending;
  const disableMinus = closed || isPending || qty <= 0;

  const imageUrl = resolveThumbUrl(item.image_url);
  const thumbIcon = getCategoryThumbIcon(item.category);
  const thumbHtml = `
    <div class="menu-thumb${imageUrl ? '' : ' is-fallback'}">
      ${imageUrl ? `<img class="menu-thumb-img" src="${escapeHtml(imageUrl)}" alt="${escapeHtml(item.name)}" loading="lazy" decoding="async">` : ''}
      <span class="menu-thumb-fallback" aria-hidden="true">
        <i data-lucide="${escapeHtml(thumbIcon.icon)}" data-fallback="${escapeHtml(thumbIcon.fallback)}" class="icon-md"></i>
      </span>
    </div>`;

  const priceHtml = Number(item.price_extra || 0) > 0
    ? `<span class="price-badge extra tabular-nums">+${escapeHtml(formatBaht(item.price_extra))} ฿</span>`
    : '<span class="price-badge included">รวมในบุฟเฟต์</span>';

  const quotaHtml = maxPerRound > 0
    ? `<span class="quota-hint tabular-nums">สูงสุด ${escapeHtml(maxPerRound)}/รอบ</span>`
    : '';

  const descHtml = item.description
    ? `<p class="menu-desc">${escapeHtml(item.description)}</p>`
    : '';

  const updatedByHtml = qty > 0 && cartItem && cartItem.updated_by
    ? `<div class="updated-by-tag"><i data-lucide="user-round" data-fallback="•" class="icon-xs"></i><span>เพิ่มโดย ${escapeHtml(cartItem.updated_by)}</span></div>`
    : '';

  const soldOutPill = unavailable ? '<span class="sold-out-pill">หมด</span>' : '';

  let controlHtml = '';
  if (qty > 0) {
    const qtyContent = isPending
      ? '<span class="spinner-inline" aria-label="กำลังอัปเดต"></span>'
      : escapeHtml(qty);
    controlHtml = `
      <div class="stepper">
        <button type="button" class="step-btn minus" data-action="delta" data-id="${escapeHtml(item.id)}" data-delta="-1" aria-label="ลดจำนวน ${escapeHtml(item.name)}" ${disableMinus ? 'disabled' : ''}>−</button>
        <span class="step-qty tabular-nums">${qtyContent}</span>
        <button type="button" class="step-btn plus" data-action="delta" data-id="${escapeHtml(item.id)}" data-delta="1" aria-label="เพิ่มจำนวน ${escapeHtml(item.name)}" ${disableAdd ? 'disabled' : ''}>+</button>
      </div>`;
  } else {
    const btnContent = isPending
      ? '<span class="spinner-inline" aria-label="กำลังเพิ่ม"></span>'
      : '<span>+ เพิ่ม</span>';
    controlHtml = `
      <button type="button" class="add-pill-btn" data-action="delta" data-id="${escapeHtml(item.id)}" data-delta="1" aria-label="เพิ่ม ${escapeHtml(item.name)}" ${disableAdd ? 'disabled' : ''}>
        ${btnContent}
      </button>`;
  }

  return `
    <article class="menu-card${qty > 0 ? ' in-cart' : ''}${unavailable ? ' sold-out' : ''}">
      ${thumbHtml}
      <div class="menu-body">
        <div class="menu-info">
          <div class="menu-name-row">
            <h3 class="menu-name">${escapeHtml(item.name)}</h3>
            ${soldOutPill}
          </div>
          ${descHtml}
          ${updatedByHtml}
        </div>
        <div class="menu-footer">
          <div class="menu-tags">
            ${priceHtml}
            ${quotaHtml}
          </div>
          <div class="menu-control">${controlHtml}</div>
        </div>
      </div>
    </article>`;
}

function renderMenu() {
  const menuItems = getSortedMenuItems();
  const categories = getCategories(menuItems);
  renderCategories(categories);

  if (menuItems.length === 0) {
    dom.menuList.innerHTML = `
      <div class="empty-box">
        <div class="empty-icon"><i data-lucide="utensils" data-fallback="🍽" class="icon-md"></i></div>
        <h3 class="empty-title">ยังไม่มีรายการอาหาร</h3>
        <p class="empty-desc">กรุณาสอบถามพนักงานเกี่ยวกับเมนูของแพ็กเกจนี้</p>
      </div>`;
    refreshIcons();
    return;
  }

  const cartMap = getCartMap();
  const closed = isOrderingClosed();
  const htmlParts = [];

  const targetCategories = app.selectedCategory === '__ALL__'
    ? categories
    : [app.selectedCategory];

  for (const cat of targetCategories) {
    const itemsInCat = menuItems.filter(
      (m) => (String(m.category || 'เมนูอื่นๆ').trim() || 'เมนูอื่นๆ') === cat,
    );
    if (!itemsInCat.length) continue;
    if (app.selectedCategory === '__ALL__') {
      htmlParts.push(`<h2 class="category-heading">${escapeHtml(cat)}</h2>`);
    }
    for (const item of itemsInCat) {
      htmlParts.push(renderMenuCardHtml(item, cartMap.get(item.id), closed));
    }
  }

  dom.menuList.innerHTML = htmlParts.join('');
  refreshIcons();
}

function renderOrders() {
  const orders = (app.state && Array.isArray(app.state.orders)) ? [...app.state.orders] : [];
  if (orders.length === 0) {
    dom.ordersList.innerHTML = `
      <div class="empty-box">
        <div class="empty-icon"><i data-lucide="receipt-text" data-fallback="🧾" class="icon-md"></i></div>
        <h3 class="empty-title">ยังไม่มีรายการที่สั่ง</h3>
        <p class="empty-desc">เลือกอาหารจากแท็บ “สั่งอาหาร” แล้วส่งเข้าครัวได้เลย</p>
      </div>`;
    refreshIcons();
    return;
  }

  orders.sort((a, b) => {
    const diffNo = Number(b.order_no || 0) - Number(a.order_no || 0);
    if (diffNo !== 0) return diffNo;
    return Date.parse(b.created_at || 0) - Date.parse(a.created_at || 0);
  });

  dom.ordersList.innerHTML = orders
    .map((order) => {
      const status = STATUS_META[order.status] || { label: order.status || 'กำลังดำเนินการ', cls: 'pending' };
      const timeStr = formatTimeHHMM(order.created_at);
      const whoStr = order.submitted_by ? ` • ส่งโดย ${escapeHtml(order.submitted_by)}` : '';
      const noteHtml = order.note
        ? `<div class="order-note-box">หมายเหตุ: ${escapeHtml(order.note)}</div>`
        : '';
      const items = Array.isArray(order.items) ? order.items : [];
      const itemsHtml = items
        .map((it) => {
          const lineExtra = Number(it.price_extra || 0) * Number(it.qty || 0);
          const extraHtml = lineExtra > 0
            ? `<span class="order-item-extra tabular-nums">+${escapeHtml(formatBaht(lineExtra))} ฿</span>`
            : '';
          return `
            <li class="order-item-row">
              <div class="order-item-left">
                <span class="order-item-qty tabular-nums">${escapeHtml(it.qty)}×</span>
                <span class="order-item-name">${escapeHtml(it.item_name || it.name)}</span>
              </div>
              ${extraHtml}
            </li>`;
        })
        .join('');

      return `
        <article class="order-card">
          <div class="order-card-head">
            <div>
              <div class="order-round tabular-nums">รอบที่ #${escapeHtml(order.order_no)}</div>
              <div class="order-time-meta tabular-nums">${escapeHtml(timeStr)}${whoStr}</div>
            </div>
            <span class="status-badge ${escapeHtml(status.cls)}">${escapeHtml(status.label)}</span>
          </div>
          ${noteHtml}
          <ul class="order-items">${itemsHtml}</ul>
        </article>`;
    })
    .join('');

  refreshIcons();
}

function renderCartBarAndSheet() {
  const items = (app.state && Array.isArray(app.state.cart_items)) ? app.state.cart_items : [];
  const totalQty = items.reduce((sum, it) => sum + Number(it.qty || 0), 0);
  const totalExtra = items.reduce((sum, it) => sum + Number(it.price_extra || 0) * Number(it.qty || 0), 0);
  const closed = isOrderingClosed();

  dom.cartBar.classList.toggle('hidden', totalQty === 0);
  dom.cartCountBadge.textContent = String(totalQty);
  if (totalExtra > 0) {
    dom.cartExtraHint.textContent = `ค่าเพิ่มเติมนอกบุฟเฟต์ +${formatBaht(totalExtra)} ฿`;
    dom.cartExtraHint.classList.remove('hidden');
  } else {
    dom.cartExtraHint.classList.add('hidden');
  }

  dom.cartTotalRow.classList.toggle('hidden', totalExtra === 0);
  dom.cartTotalExtra.textContent = `+${formatBaht(totalExtra)} ฿`;

  dom.cartSubmitBtn.disabled = totalQty === 0 || closed || app.isSubmitting;
  if (closed) {
    dom.cartSubmitBtn.textContent = 'หมดเวลาสั่งอาหารแล้ว';
  } else if (app.isSubmitting) {
    dom.cartSubmitBtn.textContent = 'กำลังส่งเข้าครัว...';
  } else {
    dom.cartSubmitBtn.innerHTML = `<i data-lucide="send" data-fallback="→" class="icon-sm"></i><span>ยืนยันส่งเข้าครัว (${escapeHtml(totalQty)} รายการ)</span>`;
  }

  if (items.length === 0) {
    dom.cartSheetItems.innerHTML = `
      <div class="empty-box">
        <h3 class="empty-title">ตะกร้ายังว่างอยู่</h3>
        <p class="empty-desc">เลือกอาหารที่ต้องการจากหน้าเมนูได้เลย</p>
      </div>`;
    refreshIcons();
    return;
  }

  const menuMap = getMenuMap();
  dom.cartSheetItems.innerHTML = items
    .map((ci) => {
      const menuItem = menuMap.get(ci.menu_item_id);
      const maxPerRound = menuItem ? Number(menuItem.max_per_round || 0) : 0;
      const unavailable = menuItem ? menuItem.available === false : false;
      const isPending = app.pendingItemIds.has(ci.menu_item_id);
      const atLimit = maxPerRound > 0 && Number(ci.qty) >= maxPerRound;
      const disablePlus = unavailable || closed || atLimit || isPending;
      const disableMinus = closed || isPending;

      const subParts = [];
      if (Number(ci.price_extra || 0) > 0) {
        subParts.push(`<span class="price-badge extra tabular-nums">+${escapeHtml(formatBaht(ci.price_extra))} ฿</span>`);
      } else {
        subParts.push('<span>รวมในบุฟเฟต์</span>');
      }
      if (ci.updated_by) {
        subParts.push(`<span>• เพิ่มโดย ${escapeHtml(ci.updated_by)}</span>`);
      }

      const qtyContent = isPending
        ? '<span class="spinner-inline" aria-label="กำลังอัปเดต"></span>'
        : escapeHtml(ci.qty);

      return `
        <div class="cart-item-row">
          <div class="cart-item-meta">
            <div class="cart-item-name">${escapeHtml(ci.name)}</div>
            <div class="cart-item-sub">${subParts.join('')}</div>
          </div>
          <div class="stepper compact">
            <button type="button" class="step-btn minus" data-action="delta" data-id="${escapeHtml(ci.menu_item_id)}" data-delta="-1" aria-label="ลดจำนวน ${escapeHtml(ci.name)}" ${disableMinus ? 'disabled' : ''}>−</button>
            <span class="step-qty tabular-nums">${qtyContent}</span>
            <button type="button" class="step-btn plus" data-action="delta" data-id="${escapeHtml(ci.menu_item_id)}" data-delta="1" aria-label="เพิ่มจำนวน ${escapeHtml(ci.name)}" ${disablePlus ? 'disabled' : ''}>+</button>
          </div>
        </div>`;
    })
    .join('');

  refreshIcons();
}

function renderServiceSheet() {
  const openReqs = (app.state && Array.isArray(app.state.open_service_requests))
    ? app.state.open_service_requests
    : [];
  const openKinds = new Set(openReqs.map((r) => r.kind));

  dom.serviceGrid.innerHTML = SERVICE_OPTIONS
    .map((opt) => {
      const isOpen = openKinds.has(opt.kind);
      const isPending = app.pendingServiceKinds.has(opt.kind);
      const statusBadge = isPending
        ? '<span class="service-card-status">กำลังแจ้ง...</span>'
        : (isOpen ? '<span class="service-card-status">แจ้งแล้ว • รอพนักงาน</span>' : '');
      return `
        <button type="button" class="service-card-btn${isOpen ? ' requested' : ''}" data-service-kind="${escapeHtml(opt.kind)}" ${isPending ? 'disabled' : ''}>
          <span class="service-card-icon">
            <i data-lucide="${escapeHtml(opt.icon)}" data-fallback="${escapeHtml(opt.fallback)}" class="icon-md"></i>
          </span>
          <span class="service-card-label">${escapeHtml(opt.label)}</span>
          ${statusBadge}
        </button>`;
    })
    .join('');

  refreshIcons();
}

function renderAll() {
  if (!app.state) return;
  dom.loadingView.classList.add('hidden');
  dom.errorView.classList.add('hidden');
  dom.appView.classList.remove('hidden');
  dom.demoBanner.classList.toggle('hidden', !app.isDemo);

  renderNicknamePill();
  renderHeaderAndTimer();
  renderTabs();
  renderMenu();
  renderOrders();
  renderCartBarAndSheet();
  renderServiceSheet();
}

async function fetchSessionState({ silent = false } = {}) {
  if (app.isFetching) return;
  app.isFetching = true;

  try {
    const data = await callRpc('get_qr_session_state', { p_token: app.token || 'demo' });
    app.consecutiveErrors = 0;
    dom.offlineBanner.classList.add('hidden');

    if (!data || data.valid !== true) {
      const reason = (data && data.reason) || 'not_found';
      showErrorScreen(reason);
      return;
    }

    if (data.server_now) {
      const serverTs = Date.parse(data.server_now);
      if (!Number.isNaN(serverTs)) {
        app.serverOffsetMs = serverTs - Date.now();
      }
    }

    app.state = data;
    renderAll();
    startClock();
  } catch (err) {
    app.consecutiveErrors += 1;
    if (!app.state && !silent) {
      showErrorScreen(err && err.isNetwork ? 'network' : 'not_found');
    } else if (app.state) {
      dom.offlineBanner.classList.remove('hidden');
    }
  } finally {
    app.isFetching = false;
  }
}

async function handleCartDelta(menuItemId, delta) {
  if (!app.state || app.pendingItemIds.has(menuItemId) || app.isSubmitting) return;
  if (isOrderingClosed()) {
    showToast('หมดเวลาสั่งอาหาร (Last Order) แล้วครับ', 'error');
    return;
  }

  app.pendingItemIds.add(menuItemId);
  renderMenu();
  renderCartBarAndSheet();

  try {
    const res = await callRpc('update_qr_cart_item', {
      p_token: app.token || 'demo',
      p_menu_item_id: menuItemId,
      p_delta: delta,
      p_guest_name: app.guestName || null,
    });
    if (res && Array.isArray(res.cart_items)) {
      app.state.cart_items = res.cart_items;
    } else {
      await fetchSessionState({ silent: true });
    }
  } catch (err) {
    showToast(err.message || 'ไม่สามารถปรับจำนวนอาหารได้', 'error');
  } finally {
    app.pendingItemIds.delete(menuItemId);
    renderMenu();
    renderCartBarAndSheet();
  }
}

function openSubmitConfirm() {
  const items = (app.state && Array.isArray(app.state.cart_items)) ? app.state.cart_items : [];
  const totalQty = items.reduce((sum, it) => sum + Number(it.qty || 0), 0);
  if (totalQty <= 0 || app.isSubmitting || isOrderingClosed()) return;

  dom.confirmTitle.textContent = `ยืนยันส่งออเดอร์ ${totalQty} รายการเข้าครัว?`;
  const note = dom.cartNoteInput.value.trim();
  dom.confirmDesc.textContent = note
    ? `หมายเหตุถึงครัว: “${note}”`
    : 'ระบบจะส่งรายการทั้งหมดในตะกร้าร่วมเข้าครัวทันที';

  dom.confirmOkBtn.disabled = false;
  dom.confirmOkBtn.textContent = 'ยืนยันส่งเลย';
  openOverlay('confirm-modal');
}

async function confirmSubmitCart() {
  if (app.isSubmitting || isOrderingClosed()) return;
  app.isSubmitting = true;
  dom.confirmOkBtn.disabled = true;
  dom.confirmOkBtn.textContent = 'กำลังส่ง...';
  dom.confirmCancelBtn.disabled = true;
  renderCartBarAndSheet();

  try {
    const note = dom.cartNoteInput.value.trim();
    const created = await callRpc('submit_qr_cart', {
      p_token: app.token || 'demo',
      p_guest_name: app.guestName || null,
      p_note: note || null,
    });

    dom.cartNoteInput.value = '';
    closeOverlay('confirm-modal');
    closeOverlay('cart-sheet');

    const orderNo = created && created.order_no ? `#${created.order_no}` : '';
    showToast(`ส่งออเดอร์รอบที่ ${orderNo} เข้าครัวแล้ว!`, 'success');

    app.activeTab = 'history';
    renderTabs();
    await fetchSessionState({ silent: true });
    window.scrollTo({ top: 0, behavior: 'smooth' });
  } catch (err) {
    closeOverlay('confirm-modal');
    showToast(err.message || 'ส่งออเดอร์ไม่สำเร็จ กรุณาลองใหม่', 'error');
    await fetchSessionState({ silent: true });
  } finally {
    app.isSubmitting = false;
    dom.confirmCancelBtn.disabled = false;
    dom.confirmOkBtn.disabled = false;
    dom.confirmOkBtn.textContent = 'ยืนยันส่งเลย';
    renderCartBarAndSheet();
  }
}

async function handleServiceRequest(kind) {
  if (!app.state || app.pendingServiceKinds.has(kind)) return;

  const option = SERVICE_OPTIONS.find((o) => o.kind === kind);
  const label = option ? option.label : 'บริการ';

  const alreadyOpen = Array.isArray(app.state.open_service_requests)
    && app.state.open_service_requests.some((r) => r.kind === kind);
  const lastTapAt = app.recentServiceAt.get(kind) || 0;
  if (alreadyOpen || Date.now() - lastTapAt < 5000) {
    showToast(`แจ้ง “${label}” ไว้แล้ว กำลังรอพนักงานครับ`);
    return;
  }

  app.pendingServiceKinds.add(kind);
  renderServiceSheet();

  try {
    const res = await callRpc('request_qr_service', {
      p_token: app.token || 'demo',
      p_kind: kind,
    });
    app.recentServiceAt.set(kind, Date.now());
    if (res && res.deduplicated) {
      showToast(`แจ้ง “${label}” ไว้แล้ว กำลังรอพนักงานครับ`);
    } else {
      showToast(`ส่งคำขอ “${label}” ให้พนักงานแล้ว!`, 'success');
    }
    if (res && res.kind && !app.state.open_service_requests.some((r) => r.kind === res.kind)) {
      app.state.open_service_requests.push(res);
    }
    renderHeaderAndTimer();
    renderServiceSheet();
  } catch (err) {
    showToast(err.message || 'ไม่สามารถส่งคำขอได้ กรุณาลองใหม่', 'error');
  } finally {
    app.pendingServiceKinds.delete(kind);
    renderServiceSheet();
  }
}

function scheduleNextPoll() {
  stopPolling();
  const delay = app.consecutiveErrors > 0
    ? Math.min(Math.round(BASE_POLL_MS * Math.pow(1.5, app.consecutiveErrors)), MAX_POLL_MS)
    : BASE_POLL_MS;

  app.pollTimer = setTimeout(async () => {
    if (
      document.visibilityState === 'visible'
      && !app.isSubmitting
      && app.pendingItemIds.size === 0
      && !app.isFetching
      && app.state
    ) {
      await fetchSessionState({ silent: true });
    }
    if (app.state) {
      scheduleNextPoll();
    }
  }, delay);
}

function stopPolling() {
  if (app.pollTimer) {
    clearTimeout(app.pollTimer);
    app.pollTimer = null;
  }
}

function startClock() {
  if (app.clockTimer) return;
  app.clockTimer = setInterval(renderTimerTick, 1000);
}

function stopClock() {
  if (app.clockTimer) {
    clearInterval(app.clockTimer);
    app.clockTimer = null;
  }
}

function bindEvents() {
  dom.tabOrder.addEventListener('click', () => {
    app.activeTab = 'order';
    renderTabs();
  });

  dom.tabHistory.addEventListener('click', () => {
    app.activeTab = 'history';
    renderTabs();
  });

  dom.categoryBar.addEventListener('click', (e) => {
    const btn = e.target.closest('[data-cat]');
    if (!btn) return;
    app.selectedCategory = btn.getAttribute('data-cat') || '__ALL__';
    renderMenu();
  });

  const onMenuOrCartClick = (e) => {
    const btn = e.target.closest('[data-action="delta"]');
    if (!btn || btn.disabled) return;
    const itemId = btn.getAttribute('data-id');
    const delta = Number(btn.getAttribute('data-delta') || 0);
    if (itemId && delta !== 0) {
      handleCartDelta(itemId, delta);
    }
  };
  dom.menuList.addEventListener('click', onMenuOrCartClick);
  dom.cartSheetItems.addEventListener('click', onMenuOrCartClick);

  dom.menuList.addEventListener(
    'error',
    (e) => {
      const target = e.target;
      if (!(target instanceof HTMLImageElement) || !target.classList.contains('menu-thumb-img')) {
        return;
      }
      const wrap = target.closest('.menu-thumb');
      if (wrap) {
        wrap.classList.add('is-fallback');
      }
      target.hidden = true;
    },
    true,
  );

  dom.openCartBtn.addEventListener('click', () => {
    renderCartBarAndSheet();
    openOverlay('cart-sheet');
  });

  dom.cartSubmitBtn.addEventListener('click', openSubmitConfirm);
  dom.confirmCancelBtn.addEventListener('click', () => closeOverlay('confirm-modal'));
  dom.confirmOkBtn.addEventListener('click', confirmSubmitCart);

  dom.openServiceBtn.addEventListener('click', () => {
    renderServiceSheet();
    openOverlay('service-sheet');
  });

  dom.serviceGrid.addEventListener('click', (e) => {
    const btn = e.target.closest('[data-service-kind]');
    if (!btn || btn.disabled) return;
    const kind = btn.getAttribute('data-service-kind');
    if (kind) handleServiceRequest(kind);
  });

  dom.nicknameBtn.addEventListener('click', () => {
    dom.nicknameInput.value = app.guestName;
    openOverlay('nickname-modal');
    setTimeout(() => dom.nicknameInput.focus(), 50);
  });

  dom.nicknameForm.addEventListener('submit', (e) => {
    e.preventDefault();
    saveGuestName(dom.nicknameInput.value);
    closeOverlay('nickname-modal');
    showToast(app.guestName ? `ตั้งชื่อเล่นเป็น “${app.guestName}” แล้ว` : 'ล้างชื่อเล่นแล้ว');
  });

  dom.nicknameClearBtn.addEventListener('click', () => {
    saveGuestName('');
    closeOverlay('nickname-modal');
    showToast('ล้างชื่อเล่นแล้ว');
  });

  dom.errorRetryBtn.addEventListener('click', async () => {
    dom.errorView.classList.add('hidden');
    dom.loadingView.classList.remove('hidden');
    await fetchSessionState();
    if (app.state) scheduleNextPoll();
  });

  document.addEventListener('click', (e) => {
    const closeTarget = e.target.closest('[data-close-sheet]');
    if (!closeTarget) return;
    const sheetId = closeTarget.getAttribute('data-close-sheet');
    if (sheetId === 'confirm-modal' && app.isSubmitting) return;
    if (sheetId) closeOverlay(sheetId);
  });

  document.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape') return;
    if (!dom.confirmModal.classList.contains('hidden')) {
      if (!app.isSubmitting) closeOverlay('confirm-modal');
    } else if (!dom.nicknameModal.classList.contains('hidden')) {
      closeOverlay('nickname-modal');
    } else if (!dom.serviceSheet.classList.contains('hidden')) {
      closeOverlay('service-sheet');
    } else if (!dom.cartSheet.classList.contains('hidden')) {
      closeOverlay('cart-sheet');
    }
  });

  const triggerImmediateSync = () => {
    if (
      document.visibilityState === 'visible'
      && app.state
      && !app.isSubmitting
      && app.pendingItemIds.size === 0
    ) {
      fetchSessionState({ silent: true }).then(() => {
        if (app.state) scheduleNextPoll();
      });
    }
  };

  document.addEventListener('visibilitychange', triggerImmediateSync);
  window.addEventListener('focus', triggerImmediateSync);
  window.addEventListener('online', () => {
    dom.offlineBanner.classList.add('hidden');
    triggerImmediateSync();
  });
  window.addEventListener('offline', () => {
    if (app.state) dom.offlineBanner.classList.remove('hidden');
  });
  window.addEventListener('load', refreshIcons);
}

function cacheDom() {
  dom.loadingView = $('loading-view');
  dom.errorView = $('error-view');
  dom.errorTitle = $('error-title');
  dom.errorMessage = $('error-message');
  dom.errorRetryBtn = $('error-retry-btn');
  dom.appView = $('app-view');
  dom.offlineBanner = $('offline-banner');
  dom.demoBanner = $('demo-banner');
  dom.tableBadge = $('table-badge');
  dom.shopName = $('shop-name');
  dom.packageName = $('package-name');
  dom.openServiceBtn = $('open-service-btn');
  dom.serviceActiveDot = $('service-active-dot');
  dom.timerPill = $('timer-pill');
  dom.timerText = $('timer-text');
  dom.nicknameBtn = $('nickname-btn');
  dom.nicknameLabel = $('nickname-label');
  dom.cutoffBanner = $('cutoff-banner');
  dom.cutoffText = $('cutoff-text');
  dom.tabOrder = $('tab-order');
  dom.tabHistory = $('tab-history');
  dom.ordersCountBadge = $('orders-count-badge');
  dom.panelOrder = $('panel-order');
  dom.panelHistory = $('panel-history');
  dom.categoryBar = $('category-bar');
  dom.menuList = $('menu-list');
  dom.ordersList = $('orders-list');
  dom.cartBar = $('cart-bar');
  dom.openCartBtn = $('open-cart-btn');
  dom.cartCountBadge = $('cart-count-badge');
  dom.cartExtraHint = $('cart-extra-hint');
  dom.cartSheet = $('cart-sheet');
  dom.cartSheetItems = $('cart-sheet-items');
  dom.cartNoteInput = $('cart-note-input');
  dom.cartTotalRow = $('cart-total-row');
  dom.cartTotalExtra = $('cart-total-extra');
  dom.cartSubmitBtn = $('cart-submit-btn');
  dom.serviceSheet = $('service-sheet');
  dom.serviceGrid = $('service-grid');
  dom.confirmModal = $('confirm-modal');
  dom.confirmTitle = $('confirm-title');
  dom.confirmDesc = $('confirm-desc');
  dom.confirmCancelBtn = $('confirm-cancel-btn');
  dom.confirmOkBtn = $('confirm-ok-btn');
  dom.nicknameModal = $('nickname-modal');
  dom.nicknameForm = $('nickname-form');
  dom.nicknameInput = $('nickname-input');
  dom.nicknameClearBtn = $('nickname-clear-btn');
  dom.toastContainer = $('toast-container');
}

async function init() {
  cacheDom();
  app.guestName = loadGuestName();
  resolveTokenAndConfig();
  bindEvents();
  refreshIcons();

  if (!app.isDemo) {
    if (!app.token) {
      showErrorScreen('not_found');
      return;
    }
    if (!app.supabaseUrl || !app.supabaseAnonKey) {
      showErrorScreen('unconfigured');
      return;
    }
  }

  await fetchSessionState();
  if (app.state) {
    scheduleNextPoll();
  }
}

init();
