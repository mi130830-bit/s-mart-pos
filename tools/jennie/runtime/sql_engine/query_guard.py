"""Parse and bound read-only MySQL queries without rewriting their predicates."""
import re
from sqlglot import exp, parse
from sqlglot.errors import ParseError


class QueryRejected(ValueError):
    pass


def clean_sql_string(raw):
    if not isinstance(raw, str):
        return ''
    text = raw.strip()
    fenced = re.fullmatch(r'```(?:sql)?\s*(.*?)\s*```', text, re.S | re.I)
    return (fenced.group(1) if fenced else text).strip()


def validated_sql(raw, max_rows=100):
    text = clean_sql_string(raw)
    # Executable comments, session variables and file output have no report use.
    if '/*!' in text or '@' in text or re.search(r'\bINTO\s+(OUTFILE|DUMPFILE)\b', text, re.I):
        raise QueryRejected('Unsupported SQL feature')
    try:
        statements = [s for s in parse(text, read='mysql') if s is not None]
    except ParseError as exc:
        raise QueryRejected('Invalid MySQL syntax') from exc
    if len(statements) != 1 or not isinstance(statements[0], (exp.Select, exp.Union, exp.Intersect, exp.Except)):
        raise QueryRejected('Exactly one SELECT query is required')
    tree = statements[0]
    for node in tree.walk():
        if isinstance(node, (exp.DDL, exp.DML, exp.Command, exp.Into, exp.Lock)):
            raise QueryRejected('Only read-only SELECT is allowed')
        if isinstance(node, exp.Table) and (node.db or node.catalog):
            raise QueryRejected('Cross-database queries are not allowed')
        if isinstance(node, exp.Anonymous) and node.name.upper() not in {
            'DATE_FORMAT', 'TIMESTAMPDIFF', 'TIMESTAMPADD', 'DAYOFWEEK',
            'WEEKDAY', 'YEARWEEK', 'IFNULL', 'GROUP_CONCAT', 'FORMAT',
        }:
            raise QueryRejected('Unsupported SQL function: ' + node.name)
        if isinstance(node, exp.Func) and node.sql_name().upper() in {'SLEEP', 'BENCHMARK', 'LOAD_FILE', 'GET_LOCK', 'RELEASE_LOCK'}:
            raise QueryRejected('Unsupported SQL function')
    limit = tree.args.get('limit')
    if limit is None:
        tree = tree.limit(max_rows)
    else:
        value = limit.expression
        if not isinstance(value, exp.Literal) or not value.is_int:
            raise QueryRejected('LIMIT must be an integer')
        if int(value.this) > max_rows:
            tree = tree.limit(max_rows)
    return tree.sql(dialect='mysql')


def explain_query(conn, sql):
    with conn.cursor() as cursor:
        cursor.execute('EXPLAIN ' + sql)
        cursor.fetchall()


def execute_safe_select_query(raw_sql):
    from core.config import get_db_connection, logger
    try:
        sql = validated_sql(raw_sql)
    except QueryRejected as exc:
        logger.warning('SQL rejected: %s', exc)
        return None
    conn = get_db_connection()
    if not conn:
        return None
    try:
        with conn.cursor() as cursor:
            cursor.execute('SET SESSION MAX_EXECUTION_TIME=8000')
            cursor.execute('START TRANSACTION READ ONLY')
            cursor.execute('EXPLAIN ' + sql)
            cursor.fetchall()
            cursor.execute(sql)
            return cursor.fetchmany(100)
    except Exception as exc:
        logger.warning('Report query failed: %s', type(exc).__name__)
        return None
    finally:
        conn.rollback()
        conn.close()
