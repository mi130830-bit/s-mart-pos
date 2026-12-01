const LIFF_ID = "2009815377-VjmykeWs";
const PDPA_NOTICE_URL = "/public/pdpa.html";
const PDPA_POLICY_VERSION = "2026-12-01";
const MEMBER_PROFILE_STORAGE_KEY = "smartpos_shop_member_profile";
const MEMBER_TOKEN_STORAGE_KEY = "smartpos_shop_liff_token";
const PHONE_SESSION_KEY = "smartpos_shop_member_token";
const LOGGED_OUT_KEY = "smartpos_shop_logged_out";

function validateOptionalThaiNationalIdClient(rawInput) {
    const raw = String(rawInput || "").trim();
    if (!raw) return { valid: true, value: null };
    const cleaned = raw.replace(/[\s\-]/g, "");
    if (!/^\d{13}$/.test(cleaned)) {
        return { valid: false, message: "เลขบัตรประชาชนต้องเป็นตัวเลข 13 หลักครับ (หรือเว้นว่างเพื่อข้าม)" };
    }
    let sum = 0;
    for (let i = 0; i < 12; i++) {
        sum += Number(cleaned[i]) * (13 - i);
    }
    const checkDigit = (11 - (sum % 11)) % 10;
    if (checkDigit !== Number(cleaned[12])) {
        return { valid: false, message: "เลขบัตรประชาชน 13 หลักไม่ถูกต้อง กรุณาตรวจสอบอีกครั้ง (หรือเว้นว่างเพื่อข้าม)" };
    }
    return { valid: true, value: cleaned };
}

