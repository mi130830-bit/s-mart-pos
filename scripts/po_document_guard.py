"""Database-wide PO document uniqueness without rewriting historical duplicates.

The guard counts existing references. New inserts/renames must claim a new key;
updates unrelated to supplier/document and deletes of legacy duplicates remain valid.
All trigger writes participate in the caller's InnoDB transaction.
"""
import re

TABLE = 'po_document_guard'
TRIGGERS = ('po_document_guard_insert', 'po_document_guard_update', 'po_document_guard_delete')


def trigger_sql():
    claim = """IF NULLIF(TRIM(NEW.documentNo), '') IS NOT NULL THEN
        INSERT INTO po_document_guard (supplierId, documentNo, refs)
        VALUES (NEW.supplierId, TRIM(NEW.documentNo), 1);
    END IF;"""
    release = """IF NULLIF(TRIM(OLD.documentNo), '') IS NOT NULL THEN
        UPDATE po_document_guard SET refs = refs - 1
        WHERE supplierId = OLD.supplierId AND documentNo = TRIM(OLD.documentNo);
        DELETE FROM po_document_guard
        WHERE supplierId = OLD.supplierId AND documentNo = TRIM(OLD.documentNo) AND refs = 0;
    END IF;"""
    return (
        f'CREATE TRIGGER {TRIGGERS[0]} AFTER INSERT ON purchase_order FOR EACH ROW BEGIN {claim} END',
        f'''CREATE TRIGGER {TRIGGERS[1]} AFTER UPDATE ON purchase_order FOR EACH ROW BEGIN
            IF NOT (NEW.supplierId <=> OLD.supplierId) OR
               NOT (NULLIF(TRIM(NEW.documentNo), '') <=> NULLIF(TRIM(OLD.documentNo), '')) THEN
                {claim}
                {release}
            END IF;
        END''',
        f'CREATE TRIGGER {TRIGGERS[2]} AFTER DELETE ON purchase_order FOR EACH ROW BEGIN {release} END',
    )


def install(conn, backup, locked_check=None):
    """Install under an exclusive table lock; backup runs before new schema writes.

    Use a dedicated autocommit connection. DDL cannot be rolled back by MySQL;
    rollback removes only this migration's freshly created objects.
    """
    created = False
    installed = []
    with conn.cursor() as cur:
        cur.execute("SELECT TABLE_NAME FROM information_schema.tables WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME=%s", (TABLE,))
        if cur.fetchone():
            raise ValueError('PO document guard already exists; inspect before migrating')
        cur.execute("SELECT TRIGGER_NAME FROM information_schema.triggers WHERE TRIGGER_SCHEMA=DATABASE() AND EVENT_OBJECT_TABLE='purchase_order'")
        if cur.fetchall():
            raise ValueError('Unexpected PO triggers; inspect before migrating')
        cur.execute("SELECT ENGINE FROM information_schema.tables WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='purchase_order'")
        if cur.fetchone()['ENGINE'] != 'InnoDB':
            raise ValueError('PO must use InnoDB')
        cur.execute("SHOW FULL COLUMNS FROM purchase_order LIKE 'documentNo'")
        collation = cur.fetchone()['Collation']
        if not re.fullmatch(r'[A-Za-z0-9_]+', collation or ''):
            raise ValueError('Unexpected document collation')
        charset = collation.split('_')[0]
        # A read-only snapshot is retained before creating the independent guard.
        backup(cur)
        try:
            cur.execute(f'''CREATE TABLE po_document_guard (
                supplierId INT NOT NULL,
                documentNo VARCHAR(100) CHARACTER SET {charset} COLLATE {collation} NOT NULL,
                refs BIGINT UNSIGNED NOT NULL,
                PRIMARY KEY (supplierId, documentNo)
            ) ENGINE=InnoDB''')
            created = True
            cur.execute('LOCK TABLES purchase_order WRITE, po_document_guard WRITE')
            cur.execute('''INSERT INTO po_document_guard (supplierId, documentNo, refs)
                SELECT supplierId, TRIM(documentNo), COUNT(*) FROM purchase_order
                WHERE NULLIF(TRIM(documentNo), '') IS NOT NULL
                GROUP BY supplierId, TRIM(documentNo)''')
            for name, sql in zip(TRIGGERS, trigger_sql()):
                cur.execute(sql)
                installed.append(name)
                if locked_check:
                    locked_check()
            cur.execute('UNLOCK TABLES')
        except BaseException:
            cur.execute('UNLOCK TABLES')
            for name in reversed(installed):
                cur.execute('DROP TRIGGER ' + name)
            if created:
                cur.execute('DROP TABLE po_document_guard')
            raise


def verify(cur):
    cur.execute('''SELECT COUNT(*) AS n FROM (
        SELECT supplierId, TRIM(documentNo) AS documentNo, COUNT(*) AS refs
        FROM purchase_order WHERE NULLIF(TRIM(documentNo), '') IS NOT NULL
        GROUP BY supplierId, TRIM(documentNo)
    ) AS p LEFT JOIN po_document_guard AS g
        ON p.supplierId=g.supplierId AND p.documentNo=g.documentNo
        WHERE g.refs IS NULL OR g.refs<>p.refs''')
    if cur.fetchone()['n']:
        raise ValueError('PO guard counts differ from historical records')
    cur.execute('''SELECT COUNT(*) AS n FROM po_document_guard g
        WHERE NOT EXISTS (SELECT 1 FROM purchase_order p
            WHERE p.supplierId=g.supplierId AND TRIM(p.documentNo)=g.documentNo)''')
    if cur.fetchone()['n']:
        raise ValueError('PO guard contains orphan keys')
