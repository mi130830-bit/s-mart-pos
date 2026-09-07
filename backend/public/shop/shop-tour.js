/**
 * SmartPOS Web Storefront: Spotlight Onboarding Tour
 * Guided walkthrough for first-time visitors with skip button and memory persistence.
 */

(function () {
    'use strict';

    const STORAGE_KEY = 'smartpos_shop_tour_seen';

    const TOUR_STEPS = [
        {
            target: '#userBadge',
            title: '👤 สมาชิก & สะสมแต้ม',
            desc: 'เข้าสู่ระบบด้วย LINE เพื่อสะสมแต้มทุกยอดซื้อ พร้อมรับสิทธิพิเศษและคูปองส่วนลดมากมายครับ',
            preferredPlacement: 'bottom'
        },
        {
            target: '#searchInput',
            title: '🔍 ค้นหาสินค้าด่วน',
            desc: 'พิมพ์ชื่อสินค้าที่ต้องการได้ทันที เช่น ปูน, สี, ท่อ PVC, ทราย หรือสายไฟ ระบบจะคัดกรองให้อย่างรวดเร็วครับ',
            preferredPlacement: 'bottom'
        },
        {
            target: '#categoryList',
            title: '🏷️ หมวดหมู่สินค้า',
            desc: 'แตะเลือกหมวดหมู่งานช่าง เช่น งานโครงสร้าง, งานสี, ระบบประปา หรือไฟฟ้า เพื่อดูรายการเฉพาะกลุ่ม',
            preferredPlacement: 'bottom'
        },
        {
            target: '.product-card, #productGrid .product-card, #productGrid > div:not(.skeleton-card), #productGrid',
            title: '🛒 สั่งซื้อง่าย & จัดส่งพร้อม GPS',
            desc: 'เลือกดูสินค้า แตะปุ่ม "+" เพื่อหยิบใส่ตะกร้า พร้อมสั่งส่งถึงหน้างานและปักหมุด GPS นำทางให้รถไปส่งถึงที่ได้ทันทีครับ!',
            preferredPlacement: 'top'
        }
    ];

    let currentStepIndex = 0;
    let tourOverlay = null;
    let tourSpotlight = null;
    let tourPopover = null;
    let isTourActive = false;
    let animFrameId = null;

    function createTourElements() {
        if (document.getElementById('tourOverlay')) return;

        // 1. Overlay container
        tourOverlay = document.createElement('div');
        tourOverlay.id = 'tourOverlay';
        tourOverlay.addEventListener('click', function (e) {
            // Click outside popover skips the tour
            if (tourPopover && !tourPopover.contains(e.target)) {
                endTour(true);
            }
        });

        // 2. Spotlight box
        tourSpotlight = document.createElement('div');
        tourSpotlight.id = 'tourSpotlight';
        tourOverlay.appendChild(tourSpotlight);

        // 3. Popover Card
        tourPopover = document.createElement('div');
        tourPopover.id = 'tourPopover';
        tourPopover.innerHTML = `
            <div class="tour-header">
                <span id="tourStepBadge" class="tour-step-badge">ขั้นตอน 1/4</span>
                <button type="button" class="tour-skip-btn" id="tourSkipBtn">✕ ข้ามคำแนะนำ</button>
            </div>
            <div id="tourTitle" class="tour-title"></div>
            <div id="tourDesc" class="tour-desc"></div>
            <div class="tour-footer">
                <div id="tourDots" class="tour-dots"></div>
                <div class="tour-actions">
                    <button type="button" class="tour-btn tour-btn-prev" id="tourPrevBtn">ย้อนกลับ</button>
                    <button type="button" class="tour-btn tour-btn-next" id="tourNextBtn">ถัดไป ➔</button>
                </div>
            </div>
            <div id="tourArrow" class="tour-arrow"></div>
        `;

        tourOverlay.appendChild(tourPopover);
        document.body.appendChild(tourOverlay);

        // Bind events
        document.getElementById('tourSkipBtn').addEventListener('click', function (e) {
            e.stopPropagation();
            endTour(true);
        });

        document.getElementById('tourPrevBtn').addEventListener('click', function (e) {
            e.stopPropagation();
            if (currentStepIndex > 0) {
                renderStep(currentStepIndex - 1);
            }
        });

        document.getElementById('tourNextBtn').addEventListener('click', function (e) {
            e.stopPropagation();
            if (currentStepIndex < TOUR_STEPS.length - 1) {
                renderStep(currentStepIndex + 1);
            } else {
                endTour(true);
            }
        });

        window.addEventListener('resize', function () {
            if (isTourActive) {
                positionSpotlightAndPopover(TOUR_STEPS[currentStepIndex]);
            }
        });

        window.addEventListener('scroll', function () {
            if (isTourActive) {
                positionSpotlightAndPopover(TOUR_STEPS[currentStepIndex]);
            }
        }, { passive: true });
    }

    function findTargetElement(selector) {
        if (!selector) return null;
        const selectors = selector.split(',').map(s => s.trim());
        for (const s of selectors) {
            try {
                const el = document.querySelector(s);
                if (el) {
                    const rect = el.getBoundingClientRect();
                    if (el.offsetParent !== null || rect.width > 0 || rect.height > 0) {
                        return el;
                    }
                }
            } catch (_) {}
        }
        return null;
    }

    function positionSpotlightAndPopover(step) {
        if (!tourSpotlight || !tourPopover) return;
        const targetEl = findTargetElement(step.target);
        if (!targetEl) return;

        const rect = targetEl.getBoundingClientRect();
        const padding = 8;
        const popoverPadding = 12;

        // Position Spotlight (clamped to screen boundaries)
        const sTop = Math.max(0, rect.top - padding);
        const sLeft = Math.max(0, rect.left - padding);
        const sWidth = Math.min(window.innerWidth - sLeft, rect.width + (padding * 2));
        const sHeight = Math.min(window.innerHeight - sTop, rect.height + (padding * 2));

        tourSpotlight.style.top = sTop + 'px';
        tourSpotlight.style.left = sLeft + 'px';
        tourSpotlight.style.width = sWidth + 'px';
        tourSpotlight.style.height = sHeight + 'px';

        // Position Popover
        const popoverWidth = Math.min(320, window.innerWidth - 32);
        const popoverHeight = tourPopover.offsetHeight || 190;
        const arrow = document.getElementById('tourArrow');

        let pTop = 0;
        let pLeft = Math.max(16, Math.min(window.innerWidth - popoverWidth - 16, rect.left + (rect.width / 2) - (popoverWidth / 2)));

        // Determine top or bottom placement
        const spaceBelow = window.innerHeight - (rect.bottom + padding);
        const spaceAbove = rect.top - padding;

        let placement = step.preferredPlacement || 'bottom';
        if (spaceBelow < popoverHeight + 16 && spaceAbove < popoverHeight + 16) {
            placement = spaceBelow > spaceAbove ? 'bottom' : 'top';
        } else if (placement === 'bottom' && spaceBelow < popoverHeight + 16) {
            placement = 'top';
        } else if (placement === 'top' && spaceAbove < popoverHeight + 16) {
            placement = 'bottom';
        }

        if (placement === 'bottom') {
            pTop = rect.bottom + padding + popoverPadding;
            arrow.className = 'tour-arrow top';
        } else {
            pTop = rect.top - padding - popoverHeight - popoverPadding;
            arrow.className = 'tour-arrow bottom';
        }

        // CRITICAL CLAMP: Never allow popover to bleed off-screen vertically!
        const minPTop = 16;
        const maxPTop = Math.max(16, window.innerHeight - popoverHeight - 16);
        pTop = Math.max(minPTop, Math.min(maxPTop, pTop));

        // Adjust arrow position to point accurately at target center
        const targetCenterX = rect.left + (rect.width / 2);
        const arrowX = Math.max(16, Math.min(popoverWidth - 24, targetCenterX - pLeft));
        arrow.style.left = arrowX + 'px';

        tourPopover.style.top = pTop + 'px';
        tourPopover.style.left = pLeft + 'px';
        tourPopover.style.width = popoverWidth + 'px';
    }

    function renderStep(index) {
        currentStepIndex = index;
        const step = TOUR_STEPS[index];
        let targetEl = findTargetElement(step.target);

        // If target element is not ready yet (e.g. products loading), retry shortly
        if (!targetEl && index === 3) {
            setTimeout(() => {
                if (isTourActive && currentStepIndex === index) {
                    renderStep(index);
                }
            }, 300);
            return;
        }

        if (!targetEl) {
            // Target truly not found, proceed to next or finish
            if (index < TOUR_STEPS.length - 1) {
                renderStep(index + 1);
            } else {
                endTour(true);
            }
            return;
        }

        // Update Text
        document.getElementById('tourStepBadge').textContent = `ขั้นตอน ${index + 1}/${TOUR_STEPS.length}`;
        document.getElementById('tourTitle').textContent = step.title;
        document.getElementById('tourDesc').textContent = step.desc;

        // Update Dots
        const dotsContainer = document.getElementById('tourDots');
        dotsContainer.innerHTML = '';
        TOUR_STEPS.forEach((_, i) => {
            const dot = document.createElement('div');
            dot.className = `tour-dot ${i === index ? 'active' : ''}`;
            dotsContainer.appendChild(dot);
        });

        // Update Buttons
        const prevBtn = document.getElementById('tourPrevBtn');
        const nextBtn = document.getElementById('tourNextBtn');

        if (index === 0) {
            prevBtn.style.display = 'none';
        } else {
            prevBtn.style.display = 'inline-block';
        }

        if (index === TOUR_STEPS.length - 1) {
            nextBtn.textContent = '🎉 เริ่มช้อปเลย!';
            nextBtn.className = 'tour-btn tour-btn-finish';
        } else {
            nextBtn.textContent = 'ถัดไป ➔';
            nextBtn.className = 'tour-btn tour-btn-next';
        }

        // Smooth scroll target element into comfortable view
        targetEl.scrollIntoView({ behavior: 'smooth', block: 'center' });

        // Cancel previous animation tracking if any
        if (animFrameId) cancelAnimationFrame(animFrameId);

        // Continuous smooth tracking during scroll
        const startTime = Date.now();
        function trackMovement() {
            if (!isTourActive) return;
            positionSpotlightAndPopover(step);
            if (Date.now() - startTime < 800) {
                animFrameId = requestAnimationFrame(trackMovement);
            }
        }
        trackMovement();
    }

    function startTour(force = false) {
        if (!force && localStorage.getItem(STORAGE_KEY)) {
            return; // Already seen
        }

        createTourElements();
        isTourActive = true;
        currentStepIndex = 0;
        tourOverlay.classList.add('active');
        renderStep(0);
    }

    function endTour(markSeen = true) {
        isTourActive = false;
        if (animFrameId) cancelAnimationFrame(animFrameId);
        if (tourOverlay) {
            tourOverlay.classList.remove('active');
        }
        if (markSeen) {
            try {
                localStorage.setItem(STORAGE_KEY, 'true');
            } catch (_) {}
        }
    }

    // Expose globally
    window.startShopTour = function (force = true) {
        startTour(force);
    };

    // Auto-start for first-time visitors after page is ready
    window.addEventListener('load', function () {
        setTimeout(function () {
            startTour(false);
        }, 800);
    });

})();
