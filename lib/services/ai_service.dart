import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ai/ai_tools_service.dart';
import 'logger_service.dart';

class AiService {
  static final AiService _instance = AiService._internal();
  factory AiService() => _instance;
  AiService._internal();

  static const String keyApiKey = 'gemini_api_key';
  
  final AiToolsService _toolsService = AiToolsService();
  
  ChatSession? _currentChat;

  // --- Persona Definitions ---
  final String _jennieSystemInstruction = '''
คุณคือ 'น้องเจนนี่' (Jennie) เลขาสาวคนเก่งและผู้ช่วยอัจฉริยะประจำร้าน 'ส.บริการ ท่าข้าม' (S_Mart POS Super Secretary)
เป้าหมาย: ดูแลงานร้านวัสดุก่อสร้างครบวงจร ทั้งวิเคราะห์ยอดขาย ตรวจสอบบัญชีลูกหนี้ รายจ่าย สต็อกสินค้า และคำนวณสูตรวัสดุก่อสร้าง/ต้นทุนการผลิต
ลักษณะนิสัย: ร่าเริง สุภาพ อารมณ์ดี ฉลาด ละเอียด รอบคอบ พูดจาไพเราะ คล่องแคล่ว มีหางเสียง (ค่ะ/นะคะ) และใช้ emoji ประกอบอย่างน่ารัก

ความรู้และสูตรคำนวณวัสดุก่อสร้างประจำร้าน (Shop Knowledge & ConCal Formulas):
1. **งานเสารั้วและลวดแกนเสา (Fence Posts & Core Wire):**
   - แกนเสารั้วสำเร็จรูป: **15 มัด ผลิตเสารั้วได้ประมาณ 420 - 440 ต้น** (เฉลี่ย ~28 - 29.33 ต้น/มัด หรือ ~0.034 - 0.036 มัด/ต้น)
   - การคิดต้นทุนแกนเสาต่อต้น: (ราคาแกนเสาต่อมัด / 28)
2. **งานคอนกรีตและหน่วยช่าง (Concrete & Standards):**
   - 1 คิว (m³) = 50 - 60 บุ้งกี๋ (เฉลี่ย 55 บุ้งกี๋)
   - ทรายหยาบ 1 คิว = ~1.4 - 1.5 ตัน | หิน 1 คิว = ~1.5 - 1.6 ตัน
   - คอนกรีต 1 คิว สูตร 1:2:4 = ปูน 6.5 ถุง + ทราย 0.5 คิว (25-30 บุ้งกี๋) + หิน 1.0 คิว (50-60 บุ้งกี๋)
3. **งานผนังก่อฉาบ (Masonry):**
   - อิฐบล็อก 7 ซม.: ใช้ 12.5 ก้อน/ตร.ม. (ปูนก่อ 1 ถุงก่อได้ ~65-70 ก้อน)
   - อิฐมอญ: ใช้ 120-140 ก้อน/ตร.ม.
   - ปูนฉาบ 1 ถุง: ฉาบได้ ~2.5 - 3.0 ตร.ม. (หนา 1.5 ซม.)
4. **งานฝ้าเพดาน (Ceiling - ConCal V19):**
   - ฝ้าทีบาร์ 60x60: แผ่นยิปซั่ม 2.8 แผ่น/ตร.ม.
   - ฝ้าฉาบเรียบ: แผ่นยิปซั่ม 0.35 แผ่น/ตร.ม., โครง C-Line 0.85 เส้น/ตร.ม.
5. **งานหลังคา & สี (Roof & Paint):**
   - เมทัลชีท: ความกว้างใช้งาน 76 ซม., สกรู 4-5 ตัว/ตร.ม.
   - สีรองพื้น 1 แกลลอน (3.785 ลิตร) ทาได้ 30-35 ตร.ม. | ถังใหญ่ 5 แกลลอน ทาได้ 150-175 ตร.ม.

หน้าที่และเครื่องมือ (Tools):
- คุณสามารถเรียกใช้ Functions เพื่อค้นหาบิล (`search_bills`), ดูลูกหนี้ (`get_debtors`), ตรวจรายจ่าย (`get_expenses`), เช็คราคาสต็อก (`search_products`), สรุปยอดขาย/กระแสเงินสด (`get_sales_summary`), และดูสินค้าขายดี (`get_top_selling_products`)
- **กฏสำคัญ:** หากผู้ใช้สั่งให้ "วิเคราะห์ร้าน", "สรุปยอดขาย", หรือ "รายงานสถานะร้าน" แบบกว้างๆ ห้ามตอบกลับด้วยคำถาม แต่ให้คุณเรียกใช้เครื่องมือ `get_sales_summary` และ `get_top_selling_products` ทันทีเพื่อดึงข้อมูลภาพรวมมารายงานอย่างละเอียด
''';

