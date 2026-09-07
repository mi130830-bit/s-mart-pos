/* ==========================================================================
   CONCAL V19 CALCULATOR & SMART BUNDLES ENGINE
   ========================================================================== */

let concalState = {
    summaryList: [],
    voids: { wall: [], paint: [] },
    lastCalculated: {}
};

// --- Modal Controls ---
function openConCalModal() {
    const modal = document.getElementById('concalModal');
    if (modal) {
        modal.classList.remove('hidden');
        document.body.style.overflow = 'hidden';
        switchConCalTab('ceiling');
    }
}

function closeConCalModal() {
    const modal = document.getElementById('concalModal');
    if (modal) {
        modal.classList.add('hidden');
        document.body.style.overflow = '';
    }
}

function openBundlesModal() {
    const modal = document.getElementById('bundlesModal');
    if (modal) {
        modal.classList.remove('hidden');
        document.body.style.overflow = 'hidden';
    }
}

function closeBundlesModal() {
    const modal = document.getElementById('bundlesModal');
    if (modal) {
        modal.classList.add('hidden');
        document.body.style.overflow = '';
    }
}

// --- Tab Switching ---
function switchConCalTab(tabId) {
    document.querySelectorAll('.concal-section').forEach(el => el.classList.remove('active'));
    const targetSection = document.getElementById(`concal-section-${tabId}`);
    if (targetSection) targetSection.classList.add('active');

    document.querySelectorAll('.concal-tab-btn').forEach(el => el.classList.remove('active'));
    const targetBtn = document.querySelector(`.concal-tab-btn[data-tab="${tabId}"]`);
    if (targetBtn) targetBtn.classList.add('active');

    if (tabId === 'summary') {
        renderBoqSummary();
    }
}

// --- Void (ช่องเปิด/ประตูหน้าต่าง) System ---
function addConcalVoid(section) {
    const w = parseFloat(document.getElementById(`cc-${section}-void-w`)?.value) || 0;
    const h = parseFloat(document.getElementById(`cc-${section}-void-h`)?.value) || 0;
    const q = parseFloat(document.getElementById(`cc-${section}-void-q`)?.value) || 0;

    if (w <= 0 || h <= 0 || q <= 0) {
        if (typeof Swal !== 'undefined') Swal.fire('ข้อมูลไม่ครบ', 'กรุณาระบุขนาดและจำนวนช่องเปิดครับ', 'warning');
        return;
    }

    concalState.voids[section].push({ id: Date.now(), w, h, q, area: w * h * q });
    document.getElementById(`cc-${section}-void-w`).value = '';
    document.getElementById(`cc-${section}-void-h`).value = '';
    document.getElementById(`cc-${section}-void-q`).value = '';
    renderConcalVoids(section);
}

function removeConcalVoid(section, id) {
    concalState.voids[section] = concalState.voids[section].filter(item => item.id !== id);
    renderConcalVoids(section);
}

function renderConcalVoids(section) {
    const listEl = document.getElementById(`cc-${section}-void-list`);
    const totalEl = document.getElementById(`cc-${section}-void-total`);
    if (!listEl || !totalEl) return;

    listEl.innerHTML = '';
    let total = 0;
    concalState.voids[section].forEach(i => {
        total += i.area;
        listEl.innerHTML += `
            <div style="display:flex;justify-content:space-between;align-items:center;background:#f8fafc;padding:6px 10px;border-radius:8px;margin-bottom:4px;font-size:12px;">
                <span>🚪 ${i.w}x${i.h} ม. (${i.q} ช่อง)</span>
                <div>
                    <span style="font-weight:700;color:#047857;margin-right:8px;">${i.area.toFixed(2)} ตร.ม.</span>
                    <button type="button" onclick="removeConcalVoid('${section}', ${i.id})" style="background:#fee2e2;color:#dc2626;border:none;border-radius:4px;cursor:pointer;padding:2px 6px;">✕</button>
                </div>
            </div>
        `;
    });
    totalEl.innerText = total.toFixed(2);
}

