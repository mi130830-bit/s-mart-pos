import importlib
import ast
import logging
import os
from pathlib import Path
import sqlite3
import sys
import tempfile
import types
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[1] / 'runtime'
for name in ['ai_engine', 'sql_engine']:
    module = types.ModuleType(name)
    module.__path__ = [str(ROOT / name)]
    sys.modules[name] = module
core = types.ModuleType('core.config')
core.logger = logging.getLogger('test')
core.get_db_connection = Mock(return_value=None)
core.load_shop_knowledge = lambda: {}
core.GEMINI_API_KEY = ''
sys.modules['core'] = types.ModuleType('core')
sys.modules['core.config'] = core
prompts = types.ModuleType('ai_engine.prompts')
prompts.choose_persona = lambda q: ('JENNIE', '')
sys.modules['ai_engine.prompts'] = prompts
from ai_engine import conversation
llm = types.ModuleType('ai_engine.llm_client')
llm.get_last_active_topic = conversation.get_last_active_topic
llm.get_recent_history_context = conversation.get_recent_history_context
llm.get_live_system_context = lambda: 'Today: 2026-10-10'
llm.get_hybrid_ai_response = Mock(return_value=None)
llm.call_gemini_api = Mock(return_value=None)
sys.modules['ai_engine.llm_client'] = llm
from sql_engine.query_guard import validated_sql, QueryRejected
from sql_engine import heuristic_sql, sql_formatter, schema_context
from sql_engine.report_planner import plan_report, period_bounds, resolve_period_follow_up
from datetime import date
from ai_engine.intent_router import local_report_intent, parse_intent_with_gemini_reader


