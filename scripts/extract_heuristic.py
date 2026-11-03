import sys

with open(r"c:\pos_desktop\scripts\telegram_ai_bot.py", "r", encoding="utf-8") as f:
    lines = f.readlines()

# Lines 2305 to 3381 (0-indexed: 2304 to 3381)
heuristic_code = "".join(lines[2304:3381])

header = """import re
import logging
from datetime import datetime, timedelta
from core.config import logger, get_db_connection
from ai_engine.llm_client import get_last_active_topic

"""

with open(r"c:\pos_desktop\scripts\sql_engine\heuristic_sql.py", "w", encoding="utf-8") as out:
    out.write(header + heuristic_code)

print(f"Created heuristic_sql.py successfully! Total lines: {len(header.splitlines()) + 3381 - 2304}")