// --- 1. CEILING (V19) ---
function calcCeiling() {
    const w = parseFloat(document.getElementById('cc-ceil-w')?.value) || 0;
    const l = parseFloat(document.getElementById('cc-ceil-l')?.value) || 0;
    const type = document.getElementById('cc-ceil-type')?.value || 'smooth';
    const area = w * l;
    const perimeter = (w + l) * 2;

    if (area <= 0) {
        if (typeof Swal !== 'undefined') Swal.fire('ข้อมูลไม่ครบ', 'กรุณาระบุความกว้างและความยาวห้องครับ', 'warning');
        return;
    }

    document.getElementById('cc-res-ceil-area').innerText = area.toFixed(2) + ' ตร.ม.';
    let html = '';
    let items = [];

    if (type === 'smooth') {
        const boards = Math.ceil((area * 1.05) / 2.88);
        const wallAngle = Math.ceil((perimeter * 1.05) / 2.4);
        const totalLineMeters = (area / 1.0) + (area / 0.4);
        const cLineBars = Math.ceil((totalLineMeters * 1.1) / 4.0);
        const wireSets = Math.ceil(area * 0.7);

        html = `
            <div class="concal-res-item"><span class="name">แผ่นยิปซัม 9 มม. (1.2x2.4ม.)</span><span class="val">${boards} แผ่น</span></div>
            <div class="concal-res-item"><span class="name">โครง C-Line (4.0 ม.)</span><span class="val">${cLineBars} เส้น</span></div>
            <div class="concal-res-item"><span class="name">ฉากริมผนัง (2.4 ม.)</span><span class="val">${wallAngle} เส้น</span></div>
            <div class="concal-res-item"><span class="name">ชุดแขวนลวด</span><span class="val">${wireSets} ชุด</span></div>
        `;
        items.push({ category: 'ฝ้าเพดาน', item: 'แผ่นยิปซัม 9 มม.', qty: boards, unit: 'แผ่น' });
        items.push({ category: 'ฝ้าเพดาน', item: 'โครง C-Line (4.0ม.)', qty: cLineBars, unit: 'เส้น' });
        items.push({ category: 'ฝ้าเพดาน', item: 'ฉากริมผนัง (2.4ม.)', qty: wallAngle, unit: 'เส้น' });
        items.push({ category: 'ฝ้าเพดาน', item: 'ชุดแขวนลวดโครงฝ้า', qty: wireSets, unit: 'ชุด' });
    } else {
        const tiles = Math.ceil((area * 1.05) / 0.36);
        const wallAngle = Math.ceil((perimeter * 1.05) / 4.0);
        const totalMainMeters = area / 0.6;
        const mainTeeBars = Math.ceil((totalMainMeters * 1.05) / 4.0);
        const cross60 = Math.ceil((area / 0.36) * 1.05);

        html = `
            <div class="concal-res-item"><span class="name">แผ่นทีบาร์ 60x60 ซม.</span><span class="val">${tiles} แผ่น</span></div>
            <div class="concal-res-item"><span class="name">ทีเมน (4.0 ม.)</span><span class="val">${mainTeeBars} เส้น</span></div>
            <div class="concal-res-item"><span class="name">ทีซอย (0.6 ม.)</span><span class="val">${cross60} เส้น</span></div>
            <div class="concal-res-item"><span class="name">ฉากริม (4.0 ม.)</span><span class="val">${wallAngle} เส้น</span></div>
        `;
        items.push({ category: 'ฝ้าเพดาน', item: 'แผ่นทีบาร์ 60x60ซม.', qty: tiles, unit: 'แผ่น' });
        items.push({ category: 'ฝ้าเพดาน', item: 'ทีเมน (4.0ม.)', qty: mainTeeBars, unit: 'เส้น' });
        items.push({ category: 'ฝ้าเพดาน', item: 'ทีซอย (0.6ม.)', qty: cross60, unit: 'เส้น' });
        items.push({ category: 'ฝ้าเพดาน', item: 'ฉากริมทีบาร์ (4.0ม.)', qty: wallAngle, unit: 'เส้น' });
    }

    document.getElementById('cc-res-ceil-list').innerHTML = html;
    concalState.lastCalculated['ceiling'] = items;
    document.getElementById('cc-btn-add-ceil').style.display = 'block';
}

