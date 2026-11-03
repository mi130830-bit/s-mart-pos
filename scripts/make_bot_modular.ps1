$lines = [System.IO.File]::ReadAllLines("c:\pos_desktop\scripts\telegram_ai_bot.py", [System.Text.Encoding]::UTF8)

$header = @"
# telegram_ai_bot.py - SmartPOS Telegram Super Secretary Bot
# Modular Architecture (Refactored 2026-10-02)
import os
import sys
import json
import re
import logging
import threading
import time
from datetime import datetime, timedelta
import urllib.request
import urllib.parse
import xml.etree.ElementTree as ET
import random
import telebot
from telebot import types
import base64
import math

# Add script directory to sys.path
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

# ── 1. CORE MODULE ───────────────────────────────────────────────────────────
from core import (
    ENV_VARS, BOT_TOKEN, GEMINI_API_KEY, GEMINI_API_KEY_BACKUP, GEMINI_API_KEYS,
    LOCAL_MODEL, NVIDIA_NIM_API_KEY, NVIDIA_MODEL, DB_CONFIG,
    OLLAMA_URL, SUBSCRIBERS_FILE, KNOWLEDGE_FILE, PAINT_DRAFTS_FILE,
    logger, get_db_connection, load_shop_knowledge, save_subscriber
)

# ── 2. AI ENGINE & PERSONAS ───────────────────────────────────────────────────
from ai_engine import (
    SYSTEM_PROMPT_JENNIE, SYSTEM_PROMPT_ERIC, choose_persona,
    JENNIE_MEMORY, get_mem0_context, add_mem0_fact,
    record_chat_turn, get_recent_history_context, get_last_active_topic,
    get_live_system_context, get_live_server_infrastructure_report,
    format_live_date_answer, call_gemini_api, call_nvidia_nim_api,
    call_gemini_vision, call_local_ollama, is_store_internal_query,
    get_hybrid_ai_response
)

# ── 3. PAINT ENGINE ───────────────────────────────────────────────────────────
from paint_engine import (
    COLORANT_ID_MAP, get_paint_drafts, save_paint_draft, update_paint_draft_status,
    extract_text_multi_pass, parse_paint_screens, get_all_active_bases, match_shade_to_base
)

# ── 4. QUOTATION ENGINE ───────────────────────────────────────────────────────
from quotation_engine import (
    find_customer_candidates, find_customer_by_name, render_quotation_html,
    make_quotation_markup, find_product_by_keyword, extract_order_items_llm,
    smart_find_product, build_smart_quotation, create_online_order_from_quote,
    push_quotation_to_line, process_order_photo
)

# ── 5. SQL HEURISTIC & FORMATTER ENGINE ───────────────────────────────────────
from sql_engine import (
    VEHICLE_NAME_MAP, ROLE_NAME_MAP, HARDWARE_SYNONYM_MAP,
    parse_smart_product_query, try_fast_heuristic_sql,
    auto_detect_expense_category, record_expense_to_db,
    clean_sql_string, execute_safe_select_query,
    create_auto_po_draft, try_fast_format_answer,
    select_relevant_schema_and_examples, generate_sql_for_query,
    format_data_with_jennie
)

# Initialize Telegram Bot Instance
bot = telebot.TeleBot(BOT_TOKEN, parse_mode='HTML')

# State dictionaries for interactive flows
PENDING_QUOTATIONS = {}
PENDING_PAINTS = {}
PENDING_EXPENSE_DRAFTS = {}
ACTIVE_TOPICS = {}

"@

# Body starts at line 4675 (0-indexed: 4674)
$body = ($lines[4674..($lines.Length - 1)] -join "`n")
$full = $header + "`n" + $body

[System.IO.File]::WriteAllText("c:\pos_desktop\scripts\telegram_ai_bot.py.modular", $full, (New-Object System.Text.UTF8Encoding $false))
Write-Host "Created telegram_ai_bot.py.modular successfully! Total lines: $($full.Split("`n").Length)"
