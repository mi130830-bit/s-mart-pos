const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const crypto = require('node:crypto');

const SHOP_DIR = path.join(__dirname, '../public/shop');
const SCRIPT_FILES = [
    'shop-member.js',
    'cart.js',
    'paint-studio.js',
    'metalsheet-studio.js',
    'concal-calculator.js',
    'shop.js',
];

function createFakeElement(tagName, id = '', attrs = {}) {
    const classSet = new Set(String(attrs.class || '').split(/\s+/).filter(Boolean));
    const listeners = new Map();
    const attrMap = new Map(Object.entries(attrs).map(([k, v]) => [k, String(v)]));
    let _innerHTML = '';
    let _options = [];

    const el = {
        tagName: String(tagName || 'DIV').toUpperCase(),
        id,
        value: attrs.value !== undefined ? String(attrs.value) : '',
        textContent: '',
        disabled: Boolean(attrs.disabled),
        style: {},
        dataset: { ...(attrs.dataset || {}) },
        get innerText() {
            return this.textContent;
        },
        set innerText(val) {
            this.textContent = String(val ?? '');
        },
        get innerHTML() {
            return _innerHTML;
        },
        set innerHTML(val) {
            _innerHTML = String(val ?? '');
            this.textContent = _innerHTML.replace(/<[^>]+>/g, '').trim();
            if (this.tagName === 'SELECT') {
                _options = [];
                const re = /<option\b([^>]*)>([\s\S]*?)<\/option>/gi;
                let m;
                while ((m = re.exec(_innerHTML)) !== null) {
                    const attrStr = m[1] || '';
                    const valMatch = attrStr.match(/value="([^"]*)"/i);
                    const minMatch = attrStr.match(/data-min-spend="([^"]*)"/i);
                    _options.push({
                        value: valMatch ? valMatch[1] : '',
                        textContent: m[2].replace(/<[^>]+>/g, '').trim(),
                        dataset: { minSpend: minMatch ? minMatch[1] : '0' },
                    });
                }
            }
        },
        get options() {
            return _options;
        },
        get selectedOptions() {
            const matched = _options.find(opt => opt.value === this.value);
            return matched ? [matched] : [];
        },
        get hidden() {
            return attrMap.has('hidden');
        },
        set hidden(v) {
            if (v) attrMap.set('hidden', 'true');
            else attrMap.delete('hidden');
        },
        classList: {
            add: (...names) => names.forEach(n => classSet.add(n)),
            remove: (...names) => names.forEach(n => classSet.delete(n)),
            toggle: (name, force) => {
                if (force === undefined) {
                    if (classSet.has(name)) { classSet.delete(name); return false; }
                    classSet.add(name); return true;
                }
                if (force) classSet.add(name);
                else classSet.delete(name);
                return Boolean(force);
            },
            contains: (name) => classSet.has(name),
        },
        getAttribute: (name) => (attrMap.has(name) ? attrMap.get(name) : null),
        setAttribute: (name, val) => {
            attrMap.set(name, String(val));
            if (name === 'class') {
                classSet.clear();
                String(val).split(/\s+/).filter(Boolean).forEach(c => classSet.add(c));
            }
        },
        removeAttribute: (name) => attrMap.delete(name),
        addEventListener: (type, fn) => {
            if (!listeners.has(type)) listeners.set(type, []);
            listeners.get(type).push(fn);
        },
        dispatchEvent: async (evt = {}) => {
            const type = evt.type || 'click';
            const list = listeners.get(type) || [];
            for (const fn of list) {
                await fn({ target: el, currentTarget: el, ...evt });
            }
        },
        focus: () => {},
        scrollIntoView: () => {},
        click: async () => {
            await el.dispatchEvent({ type: 'click', target: el });
        },
        querySelector: () => null,
        querySelectorAll: () => [],
    };
    return el;
}

