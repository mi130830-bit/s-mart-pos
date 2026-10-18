"""Integration checks in a newly created disposable database, never live PO rows."""
import concurrent.futures
import sys
import threading
import time
import uuid
from po_document_guard import install, verify


def main():
    sys.path.insert(0, '/opt/smartpos_ai')
    from core import get_db_connection
    database = 'jenny_po_test_' + uuid.uuid4().hex[:12]
    admin = get_db_connection()
    created = False

    def connection():
        conn = get_db_connection()
        conn.select_db(database)
        conn.autocommit(True)
        return conn

    def rejected(conn, sql, args=(), error=1062):
        try:
            with conn.cursor() as cur:
                cur.execute(sql, args)
        except Exception as exc:
            assert exc.args[0] == error, exc
        else:
            raise AssertionError('Statement unexpectedly succeeded')

    try:
        with admin.cursor() as cur:
            cur.execute(f'CREATE DATABASE `{database}` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci')
            created = True
        conn = connection()
        with conn.cursor() as cur:
            cur.execute('''CREATE TABLE purchase_order (id INT AUTO_INCREMENT PRIMARY KEY,
                supplierId INT NOT NULL, documentNo VARCHAR(100), note TEXT) ENGINE=InnoDB''')
            cur.execute("INSERT INTO purchase_order(supplierId,documentNo) VALUES (1,'legacy'),(1,'legacy')")

        def check_lock():
            other = connection()
            try:
                with other.cursor() as cur:
                    cur.execute('SET SESSION lock_wait_timeout=1')
                rejected(other, 'SELECT COUNT(*) FROM purchase_order', error=1205)
            finally:
                other.close()

        install(conn, lambda cur: None, locked_check=check_lock)
        insert = 'INSERT INTO purchase_order(supplierId,documentNo) VALUES (%s,%s)'
        rejected(conn, insert, (1, ' legacy '))
        with conn.cursor() as cur:
            cur.execute("UPDATE purchase_order SET note='unchanged legacy document'")
            cur.execute('DELETE FROM purchase_order WHERE id=1')
        rejected(conn, insert, (1, 'LEGACY'))
        with conn.cursor() as cur:
            cur.execute('DELETE FROM purchase_order WHERE id=2')
            cur.execute(insert, (1, 'legacy'))
            cur.execute(insert, (2, 'legacy'))
            cur.execute(insert, (1, None))
            cur.execute(insert, (1, ' '))
            cur.execute(insert, (1, ''))
        rejected(conn, "UPDATE purchase_order SET documentNo='legacy' WHERE documentNo=''")
        with conn.cursor() as cur:
            cur.execute('START TRANSACTION')
            cur.execute(insert, (1, 'rollback'))
            cur.execute('ROLLBACK')
            cur.execute(insert, (1, 'rollback'))
            cur.execute("UPDATE purchase_order SET documentNo='renamed' WHERE documentNo='rollback'")
            cur.execute(insert, (1, 'rollback'))
        rejected(conn, "UPDATE purchase_order SET supplierId=1 WHERE supplierId=2")

        first, second = connection(), connection()
        try:
            with first.cursor() as cur:
                cur.execute('START TRANSACTION')
                cur.execute(insert, (1, 'simultaneous'))
            with concurrent.futures.ThreadPoolExecutor() as pool:
                started = threading.Event()
                def competing_insert():
                    started.set()
                    rejected(second, insert, (1, 'simultaneous'))
                future = pool.submit(competing_insert)
                assert started.wait(timeout=5)
                time.sleep(.2)
                assert not future.done(), 'Competing insert must wait for the uncommitted claim'
                first.commit()
                future.result(timeout=10)
        finally:
            first.close()
            second.close()
        with conn.cursor() as cur:
            verify(cur)
        conn.close()
        print('PASS: migration locks; legacy duplicates; whitespace/case; suppliers; blank numbers; rollback; rename; concurrent duplicate; guard reconciliation')
    finally:
        if created:
            assert database.startswith('jenny_po_test_') and len(database) == 26
            with admin.cursor() as cur:
                cur.execute(f'DROP DATABASE `{database}`')
        admin.close()


if __name__ == '__main__':
    main()