function secureMemberUuid() {
    if (globalThis.crypto?.randomUUID) return globalThis.crypto.randomUUID();
    if (!globalThis.crypto?.getRandomValues) throw new Error("กรุณาเปิดเว็บผ่าน HTTPS");
    const bytes = globalThis.crypto.getRandomValues(new Uint8Array(16));
    bytes[6] = (bytes[6] & 15) | 64; bytes[8] = (bytes[8] & 63) | 128;
    const hex = Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('');
    return [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-');
}
function pendingMemberRequest(action, payload) {
    const key = 'smartpos_member_request_' + action;
    const fingerprint = JSON.stringify(payload);
    let saved; try { saved = JSON.parse(localStorage.getItem(key)); } catch (_) {}
    if (!saved || saved.fingerprint !== fingerprint) {
        saved = {fingerprint, id: secureMemberUuid()};
        localStorage.setItem(key, JSON.stringify(saved));
    }
    return saved.id;
}
function finishMemberRequest(action) { localStorage.removeItem('smartpos_member_request_' + action); }
function liffBearerHeaders(includeJson = false, lineOnly = false) {
    const headers = {};
    const token = lineOnly ? liffIdToken : (localStorage.getItem(PHONE_SESSION_KEY) || liffIdToken);
    if (token) headers.Authorization = 'Bearer ' + token;
    if (includeJson) headers['Content-Type'] = 'application/json';
    return headers;
}
function loadSavedMemberSession() {
    // Cached personal details alone never authenticate without a live session token.
    currentUser.isLoggedIn = false;
    currentMember = null;
    if (localStorage.getItem(LOGGED_OUT_KEY)) return;
    const sessionToken = localStorage.getItem(PHONE_SESSION_KEY);
    const savedProfile = localStorage.getItem(MEMBER_PROFILE_STORAGE_KEY);
    if (!sessionToken || !savedProfile) return;
    try {
        const cust = JSON.parse(savedProfile);
        if (cust && typeof cust === "object" && (cust.id || cust.phone || cust.memberCode)) {
            currentMember = cust;
            currentUser = { ...currentUser, ...cust, isLoggedIn: true };
        }
    } catch (_) {}
}
function saveMemberSession(memberData) {
    if (!memberData || typeof memberData !== "object") return;
    // เก็บเฉพาะข้อมูลสรุปที่ไม่ละเอียดอ่อนใน localStorage (ไม่เก็บเบอร์โทร/ที่อยู่/พิกัด/เลขบัตรเต็ม)
    const minimalProfile = {
        id: memberData.id ?? null,
        memberCode: memberData.memberCode || "",
        name: memberData.name || "",
        phoneOwnerName: memberData.phoneOwnerName || "",
        legalFullName: memberData.legalFullName || "",
        hasNationalId: Boolean(memberData.hasNationalId),
        nationalIdMasked: memberData.nationalIdMasked || null,
        hasTaxProfile: Boolean(memberData.hasTaxProfile),
        pdpaAccepted: Boolean(memberData.pdpaAccepted),
        pdpaVersion: memberData.pdpaVersion || null,
        memberTier: memberData.memberTier || "ลูกค้าทั่วไป",
        loyaltyLevel: memberData.loyaltyLevel || "CUSTOMER",
        points: Number(memberData.points || 0),
        canViewPrice: memberData.canViewPrice !== false,
        isPinConfigured: Boolean(memberData.isPinConfigured),
        requireSetPin: Boolean(memberData.requireSetPin),
    };
    localStorage.setItem(MEMBER_PROFILE_STORAGE_KEY, JSON.stringify(minimalProfile));
}
function acceptMemberResult(json) {
    if (json.memberToken) localStorage.setItem(PHONE_SESSION_KEY, json.memberToken);
    localStorage.removeItem(LOGGED_OUT_KEY);
    const cust = json.customer;
    currentMember = cust;
    currentUser = {...currentUser, ...cust, isLoggedIn: true};
    saveMemberSession(cust);
    prefillCustomerForm(currentUser); updateUserUI(); renderMemberHome();
    if (typeof renderMemberProfileView === "function" && document.getElementById("memberProfileHub")) {
        renderMemberProfileView();
    }
}
function clearMemberSession() {
    localStorage.removeItem(MEMBER_PROFILE_STORAGE_KEY);
    localStorage.removeItem(MEMBER_TOKEN_STORAGE_KEY);
    localStorage.removeItem(PHONE_SESSION_KEY);
    localStorage.removeItem("smartpos_saved_customer_info");
    localStorage.removeItem("smartpos_shop_last_tab");
    localStorage.removeItem("smartpos_shop_last_mode");
    localStorage.removeItem("smartpos_shop_cart");
    localStorage.removeItem("smartpos_cart_request_id");
    if (typeof window !== "undefined") window._pinSetupPrompted = false;
    liffIdToken = null; currentMember = null;
    currentUser = {lineUserId:'', lineDisplayName:'', linePictureUrl:'', name:'', phone:'', address:'', shippingAddress:'', gpsLocation:'', distanceKm:0, memberTier:'ลูกค้าทั่วไป', points:0, isLoggedIn:false};
    myRedeemedCoupons = [];
    if (typeof cart !== "undefined") {
        cart = {};
        if (typeof updateCartUI === "function") updateCartUI();
    }
    if (typeof populateCheckoutCoupons === "function") populateCheckoutCoupons();
    for (const id of ['custNameInput','custPhoneInput','custAddressInput','custGpsInput']) {
        const element = document.getElementById(id); if (element) element.value = '';
    }
    updateUserUI(); renderMemberHome();
}
async function refreshMemberCatalog() {
    if (typeof fetchProducts === 'function') await Promise.all([fetchProducts(), fetchFeaturedProducts()]);
}
async function initLiffAuth() {
    loadSavedMemberSession();
    if (localStorage.getItem(LOGGED_OUT_KEY)) {
        updateUserUI();
        renderMemberHome();
        return;
    }

    let authenticated = false;
    try {
        if (typeof liff !== 'undefined') {
            await liff.init({ liffId: LIFF_ID });
            if (liff.isLoggedIn()) {
                liffIdToken = liff.getIDToken();
                try {
                    const profile = await liff.getProfile();
                    currentUser.lineUserId = profile.userId || '';
                    currentUser.lineDisplayName = profile.displayName || '';
                    currentUser.linePictureUrl = profile.pictureUrl || '';
                } catch (_) {}
                authenticated = await fetchCustomerProfile();
            } else if (typeof liff.isInClient === 'function' && liff.isInClient()) {
                liff.login({ redirectUri: window.location.href });
                return;
            }
        }
    } catch (error) {
        console.warn('Member authentication unavailable', error);
    }

    if (!authenticated && localStorage.getItem(PHONE_SESSION_KEY)) {
        try {
            authenticated = await fetchCustomerProfile();
        } catch (_) {}
    }

    try {
        if (authenticated) {
            await Promise.allSettled([refreshMemberCatalog(), fetchMyCoupons({ silent: true })]);
        }
    } finally {
        updateUserUI();
        renderMemberHome();
        if (typeof renderMemberProfileView === "function" && document.getElementById("memberProfileHub")) {
            renderMemberProfileView();
        }
    }
}
async function fetchCustomerProfile() {
    const res = await fetch('/api/v1/shop-member/me', {headers:liffBearerHeaders()});
    const json = await res.json();
    if (res.status === 401) { clearMemberSession(); return false; }
    if (!res.ok) throw new Error('ไม่สามารถตรวจสอบสมาชิกได้ กรุณาลองใหม่');
    if (json.exists && json.customer) {
        acceptMemberResult(json);
        const alreadyPrompted = typeof window !== "undefined" && window._pinSetupPrompted;
        if (!alreadyPrompted && json.customer.requireSetPin && (liffIdToken || localStorage.getItem(PHONE_SESSION_KEY))) {
            if (typeof window !== "undefined") window._pinSetupPrompted = true;
            setTimeout(() => promptFirstTimePinSetup(json.customer.phone), 600);
        }
        return true;
    }
    currentMember = null; currentUser.isLoggedIn = false; currentUser.points = 0;
    localStorage.removeItem(MEMBER_PROFILE_STORAGE_KEY);
    updateUserUI(); renderMemberHome(); return false;
}

function prefillCustomerForm(user) {
    if (!user) return;
    const nameInp = document.getElementById("custNameInput");
    const phoneInp = document.getElementById("custPhoneInput");
    const addrInp = document.getElementById("custAddressInput");
    const gpsInput = document.getElementById("custGpsInput");
    const gpsLink = document.getElementById("gpsMapLink");

    if (nameInp && user.name) nameInp.value = user.name;
    if (phoneInp && user.phone) phoneInp.value = user.phone;

    // ที่อยู่จัดส่ง: เลือก shippingAddress หน้างานเป็นหลัก หากไม่มีค่อยใช้ address ตามบัตร
    const effectiveAddress = user.shippingAddress || (currentMember && currentMember.shippingAddress) || user.address || "";
    if (addrInp && effectiveAddress) {
        addrInp.value = effectiveAddress;
    }

    // พิกัดแผนที่: ดึงจาก user.gpsLocation หรือ currentMember
    const gps = user.gpsLocation || (currentMember && currentMember.gpsLocation) || 
                (user.shippingAddress && (user.shippingAddress.includes(",") || user.shippingAddress.startsWith("http")) ? user.shippingAddress : "");
    if (gps) {
        if (gpsInput) gpsInput.value = gps;
        if (gpsLink) {
            const safeMap = safeHttpUrl(gps.startsWith("http") ? gps : `https://www.google.com/maps?q=${encodeURIComponent(gps)}`);
            if (safeMap) {
                gpsLink.href = safeMap;
                gpsLink.classList.remove("hidden");
            }
        }
    }
}

function updateUserUI() {
    const avatarEl = document.getElementById("userAvatar");
    const nameEl = document.getElementById("userName");
    const tierEl = document.getElementById("userTier");
    const membershipBanner = document.getElementById("membershipBanner");

    if (!nameEl || !tierEl) return;

    if (currentUser.isLoggedIn && currentMember) {
        nameEl.innerText = currentUser.name || currentUser.lineDisplayName || "ลูกค้าสมาชิก";
        const loyaltyLabel = currentMember?.loyaltyLevel === "CONTRACTOR_PLUS" ? "🛠️ ช่าง Pro+" : 
                             currentMember?.loyaltyLevel === "CONTRACTOR_PRO" ? "🛠️ ช่าง Pro" : 
                             currentMember?.loyaltySegment === "CONTRACTOR" ? "🛠️ ช่างรับเหมา" : 
                             currentMember?.isRegularCustomer ? "👑 ลูกค้าประจำ" : currentUser.memberTier;
        tierEl.innerText = `${loyaltyLabel}${currentUser.points > 0 ? ` · ${currentUser.points} แต้ม` : ''}`;
        if (currentUser.linePictureUrl && avatarEl) {
            const safeAvatar = safeHttpUrl(currentUser.linePictureUrl);
            if (safeAvatar) avatarEl.src = safeAvatar;
        }
    } else if (currentUser.lineDisplayName) {
        nameEl.innerText = `${currentUser.lineDisplayName} (ยังไม่เป็นสมาชิก)`;
        tierEl.innerText = "แตะเพื่อเชื่อมโยงเบอร์ / สมัครสมาชิก";
        if (currentUser.linePictureUrl && avatarEl) {
            const safeAvatar = safeHttpUrl(currentUser.linePictureUrl);
            if (safeAvatar) avatarEl.src = safeAvatar;
        }
    } else {
        nameEl.innerText = "ลูกค้าทั่วไป (ยังไม่เข้าสู่ระบบ)";
        tierEl.innerText = "แตะเพื่อเข้าสู่ระบบ / เช็คแต้ม";
    }
    membershipBanner?.classList.toggle("hidden", !currentUser.isLoggedIn || Boolean(currentMember));
    if (membershipBanner) membershipBanner.onclick = () => switchTab("member");
}

/* =========================================================
   MULTI-CHANNEL LOGIN (LINE SSO / PHONE NUMBER)
   ========================================================= */

function openProfileInfo() {
    if (!currentUser.isLoggedIn) {
        showLoginOptionsModal();
        return;
    }

    Swal.fire({
        title: `👤 ${escapeHtml(currentUser.name || currentUser.lineDisplayName || "ลูกค้าสมาชิก")}`,
        html: `
            <div style="text-align: left; font-size: 14px; line-height: 1.8; background: #f0fdf4; border: 1.5px solid #a7f3d0; padding: 14px; border-radius: 12px; margin-bottom: 12px;">
                <p><strong>ระดับสมาชิก:</strong> <span style="color:#059669;font-weight:800;">${escapeHtml(currentUser.memberTier)}</span></p>
                <p><strong>แต้มสะสม:</strong> <span style="color:#047857;font-weight:800;">💎 ${currentUser.points} แต้ม</span></p>
                <p><strong>เบอร์โทรศัพท์:</strong> ${escapeHtml(currentUser.phone || 'ยังไม่ได้ระบุ')}</p>
                <p><strong>ที่อยู่จัดส่งประจำ:</strong> ${escapeHtml(currentUser.address || 'ยังไม่ได้ระบุ')}</p>
            </div>
            <button type="button" onclick="logoutMember()" style="background:#fee2e2;color:#b91c1c;border:1px solid #fca5a5;padding:8px 16px;border-radius:8px;font-size:13px;font-weight:700;cursor:pointer;width:100%;">
                🚪 ออกจากระบบ / สลับบัญชี
            </button>
        `,
        showConfirmButton: true,
        confirmButtonText: "ปิดหน้าต่าง",
        confirmButtonColor: "#059669",
    });
}

function showLoginOptionsModal() {
    if (currentUser.isLoggedIn && currentMember) {
        console.log("User is already logged in, ignoring login options modal.");
        return;
    }
    Swal.fire({
        title: "🔑 เข้าสู่ระบบสมาชิก",
        html: `
            <div style="text-align: left; font-size: 13px; color: #475569; margin-bottom: 16px; line-height: 1.6;">
                เข้าสู่ระบบเพื่อสะสมแต้ม ดูประวัติการสั่งซื้อ และรับสิทธิ์ราคาช่างพิเศษครับ
            </div>
            <div style="display: flex; flex-direction: column; gap: 10px;">
                <button type="button" id="btnPhoneLoginModal" style="background:#059669;color:#fff;border:none;padding:12px;border-radius:10px;font-size:14px;font-weight:800;cursor:pointer;display:flex;align-items:center;justify-content:center;gap:8px;box-shadow:0 2px 8px rgba(5,150,105,0.3);">
                    📱 เคยซื้อที่ร้านแล้ว (เชื่อมโยงเบอร์เดิม)
                </button>
                <button type="button" id="btnRegisterModal" style="background:#f0fdf4;color:#047857;border:1.5px solid #059669;padding:12px;border-radius:10px;font-size:14px;font-weight:800;cursor:pointer;display:flex;align-items:center;justify-content:center;gap:8px;">
                    📝 ลูกค้าใหม่ (ลงทะเบียนสมาชิก)
                </button>
                <button type="button" id="btnLineLoginModal" style="background:#06c755;color:#fff;border:none;padding:10px;border-radius:10px;font-size:13px;font-weight:700;cursor:pointer;display:flex;align-items:center;justify-content:center;gap:8px;">
                    🟢 เข้าสู่ระบบด้วย LINE
                </button>
            </div>
        `,
        showConfirmButton: false,
        showCloseButton: true,
        didOpen: () => {
            document.getElementById("btnPhoneLoginModal")?.addEventListener("click", () => {
                Swal.close();
                promptPhoneLogin();
            });
            document.getElementById("btnRegisterModal")?.addEventListener("click", () => {
                Swal.close();
                promptNewMemberRegister();
            });
            document.getElementById("btnLineLoginModal")?.addEventListener("click", () => {
                Swal.close();
                loginWithLine();
            });
        }
    });
}

async function loginWithLine() {
    try {
        if (typeof liff === "undefined") {
            window.location.href = `https://liff.line.me/${LIFF_ID}`;
            return;
        }

        await liff.init({ liffId: LIFF_ID });

        localStorage.removeItem(LOGGED_OUT_KEY);
        localStorage.removeItem(PHONE_SESSION_KEY);
        if (liff.isLoggedIn()) {
            liffIdToken = liff.getIDToken();
            await fetchCustomerProfile();
            await refreshMemberCatalog();
            Swal.fire({
                title: "✅ เข้าสู่ระบบแล้ว",
                text: `ยินดีต้อนรับ ${currentUser.name || currentUser.lineDisplayName}`,
                icon: "success",
                timer: 1500,
                showConfirmButton: false
            });
            return;
        }

        const isLocalOrHttp = window.location.protocol === "http:" || 
                              window.location.hostname === "localhost" || 
                              window.location.hostname === "127.0.0.1";

        if (isLocalOrHttp) {
            Swal.fire({
                title: "🟢 เข้าสู่ระบบด้วย LINE",
                html: `
                    <p style="font-size:13px;color:#475569;line-height:1.6;margin-bottom:14px;">
                        การเข้าสู่ระบบด้วย LINE จำเป็นต้องเชื่อมต่อผ่าน LINE App หรือโดเมนที่มี HTTPS ครับ
                    </p>
                    <a href="https://liff.line.me/${LIFF_ID}" style="display:block;background:#06c755;color:#fff;padding:12px;border-radius:10px;text-decoration:none;font-weight:800;margin-bottom:10px;font-size:14px;box-shadow:0 2px 8px rgba(6,199,85,0.3);">
                        📲 เปิดหน้าเว็บผ่าน LINE App
                    </a>
                    <button type="button" onclick="Swal.close(); promptPhoneLogin();" style="background:#f0fdf4;color:#047857;border:1.5px solid #059669;padding:10px;border-radius:10px;font-size:13px;font-weight:700;width:100%;cursor:pointer;">
                        📱 หรือเข้าสู่ระบบด้วยเบอร์โทรศัพท์ (คลิกที่นี่)
                    </button>
                `,
                showConfirmButton: false,
                showCloseButton: true
            });
        } else {
            liff.login({ redirectUri: window.location.href });
        }
    } catch (err) {
        console.warn("LINE Login attempt error, redirecting to LIFF URL:", err);
        window.location.href = `https://liff.line.me/${LIFF_ID}`;
    }
}

function promptPhoneLogin(initialPhone = "") {
    if (currentUser.isLoggedIn && currentMember) {
        console.log("User is already logged in, ignoring login prompt.");
        return;
    }
    const hasLine = Boolean(liffIdToken && currentUser.lineUserId);
    Swal.fire({
        title: "📱 เข้าสู่ระบบ / เชื่อมโยงเบอร์สมาชิก",
        html: `
            <div style="text-align:left;font-size:13px;padding:4px 0;">
                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">📱 เบอร์โทรศัพท์ที่เคยใช้กับทางร้าน</label>
                <input id="swalLoginPhone" class="swal2-input" type="tel" style="margin:0 0 12px;width:100%;font-size:15px;" placeholder="เช่น 0812345678" value="${escapeHtml(initialPhone)}" autofocus>
                
                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">🔒 รหัส PIN (4-6 หลัก)</label>
                <input id="swalLoginPin" class="swal2-input" type="password" maxlength="6" inputmode="numeric" style="margin:0 0 8px;width:100%;font-size:15px;letter-spacing:2px;" placeholder="กรอกรหัส PIN ที่ตั้งไว้">
                
                <div style="background:#f0fdf4;border:1px solid #d1fae5;border-radius:10px;padding:10px 12px;margin-top:8px;">
                    <small style="color:#047857;display:block;font-size:11.5px;line-height:1.5;">
                        💡 <strong>ยังไม่เคยตั้งรหัส PIN หรือจำไม่ได้?</strong><br>
                        ${hasLine
                            ? 'ท่านเปิดผ่าน LINE แล้ว สามารถกดปุ่มสีเขียวด้านล่างเพื่อ <strong>ผูกเบอร์ผ่าน LINE โดยไม่ต้องใช้รหัส PIN</strong> ได้เลยครับ'
                            : 'แนะนำให้เปิดผ่าน <strong>LINE OA ของร้าน</strong> เพื่อผูกเบอร์และตั้งรหัส PIN ใหม่ หรือติดต่อหน้าร้านเพื่อขอรีเซ็ตรหัสครับ'}
                    </small>
                    ${hasLine ? `
                        <button type="button" id="swalQuickLinkLineBtn" style="margin-top:8px;width:100%;background:#06c755;color:#fff;border:none;padding:9px 12px;border-radius:8px;font-weight:800;font-size:12.5px;cursor:pointer;">
                            🟢 ผูกเบอร์นี้กับ LINE (ไม่ต้องใช้ PIN เดิม)
                        </button>
                    ` : ''}
                </div>
            </div>
        `,
        showCancelButton: true,
        confirmButtonText: "🔗 เข้าสู่ระบบด้วย PIN",
        cancelButtonText: "ยกเลิก",
        confirmButtonColor: "#059669",
        didOpen: () => {
            document.getElementById("swalQuickLinkLineBtn")?.addEventListener("click", async () => {
                const phone = document.getElementById("swalLoginPhone")?.value?.trim() || "";
                if (!phone || phone.length < 9) {
                    Swal.showValidationMessage("กรุณาระบุเบอร์โทรศัพท์ให้ถูกต้อง (9-10 หลัก) ครับ");
                    return;
                }
                Swal.close();
                await linkPhoneViaLineAndSetupPin(phone);
            });
        },
        preConfirm: () => {
            const phone = document.getElementById("swalLoginPhone")?.value?.trim() || "";
            const pin = document.getElementById("swalLoginPin")?.value?.trim() || "";
            if (!phone || phone.length < 8) {
                Swal.showValidationMessage("กรุณาระบุเบอร์โทรศัพท์ให้ถูกต้องครับ");
                return false;
            }
            if (!pin || pin.length < 4) {
                Swal.showValidationMessage("กรุณากรอกรหัส PIN อย่างน้อย 4 หลักครับ");
                return false;
            }
            return { phone, pin };
        }
    }).then(async (result) => {
        if (result.isConfirmed && result.value) {
            await performPhoneLogin(result.value.phone, result.value.pin);
        }
    });
}

function linkPhoneViaLineAndSetupPin(phoneNumber) {
    if (!liffIdToken) {
        loginWithLine();
        return;
    }
    const prefillPhoneOwner = currentUser.lineDisplayName || "";
    Swal.fire({
        title: "🟢 ผูกเบอร์ / สมัครสมาชิกผ่าน LINE",
        width: "min(94vw, 480px)",
        html: `
            <div style="text-align:left;font-size:13px;padding:4px 0;">
                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">📱 เบอร์โทรศัพท์ *</label>
                <input id="swalLineRegPhone" class="swal2-input" type="tel" style="margin:0 0 10px;width:100%;font-size:14px;" value="${escapeHtml(phoneNumber || '')}" placeholder="เช่น 0812345678">

                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">🏷️ ชื่อ (ที่เบอร์พ่วงอยู่) *</label>
                <input id="swalLineRegPhoneOwner" class="swal2-input" type="text" style="margin:0 0 10px;width:100%;font-size:14px;" value="${escapeHtml(prefillPhoneOwner)}" placeholder="เช่น ช่างสมชาย / ชื่อเจ้าของเบอร์">

                <div style="background:#fffbeb;border:1px solid #fde68a;border-radius:12px;padding:10px 12px;margin:8px 0 10px;">
                    <div style="font-size:12px;font-weight:800;color:#92400e;margin-bottom:8px;">
                        🎁 ข้อมูลสำหรับแลกรางวัล &amp; หัก ณ ที่จ่าย (ข้ามได้ เติมภายหลังได้)
                    </div>
                    <label style="font-weight:700;color:#475569;display:block;margin-bottom:4px;font-size:12px;">👤 ชื่อ - นามสกุลจริง (ตามบัตรประชาชน)</label>
                    <input id="swalLineRegLegalName" class="swal2-input" type="text" style="margin:0 0 8px;width:100%;font-size:13.5px;" placeholder="เว้นว่างได้ · ใช้สำหรับออกเอกสาร 50 ทวิ">

                    <label style="font-weight:700;color:#475569;display:block;margin-bottom:4px;font-size:12px;">🪪 เลขบัตรประชาชน 13 หลัก (ข้ามได้)</label>
                    <input id="swalLineRegNationalId" class="swal2-input" type="text" maxlength="17" inputmode="numeric" style="margin:0 0 8px;width:100%;font-size:13.5px;" placeholder="เช่น 1-2345-67890-12-3 หรือเว้นว่างเพื่อข้าม">

                    <label style="font-weight:700;color:#475569;display:block;margin-bottom:4px;font-size:12px;">🏠 ที่อยู่ตามบัตร / ที่อยู่จัดส่ง (ข้ามได้)</label>
                    <textarea id="swalLineRegAddress" class="swal2-textarea" style="margin:0;width:100%;height:62px;font-size:13px;" placeholder="บ้านเลขที่ หมู่ ซอย ตำบล อำเภอ จังหวัด (เว้นว่างเพื่อข้ามได้)"></textarea>
                </div>

                <div style="background:#f8fafc;border:1px solid #cbd5e1;border-radius:10px;padding:10px 12px;margin-top:8px;">
                    <label style="display:flex;align-items:flex-start;gap:8px;cursor:pointer;font-size:12px;color:#334155;line-height:1.45;">
                        <input id="swalLineRegPdpa" type="checkbox" style="margin-top:3px;width:16px;height:16px;accent-color:#059669;flex-shrink:0;">
                        <span>ข้าพเจ้าได้อ่านและยอมรับ <a href="${PDPA_NOTICE_URL}" target="_blank" rel="noopener noreferrer" style="color:#059669;font-weight:700;text-decoration:underline;">นโยบายคุ้มครองข้อมูลส่วนบุคคล (PDPA) ↗</a> เพื่อการสะสมแต้ม จัดส่งสินค้า และหักภาษี ณ ที่จ่ายเมื่อแลกรางวัล</span>
                    </label>
                </div>
            </div>
        `,
        showCancelButton: true,
        confirmButtonText: "✅ ยืนยันผูกเบอร์ / สมัครสมาชิก",
        cancelButtonText: "ยกเลิก",
        confirmButtonColor: "#06c755",
        preConfirm: () => {
            const phone = document.getElementById("swalLineRegPhone")?.value?.trim() || "";
            const phoneOwnerName = document.getElementById("swalLineRegPhoneOwner")?.value?.trim() || "";
            const legalFullName = document.getElementById("swalLineRegLegalName")?.value?.trim() || "";
            const nidRaw = document.getElementById("swalLineRegNationalId")?.value?.trim() || "";
            const address = document.getElementById("swalLineRegAddress")?.value?.trim() || "";
            const pdpaAccepted = Boolean(document.getElementById("swalLineRegPdpa")?.checked);

            if (!phone || phone.length < 9) {
                Swal.showValidationMessage("กรุณาระบุเบอร์โทรศัพท์ให้ถูกต้อง (9-10 หลัก) ครับ");
                return false;
            }
            if (!phoneOwnerName && !legalFullName) {
                Swal.showValidationMessage("กรุณาระบุชื่อ (ที่เบอร์พ่วงอยู่) หรือชื่อ-นามสกุลครับ");
                return false;
            }
            const nidCheck = validateOptionalThaiNationalIdClient(nidRaw);
            if (!nidCheck.valid) {
                Swal.showValidationMessage(nidCheck.message);
                return false;
            }
            if (!pdpaAccepted) {
                Swal.showValidationMessage("กรุณายอมรับนโยบายคุ้มครองข้อมูลส่วนบุคคล (PDPA) ก่อนดำเนินการครับ");
                return false;
            }
            return {
                phone,
                phoneOwnerName,
                legalFullName,
                name: legalFullName || phoneOwnerName,
                nationalId: nidCheck.value,
                address,
                shippingAddress: address,
                pdpaAccepted: true,
                pdpaVersion: PDPA_POLICY_VERSION,
            };
        }
    }).then(async (result) => {
        if (!result.isConfirmed || !result.value) return;
        const payload = result.value;
        try {
            Swal.fire({
                title: "กำลังเชื่อมโยงเบอร์กับบัญชี LINE...",
                allowOutsideClick: false,
                didOpen: () => Swal.showLoading()
            });
            const res = await fetch(`/api/v1/membership-member/signup`, {
                method: "POST",
                headers: liffBearerHeaders(true, true),
                body: JSON.stringify({
                    ...payload,
                    requestUuid: pendingMemberRequest("line-link", {
                        phone: payload.phone,
                        name: payload.name,
                        hasNid: Boolean(payload.nationalId)
                    })
                })
            });
            const json = await res.json();
            if (res.status === 202 && json.success) {
                finishMemberRequest("line-link");
                Swal.fire({
                    title: "ส่งคำขอเชื่อมโยงแล้ว",
                    text: json.message || "เบอร์นี้มีการใช้งานอยู่ พนักงานจะตรวจสอบและอนุมัติให้ครับ",
                    icon: "info",
                    confirmButtonColor: "#059669"
                });
                return;
            }
            if (res.ok && json.success) {
                finishMemberRequest("line-link");
                const loaded = await fetchCustomerProfile();
                await Promise.allSettled([refreshMemberCatalog(), fetchMyCoupons({ silent: true })]);
                if (loaded) {
                    Swal.fire({
                        title: "🎉 เชื่อมโยง LINE สำเร็จ!",
                        text: `ยินดีต้อนรับ ${currentUser.name || ''} ระบบกำลังเปิดหน้าตั้งรหัส PIN สำหรับใช้งานบนเว็บครับ`,
                        icon: "success",
                        timer: 1600,
                        showConfirmButton: false
                    });
                }
            } else {
                Swal.fire("ไม่สามารถเชื่อมโยงได้", json.error || json.message || "กรุณาติดต่อพนักงานหน้าร้านครับ", "warning");
            }
        } catch (e) {
            console.error("LINE link error:", e);
            Swal.fire("เกิดข้อผิดพลาด", "ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ในขณะนี้", "error");
        }
    });
}

async function performPhoneLogin(phoneNumber, pin) {
    try {
        Swal.fire({
            title: "กำลังตรวจสอบข้อมูล...",
            allowOutsideClick: false,
            didOpen: () => Swal.showLoading()
        });

        const res = await fetch(`${API_BASE}/phone-login`, {
            method: "POST",
            headers: liffBearerHeaders(true, true),
            body: JSON.stringify({
                phone: phoneNumber,
                pin: pin,
                lineUserId: currentUser.lineUserId,
                lineDisplayName: currentUser.lineDisplayName,
                linePictureUrl: currentUser.linePictureUrl
            })
        });

        const json = await res.json();

        if (json.status === "success" && json.exists && json.customer) {
            acceptMemberResult(json);
            const cust = json.customer;
            currentUser = {
                ...currentUser,
                name: cust.name,
                phone: cust.phone,
                address: cust.address,
                memberTier: cust.memberTier || "ลูกค้าทั่วไป",
                points: cust.points || 0,
                isLoggedIn: true
            };
            currentMember = cust;

            saveMemberSession(cust);
            prefillCustomerForm(currentUser);
            updateUserUI();
            renderMemberHome();
            await Promise.allSettled([refreshMemberCatalog(), fetchMyCoupons({ silent: true })]);

            const isLinked = json.linkedLine || !!currentUser.lineUserId;
            Swal.fire({
                title: isLinked ? "🎉 เชื่อมโยงบัญชี LINE สำเร็จ!" : "🎉 เข้าสู่ระบบสำเร็จ!",
                html: `
                    ยินดีต้อนรับ <strong>${escapeHtml(cust.name)}</strong><br>
                    ระดับสมาชิก: <span style="color:#059669;font-weight:800;">${escapeHtml(cust.memberTier)}</span><br>
                    แต้มสะสม: <span style="color:#047857;font-weight:800;">💎 ${cust.points} แต้ม</span>
                    ${isLinked ? '<br><small style="color:#047857;display:block;margin-top:4px;">✨ ครั้งต่อไปเปิด LINE จะเข้าสู่ระบบอัตโนมัติทันที</small>' : ''}
                `,
                icon: "success",
                confirmButtonColor: "#059669",
                confirmButtonText: "🛒 ไปเลือกซื้อสินค้า"
            }).then(() => {
                if (typeof switchTab === "function") switchTab("shop");
            });
        } else if (json.code === "PIN_SETUP_REQUIRED") {
            const hasLine = Boolean(liffIdToken && currentUser.lineUserId);
            Swal.fire({
                title: "🔒 บัญชีนี้ยังไม่ได้ตั้งรหัส PIN ส่วนตัว",
                html: `
                    <div style="text-align:left;font-size:13px;line-height:1.6;color:#334155;">
                        เพื่อความปลอดภัย ระบบไม่อนุญาตให้ใช้รหัสเริ่มต้นในการเข้าสู่ระบบโดยตรง<br><br>
                        ${hasLine
                            ? 'ท่านสามารถกดปุ่มด้านล่างเพื่อ <strong>ยืนยันตัวตนผ่าน LINE และตั้งรหัส PIN ใหม่</strong> ได้ทันทีครับ'
                            : 'กรุณาเปิดร้านค้าออนไลน์ผ่าน <strong>LINE App</strong> เพื่อยืนยันตัวตนและตั้งรหัส PIN หรือติดต่อพนักงานหน้าร้านช่วยตั้ง PIN ให้ครับ'}
                    </div>
                `,
                icon: "info",
                showCancelButton: true,
                confirmButtonText: hasLine ? "🟢 ยืนยันผ่าน LINE & ตั้ง PIN" : "🟢 เปิดผ่าน LINE",
                cancelButtonText: "ปิด",
                confirmButtonColor: "#06c755"
            }).then((r) => {
                if (r.isConfirmed) {
                    if (hasLine) linkPhoneViaLineAndSetupPin(phoneNumber);
                    else loginWithLine();
                }
            });
        } else if (json.code === "INVALID_PIN") {
            Swal.fire({
                title: "รหัส PIN ไม่ถูกต้อง",
                html: `
                    รหัส PIN ที่ระบุไม่ถูกต้องครับ<br>
                    <small style="color:#64748b;display:block;margin-top:6px;">
                        💡 หากลืม PIN กรุณาเข้าผ่าน LINE ที่ผูกไว้ หรือติดต่อพนักงานหน้าร้านช่วยรีเซ็ต PIN ให้ครับ
                    </small>
                `,
                icon: "error",
                confirmButtonText: "ลองใหม่อีกครั้ง",
                confirmButtonColor: "#059669"
            }).then(() => {
                promptPhoneLogin(phoneNumber);
            });
        } else if (json.code === "MEMBER_NOT_FOUND" || json.exists === false) {
            Swal.fire({
                title: "ไม่พบเบอร์โทรนี้ในระบบ",
                text: "เบอร์นี้ยังไม่มีประวัติในระบบสมาชิก ต้องการสมัครสมาชิกใหม่หรือไม่ครับ",
                icon: "info",
                showCancelButton: true,
                confirmButtonText: "📝 สมัครสมาชิกใหม่",
                cancelButtonText: "ปิด",
                confirmButtonColor: "#059669"
            }).then((res) => {
                if (res.isConfirmed) {
                    promptNewMemberRegister(phoneNumber);
                }
            });
        }
        else { Swal.fire("เข้าสู่ระบบไม่สำเร็จ", json.message || json.error || "กรุณาลองใหม่", "warning"); }
    } catch (e) {
        console.error("Phone login error:", e);
        Swal.fire("เกิดข้อผิดพลาด", "ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ในขณะนี้", "error");
    }
}

function promptNewMemberRegister(initialPhone = "") {
    // 🛡️ ป้องกันกรณีที่ล็อกอินอยู่แล้ว ไม่ให้เด้งหน้าต่างสมัครใหม่อีกเด็ดขาด
    if (currentUser.isLoggedIn && currentMember) {
        console.log("User is already logged in, ignoring registration prompt.");
        return;
    }
    const prefillPhoneOwner = currentUser.lineDisplayName || "";
    Swal.fire({
        title: "📝 สมัครสมาชิกใหม่",
        width: "min(94vw, 480px)",
        html: `
            <div style="text-align:left;font-size:13px;padding:4px 0;">
                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">📱 เบอร์โทรศัพท์ *</label>
                <input id="swalRegPhone" class="swal2-input" type="tel" style="margin:0 0 10px;width:100%;font-size:14px;" placeholder="เช่น 0812345678" value="${escapeHtml(initialPhone)}" autofocus>

                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">🏷️ ชื่อ (ที่เบอร์พ่วงอยู่) *</label>
                <input id="swalRegPhoneOwner" class="swal2-input" type="text" style="margin:0 0 10px;width:100%;font-size:14px;" placeholder="เช่น ช่างสมชาย / ชื่อเจ้าของเบอร์" value="${escapeHtml(prefillPhoneOwner)}">

                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">🔒 กำหนดรหัส PIN (ตัวเลข 4-6 หลัก) *</label>
                <input id="swalRegPin" class="swal2-input" type="password" maxlength="6" inputmode="numeric" style="margin:0 0 10px;width:100%;font-size:14px;letter-spacing:2px;" placeholder="ระบุตัวเลข 4-6 หลัก เช่น 123456">

                <div style="background:#fffbeb;border:1px solid #fde68a;border-radius:12px;padding:10px 12px;margin:8px 0 10px;">
                    <div style="font-size:12px;font-weight:800;color:#92400e;margin-bottom:8px;">
                        🎁 ข้อมูลเพิ่มเติมสำหรับแลกของรางวัล / หัก ณ ที่จ่าย (ข้ามได้ เติมภายหลังได้)
                    </div>
                    <label style="font-weight:700;color:#475569;display:block;margin-bottom:4px;font-size:12px;">👤 ชื่อ - นามสกุลจริง (ตามบัตรประชาชน)</label>
                    <input id="swalRegLegalName" class="swal2-input" type="text" style="margin:0 0 8px;width:100%;font-size:13.5px;" placeholder="ระบุชื่อ-นามสกุลจริง (หรือเว้นว่างเพื่อข้าม)">

                    <label style="font-weight:700;color:#475569;display:block;margin-bottom:4px;font-size:12px;">🪪 เลขบัตรประชาชน 13 หลัก (ข้ามได้)</label>
                    <input id="swalRegNationalId" class="swal2-input" type="text" maxlength="17" inputmode="numeric" style="margin:0 0 8px;width:100%;font-size:13.5px;" placeholder="เช่น 1-2345-67890-12-3 (หรือเว้นว่างเพื่อข้าม)">

                    <label style="font-weight:700;color:#475569;display:block;margin-bottom:4px;font-size:12px;">🏠 ที่อยู่ (ข้ามได้)</label>
                    <textarea id="swalRegAddress" class="swal2-textarea" style="margin:0 0 6px;width:100%;height:64px;font-size:13px;" placeholder="บ้านเลขที่ หมู่ ซอย ตำบล อำเภอ จังหวัด (เว้นว่างเพื่อข้าม)"></textarea>

                    <label style="display:flex;align-items:center;gap:6px;font-size:11.5px;color:#64748b;cursor:pointer;">
                        <input id="swalRegSameShipping" type="checkbox" checked style="width:15px;height:15px;accent-color:#059669;">
                        <span>ใช้ที่อยู่นี้เป็นที่อยู่จัดส่งหน้างานด้วย</span>
                    </label>
                </div>

                <div style="background:#f8fafc;border:1px solid #cbd5e1;border-radius:10px;padding:10px 12px;margin-top:8px;">
                    <label style="display:flex;align-items:flex-start;gap:8px;cursor:pointer;font-size:12px;color:#334155;line-height:1.45;">
                        <input id="swalRegPdpa" type="checkbox" style="margin-top:3px;width:16px;height:16px;accent-color:#059669;flex-shrink:0;">
                        <span>ข้าพเจ้าได้อ่านและยอมรับ <a href="${PDPA_NOTICE_URL}" target="_blank" rel="noopener noreferrer" style="color:#059669;font-weight:700;text-decoration:underline;">นโยบายคุ้มครองข้อมูลส่วนบุคคล (PDPA) ↗</a> เพื่อการสะสมแต้ม จัดส่งสินค้า และหักภาษี ณ ที่จ่ายเมื่อแลกรางวัล</span>
                    </label>
                </div>
            </div>
        `,
        showCancelButton: true,
        confirmButtonText: "✅ ยืนยันสมัครสมาชิก",
        cancelButtonText: "ยกเลิก",
        confirmButtonColor: "#059669",
        preConfirm: () => {
            const phone = document.getElementById("swalRegPhone")?.value?.trim() || "";
            const phoneOwnerName = document.getElementById("swalRegPhoneOwner")?.value?.trim() || "";
            const pin = document.getElementById("swalRegPin")?.value?.trim() || "";
            const legalFullName = document.getElementById("swalRegLegalName")?.value?.trim() || "";
            const nidRaw = document.getElementById("swalRegNationalId")?.value?.trim() || "";
            const address = document.getElementById("swalRegAddress")?.value?.trim() || "";
            const sameShipping = Boolean(document.getElementById("swalRegSameShipping")?.checked);
            const pdpaAccepted = Boolean(document.getElementById("swalRegPdpa")?.checked);

            if (!phone || phone.length < 9) {
                Swal.showValidationMessage("กรุณาระบุเบอร์โทรศัพท์ให้ถูกต้อง (9-10 หลัก) ครับ");
                return false;
            }
            if (!phoneOwnerName && !legalFullName) {
                Swal.showValidationMessage("กรุณาระบุชื่อ (ที่เบอร์พ่วงอยู่) หรือชื่อ-นามสกุลครับ");
                return false;
            }
            if (!pin || pin.length < 4 || pin.length > 6 || !/^\d{4,6}$/.test(pin)) {
                Swal.showValidationMessage("กรุณากำหนดรหัส PIN เป็นตัวเลข 4 ถึง 6 หลักครับ");
                return false;
            }
            const nidCheck = validateOptionalThaiNationalIdClient(nidRaw);
            if (!nidCheck.valid) {
                Swal.showValidationMessage(nidCheck.message);
                return false;
            }
            if (!pdpaAccepted) {
                Swal.showValidationMessage("กรุณาติ๊กยอมรับนโยบายคุ้มครองข้อมูลส่วนบุคคล (PDPA) ก่อนสมัครสมาชิกครับ");
                return false;
            }
            return {
                name: legalFullName || phoneOwnerName,
                phone,
                pin,
                phoneOwnerName,
                legalFullName,
                nationalId: nidCheck.value,
                address,
                shippingAddress: sameShipping ? address : "",
                pdpaAccepted: true,
                pdpaVersion: PDPA_POLICY_VERSION,
            };
        }
    }).then(async (result) => {
        if (result.isConfirmed && result.value) {
            await performNewMemberRegister(result.value);
        }
    });
}

async function performNewMemberRegister(regData, legacyPhone, legacyPin) {
    const payload = (typeof regData === "object" && regData !== null)
        ? regData
        : {
            name: regData,
            phone: legacyPhone,
            pin: legacyPin,
            pdpaAccepted: true,
            pdpaVersion: PDPA_POLICY_VERSION,
        };
    try {
        Swal.fire({
            title: "กำลังลงทะเบียนสมาชิก...",
            allowOutsideClick: false,
            didOpen: () => Swal.showLoading()
        });

        const res = await fetch(`${API_BASE}/register`, {
            method: "POST",
            headers: liffBearerHeaders(true, true),
            body: JSON.stringify({
                requestUuid: pendingMemberRequest("signup", {
                    name: payload.name,
                    phone: payload.phone
                }),
                name: payload.name,
                phone: payload.phone,
                pin: payload.pin,
                phoneOwnerName: payload.phoneOwnerName || "",
                legalFullName: payload.legalFullName || "",
                nationalId: payload.nationalId || null,
                address: payload.address || "",
                shippingAddress: payload.shippingAddress || "",
                pdpaAccepted: payload.pdpaAccepted !== false,
                pdpaVersion: payload.pdpaVersion || PDPA_POLICY_VERSION,
                lineUserId: currentUser.lineUserId,
                lineDisplayName: currentUser.lineDisplayName,
                linePictureUrl: currentUser.linePictureUrl
            })
        });

        const json = await res.json();

        if (json.status === "success" && json.customer) {
            finishMemberRequest("signup");
            acceptMemberResult(json);
            const cust = json.customer;
            currentUser = {
                ...currentUser,
                name: cust.name,
                firstName: cust.firstName || "",
                lastName: cust.lastName || "",
                phone: cust.phone,
                address: cust.address || "",
                shippingAddress: cust.shippingAddress || "",
                gpsLocation: cust.gpsLocation || "",
                distanceKm: Number(cust.distanceKm || 0),
                memberTier: cust.memberTier || "ลูกค้าทั่วไป",
                points: cust.points || 0,
                isLoggedIn: true
            };
            currentMember = cust;

            saveMemberSession(cust);
            prefillCustomerForm(currentUser);
            updateUserUI();
            renderMemberHome();
            await Promise.allSettled([refreshMemberCatalog(), fetchMyCoupons({ silent: true })]);

            Swal.fire({
                title: "🎉 สมัครสมาชิกสำเร็จ!",
                html: `
                    ยินดีต้อนรับคุณ <strong>${escapeHtml(cust.name)}</strong><br>
                    รหัสสมาชิก: <span style="color:#059669;font-weight:800;">${escapeHtml(cust.memberCode || '')}</span><br>
                    ${json.linkedLine ? "เชื่อมโยง LINE เรียบร้อยแล้ว" : "เข้าสู่ระบบด้วยเบอร์โทรศัพท์เรียบร้อยแล้ว"}
                `,
                icon: "success",
                confirmButtonColor: "#059669",
                confirmButtonText: "🛒 ไปเลือกซื้อสินค้า"
            }).then(() => {
                if (typeof switchTab === "function") switchTab("shop");
            });
        } else if (json.code === "PHONE_EXISTS") {
            Swal.fire({
                title: "เบอร์โทรนี้ลงทะเบียนไว้แล้ว",
                text: json.message || "พบเบอร์โทรนี้ในระบบแล้วครับ",
                icon: "info",
                showCancelButton: true,
                confirmButtonText: "📱 เชื่อมโยงเบอร์เดิม",
                cancelButtonText: "ปิด",
                confirmButtonColor: "#059669"
            }).then((res) => {
                if (res.isConfirmed) {
                    promptPhoneLogin(phone);
                }
            });
        } else {
            Swal.fire("ไม่สามารถสมัครสมาชิกได้", json.message || "เกิดข้อผิดพลาดในการลงทะเบียน", "warning");
        }
    } catch (e) {
        console.error("Register error:", e);
        Swal.fire("เกิดข้อผิดพลาด", "ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ในขณะนี้", "error");
    }
}

function logoutMember() {
    Swal.fire({
        title: "ยืนยันการออกจากระบบ?",
        text: "คุณต้องการออกจากระบบและล้างข้อมูลสมาชิกบนอุปกรณ์นี้ใช่หรือไม่",
        icon: "question",
        showCancelButton: true,
        confirmButtonText: "ออกจากระบบ",
        cancelButtonText: "ยกเลิก",
        confirmButtonColor: "#dc2626"
    }).then(async (result) => {
        if (result.isConfirmed) {
            try { await fetch('/api/v1/shop-member/logout', {method:'POST', headers:liffBearerHeaders(true)}); } catch (_) {}
            localStorage.setItem(LOGGED_OUT_KEY, '1');
            localStorage.removeItem('smartpos_shop_last_tab');
            if (typeof liff !== 'undefined' && liff.isLoggedIn() && !liff.isInClient()) liff.logout();
            clearMemberSession();
            if (typeof cart !== 'undefined') { cart = {}; saveCartToStorage(); updateCartUI(); }
            if (typeof SAVED_CUSTOMER_KEY !== 'undefined') localStorage.removeItem(SAVED_CUSTOMER_KEY);
            await refreshMemberCatalog();
            renderMemberProfileView();
            if (typeof switchTab === "function") switchTab("member");
            Swal.fire({
                title: "ออกจากระบบเรียบร้อย",
                icon: "success",
                timer: 1500,
                showConfirmButton: false
            });
        }
    });
}

function renderMemberHome() {
    const card = document.getElementById("memberStatusCard");
    if (!card) return;

    if (!currentUser.isLoggedIn) {
        card.innerHTML = `
            <div class="member-guest-box" style="padding:16px;text-align:center;background:#f0fdf4;border:1.5px solid #a7f3d0;border-radius:12px;">
                <p style="font-size:14px;color:#065f46;font-weight:700;margin-bottom:12px;">เข้าสู่ระบบเพื่อสะสมแต้มและสิทธิประโยชน์สมาชิก</p>
                <div style="display:flex;gap:8px;justify-content:center;">
                    <button type="button" class="btn-primary" onclick="showLoginOptionsModal()" style="background:#059669;color:#fff;border:none;padding:8px 16px;border-radius:8px;font-weight:800;cursor:pointer;">
                        🔑 เข้าสู่ระบบสมาชิก
                    </button>
                </div>
            </div>
        `;
        return;
    }

    card.innerHTML = `
        <div class="member-profile-header" style="display:flex;align-items:center;gap:12px;background:#f0fdf4;border:1.5px solid #a7f3d0;padding:16px;border-radius:12px;">
            ${currentUser.linePictureUrl ? `<img src="${escapeHtml(currentUser.linePictureUrl)}" class="member-avatar" style="width:48px;height:48px;border-radius:50%;">` : '<div style="width:48px;height:48px;border-radius:50%;background:#059669;color:#fff;display:flex;align-items:center;justify-content:center;font-size:20px;">👤</div>'}
            <div style="flex:1;">
                <h4 style="margin:0;color:#0f172a;font-size:16px;font-weight:800;">${escapeHtml(currentUser.name || currentUser.lineDisplayName)}</h4>
                <div style="display:flex;gap:8px;align-items:center;margin-top:4px;">
                    <span class="member-badge" style="background:#059669;color:#fff;padding:2px 8px;border-radius:9999px;font-size:11px;font-weight:800;">${escapeHtml(currentUser.memberTier)}</span>
                    <strong style="color:#047857;font-size:13px;">💎 ${currentUser.points} แต้ม</strong>
                </div>
            </div>
            <button type="button" onclick="logoutMember()" style="background:none;border:1px solid #cbd5e1;color:#64748b;padding:4px 8px;border-radius:6px;font-size:11px;cursor:pointer;">ออก</button>
        </div>
    `;
}

async function handlePairingFromUrl() {
    const url = new URL(window.location.href);
    const token = url.searchParams.get('pair');
    if (!token) return;
    try {
        if (typeof liff === 'undefined') throw new Error('กรุณาเปิดผ่าน LINE');
        await liff.init({liffId:LIFF_ID});
        if (!liff.isLoggedIn()) { liff.login({redirectUri:url.href}); return; }
        liffIdToken = liff.getIDToken();
        const preview = await fetch('/api/v1/membership-member/pairing/preview', {method:'POST',headers:liffBearerHeaders(true,true),body:JSON.stringify({token})});
        const data = await preview.json();
        if (!preview.ok) throw new Error(data.error || 'QR หมดอายุ กรุณาขอใหม่');
        const answer = await Swal.fire({title:'ยืนยันผูกสมาชิกนี้กับ LINE?',text:[data.customer.name,data.customer.phoneMasked,data.customer.memberCode].join(' · '),showCancelButton:true,confirmButtonText:'ยืนยันผูกสมาชิก',cancelButtonText:'ยกเลิก'});
        if (!answer.isConfirmed) return;
        const response = await fetch('/api/v1/membership-member/pairing/consume', {method:'POST',headers:liffBearerHeaders(true,true),body:JSON.stringify({token})});
        const result = await response.json();
        if (!response.ok) throw new Error(result.error || 'ไม่สามารถผูกสมาชิกได้');
        localStorage.removeItem(PHONE_SESSION_KEY); localStorage.removeItem(LOGGED_OUT_KEY);
        await fetchCustomerProfile(); await refreshMemberCatalog();
        url.searchParams.delete('pair'); window.history.replaceState({},'',url.href);
        await Swal.fire('ผูกสมาชิกสำเร็จ','','success');
    } catch (error) { await Swal.fire('ไม่สามารถผูกสมาชิกได้',error.message,'error'); }
}

/* =========================================================
   REWARDS & COUPONS MODULE (STOREFRONT)
   ========================================================= */

let storeRewards = [];
let myRedeemedCoupons = [];
let currentRewardFilter = 'ALL';

async function loadRewardsAndCoupons() {
    renderRewardsUserHeader();
    await Promise.all([fetchStoreRewards(), fetchMyCoupons()]);
    renderRewardsList();
}

function renderRewardsUserHeader() {
    const header = document.getElementById("rewardsUserHeader");
    if (!header) return;

    if (currentUser.isLoggedIn) {
        header.innerHTML = `
            <div style="background:linear-gradient(135deg, #065f46, #059669);color:#fff;border-radius:18px;padding:16px 20px;display:flex;align-items:center;justify-content:space-between;box-shadow:0 6px 20px rgba(5,150,105,0.18);margin-bottom:16px;">
                <div>
                    <span style="color:#a7f3d0;font-size:12px;font-weight:700;display:block;">แต้มสะสมของคุณ</span>
                    <strong style="font-size:26px;letter-spacing:-0.5px;color:#fff;">💎 ${Number(currentUser.points || 0).toLocaleString('th-TH')} แต้ม</strong>
                </div>
                <div style="text-align:right;">
                    <span style="background:rgba(255,255,255,0.2);color:#fff;padding:4px 10px;border-radius:999px;font-size:12px;font-weight:800;display:inline-block;margin-bottom:4px;">
                        ${escapeHtml(currentUser.memberTier || 'ลูกค้าทั่วไป')}
                    </span>
                    <small style="display:block;color:#d1fae5;font-size:11px;">ใช้แลกรับส่วนลดได้ทันที</small>
                </div>
            </div>
        `;
    } else {
        header.innerHTML = `
            <div style="background:#f0fdf4;border:1.5px solid #a7f3d0;border-radius:18px;padding:16px;text-align:center;margin-bottom:16px;">
                <p style="font-size:14px;color:#065f46;font-weight:800;margin-bottom:6px;">🎁 แลกของพรีเมียม & คูปองส่วนลดพิเศษ</p>
                <p style="font-size:12px;color:#475569;margin-bottom:12px;">เข้าสู่ระบบสมาชิกเพื่อตรวจสอบแต้มสะสมและกดแลกรับของรางวัล</p>
                <button type="button" onclick="showLoginOptionsModal()" style="background:#059669;color:#fff;border:none;padding:10px 20px;border-radius:10px;font-weight:800;font-size:13px;cursor:pointer;box-shadow:0 2px 8px rgba(5,150,105,0.25);">
                    🔑 เข้าสู่ระบบสมาชิก
                </button>
            </div>
        `;
    }
}

async function fetchStoreRewards() {
    try {
        const headers = currentUser.isLoggedIn ? liffBearerHeaders() : {};
        const res = await fetch(`/api/v1/rewards`, { headers });
        const json = await res.json();
        storeRewards = Array.isArray(json) ? json : [];
    } catch (e) {
        console.error("Error fetching rewards:", e);
        storeRewards = [];
    }
}

async function fetchMyCoupons(options = {}) {
    const silent = Boolean(options && options.silent);
    if (!currentUser.isLoggedIn) {
        myRedeemedCoupons = [];
        updateMyCouponsBadge();
        if (typeof populateCheckoutCoupons === "function") populateCheckoutCoupons();
        return;
    }
    try {
        const res = await fetch(`/api/v1/rewards-member/my-coupons`, {
            headers: liffBearerHeaders()
        });
        if (!res.ok) throw new Error("ไม่สามารถโหลดคูปอง กรุณาเข้าสู่ระบบใหม่");
        const json = await res.json();
        myRedeemedCoupons = Array.isArray(json) ? json : (json.coupons || []);
        updateMyCouponsBadge();
        if (typeof populateCheckoutCoupons === "function") populateCheckoutCoupons();
    } catch (e) {
        console.error("Error fetching my coupons:", e);
        if (!silent) Swal.fire("โหลดคูปองไม่สำเร็จ", e.message, "warning");
        myRedeemedCoupons = [];
        updateMyCouponsBadge();
        if (typeof populateCheckoutCoupons === "function") populateCheckoutCoupons();
    }
}

function updateMyCouponsBadge() {
    const badge = document.getElementById("myCouponsBadge");
    if (badge) {
        const activeCount = myRedeemedCoupons.filter(c => c.status === 'ACTIVE').length;
        if (activeCount > 0) {
            badge.innerText = activeCount;
            badge.style.display = "inline-block";
        } else {
            badge.style.display = "none";
        }
    }
}

function filterRewardType(type) {
    currentRewardFilter = type;
    document.getElementById("rewTabAll")?.classList.toggle("active", type === "ALL");
    document.getElementById("rewTabFreeClaim")?.classList.toggle("active", type === "FREE_CLAIM");
    document.getElementById("rewTabCoupons")?.classList.toggle("active", type === "DISCOUNT_COUPON");
    document.getElementById("rewTabGifts")?.classList.toggle("active", type === "GIFT");
    document.getElementById("rewTabMyCoupons")?.classList.toggle("active", type === "MY_COUPONS");

    const rewardsContent = document.getElementById("rewardsContent");
    const myCouponsContainer = document.getElementById("myCouponsListContainer");

    if (type === "MY_COUPONS") {
        rewardsContent?.classList.add("hidden");
        myCouponsContainer?.classList.remove("hidden");
        renderMyCouponsList();
    } else {
        rewardsContent?.classList.remove("hidden");
        myCouponsContainer?.classList.add("hidden");
        renderRewardsList();
    }
}

function renderRewardsList() {
    const content = document.getElementById("rewardsContent");
    if (!content) return;

    let filtered = storeRewards;
    if (currentRewardFilter === "FREE_CLAIM") {
        filtered = storeRewards.filter(r => r.claim_type === "FREE_CLAIM");
    } else if (currentRewardFilter === "DISCOUNT_COUPON") {
        filtered = storeRewards.filter(r => (r.reward_type === "DISCOUNT_COUPON" || r.reward_type === "FREE_DELIVERY") && r.claim_type !== "FREE_CLAIM");
    } else if (currentRewardFilter === "GIFT") {
        filtered = storeRewards.filter(r => (r.reward_type === "GIFT" || !r.reward_type) && r.claim_type !== "FREE_CLAIM");
    }

    if (!filtered.length) {
        content.innerHTML = '<div class="member-empty">ยังไม่มีของรางวัลในหมวดนี้</div>';
        return;
    }

    content.innerHTML = filtered.map(r => {
        const isCoupon = r.reward_type === "DISCOUNT_COUPON";
        const isFreeDelivery = r.reward_type === "FREE_DELIVERY";
        const isFreeClaim = r.claim_type === "FREE_CLAIM";
        const hasEnoughPoints = currentUser.isLoggedIn && Number(currentUser.points || 0) >= Number(r.point_price || 0);
        const limitPerUser = Number(r.claim_limit_per_user || 0);
        const isLimitReached = r.is_claim_limit_reached || (currentUser.isLoggedIn && limitPerUser > 0 && Number(r.user_claimed_count || 0) >= limitPerUser);
        const isOutOfStock = Number(r.stock_quantity || 0) <= 0;
        const limitText = limitPerUser > 0 ? `จำกัด ${limitPerUser} ใบ/คน` : 'ไม่จำกัดสิทธิ์';

        return `
            <div class="member-item" style="display:flex;flex-direction:column;border:1px solid #e2e8f0;border-radius:16px;padding:12px;background:#fff;box-shadow:0 2px 8px rgba(0,0,0,0.04);position:relative;">
                ${isFreeClaim ? 
                    `<span style="position:absolute;top:16px;right:16px;background:#fef3c7;color:#92400e;font-size:10px;font-weight:800;padding:2px 8px;border-radius:999px;border:1px solid #fde68a;">🎁 รับฟรี (${limitText})</span>` :
                    (limitPerUser > 0 ? `<span style="position:absolute;top:16px;right:16px;background:#e0e7ff;color:#3730a3;font-size:10px;font-weight:800;padding:2px 8px;border-radius:999px;border:1px solid #c7d2fe;">💎 ${limitText}</span>` : '')
                }
                <div style="height:100px;border-radius:10px;background:${isFreeClaim ? '#fef3c7' : isCoupon ? '#e0f2fe' : isFreeDelivery ? '#e0f2fe' : '#f0fdf4'};display:flex;align-items:center;justify-content:center;margin-bottom:8px;overflow:hidden;">
                    ${r.image_url ? `<img src="${escapeHtml(r.image_url)}" style="width:100%;height:100%;object-fit:cover;">` : `<span style="font-size:36px;">${isFreeClaim ? '🎁' : isCoupon ? '🎟️' : isFreeDelivery ? '🚚' : '🏆'}</span>`}
                </div>
                <h3 style="font-size:14px;font-weight:800;color:#0f172a;margin:0 0 4px;line-height:1.3;">${escapeHtml(r.name)}</h3>
                <p style="font-size:11px;color:#64748b;margin:0 0 8px;line-height:1.4;flex:1;">${escapeHtml(r.description || '')}</p>
                <div style="display:flex;align-items:center;justify-content:space-between;margin-top:auto;padding-top:6px;border-top:1px dashed #e2e8f0;">
                    ${isFreeClaim ? 
                        `<span style="font-size:13px;font-weight:900;color:#d97706;">🎁 แจกฟรี!</span>` :
                        `<span style="font-size:13px;font-weight:900;color:#059669;">💎 ${Number(r.point_price).toLocaleString('th-TH')} แต้ม</span>`
                    }
                    <small style="color:#94a3b8;font-size:10px;">เหลือ ${r.stock_quantity || 0} ชิ้น</small>
                </div>
                ${isFreeClaim ? `
                    <button type="button" class="member-action ${isLimitReached || isOutOfStock ? 'secondary' : ''}" style="margin-top:8px;padding:8px;font-size:12px;${!isLimitReached && !isOutOfStock ? 'background:#d97706;color:#fff;border:none;' : ''}" ${isLimitReached || isOutOfStock ? 'disabled' : ''} onclick="${currentUser.isLoggedIn ? `claimCoupon(${r.id})` : 'showLoginOptionsModal()'}">
                        ${!currentUser.isLoggedIn ? '🔑 เข้าสู่ระบบเพื่อรับคูปอง' : (isOutOfStock ? 'คูปองหมดแล้ว' : isLimitReached ? '✅ รับสิทธิ์ครบแล้ว' : '🎁 กดรับคูปองฟรี')}
                    </button>
                ` : `
                    <button type="button" class="member-action ${hasEnoughPoints && !isOutOfStock && !isLimitReached ? '' : 'secondary'}" style="margin-top:8px;padding:8px;font-size:12px;" ${!hasEnoughPoints || isOutOfStock || isLimitReached ? 'disabled' : ''} onclick="${currentUser.isLoggedIn ? `redeemReward(${r.id})` : 'showLoginOptionsModal()'}">
                        ${!currentUser.isLoggedIn ? '🔑 เข้าสู่ระบบเพื่อแลก' : (isOutOfStock ? 'ของรางวัลหมดแล้ว' : isLimitReached ? '✅ แลกสิทธิ์ครบแล้ว' : hasEnoughPoints ? '✨ แลกรางวัลนี้' : 'แต้มไม่เพียงพอ')}
                    </button>
                `}
            </div>
        `;
    }).join('');
}

function renderMyCouponsList() {
    const container = document.getElementById("myCouponsListContainer");
    if (!container) return;

    if (!currentUser.isLoggedIn) {
        container.innerHTML = `
            <div class="member-empty">
                <p style="font-weight:700;margin-bottom:8px;">กรุณาเข้าสู่ระบบเพื่อดูคูปองของคุณ</p>
                <button type="button" onclick="showLoginOptionsModal()" style="background:#059669;color:#fff;border:none;padding:8px 16px;border-radius:8px;font-weight:700;cursor:pointer;">เข้าสู่ระบบ</button>
            </div>
        `;
        return;
    }

    if (!myRedeemedCoupons.length) {
        container.innerHTML = `
            <div class="member-empty">
                <span style="font-size:32px;display:block;margin-bottom:8px;">🎟️</span>
                <p style="font-weight:700;color:#0f172a;margin-bottom:4px;">ยังไม่มีคูปองที่แลกไว้</p>
                <p style="font-size:12px;color:#64748b;margin-bottom:12px;">ใช้แต้มแลกรับคูปองส่วนลดเพื่อใช้เป็นส่วนลดสั่งซื้อสินค้าได้ครับ</p>
                <button type="button" onclick="filterRewardType('DISCOUNT_COUPON')" style="background:#059669;color:#fff;border:none;padding:8px 16px;border-radius:8px;font-size:12px;font-weight:700;cursor:pointer;">
                    ดูคูปองส่วนลดที่แลกได้
                </button>
            </div>
        `;
        return;
    }

    container.innerHTML = myRedeemedCoupons.map(c => {
        const isActive = c.status === 'ACTIVE';
        const isUsed = c.status === 'USED';
        const statusText = isActive ? '✅ พร้อมใช้งาน' : isUsed ? '🎟️ ใช้งานแล้ว' : '⌛ หมดอายุ';
        const statusColor = isActive ? '#166534' : isUsed ? '#64748b' : '#991b1b';
        const statusBg = isActive ? '#dcfce7' : isUsed ? '#f1f5f9' : '#fee2e2';

        return `
            <div class="history-row" style="background:#fff;border:1.5px solid ${isActive ? '#a7f3d0' : '#e2e8f0'};border-radius:14px;padding:14px;display:flex;flex-direction:column;gap:8px;">
                <div style="display:flex;justify-content:space-between;align-items:flex-start;">
                    <div>
                        <strong style="font-size:15px;color:#0f172a;">${escapeHtml(c.reward_name || 'คูปองส่วนลด')}</strong>
                        <div style="font-size:18px;font-weight:900;color:#059669;margin-top:2px;">ส่วนลด ฿${Number(c.discount_value || 0).toLocaleString('th-TH')}</div>
                    </div>
                    <span style="font-size:11px;font-weight:800;padding:3px 8px;border-radius:999px;background:${statusBg};color:${statusColor};">
                        ${statusText}
                    </span>
                </div>
                <div style="background:#f8fafc;border:1px dashed #cbd5e1;border-radius:8px;padding:8px 12px;display:flex;align-items:center;justify-content:space-between;">
                    <div>
                        <small style="color:#64748b;display:block;font-size:10px;">รหัสคูปอง (Coupon Code)</small>
                        <strong style="font-family:monospace;font-size:15px;color:#0f172a;letter-spacing:1px;">${escapeHtml(c.coupon_code || '')}</strong>
                    </div>
                    ${isActive ? `
                        <div style="display:flex;gap:6px;flex-wrap:wrap;">
                            <button type="button" onclick="applyCouponToCheckout('${escapeHtml(c.coupon_code || '')}')" style="background:#059669;color:#fff;border:none;padding:6px 12px;border-radius:6px;font-size:11px;font-weight:800;cursor:pointer;">
                                🛒 ใช้คูปองนี้
                            </button>
                            <button type="button" onclick="copyCouponCode('${escapeHtml(c.coupon_code || '')}')" style="background:#f1f5f9;color:#334155;border:1px solid #cbd5e1;padding:6px 10px;border-radius:6px;font-size:11px;font-weight:700;cursor:pointer;">
                                📋 คัดลอก
                            </button>
                        </div>
                    ` : ''}
                </div>
                <div style="display:flex;justify-content:space-between;align-items:center;font-size:11px;color:#94a3b8;">
                    <span>แลกเมื่อ: ${new Date(c.created_at || c.redeemed_at || Date.now()).toLocaleDateString('th-TH')}</span>
                    <span>หมดอายุ: ${c.expires_at ? new Date(c.expires_at).toLocaleDateString('th-TH') : 'ไม่มีวันหมดอายุ'}</span>
                </div>
            </div>
        `;
    }).join('');
}

function copyCouponCode(code) {
    if (navigator.clipboard) {
        navigator.clipboard.writeText(code);
        Swal.fire({
            title: "📋 คัดลอกรหัสคูปองแล้ว",
            text: `รหัส ${code} พร้อมนำไปใส่ในหมายเหตุสั่งซื้อแล้วครับ`,
            icon: "success",
            timer: 1500,
            showConfirmButton: false
        });
    } else {
        Swal.fire("รหัสคูปอง", code, "info");
    }
}

async function redeemReward(rewardId) {
    if (!currentUser.isLoggedIn) {
        showLoginOptionsModal();
        return;
    }

    const reward = storeRewards.find(r => Number(r.id) === Number(rewardId));
    if (!reward) return;

    if (Number(currentUser.points || 0) < Number(reward.point_price || 0)) {
        Swal.fire({
            title: "แต้มสะสมไม่เพียงพอ",
            html: `ของรางวัลนี้ใช้ <strong>${reward.point_price} แต้ม</strong><br>คุณมีแต้มสะสมปัจจุบัน <strong>${currentUser.points} แต้ม</strong>`,
            icon: "warning",
            confirmButtonColor: "#059669"
        });
        return;
    }

    const needsWhtReminder =
        reward.reward_type !== "DISCOUNT_COUPON" &&
        (!currentMember?.hasNationalId || !currentUser.address);

    Swal.fire({
        title: "ยืนยันการแลกรางวัล?",
        html: `
            คุณต้องการใช้ <strong style="color:#059669;">💎 ${reward.point_price} แต้ม</strong><br>
            เพื่อแลกรับ <strong>"${escapeHtml(reward.name)}"</strong> ใช่หรือไม่
            ${needsWhtReminder ? `
                <div style="background:#fffbeb;border:1px solid #fde68a;border-radius:10px;padding:10px 12px;margin-top:12px;text-align:left;font-size:12px;color:#92400e;line-height:1.5;">
                    ⚠️ <strong>ข้อมูลภาษีสำหรับรับรางวัลยังไม่ครบ:</strong> ของรางวัลอาจต้องออกเอกสาร <strong>หักภาษี ณ ที่จ่าย (50 ทวิ)</strong> แนะนำให้เติมชื่อ-นามสกุล เลขบัตรประชาชน และที่อยู่ก่อนครับ
                </div>
            ` : ''}
        `,
        icon: "question",
        showCancelButton: true,
        showDenyButton: needsWhtReminder,
        confirmButtonText: "✅ ยืนยันแลกแต้ม",
        denyButtonText: "📝 เติมข้อมูลบัตร ปชช./ที่อยู่ก่อน",
        cancelButtonText: "ยกเลิก",
        confirmButtonColor: "#059669",
        denyButtonColor: "#d97706"
    }).then(async (result) => {
        if (result.isDenied) {
            promptEditMemberTaxProfile();
            return;
        }
        if (result.isConfirmed) {
            try {
                Swal.fire({ title: "กำลังดำเนินการ...", allowOutsideClick: false, didOpen: () => Swal.showLoading() });
                const res = await fetch(`/api/v1/rewards-member/redeem`, {
                    method: "POST",
                    headers: liffBearerHeaders(true),
                    body: JSON.stringify({
                        rewardId: reward.id,
                        clientRequestId: pendingMemberRequest("redeem:" + rewardId, {member:currentMember.id, rewardId})
                    })
                });

                const json = await res.json();
                if (res.ok && json.success) {
                    finishMemberRequest("redeem:" + rewardId);
                    if (Number.isFinite(Number(json.remainingPoints))) currentUser.points = Number(json.remainingPoints);
                    await Promise.allSettled([fetchCustomerProfile(), loadRewardsAndCoupons()]);

                    Swal.fire({
                        title: "🎉 แลกรางวัลสำเร็จ!",
                        html: `
                            คุณได้รับ <strong>${escapeHtml(reward.name)}</strong> เรียบร้อยแล้ว!<br>
                            ${json.couponCode ? `<div style="background:#f0fdf4;border:1.5px solid #a7f3d0;border-radius:10px;padding:10px;margin-top:10px;"><small>รหัสคูปองของคุณ:</small><br><strong style="font-family:monospace;font-size:18px;color:#059669;">${escapeHtml(json.couponCode)}</strong></div>` : 'สามารถติดต่อรับของได้ที่เคาน์เตอร์หน้าร้านครับ'}
                        `,
                        icon: "success",
                        confirmButtonText: "ดูคูปองของฉัน",
                        confirmButtonColor: "#059669"
                    }).then(() => {
                        filterRewardType("MY_COUPONS");
                    });
                } else {
                    Swal.fire("ไม่สามารถแลกได้", json.error || "เกิดข้อผิดพลาดในการแลกรางวัล", "error");
                }
            } catch (err) {
                console.error("Redeem error:", err);
                Swal.fire("เกิดข้อผิดพลาด", "ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ในขณะนี้", "error");
            }
        }
    });
}

async function claimCoupon(rewardId) {
    if (!currentUser.isLoggedIn) {
        showLoginOptionsModal();
        return;
    }

    const reward = storeRewards.find(r => Number(r.id) === Number(rewardId));
    if (!reward) return;

    Swal.fire({
        title: "🎁 ยืนยันรับคูปองฟรี?",
        html: `คุณต้องการกดรับคูปอง <strong>"${escapeHtml(reward.name)}"</strong> ใช่หรือไม่<br><small style="color:#059669;">(สิทธิ์ฟรี ไม่มีค่าใช้จ่ายและไม่หักแต้มสะสม)</small>`,
        icon: "question",
        showCancelButton: true,
        confirmButtonText: "🎁 ยืนยันรับคูปอง",
        cancelButtonText: "ยกเลิก",
        confirmButtonColor: "#d97706"
    }).then(async (result) => {
        if (result.isConfirmed) {
            try {
                Swal.fire({ title: "กำลังดำเนินการ...", allowOutsideClick: false, didOpen: () => Swal.showLoading() });
                const res = await fetch(`/api/v1/rewards-member/claim`, {
                    method: "POST",
                    headers: liffBearerHeaders(true),
                    body: JSON.stringify({
                        rewardId: reward.id,
                        clientRequestId: pendingMemberRequest("claim:" + rewardId, {member:currentMember.id, rewardId})
                    })
                });

                const json = await res.json();
                if (res.ok && json.success) {
                    if (Number.isFinite(Number(json.remainingPoints))) currentUser.points = Number(json.remainingPoints);
                    await Promise.allSettled([fetchCustomerProfile(), loadRewardsAndCoupons()]);

                    Swal.fire({
                        title: "🎉 รับคูปองสำเร็จ!",
                        html: `
                            คุณได้รับคูปอง <strong>${escapeHtml(reward.name)}</strong> เรียบร้อยแล้ว!<br>
                            ${json.couponCode ? `<div style="background:#f0fdf4;border:1.5px solid #a7f3d0;border-radius:10px;padding:10px;margin-top:10px;"><small>รหัสคูปองของคุณ:</small><br><strong style="font-family:monospace;font-size:20px;color:#059669;letter-spacing:1px;">${escapeHtml(json.couponCode)}</strong></div>` : ''}
                        `,
                        icon: "success",
                        confirmButtonText: "ดูคูปองของฉัน",
                        confirmButtonColor: "#059669"
                    }).then(() => {
                        filterRewardType("MY_COUPONS");
                    });
                } else {
                    const errMsg = json.code === 'ALREADY_CLAIMED_MAX' ? 'คุณได้รับสิทธิ์คูปองนี้ครบตามจำนวนที่กำหนดแล้วครับ' :
                                   json.code === 'OUT_OF_STOCK' ? 'ขออภัย คูปองนี้ถูกรับครบตามจำนวนแล้ว' :
                                   (json.error || "เกิดข้อผิดพลาดในการรับคูปอง");
                    Swal.fire("ไม่สามารถรับคูปองได้", errMsg, "warning");
                }
            } catch (err) {
                console.error("Claim coupon error:", err);
                Swal.fire("เกิดข้อผิดพลาด", "ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ในขณะนี้", "error");
            }
        }
    });
}

/* =========================================================
   MEMBER PROFILE HUB VIEW
   ========================================================= */

function renderMemberProfileView() {
    const hub = document.getElementById("memberProfileHub");
    if (!hub) return;

    const shopName = window.currentShopInfo?.name || 'ร้าน ส.บริการ ท่าข้าม';
    const shopAddr = window.currentShopInfo?.address || '923/1 ม.1 ต.ท่าข้าม อ.ชนแดน จ.เพชรบูรณ์ 67150';
    const phoneList = (window.currentShopInfo?.phone ? window.currentShopInfo.phone.split(',') : ['085-1377402', '086-1991923']).map(p => p.trim()).filter(Boolean);

    const phoneButtonsHtml = phoneList.map(p => {
        const clean = p.replace(/[^0-9]/g, '');
        return `<a href="tel:${clean}" style="flex:1;min-width:130px;text-decoration:none;background:#f0fdf4;color:#047857;border:1px solid #a7f3d0;padding:10px;border-radius:10px;text-align:center;font-weight:700;font-size:13px;display:inline-flex;align-items:center;justify-content:center;gap:4px;">📞 โทร ${escapeHtml(p)}</a>`;
    }).join('');

    if (!currentUser.isLoggedIn || !currentMember) {
        const isFromLine = !!currentUser.lineUserId;
        const safeGuestAvatar = safeHttpUrl(currentUser.linePictureUrl);
        const safeGuestLineOa = safeHttpUrl(window.currentShopInfo?.lineOaUrl || 'https://lin.ee/URH4MOt') || 'https://lin.ee/URH4MOt';
        hub.innerHTML = `
            <div class="member-hero" style="text-align:center;padding:24px 16px;">
                ${isFromLine && safeGuestAvatar ? `
                    <img src="${escapeHtml(safeGuestAvatar)}" style="width:60px;height:60px;border-radius:50%;border:3px solid #10b981;margin-bottom:8px;object-fit:cover;">
                    <div style="font-size:13px;color:#047857;font-weight:700;margin-bottom:4px;">🟢 บัญชี LINE: ${escapeHtml(currentUser.lineDisplayName)}</div>
                ` : `
                    <span style="font-size:44px;display:block;margin-bottom:8px;">👤</span>
                `}
                <h2 style="font-size:22px;color:#065f46;margin-bottom:6px;">${escapeHtml(shopName)}</h2>
                <p style="font-size:13px;color:#64748b;margin-bottom:18px;line-height:1.5;">
                    เข้าสู่ระบบเพื่อสะสมแต้มทุกยอดซื้อ เช็คระดับช่างรับเหมา และรับสิทธิพิเศษราคาส่ง
                </p>
                <div style="display:flex;flex-direction:column;gap:10px;max-width:330px;margin:0 auto;">
                    <button type="button" onclick="promptPhoneLogin()" style="background:#059669;color:#fff;border:none;padding:13px;border-radius:12px;font-weight:800;font-size:14px;cursor:pointer;display:flex;align-items:center;justify-content:center;gap:8px;box-shadow:0 3px 10px rgba(5,150,105,0.3);">
                        📱 เคยซื้อที่ร้านแล้ว (เชื่อมโยงเบอร์เดิม)
                    </button>
                    <button type="button" onclick="promptNewMemberRegister()" style="background:#f0fdf4;color:#047857;border:1.5px solid #059669;padding:12px;border-radius:12px;font-weight:800;font-size:14px;cursor:pointer;display:flex;align-items:center;justify-content:center;gap:8px;">
                        📝 ลูกค้าใหม่ (ลงทะเบียนสมาชิก)
                    </button>
                    ${!isFromLine ? `
                        <button type="button" onclick="loginWithLine()" style="background:#06c755;color:#fff;border:none;padding:11px;border-radius:12px;font-weight:800;font-size:13px;cursor:pointer;display:flex;align-items:center;justify-content:center;gap:8px;box-shadow:0 2px 8px rgba(6,199,85,0.25);">
                            🟢 เข้าสู่ระบบด้วย LINE
                        </button>
                    ` : ''}
                    <button type="button" onclick="switchTab('shop')" style="background:transparent;color:#059669;border:1px dashed #059669;padding:10px;border-radius:12px;font-weight:700;font-size:13px;cursor:pointer;margin-top:2px;">
                        🛒 เลือกดูสินค้าเลย (ไม่ล็อกอิน)
                    </button>
                </div>
            </div>

            <!-- Tier Preview Card -->
            <div class="member-card-panel" style="margin-top:14px;">
                <h3 style="font-size:15px;font-weight:800;color:#0f172a;margin-bottom:12px;">🏆 ระดับสมาชิก & สิทธิประโยชน์</h3>
                <div style="display:grid;gap:10px;">
                    <div style="display:flex;align-items:center;gap:12px;background:#f8fafc;padding:12px;border-radius:10px;border:1px solid #e2e8f0;">
                        <span style="font-size:24px;">👤</span>
                        <div>
                            <strong style="font-size:13px;color:#0f172a;">สมาชิกทั่วไป (Member)</strong>
                            <small style="display:block;color:#64748b;font-size:11px;">สะสมแต้มทุกการสั่งซื้อ นำแต้มมาแลกของรางวัล</small>
                        </div>
                    </div>
                    <div style="display:flex;align-items:center;gap:12px;background:#f0fdf4;padding:12px;border-radius:10px;border:1px solid #a7f3d0;">
                        <span style="font-size:24px;">🛠️</span>
                        <div>
                            <strong style="font-size:13px;color:#065f46;">ช่างประจำ / ช่าง Pro (Contractor)</strong>
                            <small style="display:block;color:#047857;font-size:11px;">แต้มคูณ 2.0x + สิทธิ์สั่งของราคาส่งพิเศษ + วางบิลประจำเดือน</small>
                        </div>
                    </div>
                    <div style="display:flex;align-items:center;gap:12px;background:#fffbeb;padding:12px;border-radius:10px;border:1px solid #fde68a;">
                        <span style="font-size:24px;">👑</span>
                        <div>
                            <strong style="font-size:13px;color:#b45309;">VIP Contractor Pro+</strong>
                            <small style="display:block;color:#92400e;font-size:11px;">แต้มคูณ 2.5x + บริการจัดส่งด่วนฟรีถึงหน้างาน + ทีมช่างดูแลเฉพาะ</small>
                        </div>
                    </div>
                </div>
            </div>

            <!-- Store Info Card -->
            <div class="member-card-panel" style="margin-top:14px;background:#fff;">
                <h3 style="font-size:15px;font-weight:800;color:#0f172a;margin-bottom:10px;">🏪 ${escapeHtml(shopName)}</h3>
                <p style="font-size:12px;color:#475569;margin-bottom:8px;line-height:1.5;">
                    📍 ${escapeHtml(shopAddr)}<br>
                    ⏰ เปิดบริการ: จันทร์ - เสาร์ 07:30 - 17:30 น.
                </p>
                <div style="display:flex;flex-wrap:wrap;gap:8px;margin-top:12px;">
                    ${phoneButtonsHtml}
                    <a href="${escapeHtml(safeGuestLineOa)}" target="_blank" rel="noopener noreferrer" style="flex:1;min-width:130px;text-decoration:none;background:#06c755;color:#fff;padding:10px;border-radius:10px;text-align:center;font-weight:700;font-size:13px;display:inline-flex;align-items:center;justify-content:center;gap:4px;">
                        💬 แชท LINE OA
                    </a>
                </div>
            </div>
        `;
        return;
    }

    // Logged-in State
    const loyaltyLabel = currentMember?.loyaltyLevel === "CONTRACTOR_PLUS" ? "👑 VIP Contractor Pro+" : 
                         currentMember?.loyaltyLevel === "CONTRACTOR_PRO" ? "🛠️ ช่าง Pro" : 
                         currentMember?.loyaltySegment === "CONTRACTOR" ? "🛠️ ช่างรับเหมา" : 
                         currentMember?.isRegularCustomer ? "👑 ลูกค้าประจำ" : currentUser.memberTier;

    const multiplier = currentMember?.pointsMultiplier ? Number(currentMember.pointsMultiplier) : 1.0;
    const multText = multiplier > 1 ? `x${multiplier.toFixed(1).replace('.0', '')}` : 'x1.0';
    const isSpecialMult = multiplier > 1;

    const monthlySpend = Number(currentMember?.monthlySpend || 0);
    const targetThreshold = Number(currentMember?.nextThreshold || currentMember?.threshold || 10000);
    const progressPercent = targetThreshold > 0 ? Math.min(100, Math.round((monthlySpend / targetThreshold) * 100)) : 100;
    const remainingToTarget = Math.max(0, targetThreshold - monthlySpend);
    const safeMemberAvatar = safeHttpUrl(currentUser.linePictureUrl);
    const rawGps = currentUser.gpsLocation || '';
    const safeGpsMapUrl = rawGps
        ? safeHttpUrl(rawGps.startsWith('http') ? rawGps : 'https://www.google.com/maps?q=' + encodeURIComponent(rawGps))
        : '';

    hub.innerHTML = `
        <!-- Digital Member Card -->
        <div class="digital-card" style="background:linear-gradient(135deg, #064e3b 0%, #059669 100%);color:#fff;border-radius:20px;padding:20px;box-shadow:0 10px 25px rgba(5,150,105,0.22);margin-bottom:14px;position:relative;overflow:hidden;">
            <div style="display:flex;justify-content:space-between;align-items:flex-start;">
                <div style="display:flex;align-items:center;gap:12px;">
                    ${safeMemberAvatar ? `<img src="${escapeHtml(safeMemberAvatar)}" style="width:52px;height:52px;border-radius:50%;border:2px solid #fff;box-shadow:0 2px 8px rgba(0,0,0,0.2);">` : '<div style="width:52px;height:52px;border-radius:50%;background:rgba(255,255,255,0.2);display:flex;align-items:center;justify-content:center;font-size:24px;border:2px solid #fff;">👤</div>'}
                    <div>
                        <h3 style="margin:0;font-size:18px;font-weight:800;color:#fff;">${escapeHtml(currentUser.name || currentUser.lineDisplayName)}</h3>
                        <small style="color:#d1fae5;font-size:12px;">รหัสสมาชิก: ${escapeHtml(currentMember?.memberCode || 'MEM-ONLINE')}</small>
                    </div>
                </div>
                <span style="background:rgba(255,255,255,0.2);padding:4px 10px;border-radius:999px;font-size:11px;font-weight:800;color:#fff;">
                    ${escapeHtml(loyaltyLabel)}
                </span>
            </div>
            
            <div style="display:flex;justify-content:space-between;align-items:flex-end;margin-top:20px;padding-top:14px;border-top:1px solid rgba(255,255,255,0.2);gap:10px;flex-wrap:wrap;">
                <div>
                    <span style="font-size:11px;color:#d1fae5;display:block;">แต้มสะสมพร้อมใช้</span>
                    <strong style="font-size:28px;letter-spacing:-0.5px;color:#fff;">💎 ${Number(currentUser.points || 0).toLocaleString('th-TH')}</strong>
                </div>
                <div style="display:flex;gap:8px;flex-wrap:wrap;">
                    <button type="button" onclick="switchTab('rewards')" style="background:rgba(255,255,255,0.18);color:#fff;border:1px solid rgba(255,255,255,0.35);padding:9px 13px;border-radius:10px;font-size:12px;font-weight:800;cursor:pointer;">
                        🎁 แลกรางวัล
                    </button>
                    <button type="button" onclick="switchTab('shop')" style="background:#fff;color:#065f46;border:none;padding:9px 16px;border-radius:10px;font-size:13px;font-weight:800;cursor:pointer;box-shadow:0 3px 10px rgba(0,0,0,0.18);">
                        🛒 ไปหน้าร้าน / สั่งซื้อสินค้า
                    </button>
                </div>
            </div>
        </div>

        <!-- Quick Navigation CTA Bar -->
        <div style="display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-bottom:14px;">
            <button type="button" onclick="switchTab('shop')" style="background:linear-gradient(135deg,#059669,#047857);color:#fff;border:none;padding:13px 14px;border-radius:14px;font-size:14px;font-weight:800;cursor:pointer;box-shadow:0 4px 12px rgba(5,150,105,0.22);display:flex;align-items:center;justify-content:center;gap:6px;">
                🛒 เริ่มสั่งซื้อสินค้า
            </button>
            <button type="button" onclick="switchTab('history')" style="background:#fff;color:#065f46;border:1.5px solid #a7f3d0;padding:13px 14px;border-radius:14px;font-size:14px;font-weight:800;cursor:pointer;display:flex;align-items:center;justify-content:center;gap:6px;">
                📋 ประวัติคำสั่งซื้อ
            </button>
        </div>

        <!-- Member Barcode & QR Pass (Scan at Counter like 7-Eleven / Punthai) -->
        <div class="member-pass-panel" style="background:#fff;border:2px solid #10b981;border-radius:20px;padding:18px 14px;margin-bottom:14px;text-align:center;box-shadow:0 6px 20px rgba(5,150,105,0.08);">
            <div style="font-size:13px;font-weight:800;color:#047857;letter-spacing:0.5px;margin-bottom:10px;display:flex;align-items:center;justify-content:center;gap:6px;">
                <span>⚡ บาร์โค้ดสมาชิกหน้าร้าน (Member Pass)</span>
            </div>
            <div style="background:#f8fafc;border:1.5px dashed #a7f3d0;border-radius:14px;padding:14px;display:inline-block;margin:0 auto 10px;box-shadow:inset 0 2px 6px rgba(0,0,0,0.03);">
                <div id="memberPassQrCode" aria-label="Member QR Pass" style="width:160px;height:160px;display:flex;align-items:center;justify-content:center;margin:0 auto;border-radius:8px;background:#fff;"></div>
            </div>
            <div style="font-family:'Outfit', monospace;font-size:20px;font-weight:800;letter-spacing:2px;color:#0f172a;margin-bottom:4px;">
                ${escapeHtml(currentUser.phone || currentMember?.memberCode || 'MEM-ONLINE')}
            </div>
            <small style="font-size:11px;color:#64748b;display:block;line-height:1.4;">
                📱 ยื่นหน้าจอนี้ให้พนักงานสแกนที่เคาน์เตอร์แคชเชียร์เพื่อสะสมแต้ม & รับสิทธิ์ราคาสมาชิกทันที
            </small>
        </div>

        <!-- Tier Privileges Card -->
        <div class="member-card-panel" style="background:#fff;border:1px solid #a7f3d0;border-radius:18px;padding:16px;margin-bottom:14px;">
            <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:12px;">
                <h4 style="margin:0;font-size:15px;font-weight:800;color:#065f46;">⭐ สิทธิประโยชน์ของคุณ</h4>
                <span style="font-size:11px;color:#047857;font-weight:700;background:#d1fae5;padding:2px 8px;border-radius:999px;">${escapeHtml(loyaltyLabel)}</span>
            </div>
            <div style="display:grid;grid-template-columns:repeat(3, 1fr);gap:8px;text-align:center;">
                <div style="background:${isSpecialMult ? '#ecfdf5' : '#f8fafc'};padding:10px 6px;border-radius:10px;border:1px solid ${isSpecialMult ? '#6ee7b7' : '#e2e8f0'};">
                    <span style="font-size:20px;display:block;margin-bottom:2px;">💎</span>
                    <strong style="font-size:12px;color:${isSpecialMult ? '#047857' : '#334155'};display:block;">แต้มคูณ ${multText}</strong>
                    <small style="font-size:10px;color:#64748b;">${isSpecialMult ? 'สิทธิ์แต้มพิเศษ' : 'อัตราปกติ (100บ.=1แต้ม)'}</small>
                </div>
                <div style="background:#f0fdf4;padding:10px 6px;border-radius:10px;border:1px solid #d1fae5;">
                    <span style="font-size:20px;display:block;margin-bottom:2px;">🏷️</span>
                    <strong style="font-size:12px;color:#065f46;display:block;">ราคาสมาชิก</strong>
                    <small style="font-size:10px;color:#64748b;">ส่วนลดพิเศษ</small>
                </div>
                <div style="background:#f0fdf4;padding:10px 6px;border-radius:10px;border:1px solid #d1fae5;">
                    <span style="font-size:20px;display:block;margin-bottom:2px;">🚚</span>
                    <strong style="font-size:12px;color:#065f46;display:block;">ส่งถึงหน้างาน</strong>
                    <small style="font-size:10px;color:#64748b;">ติดตาม Live GPS</small>
                </div>
            </div>
        </div>

        <!-- Monthly Spend & Tier Progress Card -->
        <div class="member-card-panel" style="background:#fff;border:1px solid #e2e8f0;border-radius:18px;padding:16px;margin-bottom:14px;">
            <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:8px;">
                <h4 style="margin:0;font-size:14px;font-weight:800;color:#0f172a;">📊 ยอดชำระสะสมเดือนนี้</h4>
                <strong style="font-size:13px;color:#047857;">฿${monthlySpend.toLocaleString('th-TH')} / ฿${targetThreshold.toLocaleString('th-TH')}</strong>
            </div>

            <!-- Progress Bar -->
            <div style="background:#e2e8f0;border-radius:999px;height:10px;overflow:hidden;margin-bottom:10px;position:relative;">
                <div style="background:linear-gradient(90deg, #10b981, #059669);height:100%;width:${progressPercent}%;border-radius:999px;transition:width 0.5s ease;"></div>
            </div>

            <p style="font-size:12px;color:#475569;margin:0 0 10px;line-height:1.5;">
                ${isSpecialMult ? 
                    `🎉 <strong>ยอดชำระครบตามเป้าหมายแล้ว!</strong> คุณได้รับสิทธิ์แต้มพิเศษ <strong>คูณ ${multText}</strong> สำหรับทุกยอดชำระในเดือนนี้` : 
                    `สะสมยอดซื้อชำระแล้วอีก <strong style="color:#d97706;">฿${remainingToTarget.toLocaleString('th-TH')}</strong> ภายในเดือนนี้ เพื่อรับสิทธิ์ <strong>แต้มคูณ x2</strong>`}
            </p>
            <div style="background:#f8fafc;border:1px solid #e2e8f0;border-radius:8px;padding:8px 10px;font-size:11px;color:#64748b;line-height:1.4;">
                🛡️ <em>ระบบจะคำนวณแต้มและยอดสะสมจาก <strong>บิลที่ชำระเงินสำเร็จแล้วเท่านั้น</strong> (ไม่นับออเดอร์ค้างชำระ เพื่อป้องกันการกดสั่งเล่น)</em>
            </div>
        </div>

        <!-- Member Tax / Reward Profile Card -->
        <div class="member-card-panel" style="background:#fff;border:1px solid ${currentMember?.hasTaxProfile ? '#a7f3d0' : '#fde68a'};border-radius:18px;padding:16px;margin-bottom:14px;">
            <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;margin-bottom:10px;flex-wrap:wrap;">
                <h4 style="margin:0;font-size:15px;font-weight:800;color:#0f172a;">🪪 ข้อมูลสมาชิก &amp; ภาษีแลกรางวัล (50 ทวิ)</h4>
                <button type="button" onclick="promptEditMemberTaxProfile()" style="background:${currentMember?.hasTaxProfile ? '#f0fdf4' : '#fffbeb'};border:1px solid ${currentMember?.hasTaxProfile ? '#059669' : '#d97706'};color:${currentMember?.hasTaxProfile ? '#047857' : '#b45309'};padding:4px 10px;border-radius:8px;font-size:11.5px;font-weight:700;cursor:pointer;">
                    ✏️ ${currentMember?.hasTaxProfile ? 'แก้ไขข้อมูล' : 'เติมข้อมูลรับรางวัล'}
                </button>
            </div>
            <p style="font-size:13px;color:#334155;margin:0 0 6px;line-height:1.65;">
                <strong>ชื่อที่เบอร์พ่วงอยู่:</strong> ${escapeHtml(currentMember?.phoneOwnerName || currentUser.lineDisplayName || 'ยังไม่ได้ระบุ')}<br>
                <strong>ชื่อ - นามสกุลจริง (ตามบัตร):</strong> ${escapeHtml(currentMember?.legalFullName || currentUser.name || 'ยังไม่ได้ระบุ')}<br>
                <strong>เลขบัตรประชาชน:</strong> ${currentMember?.hasNationalId
                    ? `<span style="color:#059669;font-weight:700;">✅ ${escapeHtml(currentMember.nationalIdMasked || 'บันทึกแล้ว')}</span>`
                    : `<span style="color:#d97706;font-weight:700;">⚠️ ยังไม่ได้กรอก (เติมภายหลังได้ก่อนแลกรางวัล)</span>`}<br>
                <strong>ที่อยู่ตามบัตร:</strong> ${escapeHtml(currentUser.address || 'ยังไม่ได้ระบุ')}<br>
                <strong>ความยินยอม PDPA:</strong> ${currentMember?.pdpaAccepted
                    ? `<span style="color:#059669;font-weight:700;">✅ ยอมรับแล้ว</span> · <a href="${PDPA_NOTICE_URL}" target="_blank" rel="noopener noreferrer" style="color:#059669;font-size:12px;text-decoration:underline;">อ่านนโยบาย PDPA ↗</a>`
                    : `<span style="color:#d97706;font-weight:700;">รอการยืนยัน</span> · <a href="${PDPA_NOTICE_URL}" target="_blank" rel="noopener noreferrer" style="color:#059669;font-size:12px;text-decoration:underline;">อ่านนโยบาย PDPA ↗</a>`}
            </p>
        </div>

        <!-- Saved Delivery Address Card -->
        <div class="member-card-panel" style="background:#fff;border:1px solid #e2e8f0;border-radius:18px;padding:16px;margin-bottom:14px;">
            <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px;">
                <h4 style="margin:0;font-size:15px;font-weight:800;color:#0f172a;">📍 ข้อมูลจัดส่งประจำ (หน้างาน)</h4>
                <button type="button" onclick="promptEditDeliveryAddress()" style="background:none;border:1px solid #059669;color:#059669;padding:3px 8px;border-radius:6px;font-size:11px;font-weight:700;cursor:pointer;">
                    ✏️ แก้ไข
                </button>
            </div>
            <p style="font-size:13px;color:#334155;margin:0 0 6px;line-height:1.6;">
                <strong>เบอร์โทรติดต่อ:</strong> ${escapeHtml(currentUser.phone || 'ยังไม่ได้ระบุ')}<br>
                <strong>จุดจัดส่งหน้างาน:</strong> <span style="color:#059669;font-weight:700;">${escapeHtml(currentUser.shippingAddress || currentUser.address || 'ยังไม่ได้ระบุที่อยู่จัดส่ง')}</span><br>
                ${currentUser.address && currentUser.address !== currentUser.shippingAddress ? `<strong>ที่อยู่ตามบัตร:</strong> ${escapeHtml(currentUser.address)}<br>` : ''}
                <strong>ระยะทางจากร้าน:</strong> ${currentUser.distanceKm > 0 ? `<strong style="color:#d97706;">${currentUser.distanceKm.toFixed(1)} กม.</strong>` : '<span style="color:#64748b;">คำนวณตามหมุด GPS</span>'}
            </p>
            ${safeGpsMapUrl ? `
                <div style="margin-top:8px;">
                    <a href="${escapeHtml(safeGpsMapUrl)}" target="_blank" rel="noopener noreferrer" style="display:inline-flex;align-items:center;gap:4px;color:#059669;font-size:12px;font-weight:700;text-decoration:none;background:#f0fdf4;border:1px solid #a7f3d0;padding:6px 12px;border-radius:8px;">
                        🗺️ เปิดดูพิกัดแผนที่บน Google Maps ↗
                    </a>
                </div>
            ` : ''}
        </div>

        <!-- Security & PIN Settings Card -->
        <div class="member-card-panel" style="background:#fff;border:1px solid #e2e8f0;border-radius:18px;padding:16px;margin-bottom:14px;">
            <div style="display:flex;justify-content:space-between;align-items:center;">
                <div>
                    <h4 style="margin:0 0 2px;font-size:14px;font-weight:800;color:#0f172a;">🔒 รหัส PIN เข้าสู่ระบบ</h4>
                    <small style="color:#64748b;font-size:11px;">ใช้สำหรับล็อกอินด้วยเบอร์โทรศัพท์บนคอมพิวเตอร์</small>
                </div>
                <button type="button" onclick="promptChangePin()" style="background:#f0fdf4;border:1px solid #a7f3d0;color:#047857;padding:6px 12px;border-radius:8px;font-size:12px;font-weight:700;cursor:pointer;">
                    🔑 เปลี่ยนรหัส PIN
                </button>
            </div>
        </div>

        <!-- Store Contact & Help -->
        <div class="member-card-panel" style="background:#fff;border:1px solid #e2e8f0;border-radius:18px;padding:16px;margin-bottom:14px;">
            <h4 style="margin:0 0 10px;font-size:15px;font-weight:800;color:#0f172a;">🏪 ติดต่อ${escapeHtml(shopName)}</h4>
            <div style="display:flex;flex-wrap:wrap;gap:8px;">
                ${phoneButtonsHtml}
                <button type="button" onclick="logoutMember()" style="flex:1;min-width:130px;background:#fee2e2;color:#b91c1c;border:1px solid #fca5a5;padding:10px;border-radius:10px;font-weight:700;font-size:13px;cursor:pointer;">
                    🚪 ออกจากระบบ
                </button>
            </div>
        </div>
    `;

    // วาด QR Code ในเครื่อง (Offline) ด้วย qrcodejs เพื่อไม่ส่งเบอร์โทรลูกค้าออกไปยังบริการภายนอก
    const qrEl = document.getElementById("memberPassQrCode");
    const qrPayload = String(currentUser.phone || currentMember?.memberCode || currentUser.lineUserId || "").trim();
    if (qrEl) {
        if (qrPayload && typeof QRCode === "function") {
            try {
                new QRCode(qrEl, {
                    text: qrPayload,
                    width: 160,
                    height: 160,
                    colorDark: "#0f172a",
                    colorLight: "#ffffff"
                });
            } catch (_) {
                qrEl.textContent = qrPayload;
            }
        } else {
            qrEl.textContent = qrPayload || "MEM-ONLINE";
        }
    }
}

function promptChangePin() {
    if (!currentUser.isLoggedIn || !currentUser.phone) {
        Swal.fire("กรุณาเข้าสู่ระบบก่อนครับ", "", "info");
        return;
    }

    Swal.fire({
        title: "🔒 ตั้งค่า / เปลี่ยนรหัส PIN",
        html: `
            <div style="text-align:left;font-size:13px;padding:4px 0;">
                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">รหัส PIN ปัจจุบัน</label>
                <input id="swalCurrentPin" class="swal2-input" type="password" maxlength="6" inputmode="numeric" style="margin:0 0 6px;width:100%;font-size:15px;" placeholder="รหัส PIN ปัจจุบัน">
                <small style="color:#64748b;display:block;font-size:10px;margin-bottom:12px;">
                    💡 หากยังไม่มี PIN กรุณาติดต่อร้าน หรือยืนยันผ่าน LINE ที่ผูกไว้
                </small>

                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">รหัส PIN ใหม่ (ตัวเลข 4-6 หลัก)</label>
                <input id="swalNewPin" class="swal2-input" type="password" maxlength="6" inputmode="numeric" style="margin:0 0 12px;width:100%;font-size:15px;" placeholder="ตั้งรหัส PIN ใหม่ 4-6 หลัก">

                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">ยืนยันรหัส PIN ใหม่อีกครั้ง</label>
                <input id="swalConfirmNewPin" class="swal2-input" type="password" maxlength="6" inputmode="numeric" style="margin:0 0 8px;width:100%;font-size:15px;" placeholder="กรอกรหัส PIN ใหม่อีกครั้ง">
            </div>
        `,
        showCancelButton: true,
        confirmButtonText: "💾 บันทึกรหัส PIN ใหม่",
        cancelButtonText: "ยกเลิก",
        confirmButtonColor: "#059669",
        preConfirm: () => {
            const currentPin = document.getElementById("swalCurrentPin")?.value?.trim() || "";
            const newPin = document.getElementById("swalNewPin")?.value?.trim() || "";
            const confirmPin = document.getElementById("swalConfirmNewPin")?.value?.trim() || "";

            if (!currentPin) {
                Swal.showValidationMessage("กรุณากรอกรหัส PIN ปัจจุบันครับ");
                return false;
            }
            if (!newPin || newPin.length < 4 || newPin.length > 6 || !/^[0-9]+$/.test(newPin)) {
                Swal.showValidationMessage("รหัส PIN ใหม่ต้องเป็นตัวเลข 4 ถึง 6 หลักครับ");
                return false;
            }
            if (newPin !== confirmPin) {
                Swal.showValidationMessage("รหัส PIN ใหม่และการยืนยันไม่ตรงกันครับ");
                return false;
            }
            return { currentPin, newPin };
        }
    }).then(async (result) => {
        if (result.isConfirmed && result.value) {
            try {
                Swal.fire({ title: "กำลังบันทึก...", allowOutsideClick: false, didOpen: () => Swal.showLoading() });
                const res = await fetch(`${API_BASE}/change-pin`, {
                    method: "POST",
                    headers: liffBearerHeaders(true),
                    body: JSON.stringify({
                        phone: currentUser.phone,
                        currentPin: result.value.currentPin,
                        newPin: result.value.newPin
                    })
                });
                const json = await res.json();
                if (json.status === "success") {
                    if (json.customer) acceptMemberResult(json);
                    Swal.fire("🎉 สำเร็จ", json.message || "เปลี่ยนรหัส PIN เรียบร้อยแล้วครับ", "success");
                } else {
                    Swal.fire("ไม่สามารถเปลี่ยนรหัสได้", json.message || "รหัส PIN เดิมไม่ถูกต้อง", "error");
                }
            } catch (e) {
                console.error("Change PIN error:", e);
                Swal.fire("เกิดข้อผิดพลาด", "ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้ในขณะนี้", "error");
            }
        }
    });
}

function promptEditMemberTaxProfile() {
    const defaultPhoneOwner = currentMember?.phoneOwnerName || currentUser.lineDisplayName || "";
    const defaultLegalName = currentMember?.legalFullName || currentUser.name || "";
    const defaultAddress = currentUser.address || "";
    const hasNid = Boolean(currentMember?.hasNationalId);
    const nidPlaceholder = hasNid
        ? `กรอกไว้แล้ว (${currentMember?.nationalIdMasked || '••••'}) — เว้นว่างหากไม่เปลี่ยน`
        : "เลขบัตร 13 หลัก (หรือเว้นว่างไว้ก่อน)";
    const pdpaAlready = Boolean(currentMember?.pdpaAccepted);

    Swal.fire({
        title: "🪪 ข้อมูลสมาชิก & ภาษีหัก ณ ที่จ่าย",
        width: "min(94vw, 480px)",
        html: `
            <div style="text-align:left;font-size:13px;padding:4px 0;">
                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">🏷️ ชื่อ (ที่เบอร์พ่วงอยู่)</label>
                <input id="swalTaxPhoneOwner" class="swal2-input" style="margin:0 0 10px;width:100%;font-size:14px;" value="${escapeHtml(defaultPhoneOwner)}" placeholder="เช่น ช่างสมชาย / ชื่อเจ้าของเบอร์">

                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">👤 ชื่อ - นามสกุลจริง (ตามบัตรประชาชน)</label>
                <input id="swalTaxLegalName" class="swal2-input" style="margin:0 0 10px;width:100%;font-size:14px;" value="${escapeHtml(defaultLegalName)}" placeholder="ระบุชื่อ-นามสกุลจริงสำหรับเอกสาร 50 ทวิ">

                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">🪪 เลขบัตรประชาชน 13 หลัก ${hasNid ? '(เปลี่ยนเฉพาะเมื่อกรอกใหม่)' : '(ข้ามได้)'}</label>
                <input id="swalTaxNationalId" class="swal2-input" type="text" maxlength="17" inputmode="numeric" style="margin:0 0 10px;width:100%;font-size:14px;" placeholder="${escapeHtml(nidPlaceholder)}">

                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">🏠 ที่อยู่ (ตามบัตร / ออกหนังสือรับรอง)</label>
                <textarea id="swalTaxAddress" class="swal2-textarea" style="margin:0 0 10px;width:100%;height:74px;font-size:13.5px;" placeholder="บ้านเลขที่ หมู่ ซอย ถนน ตำบล อำเภอ จังหวัด รหัสไปรษณีย์">${escapeHtml(defaultAddress)}</textarea>

                <div style="background:#f8fafc;border:1px solid #cbd5e1;border-radius:10px;padding:10px 12px;">
                    <label style="display:flex;align-items:flex-start;gap:8px;cursor:pointer;font-size:12px;color:#334155;line-height:1.45;">
                        <input id="swalTaxPdpa" type="checkbox" ${pdpaAlready ? 'checked' : ''} style="margin-top:3px;width:16px;height:16px;accent-color:#059669;flex-shrink:0;">
                        <span>ข้าพเจ้ายอมรับ <a href="${PDPA_NOTICE_URL}" target="_blank" rel="noopener noreferrer" style="color:#059669;font-weight:700;text-decoration:underline;">นโยบายคุ้มครองข้อมูลส่วนบุคคล (PDPA) ↗</a></span>
                    </label>
                </div>
            </div>
        `,
        showCancelButton: true,
        confirmButtonText: "💾 บันทึกข้อมูล",
        cancelButtonText: "ยกเลิก",
        confirmButtonColor: "#059669",
        preConfirm: () => {
            const phoneOwnerName = document.getElementById("swalTaxPhoneOwner")?.value?.trim() || "";
            const legalFullName = document.getElementById("swalTaxLegalName")?.value?.trim() || "";
            const nidRaw = document.getElementById("swalTaxNationalId")?.value?.trim() || "";
            const address = document.getElementById("swalTaxAddress")?.value?.trim() || "";
            const pdpaAccepted = Boolean(document.getElementById("swalTaxPdpa")?.checked);

            if (!phoneOwnerName && !legalFullName) {
                Swal.showValidationMessage("กรุณาระบุอย่างน้อยชื่อที่เบอร์พ่วงอยู่หรือชื่อ-นามสกุลจริงครับ");
                return false;
            }
            const nidCheck = validateOptionalThaiNationalIdClient(nidRaw);
            if (!nidCheck.valid) {
                Swal.showValidationMessage(nidCheck.message);
                return false;
            }
            if (!pdpaAccepted) {
                Swal.showValidationMessage("กรุณายอมรับนโยบายคุ้มครองข้อมูลส่วนบุคคล (PDPA) ก่อนบันทึกครับ");
                return false;
            }
            const body = {
                phoneOwnerName,
                legalFullName,
                address,
                pdpaAccepted: true,
                pdpaVersion: PDPA_POLICY_VERSION,
            };
            if (nidCheck.value) {
                body.nationalId = nidCheck.value;
            }
            return body;
        }
    }).then(async (result) => {
        if (!result.isConfirmed || !result.value) return;
        Swal.fire({ title: "กำลังบันทึกข้อมูล...", allowOutsideClick: false, didOpen: () => Swal.showLoading() });
        try {
            const res = await fetch(`/api/v1/shop-member/profile`, {
                method: "POST",
                headers: liffBearerHeaders(true),
                body: JSON.stringify(result.value)
            });
            const json = await res.json();
            if (!res.ok || json.status !== "success" || !json.customer) {
                throw new Error(json.message || json.error || "เซิร์ฟเวอร์ไม่รับข้อมูล");
            }
            acceptMemberResult(json);
            renderMemberProfileView();
            Swal.fire("บันทึกสำเร็จ", "อัปเดตข้อมูลสมาชิกและภาษีเรียบร้อยแล้ว", "success");
        } catch (error) {
            Swal.fire("บันทึกไม่สำเร็จ", error.message || "กรุณาลองใหม่", "error");
        }
    });
}

function promptEditDeliveryAddress() {
    const defaultAddr = currentUser.shippingAddress || currentUser.address || "";
    const defaultGps = currentUser.gpsLocation || "";
    Swal.fire({
        title: "✏️ ปรับปรุงที่อยู่จัดส่ง",
        html: `
            <div style="text-align:left;font-size:13px;">
                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">เบอร์โทรศัพท์ติดต่อ</label>
                <input id="swalPhone" readonly class="swal2-input" style="margin:0 0 12px;width:100%;font-size:14px;" value="${escapeHtml(currentUser.phone || '')}" placeholder="เช่น 0812345678">
                
                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">ที่อยู่จัดส่ง / จุดสังเกตหน้างาน</label>
                <textarea id="swalShippingAddress" class="swal2-textarea" style="margin:0 0 12px;width:100%;height:75px;font-size:14px;" placeholder="ระบุบ้านเลขที่, ซอย, ถนน, ตำบล หรือจุดสังเกตหน้างาน">${escapeHtml(defaultAddr)}</textarea>

                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">พิกัด GPS / ลิงก์แผนที่ Google Maps (ถ้ามี)</label>
                <input id="swalGps" class="swal2-input" style="margin:0 0 12px;width:100%;font-size:14px;" value="${escapeHtml(defaultGps)}" placeholder="เช่น 16.1601, 100.8023 หรือ ลิงก์ Google Maps">
            </div>
        `,
        showCancelButton: true,
        confirmButtonText: "💾 บันทึกลงระบบ",
        cancelButtonText: "ยกเลิก",
        confirmButtonColor: "#059669",
        preConfirm: () => {
            const phone = document.getElementById("swalPhone")?.value.trim();
            const shippingAddress = document.getElementById("swalShippingAddress")?.value.trim();
            const gpsLocation = document.getElementById("swalGps")?.value.trim();
            if (!phone) {
                Swal.showValidationMessage("กรุณาระบุเบอร์โทรศัพท์");
                return false;
            }
            return { phone, shippingAddress, gpsLocation };
        }
    }).then(async (result) => {
        if (result.isConfirmed && result.value) {
            Swal.fire({ title: "กำลังบันทึกข้อมูล...", allowOutsideClick: false, didOpen: () => Swal.showLoading() });
            try {
                const res = await fetch(`/api/v1/shop-member/address`, {
                    method: "POST",
                    headers: liffBearerHeaders(true),
                    body: JSON.stringify({
                        phone: result.value.phone,
                        shippingAddress: result.value.shippingAddress,
                        gpsLocation: result.value.gpsLocation
                    })
                });
                const json = await res.json();
                if (!res.ok || json.status !== 'success' || !json.customer) throw new Error(json.message || json.error || 'เซิร์ฟเวอร์ไม่รับข้อมูล');
                acceptMemberResult(json);
                renderMemberProfileView();
                Swal.fire('บันทึกสำเร็จ','บันทึกที่อยู่ลงระบบแล้ว','success');
            } catch (error) {
                Swal.fire('บันทึกไม่สำเร็จ', error.message || 'กรุณาลองใหม่', 'error');
            }
        }
    });
}

/* =========================================================
   MEMBER HISTORY
   ========================================================= */

let memberHistoryOrders = [];
let memberHistoryRewards = [];
let activeHistoryView = "orders";

function switchHistorySubView(view) {
    activeHistoryView = view === "rewards" ? "rewards" : "orders";
    renderMemberHistoryContent();
}

function renderMemberHistoryContent() {
    const listEl = document.getElementById("historyContent");
    if (!listEl) return;

    const statusMap = {
        PENDING: { label: "⏳ รอร้านยืนยัน", bg: "#fef3c7", color: "#92400e" },
        CONFIRMED: { label: "✅ ร้านยืนยันแล้ว", bg: "#dcfce7", color: "#166534" },
        PREPARING: { label: "📦 กำลังจัดเตรียม", bg: "#e0f2fe", color: "#0369a1" },
        READY: { label: "🛍️ พร้อมรับ/รอจัดส่ง", bg: "#dbeafe", color: "#1d4ed8" },
        DISPATCHED: { label: "🚚 กำลังจัดส่ง", bg: "#ede9fe", color: "#5b21b6" },
        SHIPPING: { label: "🚚 กำลังจัดส่ง", bg: "#ede9fe", color: "#5b21b6" },
        PAID: { label: "💳 ชำระเงินแล้ว", bg: "#dcfce7", color: "#166534" },
        COMPLETED: { label: "🎉 เสร็จสมบูรณ์", bg: "#dcfce7", color: "#166534" },
        CANCELLED: { label: "❌ ยกเลิก", bg: "#fee2e2", color: "#991b1b" },
        REJECTED: { label: "❌ ปฏิเสธ", bg: "#fee2e2", color: "#991b1b" }
    };

    const toggleHtml = `
        <div style="display:flex;gap:8px;margin-bottom:12px;">
            <button type="button" onclick="switchHistorySubView('orders')" style="flex:1;padding:10px 12px;border-radius:12px;border:1.5px solid ${activeHistoryView === 'orders' ? '#059669' : '#e2e8f0'};background:${activeHistoryView === 'orders' ? '#ecfdf5' : '#fff'};color:${activeHistoryView === 'orders' ? '#065f46' : '#475569'};font-weight:800;font-size:13px;cursor:pointer;">
                📦 คำสั่งซื้อ (${memberHistoryOrders.length})
            </button>
            <button type="button" onclick="switchHistorySubView('rewards')" style="flex:1;padding:10px 12px;border-radius:12px;border:1.5px solid ${activeHistoryView === 'rewards' ? '#059669' : '#e2e8f0'};background:${activeHistoryView === 'rewards' ? '#ecfdf5' : '#fff'};color:${activeHistoryView === 'rewards' ? '#065f46' : '#475569'};font-weight:800;font-size:13px;cursor:pointer;">
                🎁 ประวัติแลกแต้ม (${memberHistoryRewards.length})
            </button>
        </div>
    `;

    if (activeHistoryView === "rewards") {
        if (!memberHistoryRewards.length) {
            listEl.innerHTML = toggleHtml + '<div class="member-empty">ยังไม่มีประวัติการแลกของรางวัลหรือคูปอง</div>';
            return;
        }
        listEl.innerHTML = toggleHtml + memberHistoryRewards.map(r => {
            const dt = new Date(r.redeemed_at || Date.now()).toLocaleDateString("th-TH", { day: "numeric", month: "short", year: "numeric" });
            const isCoupon = r.reward_type === "COUPON" || r.reward_type === "DISCOUNT_COUPON" || r.reward_type === "FREE_DELIVERY" || Boolean(r.coupon_code);
            const couponUsed = r.coupon_status === "USED";
            const badgeText = isCoupon
                ? (couponUsed ? "🎟️ ใช้แล้ว" : r.coupon_status === "EXPIRED" ? "⌛ หมดอายุ" : "✅ พร้อมใช้")
                : (r.status === "FULFILLED" ? "✅ รับของแล้ว" : "⏳ รอรับของ");
            const badgeBg = (couponUsed || r.status === "FULFILLED") ? "#dcfce7" : r.coupon_status === "EXPIRED" ? "#f1f5f9" : "#fef3c7";
            const badgeColor = (couponUsed || r.status === "FULFILLED") ? "#166534" : r.coupon_status === "EXPIRED" ? "#64748b" : "#92400e";
            return `
                <div class="history-row" style="background:#fff;border:1px solid #e2e8f0;border-radius:14px;padding:12px 14px;flex-direction:column;gap:6px;">
                    <div style="display:flex;justify-content:space-between;align-items:flex-start;width:100%;gap:8px;">
                        <div>
                            <strong style="font-size:14px;color:#0f172a;">${escapeHtml(r.reward_name || "ของรางวัล")}</strong>
                            <small style="color:#64748b;display:block;margin-top:2px;">วันที่ ${dt} · ${Number(r.points_used || 0) > 0 ? `ใช้ ${Number(r.points_used).toLocaleString("th-TH")} แต้ม` : "รับสิทธิ์ฟรี"}</small>
                        </div>
                        <span style="font-size:11px;font-weight:800;padding:3px 8px;border-radius:999px;background:${badgeBg};color:${badgeColor};white-space:nowrap;">
                            ${badgeText}
                        </span>
                    </div>
                    ${r.coupon_code ? `<div style="font-size:12px;color:#047857;font-family:monospace;font-weight:700;background:#f0fdf4;padding:4px 8px;border-radius:6px;width:fit-content;">🎟️ ${escapeHtml(r.coupon_code)}${Number(r.discount_value || 0) > 0 ? ` (ลด ฿${Number(r.discount_value).toLocaleString("th-TH")})` : ""}</div>` : ""}
                </div>
            `;
        }).join("");
        return;
    }

    if (!memberHistoryOrders.length) {
        listEl.innerHTML = toggleHtml + '<div class="member-empty">ยังไม่มีประวัติคำสั่งซื้อออนไลน์</div>';
        return;
    }

    listEl.innerHTML = toggleHtml + memberHistoryOrders.map(item => {
        const stKey = String(item.status || "PENDING").toUpperCase();
        const st = statusMap[stKey] || { label: escapeHtml(stKey), bg: "#f0fdf4", color: "#047857" };
        const itemsList = Array.isArray(item.items) ? item.items : [];
        const itemsPreview = itemsList.map(it => `<div style="display:flex;justify-content:space-between;gap:8px;font-size:12px;color:#475569;padding:2px 0;"><span>• ${escapeHtml(it.name || "สินค้า")} x ${Number(it.quantity || 0)}</span><strong style="color:#0f172a;">฿${Number(it.subtotal || 0).toLocaleString("th-TH", { minimumFractionDigits: 2 })}</strong></div>`).join("");
        const couponDisc = Number(item.couponReservation?.discount || item.couponDiscount || 0);
        return `
            <div class="history-row" style="background:#fff;border:1px solid #e2e8f0;border-radius:16px;padding:14px;flex-direction:column;gap:8px;">
                <div style="display:flex;justify-content:space-between;align-items:flex-start;width:100%;gap:8px;">
                    <div>
                        <strong style="font-size:14px;color:#0f172a;">${escapeHtml(item.orderNumber || "คำสั่งซื้อ")}</strong>
                        <small style="color:#64748b;display:block;margin-top:2px;">${new Date(item.createdAt || Date.now()).toLocaleDateString("th-TH", { day: "numeric", month: "short", year: "numeric" })} · ${item.deliveryType === "pickup" ? "🏪 รับเองที่ร้าน" : "🚚 จัดส่งถึงที่"}</small>
                    </div>
                    <span style="font-size:11px;font-weight:800;padding:3px 9px;border-radius:999px;background:${st.bg};color:${st.color};white-space:nowrap;">
                        ${st.label}
                    </span>
                </div>
                ${itemsPreview ? `<div style="width:100%;background:#f8fafc;border-radius:10px;padding:8px 10px;border:1px solid #f1f5f9;">${itemsPreview}</div>` : ""}
                <div style="display:flex;justify-content:space-between;align-items:center;width:100%;padding-top:4px;border-top:1px dashed #e2e8f0;font-size:12px;">
                    <span style="color:#64748b;">${couponDisc > 0 ? `🎟️ ใช้ส่วนลด -฿${couponDisc.toLocaleString("th-TH")}` : `ค่าจัดส่ง ฿${Number(item.deliveryFee || 0).toLocaleString("th-TH")}`}</span>
                    <strong style="font-size:15px;color:#059669;">รวม ฿${Number(item.grandTotal || 0).toLocaleString("th-TH", { minimumFractionDigits: 2 })}</strong>
                </div>
            </div>
        `;
    }).join("");
}

async function loadMemberHistory() {
    const listEl = document.getElementById("historyContent");
    if (!listEl) return;

    if (!currentUser.isLoggedIn) {
        listEl.innerHTML = `
            <div class="member-empty">
                <span style="font-size:32px;display:block;margin-bottom:8px;">📋</span>
                <p style="font-weight:700;color:#0f172a;margin-bottom:4px;">เข้าสู่ระบบเพื่อดูประวัติการสั่งซื้อ</p>
                <button type="button" onclick="showLoginOptionsModal()" style="background:#059669;color:#fff;border:none;padding:8px 16px;border-radius:8px;font-weight:700;font-size:12px;cursor:pointer;margin-top:8px;">
                    🔑 เข้าสู่ระบบสมาชิก
                </button>
            </div>
        `;
        return;
    }

    listEl.innerHTML = '<div class="member-empty">กำลังโหลดประวัติ...</div>';
    try {
        const res = await fetch(`/api/v1/shop-member/orders`, {
            headers: liffBearerHeaders()
        });
        const json = await res.json();
        if (!res.ok) throw new Error(json.message || "โหลดประวัติไม่สำเร็จ กรุณาเข้าสู่ระบบใหม่");
        memberHistoryOrders = Array.isArray(json) ? json : (json.data || []);

        try {
            const rewRes = await fetch(`/api/v1/rewards-member/my-history`, {
                headers: liffBearerHeaders()
            });
            if (rewRes.ok) {
                const rewJson = await rewRes.json();
                memberHistoryRewards = Array.isArray(rewJson) ? rewJson : (rewJson.data || []);
            }
        } catch (_) {}

        renderMemberHistoryContent();
    } catch (e) {
        console.error("Error loading history:", e);
        listEl.innerHTML = '<div class="member-empty">ไม่สามารถโหลดประวัติได้ในขณะนี้</div>';
    }
}

function promptFirstTimePinSetup(phone = "") {
    Swal.fire({
        title: "🔒 กรุณาตั้งรหัส PIN บัญชีสมาชิก",
        html: `
            <div style="text-align:left;font-size:13px;padding:4px 0;">
                <p style="color:#64748b;margin-bottom:12px;line-height:1.5;">
                    เพื่อความปลอดภัยในการสะสมแต้มและดูราคาสินค้า กรุณากำหนดรหัส PIN ตัวเลข 4 ถึง 6 หลักสำหรับใช้งานประจำตัวครับ
                </p>
                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">🔑 กำหนดรหัส PIN ใหม่ (4-6 หลัก) *</label>
                <input id="swalNewPin" class="swal2-input" type="password" maxlength="6" inputmode="numeric" style="margin:0 0 12px;width:100%;font-size:16px;letter-spacing:4px;text-align:center;" placeholder="เช่น 123456" autofocus>
                
                <label style="font-weight:700;color:#334155;display:block;margin-bottom:4px;">🔑 ยืนยันรหัส PIN อีกครั้ง *</label>
                <input id="swalConfirmPin" class="swal2-input" type="password" maxlength="6" inputmode="numeric" style="margin:0 0 8px;width:100%;font-size:16px;letter-spacing:4px;text-align:center;" placeholder="กรอกรหัสเดียวกัน">
            </div>
        `,
        allowOutsideClick: false,
        allowEscapeKey: false,
        confirmButtonText: "💾 บันทึกรหัส PIN",
        confirmButtonColor: "#059669",
        preConfirm: () => {
            const p1 = document.getElementById("swalNewPin")?.value?.trim() || "";
            const p2 = document.getElementById("swalConfirmPin")?.value?.trim() || "";
            if (!p1 || p1.length < 4 || p1.length > 6 || !/^\d{4,6}$/.test(p1)) {
                Swal.showValidationMessage("รหัส PIN ต้องเป็นตัวเลข 4 ถึง 6 หลักครับ");
                return false;
            }
            if (p1 !== p2) {
                Swal.showValidationMessage("รหัส PIN ทั้งสองช่องไม่ตรงกันครับ");
                return false;
            }
            return p1;
        }
    }).then(async (res) => {
        if (res.isConfirmed && res.value) {
            try {
                Swal.fire({
                    title: "กำลังบันทึกรหัส PIN...",
                    allowOutsideClick: false,
                    didOpen: () => Swal.showLoading()
                });
                const targetPhone = phone || currentUser.phone;
                const postRes = await fetch(`${API_BASE}/change-pin`, {
                    method: "POST",
                    headers: liffBearerHeaders(true),
                    body: JSON.stringify({
                        phone: targetPhone,
                        newPin: res.value
                    })
                });
                const json = await postRes.json();
                if (json.status === "success") {
                    if (json.customer) acceptMemberResult(json);
                    if (currentMember) currentMember.requireSetPin = false;
                    Swal.fire("ตั้งรหัส PIN สำเร็จ!", "ท่านสามารถใช้รหัส PIN นี้ในการเข้าสู่ระบบครั้งถัดไปได้ทันทีครับ", "success");
                } else {
                    Swal.fire("ไม่สามารถตั้งรหัส PIN ได้", json.message || "เกิดข้อผิดพลาด", "error")
                        .then(() => promptFirstTimePinSetup(targetPhone));
                }
            } catch (e) {
                Swal.fire("เกิดข้อผิดพลาด", "ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์ได้", "error");
            }
        }
    });
}

