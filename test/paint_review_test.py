"""Offline paint workflow checks; no Telegram, AI or production SQL calls."""
import copy
import ast
import importlib
import json
import os
from pathlib import Path
import sys
import tempfile
import types
import unittest
from unittest.mock import MagicMock, patch

ROOT=Path(__file__).resolve().parents[1]
pkg=types.ModuleType('paint_fixture')
pkg.__path__=[os.environ.get('PAINT_REVIEW_ROOT',str(ROOT/'scripts/paint_engine'))]
sys.modules[pkg.__name__]=pkg
rules=importlib.import_module(pkg.__name__+'.recipe_rules')
storage=importlib.import_module(pkg.__name__+'.draft_store')
flow=importlib.import_module(pkg.__name__+'.review_flow')
sql=importlib.import_module(pkg.__name__+'.recipe_sql')
NS=types.SimpleNamespace


def raw():
    return dict(color_code='ABC-103-4',product_series='BC 2In1Plus กึ่งเงา',base_letter='A',
                can_size_raw='3.5 L',can_size_standard='1 GL',price_base=100,
                price_colorant=10,price_total=117.70,
                colorants=[dict(code='3RF',number=3,ml=2.555)])


class RuleTests(unittest.TestCase):
    def test_beger_140_3_photo_total_and_explicit_colorant_codes(self):
        d=rules.normalize(raw())
        d.update(price_base=576, price_colorant=43.59, price_total=663,
                 colorants=[dict(code=c, number=None, ml=m) for c,m in
                            [('2RA',1.26),('5YA',3.66),('11KA',35.52)]])
        result=rules.recipe(d)
        self.assertEqual(result['total_price'],663)
        self.assertEqual([r['id'] for r in result['recipe_items']],[4777,4780,4786])
        self.assertEqual([r['qty'] for r in result['recipe_items']],[.00126,.00366,.03552])
        for wrong in (662,664,662.90):
            d['price_total']=wrong
            with self.assertRaises(ValueError):rules.recipe(d)

    def test_unknown_colorant_code_still_blocks(self):
        for code in ('RA','13RA','2RA?',''):
            d=rules.normalize(raw());d['colorants']=[dict(code=code,number=None,ml=1)]
            with self.assertRaises(ValueError):rules.recipe(d)

    def test_exact_sizes(self):
        for val,result in [('0.9 L','1/4 GL'),('9 L','2.5 GL'),('3.5 L','1 GL'),('18 L',None),('19 L',None),('5 GL',None)]:
            with self.subTest(val=val):self.assertEqual(rules.size(val),result)

    def test_conflicting_sizes_need_manual_confirmation(self):
        d=raw();d.update(can_size_raw='0.9 L',can_size_standard='2.5 GL')
        self.assertIsNone(rules.normalize(d)['can_size'])

    def test_unsupported_size_not_overridden_by_standard(self):
        d=raw();d['can_size_raw']='18 L'
        self.assertIsNone(rules.normalize(d)['can_size'])

    def test_unknown_base_not_guessed(self):
        for value in ('O','0','?','',None):
            d=raw();d['base_letter']=value
            with self.assertRaises(ValueError):rules.recipe(rules.normalize(d))

    def test_empty_ocr_has_no_default_shade(self):
        self.assertIsNone(rules.normalize({})['color_code'])
        with self.assertRaises(ValueError):rules.recipe(rules.normalize({}))

    def test_ml_to_one_liter_can_and_floor_price(self):
        r=rules.recipe(rules.normalize(raw()))
        self.assertEqual(r['recipe_items'][0]['qty'],.002555)
        self.assertEqual(r['total_price'],117)
        self.assertEqual(r['color_code'],'ABC-103-4')

    def test_invalid_colorants_are_not_silently_removed(self):
        for entries in ([],[dict(number=99,ml=5)],[dict(number=3,ml=-1)],
                        [dict(number=3,code='7OB',ml=2)],[dict(number=3,ml=2)]*2):
            d=raw();d['colorants']=entries
            with self.subTest(entries=entries),self.assertRaises(ValueError):rules.recipe(rules.normalize(d))

    def test_missing_price_or_invalid_totals_block(self):
        for key,val in [('price_base',None),('price_total',999),('price_colorant',float('nan'))]:
            d=raw();d[key]=val
            with self.assertRaises(ValueError):rules.recipe(rules.normalize(d))

    def test_unknown_series_blocks(self):
        d=raw();d['product_series']='TOA'
        with self.assertRaises(ValueError):rules.recipe(rules.normalize(d))

    def test_comparison_checks_price_and_formula_independently(self):
        r=rules.recipe(rules.normalize(raw()))
        rows=[dict(child_product_id=k,quantity=v) for k,v in rules.components(r).items()]
        self.assertEqual(rules.compare(r,dict(retailPrice=117),rows),(False,False))
        self.assertEqual(rules.compare(r,dict(retailPrice=118),rows),(True,False))
        rows[-1]['quantity']=.002
        self.assertEqual(rules.compare(r,dict(retailPrice=117),rows),(False,True))


