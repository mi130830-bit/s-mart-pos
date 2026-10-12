"""MySQL compatibility test using session-local TEMPORARY tables only."""
import ast
import importlib.util
import pathlib
import re
import pymysql

def run(module_path):
    scope={'ENV_VARS':{},'pymysql':pymysql}
    for line in pathlib.Path('/opt/smartpos_ai/.env').read_text().splitlines():
        if line.strip() and not line.strip().startswith('#') and '=' in line:
            key,value=line.split('=',1);scope['ENV_VARS'][key.strip()]=value.strip()
    for node in ast.parse(pathlib.Path('/opt/smartpos_ai/telegram_ai_bot.py').read_text()).body:
        if isinstance(node,ast.Assign) and any(isinstance(t,ast.Name) and t.id=='DB_CONFIG' for t in node.targets):
            config=eval(compile(ast.Expression(node.value),'<db-config>','eval'),scope);break
    conn=pymysql.connect(**config)
    spec=importlib.util.spec_from_file_location('receiving_verify',module_path)
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    class Session:
        def __getattr__(self,key):return getattr(conn,key)
        def close(self):pass
    try:
        with conn.cursor() as c:
            for table in ['supplier','unit','product_type','product','purchase_order','purchase_order_item']:
                c.execute(f'SHOW CREATE TABLE {table}')
                ddl = c.fetchone()['Create Table']
                ddl = '\n'.join(line for line in ddl.splitlines() if not line.lstrip().startswith('CONSTRAINT '))
                ddl = re.sub(r',\s*\n\)', '\n)', ddl)
                ddl = ddl.replace('CREATE TABLE ', 'CREATE TEMPORARY TABLE ', 1)
                c.execute(ddl)
            c.execute("INSERT INTO supplier(id,name) VALUES(8,'TEST ONLY')")
            c.execute("INSERT INTO unit(id,name) VALUES(7,'TEST ONLY')")
            c.execute("INSERT INTO product_type(id,name) VALUES(15,'TEST ONLY')")
        conn.commit()
        draft=dict(status='PENDING',supplierId=8,invoiceNo='ISOLATED-TEST',grandTotal=170,vat=0,
            items=[dict(name=name,qty=1,cost_price=85,amount=85,new_product=dict(
                name=name,unit_id=7,product_type=15,retail_price=120,confirmed=True)) for name in ['TEST A','TEST B']])
        result=module.create_receiving(draft,lambda:Session())
        assert result['success']
        with conn.cursor() as c:
            c.execute('SELECT COUNT(*) AS n FROM product WHERE barcode IS NULL AND stockQuantity=0 AND costPrice=0')
            assert c.fetchone()['n']==2
            c.execute('SELECT status,vatType FROM purchase_order')
            assert c.fetchone()=={'status':'ORDERED','vatType':2}
        try: module.create_receiving(draft,lambda:Session())
        except ValueError: pass
        else: raise AssertionError('Duplicate invoice accepted')
        print('PASS: MySQL temporary-table test; two NULL barcodes, zero stock, ORDERED, no VAT, duplicate rejected')
    finally:conn.close()

if __name__=='__main__':
    import sys
    run(sys.argv[1])