function createCatalogProducts() {
    const core = [
        { id: 390, name: 'ปูนซีเมนต์ผสม ตราเสือ 50 กก.', retailPrice: 145, stockQuantity: 100, unit: 'ถุง', categoryId: 'cement', categoryName: 'ปูนและวัสดุก่อสร้าง', isFeatured: true },
        { id: 2610, name: 'แผ่นยิปซัม 9 มม. (1.2x2.4 ม.)', retailPrice: 155, stockQuantity: 80, unit: 'แผ่น', categoryId: 'ceiling', categoryName: 'ฝ้าและผนัง' },
        { id: 2721, name: 'โครงคร่าว C-Line ชุบสังกะสี (4 ม.)', retailPrice: 38, stockQuantity: 120, unit: 'เส้น', categoryId: 'ceiling', categoryName: 'ฝ้าและผนัง' },
        { id: 2728, name: 'ฉากริมผนังโครงฝ้า (2.4 ม.)', retailPrice: 32, stockQuantity: 100, unit: 'เส้น', categoryId: 'ceiling', categoryName: 'ฝ้าและผนัง' },
        { id: 6549, name: 'สีผสม Beger Cool 2in1 1 แกลลอน', retailPrice: 690, stockQuantity: 20, unit: 'ถัง', categoryId: 'paint', categoryName: 'สีและเคมีภัณฑ์', isFeatured: true },
        { id: 6555, name: 'สีผสม Beger Cool 2in1 1/4 แกลลอน', retailPrice: 230, stockQuantity: 25, unit: 'กระป๋อง', categoryId: 'paint', categoryName: 'สีและเคมีภัณฑ์' },
        { id: 6550, name: 'สีผสม Beger Cool 2in1 2.5 แกลลอน', retailPrice: 1590, stockQuantity: 10, unit: 'ถัง', categoryId: 'paint', categoryName: 'สีและเคมีภัณฑ์' },
        { id: 6556, name: 'เมทัลชีท อลูซิงค์ AZ 0.35 มม.', retailPrice: 115, stockQuantity: 500, unit: 'เมตร', categoryId: 'metalsheet', categoryName: 'หลังคาและเมทัลชีท', isFeatured: true },
        { id: 6558, name: 'แผ่นหลังคาเมทัลชีท ลอน 760 (เคลือบสี 0.35 มม.)', retailPrice: 105, stockQuantity: 500, unit: 'เมตร', categoryId: 'metalsheet', categoryName: 'หลังคาและเมทัลชีท' },
        { id: 6560, name: 'เสริมฉนวนกันความร้อน PE Foam (5 มม.)', retailPrice: 25, stockQuantity: 500, unit: 'เมตร', categoryId: 'metalsheet', categoryName: 'หลังคาและเมทัลชีท' },
        { id: 2973, name: 'ฉนวนกันร้อน PE 5 มม.', retailPrice: 45, stockQuantity: 300, unit: 'เมตร', categoryId: 'metalsheet', categoryName: 'หลังคาและเมทัลชีท' },
    ];
    for (let i = 1; i <= 76; i++) {
        core.push({
            id: 7000 + i,
            name: `อุปกรณ์ช่างมาตรฐาน #${i}`,
            retailPrice: 50 + i,
            stockQuantity: 40,
            unit: 'ชิ้น',
            categoryId: 'hardware',
            categoryName: 'ฮาร์ดแวร์',
        });
    }
    return core;
}