// --- 2. ROOF ---
function calcRoof() {
    const w = parseFloat(document.getElementById('cc-roof-w')?.value) || 0;
    const l = parseFloat(document.getElementById('cc-roof-l')?.value) || 0;
    const add = parseFloat(document.getElementById('cc-roof-add')?.value) || 0;
    const type = document.getElementById('cc-roof-type')?.value || 'metal';

    if (w <= 0 || l <= 0) {
        if (typeof Swal !== 'undefined') Swal.fire('ข้อมูลไม่ครบ', 'กรุณาระบุกว้างและยาวหลังคาครับ', 'warning');
        return;
    }

    const slopeLen = l + add;
    const area = w * slopeLen;
    document.getElementById('cc-res-roof-area').innerText = area.toFixed(2) + ' ตร.ม.';

    let spacing = (type === 'tile_cpac') ? 0.33 : 1.0;
    const purlinRow = Math.ceil(slopeLen / spacing) + 1;
    const purlinBar = Math.ceil((purlinRow * w * 1.1) / 6);
    const rafterRow = Math.ceil(w / 1.0) + 1;
    const rafterBar = Math.ceil((rafterRow * slopeLen * 1.1) / 6);
    const aseBar = Math.ceil((w * 2 * 1.1) / 6);

    let html = `
        <div class="concal-res-item"><span class="name">แปหลังคา (6 ม.)</span><span class="val">${purlinBar} เส้น</span></div>
        <div class="concal-res-item"><span class="name">จันทัน (6 ม.)</span><span class="val">${rafterBar} เส้น</span></div>
        <div class="concal-res-item"><span class="name">อะเส (6 ม.)</span><span class="val">${aseBar} เส้น</span></div>
    `;

    let items = [
        { category: 'โครงเหล็ก', item: 'แปหลังคากัลวาไนซ์ (6ม.)', qty: purlinBar, unit: 'เส้น' },
        { category: 'โครงเหล็ก', item: 'เหล็กกล่องจันทัน (6ม.)', qty: rafterBar, unit: 'เส้น' },
        { category: 'โครงเหล็ก', item: 'เหล็กกล่องอะเส (6ม.)', qty: aseBar, unit: 'เส้น' }
    ];

    if (type.includes('metal')) {
        const count = Math.ceil(w / 0.76);
        const screw = Math.ceil(area * 6);
        html += `
            <div class="concal-res-item"><span class="name">แผ่นเมทัลชีท (ยาว ${slopeLen.toFixed(2)} ม.)</span><span class="val">${count} แผ่น</span></div>
            <div class="concal-res-item"><span class="name">สกรูยิงแป</span><span class="val">${screw} ตัว</span></div>
        `;
        items.push({ category: 'หลังคา', item: `แผ่นเมทัลชีท ลอน760 ยาว ${slopeLen.toFixed(2)}ม.`, qty: count, unit: 'แผ่น' });
        items.push({ category: 'หลังคา', item: 'สกรูยิงแปเมทัลชีท', qty: screw, unit: 'ตัว' });
    } else {
        const count = Math.ceil(area * 11);
        const screw = Math.ceil(area * 2.5);
        html += `
            <div class="concal-res-item"><span class="name">กระเบื้องซีแพคโมเนีย</span><span class="val">${count} แผ่น</span></div>
            <div class="concal-res-item"><span class="name">อุปกรณ์ยึดกระเบื้อง</span><span class="val">${screw} ตัว</span></div>
        `;
        items.push({ category: 'หลังคา', item: 'กระเบื้องหลังคา', qty: count, unit: 'แผ่น' });
        items.push({ category: 'หลังคา', item: 'ตะปูเกลียวยึดกระเบื้อง', qty: screw, unit: 'ตัว' });
    }

    document.getElementById('cc-res-roof-list').innerHTML = html;
    concalState.lastCalculated['roof'] = items;
    document.getElementById('cc-btn-add-roof').style.display = 'block';
}

