$lines = [System.IO.File]::ReadAllLines("c:\pos_desktop\scripts\telegram_ai_bot.py", [System.Text.Encoding]::UTF8)

$header = @"
import re
import json
import logging
from datetime import datetime, timedelta

from core.config import logger, get_db_connection, load_shop_knowledge
from ai_engine.prompts import choose_persona, SYSTEM_PROMPT_JENNIE, SYSTEM_PROMPT_ERIC
from ai_engine.llm_client import (
    get_hybrid_ai_response, get_recent_history_context,
    get_live_system_context, get_mem0_context
)
from sql_engine.heuristic_sql import try_fast_heuristic_sql

"@

# Part 1: lines 696 to 886 (0-indexed: 695 to 885)
$part1 = ($lines[695..885] -join "`n")

# Part 2: lines 3433 to 4572 (0-indexed: 3432 to 4571)
$part2 = ($lines[3432..4571] -join "`n")

# Part 3: lines 4574 to 4674 (0-indexed: 4573 to 4673)
$part3 = ($lines[4573..4673] -join "`n")

$full_code = $header + "`n" + $part1 + "`n`n" + $part2 + "`n`n" + $part3
[System.IO.File]::WriteAllText("c:\pos_desktop\scripts\sql_engine\sql_formatter.py", $full_code, (New-Object System.Text.UTF8Encoding $false))
Write-Host "Created sql_formatter.py successfully! Total chars: $($full_code.Length)"