function createStatefulBackend(initialState = {}) {
    const products = createCatalogProducts();
    const state = {
        customer: initialState.customer === undefined ? {
            id: 77,
            name: 'ช่างสมชาย ใจดี',
            phone: '0891112222',
            address: '123 หมู่ 4 ต.ท่าข้าม อ.ชนแดน',
            shippingAddress: 'ไซต์งานหน้าวัดท่าข้าม',
            gpsLocation: '16.1602, 100.8023',
            points: 500,
            loyaltyLevel: 'CONTRACTOR_PRO',
            canViewPrice: true,
            requireSetPin: false,
            lineUserId: 'Uline77',
            memberCode: 'MB-00077',
        } : initialState.customer,
        validLineTokens: new Set(initialState.validLineTokens || ['line-token-77']),
        validMemberTokens: new Set(initialState.validMemberTokens || ['sm_web_77']),
        rewards: [
            {
                id: 10,
                name: 'ส่วนลดค่าสินค้า 100 บาท',
                description: 'เมื่อซื้อสินค้าครบ 500 บาทขึ้นไป',
                reward_type: 'DISCOUNT_COUPON',
                point_price: 200,
                discount_value: 100,
                min_spend: 500,
                stock_quantity: 50,
            },
            {
                id: 11,
                name: 'คูปองส่งฟรีถึงหน้างาน',
                description: 'สำหรับรอบรถประจำร้าน',
                reward_type: 'FREE_DELIVERY',
                point_price: 150,
                discount_value: 0,
                min_spend: 0,
                stock_quantity: 20,
            },
        ],
        coupons: [...(initialState.coupons || [])],
        orders: [...(initialState.orders || [])],
        redemptions: [...(initialState.redemptions || [])],
        requests: [],
    };

    const handler = async (url, options = {}) => {
        state.requests.push({ url, method: options.method || 'GET', headers: options.headers || {}, body: options.body || null });
        const parsedUrl = new URL(url, 'https://shop.example');
        const pathname = parsedUrl.pathname;
        const auth = options.headers?.Authorization || options.headers?.authorization || '';
        const bearer = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
        const isAuthenticated = Boolean(
            state.customer &&
            (state.validLineTokens.has(bearer) || state.validMemberTokens.has(bearer))
        );

        const okJson = (data, status = 200) => ({ ok: status >= 200 && status < 300, status, json: async () => data });

        if (pathname === '/api/v1/shop-member/me') {
            if (!bearer) return okJson({ exists: false, customer: null }, 200);
            if (!isAuthenticated) return okJson({ status: 'error', message: 'Authentication required' }, 401);
            return okJson({ status: 'success', exists: true, customer: { ...state.customer } });
        }

        if (pathname === '/api/v1/shop-member/logout') {
            return okJson({ status: 'success' });
        }

        if (pathname === '/api/v1/shop/info') {
            return okJson({ status: 'success', data: { storeName: 'ร้าน ส.บริการ ท่าข้าม', tagline: 'วัสดุก่อสร้างครบวงจร' } });
        }

        if (pathname === '/api/v1/shop/categories') {
            return okJson({
                status: 'success',
                data: [
                    { id: 'cement', name: 'ปูนและวัสดุก่อสร้าง' },
                    { id: 'ceiling', name: 'ฝ้าและผนัง' },
                    { id: 'paint', name: 'สีและเคมีภัณฑ์' },
                    { id: 'metalsheet', name: 'หลังคาและเมทัลชีท' },
                ],
            });
        }

        if (pathname === '/api/v1/shop/products') {
            const q = (parsedUrl.searchParams.get('q') || '').trim().toLowerCase();
            const cat = (parsedUrl.searchParams.get('category_id') || 'all').trim();
            const page = Math.max(1, parseInt(parsedUrl.searchParams.get('page') || '1', 10));
            const limit = Math.max(1, parseInt(parsedUrl.searchParams.get('limit') || '80', 10));
            let filtered = products;
            if (cat && cat !== 'all') {
                filtered = filtered.filter(p => p.categoryId === cat);
            }
            if (q) {
                filtered = filtered.filter(p => p.name.toLowerCase().includes(q));
            }
            const slice = filtered.slice((page - 1) * limit, page * limit).map(p => ({
                ...p,
                retailPrice: isAuthenticated && state.customer.canViewPrice ? p.retailPrice : null,
            }));
            return okJson({ status: 'success', page, data: slice });
        }

        if (pathname === '/api/v1/shop/featured') {
            const list = products.filter(p => p.isFeatured).map(p => ({
                ...p,
                retailPrice: isAuthenticated ? p.retailPrice : null,
            }));
            return okJson({ status: 'success', data: list });
        }

        if (pathname === '/api/v1/shop/metalsheet-options') {
            return okJson({
                status: 'success',
                data: {
                    items: {
                        ms_az_030: { id: 6554, name: 'เมทัลชีท อลูซิงค์ 0.30', retailPrice: 105 },
                        ms_az_035: { id: 6556, name: 'เมทัลชีท อลูซิงค์ 0.35', retailPrice: 115 },
                        pe_foam: { id: 2973, name: 'ฉนวน PE 5 มม.', retailPrice: 45 },
                    },
                },
            });
        }

        if (pathname === '/api/v1/shop/paint-lookup') {
            const code = (parsedUrl.searchParams.get('code') || '').trim();
            return okJson({
                status: 'success',
                found: code === 'OW-4-3',
                tintCostPerLiter: code === 'OW-4-3' ? 40 : 0,
            });
        }

        if (pathname === '/api/v1/rewards') {
            return okJson(state.rewards);
        }

        if (pathname === '/api/v1/rewards-member/my-coupons') {
            if (!isAuthenticated) return okJson({ error: 'Unauthorized' }, 401);
            return okJson(state.coupons);
        }

        if (pathname === '/api/v1/rewards-member/redeem') {
            if (!isAuthenticated) return okJson({ error: 'Unauthorized' }, 401);
            const body = JSON.parse(options.body || '{}');
            const reward = state.rewards.find(r => r.id === Number(body.rewardId));
            if (!reward) return okJson({ error: 'Reward not found' }, 404);
            if (state.customer.points < reward.point_price) {
                return okJson({ error: 'Insufficient points' }, 400);
            }
            state.customer.points -= reward.point_price;
            const couponCode = 'SMR-TEST01-AA1122';
            const coupon = {
                coupon_code: couponCode,
                reward_name: reward.name,
                reward_type: reward.reward_type,
                discount_value: reward.discount_value,
                min_spend: reward.min_spend,
                status: 'ACTIVE',
                expires_at: '2026-12-31T23:59:59Z',
            };
            state.coupons.unshift(coupon);
            state.redemptions.unshift({
                id: 500 + state.redemptions.length + 1,
                reward_name: reward.name,
                reward_type: reward.reward_type,
                points_used: reward.point_price,
                coupon_code: couponCode,
                coupon_status: 'RESERVED',
                discount_value: reward.discount_value,
                status: 'PENDING',
                redeemed_at: '2026-11-22T21:00:00Z',
            });
            return okJson({
                success: true,
                couponCode,
                remainingPoints: state.customer.points,
                message: `แลกรับ ${reward.name} สำเร็จ`,
            });
        }

        if (pathname === '/api/v1/shop/orders' && options.method === 'POST') {
            if (!isAuthenticated) return okJson({ status: 'error', message: 'Unauthorized' }, 401);
            const body = JSON.parse(options.body || '{}');
            const items = Array.isArray(body.items) ? body.items : [];
            if (items.length === 0 || items.some(it => Number(it.productId || it.id) <= 0 || Number(it.quantity) <= 0)) {
                return okJson({ status: 'error', code: 'INVALID_ITEMS', message: 'Invalid items' }, 400);
            }

            let subtotal = 0;
            const materializedItems = items.map(it => {
                const pid = Number(it.productId || it.id);
                const prod = products.find(p => p.id === pid) || { name: `Product #${pid}`, retailPrice: 0 };
                const qty = Number(it.quantity);
                const sub = Number((prod.retailPrice * qty).toFixed(2));
                subtotal += sub;
                const specs = [];
                if (it.cutBreakdown) specs.push(`ตัด: ${it.cutBreakdown}`);
                if (it.colorCode) specs.push(`สี: ${it.colorCode}`);
                if (it.customNote) specs.push(it.customNote);
                const displayName = specs.length > 0 ? `${prod.name} [${specs.join(' | ')}]` : prod.name;
                return { productId: pid, name: displayName, quantity: qty, price: prod.retailPrice, subtotal: sub };
            });

            let discount = 0;
            if (body.couponCode) {
                const c = state.coupons.find(x => x.coupon_code === body.couponCode && x.status === 'ACTIVE');
                if (c && subtotal >= Number(c.min_spend || 0)) {
                    discount = Number(c.discount_value || 0);
                    c.status = 'RESERVED';
                }
            }

            const orderId = 9000 + state.orders.length + 1;
            const orderNumber = `SO-${orderId}`;
            const grandTotal = Math.max(0, Number((subtotal - discount).toFixed(2)));
            const order = {
                id: orderId,
                orderCode: orderNumber,
                orderNumber,
                status: 'PENDING',
                deliveryType: body.deliveryType || 'delivery',
                deliveryAddress: body.deliveryAddress || '',
                deliveryFee: 0,
                couponCode: body.couponCode || null,
                discountAmount: discount,
                couponDiscount: discount,
                totalAmount: grandTotal,
                grandTotal,
                notes: body.notes || '',
                createdAt: '2026-11-22T21:30:00Z',
                items: materializedItems,
            };
            state.orders.unshift(order);
            return okJson({
                status: 'success',
                orderId,
                orderCode: orderNumber,
                totalAmount: grandTotal,
                couponCode: order.couponCode,
                submittedPayload: body,
            });
        }

        if (pathname === '/api/v1/shop-member/orders') {
            if (!isAuthenticated) return okJson({ error: 'Unauthorized' }, 401);
            return okJson({ status: 'success', data: state.orders });
        }

        if (pathname === '/api/v1/rewards-member/my-history') {
            if (!isAuthenticated) return okJson({ error: 'Unauthorized' }, 401);
            return okJson({ status: 'success', data: state.redemptions });
        }

        return okJson({ status: 'error', message: `Unhandled endpoint ${pathname}` }, 404);
    };

    return { state, handler };
}