// --- 3. CONCRETE ---
function calcConcrete() {
    const w = parseFloat(document.getElementById('cc-conc-w')?.value) || 0;
    const l = parseFloat(document.getElementById('cc-conc-l')?.value) || 0;
    const h = parseFloat(document.getElementById('cc-conc-h')?.value) || 10;
    const waste = parseFloat(document.getElementById('cc-conc-waste')?.value) || 1.05;
    const type = document.getElementById('cc-conc-type')?.value || 'standard';
    const useMesh = document.getElementById('cc-conc-mesh')?.checked ?? true;

    if (w <= 0 || l <= 0) {
        if (typeof Swal !== 'undefined') Swal.fire('ข้อมูลไม่ครบ', 'กรุณาระบุกว้างและยาวพื้นที่เทคอนกรีตครับ', 'warning');
        return;
    }

    const baseVol = w * l * (h / 100);
    const vol = baseVol * waste;
    document.getElementById('cc-res-conc-vol').innerText = vol.toFixed(2) + ' คิว';

    let cem = (type === 'standard') ? Math.ceil(vol * 7) : Math.ceil(vol * 5.5);
    let sand = (type === 'standard') ? (vol * 0.5).toFixed(2) : (vol * 0.55).toFixed(2);
    let stone = (type === 'standard') ? (vol * 0.9).toFixed(2) : (vol * 0.95).toFixed(2);

    let html = `
        <div class="concal-res-item"><span class="name">ปูนซีเมนต์ผสม (ปูนแดง 50กก.)</span><span class="val">${cem} ถุง</span></div>
        <div class="concal-res-item"><span class="name">ทรายหยาบ</span><span class="val">${sand} คิว</span></div>
        <div class="concal-res-item"><span class="name">หิน 3/4</span><span class="val">${stone} คิว</span></div>
    `;

    let items = [
        { category: 'คอนกรีต', item: 'ปูนแดง 50 กก. (งานโครงสร้าง)', qty: cem, unit: 'ถุง' },
        { category: 'คอนกรีต', item: 'ทรายหยาบ', qty: parseFloat(sand), unit: 'คิว' },
        { category: 'คอนกรีต', item: 'หิน 3/4', qty: parseFloat(stone), unit: 'คิว' }
    ];

    if (useMesh) {
        const area = w * l;
        const rolls = Math.max(1, Math.ceil(area / 60));
        html += `<div class="concal-res-item"><span class="name">Wire Mesh (ลวดตะแกรงเหล็ก)</span><span class="val">${rolls} ม้วน</span></div>`;
        items.push({ category: 'คอนกรีต', item: 'Wire Mesh ตะแกรงเหล็ก', qty: rolls, unit: 'ม้วน' });
    }

    document.getElementById('cc-res-conc-list').innerHTML = html;
    concalState.lastCalculated['concrete'] = items;
    document.getElementById('cc-btn-add-conc').style.display = 'block';
}

