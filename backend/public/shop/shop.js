/**
 * S-MART SHOP - CLIENT MAIN CORE (Clean Modular Orchestrator)
 * Modules: paint-studio.js, metalsheet-studio.js, cart.js, shop-member.js
 */

// Global Configuration
const API_BASE = "/api/v1/shop";

// Global App State
let currentUser = {
    lineUserId: "",
    lineDisplayName: "",
    linePictureUrl: "",
    name: "",
    phone: "",
    address: "",
    memberTier: "ลูกค้าทั่วไป",
    points: 0,
    isLoggedIn: false
};

let allProducts = [];
let featuredProducts = [];
let categories = [];
let currentCategory = "all";
let searchKeyword = "";
let cart = {};
let selectedDeliveryType = "delivery";
let searchDebounceTimer = null;
let liffIdToken = null;
let cartClientRequestId = null;
let currentMember = null;
let selectedCouponCode = "";
let memberCoupons = [];
const loadedTabs = new Set();

// Initialize Application
const LAST_TAB_STORAGE_KEY = "smartpos_shop_last_tab";
const LAST_MODE_STORAGE_KEY = "smartpos_shop_last_mode";
const VALID_SHOP_TABS = ["shop", "rewards", "history", "member"];
const VALID_SHOP_MODES = ["catalog", "paint", "metalsheet", "tools"];
const PRODUCT_PAGE_LIMIT = 80;

let currentShopMode = "catalog";
let currentPage = 1;
let hasMoreProducts = false;
let isLoadingMoreProducts = false;

function readSavedTab() {
    try {
        const saved = localStorage.getItem(LAST_TAB_STORAGE_KEY);
        return saved && VALID_SHOP_TABS.includes(saved) ? saved : "";
    } catch (_) {
        return "";
    }
}

function saveLastTab(tabName) {
    if (!VALID_SHOP_TABS.includes(tabName)) return;
    try {
        localStorage.setItem(LAST_TAB_STORAGE_KEY, tabName);
    } catch (_) {}
}

function readSavedShopMode() {
    try {
        const saved = localStorage.getItem(LAST_MODE_STORAGE_KEY);
        return saved && VALID_SHOP_MODES.includes(saved) ? saved : "catalog";
    } catch (_) {
        return "catalog";
    }
}

function switchShopMode(mode, options = {}) {
    const targetMode = VALID_SHOP_MODES.includes(mode) ? mode : "catalog";
    currentShopMode = targetMode;

    if (options.persist !== false) {
        try {
            localStorage.setItem(LAST_MODE_STORAGE_KEY, targetMode);
        } catch (_) {}
    }

    document.querySelectorAll(".shop-mode-tab").forEach(btn => {
        const isActive = btn.getAttribute("data-mode") === targetMode;
        btn.classList.toggle("active", isActive);
        btn.setAttribute("aria-selected", isActive ? "true" : "false");
    });

    const panelMap = {
        catalog: "modePanelCatalog",
        paint: "modePanelPaint",
        metalsheet: "modePanelMetalsheet",
        tools: "modePanelTools",
    };

    Object.entries(panelMap).forEach(([key, id]) => {
        const panel = document.getElementById(id);
        if (panel) panel.classList.toggle("hidden", key !== targetMode);
    });
}