function bootStorefrontVm({ sharedStorage, backend, urlSearch = '', isInClient = false, lineLoggedIn = false, lineToken = null }) {
    const storage = sharedStorage || new Map();
    const elements = new Map();
    const docListeners = new Map();
    const alerts = [];
    const qrCalls = [];

    const register = (id, tag = 'div', attrs = {}) => {
        const el = createFakeElement(tag, id, attrs);
        elements.set(id, el);
        return el;
    };

    // Navigation & panels matching modernized index.html (Member-first startup state)
    const tabButtons = [
        { tab: 'shop', active: false },
        { tab: 'rewards', active: false },
        { tab: 'history', active: false },
        { tab: 'member', active: true },
    ].map(({ tab, active }) => {
        const b = createFakeElement('button', `navBtn_${tab}`, { 'data-tab': tab, class: active ? 'tab-button active' : 'tab-button' });
        return b;
    });

    const tabPanels = [
        createFakeElement('main', 'shopTab', { 'data-tab-panel': 'shop', hidden: 'true', class: 'page-content tab-panel' }),
        createFakeElement('main', 'rewardsTab', { 'data-tab-panel': 'rewards', hidden: 'true', class: 'member-page tab-panel' }),
        createFakeElement('main', 'historyTab', { 'data-tab-panel': 'history', hidden: 'true', class: 'member-page tab-panel' }),
        createFakeElement('main', 'memberTab', { 'data-tab-panel': 'member', class: 'member-page tab-panel active' }),
    ];
    tabPanels.forEach(p => elements.set(p.id, p));

    const modeTabs = [
        { mode: 'catalog', active: true },
        { mode: 'paint', active: false },
        { mode: 'metalsheet', active: false },
        { mode: 'tools', active: false },
    ].map(({ mode, active }) =>
        createFakeElement('button', `modeTab_${mode}`, { 'data-mode': mode, 'aria-selected': active ? 'true' : 'false', class: active ? 'shop-mode-tab active' : 'shop-mode-tab' })
    );

    register('modePanelCatalog', 'div');
    register('modePanelPaint', 'div', { class: 'hidden' });
    register('modePanelMetalsheet', 'div', { class: 'hidden' });
    register('modePanelTools', 'div', { class: 'hidden' });

    const catPills = [createFakeElement('button', 'cat_all', { 'data-cat': 'all', class: 'cat-pill active' })];
    const categoryListEl = register('categoryList', 'div');
    Object.defineProperty(categoryListEl, 'innerHTML', {
        get: () => categoryListEl._rawHtml || '',
        set: (v) => {
            categoryListEl._rawHtml = String(v || '');
            catPills.length = 0;
            const re = /data-cat="([^"]+)"/g;
            let m;
            while ((m = re.exec(categoryListEl._rawHtml)) !== null) {
                catPills.push(createFakeElement('button', `cat_${m[1]}`, { 'data-cat': m[1], class: m[1] === 'all' ? 'cat-pill active' : 'cat-pill' }));
            }
        },
    });
    categoryListEl.querySelectorAll = () => catPills;

    // Storefront, Cart, Checkout, Coupon, Rewards, History, Member elements
    [
        'storeName', 'storeTagline', 'userName', 'userTier', 'userAvatar', 'membershipBanner',
        'productGrid', 'noProducts', 'productCount', 'loadMoreProductsWrap', 'loadMoreProductsBtn',
        'searchInput', 'clearSearchBtn', 'featuredSheet', 'featuredCarousel', 'shopSheetBackdrop',
        'cartFloatingBar', 'cartTotalCount', 'cartTotalPrice', 'cartSectionItemCount',
        'inpageCartItemsList', 'cartItemsBlock', 'checkoutBlock',
        'summaryItemCount', 'summarySubtotal', 'summaryShipping', 'summaryCouponRow',
        'summaryCouponDiscount', 'summaryTotal', 'heavyGoodsNotice', 'selectedCouponHint',
        'deliveryEstimateDisplay', 'gpsStatusNotice', 'gpsMapLink', 'optDelivery', 'optPickup', 'addressGroup',
        'memberStatusCard', 'memberProfileHub', 'memberPassQrCode', 'rewardsUserHeader', 'rewardsContent',
        'myCouponsListContainer', 'myCouponsBadge', 'historyContent',
        'rewTabAll', 'rewTabFreeClaim', 'rewTabCoupons', 'rewTabGifts', 'rewTabMyCoupons',
        'paintStudioModal', 'paintColorCodeInput', 'paintQtyInput', 'paintLookupBadge', 'paintLookupHint',
        'metalSheetStudioModal', 'metalColorGroup', 'metalCutListContainer', 'msCutSummaryBadge',
        'msTotalPriceBadge', 'msCalcBreakdownText', 'msCustomNote', 'concalModal', 'bundlesModal',
    ].forEach(id => register(id));

    register('checkoutCouponSelect', 'select');
    register('custNameInput', 'input');
    register('custPhoneInput', 'input');
    register('custAddressInput', 'input');
    register('custGpsInput', 'input');
    register('custNotesInput', 'textarea');
    elements.get('clearSearchBtn').classList.add('hidden');
    elements.get('loadMoreProductsWrap').classList.add('hidden');
    elements.get('summaryCouponRow').classList.add('hidden');
    elements.get('paintQtyInput').value = '1';

    const ctx = {
        console: { log() {}, warn() {}, error() {} },
        URL,
        URLSearchParams,
        Date,
        Math,
        Number,
        String,
        Array,
        Object,
        Set,
        Map,
        JSON,
        Promise,
        Uint8Array,
        setTimeout,
        clearTimeout,
        crypto: crypto.webcrypto,
        fetch: backend.handler,
        localStorage: {
            getItem: (k) => (storage.has(k) ? storage.get(k) : null),
            setItem: (k, v) => storage.set(k, String(v)),
            removeItem: (k) => storage.delete(k),
        },
        document: {
            getElementById: (id) => elements.get(id) || null,
            querySelector: () => null,
            querySelectorAll: (sel) => {
                if (sel === '.tab-button, .bottom-nav-item') return tabButtons;
                if (sel === '[data-tab-panel]') return tabPanels;
                if (sel === '.shop-mode-tab') return modeTabs;
                if (sel === '.cat-pill') return catPills;
                return [];
            },
            addEventListener: (type, fn) => {
                if (!docListeners.has(type)) docListeners.set(type, []);
                docListeners.get(type).push(fn);
            },
            body: { style: {} },
        },
        window: {
            location: { href: `https://shop.example/shop/${urlSearch}`, search: urlSearch },
            history: { replaceState() {} },
            scrollTo() {},
            crypto: crypto.webcrypto,
        },
        Swal: {
            fire: async (...args) => {
                alerts.push(args);
                return { isConfirmed: true, value: '' };
            },
            showLoading() {},
        },
        QRCode: function (el, opts) {
            qrCalls.push({ el, opts });
        },
    };

    if (lineToken !== null || isInClient || lineLoggedIn) {
        ctx.liff = {
            init: async () => {},
            isInClient: () => isInClient,
            isLoggedIn: () => lineLoggedIn,
            getIDToken: () => lineToken,
            getProfile: async () => ({ userId: 'Uline77', displayName: 'Somchai LINE', pictureUrl: '' }),
            login: () => {},
            logout: () => {},
        };
    }

    ctx.window.document = ctx.document;
    ctx.window.localStorage = ctx.localStorage;
    ctx.self = ctx.window;
    ctx.globalThis = ctx;

    vm.createContext(ctx);
    for (const file of SCRIPT_FILES) {
        const code = fs.readFileSync(path.join(SHOP_DIR, file), 'utf8');
        vm.runInContext(code, ctx, { filename: file });
    }

    const dispatchDOMContentLoaded = async () => {
        const listeners = docListeners.get('DOMContentLoaded') || [];
        for (const fn of listeners) {
            await fn();
        }
    };

    const run = (code) => vm.runInContext(code, ctx);
    const flush = (ms = 25) => new Promise(r => setTimeout(r, ms));
    return { ctx, storage, elements, alerts, qrCalls, tabButtons, tabPanels, modeTabs, dispatchDOMContentLoaded, run, flush };
}