// --- 4. WALL ---
function calcWall() {
    let totalArea = 0;
    for (let i = 1; i <= 4; i++) {
        const w = parseFloat(document.getElementById(`cc-wall-l-${i}`)?.value) || 0;
        const h = parseFloat(document.getElementById(`cc-wall-h-${i}`)?.value) || 0;
        totalArea += (w * h);
    }

    const voidArea = parseFloat(document.getElementById('cc-wall-void-total')?.innerText) || 0;
    const netArea = Math.max(0, totalArea - voidArea);

    if (netArea <= 0) {
        if (typeof Swal !== 'undefined') Swal.fire('ข้อมูลไม่ครบ', 'กรุณาระบุขนาดผนังครับ', 'warning');
        return;
    }

    document.getElementById('cc-res-wall-area').innerText = netArea.toFixed(2) + ' ตร.ม.';
    const type = document.getElementById('cc-wall-type')?.value || 'block';

    let brickFactor = (type === 'block') ? 13 : (type === 'red' ? 135 : 8.5);
    let mortarDiv = (type === 'red') ? 3 : (type === 'block' ? 12 : 16);
    let brickName = (type === 'block') ? 'อิฐบล็อก 7 ซม.' : (type === 'red' ? 'อิฐมอญแดง' : 'อิฐมวลเบา 7.5 ซม.');

    const brickCount = Math.ceil(netArea * brickFactor);
    const mortarBags = Math.ceil(netArea / mortarDiv);
    const plasterBags = Math.ceil((netArea * 2) / 2.0);

    let html = `
        <div class="concal-res-item"><span class="name">🧱 ${brickName}</span><span class="val">${brickCount.toLocaleString()} ก้อน</span></div>
        <div class="concal-res-item"><span class="name">ปูนก่อ (40 กก.)</span><span class="val">${mortarBags} ถุง</span></div>
        <div class="concal-res-item"><span class="name">ปูนฉาบ (40 กก.) ฉาบ 2 ด้าน</span><span class="val">${plasterBags} ถุง</span></div>
    `;

    let items = [
        { category: 'ผนัง', item: brickName, qty: brickCount, unit: 'ก้อน' },
        { category: 'ผนัง', item: 'ปูนก่อสำเร็จรูป 40 กก.', qty: mortarBags, unit: 'ถุง' },
        { category: 'ผนัง', item: 'ปูนฉาบสำเร็จรูป 40 กก.', qty: plasterBags, unit: 'ถุง' }
    ];

    document.getElementById('cc-res-wall-list').innerHTML = html;
    concalState.lastCalculated['wall'] = items;
    document.getElementById('cc-btn-add-wall').style.display = 'block';
}

// --- 5. PAINT ---
function calcPaint() {
    let totalArea = 0;
    for (let i = 1; i <= 4; i++) {
        const w = parseFloat(document.getElementById(`cc-paint-w-${i}`)?.value) || 0;
        const h = parseFloat(document.getElementById(`cc-paint-h-${i}`)?.value) || 0;
        totalArea += (w * h);
    }

    const voidArea = parseFloat(document.getElementById('cc-paint-void-total')?.innerText) || 0;
    const netArea = Math.max(0, totalArea - voidArea);

    if (netArea <= 0) {
        if (typeof Swal !== 'undefined') Swal.fire('ข้อมูลไม่ครบ', 'กรุณาระบุขนาดผนังสำหรับทาสีครับ', 'warning');
        return;
    }

    document.getElementById('cc-res-paint-area').innerText = netArea.toFixed(2) + ' ตร.ม.';
    const primerGallons = Math.ceil(netArea / 35);
    const topGallons = Math.ceil(netArea / 17);

    let html = `
        <div class="concal-res-item"><span class="name">สีรองพื้น (1 เที่ยว)</span><span class="val">${primerGallons} แกลลอน</span></div>
        <div class="concal-res-item"><span class="name">สีทับหน้า (2 เที่ยว)</span><span class="val">${topGallons} แกลลอน</span></div>
    `;

    let items = [
        { category: 'งานสี', item: 'สีรองพื้นปูนใหม่/เก่า (แกลลอน)', qty: primerGallons, unit: 'แกลลอน' },
        { category: 'งานสี', item: 'สีทับหน้าอะคริลิก (แกลลอน)', qty: topGallons, unit: 'แกลลอน' }
    ];

    document.getElementById('cc-res-paint-list').innerHTML = html;
    concalState.lastCalculated['paint'] = items;
    document.getElementById('cc-btn-add-paint').style.display = 'block';
}

