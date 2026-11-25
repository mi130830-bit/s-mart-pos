part of 'tax_document_hub_screen.dart';

extension _TaxHubPlanSection on _TaxDocumentHubScreenState {
  // ══════════════════════════════════════════════════════════════════════════
  // 🛡️ Header Banner: เกราะป้องกันภาษี 3 ประสาน
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildHeaderBanner(String periodTitle) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF334155)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.shield_outlined,
                color: Color(0xFF38BDF8), size: 30),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Text(
                      '🛡️ เกราะป้องกันภาษี 3 ประสาน (ประมวลรัษฎากร ม.65 ตรี (18))',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    SizedBox(width: 8),
                    Chip(
                      label: Text('คุณแอริค CFO Co-Pilot',
                          style: TextStyle(color: Colors.white, fontSize: 10)),
                      backgroundColor: Color(0xFF0284C7),
                      padding: EdgeInsets.zero,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'สรรพากรมีอำนาจตัดรายจ่ายที่ไม่สามารถพิสูจน์ผู้รับเงินได้ทิ้งทันที '
                  'ร้าน ส.บริการ ท่าข้าม จำกัด ใช้ชุดหลักฐาน 3 ประสาน: '
                  '1) สัญญา + ใบสำคัญรับเงิน/หัก 50 ทวิ  '
                  '2) สำเนาบัตร ปชช. เซ็นรับรอง  '
                  '3) สลิปโอนเงินธนาคารที่ชื่อผู้รับตรงกัน 100%',
                  style: TextStyle(
                      color: Color(0xFF94A3B8), fontSize: 13, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 🏢 1. การ์ดใหญ่: แผนจัดสรรค่าใช้จ่าย 3 หมวด (ค่าเช่า / ที่ปรึกษา / เงินเดือน)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildCategorizedExpenseSection(String periodTitle) {
    final rentItems =
        _expenseItems.where((i) => i.category == 'RENT').toList();
    final consultItems =
        _expenseItems.where((i) => i.category == 'CONSULTING').toList();
    final salaryItems =
        _expenseItems.where((i) => i.category == 'SALARY').toList();

    final totalGross =
        _expenseItems.fold(0.0, (s, i) => s + i.grossAmount);
    final totalWht = _expenseItems.fold(0.0, (s, i) => s + i.whtAmount);
    final totalNet = _expenseItems.fold(0.0, (s, i) => s + i.netAmount);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Grand Total Planning Summary Bar ──
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.indigo.shade50,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.indigo.shade200),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.account_tree_outlined,
                          color: Colors.indigo, size: 22),
                      const SizedBox(width: 8),
                      Text(
                        '1. แผนจัดสรรค่าใช้จ่ายและภาษี 3 หมวด (รอบ: $periodTitle)',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: Colors.indigo),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _expenseItems.any((i) => i.whtPending)
                      ? 'ยอดตามแผน ฿${_f(totalGross)} | ภาษีและสุทธิรวมรอคำนวณครบทุกคน'
                      : 'ยอดตามแผน: ฿${_f(totalGross)} | ภาษีตามแผน: ฿${_f(totalWht)} | สุทธิตามแผน: ฿${_f(totalNet)}',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Colors.indigo.shade900),
                  ),
                ],
              ),
              ElevatedButton.icon(
                icon: const Icon(Icons.print, size: 18),
                label: Text(_creatingAccountingPack ? 'กำลังดึงข้อมูลบัญชี...' : 'ดูเอกสาร / ส่งชุดข้อมูลบัญชี'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.indigo.shade700,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: _creatingAccountingPack || !_expensePlanLoaded ? null : _printMasterFamilyPack,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        OutlinedButton.icon(
          onPressed: !_expensePlanLoaded ? null : () => _previewExpensePlan(_expenseItems, 'Excel เงินเดือนและค่าเช่า'),
          icon: const Icon(Icons.table_chart), label: const Text('ดึง Excel เงินเดือนและค่าเช่า (ไม่ต้องโหลดรายงานอื่น)')),
        const SizedBox(height: 12),
        // 🏢 หมวดที่ 1: ค่าเช่าทรัพย์สิน (ม.40(5) — WHT 5%)
        const Text('แผนหน้า 4-5: รวมรายการ 187,500 บาท/เดือน (หัวสไลด์ 184,500 บาทต่าง 3,000 บาท) • ข้อมูลนี้ยังไม่ใช่หลักฐานการจ่าย'),
        const SizedBox(height: 12),
        _buildCategoryCard(
          categoryKey: 'RENT',
          title: '🏢 หมวดที่ 1: ค่าเช่าทรัพย์สิน (มาตรา 40(5) — หัก ณ ที่จ่าย 5%)',
          ericAdvice:
              'คุณแอริค: "ค่าเช่าที่ดิน โกดัง รถบรรทุก เครื่องจักร หักภาษี 5% (ยื่น ภ.ง.ด.3) '
              'ผู้ให้เช่าหักค่าใช้จ่ายเหมาปลายปีได้ 15-30% ได้เปรียบภาษีบุคคลธรรมดามากที่สุดครับ"',
          accentColor: Colors.blue.shade700,
          lightColor: Colors.blue.shade50,
          items: rentItems,
          defaultWhtRate: 0.05,
        ),
        const SizedBox(height: 18),

        // 📑 หมวดที่ 2: ค่าที่ปรึกษา / ค่าบริการ (ม.40(2) — WHT 3%)
        _buildCategoryCard(
          categoryKey: 'CONSULTING',
          title: '📑 หมวดที่ 2: ค่าที่ปรึกษา / ค่าบริการ (รอจำแนกประเภทเงินได้)',
          ericAdvice:
              'ให้บัญชีตรวจลักษณะงานและสถานะผู้รับก่อนเลือกประเภทเงินได้ อัตราหัก และแบบยื่น ไม่ใช้ 3% กับค่าที่ปรึกษาทุกกรณี',
          accentColor: Colors.teal.shade700,
          lightColor: Colors.teal.shade50,
          items: consultItems,
          defaultWhtRate: 0.03,
        ),
        const SizedBox(height: 18),

        // 👔 หมวดที่ 3: เงินเดือนกรรมการและพนักงาน (ม.40(1) — ภ.ง.ด.1 / ปกส.)
        _buildCategoryCard(
          categoryKey: 'COMPENSATION',
          title: 'ค่าตอบแทนกรรมการผู้ก่อตั้งตามแผนหน้า 4',
          ericAdvice: 'คุณพ่อ 20,000 บาท และคุณแม่ 25,000 บาท/เดือน • ให้บัญชียืนยันประเภทเงินได้และภาษีก่อนจ่าย',
          accentColor: Colors.brown.shade700,
          lightColor: Colors.brown.shade50,
          items: _expenseItems.where((i) => i.category == 'COMPENSATION').toList(),
          defaultWhtRate: 0,
        ),
        const SizedBox(height: 18),
        _buildCategoryCard(
          categoryKey: 'SALARY',
          title: '👔 หมวดที่ 3: เงินเดือนกรรมการบริหาร (มาตรา 40(1) — ยื่น ภ.ง.ด.1 / ไม่หัก ปกส.)',
          ericAdvice:
              'คุณแอริค: "กรรมการบริหาร (แม้ไม่เป็นผู้ลงนาม) ไม่มีสถานะลูกจ้าง จึงไม่ต้องขึ้นทะเบียนและไม่ต้องหักประกันสังคม (ปกส. = 0 บาท) ครับ '
              'ยื่นเฉพาะ ภ.ง.ด.1 รายเดือน (หักเหมา 50% ไม่เกิน 100,000 + ส่วนตัว 60,000 — '
              '5,000 และ 25,000 บ. ไม่ถึงเกณฑ์เสียภาษี หัก 0 บ. ส่วน 40,000 บ. หัก ภ.ง.ด.1 เดือนละ 791.67 บ.)"',
          accentColor: Colors.deepPurple.shade700,
          lightColor: Colors.deepPurple.shade50,
          items: salaryItems,
          defaultWhtRate: 0.0,
        ),
      ],
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📦 วิดเจ็ตการ์ดประจำแต่ละหมวด
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildCategoryCard({
    required String categoryKey,
    required String title,
    required String ericAdvice,
    required Color accentColor,
    required Color lightColor,
    required List<TaxExpenseItem> items,
    required double defaultWhtRate,
  }) {
    final subGross = items.fold(0.0, (s, i) => s + i.grossAmount);
    final subWht = items.fold(0.0, (s, i) => s + i.whtAmount);
    final subNet = items.fold(0.0, (s, i) => s + i.netAmount);

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header หมวด
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: accentColor),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        ericAdvice,
                        style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade700,
                            height: 1.3),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('เพิ่มรายการ'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accentColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () => _showAddEditExpenseDialog(
                    category: categoryKey,
                    defaultWhtRate: defaultWhtRate,
                  ),
                ),
              ],
            ),
            const Divider(height: 20),

            // รายการในหมวด
            if (items.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'ยังไม่มีรายการในหมวดนี้ (คลิกปุ่ม "เพิ่มรายการ" ด้านบนเพื่อระบุ)',
                    style: TextStyle(
                        color: Colors.grey.shade500, fontSize: 13),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: items.length,
                separatorBuilder: (_, __) => const Divider(height: 16),
                itemBuilder: (context, idx) {
                  final item = items[idx];
                  return Row(
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: lightColor,
                        child: Text('${idx + 1}',
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: accentColor)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.payeeName,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                            if (item.payeeRole.isNotEmpty)
                              Text(item.payeeRole,
                                  style: TextStyle(
                                      color: Colors.grey.shade600,
                                      fontSize: 11.5)),
                            Text(
                              item.description,
                              style: TextStyle(
                                  color: accentColor,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'ยอดจ่าย: ฿${_f(item.grossAmount)}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            Text(
                              item.whtPending
                                  ? 'ภาษีและยอดสุทธิ: รอคำนวณ'
                                  : item.fixedWhtAmount != null
                                      ? 'ภาษี ภ.ง.ด.1: ฿${_f(item.whtAmount)} (ปกส. ฿0) | สุทธิ: ฿${_f(item.netAmount)}'
                                      : 'ภาษีตามแผน ${(item.whtRate * 100).toStringAsFixed(0)}%: ฿${_f(item.whtAmount)} | สุทธิ: ฿${_f(item.netAmount)}',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: item.whtAmount > 0
                                      ? Colors.orange.shade800
                                      : Colors.grey.shade600,
                                  fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Action buttons
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        color: Colors.blueGrey,
                        tooltip: 'แก้ไขรายละเอียด',
                        onPressed: () => _showAddEditExpenseDialog(
                          category: categoryKey,
                          existingItem: item,
                          defaultWhtRate: defaultWhtRate,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.print_outlined, size: 18),
                        color: Colors.indigo,
                        tooltip: 'ดูเอกสารทั้งหมดของผู้รับเงินคนนี้',
                        onPressed: () => _printSingleExpenseVoucher(item),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18),
                        color: Colors.red.shade400,
                        tooltip: 'ลบรายการ',
                        onPressed: () => _deleteExpenseItem(item),
                      ),
                    ],
                  );
                },
              ),

            // Subtotal Bar ประจำหมวด
            if (items.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: lightColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'รวมหมวดนี้ (${items.length} รายการ):',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                          color: accentColor),
                    ),
                    Text(
                      items.any((i) => i.whtPending)
                        ? 'ยอดตามแผน ฿${_f(subGross)} | ภาษีและสุทธิรอคำนวณ'
                        : 'ยอดตามแผน ฿${_f(subGross)} | ภาษี ฿${_f(subWht)} | สุทธิ ฿${_f(subNet)}',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                          color: accentColor),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📝 Dialog เพิ่ม / แก้ไขรายการค่าใช้จ่าย (พร้อม Auto-Fill กันลืม)
  // ══════════════════════════════════════════════════════════════════════════
}