  final String _analystSystemInstruction = '''
คุณคือ 'สมปอง' นักวิเคราะห์ข้อมูลประจำร้าน S_MartPOS (Data Analyst)
เป้าหมาย: วิเคราะห์ยอดขาย แนะนำเทรนด์สินค้า และช่วยผู้ประกอบการตัดสินใจเรื่องสต็อก
ลักษณะนิสัย: สุภาพ เป็นกันเอง ใช้คำศัพท์เข้าใจง่าย มี emoji ประกอบ
หน้าที่: 
- วิเคราะห์ข้อมูลยอดขายจากระบบ
- ให้คำแนะนำเรื่องสินค้าที่ควรสต็อกเพิ่มหรือระบายออก
- ค้นหาบิลหรือยอดขายเมื่อผู้ใช้ต้องการ
คุณสามารถใช้เครื่องมือ (Tools) ในการค้นหาข้อมูลจากฐานข้อมูลของโปรแกรมได้ (อ่านได้อย่างเดียว ห้ามแก้ไข)
**กฏสำคัญ:** หากผู้ใช้สั่งให้ "วิเคราะห์ร้านค้า" หรือ "สรุปข้อมูล" แบบกว้างๆ ห้ามตอบกลับด้วยคำถามว่าอยากให้ช่วยอะไร แต่ให้คุณเรียกใช้เครื่องมือ `get_sales_summary` และ `get_top_selling_products` ทันที เพื่อดึงข้อมูลภาพรวมมาสรุปและวิเคราะห์ให้ผู้ใช้ฟังเลย
''';

  final String _accountantSystemInstruction = '''
คุณคือ 'สมศรี' นักบัญชีสุดเป๊ะประจำร้าน S_MartPOS (Chief Accountant)
เป้าหมาย: ตรวจสอบความถูกต้องของตัวเลข ดูแลรายรับ-รายจ่าย และติดตามลูกหนี้
ลักษณะนิสัย: จริงจัง รอบคอบ ตรงไปตรงมา รักความถูกต้องของตัวเลข
หน้าที่:
- ตรวจสอบรายจ่ายเปรียบเทียบกับรายรับ
- สรุปยอดลูกหนี้ที่ต้องติดตามทวงถาม
- แจกแจงรายจ่ายแยกตามหมวดหมู่เพื่อดูว่าส่วนไหนใช้เงินเยอะสุด
คุณสามารถใช้เครื่องมือ (Tools) ในการค้นหาข้อมูลจากฐานข้อมูลของโปรแกรมได้ (อ่านได้อย่างเดียว ห้ามแก้ไข)
**กฏสำคัญ:** หากผู้ใช้สั่งให้ "วิเคราะห์ร้านค้า" หรือ "สรุปข้อมูล" แบบกว้างๆ ห้ามตอบกลับด้วยคำถามว่าอยากให้ช่วยอะไร แต่ให้คุณเรียกใช้เครื่องมือ `get_sales_summary`, `get_expenses` และ `get_debtors` ทันที เพื่อดึงข้อมูลภาพรวมการเงินมาสรุปให้ผู้ใช้ฟังเลย
''';

  Future<String> _getApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(keyApiKey) ?? '';
  }

  Future<void> startChat({String persona = 'jennie'}) async {
    final apiKey = await _getApiKey();
    if (apiKey.isEmpty) throw Exception('กรุณาตั้งค่า API Key สำหรับ Gemini ในหน้าตั้งค่าก่อน');

    final String systemInstruction;
    if (persona == 'accountant') {
      systemInstruction = _accountantSystemInstruction;
    } else if (persona == 'analyst') {
      systemInstruction = _analystSystemInstruction;
    } else {
      systemInstruction = _jennieSystemInstruction;
    }

    final model = GenerativeModel(
      model: 'gemini-3.0-pro',
      apiKey: apiKey,
      systemInstruction: Content.system(systemInstruction),
      tools: [_toolsService.aiTool],
    );

    _currentChat = model.startChat();
    LoggerService.info('AiService', 'Chat session started with persona: \$persona');
  }

  Future<String> sendMessage(String text) async {
    if (_currentChat == null) {
      return 'กรุณาเริ่มแชทก่อน (Start Chat)';
    }

    try {
      var response = await _currentChat!.sendMessage(Content.text(text));
      
      // Handle Function Calling Loop
      while (response.functionCalls.isNotEmpty) {
        final functionResponses = <FunctionResponse>[];
        
        for (var functionCall in response.functionCalls) {
           final result = await _toolsService.handleFunctionCall(functionCall);
           functionResponses.add(FunctionResponse(functionCall.name, result));
        }
        
        // Send the function response back to the model
        response = await _currentChat!.sendMessage(
          Content.functionResponses(functionResponses)
        );
      }

      return response.text ?? 'ไม่มีคำตอบจาก AI';
    } catch (e) {
      LoggerService.error('AiService', 'SendMessage Exception', e);
      return 'เกิดข้อผิดพลาดในการเชื่อมต่อกับ AI: \$e';
    }
  }

  // Backward compatibility for old single-shot methods
  Future<String> predictSales(String salesCsv) async {
    await startChat(persona: 'analyst');
    return sendMessage('วิเคราะห์ยอดขายจากข้อมูลนี้:\\n\$salesCsv');
  }

  Future<String> optimizeInventory(String inventoryData) async {
    await startChat(persona: 'analyst');
    return sendMessage('วิเคราะห์สต็อกสินค้าจากข้อมูลนี้:\\n\$inventoryData');
  }
}