document.addEventListener("DOMContentLoaded", async () => {
    loadCartFromStorage();
    if (typeof initCustomerInfoPersistence === "function") {
        initCustomerInfoPersistence();
    }
    initEventListeners();
    updateCartUI();
    if (typeof updateUserUI === "function") {
        updateUserUI();
    }
    initUnifiedNavigation();

    // Parallel Data & Auth Loading:
    const dataPromise = fetchShopData();
    const liffPromise = initLiffAuth();

    await Promise.allSettled([dataPromise, liffPromise]);
    if (currentUser.isLoggedIn) await refreshMemberCatalog();
    await handlePairingFromUrl();

    const urlParams = new URLSearchParams(window.location.search);
    const requestedTab = urlParams.get("tab");
    const isInLineClient = Boolean(
        typeof liff !== "undefined" &&
        typeof liff.isInClient === "function" &&
        liff.isInClient()
    );

    switchShopMode(readSavedShopMode(), { persist: false });

    if (!currentUser.isLoggedIn || !currentMember) {
        // เข้าหน้าสมาชิกเป็นด่านแรกเสมอเมื่อยังไม่ยืนยันตัวตน
        switchTab("member");
    } else if (requestedTab === "coupons") {
        switchTab("rewards");
        if (typeof filterRewardType === "function") {
            filterRewardType("MY_COUPONS");
        }
    } else if (requestedTab && VALID_SHOP_TABS.includes(requestedTab)) {
        switchTab(requestedTab);
    } else if (isInLineClient) {
        // มาจาก LINE OA: ตรวจสอบอัตโนมัติและเริ่มที่หน้าสมาชิกเป็นด่านแรก
        switchTab("member");
    } else {
        // เข้าผ่านเว็บเบราว์เซอร์: คืนค่าแท็บที่ใช้งานล่าสุดก่อนปิดเว็บ
        const savedTab = readSavedTab();
        switchTab(savedTab || "member");
    }
});

/* =========================================================
   1. DATA FETCHING & RENDERING (FEATURED & CATALOG)
   ========================================================= */

async function fetchShopData() {
    try {
        await Promise.all([
            fetchShopInfo(),
            fetchCategories(),
            fetchFeaturedProducts(),
            fetchProducts()
        ]);
    } catch (e) {
        console.error("Error loading shop data:", e);
    }
}

async function fetchShopInfo() {
    try {
        const res = await fetch(`${API_BASE}/info`);
        const json = await res.json();
        if (json.status === "success" && json.data) {
            const info = json.data;
            window.currentShopInfo = info;
            if (info.name) {
                const storeNameEl = document.getElementById("storeName");
                if (storeNameEl) storeNameEl.textContent = info.name;
                document.title = `${info.name} | แค็ตตาล็อกและสั่งซื้อสินค้า`;
            }
            if (info.shortName) {
                const badgeEl = document.getElementById("storeBadge");
                if (badgeEl) badgeEl.textContent = info.shortName;
            }
            if (info.address) {
                const taglineEl = document.getElementById("storeTagline");
                if (taglineEl) {
                    const firstLine = info.address.split("\n")[0].trim();
                    taglineEl.textContent = firstLine || "จำหน่ายวัสดุก่อสร้าง อุปกรณ์ไฟฟ้าและประปา";
                }
            }
            if (typeof setShopCoordinates === "function" && info.latitude && info.longitude) {
                setShopCoordinates(Number(info.latitude), Number(info.longitude));
            }
            if (typeof renderMemberProfileView === "function" && document.getElementById("memberProfileHub")) {
                renderMemberProfileView();
            }
        }
    } catch (e) {
        console.warn("Could not fetch shop info:", e);
    }
}

async function fetchCategories() {
    try {
        const res = await fetch(`${API_BASE}/categories`);
        const json = await res.json();
        if (json.status === "success" && Array.isArray(json.data)) {
            categories = json.data;
            renderCategories();
        }
    } catch (e) {
        console.warn("Could not fetch categories:", e);
    }
}

function renderCategories() {
    const list = document.getElementById("categoryList");
    if (!list) return;

    let html = `<button class="cat-pill ${currentCategory === 'all' ? 'active' : ''}" data-cat="all">⭐ สินค้าแนะนำ</button>`;

    categories.forEach(c => {
        const emoji = c.emoji || getCategoryEmoji(c.name);
        html += `<button class="cat-pill ${currentCategory === String(c.id) || currentCategory === c.name ? 'active' : ''}" data-cat="${c.id}">${emoji} ${escapeHtml(c.name)}</button>`;
    });

    list.innerHTML = html;

    list.querySelectorAll(".cat-pill").forEach(btn => {
        btn.addEventListener("click", () => {
            list.querySelectorAll(".cat-pill").forEach(b => b.classList.remove("active"));
            btn.classList.add("active");
            currentCategory = btn.getAttribute("data-cat");
            currentPage = 1;
            fetchProducts(1, false);
        });
    });
}