test('E2E 1: Cold unauthenticated startup always enters Member gate first', async () => {
    const backend = createStatefulBackend({ customer: null });
    const app = bootStorefrontVm({ backend });
    await app.dispatchDOMContentLoaded();

    assert.equal(app.run('currentUser.isLoggedIn'), false);
    assert.equal(app.elements.get('memberTab').hidden, false);
    assert.equal(app.elements.get('memberTab').classList.contains('active'), true);
    assert.equal(app.elements.get('shopTab').hidden, true);
});

test('E2E 2: LINE OA entry auto-verifies member, loads points/coupons, and lands on Member gate', async () => {
    const backend = createStatefulBackend({
        coupons: [
            { coupon_code: 'SMR-EXIST-1111', reward_name: 'ลด 50', reward_type: 'DISCOUNT_COUPON', discount_value: 50, min_spend: 300, status: 'ACTIVE' },
        ],
    });
    const app = bootStorefrontVm({
        backend,
        isInClient: true,
        lineLoggedIn: true,
        lineToken: 'line-token-77',
    });

    await app.dispatchDOMContentLoaded();

    assert.equal(app.run('currentUser.isLoggedIn'), true);
    assert.equal(app.run('currentMember.name'), 'ช่างสมชาย ใจดี');
    assert.equal(app.run('currentMember.points'), 500);
    assert.equal(app.elements.get('memberTab').hidden, false);
    assert.equal(app.elements.get('shopTab').hidden, true);
    assert.match(app.elements.get('memberProfileHub').innerHTML, /500/);
    assert.equal(app.elements.get('checkoutCouponSelect').options.length, 2);
});