class Markup:
    def __init__(self):self.buttons=[]
    def row(self,b):
        assert len(b.callback_data.encode())<=64
        self.buttons.append(b)


class Bot:
    def __init__(self):self.events=[]
    def send_message(self,chat,text,**kw):
        self.events.append(('message',chat,text,kw))
        return NS(message_id=len(self.events))
    def send_photo(self,chat,photo,**kw):self.events.append(('photo',chat,photo.read(),kw))
    def answer_callback_query(self,*a,**kw):pass


class FlowTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory(prefix='paint_test_',dir=ROOT)
        self.addCleanup(self.temp.cleanup)
        self.path=Path(self.temp.name)/'drafts.json'
        self.bot=Bot()
        self.types=NS(InlineKeyboardMarkup=Markup,InlineKeyboardButton=lambda text,**kw:NS(text=text,**kw),ForceReply=lambda **kw:NS())
        self.vision=MagicMock(return_value='{}')
        self.review=flow.PaintReview(self.bot,self.types,self.path,MagicMock(),self.vision)
        self.images=[]
        for i in range(2):
            p=Path(self.temp.name)/f'photo{i}.jpg';p.write_bytes(bytes([i+1]));self.images.append(str(p))
        with patch.object(flow.threading.Thread,'start'):
            self.key=self.review.begin(self.images,[1],staff='S-Link')

    def draft(self):return storage.read(self.path)[self.key]

    def test_originals_arrive_before_ocr_and_survive_failure(self):
        def fail(*a,**kw):
            self.assertEqual([x[0] for x in self.bot.events[:2]],['photo','photo'])
            raise ValueError('unreadable')
        self.vision.side_effect=fail
        with self.assertLogs(flow.LOG,level='ERROR'):self.review.process(self.key)
        d=self.draft()
        self.assertEqual(d['status'],'PENDING')
        self.assertEqual(d['delivered'],['1'])
        self.assertIn('code',d['views']['1']['actions'])
        self.assertNotIn('approve',d['views']['1']['actions'])

    def test_missing_photo_delivery_blocks_approval(self):
        self.bot.send_photo=MagicMock(side_effect=OSError('network'))
        with self.assertLogs(flow.LOG,level='ERROR'):self.review.process(self.key)
        self.assertNotIn('1',self.draft()['delivered'])
        self.assertNotIn('approve',self.draft()['views']['1']['actions'])

    def test_foreign_chat_and_stale_callback_rejected(self):
        self.review.process(self.key)
        d=self.draft();v=d['views']['1']
        for chat,token in [(2,v['token']),(1,'old')]:
            self.review.callback(NS(id='c',data=f'p2:{self.key}:{token}:code',from_user=NS(id=7),message=NS(chat=NS(id=chat))))
        self.assertIsNone(self.draft()['owner'])

    def test_manual_edit_not_overwritten_by_delayed_ocr(self):
        def edit(*a,**kw):
            storage.update(self.path,self.key,lambda d:dict(d,manual=True,raw={'color_code':'MANUAL'}))
            return json.dumps(raw())
        self.vision.side_effect=edit
        self.review.process(self.key)
        self.assertEqual(self.draft()['raw']['color_code'],'MANUAL')

    def test_corrupt_store_is_not_treated_as_empty(self):
        self.path.write_text('{broken')
        with self.assertRaises(ValueError):storage.read(self.path)

    def test_manual_reply_is_owner_bound(self):
        self.review.process(self.key);d=self.draft();v=d['views']['1']
        self.review.callback(NS(id='c',data=f'p2:{self.key}:{v["token"]}:code',from_user=NS(id=7),message=NS(chat=NS(id=1))))
        prompt=self.draft()['views']['1']['prompt']
        message=NS(text='NEW-1',from_user=NS(id=8),chat=NS(id=1),reply_to_message=NS(message_id=prompt))
        self.assertFalse(self.review.is_reply(message))
        message.from_user.id=7;self.review.answer(message)
        self.assertEqual(self.draft()['raw']['color_code'],'NEW-1')