function getCategoryEmoji(name) {
    if (!name) return "📦";
    if (name.includes("สี")) return "🎨";
    if (name.includes("เหล็ก") || name.includes("หลังคา")) return "🏗️";
    if (name.includes("ท่อ") || name.includes("PVC")) return "🚰";
    if (name.includes("ปูน") || name.includes("หิน") || name.includes("ทราย")) return "🪨";
    if (name.includes("ไม้") || name.includes("บอร์ด")) return "🏠";
    if (name.includes("ไฟ")) return "⚡";
    if (name.includes("ช่าง") || name.includes("เครื่องมือ")) return "🔨";
    if (name.includes("น็อต") || name.includes("สกรู") || name.includes("ตะปู")) return "🔩";
    if (name.includes("เสา")) return "🏛️";
    return "📦";
}

async function fetchFeaturedProducts() {
    try {
        const res = await fetch(`${API_BASE}/featured`, {headers:liffBearerHeaders()});
        const json = await res.json();
        if (json.status === "success" && Array.isArray(json.data)) {
            featuredProducts = json.data;
            renderFeatured();
        }
    } catch (e) {
        console.warn("Could not fetch featured products:", e);
    }
}

function renderFeatured() {
    const container = document.getElementById("featuredCarousel") || document.getElementById("featuredProductsList");
    if (!container) return;

    if (!featuredProducts || featuredProducts.length === 0) {
        container.innerHTML = `<p style="color:#94a3b8;font-size:13px;">ไม่มีรายการสินค้าแนะนำในขณะนี้</p>`;
        return;
    }

    container.innerHTML = featuredProducts.map(p => {
        const inCartQty = cart[p.id]?.quantity || 0;
        const isGuest = !currentUser.isLoggedIn || !currentMember;
        const isPriceLocked = Boolean(currentMember && currentMember.canViewPrice === false);
        const priceText = isGuest ? '🔒 เข้าสู่ระบบสมาชิก' : (isPriceLocked ? '🔒 ระงับสิทธิ์' : (p.retailPrice == null ? 'กำลังโหลดราคา' : `฿${formatMoney(p.retailPrice)}`));
        
        let actionBtn = '';
        if (isGuest) {
            actionBtn = `<button type="button" class="btn-add-featured" onclick="event.stopPropagation();switchTab('member')" style="background:#f59e0b;color:#fff;">เข้าสู่ระบบ</button>`;
        } else if (isPriceLocked) {
            actionBtn = `<button type="button" class="btn-add-featured" onclick="event.stopPropagation();promptContactShopForPrice()" style="background:#64748b;color:#fff;">ติดต่อร้าน</button>`;
        } else {
            actionBtn = `<button type="button" class="btn-add-featured ${inCartQty > 0 ? 'in-cart' : ''}">
                ${inCartQty > 0 ? `✓ ในตะกร้า (${inCartQty})` : '+ ใส่ตะกร้า'}
            </button>`;
        }

        return `
            <div class="featured-item-card" onclick="addToCart('${p.id}')">
                <div class="featured-item-info">
                    <strong>${escapeHtml(p.name)}</strong>
                    <span style="${isGuest || isPriceLocked ? 'font-size:11px;color:#b45309;font-weight:700;' : ''}">${priceText}</span>
                </div>
                ${actionBtn}
            </div>
        `;
    }).join('');
}

function promptContactShopForPrice() {
    Swal.fire({
        title: "สิทธิ์ดูราคาถูกระงับ",
        html: `
            <div style="text-align:left;font-size:13px;line-height:1.6;color:#334155;">
                เนื่องจากท่านยังไม่มีประวัติการซื้อสินค้าที่ร้านภายใน 3 วันหลังจากลงทะเบียนสมาชิก<br><br>
                กรุณาติดต่อหน้าร้าน <strong>ร้าน ส.บริการ ท่าข้าม</strong> หรือสั่งซื้อสินค้าหน้าร้านอย่างน้อย 1 บิล เพื่อเปิดสิทธิ์ดูราคาสินค้าครับ<br><br>
                📞 โทร: <strong>085-1377402, 086-1991923</strong>
            </div>
        `,
        icon: "warning",
        confirmButtonText: "รับทราบ",
        confirmButtonColor: "#059669"
    });
}

function openFeaturedSheet() {
    renderFeatured();
    const sheet = document.getElementById("featuredSheet");
    const backdrop = document.getElementById("shopSheetBackdrop");
    if (backdrop) backdrop.classList.add("is-open");
    if (sheet) {
        sheet.classList.remove("hidden");
        sheet.classList.add("is-open");
        sheet.setAttribute("aria-hidden", "false");
    }
}