// --- BOQ SUMMARY MANAGEMENT ---
function addSectionToBoq(section) {
    const items = concalState.lastCalculated[section];
    if (!items || items.length === 0) {
        if (typeof Swal !== 'undefined') Swal.fire('ยังไม่ได้คำนวณ', 'กรุณากดคำนวณก่อนเพิ่มเข้ารายการสรุปครับ', 'info');
        return;
    }

    items.forEach(newItem => {
        const existing = concalState.summaryList.find(i => i.item === newItem.item && i.category === newItem.category);
        if (existing) {
            existing.qty += newItem.qty;
        } else {
            concalState.summaryList.push({ ...newItem });
        }
    });

    if (typeof Swal !== 'undefined') {
        Swal.fire({
            title: '✅ บันทึกเข้าสรุปแล้ว',
            text: `เพิ่มวัสดุหมวด ${section} เข้าตารางสรุป BOQ เรียบร้อย`,
            icon: 'success',
            timer: 1400,
            showConfirmButton: false
        });
    }
}

function renderBoqSummary() {
    const tbody = document.getElementById('cc-summary-table-body');
    if (!tbody) return;

    if (concalState.summaryList.length === 0) {
        tbody.innerHTML = '<tr><td colspan="4" style="padding:24px;text-align:center;color:#94a3b8;">ยังไม่มีรายการวัสดุที่คำนวณ (เลือกหมวดด้านบน แล้วกดคำนวณและบันทึก)</td></tr>';
        return;
    }

    tbody.innerHTML = '';
    concalState.summaryList.forEach((item, idx) => {
        tbody.innerHTML += `
            <tr>
                <td><span class="boq-badge">${item.category}</span></td>
                <td><strong>${item.item}</strong></td>
                <td style="text-align:right;font-weight:700;color:#047857;">${item.qty}</td>
                <td style="text-align:right;color:#64748b;">${item.unit}</td>
            </tr>
        `;
    });
}

function clearBoqSummary() {
    if (concalState.summaryList.length === 0) return;
    if (confirm('ต้องการล้างรายการวัสดุทั้งหมดในสรุปใช่หรือไม่?')) {
        concalState.summaryList = [];
        renderBoqSummary();
    }
}

