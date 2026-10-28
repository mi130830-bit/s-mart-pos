"""Offline regression tests: no Telegram, AI or production database imports."""
import importlib
import json
from pathlib import Path
import sys
import tempfile
import types
import unittest
from unittest.mock import Mock, patch

package = types.ModuleType('paint_engine')
package.__path__ = [str(Path(__file__).parent / 'paint_engine')]
sys.modules['paint_engine'] = package
rules = importlib.import_module('paint_engine.recipe_rules')
sql = importlib.import_module('paint_engine.recipe_sql')
flow = importlib.import_module('paint_engine.review_flow')


def raw():
    return dict(color_code='102-6', product_series='Beger Cool 2in1',
                can_size='2.5 GL', base_letter='D', price_total=2137,
                colorants=[dict(number=1, ml=85.63), dict(number=3, ml=28.26),
                           dict(number=5, ml=209.78), dict(number=10, ml=138.90)])


class PaintTests(unittest.TestCase):
    def test_no_cost_input_and_exact_ml(self):
        result = rules.recipe(raw())
        self.assertNotIn('cost_price', result)
        self.assertEqual([r['qty'] for r in result['recipe_items']],
                         [.08563, .02826, .20978, .1389])
        self.assertEqual(result['total_price'], 2137)

    def test_unknown_tint_blocks_save(self):
        for entry in (None, dict(number=None, ml=2), dict(number=3, ml=None)):
            data = raw(); data['colorants'] = [entry]
            with self.assertRaises(ValueError): rules.recipe(data)

    def test_duplicate_submission_reuses_draft(self):
        with tempfile.TemporaryDirectory(dir=Path(__file__).parent) as folder, patch.object(flow.threading, 'Thread'):
            photo = Path(folder)/'photo.jpg'; photo.write_bytes(b'test-photo')
            review = flow.PaintReview(None, None, str(Path(folder)/'drafts.json'), None, None)
            a = review.begin([str(photo)], ['1'], staff='Ben')
            b = review.begin([str(photo)], ['1'], staff='Ben')
            self.assertEqual(a, b)
            self.assertEqual(len(flow.store.read(review.path)), 1)

    def test_summary_excludes_cost_fields(self):
        review = flow.PaintReview(None, None, '', None, None)
        summary = review.summary(dict(draft_id='test', raw=raw()))
        self.assertNotIn('ราคาเบส', summary)
        self.assertNotIn('ราคาแม่สี', summary)
        self.assertNotIn('baseprice', flow.FIELDS)

    def test_single_unclear_tint_reply_preserves_other_rows(self):
        with tempfile.TemporaryDirectory(dir=Path(__file__).parent) as folder:
            review = flow.PaintReview(Mock(), Mock(), str(Path(folder)/'d.json'), None, None)
            data = raw(); data['colorants'][1] = dict(number=None, ml=None)
            draft = dict(version=2, status='PENDING', owner=1, raw=data,
                         views={'1': dict(prompt=99, field='tintrow1')})
            flow.store.write(review.path, {'d': draft})
            message = types.SimpleNamespace(chat=types.SimpleNamespace(id=1),
                        from_user=types.SimpleNamespace(id=1),
                        reply_to_message=types.SimpleNamespace(message_id=99), text='เบอร์ 3 ใช้ 28.26 ml')
            with patch.object(review, 'render'):
                review.answer(message)
            updated = flow.store.read(review.path)['d']['raw']
            self.assertEqual(updated['colorants'][0], data['colorants'][0])
            self.assertEqual(rules.recipe(updated)['recipe_items'][1]['qty'], .02826)

    def run_save(self, keep=False, stale=False, fail=False):
        parsed = rules.recipe(raw())
        existing = dict(id=7, barcode='paint', retailPrice=2200, costPrice=0, productType=3)
        conn = Mock(); cur = Mock()
        conn.cursor.return_value.__enter__ = Mock(return_value=cur)
        conn.cursor.return_value.__exit__ = Mock(return_value=False)
        cur.fetchone.return_value = {'acquired': 1}
        cur.fetchall.return_value = [dict(id=337, name='base', costPrice=1000)] + [
            dict(id=r['id'], name=r['name'], costPrice=100) for r in parsed['recipe_items']]
        if fail:
            def execute(query, *args):
                if query.startswith('INSERT INTO product_components'):raise RuntimeError('write failed')
            cur.execute.side_effect = execute
        with patch.object(sql, 'snapshot', return_value=(existing, [], 'current')):
            if stale or fail:
                with self.assertRaises((ValueError, RuntimeError)):
                    sql.save(parsed, 'stale' if stale else 'current', lambda: conn, keep_price=keep)
                conn.rollback.assert_called_once(); conn.commit.assert_not_called()
            else:
                result = sql.save(parsed, 'current', lambda: conn, keep_price=keep)
                self.assertEqual(result['retailPrice'], 2200 if keep else 2137)
                update = next(c for c in cur.execute.call_args_list if c.args[0].startswith('UPDATE product'))
                self.assertEqual(update.args[1], (2200 if keep else 2137, 1046.26, 7))
                conn.commit.assert_called_once()

    def test_keep_existing_price_and_sql_component_cost(self):self.run_save(keep=True)
    def test_accept_new_price_and_sql_component_cost(self):self.run_save()
    def test_stale_snapshot_blocks_write(self):self.run_save(stale=True)
    def test_component_failure_rolls_back(self):self.run_save(fail=True)


if __name__ == '__main__':unittest.main()