function closeFeaturedSheet() {
    const sheet = document.getElementById("featuredSheet");
    const backdrop = document.getElementById("shopSheetBackdrop");
    if (sheet) {
        sheet.classList.remove("is-open");
        sheet.setAttribute("aria-hidden", "true");
    }
    const cartBlock = document.getElementById("cartItemsBlock");
    if (backdrop && (!cartBlock || !cartBlock.classList.contains("is-open"))) {
        backdrop.classList.remove("is-open");
    }
}

function closeShopSheets() {
    closeFeaturedSheet();
    if (typeof closeCartSheet === "function") {
        closeCartSheet();
    }
}

function updateLoadMoreVisibility() {
    const wrap = document.getElementById("loadMoreProductsWrap");
    const btn = document.getElementById("loadMoreProductsBtn");
    if (wrap) {
        wrap.classList.toggle("hidden", !hasMoreProducts || allProducts.length === 0);
    }
    if (btn) {
        btn.disabled = isLoadingMoreProducts;
        btn.textContent = isLoadingMoreProducts
            ? "กำลังโหลดเพิ่มเติม..."
            : `โหลดสินค้าเพิ่มเติม (แสดงแล้ว ${allProducts.length} รายการ)`;
    }
}

async function fetchProducts(page = 1, append = false) {
    const grid = document.getElementById("productGrid");
    const noProds = document.getElementById("noProducts");
    const countEl = document.getElementById("productCount");

    if (append) {
        if (isLoadingMoreProducts) return;
        isLoadingMoreProducts = true;
        updateLoadMoreVisibility();
    }

    try {
        let url = `${API_BASE}/products?page=${page}&limit=${PRODUCT_PAGE_LIMIT}&category_id=${encodeURIComponent(currentCategory)}&category=${encodeURIComponent(currentCategory)}`;
        if (searchKeyword) {
            url += `&q=${encodeURIComponent(searchKeyword)}&search=${encodeURIComponent(searchKeyword)}`;
        }

        const res = await fetch(url, { headers: liffBearerHeaders() });
        const json = await res.json();

        if (json.status === "success" && Array.isArray(json.data)) {
            if (append) {
                const existingIds = new Set(allProducts.map(item => String(item.id)));
                json.data.forEach(item => {
                    if (!existingIds.has(String(item.id))) {
                        allProducts.push(item);
                    }
                });
            } else {
                allProducts = json.data;
            }
            currentPage = page;
            hasMoreProducts = json.data.length >= PRODUCT_PAGE_LIMIT;

            if (countEl) {
                countEl.textContent = hasMoreProducts
                    ? `${allProducts.length}+ รายการ`
                    : `${allProducts.length} รายการ`;
            }
            renderProductGrid();
            if (noProds) {
                noProds.classList.toggle("hidden", allProducts.length > 0);
            }
        }
    } catch (e) {
        console.error("Error fetching products:", e);
    } finally {
        if (append) isLoadingMoreProducts = false;
        updateLoadMoreVisibility();
    }
}

async function loadMoreProducts() {
    if (!hasMoreProducts || isLoadingMoreProducts) return;
    await fetchProducts(currentPage + 1, true);
}

