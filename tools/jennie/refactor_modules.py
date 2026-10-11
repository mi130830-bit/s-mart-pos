"""One-time mechanical extraction of the captured production modules.

Run against this directory only. Function source is copied verbatim with AST
line boundaries so existing public imports remain compatible.
"""
import ast
from pathlib import Path

ROOT = Path(__file__).parent / 'runtime'


def extract(relative, groups):
    path = ROOT / relative
    source = path.read_text(encoding='utf-8')
    lines = source.splitlines(keepends=True)
    nodes = {n.name: n for n in ast.parse(source).body if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef))}
    removals = []
    imports = []
    for destination, header, names in groups:
        out = ROOT / destination
        if out.exists():
            raise RuntimeError(f'Already extracted: {out}')
        pieces = []
        for name in names:
            node = nodes[name]
            pieces.append(''.join(lines[node.lineno - 1:node.end_lineno]))
            removals.append((node.lineno - 1, node.end_lineno))
        out.write_text(header + '\n\n' + '\n\n'.join(pieces) + '\n', encoding='utf-8', newline='\n')
        module = destination[:-3].replace('/', '.')
        imports.append(f"from {module} import {', '.join(names)}\n")
    for start, end in sorted(removals, reverse=True):
        del lines[start:end]
    path.write_text(''.join(imports) + ''.join(lines), encoding='utf-8', newline='\n')


if __name__ == '__main__':
    extract('sql_engine/sql_formatter.py', [
        ('sql_engine/commands.py', 'import re\nfrom datetime import datetime\nfrom core.config import logger, get_db_connection', ['auto_detect_expense_category', 'record_expense_to_db', 'create_auto_po_draft']),
        ('sql_engine/answer_templates.py', 'import re\nimport json\nfrom datetime import datetime, timedelta\nfrom ai_engine.prompts import choose_persona\nfrom core.config import logger, get_db_connection', ['try_fast_format_answer']),
    ])
    extract('ai_engine/llm_client.py', [
        ('ai_engine/live_context.py', 'from datetime import datetime', ['get_live_system_context', 'get_live_server_infrastructure_report', 'format_live_date_answer']),
    ])
    extract('telegram_ai_bot.py', [
        ('ai_engine/intent_router.py', 'import json\nimport re\nfrom core.config import GEMINI_API_KEY, logger\nfrom ai_engine.llm_client import call_gemini_api', ['parse_intent_with_gemini_reader']),
    ])