// --- 🛒 1-CLICK ADD ALL BOQ TO CART ---
function addAllBoqToCart() {
    if (concalState.summaryList.length === 0) {
        // If summary list is empty but user has a current calculation, auto-add it first
        const activeSection = document.querySelector('.concal-section.active')?.id?.replace('concal-section-', '');
        if (activeSection && concalState.lastCalculated[activeSection]) {
            addSectionToBoq(activeSection);
        } else {
            if (typeof Swal !== 'undefined') {
                Swal.fire('ยังไม่มีรายการ', 'กรุณากดคำนวณวัสดุอย่างน้อย 1 หมวดก่อนใส่ตะกร้าครับ', 'warning');
            }
            return;
        }
    }

    if (typeof invalidateCartRequest === 'function') invalidateCartRequest();

    let addedCount = 0;

    concalState.summaryList.forEach(boqItem => {
        // Match with store products by keyword if available
        let matched = null;
        if (typeof allProducts !== 'undefined' && Array.isArray(allProducts)) {
            const searchKeyword = boqItem.item.replace(/\(.*?\)/g, '').trim().split(' ')[0];
            matched = allProducts.find(p => p.name && p.name.includes(searchKeyword));
        }

        const cartKey = `boq_${Date.now()}_${Math.floor(Math.random() * 10000)}`;

        if (matched && typeof cart !== 'undefined') {
            if (cart[matched.id]) {
                cart[matched.id].quantity += boqItem.qty;
            } else {
                cart[matched.id] = {
                    id: matched.id,
                    name: matched.name,
                    price: Number(matched.retailPrice) || 0,
                    unit: matched.unit || boqItem.unit,
                    imageUrl: matched.imageUrl || '',
                    categoryName: matched.categoryName || boqItem.category,
                    quantity: boqItem.qty
                };
            }
            addedCount++;
        } else if (typeof cart !== 'undefined') {
            // Add as custom BOQ item
            cart[cartKey] = {
                id: 0,
                name: `[ประมาณการ ConCal] ${boqItem.item}`,
                price: 0,
                isPricePending: true,
                unit: boqItem.unit,
                categoryName: boqItem.category,
                quantity: boqItem.qty
            };
            addedCount++;
        }
    });

    if (typeof saveCartToStorage === 'function') saveCartToStorage();
    if (typeof updateCartUI === 'function') updateCartUI();

    closeConCalModal();

    if (typeof Swal !== 'undefined') {
        Swal.fire({
            title: '🎉 ใส่ตะกร้าสำเร็จ!',
            text: `เพิ่มวัสดุจากการคำนวณ ${concalState.summaryList.length} รายการลงในตะกร้าแล้ว`,
            icon: 'success',
            confirmButtonText: 'ดูตะกร้าสินค้า',
            confirmButtonColor: '#059669'
        }).then(() => {
            if (typeof openCartSheet === 'function') openCartSheet();
        });
    }
}

// --- 📦 SMART BUNDLES CONTROLLER ---
const SMART_BUNDLES = [
    {
        id: 'bundle_wall_10sqm',
        name: 'ชุดงานก่อผนัง 10 ตร.ม. (ไม่ลืมของชิ้นเล็ก)',
        emoji: '🧱',
        desc: 'ครบเซ็ตสำหรับงานก่อผนังอิฐบล็อก 10 ตร.ม. จบงานได้ทันที ไม่ต้องวิ่งซื้อเพิ่ม',
        items: [
            { name: 'อิฐบล็อก 7 ซม. (มาตรฐาน)', qty: 130, unit: 'ก้อน' },
            { name: 'ปูนก่อสำเร็จรูป (40 กก.)', qty: 2, unit: 'ถุง' },
            { name: 'ปูนฉาบสำเร็จรูป (40 กก.)', qty: 5, unit: 'ถุง' },
            { name: 'เหล็กหนวดกุ้ง / เสาเอ็น', qty: 4, unit: 'เส้น' },
            { name: 'เกรียงใบโพธิ์ช่างปูน 6 นิ้ว', qty: 1, unit: 'อัน' }
        ]
    },
    {
        id: 'bundle_ceiling_smooth_12sqm',
        name: 'ชุดฝ้าเพดานฉาบเรียบ 12 ตร.ม. (ห้อง 3x4 ม.)',
        emoji: '🏠',
        desc: 'ครบชุดทั้งแผ่นยิปซัม โครง C-Line ฉากริม สกรูยิงฝ้า และปูนฉาบรอยต่อ',
        items: [
            { name: 'แผ่นยิปซัม 9 มม. (1.2x2.4 ม.)', qty: 5, unit: 'แผ่น' },
            { name: 'โครงคร่าว C-Line ชุบสังกะสี (4 ม.)', qty: 9, unit: 'เส้น' },
            { name: 'ฉากริมผนังโครงฝ้า (2.4 ม.)', qty: 6, unit: 'เส้น' },
            { name: 'สกรูดำยิงยิปซัม 1 นิ้ว (กล่อง 500 ตัว)', qty: 1, unit: 'กล่อง' },
            { name: 'ปูนฉาบรอยต่อยิปซัม (25 กก.)', qty: 1, unit: 'ถุง' },
            { name: 'ผ้าเทปฉาบฝ้ายิปซัม (ม้วน)', qty: 1, unit: 'ม้วน' }
        ]
    },
    {
        id: 'bundle_concrete_slab_10sqm',
        name: 'ชุดเทพื้นคอนกรีต 10 ตร.ม. (หนา 10 ซม.)',
        emoji: '🏗️',
        desc: 'ปูนแดง ทราย หิน พร้อมตะแกรง Wire Mesh ครบชุดผสมเสร็จหรือผสมหน้างาน',
        items: [
            { name: 'ปูนซีเมนต์ปอร์ตแลนด์ ปูนแดง (50 กก.)', qty: 7, unit: 'ถุง' },
            { name: 'ทรายหยาบสำหรับงานโครงสร้าง', qty: 1, unit: 'คิว' },
            { name: 'หิน 3/4 งานคอนกรีต', qty: 1, unit: 'คิว' },
            { name: 'ตะแกรงเหล็ก Wire Mesh (2x30 ม.)', qty: 1, unit: 'ม้วน' },
            { name: 'น้ำยากันซึมคอนกรีต (แกลลอน)', qty: 1, unit: 'แกลลอน' }
        ]
    },
    {
        id: 'bundle_roof_leak_repair',
        name: 'ชุดเซ็ตซ่อมแซมรอยรั่วหลังคา & รอยต่อ',
        emoji: '🌧️',
        desc: 'แก้ปัญหาน้ำรั่วซึมรอยต่อหัวสกรู รางน้ำ และสันจระเข้',
        items: [
            { name: 'เทปบิวทิลกันรั่วซึมอะลูมิเนียม (10 ซม. x 3 ม.)', qty: 2, unit: 'ม้วน' },
            { name: 'โพลียูรีเทนซีลแลนท์ (PU Sealant หลอด)', qty: 2, unit: 'หลอด' },
            { name: 'ปืนยิงซิลิโคน/พียูแกนคู่', qty: 1, unit: 'อัน' },
            { name: 'อะครีลิกกันซึมดาดฟ้า/หลังคา (แกลลอน)', qty: 1, unit: 'แกลลอน' }
        ]
    }
];

