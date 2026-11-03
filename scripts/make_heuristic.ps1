$lines = [System.IO.File]::ReadAllLines("c:\pos_desktop\scripts\telegram_ai_bot.py", [System.Text.Encoding]::UTF8)
$header = @"
import re
import logging
from datetime import datetime, timedelta
from core.config import logger, get_db_connection
from ai_engine.llm_client import get_last_active_topic

"@

$body = ($lines[2304..3380] -join "`n")
[System.IO.File]::WriteAllText("c:\pos_desktop\scripts\sql_engine\heuristic_sql.py", $header + "`n" + $body, (New-Object System.Text.UTF8Encoding $false))
Write-Host "Created heuristic_sql.py successfully! Total chars: $($body.Length)"