class SqlTests(unittest.TestCase):
    def test_identical_recipe_does_not_write_products(self):
        r=rules.recipe(rules.normalize(raw()))
        conn=MagicMock();cur=conn.cursor.return_value.__enter__.return_value
        cur.fetchone.return_value={'acquired':1}
        cur.fetchall.return_value=[dict(id=r['base_id'],name='base'),dict(id=4778,name='แม่สี3')]
        rows=[dict(child_product_id=k,quantity=v) for k,v in rules.components(r).items()]
        with patch.object(sql,'snapshot',return_value=(dict(id=1,barcode='x',retailPrice=117),rows,'hash')):
            result=sql.save(r,'hash',lambda:conn)
        self.assertTrue(result['unchanged'])
        statements=[c.args[0] for c in cur.execute.call_args_list]
        self.assertFalse(any(s.startswith(('INSERT','UPDATE','DELETE')) for s in statements))

    def test_changed_snapshot_rolls_back(self):
        r=rules.recipe(rules.normalize(raw()));conn=MagicMock()
        conn.cursor.return_value.__enter__.return_value.fetchone.return_value={'acquired':1}
        with patch.object(sql,'snapshot',return_value=(None,[],'new')),self.assertRaises(ValueError):
            sql.save(r,'old',lambda:conn)
        conn.rollback.assert_called_once();conn.commit.assert_not_called()


class ApiIntegrationTests(unittest.TestCase):
    def test_slink_uploads_are_queued_without_waiting_for_ocr(self):
        sys.path.insert(0,str(ROOT/'scripts'))
        try:
            from patch_paint_review import patch_face
        finally:sys.path.pop(0)
        with tempfile.TemporaryDirectory(prefix='paint_test_',dir=ROOT) as temp:
            source=patch_face('def api_paint_analyze():\n    return None\n')
            source=source.replace("'/opt/smartpos_ai/paint_incoming'",repr(temp))
            uploads=[NS(filename='a.jpg',save=lambda p:Path(p).write_bytes(b'original1')),
                     NS(filename='b.jpg',save=lambda p:Path(p).write_bytes(b'original2'))]
            files=NS(getlist=lambda key:[uploads[0]] if key=='photo1' else [uploads[1]] if key=='photo2' else [])
            fake=MagicMock()
            def begin(paths,chats,staff):
                self.assertEqual([Path(p).read_bytes() for p in paths],[b'original1',b'original2'])
                self.assertEqual(staff,'Staff')
                return 'P2-test'
            fake.begin.side_effect=begin
            globals_=dict(request=NS(files=files,form={'staff_name':'Staff'}),
                          jsonify=lambda x:x,Image=MagicMock(),TELEGRAM_CHATS=[1],logger=MagicMock())
            with patch.dict(sys.modules,{'telegram_ai_bot':NS(paint_review=fake)}):
                exec(compile(source,'api_test','exec'),globals_)
                result=globals_['api_paint_analyze']()
            self.assertEqual(result['status'],'PENDING_APPROVAL')
            self.assertEqual(result['draftId'],'P2-test')
            fake.begin.assert_called_once()
            self.assertEqual(list(Path(temp).iterdir()),[])

    def test_approved_callback_cannot_write_again(self):
        with tempfile.TemporaryDirectory(prefix='paint_test_',dir=ROOT) as temp:
            path=Path(temp)/'drafts.json'
            storage.write(path,{'P2-x':dict(status='APPROVED',chats=['1'])})
            review=flow.PaintReview(Bot(),NS(),path,MagicMock(),MagicMock())
            with patch.object(flow,'save') as writer:
                review.callback(NS(id='c',data='p2:P2-x:old:approve',from_user=NS(id=7),message=NS(chat=NS(id=1))))
                writer.assert_not_called()

    def test_component_failure_rolls_back_product_change(self):
        r=rules.recipe(rules.normalize(raw()));conn=MagicMock();cur=conn.cursor.return_value.__enter__.return_value
        cur.fetchone.return_value={'acquired':1}
        cur.fetchall.return_value=[dict(id=r['base_id'],name='base'),dict(id=4778,name='แม่สี3')]
        def execute(query,*a):
            if query.startswith('INSERT INTO product_components'):raise RuntimeError('SQL failed')
        cur.execute.side_effect=execute
        with patch.object(sql,'snapshot',return_value=(dict(id=1,barcode='x',retailPrice=100),[],'hash')),self.assertRaises(RuntimeError):
            sql.save(r,'hash',lambda:conn)
        conn.rollback.assert_called_once();conn.commit.assert_not_called()


if __name__=='__main__':unittest.main()