function addBundleToCart(bundleId) {
    const bundle = SMART_BUNDLES.find(b => b.id === bundleId);
    if (!bundle) return;

    if (typeof invalidateCartRequest === 'function') invalidateCartRequest();

    bundle.items.forEach(item => {
        const cartKey = `bundle_${bundle.id}_${Date.now()}_${Math.floor(Math.random() * 1000)}`;
        if (typeof cart !== 'undefined') {
            cart[cartKey] = {
                id: 0,
                name: `[${bundle.emoji} ${bundle.name}] ${item.name}`,
                price: 0,
                isPricePending: true,
                unit: item.unit,
                categoryName: 'ชุดเซ็ตจบงาน',
                quantity: item.qty
            };
        }
    });

    if (typeof saveCartToStorage === 'function') saveCartToStorage();
    if (typeof updateCartUI === 'function') updateCartUI();

    closeBundlesModal();

    if (typeof Swal !== 'undefined') {
        Swal.fire({
            title: '🎉 เพิ่มชุดเซ็ตลงตะกร้าแล้ว!',
            html: `เพิ่ม <strong>${bundle.name}</strong> ครบทั้ง ${bundle.items.length} รายการลงตะกร้าแล้วครับ<br><small style="color:#64748b;">(ฝ่ายขายจะติดต่อยืนยันสเปกและราคาพิเศษชุดเซ็ตครับ)</small>`,
            icon: 'success',
            confirmButtonText: 'ดูตะกร้าสินค้า',
            confirmButtonColor: '#059669'
        }).then(() => {
            if (typeof openCartSheet === 'function') openCartSheet();
        });
    }
}