function renderProductGrid() {
    const grid = document.getElementById("productGrid");
    if (!grid) return;

    const isPaintCategory = currentCategory === "paints_coatings" || 
                            currentCategory === "10" || 
                            String(currentCategory).includes("สี") || 
                            String(currentCategory).toLowerCase().includes("paint") ||
                            (categories.find(c => String(c.id) === String(currentCategory))?.name?.includes("สี") ?? false) ||
                            (searchKeyword && searchKeyword.includes("สี"));

    const isMetalSheetCategory = currentCategory === "roofing_steel" || 
                                 currentCategory === "steel" ||
                                 currentCategory === "4" || 
                                 currentCategory === "roof_metalsheet" ||
                                 String(currentCategory).includes("หลังคา") || 
                                 String(currentCategory).includes("เหล็ก") || 
                                 (categories.find(c => String(c.id) === String(currentCategory))?.name?.includes("หลังคา") ?? false) ||
                                 (categories.find(c => String(c.id) === String(currentCategory))?.name?.includes("เหล็ก") ?? false) ||
                                 (searchKeyword && (searchKeyword.includes("เมทัล") || searchKeyword.includes("หลังคา") || searchKeyword.includes("ชีท") || searchKeyword.includes("ลอน") || searchKeyword.includes("เหล็ก")));

    // Control top banners cleanly (single banner source of truth)
    const paintBanner = document.getElementById("paintStudioBanner");
    if (paintBanner) {
        paintBanner.style.display = isPaintCategory ? "flex" : "none";
    }

    const metalBanner = document.getElementById("metalSheetStudioBanner");
    if (metalBanner) {
        metalBanner.style.display = isMetalSheetCategory ? "flex" : "none";
    }

    grid.innerHTML = allProducts.map(p => {
        const inCartQty = cart[p.id]?.quantity || 0;
        const hasImg = p.imageUrl && p.imageUrl.trim().length > 0;
        const unitText = p.unit ? ` / ${escapeHtml(p.unit)}` : '';
        const outOfStock = isOutOfStock(p);

        const isGuest = !currentUser.isLoggedIn || !currentMember;
        const isPriceLocked = Boolean(currentMember && currentMember.canViewPrice === false);

        let priceRowHtml = '';
        let footerHtml = '';

        if (isGuest) {
            priceRowHtml = `
                <div style="background:#fef3c7;border:1px solid #fde68a;border-radius:6px;padding:3px 6px;color:#b45309;font-size:11px;font-weight:700;line-height:1.3;">
                    🔒 เข้าสู่ระบบสมาชิกเพื่อดูราคา
                </div>
            `;
            footerHtml = `
                <button type="button" class="btn-add-cart" onclick="switchTab('member')" style="background:#f59e0b;font-size:12px;">
                    🔑 เข้าสู่ระบบสมาชิก
                </button>
            `;
        } else if (isPriceLocked) {
            priceRowHtml = `
                <div style="background:#fee2e2;border:1px solid #fecaca;border-radius:6px;padding:3px 6px;color:#b91c1c;font-size:11px;font-weight:700;line-height:1.3;">
                    🔒 สิทธิ์ดูราคาถูกระงับ
                </div>
            `;
            footerHtml = `
                <button type="button" class="btn-add-cart" onclick="promptContactShopForPrice()" style="background:#64748b;font-size:12px;">
                    📞 ติดต่อร้านค้า
                </button>
            `;
        } else if (p.retailPrice == null) {
            priceRowHtml = "<span>ยังโหลดราคาไม่สำเร็จ</span>";
            footerHtml = '<button type="button" class="btn-add-cart" onclick="refreshMemberCatalog()">โหลดราคาใหม่</button>';
        } else {
            priceRowHtml = `
                <span class="product-price">฿${formatMoney(p.retailPrice)}</span>
                <span class="product-unit">${unitText}</span>
            `;
            footerHtml = inCartQty > 0 ? `
                <div class="grid-qty-stepper">
                    <button type="button" onclick="changeCartQty('${p.id}', -1)" aria-label="ลดจำนวน">−</button>
                    <input type="number" class="qty-input" value="${inCartQty}" min="1" step="1" inputmode="numeric" onfocus="this.select()" onchange="setCartQty('${p.id}', this.value, this)" onkeyup="if(event.key==='Enter') this.blur()" aria-label="ระบุจำนวน">
                    <button type="button" onclick="changeCartQty('${p.id}', 1)" ${outOfStock ? 'disabled' : ''} aria-label="เพิ่มจำนวน">+</button>
                </div>
            ` : `
                <button type="button" class="btn-add-cart" onclick="addToCart('${p.id}')" ${outOfStock ? 'disabled' : ''}>
                    ${outOfStock ? 'สินค้าหมด' : '+ ใส่ตะกร้า'}
                </button>
            `;
        }

        return `
            <div class="product-card ${outOfStock ? 'is-out-of-stock' : ''}" id="productCard-${p.id}">
                <div class="product-img-wrapper">
                    ${hasImg ? 
                        `<img src="${escapeHtml(p.imageUrl)}" alt="${escapeHtml(p.name)}" class="product-img" loading="lazy">` : 
                        `<div class="product-img-fallback">${getCategoryEmoji(p.categoryName || '')}</div>`
                    }
                    ${outOfStock ? `<div class="out-of-stock-badge">สินค้าหมด</div>` : ''}
                </div>
                <div class="product-card-body">
                    <div class="product-title" title="${escapeHtml(p.name)}">${escapeHtml(p.name)}</div>
                    <div class="product-price-row">
                        ${priceRowHtml}
                    </div>
                </div>
                <div class="product-card-footer">
                    ${footerHtml}
                </div>
            </div>
        `;
    }).join('');
}