class JennyTests(unittest.TestCase):
    def test_general_router_cloud_primary_and_private_local(self):
        from ai_engine.privacy import requires_local
        source = ast.parse((ROOT / 'ai_engine/llm_client.py').read_text(encoding='utf-8'))
        function = next(n for n in source.body if isinstance(n, ast.FunctionDef) and n.name == 'get_hybrid_ai_response')
        cloud, local = Mock(return_value='cloud'), Mock(return_value='local')
        scope = dict(SYSTEM_PROMPT_JENNIE='', requires_local=requires_local,
                     GEMINI_API_KEY='test', NVIDIA_NIM_API_KEY='', LOCAL_MODEL='test',
                     call_gemini_api=cloud, call_local_ollama=local, logger=core.logger)
        exec(compile(ast.Module(body=[function], type_ignores=[]), '<routing-test>', 'exec'), scope)
        route = scope['get_hybrid_ai_response']
        self.assertEqual(route('อธิบายการผสมคอนกรีต'), 'cloud')
        local.assert_not_called()
        cloud.reset_mock()
        self.assertEqual(route('เบอร์โทรลูกค้า', forced_mode='GEMINI'), 'local')
        cloud.assert_not_called()
        local.return_value = None
        self.assertIsNone(route('คำถามทั่วไป', forced_mode='LOCAL'))
        cloud.assert_not_called()

    def test_private_text_stays_local(self):
        from ai_engine.privacy import requires_local
        for question in ['เบอร์โทรลูกค้า', 'ลูกค้าชื่อสมชายค้างเท่าไหร่', 'ติดต่อ test@example.com', 'โทร 081-234-5678', 'เงินเดือนพนักงาน', 'password=abc']:
            self.assertTrue(requires_local(question), question)
        self.assertFalse(requires_local('ลูกค้าคนใดมียอดหนี้สูงสุด 3 คน'))

    def test_cloud_transport_blocks_private_text(self):
        from ai_engine.sql_cloud import plan_sql
        with patch('urllib.request.urlopen') as transport:
            self.assertIsNone(plan_sql('ลูกค้าชื่อสมชาย'))
            transport.assert_not_called()

    def test_private_sql_never_calls_cloud(self):
        with patch.object(sql_formatter, 'plan_report', return_value=None), patch.object(sql_formatter, 'try_fast_heuristic_sql', return_value=None), patch.object(sql_formatter, 'select_relevant_schema_and_examples', return_value=('customer: id', '')), patch.object(sql_formatter, 'plan_sql') as cloud:
            sql_formatter.generate_sql_for_query('ยอดหนี้ลูกค้าชื่อสมชาย')
            cloud.assert_not_called()
            self.assertEqual(llm.get_hybrid_ai_response.call_args.kwargs['forced_mode'], 'LOCAL')

    def test_cloud_sql_omits_shop_knowledge(self):
        with patch.object(sql_formatter, 'plan_report', return_value=None), patch.object(sql_formatter, 'load_shop_knowledge') as knowledge, patch.object(sql_formatter, 'select_relevant_schema_and_examples', return_value=('order: id', '')), patch.object(sql_formatter, 'plan_sql', return_value=None) as cloud:
            sql_formatter.generate_sql_for_query('ยอดขายเปรียบเทียบเดือนนี้กับเดือนก่อน')
            knowledge.assert_not_called()
            cloud.assert_called_once()

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.env = patch.dict(os.environ, {'JENNIE_CONTEXT_DB': str(Path(self.temp.name) / 'context.sqlite3')})
        self.env.start()
        core.get_db_connection.reset_mock()
        llm.get_hybrid_ai_response.reset_mock()
        llm.call_gemini_api.reset_mock()

    def tearDown(self):
        self.env.stop()
        self.temp.cleanup()

    def test_predicates_preserved(self):
        result = validated_sql('SELECT p.name FROM product p WHERE p.isActive=1 AND p.deletedAt IS NULL')
        self.assertIn('p.isActive = 1', result)
        self.assertIn('p.deletedAt IS NULL', result)

    def test_explicit_month_not_whole_year(self):
        sql = plan_report('ขอจำนวนบิลและยอดขายรวมเฉพาะเดือนกันยายน 2026')
        self.assertIn("createdAt >= '2026-09-01'", sql)
        self.assertIn("createdAt < '2026-10-01'", sql)

    def test_debt_ranking_not_name_search(self):
        sql = plan_report('ลูกค้าคนใดมียอดหนี้สูงสุด 3 คน')
        self.assertIn('ORDER BY currentDebt DESC', sql)
        self.assertIn('LIMIT 3', sql)
        self.assertNotIn('LIKE', sql)

    def test_period_boundaries(self):
        for question, start, end in [
            ('เดือนก่อน', date(2025,12,1), date(2026,1,1)),
            ('เดือนนี้', date(2026,1,1), date(2026,2,1)),
            ('เมื่อวาน', date(2025,12,31), date(2026,1,1)),
            ('กุมภาพันธ์ 2567', date(2024,2,1), date(2024,3,1)),
            ('ปีที่แล้ว', date(2025,1,1), date(2026,1,1)),
        ]:
            with self.subTest(question=question):
                self.assertEqual(period_bounds(question, date(2026,1,1)), (start,end))

    def test_specific_entity_never_loses_filter(self):
        self.assertIsNone(plan_report('ยอดขายปูนเดือนนี้'))
        self.assertIsNone(plan_report('ยอดขายวันที่ 3 กันยายน 2026'))
        self.assertIsNone(plan_report('ยอดขายเปรียบเทียบเดือนนี้กับเดือนก่อน'))

    def test_follow_up_replaces_period(self):
        result = resolve_period_follow_up('แล้วเดือนก่อนล่ะ', 'ยอดขายเดือนนี้')
        self.assertEqual(result, 'ยอดขายเดือนก่อน')
        self.assertIsNone(resolve_period_follow_up('แล้วปูนล่ะ', 'ยอดขายเดือนนี้'))
        self.assertIsNone(resolve_period_follow_up('แล้วเดือนก่อนล่ะ', 'ยอดขายปูนเดือนนี้'))

    def test_cte_is_not_stripped(self):
        result = validated_sql('WITH x AS (SELECT id FROM product) SELECT * FROM x')
        self.assertTrue(result.startswith('WITH'))

    def test_literals_and_replace_function(self):
        self.assertIn("'UPDATE'", validated_sql("SELECT REPLACE('UPDATE', 'A', 'B') AS label"))

    def test_outer_limit(self):
        self.assertTrue(validated_sql('SELECT * FROM product WHERE id IN (SELECT id FROM product LIMIT 2)').endswith('LIMIT 100'))
        self.assertTrue(validated_sql('SELECT * FROM product LIMIT 9000').endswith('LIMIT 100'))

    def test_unsafe_sql(self):
        for sql in ['DELETE FROM product', 'SELECT 1; DELETE FROM product', 'SHOW TABLES',
                    "SELECT * INTO OUTFILE '/tmp/a' FROM product", 'SELECT SLEEP(20)',
                    "SELECT LOAD_FILE('/etc/passwd')", 'SELECT GET_LOCK(1,2)',
                    'SELECT * FROM mysql.user', 'SELECT * FROM product FOR UPDATE',
                    'SELECT @@version', 'SELECT 1 /*! INTO OUTFILE */',
                    'WITH x AS (DELETE FROM product) SELECT * FROM x', 'explanation SELECT 1']:
            with self.subTest(sql=sql):
                with self.assertRaises(QueryRejected):
                    validated_sql(sql)

    def test_context_persists_and_isolated(self):
        conversation.record_chat_turn(1, 'ยอดขายเดือนนี้', 'a' * 500, 'SALES')
        importlib.reload(conversation)
        self.assertIn('a' * 500, conversation.get_recent_history_context(1))
        self.assertEqual(conversation.get_recent_history_context(2), '')
        self.assertIn('ยอดขายเดือนนี้', conversation.contextual_question('แล้วเดือนก่อนล่ะ', 1))
        self.assertEqual(conversation.contextual_question('สต็อกปูนเหลือเท่าไหร่', 1), 'สต็อกปูนเหลือเท่าไหร่')

    def test_context_expiry(self):
        conversation.record_chat_turn(1, 'ยอดขายวันนี้', '100', 'SALES')
        with patch('ai_engine.conversation.time.time', return_value=conversation.time.time() + conversation.TTL + 1):
            self.assertEqual(conversation.get_recent_history_context(1), '')
            self.assertIsNone(conversation.get_last_active_topic(1))

    def test_context_bounded(self):
        for i in range(12):
            conversation.record_chat_turn(1, str(i), str(i), 'SALES')
        self.assertEqual(len(conversation._load(1)[0]), 6)

    def test_local_routes(self):
        for question in ['ยอดขายวันนี้', 'กำไรเดือนนี้', 'ลูกหนี้ทั้งหมด', 'สต็อกปูน', 'พนักงานมีกี่คน', 'ยอดรายจ่ายเดือนนี้']:
            with self.subTest(question=question):
                self.assertEqual(local_report_intent(question)['intent'], 'DATABASE_QUERY')
                self.assertEqual(parse_intent_with_gemini_reader(question)['normalized_query'], question)
        llm.call_gemini_api.assert_not_called()

    def test_write_and_concal_routes_unchanged(self):
        for question in ['จำไว้ว่าสต็อกปูน', 'สร้างใบเสนอราคา', 'เทพื้นใช้ปูนกี่ถุง', 'ปรับราคาน้ำมันเป็น 40']:
            self.assertIsNone(local_report_intent(question))

    def test_follow_up_route(self):
        conversation.record_chat_turn(1, 'ยอดขายวันนี้', '100', 'SALES')
        self.assertEqual(local_report_intent('แล้วเดือนก่อนล่ะ', 1)['target'], 'SALES')
        self.assertIsNone(local_report_intent('แล้วเดือนก่อนล่ะ', 2))

    def test_residual_topic_no_name_error(self):
        conversation.record_chat_turn(1, 'ซัพพลายเออร์', 'test', 'SUPPLIER')
        result = heuristic_sql.try_fast_heuristic_sql('ค้างจ่ายอีกเท่าไหร่', 1)
        self.assertIn('purchase_order', result)

    def test_templates_maps_available(self):
        result = sql_formatter.format_data_with_jennie('พนักงาน', [{'display_name': 'Test', 'role_type': 'DRIVER', 'daily_wage': 500}])
        self.assertIn('Test', result)

    def test_exact_fallback_no_invented_numbers(self):
        result = sql_formatter.format_data_with_jennie('ยอดใหม่', [{'unknown_metric': 175}])
        self.assertIn('175', result)
        self.assertNotIn('175,000', result)
        llm.get_hybrid_ai_response.assert_not_called()

    def test_guard_failure_never_opens_database(self):
        from sql_engine.query_guard import execute_safe_select_query
        self.assertIsNone(execute_safe_select_query('DELETE FROM product'))
        core.get_db_connection.assert_not_called()

    def test_schema_uses_actual_columns_and_no_unrelated_examples(self):
        with patch.object(schema_context, 'live_schema', return_value={'customer': [('firstName', 'varchar')]}):
            schema, examples = schema_context.select_relevant_schema_and_examples('ลูกหนี้', {
                'golden_sql_examples': [{'example_question': 'ยอดขายวันนี้', 'sql': 'SELECT 1'}]})
        self.assertIn('firstName', schema)
        self.assertEqual(examples, '')


if __name__ == '__main__':
    unittest.main()