test('E2E 3: Web browser remembers logged-in session, last visited tab, and ordering mode across reload', async () => {
    const storage = new Map([
        ['smartpos_shop_member_token', 'sm_web_77'],
        ['smartpos_shop_member_profile', JSON.stringify({ id: 77, name: 'Cached Name', points: 450, canViewPrice: true })],
    ]);
    const backend = createStatefulBackend();

    // First browser session: open, switch to shop tab + metalsheet mode
    const firstVisit = bootStorefrontVm({ sharedStorage: storage, backend });
    await firstVisit.dispatchDOMContentLoaded();
    firstVisit.run("switchTab('shop'); switchShopMode('metalsheet');");

    assert.equal(storage.get('smartpos_shop_last_tab'), 'shop');
    assert.equal(storage.get('smartpos_shop_last_mode'), 'metalsheet');

    // Second browser session (simulates closing & reopening regular web browser with same localStorage)
    const secondVisit = bootStorefrontVm({ sharedStorage: storage, backend });
    await secondVisit.dispatchDOMContentLoaded();

    assert.equal(secondVisit.run('currentUser.isLoggedIn'), true);
    assert.equal(secondVisit.run('currentMember.points'), 500);
    assert.equal(secondVisit.elements.get('shopTab').hidden, false);
    assert.equal(secondVisit.elements.get('memberTab').hidden, true);
    assert.equal(secondVisit.elements.get('modePanelMetalsheet').classList.contains('hidden'), false);
    assert.equal(secondVisit.elements.get('modePanelCatalog').classList.contains('hidden'), true);
});