function isOutOfStock(p) {
    if (p.stockQuantity === null || p.stockQuantity === undefined) return false;
    return Number(p.stockQuantity) <= 0;
}

/* =========================================================
   2. UNIFIED NAVIGATION & EVENT LISTENERS
   ========================================================= */

function initUnifiedNavigation() {
    document.querySelectorAll(".tab-button, .bottom-nav-item").forEach(btn => {
        btn.addEventListener("click", () => {
            const tabName = btn.getAttribute("data-tab");
            if (tabName) switchTab(tabName);
        });
    });
}

function switchTab(tabName) {
    if (VALID_SHOP_TABS.includes(tabName) && currentUser.isLoggedIn && currentMember) {
        saveLastTab(tabName);
    }

    document.querySelectorAll(".tab-button, .bottom-nav-item").forEach(b => {
        b.classList.toggle("active", b.getAttribute("data-tab") === tabName);
    });

    document.querySelectorAll("[data-tab-panel]").forEach(c => {
        const isActive = c.getAttribute("data-tab-panel") === tabName;
        c.classList.toggle("active", isActive);
        if (isActive) {
            c.removeAttribute("hidden");
            if (typeof window !== "undefined" && typeof window.scrollTo === "function") {
                window.scrollTo({ top: 0, behavior: 'smooth' });
            }
        } else {
            c.setAttribute("hidden", "true");
        }
    });

    if (tabName === "shop") {
        if (typeof populateCheckoutCoupons === "function") populateCheckoutCoupons();
    } else if (tabName === "rewards") {
        if (typeof loadRewardsAndCoupons === "function") loadRewardsAndCoupons();
    } else if (tabName === "history") {
        if (typeof loadMemberHistory === "function") loadMemberHistory();
    } else if (tabName === "member") {
        if (typeof renderMemberProfileView === "function") renderMemberProfileView();
    }
}

function initEventListeners() {
    const searchInput = document.getElementById("searchInput");
    const clearSearchBtn = document.getElementById("clearSearchBtn");
    if (searchInput) {
        searchInput.addEventListener("input", (e) => {
            if (clearSearchBtn) {
                clearSearchBtn.classList.toggle("hidden", !e.target.value);
            }
            if (searchDebounceTimer) clearTimeout(searchDebounceTimer);
            searchDebounceTimer = setTimeout(() => {
                searchKeyword = e.target.value.trim();
                currentPage = 1;
                fetchProducts(1, false);
            }, 300);
        });
    }
    if (clearSearchBtn && searchInput) {
        clearSearchBtn.addEventListener("click", () => {
            if (searchDebounceTimer) clearTimeout(searchDebounceTimer);
            searchInput.value = "";
            searchKeyword = "";
            currentPage = 1;
            clearSearchBtn.classList.add("hidden");
            fetchProducts(1, false);
            if (typeof searchInput.focus === "function") searchInput.focus();
        });
    }
}

/* =========================================================
   3. UTILITY FUNCTIONS
   ========================================================= */

function formatMoney(amount) {
    const num = Number(amount) || 0;
    return num.toLocaleString("th-TH", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
}

function formatQuantity(qty) {
    const num = Number(qty) || 0;
    return num % 1 === 0 ? num.toString() : num.toFixed(2);
}

function escapeHtml(str) {
    if (!str) return "";
    return String(str)
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
        .replace(/'/g, "&#039;");
}

function safeHttpUrl(url) {
    if (!url) return "";
    url = url.trim();
    if (url.startsWith("http://") || url.startsWith("https://")) {
        return url;
    }
    return "";
}