test('E2E 4: Mode tabs, live search clear button, pagination load more, and featured sheet work cleanly', async () => {
    const storage = new Map([['smartpos_shop_member_token', 'sm_web_77']]);
    const backend = createStatefulBackend();
    const app = bootStorefrontVm({ sharedStorage: storage, backend });
    await app.dispatchDOMContentLoaded();
    app.run("switchTab('shop'); switchShopMode('catalog');");

    // Pagination: 87 total products -> initial page=1 (80 items) reveals Load More -> click loads all and hides wrap
    assert.equal(app.run('allProducts.length'), 80);
    assert.equal(app.run('hasMoreProducts'), true);
    assert.equal(app.elements.get('loadMoreProductsWrap').classList.contains('hidden'), false);
    await app.run('loadMoreProducts()');
    assert.equal(app.run('allProducts.length'), createCatalogProducts().length);
    assert.equal(app.run('hasMoreProducts'), false);
    assert.equal(app.elements.get('loadMoreProductsWrap').classList.contains('hidden'), true);

    // Search + #clearSearchBtn reset
    const searchInput = app.elements.get('searchInput');
    const clearBtn = app.elements.get('clearSearchBtn');
    searchInput.value = 'ปูน';
    await searchInput.dispatchEvent({ type: 'input', target: searchInput });
    assert.equal(clearBtn.classList.contains('hidden'), false);
    await app.flush(350);
    assert.equal(app.run('allProducts.length'), 1);

    await clearBtn.click();
    await app.flush(40);
    assert.equal(searchInput.value, '');
    assert.equal(clearBtn.classList.contains('hidden'), true);
    assert.equal(app.run('allProducts.length'), 80);

    // Featured Sheet & Backdrop
    app.run('openFeaturedSheet()');
    assert.equal(app.elements.get('featuredSheet').classList.contains('is-open'), true);
    assert.equal(app.elements.get('shopSheetBackdrop').classList.contains('is-open'), true);
    assert.match(app.elements.get('featuredCarousel').innerHTML, /ปูนซีเมนต์ผสม/);
    app.run('closeShopSheets()');
    assert.equal(app.elements.get('featuredSheet').classList.contains('is-open'), false);
    assert.equal(app.elements.get('shopSheetBackdrop').classList.contains('is-open'), false);
});

test('E2E 5-7: Redeem DISCOUNT_COUPON -> Checkout coupon discount -> Paint/MetalSheet/ConCal Bundle -> Order -> Unified History', async () => {
    const storage = new Map([['smartpos_shop_member_token', 'sm_web_77']]);
    const backend = createStatefulBackend();
    const app = bootStorefrontVm({ sharedStorage: storage, backend });
    await app.dispatchDOMContentLoaded();
    app.run("switchTab('shop'); switchShopMode('catalog');");

    // Step 5a: Load rewards catalog & redeem points for DISCOUNT_COUPON (200 pts -> 100 THB off min 500)
    await app.run('loadRewardsAndCoupons()');
    await app.run('redeemReward(10)');
    await app.flush(40);
    assert.equal(app.run('currentMember.points'), 300);
    assert.equal(backend.state.coupons[0].coupon_code, 'SMR-TEST01-AA1122');

    // Verify checkout dropdown got populated with new coupon automatically
    const couponOpts = app.elements.get('checkoutCouponSelect').options.map(o => o.value);
    assert(couponOpts.includes('SMR-TEST01-AA1122'));

    // Step 5b: Add 4 bags of cement (#390: 4 * 145 = 580 THB >= 500 minSpend) and apply coupon
    app.run('selectedDeliveryType = "pickup"; addToCart(390); setCartQty("390", 4);');
    app.elements.get('checkoutCouponSelect').value = 'SMR-TEST01-AA1122';
    app.run("applyCouponToCheckout('SMR-TEST01-AA1122')");

    assert.equal(app.elements.get('summarySubtotal').textContent, '฿580.00');
    assert.equal(app.elements.get('summaryCouponRow').classList.contains('hidden'), false);
    assert.equal(app.elements.get('summaryCouponDiscount').textContent, '-฿100.00');
    assert.equal(app.elements.get('summaryTotal').textContent, '฿480.00');

    // Step 6a: Paint Studio custom tint (Beger 1GL OW-4-3 qty=2 => 2 * 690 = 1380)
    app.run("selectedPaintProductId = 6549; selectedPaintSizeLabel = '1 แกลลอน (~3.5 ลิตร)'; adjustPaintQty(1);");
    app.elements.get('paintColorCodeInput').value = 'OW-4-3';
    app.run('confirmPaintToCart()');

    // Step 6b: Metal Sheet Studio custom cut (0.35 COL 105 THB/m, 3.5m x 2 + 5.5m x 1 = 12.5m + PE foam 12.5m)
    app.run(`
        currentMetalBarcode = 'MS-760-COL035';
        currentMetalColor = 'แดง';
        currentInsulationBarcode = 'MS-OPT-PE5MM';
        currentInsulationPrice = 25.0;
        currentInsulationName = 'เสริมฉนวน PE 5 มม.';
        metalCutRows = [{ id: 1, length: 3.5, qty: 2 }, { id: 2, length: 5.5, qty: 1 }];
    `);
    app.elements.get('msCustomNote').value = 'ห่อกันรอยเพิ่ม';
    await app.run('confirmMetalSheetToCart()');

    // Step 6c: ConCal Smart Bundle ('bundle_ceiling_smooth_12sqm')
    await app.run("addBundleToCart('bundle_ceiling_smooth_12sqm')");

    // Step 6d: Inject an unresolved custom item (id <= 0) to confirm submitOrder moves it to notes cleanly
    app.run(`
        cart['custom_extra'] = { id: -1, name: 'ตัดหัวจั่วพิเศษ', price: 0, quantity: 1, unit: 'งาน' };
        selectedDeliveryType = 'pickup';
        cartClientRequestId = null;
    `);
    app.elements.get('custNameInput').value = 'ช่างสมชาย ใจดี';
    app.elements.get('custPhoneInput').value = '0891112222';

    await app.run('submitOrder()');

    // Check order stored on backend
    assert.equal(backend.state.orders.length, 1);
    const savedOrder = backend.state.orders[0];
    assert.equal(savedOrder.couponCode, 'SMR-TEST01-AA1122');
    assert.equal(savedOrder.discountAmount, 100);
    assert.match(savedOrder.notes, /ตัดหัวจั่วพิเศษ/);

    const msItem = savedOrder.items.find(i => i.productId === 6558);
    const peItem = savedOrder.items.find(i => i.productId === 6560);
    const paintItem = savedOrder.items.find(i => i.productId === 6549);
    const clineItem = savedOrder.items.find(i => i.productId === 2721);
    const llineItem = savedOrder.items.find(i => i.productId === 2728);

    assert.equal(msItem.quantity, 12.5);
    assert.match(msItem.name, /3\.50ม\.x2แผ่น, 5\.50ม\.x1แผ่น/);
    assert.match(msItem.name, /สี: แดง/);
    assert.equal(peItem.quantity, 12.5);
    assert.equal(paintItem.quantity, 2);
    assert.match(paintItem.name, /สี: OW-4-3/);
    assert.equal(clineItem.quantity, 9);
    assert.equal(llineItem.quantity, 6);

    // Step 7: Unified History renders BOTH Orders and Reward Redemptions
    await app.run('loadMemberHistory()');
    const ordersHtml = app.elements.get('historyContent').innerHTML;
    assert.match(ordersHtml, /คำสั่งซื้อ/);
    assert.match(ordersHtml, /ประวัติแลกแต้ม/);
    assert.match(ordersHtml, /SO-9001/);
    app.run("switchHistorySubView('rewards')");
    const rewardsHistoryHtml = app.elements.get('historyContent').innerHTML;
    assert.match(rewardsHistoryHtml, /ส่วนลดค่าสินค้า 100 บาท/);
    assert.match(rewardsHistoryHtml, /SMR-TEST01-AA1122/);
});

test('E2E 8: Privacy hardening — offline QRCode, minimal localStorage profile, and session/PII cleanup on expiry', async () => {
    const storage = new Map([
        ['smartpos_shop_member_token', 'sm_web_77'],
        ['smartpos_saved_customer_info', JSON.stringify({ name: 'PII', phone: '0891112222', address: 'Secret House', gps: '16.16,100.80' })],
        ['smartpos_shop_cart', JSON.stringify({ 390: { id: 390, name: 'Cement', quantity: 2, price: 145 } })],
        ['smartpos_cart_request_id', 'req-1234'],
    ]);
    const backend = createStatefulBackend();
    const app = bootStorefrontVm({ sharedStorage: storage, backend });
    await app.dispatchDOMContentLoaded();
    app.run("renderMemberProfileView()");

    // 1. Offline local QRCode rendered instead of leaking member phone to api.qrserver.com
    const hubHtml = app.elements.get('memberProfileHub').innerHTML;
    assert.equal(hubHtml.includes('api.qrserver.com'), false);
    assert(hubHtml.includes('id="memberPassQrCode"'));
    assert.equal(app.qrCalls.length > 0, true);

    // 2. Minimal localStorage profile (no phone/address/gpsLocation cached at rest)
    const cachedProfile = JSON.parse(storage.get('smartpos_shop_member_profile'));
    assert.equal(cachedProfile.phone, undefined);
    assert.equal(cachedProfile.address, undefined);
    assert.equal(cachedProfile.shippingAddress, undefined);
    assert.equal(cachedProfile.gpsLocation, undefined);
    assert.equal(cachedProfile.monthlySpend, undefined);

    // 3. Clearing session wipes saved customer PII, cart, and last tab/mode keys
    app.run("switchTab('shop'); switchShopMode('metalsheet'); clearMemberSession();");
    assert.equal(storage.has('smartpos_saved_customer_info'), false);
    assert.equal(storage.has('smartpos_shop_last_tab'), false);
    assert.equal(storage.has('smartpos_shop_last_mode'), false);
    assert.equal(storage.has('smartpos_shop_cart'), false);
    assert.equal(storage.has('smartpos_cart_request_id'), false);
});
