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

# â”€â”€ 1. CORE MODULE â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
from core import (
    ENV_VARS, BOT_TOKEN, GEMINI_API_KEY, GEMINI_API_KEY_BACKUP, GEMINI_API_KEYS,
    LOCAL_MODEL, NVIDIA_NIM_API_KEY, NVIDIA_MODEL, DB_CONFIG,
    OLLAMA_URL, SUBSCRIBERS_FILE, KNOWLEDGE_FILE, PAINT_DRAFTS_FILE,
    logger, get_db_connection, load_shop_knowledge, save_subscriber
)

# â”€â”€ 2. AI ENGINE & PERSONAS â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
from ai_engine import (
    SYSTEM_PROMPT_JENNIE, SYSTEM_PROMPT_ERIC, choose_persona,
    JENNIE_MEMORY, get_mem0_context, add_mem0_fact,
    record_chat_turn, get_recent_history_context, get_last_active_topic,
    get_live_system_context, get_live_server_infrastructure_report,
    format_live_date_answer, call_gemini_api, call_nvidia_nim_api,
    call_gemini_vision, call_local_ollama, is_store_internal_query,
    get_hybrid_ai_response
)

# â”€â”€ 3. PAINT ENGINE â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
from paint_engine import (
    COLORANT_ID_MAP, get_paint_drafts, save_paint_draft, update_paint_draft_status,
    extract_text_multi_pass, parse_paint_screens, get_all_active_bases, match_shade_to_base
)

# â”€â”€ 4. QUOTATION ENGINE â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
from quotation_engine import (
    find_customer_candidates, find_customer_by_name, render_quotation_html,
    make_quotation_markup, find_product_by_keyword, extract_order_items_llm,
    smart_find_product, build_smart_quotation, create_online_order_from_quote,
    push_quotation_to_line, process_order_photo
)

# â”€â”€ 5. SQL HEURISTIC & FORMATTER ENGINE â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

def fetch_live_news_summary(query_topic, chat_id=None, forced_mode=None):
    clean_q = query_topic.lower()
    
    # Check if this is a broad world/economy/war request
    is_deep_world_briefing = any(k in clean_q for k in ["à¸£à¸­à¸šà¹‚à¸¥à¸", "à¹‚à¸¥à¸", "à¸ªà¸‡à¸„à¸£à¸²à¸¡", "à¹€à¸ˆà¸²à¸°à¸¥à¸¶à¸", "à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”", "à¸ªà¸£à¸¸à¸›à¸‚à¹ˆà¸²à¸§", "à¸ à¸²à¸žà¸£à¸§à¸¡", "à¸•à¹ˆà¸²à¸‡à¸›à¸£à¸°à¹€à¸—à¸¨", "à¹„à¸—à¸¢"]) or len(clean_q) > 15
    
    news_items = []
    
    # 1. Fetch targeted RSS feeds based on topic
    rss_urls = [
        "https://news.google.com/rss/search?q=à¹€à¸¨à¸£à¸©à¸à¸à¸´à¸ˆà¹‚à¸¥à¸+à¸ªà¸‡à¸„à¸£à¸²à¸¡+à¸£à¸²à¸„à¸²à¸™à¹‰à¸³à¸¡à¸±à¸™&hl=th&gl=TH&ceid=TH:th",
        "https://news.google.com/rss/search?q=à¹€à¸¨à¸£à¸©à¸à¸à¸´à¸ˆà¹„à¸—à¸¢+à¸”à¸­à¸à¹€à¸šà¸µà¹‰à¸¢+à¹€à¸‡à¸´à¸™à¹€à¸Ÿà¹‰à¸­&hl=th&gl=TH&ceid=TH:th",
        "https://feeds.bbci.co.uk/news/world/rss.xml",
        "https://feeds.bbci.co.uk/news/business/rss.xml"
    ]
    
    for url in rss_urls:
        try:
            req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'})
            with urllib.request.urlopen(req, timeout=5) as resp:
                root = ET.fromstring(resp.read())
                for item in root.findall('.//item')[:3]:
                    title = item.find('title').text if item.find('title') is not None else ""
                    desc = item.find('description').text if item.find('description') is not None else ""
                    clean_desc = re.sub(r'<[^>]+>', '', desc).strip()
                    if title and not any(title[:20] in it for it in news_items):
                        news_items.append(f"â€¢ {title}: {clean_desc}")
        except Exception as e:
            logger.warning(f"Failed to fetch RSS from {url}: {e}")
            
    raw_news = "\n".join(news_items[:10])
    
    if is_deep_world_briefing:
        prompt = f"""à¸šà¸—à¸šà¸²à¸—: à¸„à¸¸à¸“à¸„à¸·à¸­ "à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ" à¹€à¸¥à¸‚à¸²à¸œà¸¹à¹‰à¸ˆà¸±à¸”à¸à¸²à¸£à¸ªà¸²à¸§à¹à¸¥à¸°à¸—à¸µà¹ˆà¸›à¸£à¸¶à¸à¸©à¸²à¸˜à¸¸à¸£à¸à¸´à¸ˆà¸­à¸±à¸ˆà¸‰à¸£à¸´à¸¢à¸° à¸›à¸£à¸°à¸ˆà¸³à¸£à¹‰à¸²à¸™ à¸ª.à¸šà¸£à¸´à¸à¸²à¸£ à¸—à¹ˆà¸²à¸‚à¹‰à¸²à¸¡ (à¸£à¹‰à¸²à¸™à¸„à¹‰à¸²à¸›à¸¥à¸µà¸-à¸ªà¹ˆà¸‡à¸§à¸±à¸ªà¸”à¸¸à¸à¹ˆà¸­à¸ªà¸£à¹‰à¸²à¸‡)

à¸„à¸³à¸‚à¸­/à¸„à¸³à¸–à¸²à¸¡à¸ˆà¸²à¸à¸žà¸µà¹ˆà¸•à¸´: {query_topic}

à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸‚à¹ˆà¸²à¸§à¸ªà¸²à¸£à¹à¸¥à¸°à¸ªà¸–à¸²à¸™à¸à¸²à¸£à¸“à¹Œà¸¥à¹ˆà¸²à¸ªà¸¸à¸”à¸ˆà¸²à¸à¹à¸«à¸¥à¹ˆà¸‡à¸‚à¹ˆà¸²à¸§à¹‚à¸¥à¸à¹à¸¥à¸°à¹„à¸—à¸¢:
{raw_news}

à¸„à¸³à¸ªà¸±à¹ˆà¸‡à¹ƒà¸™à¸à¸²à¸£à¸§à¸´à¹€à¸„à¸£à¸²à¸°à¸«à¹Œà¹à¸¥à¸°à¸ˆà¸±à¸”à¸—à¸³à¸£à¸²à¸¢à¸‡à¸²à¸™:
à¸ˆà¸±à¸”à¸—à¸³à¸£à¸²à¸¢à¸‡à¸²à¸™à¸ªà¸£à¸¸à¸›à¸ªà¸–à¸²à¸™à¸à¸²à¸£à¸“à¹Œà¸‚à¹ˆà¸²à¸§à¸ªà¸²à¸£à¹à¸¥à¸°à¹€à¸¨à¸£à¸©à¸à¸à¸´à¸ˆà¸­à¸¢à¹ˆà¸²à¸‡ "à¸¥à¸°à¹€à¸­à¸µà¸¢à¸” à¸¥à¸¶à¸à¸‹à¸¶à¹‰à¸‡ à¸„à¸£à¸šà¸–à¹‰à¸§à¸™ à¹à¸¥à¸°à¸¡à¸µà¸„à¸¸à¸“à¸ à¸²à¸žà¸£à¸°à¸”à¸±à¸šà¸œà¸¹à¹‰à¸šà¸£à¸´à¸«à¸²à¸£" à¹‚à¸”à¸¢à¹à¸šà¹ˆà¸‡à¸­à¸­à¸à¹€à¸›à¹‡à¸™ 3 à¸«à¸¡à¸§à¸”à¸ªà¸³à¸„à¸±à¸:

1. âš”ï¸ à¸ªà¸–à¸²à¸™à¸à¸²à¸£à¸“à¹Œà¸ªà¸‡à¸„à¸£à¸²à¸¡ & à¸ à¸¹à¸¡à¸´à¸£à¸±à¸à¸¨à¸²à¸ªà¸•à¸£à¹Œà¹‚à¸¥à¸ (Geopolitics):
   - à¹€à¸ˆà¸²à¸°à¸¥à¸¶à¸à¸„à¸§à¸²à¸¡à¸‚à¸±à¸”à¹à¸¢à¹‰à¸‡à¸ªà¸³à¸„à¸±à¸ (à¸•à¸°à¸§à¸±à¸™à¸­à¸­à¸à¸à¸¥à¸²à¸‡ à¸­à¸´à¸ªà¸£à¸²à¹€à¸­à¸¥-à¸­à¸´à¸«à¸£à¹ˆà¸²à¸™, à¸£à¸±à¸ªà¹€à¸‹à¸µà¸¢-à¸¢à¸¹à¹€à¸„à¸£à¸™, à¸Šà¹ˆà¸­à¸‡à¹à¸„à¸šà¸®à¸­à¸£à¹Œà¸¡à¸¸à¸‹ à¹à¸¥à¸°à¸—à¸°à¹€à¸¥à¹à¸”à¸‡)
   - à¸œà¸¥à¸à¸£à¸°à¸—à¸šà¸•à¹ˆà¸­à¸£à¸²à¸„à¸²à¸™à¹‰à¸³à¸¡à¸±à¸™à¸”à¸´à¸šà¹‚à¸¥à¸ à¸žà¸¥à¸±à¸‡à¸‡à¸²à¸™ à¹à¸¥à¸°à¸à¸²à¸£à¸‚à¸™à¸ªà¹ˆà¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²à¸—à¸²à¸‡à¹€à¸£à¸·à¸­ (à¸„à¹ˆà¸²à¸£à¸°à¸§à¸²à¸‡à¹€à¸£à¸·à¸­/à¸•à¸¹à¹‰à¸„à¸­à¸™à¹€à¸—à¸™à¹€à¸™à¸­à¸£à¹Œ)

2. ðŸ“Š à¹€à¸¨à¸£à¸©à¸à¸à¸´à¸ˆà¸¡à¸«à¸ à¸²à¸„ à¸à¸²à¸£à¸„à¹‰à¸²à¹‚à¸¥à¸ & à¸—à¸´à¸¨à¸—à¸²à¸‡à¸”à¸­à¸à¹€à¸šà¸µà¹‰à¸¢:
   - à¸—à¸´à¸¨à¸—à¸²à¸‡à¸”à¸­à¸à¹€à¸šà¸µà¹‰à¸¢à¸˜à¸™à¸²à¸„à¸²à¸£à¸à¸¥à¸²à¸‡à¸ªà¸«à¸£à¸±à¸à¸¯ (Fed), à¸„à¹ˆà¸²à¹€à¸‡à¸´à¸™à¸”à¸­à¸¥à¸¥à¸²à¸£à¹Œ, à¸—à¸­à¸‡à¸„à¸³ à¹à¸¥à¸°à¹€à¸‡à¸´à¸™à¹€à¸Ÿà¹‰à¸­
   - à¸™à¹‚à¸¢à¸šà¸²à¸¢à¸à¸²à¸£à¸„à¹‰à¸² à¸à¸³à¹à¸žà¸‡à¸ à¸²à¸©à¸µ (Tariff) à¹à¸¥à¸°à¸›à¸±à¸à¸«à¸²à¸ªà¸´à¸™à¸„à¹‰à¸²à¸¥à¹‰à¸™à¸•à¸¥à¸²à¸”à¸ˆà¸²à¸à¸ˆà¸µà¸™ (Oversupply/Dumping)

3. ðŸ‡¹ðŸ‡­ à¹€à¸ˆà¸²à¸°à¸¥à¸¶à¸à¸œà¸¥à¸à¸£à¸°à¸—à¸šà¸•à¹ˆà¸­à¸›à¸£à¸°à¹€à¸—à¸¨à¹„à¸—à¸¢ & à¸£à¹‰à¸²à¸™à¸§à¸±à¸ªà¸”à¸¸à¸à¹ˆà¸­à¸ªà¸£à¹‰à¸²à¸‡ à¸ª.à¸šà¸£à¸´à¸à¸²à¸£ à¸—à¹ˆà¸²à¸‚à¹‰à¸²à¸¡ (Local Impact):
   - à¸œà¸¥à¸à¸£à¸°à¸—à¸šà¸•à¹ˆà¸­à¹€à¸¨à¸£à¸©à¸à¸à¸´à¸ˆà¹„à¸—à¸¢ à¸«à¸™à¸µà¹‰à¸„à¸£à¸±à¸§à¹€à¸£à¸·à¸­à¸™ à¸à¸³à¸¥à¸±à¸‡à¸‹à¸·à¹‰à¸­à¸£à¸²à¸à¸«à¸à¹‰à¸² à¹à¸¥à¸°à¸„à¸§à¸²à¸¡à¸„à¸¥à¹ˆà¸­à¸‡à¸•à¸±à¸§à¸‚à¸­à¸‡à¹€à¸‡à¸´à¸™à¸ªà¸”
   - à¸œà¸¥à¸à¸£à¸°à¸—à¸šà¸•à¹ˆà¸­à¸£à¸²à¸„à¸²à¸§à¸±à¸ªà¸”à¸¸à¸à¹ˆà¸­à¸ªà¸£à¹‰à¸²à¸‡ (à¹€à¸«à¸¥à¹‡à¸ à¸›à¸¹à¸™ à¸«à¸´à¸™ à¸—à¸£à¸²à¸¢) à¹à¸¥à¸°à¸•à¹‰à¸™à¸—à¸¸à¸™à¸™à¹‰à¸³à¸¡à¸±à¸™à¸‚à¸™à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡à¸à¸­à¸‡à¸£à¸– 5 à¸„à¸±à¸™
   - à¸‚à¹‰à¸­à¹€à¸ªà¸™à¸­à¹à¸™à¸°à¹€à¸Šà¸´à¸‡à¸à¸¥à¸¢à¸¸à¸—à¸˜à¹Œà¸ªà¸³à¸«à¸£à¸±à¸šà¸žà¸µà¹ˆà¸•à¸´à¹ƒà¸™à¸à¸²à¸£à¸•à¸±à¹‰à¸‡à¸£à¸±à¸šà¸ªà¸–à¸²à¸™à¸à¸²à¸£à¸“à¹Œ

à¸à¸•à¸´à¸à¸²à¸à¸²à¸£à¸•à¸­à¸š:
- à¸¥à¸°à¹€à¸­à¸µà¸¢à¸” à¸¥à¸¶à¸ à¸¡à¸µà¹€à¸™à¸·à¹‰à¸­à¸«à¸²à¸Šà¸±à¸”à¹€à¸ˆà¸™ à¹„à¸¡à¹ˆà¸ªà¸£à¸¸à¸›à¸ªà¸±à¹‰à¸™à¹à¸„à¹ˆ 2-3 à¸šà¸£à¸£à¸—à¸±à¸”
- à¸ à¸²à¸©à¸²à¹„à¸—à¸¢à¹€à¸›à¹‡à¸™à¸˜à¸£à¸£à¸¡à¸Šà¸²à¸•à¸´ à¸ªà¸”à¹ƒà¸ª à¸™à¹ˆà¸²à¸£à¸±à¸ à¸¡à¸±à¹ˆà¸™à¹ƒà¸ˆ à¸¡à¸µà¸„à¹ˆà¸°/à¸™à¸°à¸„à¸°
- à¹ƒà¸Šà¹‰à¸ªà¸±à¸à¸¥à¸±à¸à¸©à¸“à¹Œ à¸«à¸±à¸§à¸‚à¹‰à¸­à¸¢à¹ˆà¸­à¸¢ à¹à¸¥à¸°à¸•à¸±à¸§à¸«à¸™à¸²à¹ƒà¸«à¹‰à¸­à¹ˆà¸²à¸™à¸‡à¹ˆà¸²à¸¢"""
        max_tokens = 2500
    else:
        prompt = f"""à¸„à¸³à¸–à¸²à¸¡à¸ˆà¸²à¸à¸žà¸µà¹ˆà¸•à¸´: {query_topic}
à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸‚à¹ˆà¸²à¸§à¸¥à¹ˆà¸²à¸ªà¸¸à¸”:
{raw_news}

à¸ªà¸£à¸¸à¸›à¸›à¸£à¸°à¹€à¸”à¹‡à¸™à¸ªà¸³à¸„à¸±à¸à¸‚à¸­à¸‡à¸‚à¹ˆà¸²à¸§à¸‚à¹‰à¸²à¸‡à¸•à¹‰à¸™à¹ƒà¸«à¹‰à¸žà¸µà¹ˆà¸•à¸´à¸Ÿà¸±à¸‡à¸­à¸¢à¹ˆà¸²à¸‡à¸Šà¸±à¸”à¹€à¸ˆà¸™ à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”à¸žà¸­à¹€à¸«à¸¡à¸²à¸° à¹à¸¥à¸°à¹€à¸‚à¹‰à¸²à¹ƒà¸ˆà¸‡à¹ˆà¸²à¸¢ à¸¡à¸µà¸„à¹ˆà¸°/à¸™à¸°à¸„à¸°:"""
        max_tokens = 1500

    # For deep world news, prefer Gemini Cloud or NVIDIA NIM
    ans = get_hybrid_ai_response(prompt, system_instruction=SYSTEM_PROMPT_JENNIE, max_tokens=max_tokens, prefer_gemini=True, forced_mode=forced_mode)
    if forced_mode:
        mode_labels = {"LOCAL": "M1: Local Ollama ðŸ ", "GEMINI": "M2: Google Gemini â˜ï¸", "NVIDIA": "M3: NVIDIA NIM âš¡"}
        ans += f"\n\n<i>[âš™ï¸ à¸•à¸­à¸šà¹‚à¸”à¸¢ {mode_labels.get(forced_mode, forced_mode)}]</i>"
    return ans

def ask_jennie(prompt, chat_id=None, forced_mode=None, persona=None):
    if persona:
        persona_name = persona
        active_prompt = SYSTEM_PROMPT_ERIC if persona == "ERIC" else SYSTEM_PROMPT_JENNIE
    else:
        persona_name, active_prompt = choose_persona(prompt)
    history_ctx = get_recent_history_context(chat_id) if chat_id else ""
    live_ctx = get_live_system_context()
    mem_ctx = get_mem0_context(prompt)
    
    # If question is out-of-domain (not about the store's internal data/math), prefer Gemini 3.7 Flash Cloud!
    prefer_gemini = not is_store_internal_query(prompt)
    
    if persona_name == "ERIC":
        user_msg = f"{live_ctx}\n{history_ctx}\n{mem_ctx}\nà¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¸«à¸£à¸·à¸­à¸„à¸³à¸–à¸²à¸¡à¸ˆà¸²à¸à¸„à¸¸à¸“à¸¡à¸´à¸•à¸´: {prompt}\n\nà¸„à¸³à¸•à¸­à¸šà¸ˆà¸²à¸à¸„à¸¸à¸“à¹à¸­à¸£à¸´à¸„ (à¸ªà¸¸à¸ à¸²à¸ž à¸ˆà¸£à¸´à¸‡à¸ˆà¸±à¸‡ à¸«à¸™à¸±à¸à¹à¸™à¹ˆà¸™ à¸¡à¸µà¸„à¸£à¸±à¸š/à¸œà¸¡ à¸­à¹‰à¸²à¸‡à¸­à¸´à¸‡à¸•à¸£à¸£à¸à¸°à¸à¸²à¸£à¹€à¸‡à¸´à¸™à¹à¸¥à¸°à¸•à¸±à¸§à¹€à¸¥à¸‚à¸ˆà¸£à¸´à¸‡à¹€à¸ªà¸¡à¸­ à¸«à¹‰à¸²à¸¡à¸à¸¸à¸Šà¸·à¹ˆà¸­à¸ªà¸´à¸™à¸„à¹‰à¸²à¸«à¸£à¸·à¸­à¹à¸•à¹ˆà¸‡à¸•à¸±à¸§à¹€à¸¥à¸‚à¸ªà¸¡à¸¡à¸•à¸´à¹€à¸”à¹‡à¸”à¸‚à¸²à¸” à¸«à¸²à¸à¹„à¸¡à¹ˆà¸¡à¸µà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ˆà¸²à¸à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹ƒà¸«à¹‰à¹à¸ˆà¹‰à¸‡à¸•à¸²à¸¡à¸•à¸£à¸‡à¸§à¹ˆà¸²à¹„à¸¡à¹ˆà¸žà¸šà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹ƒà¸™à¸£à¸°à¸šà¸šà¸„à¸£à¸±à¸š):"
    else:
        user_msg = f"{live_ctx}\n{history_ctx}\n{mem_ctx}\nà¸„à¸³à¸–à¸²à¸¡à¸«à¸£à¸·à¸­à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¸¥à¹ˆà¸²à¸ªà¸¸à¸”à¸ˆà¸²à¸à¸žà¸µà¹ˆà¸•à¸´: {prompt}\n\nà¸„à¸³à¸•à¸­à¸šà¸ˆà¸²à¸à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ (à¸ªà¸”à¹ƒà¸ª à¸™à¹ˆà¸²à¸£à¸±à¸ à¸à¸£à¸°à¸Šà¸±à¸š à¸¡à¸µà¸„à¹ˆà¸°/à¸™à¸°à¸„à¸° à¸«à¹‰à¸²à¸¡à¹à¸•à¹ˆà¸‡à¸Šà¸·à¹ˆà¸­à¸„à¸™ à¸Šà¸·à¹ˆà¸­à¸£à¸– à¸«à¸£à¸·à¸­à¸à¸¸à¸Šà¸·à¹ˆà¸­à¸ªà¸´à¸™à¸„à¹‰à¸²à¸ªà¸¡à¸¡à¸•à¸´à¸‚à¸¶à¹‰à¸™à¹€à¸­à¸‡à¹€à¸”à¹‡à¸”à¸‚à¸²à¸” à¸«à¸²à¸à¹„à¸¡à¹ˆà¸¡à¸µà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ˆà¸²à¸à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹ƒà¸«à¹‰à¸•à¸­à¸šà¸§à¹ˆà¸²à¹„à¸¡à¹ˆà¸žà¸šà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹ƒà¸™à¸£à¸°à¸šà¸šà¸„à¹ˆà¸°):"
        
    ans = get_hybrid_ai_response(user_msg, system_instruction=active_prompt, max_tokens=2048, prefer_gemini=prefer_gemini, forced_mode=forced_mode)
    if forced_mode:
        mode_labels = {"LOCAL": "M1: Local Ollama ðŸ ", "GEMINI": "M2: Google Gemini â˜ï¸", "NVIDIA": "M3: NVIDIA NIM âš¡"}
        ans += f"\n\n<i>[âš™ï¸ à¸•à¸­à¸šà¹‚à¸”à¸¢ {mode_labels.get(forced_mode, forced_mode)}]</i>"
    return ans

def send_typing_heartbeat(chat_id, stop_event):
    while not stop_event.is_set():
        try:
            bot.send_chat_action(chat_id, 'typing')
        except Exception:
            pass
        time.sleep(3)

def detect_topic(text):
    clean = text.lower()
    if any(k in clean for k in ["à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢", "à¸‹à¸±à¸šà¸žà¸¥à¸²à¸¢", "à¸„à¸¹à¹ˆà¸„à¹‰à¸²", "à¹‚à¸£à¸‡à¸‡à¸²à¸™", "à¹€à¸ˆà¹‰à¸²à¸«à¸™à¸µà¹‰", "po", "à¸‹à¸·à¹‰à¸­"]):
        return "SUPPLIER"
    if any(k in clean for k in ["à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰", "à¸¥à¸¹à¸à¸„à¹‰à¸²", "à¹€à¸„à¸£à¸”à¸´à¸•", "à¸§à¸²à¸‡à¸šà¸´à¸¥", "à¸—à¸§à¸‡à¸«à¸™à¸µà¹‰"]):
        return "DEBTOR"
    if any(k in clean for k in ["à¸žà¸™à¸±à¸à¸‡à¸²à¸™", "à¸¥à¸¹à¸à¸ˆà¹‰à¸²à¸‡", "à¸„à¸™à¸‡à¸²à¸™", "à¸¥à¸²", "à¹€à¸‡à¸´à¸™à¹€à¸”à¸·à¸­à¸™", "à¸„à¹ˆà¸²à¸ˆà¹‰à¸²à¸‡", "à¹€à¸‚à¹‰à¸²à¸‡à¸²à¸™", "à¸ªà¸²à¸¢"]):
        return "HR"
    if any(k in clean for k in ["à¸£à¸–", "à¸„à¸™à¸‚à¸±à¸š", "à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡", "à¸—à¸°à¹€à¸šà¸µà¸¢à¸™", "à¸™à¹‰à¸³à¸¡à¸±à¸™", "à¸£à¸­à¸šà¸§à¸´à¹ˆà¸‡"]):
        return "FLEET"
    if any(k in clean for k in ["à¸ªà¸•à¹‡à¸­à¸", "à¸ªà¸•à¹Šà¸­à¸", "à¸ªà¸´à¸™à¸„à¹‰à¸²", "à¸‚à¸­à¸‡à¸«à¸¡à¸”", "à¸ˆà¸¸à¸”à¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­"]):
        return "INVENTORY"
    if any(k in clean for k in ["à¸¢à¸­à¸”à¸‚à¸²à¸¢", "à¸‚à¸²à¸¢à¸”à¸µ", "à¸šà¸´à¸¥", "à¹€à¸‡à¸´à¸™à¸ªà¸”"]):
        return "SALES"
    return None

from invoice_engine.product_setup import install as install_invoice_product_setup
install_invoice_product_setup(bot, types)

@bot.message_handler(commands=['start', 'help', 'menu'])
def send_welcome(message):
    save_subscriber(message.chat.id)
    text = (
        "ðŸ‘‹ <b>à¸ªà¸§à¸±à¸ªà¸”à¸µà¸„à¸£à¸±à¸š/à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´! à¸¢à¸´à¸™à¸”à¸µà¸•à¹‰à¸­à¸™à¸£à¸±à¸šà¸ªà¸¹à¹ˆà¸£à¸°à¸šà¸šà¸šà¸£à¸´à¸«à¸²à¸£à¸˜à¸¸à¸£à¸à¸´à¸ˆà¸­à¸±à¸ˆà¸‰à¸£à¸´à¸¢à¸° à¸£à¹‰à¸²à¸™ à¸ª.à¸šà¸£à¸´à¸à¸²à¸£ à¸—à¹ˆà¸²à¸‚à¹‰à¸²à¸¡</b> ðŸ¢âœ¨\n\n"
        "ðŸ‘¥ <b>à¸—à¸µà¸¡à¸‡à¸²à¸™ AI à¸›à¸£à¸°à¸ˆà¸³à¸£à¹‰à¸²à¸™à¸žà¸£à¹‰à¸­à¸¡à¸”à¸¹à¹à¸¥ 24 à¸Šà¸¡.:</b>\n"
        "â€¢ ðŸ‘©â€ðŸ’¼ <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ:</b> à¹€à¸¥à¸‚à¸²à¸œà¸¹à¹‰à¸ˆà¸±à¸”à¸à¸²à¸£à¸ªà¸²à¸§ à¸„à¸¸à¸¡à¸ à¸²à¸žà¸£à¸§à¸¡à¸£à¹‰à¸²à¸™, à¸šà¸£à¸´à¸à¸²à¸£à¸¥à¸¹à¸à¸„à¹‰à¸², à¸„à¸¥à¸±à¸‡à¸ªà¸´à¸™à¸„à¹‰à¸², à¸à¸­à¸‡à¸£à¸– à¹à¸¥à¸°à¸ªà¸¹à¸•à¸£à¸Šà¹ˆà¸²à¸‡ ConCal\n"
        "â€¢ ðŸ¤µâ€â™‚ï¸ <b>à¸„à¸¸à¸“à¹à¸­à¸£à¸´à¸„:</b> à¸ªà¸¡à¸¸à¸«à¹Œà¸šà¸±à¸à¸Šà¸µà¸¡à¸²à¸”à¹€à¸‚à¹‰à¸¡ <i>'à¸•à¸±à¸§à¹€à¸¥à¸‚à¹„à¸¡à¹ˆà¹€à¸„à¸¢à¹‚à¸à¸«à¸'</i> à¸„à¸¸à¸¡à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸ˆà¸£à¸´à¸‡, à¸•à¹‰à¸™à¸—à¸¸à¸™, à¸à¸³à¹„à¸£ GP, à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰, à¸›à¸´à¸”à¸à¸° à¹à¸¥à¸°à¸ à¸²à¸©à¸µà¸ªà¸£à¸£à¸žà¸²à¸à¸£\n"
        "â€¢ ðŸ§  <b>Mem0 Long-Term Memory:</b> à¸£à¸°à¸šà¸šà¸„à¸§à¸²à¸¡à¸ˆà¸³à¸£à¸°à¸¢à¸°à¸¢à¸²à¸§ à¸ˆà¸”à¸ˆà¸³à¸„à¸³à¸ªà¸±à¹ˆà¸‡à¹à¸¥à¸°à¸„à¸§à¸²à¸¡à¸Šà¸­à¸šà¸‚à¸­à¸‡à¸žà¸µà¹ˆà¸•à¸´à¹„à¸”à¹‰à¸•à¸¥à¸­à¸”à¹„à¸›\n\n"
        "ðŸŽ›ï¸ <b>à¸„à¸³à¸ªà¸±à¹ˆà¸‡à¸ªà¸¥à¸±à¸šà¸ªà¸¡à¸­à¸‡ AI (Model Switcher):</b>\n"
        "â€¢ <code>m1</code> à¸«à¸£à¸·à¸­ <code>/m1</code> : ðŸ  Local Ollama (Qwen 2.5 à¹ƒà¸™à¸£à¹‰à¸²à¸™ 100%)\n"
        "â€¢ <code>m2</code> à¸«à¸£à¸·à¸­ <code>/m2</code> : â˜ï¸ Google Gemini (à¸„à¸´à¸”à¸§à¸´à¹€à¸„à¸£à¸²à¸°à¸«à¹Œà¸¥à¸¶à¸ à¸ªà¹à¸à¸™à¸£à¸¹à¸›)\n"
        "â€¢ <code>m3</code> à¸«à¸£à¸·à¸­ <code>/m3</code> : âš¡ NVIDIA NIM (Llama 3.2 à¸•à¸­à¸šà¸‰à¸±à¸šà¹„à¸§ à¸Ÿà¸£à¸µà¹„à¸¡à¹ˆà¸ˆà¸³à¸à¸±à¸”)\n"
        "â€¢ <code>m0</code> à¸«à¸£à¸·à¸­ <code>/m0</code> : ðŸ”„ à¸£à¸µà¹€à¸‹à¹‡à¸•à¸à¸¥à¸±à¸šà¹€à¸›à¹‡à¸™à¹‚à¸«à¸¡à¸” Hybrid à¸›à¸à¸•à¸´\n\n"
        "ðŸ“Š <b>à¸„à¸§à¸²à¸¡à¸ªà¸²à¸¡à¸²à¸£à¸–à¸žà¸£à¹‰à¸­à¸¡à¹ƒà¸Šà¹‰:</b>\n"
        "â€¢ à¸¢à¸­à¸”à¸‚à¸²à¸¢, à¸à¸³à¹„à¸£-à¸•à¹‰à¸™à¸—à¸¸à¸™, à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰, à¸„à¸´à¸§à¸‡à¸²à¸™à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡, à¸£à¸– 5 à¸„à¸±à¸™, à¸žà¸™à¸±à¸à¸‡à¸²à¸™ HR, à¸£à¸²à¸¢à¸ˆà¹ˆà¸²à¸¢, à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œ, à¸ à¸²à¸©à¸µ/VAT\n"
        "â€¢ à¹€à¸›à¸´à¸”à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­ (PO Draft) à¸¥à¸‡à¸£à¸°à¸šà¸šà¸ªà¸•à¹‡à¸­à¸à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™à¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´\n"
        "â€¢ à¸ªà¸­à¸™à¸„à¸§à¸²à¸¡à¸ˆà¸³à¹ƒà¸«à¸¡à¹ˆà¹„à¸”à¹‰à¸‡à¹ˆà¸²à¸¢à¹† à¹€à¸žà¸µà¸¢à¸‡à¸žà¸´à¸¡à¸žà¹Œ: <i>'à¸ˆà¸³à¹„à¸§à¹‰à¸§à¹ˆà¸²...'</i> à¸«à¸£à¸·à¸­ <i>'à¸šà¸±à¸™à¸—à¸¶à¸à¸§à¹ˆà¸²...'</i>\n\n"
        "<i>à¸žà¸µà¹ˆà¸•à¸´à¸•à¹‰à¸­à¸‡à¸à¸²à¸£à¸”à¸¹à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸­à¸°à¹„à¸£ à¸›à¸£à¸¶à¸à¸©à¸²à¸à¸²à¸£à¹€à¸‡à¸´à¸™ à¸«à¸£à¸·à¸­à¹ƒà¸«à¹‰à¸Šà¹ˆà¸§à¸¢à¹€à¸£à¸·à¹ˆà¸­à¸‡à¹„à¸«à¸™ à¸žà¸´à¸¡à¸žà¹Œà¸šà¸­à¸à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸£à¸±à¸š/à¸„à¸°! ðŸ˜ŠðŸ’–</i>"
    )
    bot.reply_to(message, text, parse_mode="HTML")

def create_incident_report_for_antigravity(raw_text, chat_id=None):
    """Generate structured Bug Incident Report and save for Antigravity"""
    now_str = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    file_ts = datetime.now().strftime("%Y%m%d_%H%M%S")
    clean_text = raw_text
    for pfx in ["à¹à¸ˆà¹‰à¸‡à¸™à¸²à¸¢à¸«à¸™à¹ˆà¸­à¸¢", "à¹à¸ˆà¹‰à¸‡à¸™à¸²à¸¢", "à¸šà¸­à¸à¸™à¸²à¸¢à¸«à¸™à¹ˆà¸­à¸¢", "à¸šà¸­à¸à¸™à¸²à¸¢", "à¸ªà¹ˆà¸‡à¸‡à¸²à¸™à¹ƒà¸«à¹‰à¸™à¸²à¸¢", "à¸ªà¹ˆà¸‡à¸à¸²à¸£à¸šà¹‰à¸²à¸™à¹ƒà¸«à¹‰à¸™à¸²à¸¢", "à¹à¸ˆà¹‰à¸‡à¸šà¸±à¹Šà¸", "à¸£à¸²à¸¢à¸‡à¸²à¸™à¸šà¸±à¹Šà¸", "à¸£à¸²à¸¢à¸‡à¸²à¸™à¸›à¸±à¸à¸«à¸²", "/bug", "/report", ":", "ï¼š"]:
        if clean_text.startswith(pfx):
            clean_text = clean_text[len(pfx):].strip()
    
    t_lower = clean_text.lower()
    if any(k in t_lower for k in ["pos", "à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™", "à¹à¸„à¸Šà¹€à¸Šà¸µà¸¢à¸£à¹Œ", "à¸ªà¸¥à¸´à¸›", "à¸¥à¸´à¹‰à¸™à¸Šà¸±à¸", "à¸žà¸´à¸¡à¸žà¹Œ", "à¸ˆà¸­à¸ªà¸­à¸‡", "windows", "à¸›à¸£à¸´à¸™à¸—à¹Œ", "à¸›à¸£à¸´à¹‰à¸™", "à¸‚à¸²à¸¢", "à¸šà¸´à¸¥", "à¹€à¸›à¸´à¸”à¸šà¸´à¸¥", "à¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆ", "à¸«à¸™à¹‰à¸²à¸ˆà¸­à¸‚à¸²à¸¢", "à¸ªà¸•à¹‡à¸­à¸à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™"]):
        component = "POS Desktop (Main Program)"
        target_path = "c:\\pos_desktop"
        hint = "à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹‚à¸„à¹‰à¸”à¸«à¸™à¹‰à¸²à¸•à¹ˆà¸²à¸‡ POS, à¸›à¸¥à¸±à¹Šà¸à¸­à¸´à¸™à¸à¸²à¸£à¸žà¸´à¸¡à¸žà¹Œ (PrintDataHelper), à¸«à¸£à¸·à¸­à¸à¸²à¸£à¹€à¸Šà¸·à¹ˆà¸­à¸¡à¸•à¹ˆà¸­à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹ƒà¸™ POS Desktop"
    elif any(k in t_lower for k in ["slink", "s-link", "à¹à¸­à¸›", "à¸¡à¸·à¸­à¸–à¸·à¸­", "à¸„à¸™à¸‚à¸±à¸š", "à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡", "cod", "à¸¥à¸‡à¹€à¸§à¸¥à¸²", "à¸ªà¹à¸à¸™", "gps"]):
        component = "S-Link Mobile App (Flutter Android)"
        target_path = "c:\\s_link"
        hint = "à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹‚à¸„à¹‰à¸” S-Link Mobile à¹ƒà¸™ lib/features/, à¸šà¸£à¸´à¸à¸²à¸£ SQLite à¸­à¸­à¸Ÿà¹„à¸¥à¸™à¹Œ, à¸«à¸£à¸·à¸­à¸à¸²à¸£à¸ªà¹ˆà¸‡à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸œà¹ˆà¸²à¸™ Cloudflare Tunnel"
    elif any(k in t_lower for k in ["backend", "api", "à¹€à¸‹à¸´à¸£à¹Œà¸Ÿà¹€à¸§à¸­à¸£à¹Œ", "server", "8080", "shelf"]):
        component = "Backend Shelf API Server (LXC 101)"
        target_path = "c:\\pos_desktop\\backend"
        hint = "à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸š Endpoint Controller à¹ƒà¸™ backend/lib/controllers/, à¹€à¸ªà¹‰à¸™à¸—à¸²à¸‡ API Router, à¸«à¸£à¸·à¸­ Native AOT Binary"
    elif any(k in t_lower for k in ["mysql", "à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥", "db", "à¸•à¸²à¸£à¸²à¸‡", "sql", "3306"]):
        component = "MySQL 8.0 Master Database (LXC 100)"
        target_path = "192.168.1.201:3306 (sorborikan)"
        hint = "à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹‚à¸„à¸£à¸‡à¸ªà¸£à¹‰à¸²à¸‡à¸•à¸²à¸£à¸²à¸‡, à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸‚à¸±à¸”à¹à¸¢à¹‰à¸‡, Foreign Key, à¸«à¸£à¸·à¸­ Index à¹ƒà¸™ MySQL"
    else:
        component = "General System Ecosystem"
        target_path = "c:\\pos_desktop & c:\\s_link"
        hint = "à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸à¸²à¸£à¸ªà¸·à¹ˆà¸­à¸ªà¸²à¸£à¸£à¸°à¸«à¸§à¹ˆà¸²à¸‡à¹‚à¸›à¸£à¹à¸à¸£à¸¡à¹à¸¥à¸°à¸šà¸±à¸™à¸—à¸¶à¸à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”à¹ƒà¸™à¸£à¸°à¸šà¸š"

    report_md = f"""# ðŸš¨ Incident Report from à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ AI Assistant (LXC 104)

- **Timestamp:** {now_str}
- **Reported By:** à¸žà¸µà¹ˆà¸•à¸´ (Telegram Chat ID: {chat_id})
- **System Component:** `{component}`
- **Target Repository/Path:** `{target_path}`

---

## ðŸ“ à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”à¸›à¸±à¸à¸«à¸²à¸—à¸µà¹ˆà¹„à¸”à¹‰à¸£à¸±à¸šà¹à¸ˆà¹‰à¸‡ (Issue Description)
> {clean_text}

## ðŸ” à¸à¸²à¸£à¸§à¸´à¹€à¸„à¸£à¸²à¸°à¸«à¹Œà¹€à¸šà¸·à¹‰à¸­à¸‡à¸•à¹‰à¸™à¸ˆà¸²à¸à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ (Preliminary Analysis)
- **à¸ˆà¸¸à¸”à¸—à¸µà¹ˆà¸„à¸²à¸”à¸§à¹ˆà¸²à¹€à¸à¸µà¹ˆà¸¢à¸§à¸‚à¹‰à¸­à¸‡:** {hint}
- **à¸ªà¸–à¸²à¸™à¸°:** à¸£à¸­ Antigravity à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹€à¸Šà¸´à¸‡à¸¥à¸¶à¸à¹à¸¥à¸°à¹à¸à¹‰à¹„à¸‚

---

## ðŸ› ï¸ Actionable Prompt à¸ªà¸³à¸«à¸£à¸±à¸šà¸ªà¹ˆà¸‡à¸•à¹ˆà¸­à¹ƒà¸«à¹‰ Antigravity:
```text
@Antigravity à¸à¸£à¸¸à¸“à¸²à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹à¸¥à¸°à¹à¸à¹‰à¹„à¸‚à¸›à¸±à¸à¸«à¸²:
"{clean_text}"
à¸£à¸°à¸šà¸šà¸—à¸µà¹ˆà¹€à¸à¸µà¹ˆà¸¢à¸§à¸‚à¹‰à¸­à¸‡: {component} (à¸žà¸²à¸˜: {target_path})
à¸„à¸³à¹à¸™à¸°à¸™à¸³à¹€à¸šà¸·à¹‰à¸­à¸‡à¸•à¹‰à¸™: {hint}
```
"""
    try:
        os.makedirs("/opt/smartpos_ai/bug_reports", exist_ok=True)
        report_file = f"/opt/smartpos_ai/bug_reports/incident_{file_ts}.md"
        latest_file = "/opt/smartpos_ai/bug_reports/latest_incident.md"
        with open(report_file, "w", encoding="utf-8") as f:
            f.write(report_md)
        with open(latest_file, "w", encoding="utf-8") as f:
            f.write(report_md)
    except Exception as e:
        logger.error(f"Error saving bug report: {e}")

    return {
        "file_ts": file_ts,
        "component": component,
        "clean_text": clean_text,
        "hint": hint,
        "target_path": target_path
    }

def parse_intent_with_gemini_reader(user_text, chat_id=None):
    """
    Air-Gapped Dual-Brain Intent Parser:
    Uses Gemini 3.8 Flash Cloud ONLY to parse raw Thai natural language into structured intent.
    ZERO store data, zero numbers, and zero private customer data is sent to cloud.
    Returns structured JSON:
    {
        "thought": "brief reason",
        "intent": "TEACH_MEMORY" | "DATABASE_QUERY" | "CONCAL" | "SMART_ORDER" | "PO_DRAFT" | "SERVER_STATUS" | "NEWS_WEATHER" | "GENERAL_CHAT",
        "target": "e.g. SALES, DEBTOR, STOCK, PO_HISTORY, PAINT_PRICE, TINTING",
        "normalized_query": "clean unambiguous Thai prompt for local Qwen 14B",
        "fact_content": "fact to remember if TEACH_MEMORY",
        "persona": "JENNIE" | "ERIC"
    }
    """
    if not GEMINI_API_KEY or not user_text:
        return None
    
    clean_text = user_text.strip()
    # Fast bypass if very short trivial word
    if len(clean_text) <= 2:
        return None
        
    system_prompt = """à¸„à¸¸à¸“à¸„à¸·à¸­ Semantic Intent Parser à¸œà¸¹à¹‰à¹€à¸Šà¸µà¹ˆà¸¢à¸§à¸Šà¸²à¸à¸ à¸²à¸©à¸²à¹„à¸—à¸¢ à¸›à¸£à¸°à¸ˆà¸³à¸£à¸°à¸šà¸š AI "à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ" à¹à¸¥à¸° "à¸„à¸¸à¸“à¹à¸­à¸£à¸´à¸„" à¸£à¹‰à¸²à¸™à¸§à¸±à¸ªà¸”à¸¸à¸à¹ˆà¸­à¸ªà¸£à¹‰à¸²à¸‡ à¸ª.à¸šà¸£à¸´à¸à¸²à¸£ à¸—à¹ˆà¸²à¸‚à¹‰à¸²à¸¡
à¸«à¸™à¹‰à¸²à¸—à¸µà¹ˆà¸‚à¸­à¸‡à¸„à¸¸à¸“à¸¡à¸µà¹€à¸žà¸µà¸¢à¸‡à¸­à¸¢à¹ˆà¸²à¸‡à¹€à¸”à¸µà¸¢à¸§: "à¸­à¹ˆà¸²à¸™à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¸—à¸µà¹ˆà¸œà¸¹à¹‰à¸šà¸£à¸´à¸«à¸²à¸£ (à¸žà¸µà¹ˆà¸•à¸´) à¸žà¸´à¸¡à¸žà¹Œà¹€à¸‚à¹‰à¸²à¸¡à¸² à¹à¸¥à¸°à¸ˆà¸³à¹à¸™à¸à¹€à¸ˆà¸•à¸™à¸²à¸—à¸µà¹ˆà¹à¸—à¹‰à¸ˆà¸£à¸´à¸‡ (Intent) à¹ƒà¸«à¹‰à¸Šà¸±à¸”à¹€à¸ˆà¸™à¸—à¸µà¹ˆà¸ªà¸¸à¸”"
à¸«à¹‰à¸²à¸¡à¸•à¸­à¸šà¸„à¸³à¸–à¸²à¸¡à¹€à¸­à¸‡à¹€à¸”à¹‡à¸”à¸‚à¸²à¸” à¸ˆà¸‡à¸§à¸´à¹€à¸„à¸£à¸²à¸°à¸«à¹Œà¹à¸¥à¸°à¸•à¸­à¸šà¸à¸¥à¸±à¸šà¹€à¸›à¹‡à¸™ JSON format à¹€à¸—à¹ˆà¸²à¸™à¸±à¹‰à¸™ à¹‚à¸”à¸¢à¸¡à¸µà¹‚à¸„à¸£à¸‡à¸ªà¸£à¹‰à¸²à¸‡à¸”à¸±à¸‡à¸™à¸µà¹‰:
{
  "thought": "à¹€à¸«à¸•à¸¸à¸œà¸¥à¸ªà¸±à¹‰à¸™à¹† à¸§à¹ˆà¸²à¸žà¸µà¹ˆà¸•à¸´à¸•à¹‰à¸­à¸‡à¸à¸²à¸£à¸­à¸°à¹„à¸£",
  "intent": "TEACH_MEMORY" | "DATABASE_QUERY" | "CONCAL" | "SMART_ORDER" | "PO_DRAFT" | "SERVER_STATUS" | "NEWS_WEATHER" | "GENERAL_CHAT",
  "target": "SALES | DEBTOR | STOCK | SUPPLIER | PO_HISTORY | CASHFLOW | EXPENSE | FLEET | ATTENDANCE | OTHER",
  "normalized_query": "à¸„à¸³à¸–à¸²à¸¡à¸ à¸²à¸©à¸²à¹„à¸—à¸¢à¸—à¸µà¹ˆà¸à¸£à¸°à¸Šà¸±à¸š à¸Šà¸±à¸”à¹€à¸ˆà¸™ à¸•à¸±à¸”à¸„à¸³à¸ªà¸±à¸šà¸ªà¸™à¸­à¸­à¸ à¹€à¸žà¸·à¹ˆà¸­à¹ƒà¸«à¹‰ AI à¸ à¸²à¸¢à¹ƒà¸™à¸£à¹‰à¸²à¸™à¸›à¸£à¸°à¸¡à¸§à¸¥à¸œà¸¥à¸•à¹ˆà¸­à¹„à¸”à¹‰à¸‡à¹ˆà¸²à¸¢à¸—à¸µà¹ˆà¸ªà¸¸à¸”",
  "fact_content": "à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¸«à¸£à¸·à¸­à¸à¸Žà¸—à¸µà¹ˆà¸•à¹‰à¸­à¸‡à¸ˆà¸”à¸ˆà¸³ (à¹€à¸‰à¸žà¸²à¸°à¹€à¸¡à¸·à¹ˆà¸­ intent à¹€à¸›à¹‡à¸™ TEACH_MEMORY)",
  "persona": "JENNIE" | "ERIC"
}

à¹€à¸à¸“à¸‘à¹Œà¸à¸²à¸£à¸•à¸±à¸”à¸ªà¸´à¸™à¹ƒà¸ˆ:
1. "TEACH_MEMORY": à¸žà¸µà¹ˆà¸•à¸´à¸à¸³à¸¥à¸±à¸‡à¸ªà¸±à¹ˆà¸‡à¸ªà¸­à¸™à¸„à¸§à¸²à¸¡à¸ˆà¸³ à¸«à¸£à¸·à¸­à¸šà¸­à¸à¹ƒà¸«à¹‰à¸ˆà¸³à¸à¸Ž/à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹ƒà¸«à¸¡à¹ˆ à¹€à¸Šà¹ˆà¸™ "à¸ˆà¸³à¹„à¸§à¹‰à¸§à¹ˆà¸²...", "à¸šà¸±à¸™à¸—à¸¶à¸à¸§à¹ˆà¸²...", "à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢...", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¸§à¹ˆà¸²...", "à¸•à¹ˆà¸­à¹„à¸›à¸™à¸µà¹‰à¸–à¹‰à¸²..." -> à¹ƒà¸«à¹‰à¸ˆà¸±à¸”à¹€à¸›à¹‡à¸™ TEACH_MEMORY à¹€à¸ªà¸¡à¸­ à¸«à¹‰à¸²à¸¡à¹„à¸›à¸ˆà¸±à¸”à¹€à¸›à¹‡à¸™ DATABASE_QUERY à¹à¸¡à¹‰à¸ˆà¸°à¸¡à¸µà¸„à¸³à¸§à¹ˆà¸²à¸£à¸²à¸„à¸² à¸—à¸¸à¸™ à¸«à¸£à¸·à¸­à¸ªà¸µà¸à¹‡à¸•à¸²à¸¡! à¸ªà¸à¸±à¸” fact_content à¸­à¸­à¸à¸¡à¸²à¹ƒà¸«à¹‰à¸ªà¸°à¸­à¸²à¸”
2. "DATABASE_QUERY": à¸žà¸µà¹ˆà¸•à¸´à¸•à¹‰à¸­à¸‡à¸à¸²à¸£à¸”à¸¹à¸‚à¹‰à¸­à¸¡à¸¹à¸¥/à¸•à¸±à¸§à¹€à¸¥à¸‚à¸ˆà¸£à¸´à¸‡à¸‚à¸­à¸‡à¸£à¹‰à¸²à¸™ à¹€à¸Šà¹ˆà¸™ à¸¢à¸­à¸”à¸‚à¸²à¸¢, à¸«à¸™à¸µà¹‰, à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰, à¸ªà¸•à¹‡à¸­à¸, à¸ªà¸´à¸™à¸„à¹‰à¸²à¸‚à¸²à¸¢à¸”à¸µ, à¸•à¹‰à¸™à¸—à¸¸à¸™, à¸à¸³à¹„à¸£, à¸„à¹ˆà¸²à¹ƒà¸Šà¹‰à¸ˆà¹ˆà¸²à¸¢, à¸›à¸£à¸°à¸§à¸±à¸•à¸´à¸šà¸´à¸¥, à¸›à¸£à¸°à¸§à¸±à¸•à¸´à¸à¸²à¸£à¸›à¸£à¸±à¸šà¸£à¸²à¸„à¸², à¸„à¸™à¹€à¸‚à¹‰à¸²à¸‡à¸²à¸™, à¸£à¸­à¸šà¸§à¸´à¹ˆà¸‡à¸£à¸–
3. "CONCAL": à¸žà¸µà¹ˆà¸•à¸´à¸–à¸²à¸¡à¸ªà¸¹à¸•à¸£à¸„à¸³à¸™à¸§à¸“à¸Šà¹ˆà¸²à¸‡à¸§à¸±à¸ªà¸”à¸¸à¸à¹ˆà¸­à¸ªà¸£à¹‰à¸²à¸‡ ConCal V19 à¹€à¸Šà¹ˆà¸™ à¹€à¸—à¸žà¸·à¹‰à¸™à¸à¸µà¹ˆà¸„à¸´à¸§, à¸›à¸¹à¸™à¸à¸µà¹ˆà¸–à¸¸à¸‡, à¸à¹ˆà¸­à¸­à¸´à¸, à¸à¹‰à¸²à¹€à¸žà¸”à¸²à¸™, à¸«à¸¥à¸±à¸‡à¸„à¸², à¸—à¸²à¸ªà¸µ
4. "SMART_ORDER": à¸¥à¸¹à¸à¸„à¹‰à¸²à¸ªà¸±à¹ˆà¸‡à¸‚à¸­à¸‡ à¸«à¸£à¸·à¸­à¸žà¸µà¹ˆà¸•à¸´à¸•à¹‰à¸­à¸‡à¸à¸²à¸£à¹€à¸›à¸´à¸”à¸šà¸´à¸¥/à¸—à¸³à¹ƒà¸šà¹€à¸ªà¸™à¸­à¸£à¸²à¸„à¸² POS à¹€à¸Šà¹ˆà¸™ "à¸›à¸¹à¸™ 10 à¸–à¸¸à¸‡ à¸ªà¹ˆà¸‡à¸Šà¹ˆà¸²à¸‡à¸¨à¸±à¸à¸”à¸´à¹Œ", "à¹€à¸›à¸´à¸”à¸­à¸­à¹€à¸”à¸­à¸£à¹Œ..."
5. "PO_DRAFT": à¸žà¸µà¹ˆà¸•à¸´à¸ªà¸±à¹ˆà¸‡à¹ƒà¸«à¹‰à¸£à¸°à¸šà¸šà¹€à¸›à¸´à¸”à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¸ªà¸´à¸™à¸„à¹‰à¸²à¸‚à¸²à¸”à¸ªà¸•à¹‡à¸­à¸à¹€à¸‚à¹‰à¸² POS à¹€à¸Šà¹ˆà¸™ "à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¸ªà¸´à¸™à¸„à¹‰à¸²à¸‚à¸²à¸”à¸ªà¸•à¹‡à¸­à¸", "à¹€à¸›à¸´à¸” PO à¹ƒà¸«à¹‰à¸«à¸™à¹ˆà¸­à¸¢"
6. "SERVER_STATUS": à¸žà¸µà¹ˆà¸•à¸´à¸–à¸²à¸¡à¸ªà¸–à¸²à¸™à¸°à¸®à¸²à¸£à¹Œà¸”à¹à¸§à¸£à¹Œ à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸”à¸´à¸ªà¸à¹Œ à¹à¸£à¸¡ à¹‚à¸«à¸¥à¸” à¸«à¸£à¸·à¸­à¸ªà¸–à¸²à¸™à¸° Proxmox
7. "NEWS_WEATHER": à¸žà¸µà¹ˆà¸•à¸´à¸–à¸²à¸¡à¸‚à¹ˆà¸²à¸§à¸ªà¸²à¸£à¸£à¸­à¸šà¹‚à¸¥à¸ à¸ªà¸‡à¸„à¸£à¸²à¸¡ à¹€à¸¨à¸£à¸©à¸à¸à¸´à¸ˆ à¸£à¸²à¸„à¸²à¸™à¹‰à¸³à¸¡à¸±à¸™ à¸«à¸£à¸·à¸­à¸ªà¸ à¸²à¸žà¸­à¸²à¸à¸²à¸¨
8. "GENERAL_CHAT": à¸„à¸³à¸—à¸±à¸à¸—à¸²à¸¢ à¸–à¸²à¸¡à¹„à¸–à¹ˆ à¸«à¸£à¸·à¸­à¸‚à¸­à¸„à¸³à¸›à¸£à¸¶à¸à¸©à¸²à¹€à¸Šà¸´à¸‡à¸à¸¥à¸¢à¸¸à¸—à¸˜à¹Œà¸—à¸±à¹ˆà¸§à¹„à¸›

à¸ªà¸³à¸«à¸£à¸±à¸š persona: à¸–à¹‰à¸²à¸–à¸²à¸¡à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸šà¸±à¸à¸Šà¸µ à¸à¸²à¸£à¹€à¸‡à¸´à¸™ à¸à¸³à¹„à¸£à¸¥à¸¶à¸à¹† à¸ à¸²à¸©à¸µ à¸«à¸£à¸·à¸­à¸¡à¸µà¸„à¸³à¸§à¹ˆà¸²à¹à¸­à¸£à¸´à¸„ à¹ƒà¸«à¹‰à¹€à¸¥à¸·à¸­à¸ "ERIC" à¸™à¸­à¸à¸™à¸±à¹‰à¸™à¹€à¸¥à¸·à¸­à¸ "JENNIE"
à¸•à¸­à¸šà¹€à¸‰à¸žà¸²à¸° JSON à¹€à¸—à¹ˆà¸²à¸™à¸±à¹‰à¸™ à¸«à¹‰à¸²à¸¡à¹ƒà¸ªà¹ˆ markdown block à¸«à¸£à¸·à¸­à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¸­à¸·à¹ˆà¸™à¸™à¸­à¸à¹€à¸«à¸™à¸·à¸­à¸ˆà¸²à¸ JSON"""

    try:
        raw_res = call_gemini_api(clean_text, system_instruction=system_prompt, max_output_tokens=1024, is_json=True)
        if raw_res:
            m = re.search(r'\{.*\}', raw_res, re.DOTALL)
            clean_json = m.group(0) if m else raw_res.strip()
            parsed = json.loads(clean_json)
            if isinstance(parsed, dict) and "intent" in parsed:
                logger.info(f"Gemini Intent Reader success: {parsed.get('intent')} (thought: {parsed.get('thought')})")
                return parsed
    except Exception as e:
        logger.warning(f"Gemini Intent Reader parse error: {e}")
    return None

@bot.message_handler(func=lambda message: True)
def handle_all_messages(message):
    chat_id = message.chat.id
    save_subscriber(chat_id)
    text = message.text.strip()
    for mention in ["@mtclaw318_bot", "@mtais_bot"]:
        text = text.replace(mention, "").strip()
    
    if not text:
        return
        
    # Map slash commands to conversational queries
    command_mapping = {
        "/sales": "à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸§à¸±à¸™à¸™à¸µà¹‰",
        "/cashflow": "à¸à¸£à¸°à¹à¸ªà¹€à¸‡à¸´à¸™à¸ªà¸”à¸‚à¸­à¸‡à¸—à¸µà¹ˆà¸£à¹‰à¸²à¸™à¸—à¸±à¹‰à¸‡à¸›à¸µà¸™à¸µà¹‰à¸­à¸¢à¸¹à¹ˆà¸—à¸µà¹ˆà¹€à¸—à¹ˆà¸²à¹„à¸«à¸£à¹ˆ",
        "/debt": "à¸¢à¸­à¸”à¸«à¸™à¸µà¹‰à¸£à¸§à¸¡à¸—à¸±à¹‰à¸‡à¸«à¸¡à¸”à¸‚à¸­à¸‡à¸£à¹‰à¸²à¸™à¹€à¸—à¹ˆà¸²à¹„à¸«à¸£à¹ˆ",
        "/supplier": "à¸¢à¸­à¸”à¹€à¸ˆà¹‰à¸²à¸«à¸™à¸µà¹‰à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œ",
        "/stock": "à¸ªà¸´à¸™à¸„à¹‰à¸²à¸‚à¸²à¸”à¸ªà¸•à¹‡à¸­à¸à¸¡à¸µà¸­à¸°à¹„à¸£à¸šà¹‰à¸²à¸‡",
        "/bestday": "à¸§à¸±à¸™à¹„à¸«à¸™à¸‚à¸²à¸¢à¸‚à¸­à¸‡à¸”à¸µà¸—à¸µà¹ˆà¸ªà¸¸à¸”à¹ƒà¸™à¹à¸•à¹ˆà¸¥à¸°à¸ªà¸±à¸›à¸”à¸²à¸«à¹Œ",
        "/bestmonth": "à¹€à¸”à¸·à¸­à¸™à¹„à¸«à¸™à¸‚à¸²à¸¢à¸”à¸µ",
        "/peakhours": "à¸Šà¹ˆà¸§à¸‡à¹€à¸§à¸¥à¸²à¹„à¸«à¸™à¸‚à¸²à¸¢à¸”à¸µà¸—à¸µà¹ˆà¸ªà¸¸à¸”",
    }
    cmd_lower = text.lower().split()[0]
    if cmd_lower in command_mapping:
        text = command_mapping[cmd_lower]

    clean_lower = text.strip().lower()

    # 0.0 AI Model Switcher Commands (m1, m2, m3, m0, reset)
    if clean_lower in ["m1", "/m1"]:
        USER_MODEL_MODE[chat_id] = "LOCAL"
        bot.reply_to(message,
            "ðŸ  <b>à¸ªà¸¥à¸±à¸šà¹€à¸›à¹‡à¸™à¹‚à¸«à¸¡à¸” [M1: Local Ollama] à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b>\n\n"
            "â€¢ à¹‚à¸¡à¹€à¸”à¸¥: <code>Qwen 2.5 (14B/7B) On-Premise</code> ðŸ”’\n"
            "â€¢ à¸à¸²à¸£à¸—à¸³à¸‡à¸²à¸™: à¸›à¸£à¸°à¸¡à¸§à¸¥à¸œà¸¥à¹ƒà¸™à¹€à¸‹à¸´à¸£à¹Œà¸Ÿà¹€à¸§à¸­à¸£à¹Œà¸£à¹‰à¸²à¸™ 100% à¸›à¸¥à¸­à¸”à¸ à¸±à¸¢ à¹„à¸¡à¹ˆà¸ªà¹ˆà¸‡à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸­à¸­à¸à¹€à¸™à¹‡à¸•\n"
            "<i>(à¸žà¸´à¸¡à¸žà¹Œ m0 à¹€à¸žà¸·à¹ˆà¸­à¸à¸¥à¸±à¸šà¸ªà¸¹à¹ˆà¹‚à¸«à¸¡à¸”à¸­à¸­à¹‚à¸•à¹‰à¸›à¸à¸•à¸´à¸„à¹ˆà¸°)</i>",
            parse_mode="HTML"
        )
        return

    if clean_lower in ["m2", "/m2"]:
        USER_MODEL_MODE[chat_id] = "GEMINI"
        bot.reply_to(message,
            "â˜ï¸ <b>à¸ªà¸¥à¸±à¸šà¹€à¸›à¹‡à¸™à¹‚à¸«à¸¡à¸” [M2: Google Gemini] à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b>\n\n"
            "â€¢ à¹‚à¸¡à¹€à¸”à¸¥: <code>Gemini 3.8 / 3.7 Flash Cloud</code> ðŸš€\n"
            "â€¢ à¸à¸²à¸£à¸—à¸³à¸‡à¸²à¸™: à¸§à¸´à¹€à¸„à¸£à¸²à¸°à¸«à¹Œà¸£à¸°à¸”à¸±à¸šà¸ªà¸¹à¸‡ à¸ªà¹à¸à¸™à¸£à¸¹à¸›à¸ à¸²à¸ž à¹à¸¡à¹ˆà¸ªà¸µ à¹à¸¥à¸°à¸„à¸§à¸²à¸¡à¸£à¸¹à¹‰à¸£à¸­à¸šà¹‚à¸¥à¸\n"
            "<i>(à¸žà¸´à¸¡à¸žà¹Œ m0 à¹€à¸žà¸·à¹ˆà¸­à¸à¸¥à¸±à¸šà¸ªà¸¹à¹ˆà¹‚à¸«à¸¡à¸”à¸­à¸­à¹‚à¸•à¹‰à¸›à¸à¸•à¸´à¸„à¹ˆà¸°)</i>",
            parse_mode="HTML"
        )
        return

    if clean_lower in ["m3", "/m3"]:
        USER_MODEL_MODE[chat_id] = "NVIDIA"
        bot.reply_to(message,
            "âš¡ <b>à¸ªà¸¥à¸±à¸šà¹€à¸›à¹‡à¸™à¹‚à¸«à¸¡à¸” [M3: NVIDIA NIM Free] à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b>\n\n"
            "â€¢ à¹‚à¸¡à¹€à¸”à¸¥: <code>Meta Llama 3.2 (11B) Cloud NIM</code> ðŸ’¨\n"
            "â€¢ à¸à¸²à¸£à¸—à¸³à¸‡à¸²à¸™: à¸›à¸£à¸°à¸¡à¸§à¸¥à¸œà¸¥à¸‰à¸±à¸šà¹„à¸§ à¹‚à¸„à¸§à¸•à¹‰à¸²à¸Ÿà¸£à¸µ 40 à¸„à¸£à¸±à¹‰à¸‡/à¸™à¸²à¸—à¸µ\n"
            "<i>(à¸žà¸´à¸¡à¸žà¹Œ m0 à¹€à¸žà¸·à¹ˆà¸­à¸à¸¥à¸±à¸šà¸ªà¸¹à¹ˆà¹‚à¸«à¸¡à¸”à¸­à¸­à¹‚à¸•à¹‰à¸›à¸à¸•à¸´à¸„à¹ˆà¸°)</i>",
            parse_mode="HTML"
        )
        return

    if clean_lower in ["m0", "/m0", "reset", "/reset", "auto", "/auto", "à¸¢à¸à¹€à¸¥à¸´à¸à¹‚à¸¡à¹€à¸”à¸¥"]:
        USER_MODEL_MODE.pop(chat_id, None)
        bot.reply_to(message,
            "ðŸ”„ <b>à¸£à¸µà¹€à¸‹à¹‡à¸•à¸à¸¥à¸±à¸šà¹€à¸›à¹‡à¸™ [à¹‚à¸«à¸¡à¸”à¸›à¸à¸•à¸´ Hybrid à¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´] à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¸„à¹ˆà¸°!</b> ðŸ’–\n\n"
            "â€¢ à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸£à¹‰à¸²à¸™/SQL/à¸¢à¸­à¸”à¸‚à¸²à¸¢/à¸ªà¸•à¹‡à¸­à¸/ConCal âž¡ï¸ Local Ollama 100%\n"
            "â€¢ à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸—à¸±à¹ˆà¸§à¹„à¸›/à¸ªà¸£à¸¸à¸›à¸‚à¹ˆà¸²à¸§à¹€à¸Šà¹‰à¸²/à¸„à¸§à¸²à¸¡à¸£à¸¹à¹‰à¸£à¸­à¸šà¹‚à¸¥à¸ âž¡ï¸ NVIDIA NIM & Gemini à¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´à¸„à¹ˆà¸°",
            parse_mode="HTML"
        )
        return

    # Check for one-shot model prefix (e.g. "m1 à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸§à¸±à¸™à¸™à¸µà¹‰", "m2 à¹€à¸‚à¸µà¸¢à¸™à¸à¸¥à¸­à¸™à¸‚à¸²à¸¢à¸‚à¸­à¸‡", "m3 à¸‚à¹ˆà¸²à¸§à¸˜à¸¸à¸£à¸à¸´à¸ˆ")
    one_shot_mode = None
    m_match = re.match(r'^/?(m[0-3])\s+(.+)$', text, re.IGNORECASE)
    if m_match:
        m_tag = m_match.group(1).lower().replace('/', '')
        text = m_match.group(2).strip()
        clean_lower = text.lower()
        if m_tag == 'm1':
            one_shot_mode = 'LOCAL'
        elif m_tag == 'm2':
            one_shot_mode = 'GEMINI'
        elif m_tag == 'm3':
            one_shot_mode = 'NVIDIA'
        elif m_tag == 'm0':
            one_shot_mode = None

    current_mode = one_shot_mode if one_shot_mode is not None else USER_MODEL_MODE.get(chat_id)

    # 0.08 Bug Report & Handoff to Antigravity (à¹à¸ˆà¹‰à¸‡à¸™à¸²à¸¢, à¹à¸ˆà¹‰à¸‡à¸šà¸±à¹Šà¸, à¸ªà¹ˆà¸‡à¸‡à¸²à¸™à¹ƒà¸«à¹‰à¸™à¸²à¸¢, /bug, /report)
    is_bug_report = any(clean_lower.startswith(k) for k in [
        "à¹à¸ˆà¹‰à¸‡à¸™à¸²à¸¢", "à¸šà¸­à¸à¸™à¸²à¸¢", "à¸ªà¹ˆà¸‡à¸‡à¸²à¸™à¹ƒà¸«à¹‰à¸™à¸²à¸¢", "à¸ªà¹ˆà¸‡à¸à¸²à¸£à¸šà¹‰à¸²à¸™à¹ƒà¸«à¹‰à¸™à¸²à¸¢", 
        "à¹à¸ˆà¹‰à¸‡à¸šà¸±à¹Šà¸", "à¸£à¸²à¸¢à¸‡à¸²à¸™à¸šà¸±à¹Šà¸", "à¸£à¸²à¸¢à¸‡à¸²à¸™à¸›à¸±à¸à¸«à¸²", "/bug", "/report"
    ]) or any(k in clean_lower for k in [
        "à¹à¸ˆà¹‰à¸‡à¸™à¸²à¸¢à¸«à¸™à¹ˆà¸­à¸¢", "à¸šà¸­à¸à¸™à¸²à¸¢à¸«à¸™à¹ˆà¸­à¸¢", "à¸ªà¹ˆà¸‡à¹ƒà¸«à¹‰à¸™à¸²à¸¢à¹à¸à¹‰", "à¸šà¸±à¸™à¸—à¸¶à¸à¸šà¸±à¹Šà¸à¹ƒà¸«à¹‰à¸™à¸²à¸¢", "à¸ªà¹ˆà¸‡à¸šà¸±à¹Šà¸à¹ƒà¸«à¹‰à¸™à¸²à¸¢"
    ])
    
    if is_bug_report:
        info = create_incident_report_for_antigravity(text, chat_id)
        reply_msg = (
            f"ðŸš¨ <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸šà¸±à¸™à¸—à¸¶à¸à¸£à¸²à¸¢à¸‡à¸²à¸™à¸›à¸±à¸à¸«à¸²à¹à¸¥à¸°à¹€à¸•à¸£à¸µà¸¢à¸¡à¸„à¸³à¸ªà¸±à¹ˆà¸‡à¹ƒà¸«à¹‰à¸™à¸²à¸¢ (Antigravity) à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¸„à¹ˆà¸°!</b> ðŸ“âœ¨\n\n"
            f"â€¢ ðŸ“‚ <b>à¹„à¸Ÿà¸¥à¹Œà¸£à¸²à¸¢à¸‡à¸²à¸™:</b> <code>incident_{info['file_ts']}.md</code>\n"
            f"â€¢ ðŸŽ¯ <b>à¸£à¸°à¸šà¸šà¸—à¸µà¹ˆà¹€à¸à¸µà¹ˆà¸¢à¸§à¸‚à¹‰à¸­à¸‡:</b> <b>{info['component']}</b>\n"
            f"â€¢ ðŸ“Œ <b>à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”à¸›à¸±à¸à¸«à¸²:</b> {info['clean_text']}\n"
            f"â€¢ ðŸ’¡ <b>à¸„à¸³à¹à¸™à¸°à¸™à¸³:</b> <i>{info['hint']}</i>\n\n"
            f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
            f"ðŸ‘‰ <b>à¸žà¸µà¹ˆà¸•à¸´à¹€à¸žà¸µà¸¢à¸‡à¹à¸„à¹ˆà¸šà¸­à¸ Antigravity à¸šà¸™à¸„à¸­à¸¡à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¸§à¹ˆà¸²:</b>\n"
            f"<code>à¹€à¸Šà¹‡à¸„à¸à¸²à¸£à¸šà¹‰à¸²à¸™à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸«à¸™à¹ˆà¸­à¸¢</code>\n\n"
            f"<i>à¸«à¸£à¸·à¸­à¸à¸”à¸„à¸±à¸”à¸¥à¸­à¸à¸„à¸³à¸ªà¸±à¹ˆà¸‡à¸”à¹‰à¸²à¸™à¸¥à¹ˆà¸²à¸‡à¸™à¸µà¹‰à¸ªà¹ˆà¸‡à¹ƒà¸«à¹‰à¸™à¸²à¸¢à¹„à¸”à¹‰à¸—à¸±à¸™à¸—à¸µà¸„à¹ˆà¸°:</i>\n"
            f"<code>@Antigravity à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹à¸¥à¸°à¹à¸à¹‰à¹„à¸‚: {info['clean_text']} ({info['component']})</code>"
        )
        bot.reply_to(message, reply_msg, parse_mode="HTML")
        return

    # 0.09 Quick Expense Recording ("ex 500 à¸„à¹ˆà¸²à¸™à¹‰à¸³à¸¡à¸±à¸™", "à¸£à¸ˆ 120 à¸‹à¸·à¹‰à¸­à¸«à¸¥à¸­à¸”à¹„à¸Ÿ", "ex", "à¸£à¸ˆ")
    if clean_lower in ["ex", "à¸£à¸ˆ", "/ex", "/expense"]:
        help_text = (
            "ðŸ’¸ <b>à¸§à¸´à¸˜à¸µà¸¥à¸‡à¸£à¸²à¸¢à¸à¸²à¸£à¸ˆà¹ˆà¸²à¸¢à¸”à¹ˆà¸§à¸™à¸”à¹‰à¸§à¸¢à¸£à¸«à¸±à¸ª ex à¸«à¸£à¸·à¸­ à¸£à¸ˆ à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´:</b> ðŸ’–\n\n"
            "1ï¸âƒ£ <b>à¸žà¸´à¸¡à¸žà¹Œà¸šà¸­à¸à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™à¹à¸¥à¸°à¸£à¸²à¸¢à¸à¸²à¸£ (à¹„à¸¡à¹ˆà¸•à¹‰à¸­à¸‡à¸–à¹ˆà¸²à¸¢à¸£à¸¹à¸›)</b>:\n"
            "   â€¢ <code>ex 500 à¸„à¹ˆà¸²à¸™à¹‰à¸³à¸¡à¸±à¸™à¸”à¸±à¹‰à¸¡à¹€à¸¥à¹‡à¸</code>\n"
            "   â€¢ <code>à¸£à¸ˆ 120 à¸‹à¸·à¹‰à¸­à¸«à¸¥à¸­à¸”à¹„à¸Ÿà¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™</code>\n"
            "   â€¢ <code>ex 1500 à¸„à¹ˆà¸²à¸›à¸°à¸¢à¸²à¸‡à¸£à¸–à¹€à¸„à¸£à¸™</code>\n"
            "   â€¢ <code>à¸£à¸ˆ à¸„à¹ˆà¸²à¸‹à¹ˆà¸­à¸¡à¸—à¹ˆà¸­ 350</code>\n\n"
            "2ï¸âƒ£ <b>à¸ªà¹ˆà¸‡à¸£à¸¹à¸›à¸ªà¸¥à¸´à¸›à¹‚à¸­à¸™à¹€à¸‡à¸´à¸™ à¸«à¸£à¸·à¸­ à¸šà¸´à¸¥à¹€à¸‡à¸´à¸™à¸ªà¸”</b>:\n"
            "   â€¢ à¸ªà¹ˆà¸‡à¸£à¸¹à¸›à¸ à¸²à¸žà¸žà¸£à¹‰à¸­à¸¡à¹à¸„à¸›à¸Šà¸±à¹ˆà¸™ <code>ex</code> à¸«à¸£à¸·à¸­ <code>à¸£à¸ˆ</code>\n"
            "   â€¢ à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸ˆà¸°à¹ƒà¸Šà¹‰ AI à¸ªà¹à¸à¸™à¸­à¹ˆà¸²à¸™à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™ à¸£à¹‰à¸²à¸™à¸„à¹‰à¸² à¹à¸¥à¸°à¸ˆà¸±à¸”à¸«à¸¡à¸§à¸”à¸«à¸¡à¸¹à¹ˆà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´à¹ƒà¸«à¹‰à¸„à¹ˆà¸°!\n\n"
            "<i>(ðŸ›¡ï¸ à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ˆà¸°à¸šà¸±à¸™à¸—à¸¶à¸à¸¥à¸‡à¸•à¸²à¸£à¸²à¸‡à¸£à¸²à¸¢à¸ˆà¹ˆà¸²à¸¢à¸‚à¸­à¸‡à¸£à¸°à¸šà¸š POS à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™à¸—à¸±à¸™à¸—à¸µà¸„à¹ˆà¸°)</i>"
        )
        bot.reply_to(message, help_text, parse_mode="HTML")
        return

    is_exp_cmd = False
    amount_val = 0.0
    title_val = ""

    exp_match = re.match(r'^(?:ex|à¸£à¸ˆ|/ex)\s+([0-9,]+(?:\.[0-9]+)?)\s*(.*)$', text, re.IGNORECASE)
    if exp_match:
        try:
            amount_val = float(exp_match.group(1).replace(',', ''))
            title_val = exp_match.group(2).strip()
            is_exp_cmd = True
        except ValueError:
            is_exp_cmd = False
    else:
        # Check reverse format: "ex à¸„à¹ˆà¸²à¸™à¹‰à¸³à¸¡à¸±à¸™ 500" or "à¸£à¸ˆ à¸‹à¸·à¹‰à¸­à¸«à¸¥à¸­à¸”à¹„à¸Ÿ 120"
        exp_match_rev = re.match(r'^(?:ex|à¸£à¸ˆ|/ex)\s+(.+?)\s+([0-9,]+(?:\.[0-9]+)?)$', text, re.IGNORECASE)
        if exp_match_rev:
            try:
                amount_val = float(exp_match_rev.group(2).replace(',', ''))
                title_val = exp_match_rev.group(1).strip()
                is_exp_cmd = True
            except ValueError:
                is_exp_cmd = False

    if is_exp_cmd and amount_val > 0:
        if not title_val:
            title_val = "à¸„à¹ˆà¸²à¹ƒà¸Šà¹‰à¸ˆà¹ˆà¸²à¸¢à¸—à¸±à¹ˆà¸§à¹„à¸›"
            
        category_val = auto_detect_expense_category(title_val)
        cat_emoji = {
            "à¸™à¹‰à¸³à¸¡à¸±à¸™": "â›½",
            "à¸ªà¸´à¸™à¸„à¹‰à¸²à¸ªà¸´à¹‰à¸™à¹€à¸›à¸¥à¸·à¸­à¸‡": "ðŸ“¦",
            "à¸‹à¹ˆà¸­à¸¡à¸šà¸³à¸£à¸¸à¸‡": "ðŸ”§",
            "à¹€à¸‡à¸´à¸™à¹€à¸”à¸·à¸­à¸™": "ðŸ‘¥",
            "à¸—à¸±à¹ˆà¸§à¹„à¸›": "ðŸ“‘"
        }.get(category_val, "ðŸ’¸")

        draft_id = f"exp_{int(time.time())}_{random.randint(100, 999)}"
        now_str = datetime.now().strftime('%Y-%m-%d %H:%M:%S')
        note_val = "à¸šà¸±à¸™à¸—à¸¶à¸à¸œà¹ˆà¸²à¸™à¸„à¸³à¸ªà¸±à¹ˆà¸‡à¸”à¹ˆà¸§à¸™ (Telegram)"

        PENDING_EXPENSE_DRAFTS[draft_id] = {
            'title': title_val,
            'amount': amount_val,
            'category': category_val,
            'note': note_val,
            'expense_date': now_str,
            'chat_id': chat_id,
            'source': 'text'
        }

        markup = types.InlineKeyboardMarkup(row_width=2)
        markup.add(
            types.InlineKeyboardButton("âœ… à¸¢à¸·à¸™à¸¢à¸±à¸™à¸¥à¸‡à¸£à¸²à¸¢à¸à¸²à¸£à¸™à¸µà¹‰", callback_data=f"conf_exp:{draft_id}"),
            types.InlineKeyboardButton("âŒ à¸¢à¸à¹€à¸¥à¸´à¸", callback_data=f"cancel_exp:{draft_id}")
        )

        resp = (
            f"ðŸ“‹ <b>à¸•à¸£à¸§à¸ˆà¹€à¸Šà¹‡à¸„à¸£à¸²à¸¢à¸à¸²à¸£à¸£à¸²à¸¢à¸ˆà¹ˆà¸²à¸¢ (à¸£à¸­à¸¢à¸·à¸™à¸¢à¸±à¸™)</b> ðŸ“âœ¨\n\n"
            f"â€¢ ðŸ·ï¸ <b>à¸£à¸²à¸¢à¸à¸²à¸£:</b> <b>{title_val}</b>\n"
            f"â€¢ ðŸ’µ <b>à¸ˆà¸³à¸™à¸§à¸™à¹€à¸‡à¸´à¸™:</b> <b>à¸¿{amount_val:,.2f}</b>\n"
            f"â€¢ {cat_emoji} <b>à¸«à¸¡à¸§à¸”à¸«à¸¡à¸¹à¹ˆ:</b> <b>{category_val}</b>\n"
            f"â€¢ ðŸ“… <b>à¸§à¸±à¸™à¹€à¸§à¸¥à¸²:</b> {now_str}\n"
            f"â€¢ ðŸ“ <b>à¸«à¸¡à¸²à¸¢à¹€à¸«à¸•à¸¸:</b> {note_val}\n\n"
            f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
            f"<i>à¸à¸£à¸¸à¸“à¸²à¸à¸”à¸›à¸¸à¹ˆà¸¡à¹€à¸žà¸·à¹ˆà¸­à¸¢à¸·à¸™à¸¢à¸±à¸™à¸à¸²à¸£à¸šà¸±à¸™à¸—à¸¶à¸à¸¥à¸‡à¸£à¸°à¸šà¸šà¸„à¹ˆà¸° ðŸ‘‡</i>"
        )
        bot.reply_to(message, resp, parse_mode="HTML", reply_markup=markup)
        return

    # 0.1 Paint Mixing Recipe Mode Trigger Check ("à¸ªà¸µ", "à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸¹à¸•à¸£à¸ªà¸µ", "à¸ªà¸µà¸œà¸ªà¸¡")
    paint_triggers = ["à¸ªà¸µ", "à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸¹à¸•à¸£à¸ªà¸µ", "à¸ªà¸µà¸œà¸ªà¸¡", "à¸ªà¸¹à¸•à¸£à¸ªà¸µ", "à¸œà¸ªà¸¡à¸ªà¸µ", "/paint"]
    if clean_lower in paint_triggers or any(clean_lower == t for t in paint_triggers):
        USER_PAINT_STATES[chat_id] = True
        USER_INVOICE_STATES.pop(chat_id, None)
        bot.reply_to(message,
            "ðŸŽ¨ <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¹€à¸›à¸´à¸”à¹‚à¸«à¸¡à¸”à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸¹à¸•à¸£à¸œà¸ªà¸¡à¸ªà¸µà¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> ðŸ§ªâœ¨\n\n"
            "ðŸ“¸ à¸£à¸šà¸à¸§à¸™à¸žà¸µà¹ˆà¸•à¸´à¸ªà¹ˆà¸‡à¸£à¸¹à¸›à¸«à¸™à¹‰à¸²à¸ˆà¸­à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸œà¸ªà¸¡à¸ªà¸µ <b>2 à¸«à¸™à¹‰à¸²à¸ˆà¸­</b> à¸¡à¸²à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸°:\n"
            "  1. <b>à¸«à¸™à¹‰à¸²à¸ˆà¸­à¸ªà¸¹à¸•à¸£à¸ªà¸µ</b> (à¹à¸ªà¸”à¸‡à¹€à¸‰à¸”à¸ªà¸µ à¹à¸¥à¸°à¸›à¸£à¸´à¸¡à¸²à¸•à¸£à¹à¸¡à¹ˆà¸ªà¸µ ml)\n"
            "  2. <b>à¸«à¸™à¹‰à¸²à¸•à¹ˆà¸²à¸‡à¸£à¸²à¸„à¸²</b> (à¹à¸ªà¸”à¸‡à¸£à¸²à¸„à¸²à¹€à¸šà¸ª à¹à¸¡à¹ˆà¸ªà¸µ à¸£à¸§à¸¡ à¹à¸¥à¸°à¸ à¸²à¸©à¸µ)\n\n"
            "à¹€à¸”à¸µà¹‹à¸¢à¸§à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸ˆà¸°à¹ƒà¸Šà¹‰ <b>Gemini 3.8 Flash</b> à¸§à¸´à¹€à¸„à¸£à¸²à¸°à¸«à¹Œà¹€à¸‰à¸”à¸ªà¸µ à¸‚à¸™à¸²à¸”à¸–à¸±à¸‡ à¹à¸¥à¸°à¸ªà¸à¸±à¸”à¹à¸¡à¹ˆà¸ªà¸µà¸—à¸¸à¸à¸•à¸±à¸§à¹€à¸žà¸·à¹ˆà¸­à¸œà¸¹à¸à¸ªà¸¹à¸•à¸£à¸•à¸±à¸”à¸ªà¸•à¹‡à¸­à¸ (BOM) à¹ƒà¸™ POS à¹ƒà¸«à¹‰à¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´à¸„à¹ˆà¸°! ðŸ’–\n"
            "<i>(à¸«à¸£à¸·à¸­à¸žà¸´à¸¡à¸žà¹Œ 'à¸¢à¸à¹€à¸¥à¸´à¸' à¹€à¸žà¸·à¹ˆà¸­à¸­à¸­à¸à¸ˆà¸²à¸à¹‚à¸«à¸¡à¸”à¸™à¸µà¹‰à¸„à¹ˆà¸°)</i>",
            parse_mode="HTML"
        )
        return

    # 0.15 Promotion Keyword Listener (à¸£à¸­à¸‡à¸£à¸±à¸š "à¸‹à¸´à¸¥à¸´à¹‚à¸„à¸™à¸¡à¸µà¹‚à¸›à¸£ 60 à¹à¸–à¸¡ 12", "60 à¹à¸–à¸¡ 12", à¸¯à¸¥à¸¯)
    if "à¹à¸–à¸¡" in clean_lower or any(k in clean_lower for k in ["à¸„à¸¥à¸°à¸ªà¸µ", "à¹€à¸‰à¸¥à¸µà¹ˆà¸¢à¸‹à¸´à¸¥à¸´à¹‚à¸„à¸™", "à¹‚à¸›à¸£à¸‹à¸´à¸¥à¸´à¹‚à¸„à¸™"]):
        import invoice_engine
        kw, b_qty, f_qty = invoice_engine.parse_promo_text(text)
        drafts = invoice_engine.get_invoice_drafts()
        if drafts and b_qty > 0:
            latest_draft_id = list(drafts.keys())[-1]
            draft_data = drafts[latest_draft_id]
            
            ok, updated_items, note_msg = invoice_engine.apply_promo_to_items(draft_data.get('items', []), text)
            if ok:
                draft_data['items'] = updated_items
                draft_data['promoAppliedNote'] = note_msg
                invoice_engine.save_invoice_draft(latest_draft_id, draft_data)

                items_list_text = f"ðŸ“¦ <b>à¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸´à¸™à¸„à¹‰à¸²à¹ƒà¸™à¸šà¸´à¸¥ ({note_msg}):</b>\n"
                for idx, it in enumerate(draft_data['items'], 1):
                    item_name = it.get('pos_name') or it.get('name')
                    item_qty = it.get('qty', 0)
                    item_cost = it.get('cost_price', 0)
                    item_amount = it.get('amount', 0)
                    qty_str = f"{int(item_qty)}" if item_qty == int(item_qty) else f"{item_qty:.2f}"
                    pid_str = f"[{it['product_id']}] " if it.get('product_id') else ""
                    p_note = f" {it.get('promo_note')}" if it.get('promo_note') else ""
                    items_list_text += f"  {idx}. {pid_str}<b>{item_name}</b>{p_note}\n     â”” à¸ˆà¸³à¸™à¸§à¸™ {qty_str} @ à¸¿{item_cost:,.2f} = <b>à¸¿{item_amount:,.2f}</b>\n"

                markup = types.InlineKeyboardMarkup()
                btn_approve = types.InlineKeyboardButton("ðŸ“‹ à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²à¹à¸¥à¸°à¹ƒà¸šà¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸£à¸­à¸•à¸£à¸§à¸ˆà¸£à¸±à¸š", callback_data=f"approve_inv:{draft_data['draftId']}")
                btn_cancel = types.InlineKeyboardButton("âŒ à¸›à¸à¸´à¹€à¸ªà¸˜ / à¸¢à¸à¹€à¸¥à¸´à¸", callback_data=f"cancel_inv:{draft_data['draftId']}")
                markup.row(btn_approve)
                markup.row(btn_cancel)

                updated_text = (
                    f"ðŸŽ‰ <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸›à¸£à¸±à¸šà¸•à¹‰à¸™à¸—à¸¸à¸™à¹‚à¸›à¸£à¹‚à¸¡à¸Šà¸±à¹ˆà¸™à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> ðŸ·ï¸âœ¨\n"
                    f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                    f"â€¢ ðŸ“„ <b>à¹€à¸¥à¸‚à¸—à¸µà¹ˆà¸šà¸´à¸¥:</b> <code>{draft_data['invoiceNo']}</code> ({draft_data['supplierName']})\n"
                    f"â€¢ ðŸ’° <b>à¸¢à¸­à¸”à¸£à¸§à¸¡à¸ªà¸¸à¸—à¸˜à¸´:</b> <b>à¸¿{draft_data['grandTotal']:,.2f}</b>\n"
                    f"â€¢ ðŸŽ <b>à¹€à¸‡à¸·à¹ˆà¸­à¸™à¹„à¸‚à¹‚à¸›à¸£:</b> {note_msg}\n"
                    f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                    f"{items_list_text}"
                    f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                    f"à¸žà¸µà¹ˆà¸•à¸´à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸„à¸§à¸²à¸¡à¸–à¸¹à¸à¸•à¹‰à¸­à¸‡à¹à¸¥à¹‰à¸§à¸à¸” <b>'à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­ (PO)'</b> à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸° ðŸ‘‡ðŸ’–"
                )
                bot.reply_to(message, updated_text, parse_mode="HTML", reply_markup=markup)
                return
        import glob
        import json
        draft_files = sorted(glob.glob("/tmp/inv_draft_*.json"), key=os.path.getmtime, reverse=True)
        if draft_files:
            with open(draft_files[0], 'r', encoding='utf-8') as df:
                draft_data = json.load(df)
            
            # Check if this draft has silicone items
            silicone_items = [it for it in draft_data.get('items', []) if 'à¸‹à¸´à¸¥à¸´à¹‚à¸„à¸™' in (it.get('pos_name') or it.get('name', ''))]
            if len(silicone_items) >= 2:
                # Calculate total silicone purchased amount & total quantity
                total_sil_amt = sum(float(it.get('amount', 0.0)) for it in silicone_items)
                total_sil_qty = sum(float(it.get('qty', 0.0)) for it in silicone_items)
                
                if total_sil_qty > 0:
                    avg_sil_cost = round(total_sil_amt / total_sil_qty, 2)
                    
                    for it in draft_data['items']:
                        if 'à¸‹à¸´à¸¥à¸´à¹‚à¸„à¸™' in (it.get('pos_name') or it.get('name', '')):
                            it['cost_price'] = avg_sil_cost
                            it['amount'] = round(it['qty'] * avg_sil_cost, 2)
                            it['cost_diff'] = round(avg_sil_cost - it.get('old_cost', 0.0), 2)
                    
                    # Save updated draft
                    with open(draft_files[0], 'w', encoding='utf-8') as df:
                        json.dump(draft_data, df, ensure_ascii=False, indent=2)
                        
                    # Build updated card
                    items_list_text = "ðŸ“¦ <b>à¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸´à¸™à¸„à¹‰à¸²à¹ƒà¸™à¸šà¸´à¸¥ (à¸›à¸£à¸±à¸šà¹‚à¸›à¸£à¹‚à¸¡à¸Šà¸±à¹ˆà¸™à¸„à¸¥à¸°à¸ªà¸µ 60 à¹à¸–à¸¡ 12 à¹à¸¥à¹‰à¸§):</b>\n"
                    for idx, it in enumerate(draft_data['items'], 1):
                        item_name = it.get('pos_name') or it.get('name')
                        item_qty = it.get('qty', 0)
                        item_cost = it.get('cost_price', 0)
                        item_amount = it.get('amount', 0)
                        qty_str = f"{int(item_qty)}" if item_qty == int(item_qty) else f"{item_qty:.2f}"
                        pid_str = f"[{it['product_id']}] " if it.get('product_id') else ""
                        note = " ðŸŽ [à¹‚à¸›à¸£ 60 à¹à¸–à¸¡ 12]" if 'à¸‹à¸´à¸¥à¸´à¹‚à¸„à¸™' in item_name else ""
                        items_list_text += f"  {idx}. {pid_str}<b>{item_name}</b>{note}\n     â”” à¸ˆà¸³à¸™à¸§à¸™ {qty_str} @ à¸¿{item_cost:,.2f} = <b>à¸¿{item_amount:,.2f}</b>\n"

                    markup = types.InlineKeyboardMarkup()
                    btn_approve = types.InlineKeyboardButton("ðŸ“‹ à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²à¹à¸¥à¸°à¹ƒà¸šà¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸£à¸­à¸•à¸£à¸§à¸ˆà¸£à¸±à¸š", callback_data=f"approve_inv:{draft_data['draftId']}")
                    btn_cancel = types.InlineKeyboardButton("âŒ à¸›à¸à¸´à¹€à¸ªà¸˜ / à¸¢à¸à¹€à¸¥à¸´à¸", callback_data=f"cancel_inv:{draft_data['draftId']}")
                    markup.row(btn_approve)
                    markup.row(btn_cancel)

                    updated_text = (
                        f"ðŸŽ‰ <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸›à¸£à¸±à¸šà¸•à¹‰à¸™à¸—à¸¸à¸™à¹‚à¸›à¸£à¹‚à¸¡à¸Šà¸±à¹ˆà¸™ 'à¸„à¸¥à¸°à¸ªà¸µ 60 à¹à¸–à¸¡ 12' à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> ðŸ·ï¸âœ¨\n"
                        f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                        f"â€¢ ðŸ“„ <b>à¹€à¸¥à¸‚à¸—à¸µà¹ˆà¸šà¸´à¸¥:</b> <code>{draft_data['invoiceNo']}</code> ({draft_data['supplierName']})\n"
                        f"â€¢ ðŸ’° <b>à¸¢à¸­à¸”à¸£à¸§à¸¡à¸ªà¸¸à¸—à¸˜à¸´:</b> <b>à¸¿{draft_data['grandTotal']:,.2f}</b>\n"
                        f"â€¢ ðŸ§ª <b>à¹€à¸‰à¸¥à¸µà¹ˆà¸¢à¹‚à¸›à¸£à¹‚à¸¡à¸Šà¸±à¹ˆà¸™:</b> à¸‹à¸´à¸¥à¸´à¹‚à¸„à¸™à¸£à¸§à¸¡ {int(total_sil_qty)} à¸«à¸¥à¸­à¸” à¸¢à¸­à¸” à¸¿{total_sil_amt:,.2f} âž” <b>à¸¿{avg_sil_cost:,.2f} / à¸«à¸¥à¸­à¸” à¹€à¸—à¹ˆà¸²à¸à¸±à¸™à¸—à¸¸à¸à¸ªà¸µ!</b>\n"
                        f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                        f"{items_list_text}"
                        f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                        f"à¸žà¸µà¹ˆà¸•à¸´à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸„à¸§à¸²à¸¡à¸–à¸¹à¸à¸•à¹‰à¸­à¸‡à¹à¸¥à¹‰à¸§à¸à¸” <b>'à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­ (PO)'</b> à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸° ðŸ‘‡ðŸ’–"
                    )
                    bot.reply_to(message, updated_text, parse_mode="HTML", reply_markup=markup)
                    return

    # 0.2 Purchase Order / Stock-in Mode Trigger Check ("po" à¸•à¸²à¸¡à¸—à¸µà¹ˆà¸žà¸µà¹ˆà¸•à¸´à¸ªà¸±à¹ˆà¸‡)
    po_triggers = ["po", "/po", "à¸£à¸±à¸šà¹€à¸‚à¹‰à¸²", "à¸£à¸±à¸šà¸‚à¸­à¸‡à¹€à¸‚à¹‰à¸²", "à¸£à¸±à¸šà¸‚à¸­à¸‡à¹€à¸‚à¹‰à¸²à¹ƒà¸«à¹‰à¸«à¸™à¹ˆà¸­à¸¢", "à¸šà¸´à¸¥à¸£à¸±à¸šà¸‚à¸­à¸‡", "à¸šà¸±à¸™à¸—à¸¶à¸à¸šà¸´à¸¥", "à¸—à¸³à¸šà¸´à¸¥à¸£à¸±à¸šà¸‚à¸­à¸‡", "à¸£à¸±à¸šà¸‚à¸­à¸‡"]
    if clean_lower == "po" or clean_lower in po_triggers:
        USER_INVOICE_STATES[chat_id] = True
        USER_PAINT_STATES.pop(chat_id, None)
        bot.reply_to(message, 
            "ðŸ“‹ <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¹€à¸›à¸´à¸”à¹‚à¸«à¸¡à¸”à¸£à¸±à¸šà¸‚à¸­à¸‡à¹€à¸‚à¹‰à¸² (à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸™ PO) à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> ðŸ§¾âœ¨\n\n"
            "ðŸ“¸ à¸à¸£à¸¸à¸“à¸²à¸ªà¹ˆà¸‡à¸£à¸¹à¸›à¸–à¹ˆà¸²à¸¢ <b>à¹ƒà¸šà¸ªà¹ˆà¸‡à¸‚à¸­à¸‡ / à¹ƒà¸šà¸à¸³à¸à¸±à¸šà¸ à¸²à¸©à¸µ</b> à¸¡à¸²à¹ƒà¸«à¹‰à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸°\n"
            "à¹€à¸”à¸µà¹‹à¸¢à¸§à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸ˆà¸°à¹ƒà¸Šà¹‰ <b>Gemini 3.8 Flash</b> à¹à¸à¸°à¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸´à¸™à¸„à¹‰à¸² à¸•à¸£à¸§à¸ˆà¸£à¸²à¸„à¸²à¸—à¸¸à¸™ à¹à¸¥à¸°à¸ªà¸£à¹‰à¸²à¸‡à¹€à¸›à¹‡à¸™à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­ (PO) à¹ƒà¸™à¸£à¸°à¸šà¸š POS à¹ƒà¸«à¹‰à¸—à¸±à¸™à¸—à¸µà¸„à¹ˆà¸°!\n"
            "<i>(ðŸ›¡ï¸ à¸„à¸§à¸²à¸¡à¸›à¸¥à¸­à¸”à¸ à¸±à¸¢à¸ªà¸¹à¸‡à¸ªà¸¸à¸”: à¸£à¸°à¸šà¸šà¸ˆà¸°à¹„à¸¡à¹ˆà¸›à¸£à¸±à¸šà¸ªà¸•à¹‡à¸­à¸à¹€à¸­à¸‡ à¸ˆà¸™à¸à¸§à¹ˆà¸²à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸ˆà¸°à¸•à¸£à¸§à¸ˆà¸£à¸±à¸šà¸‚à¸­à¸‡à¸ˆà¸£à¸´à¸‡à¹ƒà¸™ POS à¸„à¹ˆà¸° à¸«à¸£à¸·à¸­à¸žà¸´à¸¡à¸žà¹Œ 'à¸¢à¸à¹€à¸¥à¸´à¸' à¹€à¸žà¸·à¹ˆà¸­à¸­à¸­à¸)</i>",
            parse_mode="HTML"
        )
        return

    # 0.3 Order / Quotation Mode Trigger Check ("or", "à¸ªà¸‚", "order", "à¸ªà¸±à¹ˆà¸‡à¸‚à¸­à¸‡")
    order_triggers = ["or", "/or", "à¸ªà¸‚", "/à¸ªà¸‚", "order", "/order", "à¸ªà¸±à¹ˆà¸‡à¸‚à¸­à¸‡", "à¸­à¸­à¹€à¸”à¸­à¸£à¹Œ", "à¹€à¸›à¸´à¸”à¸šà¸´à¸¥", "à¹€à¸›à¸´à¸”à¸­à¸­à¹€à¸”à¸­à¸£à¹Œ"]
    if clean_lower == "or" or clean_lower in order_triggers:
        USER_ORDER_STATES[chat_id] = True
        USER_INVOICE_STATES.pop(chat_id, None)
        USER_PAINT_STATES.pop(chat_id, None)
        bot.reply_to(message,
            "ðŸ›’ <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¹€à¸›à¸´à¸”à¹‚à¸«à¸¡à¸”à¸ªà¸±à¹ˆà¸‡à¸‚à¸­à¸‡ / à¹€à¸›à¸´à¸”à¸­à¸­à¹€à¸”à¸­à¸£à¹Œ POS à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> ðŸ§¾âœ¨\n\n"
            "à¸žà¸µà¹ˆà¸•à¸´à¸ªà¸²à¸¡à¸²à¸£à¸–à¸ªà¹ˆà¸‡à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹€à¸‚à¹‰à¸²à¸¡à¸²à¹„à¸”à¹‰ 2 à¸£à¸¹à¸›à¹à¸šà¸šà¸•à¸²à¸¡à¸ªà¸°à¸”à¸§à¸à¹€à¸¥à¸¢à¸™à¸°à¸„à¸°:\n"
            "  1. ðŸ“‹ <b>à¸à¹Šà¸­à¸›à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¹à¸Šà¸—</b> à¸—à¸µà¹ˆà¸¥à¸¹à¸à¸„à¹‰à¸²à¸ªà¸±à¹ˆà¸‡à¸¡à¸²à¸§à¸²à¸‡à¹ƒà¸™à¸™à¸µà¹‰à¹„à¸”à¹‰à¹€à¸¥à¸¢ à¹€à¸Šà¹ˆà¸™:\n"
            "     <i>'à¸›à¸¹à¸™à¹€à¸ªà¸·à¸­ 10 à¸–à¸¸à¸‡, à¸ªà¸µà¸‚à¸²à¸§ 2 à¸–à¸±à¸‡ à¸ªà¹ˆà¸‡à¸šà¹‰à¸²à¸™à¸Šà¹ˆà¸²à¸‡à¸¨à¸±à¸à¸”à¸´à¹Œ 0812345678'</i>\n\n"
            "  2. ðŸ“¸ <b>à¸«à¸£à¸·à¸­à¹à¸„à¸›à¸ à¸²à¸žà¸«à¸™à¹‰à¸²à¸ˆà¸­à¹à¸Šà¸— LINE / à¸£à¸¹à¸›à¸à¸£à¸°à¸”à¸²à¸©à¸ˆà¸”à¸£à¸²à¸¢à¸à¸²à¸£à¸‚à¸­à¸‡</b> à¸ªà¹ˆà¸‡à¸¡à¸²à¹ƒà¸«à¹‰à¸™à¹‰à¸­à¸‡à¹„à¸”à¹‰à¸—à¸±à¸™à¸—à¸µà¸„à¹ˆà¸°!\n\n"
            "<i>à¹€à¸”à¸µà¹‹à¸¢à¸§à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸ˆà¸°à¹ƒà¸Šà¹‰ Gemini Vision à¹à¸à¸°à¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸´à¸™à¸„à¹‰à¸² à¹€à¸Šà¹‡à¸„à¸ªà¸•à¹‡à¸­à¸ à¹à¸¥à¸°à¸—à¸³à¸›à¸¸à¹ˆà¸¡à¸ªà¹ˆà¸‡à¹€à¸‚à¹‰à¸²à¸«à¸™à¹‰à¸²à¸‚à¸²à¸¢ POS à¹ƒà¸«à¹‰à¹ƒà¸™à¸„à¸¥à¸´à¸à¹€à¸”à¸µà¸¢à¸§à¸„à¹ˆà¸°! ðŸ’–</i>\n"
            "<i>(à¸«à¸£à¸·à¸­à¸žà¸´à¸¡à¸žà¹Œ 'à¸¢à¸à¹€à¸¥à¸´à¸' à¹€à¸žà¸·à¹ˆà¸­à¸­à¸­à¸à¸ˆà¸²à¸à¹‚à¸«à¸¡à¸”à¸™à¸µà¹‰à¸„à¹ˆà¸°)</i>",
            parse_mode="HTML"
        )
        return

    if clean_lower in ["à¸¢à¸à¹€à¸¥à¸´à¸", "cancel"]:
        cancelled = []
        if USER_INVOICE_STATES.get(chat_id):
            USER_INVOICE_STATES.pop(chat_id, None)
            cancelled.append("à¸£à¸±à¸šà¸‚à¸­à¸‡à¹€à¸‚à¹‰à¸² (PO)")
        if USER_PAINT_STATES.get(chat_id):
            USER_PAINT_STATES.pop(chat_id, None)
            cancelled.append("à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸¹à¸•à¸£à¸ªà¸µà¸œà¸ªà¸¡")
        if USER_ORDER_STATES.get(chat_id):
            USER_ORDER_STATES.pop(chat_id, None)
            cancelled.append("à¸ªà¸±à¹ˆà¸‡à¸‚à¸­à¸‡ (Order)")
            
        if cancelled:
            bot.reply_to(message, f"ðŸ‘Œ à¸¢à¸à¹€à¸¥à¸´à¸à¹‚à¸«à¸¡à¸”{'/'.join(cancelled)}à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°")
        else:
            bot.reply_to(message, "ðŸ‘Œ à¸•à¸­à¸™à¸™à¸µà¹‰à¹„à¸¡à¹ˆà¹„à¸”à¹‰à¸­à¸¢à¸¹à¹ˆà¹ƒà¸™à¹‚à¸«à¸¡à¸”à¸žà¸´à¹€à¸¨à¸©à¹ƒà¸”à¹† à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´")
        return

    # 0. Pure Date / Time Question Check (strictly for calendar/time queries)
    date_ans = format_live_date_answer(text)
    if date_ans:
        record_chat_turn(chat_id, text, date_ans, "TIME")
        bot.reply_to(message, date_ans)
        return

    # 0.18 Smart Bill Payment Command Listener ("à¸šà¸´à¸¥à¹€à¸”à¸·à¸­à¸™à¸—à¸µà¹ˆà¹à¸¥à¹‰à¸§à¸‚à¸­à¸‡à¹€à¸šà¹€à¸¢à¸­à¸£à¹Œà¸ˆà¹ˆà¸²à¸¢à¹à¸¥à¹‰à¸§à¸™à¸°", "à¸ˆà¹ˆà¸²à¸¢à¸šà¸´à¸¥ ... à¹à¸¥à¹‰à¸§")
    from invoice_engine import bill_manager
    if bill_manager.is_payment_command(text):
        try:
            bot.send_chat_action(chat_id, 'typing')
        except Exception:
            pass
        pay_res = bill_manager.handle_natural_payment_command(text)
        p_type = pay_res.get("type")
        if p_type == "MARKED_PAID_SINGLE":
            markup = bill_manager.make_single_payment_keyboard(types, pay_res["result"]["po_id"])
            record_chat_turn(chat_id, text, pay_res["message"], "SUPPLIER")
            bot.reply_to(message, pay_res["message"], parse_mode="HTML", reply_markup=markup)
            return
        elif p_type == "MULTIPLE_CHOICES":
            markup = bill_manager.make_multiple_payments_keyboard(types, pay_res["bills"])
            record_chat_turn(chat_id, text, pay_res["message"], "SUPPLIER")
            bot.reply_to(message, pay_res["message"], parse_mode="HTML", reply_markup=markup)
            return
        else:
            record_chat_turn(chat_id, text, pay_res["message"], "SUPPLIER")
            bot.reply_to(message, pay_res["message"], parse_mode="HTML")
            return

    # 0.19 Smart Bill Search & Inspection ("à¹€à¸Šà¹‡à¸„à¸šà¸´à¸¥à¹€à¸§à¸·à¸­à¸£à¹Œà¸—...", "à¸‚à¸­à¸”à¸¹à¸šà¸´à¸¥...", "à¸šà¸´à¸¥à¹€à¸”à¸·à¸­à¸™à¸—à¸µà¹ˆà¹à¸¥à¹‰à¸§à¸‚à¸­à¸‡...")
    if bill_manager.is_bill_query(text):
        doc_no = bill_manager.extract_doc_no_from_text(text)
        if doc_no and any(k in clean_lower for k in ["à¸‚à¸­à¸”à¸¹", "à¸”à¸¹à¸šà¸´à¸¥", "à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”à¸šà¸´à¸¥", "à¸£à¸¹à¸›à¸šà¸´à¸¥", "à¸”à¸¹à¸£à¸¹à¸›"]):
            if any(k in clean_lower for k in ["à¸£à¸¹à¸›", "à¸ à¸²à¸ž"]):
                bill_manager.send_bill_photo(bot, chat_id, doc_no)
                return
            det = bill_manager.get_bill_detail(doc_no)
            if det.get("success"):
                card = bill_manager.format_bill_detail_card(det)
                markup = bill_manager.make_bill_detail_keyboard(types, det)
                record_chat_turn(chat_id, text, card, "SUPPLIER")
                bot.reply_to(message, card, parse_mode="HTML", reply_markup=markup)
                return

        try:
            bot.send_chat_action(chat_id, 'typing')
        except Exception:
            pass
        s_res = bill_manager.search_bills(text=text)
        card = bill_manager.format_bills_summary_card(s_res)
        markup = bill_manager.make_bills_inline_keyboard(types, s_res) if s_res.get("count", 0) > 0 else None
        record_chat_turn(chat_id, text, card, "SUPPLIER")
        bot.reply_to(message, card, parse_mode="HTML", reply_markup=markup)
        return

    # =========================================================================
    # ðŸŒŸ DUAL-BRAIN AGENTIC INTENT ROUTER (Air-Gapped Privacy Architecture)
    # Gemini 3.8 Flash = Cloud Semantic Reader (reads Thai intent, ZERO store data leaks)
    # Local Qwen 14B   = On-Premise Execution & Response (processes private data in LAN 100%)
    # =========================================================================
    ai_intent = parse_intent_with_gemini_reader(text, chat_id)
    if ai_intent and isinstance(ai_intent, dict):
        intent_type = ai_intent.get("intent")
        target_domain = ai_intent.get("target", "GENERAL")
        norm_query = ai_intent.get("normalized_query", text)
        persona_choice = ai_intent.get("persona", "JENNIE")
        logger.info(f"ðŸ§  Dual-Brain Intent: {intent_type} (target: {target_domain}) for text: '{text[:60]}...'")

        # 1. TEACH_MEMORY: à¸šà¸±à¸™à¸—à¸¶à¸à¸„à¸§à¸²à¸¡à¸ˆà¸³/à¸à¸Žà¸£à¹‰à¸²à¸™à¹€à¸‚à¹‰à¸² Mem0 à¸ à¸²à¸¢à¹ƒà¸™à¸£à¹‰à¸²à¸™ 100%
        if intent_type == "TEACH_MEMORY":
            fact_content = ai_intent.get("fact_content") or text
            fact_content = re.sub(r'^(?:à¸™à¹‰à¸­à¸‡)?(?:à¹€à¸ˆà¸™à¸™à¸µà¹ˆ|à¸„à¸¸à¸“à¹à¸­à¸£à¸´à¸„|à¹à¸­à¸£à¸´à¸„)\s*(?:à¸„à¸£à¸±à¸š|à¸„à¹ˆà¸°)?\s*', '', fact_content, flags=re.IGNORECASE).strip()
            fact_content = re.sub(r'^(?:à¸Šà¹ˆà¸§à¸¢)?(?:à¸ˆà¸³|à¸šà¸±à¸™à¸—à¸¶à¸|à¸ˆà¸”)(?:à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰)?(?:à¹„à¸§à¹‰|à¸«à¸™à¹ˆà¸­à¸¢)?(?:à¸§à¹ˆà¸²|à¸™à¸°)?\s*[:,-]?\s*', '', fact_content).strip()
            fact_content = re.sub(r'^(?:à¸§à¹ˆà¸²|à¸™à¸°|à¸„à¸·à¸­|:\s*|,\s*|-\s*)+', '', fact_content).strip()
            if not fact_content:
                fact_content = text
            success = add_mem0_fact(fact_content, "admin_miti")
            if success:
                if "à¸ªà¸¹à¸•à¸£à¸ªà¸µ" in fact_content and any(k in fact_content for k in ["à¹€à¸¨à¸©à¸ªà¸•à¸²à¸‡à¸„à¹Œ", "à¸›à¸±à¸”à¸¥à¸‡", "à¸›à¸µà¸”à¸¥à¸‡"]):
                    ans = (
                        f"ðŸ§  <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸šà¸±à¸™à¸—à¸¶à¸à¸à¸Žà¸à¸²à¸£à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸¹à¸•à¸£à¸œà¸ªà¸¡à¸ªà¸µà¹€à¸‚à¹‰à¸²à¸ªà¸¡à¸­à¸‡à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> ðŸŽ¨âœ¨\n\n"
                        f"ðŸ“Œ <i>\"{fact_content}\"</i>\n\n"
                        f"<i>(ðŸ’¡ à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸ˆà¸°à¸ˆà¸”à¸ˆà¸³à¹„à¸§à¹‰à¸§à¹ˆà¸²à¹€à¸§à¸¥à¸²à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸¹à¸•à¸£à¸ªà¸µà¸œà¸ªà¸¡ à¸«à¸²à¸à¸¡à¸µà¹€à¸¨à¸©à¸ªà¸•à¸²à¸‡à¸„à¹Œà¸ˆà¸°à¸›à¸±à¸”à¸¥à¸‡à¹€à¸›à¹‡à¸™à¸ˆà¸³à¸™à¸§à¸™à¹€à¸•à¹‡à¸¡à¸šà¸²à¸—à¹€à¸ªà¸¡à¸­ à¹à¸¥à¸°à¹ƒà¸Šà¹‰à¹€à¸‰à¸žà¸²à¸°à¸£à¸²à¸„à¸²à¸ªà¸µà¸œà¸ªà¸¡à¹€à¸—à¹ˆà¸²à¸™à¸±à¹‰à¸™ à¹„à¸¡à¹ˆà¸à¸£à¸°à¸—à¸šà¸ªà¸´à¸™à¸„à¹‰à¸²à¸­à¸·à¹ˆà¸™à¹ƒà¸™à¸£à¹‰à¸²à¸™à¸„à¹ˆà¸° ðŸ˜ŠðŸ’–)</i>"
                    )
                elif persona_choice == "ERIC":
                    ans = f"ðŸ¤µâ€â™‚ï¸ <b>à¸œà¸¡à¸šà¸±à¸™à¸—à¸¶à¸à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸™à¸µà¹‰à¸¥à¸‡à¹ƒà¸™à¸£à¸°à¸šà¸šà¸„à¸§à¸²à¸¡à¸ˆà¸³à¸–à¸²à¸§à¸£à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¸£à¸±à¸šà¸„à¸¸à¸“à¸¡à¸´à¸•à¸´:</b>\n\nðŸ“Œ <i>\"{fact_content}\"</i>\n\n<i>'à¸•à¸±à¸§à¹€à¸¥à¸‚à¹à¸¥à¸°à¸„à¸§à¸²à¸¡à¸ˆà¸³à¹„à¸¡à¹ˆà¹€à¸„à¸¢à¹‚à¸à¸«à¸' à¸œà¸¡à¸ˆà¸°à¸™à¸³à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸™à¸µà¹‰à¸¡à¸²à¹ƒà¸Šà¹‰à¸›à¸£à¸°à¸à¸­à¸šà¸à¸²à¸£à¸§à¸´à¹€à¸„à¸£à¸²à¸°à¸«à¹Œà¹ƒà¸™à¸„à¸£à¸±à¹‰à¸‡à¸–à¸±à¸”à¹„à¸›à¸„à¸£à¸±à¸š</i>"
                else:
                    ans = f"ðŸ§  <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸šà¸±à¸™à¸—à¸¶à¸à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹€à¸‚à¹‰à¸²à¸ªà¸¡à¸­à¸‡à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> âœ¨\n\nðŸ“Œ <i>\"{fact_content}\"</i>\n\n<i>à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸ˆà¸°à¸ˆà¸”à¸ˆà¸³à¹„à¸§à¹‰à¹à¸¥à¸°à¸™à¸³à¸¡à¸²à¹ƒà¸Šà¹‰à¸Šà¹ˆà¸§à¸¢à¸‡à¸²à¸™à¸žà¸µà¹ˆà¸•à¸´à¸•à¸¥à¸­à¸”à¹„à¸›à¸™à¸°à¸„à¸° ðŸ˜ŠðŸ’–</i>"
            else:
                ans = "âš ï¸ à¸‚à¸­à¸­à¸ à¸±à¸¢à¸„à¹ˆà¸°/à¸„à¸£à¸±à¸š à¹„à¸¡à¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¸šà¸±à¸™à¸—à¸¶à¸à¸„à¸§à¸²à¸¡à¸ˆà¸³à¹„à¸”à¹‰à¹ƒà¸™à¸‚à¸“à¸°à¸™à¸µà¹‰"
            record_chat_turn(chat_id, text, ans, "MEMORY")
            bot.reply_to(message, ans)
            return

        # 2. SERVER_STATUS: à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸ªà¸–à¸²à¸™à¸°à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¹à¸¡à¹ˆ Proxmox / à¸®à¸²à¸£à¹Œà¸”à¸”à¸´à¸ªà¸à¹Œ / à¹à¸£à¸¡
        if intent_type == "SERVER_STATUS":
            server_res = get_live_server_infrastructure_report(text)
            record_chat_turn(chat_id, text, server_res, "SERVER")
            bot.reply_to(message, server_res)
            return

        # 3. PO_DRAFT: à¹€à¸›à¸´à¸”à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­ PO à¸‰à¸šà¸±à¸šà¸£à¹ˆà¸²à¸‡à¸ªà¸³à¸«à¸£à¸±à¸šà¸ªà¸´à¸™à¸„à¹‰à¸²à¸‚à¸²à¸”à¸ªà¸•à¹‡à¸­à¸
        if intent_type == "PO_DRAFT":
            res = create_auto_po_draft()
            if res.get("success"):
                items_str = "\n".join([f"â€¢ ðŸ“¦ <b>{it['productName']}</b>: à¸ªà¸±à¹ˆà¸‡ {it['quantity']:.0f} à¸Šà¸´à¹‰à¸™ (à¸—à¸¸à¸™ @à¸¿{it['costPrice']:,.2f})" for it in res['items']])
                ans = (
                    f"ðŸ‘©â€ðŸ’¼ <b>à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¸‰à¸šà¸±à¸šà¸£à¹ˆà¸²à¸‡ (PO Draft) à¹ƒà¸«à¹‰à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> ðŸ“‹âœ¨\n\n"
                    f"â€¢ ðŸ“‘ <b>à¹€à¸¥à¸‚à¸—à¸µà¹ˆà¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­:</b> <code>{res['documentNo']}</code> (PO #{res['poId']})\n"
                    f"â€¢ ðŸ¢ <b>à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œ:</b> {res['supplierName']}\n"
                    f"â€¢ ðŸ’µ <b>à¸¢à¸­à¸”à¸£à¸§à¸¡à¸›à¸£à¸°à¸¡à¸²à¸“à¸à¸²à¸£:</b> à¸¿{res['totalAmount']:,.2f}\n"
                    f"â€¢ ðŸ“¦ <b>à¸ˆà¸³à¸™à¸§à¸™à¸£à¸²à¸¢à¸à¸²à¸£:</b> {len(res['items'])} à¸£à¸²à¸¢à¸à¸²à¸£\n\n"
                    f"<b>à¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸´à¸™à¸„à¹‰à¸²à¸—à¸µà¹ˆà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´:</b>\n{items_str}\n\n"
                    f"ðŸ’¡ <i>à¸£à¸°à¸šà¸šà¸šà¸±à¸™à¸—à¸¶à¸ PO Draft à¹€à¸‚à¹‰à¸²à¹‚à¸›à¸£à¹à¸à¸£à¸¡ <b>POS Desktop</b> à¹à¸¥à¸° <b>S-Link</b> à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°! ðŸ˜ŠðŸ’–</i>"
                )
                record_chat_turn(chat_id, text, ans, "SUPPLIER")
                bot.reply_to(message, ans)
                return

        # 4. DATABASE_QUERY: à¸„à¸´à¸§à¸£à¸µà¸•à¸±à¸§à¹€à¸¥à¸‚à¸ˆà¸£à¸´à¸‡à¸‚à¸­à¸‡à¸£à¹‰à¸²à¸™ (à¸£à¸±à¸™ SQL à¹ƒà¸™ LAN à¸£à¹‰à¸²à¸™ -> à¸ªà¹ˆà¸‡à¸œà¸¥à¸¥à¸±à¸žà¸˜à¹Œà¹ƒà¸«à¹‰ Local Qwen 14B à¸ªà¸£à¸¸à¸› 100% On-Premise)
        if intent_type == "DATABASE_QUERY":
            stop_heartbeat = threading.Event()
            heartbeat_thread = threading.Thread(target=send_typing_heartbeat, args=(chat_id, stop_heartbeat))
            heartbeat_thread.daemon = True
            heartbeat_thread.start()
            try:
                # Use normalized clean query from Gemini Flash for precise SQL generation
                sql = generate_sql_for_query(norm_query, chat_id)
                if not sql:
                    sql = generate_sql_for_query(text, chat_id)
                if sql:
                    logger.info(f"Dual-Brain Generated SQL: {sql}")
                    data = execute_safe_select_query(sql)
                    if data is not None:
                        if len(data) > 0:
                            # Private Local Synthesis: Local 14B synthesizes private store data in LAN
                            target_mode = "LOCAL" if not current_mode else current_mode
                            formatted_answer = format_data_with_jennie(norm_query, data, chat_id, forced_mode=target_mode, persona=persona_choice)
                            if formatted_answer:
                                record_chat_turn(chat_id, text, formatted_answer, target_domain)
                                bot.reply_to(message, formatted_answer)
                                return
                        else:
                            if persona_choice == "ERIC":
                                no_data_reply = "ðŸ¤µâ€â™‚ï¸ à¸ˆà¸²à¸à¸à¸²à¸£à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥ à¹„à¸¡à¹ˆà¸žà¸šà¸£à¸²à¸¢à¸à¸²à¸£à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸—à¸µà¹ˆà¸•à¸£à¸‡à¸•à¸²à¸¡à¹€à¸‡à¸·à¹ˆà¸­à¸™à¹„à¸‚à¸„à¸£à¸±à¸šà¸„à¸¸à¸“à¸¡à¸´à¸•à¸´ ('à¸•à¸±à¸§à¹€à¸¥à¸‚à¹„à¸¡à¹ˆà¹€à¸„à¸¢à¹‚à¸à¸«à¸' à¸«à¸²à¸à¸¡à¸µà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸šà¸±à¸™à¸—à¸¶à¸à¹€à¸‚à¹‰à¸²à¸¡à¸² à¸œà¸¡à¸ˆà¸°à¸ªà¸²à¸¡à¸²à¸£à¸–à¸”à¸¶à¸‡à¸¡à¸²à¸£à¸²à¸¢à¸‡à¸²à¸™à¹„à¸”à¹‰à¸—à¸±à¸™à¸—à¸µà¸„à¸£à¸±à¸š)"
                            else:
                                no_data_reply = "ðŸ‘©â€ðŸ’¼ à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¹€à¸Šà¹‡à¸„à¹ƒà¸™à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹à¸¥à¹‰à¸§ à¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¸žà¸šà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸—à¸µà¹ˆà¸•à¸£à¸‡à¸à¸±à¸šà¸—à¸µà¹ˆà¸žà¸µà¹ˆà¸•à¸´à¸–à¸²à¸¡à¹€à¸¥à¸¢à¸„à¹ˆà¸° ðŸ˜Š (à¸­à¸²à¸ˆà¸ˆà¸°à¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¸¡à¸µà¸£à¸²à¸¢à¸à¸²à¸£à¸šà¸±à¸™à¸—à¸¶à¸à¹€à¸‚à¹‰à¸²à¸¡à¸² à¸«à¸£à¸·à¸­à¹„à¸¡à¹ˆà¸¡à¸µà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸—à¸µà¹ˆà¸•à¸£à¸‡à¹€à¸‡à¸·à¹ˆà¸­à¸™à¹„à¸‚à¸„à¹ˆà¸°)"
                            record_chat_turn(chat_id, text, no_data_reply, target_domain)
                            bot.reply_to(message, no_data_reply)
                            return
            finally:
                stop_heartbeat.set()

        # 5. GENERAL_CHAT & CONCAL: à¸›à¸£à¸¶à¸à¸©à¸²à¸„à¸³à¸–à¸²à¸¡à¸—à¸±à¹ˆà¸§à¹„à¸› à¸«à¸£à¸·à¸­à¸ªà¸¹à¸•à¸£à¸Šà¹ˆà¸²à¸‡ ConCal à¸œà¹ˆà¸²à¸™ Dual-Brain Router
        if intent_type in ["GENERAL_CHAT", "CONCAL"]:
            stop_heartbeat = threading.Event()
            heartbeat_thread = threading.Thread(target=send_typing_heartbeat, args=(chat_id, stop_heartbeat))
            heartbeat_thread.daemon = True
            heartbeat_thread.start()
            try:
                ai_response = ask_jennie(norm_query or text, chat_id, forced_mode=current_mode, persona=persona_choice)
            finally:
                stop_heartbeat.set()
            if ai_response:
                record_chat_turn(chat_id, text, ai_response, target_domain)
                bot.reply_to(message, ai_response)
                return

    # 0.5. Fallback Long-term Memory Fact Registration (Mem0)
    # Support addressing bot by name: "à¹€à¸ˆà¸™à¸™à¸µà¹ˆ...", "à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ...", "à¸„à¸¸à¸“à¹à¸­à¸£à¸´à¸„..."
    stripped_for_mem = re.sub(r'^(?:à¸™à¹‰à¸­à¸‡)?(?:à¹€à¸ˆà¸™à¸™à¸µà¹ˆ|à¸„à¸¸à¸“à¹à¸­à¸£à¸´à¸„|à¹à¸­à¸£à¸´à¸„)\s*(?:à¸„à¸£à¸±à¸š|à¸„à¹ˆà¸°)?\s*', '', text, flags=re.IGNORECASE).strip()
    memory_prefixes = [
        "à¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢à¸™à¸°", "à¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢à¸™à¸°", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢",
        "à¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰à¸§à¹ˆà¸²", "à¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰", "à¸ˆà¸³à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢à¸™à¸°", "à¸ˆà¸³à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢", 
        "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¸«à¸™à¹ˆà¸­à¸¢à¸™à¸°", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¸«à¸™à¹ˆà¸­à¸¢à¸§à¹ˆà¸²", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¸«à¸™à¹ˆà¸­à¸¢", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¹„à¸§à¹‰à¸§à¹ˆà¸²", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¹„à¸§à¹‰",
        "à¸ˆà¸³à¹„à¸§à¹‰à¸§à¹ˆà¸²", "à¸šà¸±à¸™à¸—à¸¶à¸à¸§à¹ˆà¸²", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¸§à¹ˆà¸²", "à¸ˆà¸³à¸§à¹ˆà¸²", "à¸šà¸±à¸™à¸—à¸¶à¸à¹„à¸§à¹‰à¸§à¹ˆà¸²", "à¸šà¸±à¸™à¸—à¸¶à¸à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢à¸™à¸°", "à¸šà¸±à¸™à¸—à¸¶à¸à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢",
        "à¸ˆà¸”à¹„à¸§à¹‰à¸§à¹ˆà¸²", "à¸ˆà¸”à¸ˆà¸³à¸§à¹ˆà¸²", "à¸ˆà¸³à¹„à¸§à¹‰à¸™à¸°", "à¸ˆà¸³à¸™à¸°"
    ]
    matched_prefix = next((p for p in memory_prefixes if stripped_for_mem.startswith(p)), None)
    if matched_prefix:
        fact_content = stripped_for_mem[len(matched_prefix):].strip()
        fact_content = re.sub(r'^(?:à¸§à¹ˆà¸²|à¸™à¸°|à¸„à¸·à¸­|:\s*|,\s*|-\s*)+', '', fact_content).strip()
        if fact_content:
            success = add_mem0_fact(fact_content, "admin_miti")
            p_name, _ = choose_persona(fact_content)
            if success:
                if "à¸ªà¸¹à¸•à¸£à¸ªà¸µ" in fact_content and any(k in fact_content for k in ["à¹€à¸¨à¸©à¸ªà¸•à¸²à¸‡à¸„à¹Œ", "à¸›à¸±à¸”à¸¥à¸‡", "à¸›à¸µà¸”à¸¥à¸‡"]):
                    ans = (
                        f"ðŸ§  <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸šà¸±à¸™à¸—à¸¶à¸à¸à¸Žà¸à¸²à¸£à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸¹à¸•à¸£à¸œà¸ªà¸¡à¸ªà¸µà¹€à¸‚à¹‰à¸²à¸ªà¸¡à¸­à¸‡à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> ðŸŽ¨âœ¨\n\n"
                        f"ðŸ“Œ <i>\"{fact_content}\"</i>\n\n"
                        f"<i>(ðŸ’¡ à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸ˆà¸°à¸ˆà¸”à¸ˆà¸³à¹„à¸§à¹‰à¸§à¹ˆà¸²à¹€à¸§à¸¥à¸²à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸¹à¸•à¸£à¸ªà¸µà¸œà¸ªà¸¡ à¸«à¸²à¸à¸¡à¸µà¹€à¸¨à¸©à¸ªà¸•à¸²à¸‡à¸„à¹Œà¸ˆà¸°à¸›à¸±à¸”à¸¥à¸‡à¹€à¸›à¹‡à¸™à¸ˆà¸³à¸™à¸§à¸™à¹€à¸•à¹‡à¸¡à¸šà¸²à¸—à¹€à¸ªà¸¡à¸­ à¹à¸¥à¸°à¹ƒà¸Šà¹‰à¹€à¸‰à¸žà¸²à¸°à¸£à¸²à¸„à¸²à¸ªà¸µà¸œà¸ªà¸¡à¹€à¸—à¹ˆà¸²à¸™à¸±à¹‰à¸™ à¹„à¸¡à¹ˆà¸à¸£à¸°à¸—à¸šà¸ªà¸´à¸™à¸„à¹‰à¸²à¸­à¸·à¹ˆà¸™à¹ƒà¸™à¸£à¹‰à¸²à¸™à¸„à¹ˆà¸° ðŸ˜ŠðŸ’–)</i>"
                    )
                elif p_name == "ERIC":
                    ans = f"ðŸ¤µâ€â™‚ï¸ <b>à¸œà¸¡à¸šà¸±à¸™à¸—à¸¶à¸à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸™à¸µà¹‰à¸¥à¸‡à¹ƒà¸™à¸£à¸°à¸šà¸šà¸„à¸§à¸²à¸¡à¸ˆà¸³à¸–à¸²à¸§à¸£à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¸£à¸±à¸šà¸„à¸¸à¸“à¸¡à¸´à¸•à¸´:</b>\n\nðŸ“Œ <i>\"{fact_content}\"</i>\n\n<i>'à¸•à¸±à¸§à¹€à¸¥à¸‚à¹à¸¥à¸°à¸„à¸§à¸²à¸¡à¸ˆà¸³à¹„à¸¡à¹ˆà¹€à¸„à¸¢à¹‚à¸à¸«à¸' à¸œà¸¡à¸ˆà¸°à¸™à¸³à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸™à¸µà¹‰à¸¡à¸²à¹ƒà¸Šà¹‰à¸›à¸£à¸°à¸à¸­à¸šà¸à¸²à¸£à¸§à¸´à¹€à¸„à¸£à¸²à¸°à¸«à¹Œà¹ƒà¸™à¸„à¸£à¸±à¹‰à¸‡à¸–à¸±à¸”à¹„à¸›à¸„à¸£à¸±à¸š</i>"
                else:
                    ans = f"ðŸ§  <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸šà¸±à¸™à¸—à¸¶à¸à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹€à¸‚à¹‰à¸²à¸ªà¸¡à¸­à¸‡à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> âœ¨\n\nðŸ“Œ <i>\"{fact_content}\"</i>\n\n<i>à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸ˆà¸°à¸ˆà¸”à¸ˆà¸³à¹„à¸§à¹‰à¹à¸¥à¸°à¸™à¸³à¸¡à¸²à¹ƒà¸Šà¹‰à¸Šà¹ˆà¸§à¸¢à¸‡à¸²à¸™à¸žà¸µà¹ˆà¸•à¸´à¸•à¸¥à¸­à¸”à¹„à¸›à¸™à¸°à¸„à¸° ðŸ˜ŠðŸ’–</i>"
            else:
                ans = f"âš ï¸ à¸‚à¸­à¸­à¸ à¸±à¸¢à¸„à¹ˆà¸°/à¸„à¸£à¸±à¸š à¹„à¸¡à¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¸šà¸±à¸™à¸—à¸¶à¸à¸„à¸§à¸²à¸¡à¸ˆà¸³à¹„à¸”à¹‰à¹ƒà¸™à¸‚à¸“à¸°à¸™à¸µà¹‰"
            record_chat_turn(chat_id, text, ans, "MEMORY")
            bot.reply_to(message, ans)
            return
    
    clean_text = text.lower()
    topic = detect_topic(text)
    
    # 1. Live News Query
    if any(k in clean_text for k in ["à¸‚à¹ˆà¸²à¸§", "à¹€à¸¨à¸£à¸©à¸à¸à¸´à¸ˆ", "ai passport", "à¸£à¸²à¸„à¸²à¸™à¹‰à¸³à¸¡à¸±à¸™", "à¹€à¸‡à¸´à¸™à¹€à¸Ÿà¹‰à¸­"]) and not any(k in clean_text for k in ["à¸¢à¸­à¸”à¸‚à¸²à¸¢", "à¹ƒà¸™à¸£à¹‰à¸²à¸™", "à¸‚à¸­à¸‡à¹€à¸£à¸²", "à¸šà¸´à¸¥"]):
        stop_heartbeat = threading.Event()
        heartbeat_thread = threading.Thread(target=send_typing_heartbeat, args=(chat_id, stop_heartbeat))
        heartbeat_thread.daemon = True
        heartbeat_thread.start()
        try:
            news_res = fetch_live_news_summary(text, chat_id=chat_id, forced_mode=current_mode)
        finally:
            stop_heartbeat.set()
            
        if news_res:
            record_chat_turn(chat_id, text, news_res, "NEWS")
            bot.reply_to(message, f"ðŸ“° <b>à¸£à¸²à¸¢à¸‡à¸²à¸™à¸‚à¹ˆà¸²à¸§à¸ªà¸²à¸£à¹‚à¸”à¸¢à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´:</b> âœ¨\n\n{news_res}")
            return

    # 2. Action: Execute PO Draft Creation
    if any(k in clean_text for k in ["à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­", "à¹€à¸›à¸´à¸”à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­", "à¸­à¸­à¸à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­", "à¹€à¸›à¸´à¸” po", "à¸£à¹ˆà¸²à¸‡ po", "à¸ªà¸£à¹‰à¸²à¸‡ po"]) and not any(k in clean_text for k in ["à¹ƒà¸Šà¹ˆà¹„à¸«à¸¡", "à¹„à¸”à¹‰à¹„à¸«à¸¡", "à¸—à¸³à¸¢à¸±à¸‡à¹„à¸‡", "à¸­à¸¢à¹ˆà¸²à¸‡à¹„à¸£", "à¹„à¸”à¹‰à¸«à¸£à¸·à¸­à¹€à¸›à¸¥à¹ˆà¸²", "à¸—à¸³à¹„à¸”à¹‰à¹„à¸«à¸¡"]):
        try:
            bot.send_chat_action(chat_id, 'typing')
        except Exception:
            pass
        res = create_auto_po_draft()
        if res.get("success"):
            items_str = "\n".join([f"â€¢ ðŸ“¦ <b>{it['productName']}</b>: à¸ªà¸±à¹ˆà¸‡ {it['quantity']:.0f} à¸Šà¸´à¹‰à¸™ (à¸—à¸¸à¸™ @à¸¿{it['costPrice']:,.2f})" for it in res['items']])
            ans = (
                f"ðŸ‘©â€ðŸ’¼ <b>à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¸‰à¸šà¸±à¸šà¸£à¹ˆà¸²à¸‡ (PO Draft) à¹ƒà¸«à¹‰à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> ðŸ“‹âœ¨\n\n"
                f"â€¢ ðŸ“‘ <b>à¹€à¸¥à¸‚à¸—à¸µà¹ˆà¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­:</b> <code>{res['documentNo']}</code> (PO #{res['poId']})\n"
                f"â€¢ ðŸ¢ <b>à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œ:</b> {res['supplierName']}\n"
                f"â€¢ ðŸ’µ <b>à¸¢à¸­à¸”à¸£à¸§à¸¡à¸›à¸£à¸°à¸¡à¸²à¸“à¸à¸²à¸£:</b> à¸¿{res['totalAmount']:,.2f}\n"
                f"â€¢ ðŸ“¦ <b>à¸ˆà¸³à¸™à¸§à¸™à¸£à¸²à¸¢à¸à¸²à¸£:</b> {len(res['items'])} à¸£à¸²à¸¢à¸à¸²à¸£\n\n"
                f"<b>à¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸´à¸™à¸„à¹‰à¸²à¸—à¸µà¹ˆà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´:</b>\n{items_str}\n\n"
                f"ðŸ’¡ <i>à¸£à¸°à¸šà¸šà¸šà¸±à¸™à¸—à¸¶à¸ PO Draft à¹€à¸‚à¹‰à¸²à¹‚à¸›à¸£à¹à¸à¸£à¸¡ <b>POS Desktop</b> à¹à¸¥à¸° <b>S-Link</b> à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸° à¸žà¸µà¹ˆà¸•à¸´à¸ªà¸²à¸¡à¸²à¸£à¸–à¹€à¸›à¸´à¸”à¸”à¸¹à¹à¸¥à¸°à¸à¸”à¸¢à¸·à¸™à¸¢à¸±à¸™à¸ªà¸±à¹ˆà¸‡à¸‚à¸­à¸‡/à¸£à¸±à¸šà¸ªà¸´à¸™à¸„à¹‰à¸²à¹„à¸”à¹‰à¸—à¸±à¸™à¸—à¸µà¹€à¸¥à¸¢à¸™à¸°à¸„à¸°! ðŸ˜ŠðŸ’–</i>"
            )
            record_chat_turn(chat_id, text, ans, "SUPPLIER")
            bot.reply_to(message, ans)
            return
        else:
            bot.reply_to(message, f"ðŸ‘©â€ðŸ’¼ {res.get('error', 'à¸‚à¸­à¸­à¸ à¸±à¸¢à¸„à¹ˆà¸° à¹„à¸¡à¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¹„à¸”à¹‰à¹ƒà¸™à¸‚à¸“à¸°à¸™à¸µà¹‰')}")
            return

    # 2.5 Action: Quotation Generation & POS Push / LINE Preview Approval
    is_quote_or_order = (
        USER_ORDER_STATES.get(chat_id) or
        any(k in clean_text for k in ["or ", "or\n", "à¸ªà¸‚ ", "order", "à¸ªà¸±à¹ˆà¸‡à¸‚à¸­à¸‡", "à¹ƒà¸šà¹€à¸ªà¸™à¸­à¸£à¸²à¸„à¸²", "à¸‚à¸­à¹ƒà¸šà¹€à¸ªà¸™à¸­à¸£à¸²à¸„à¸²", "à¹ƒà¸šà¸ªà¹€à¸™à¸­", "à¸•à¸µà¸£à¸²à¸„à¸²", "à¸›à¸£à¸°à¹€à¸¡à¸´à¸™à¸£à¸²à¸„à¸²", "à¸„à¸³à¸™à¸§à¸“à¸£à¸²à¸„à¸²", "à¹€à¸ªà¸™à¸­à¸£à¸²à¸„à¸²", "à¹€à¸›à¸´à¸”à¸­à¸­à¹€à¸”à¸­à¸£à¹Œ", "à¸ªà¸£à¹‰à¸²à¸‡à¸£à¸²à¸¢à¸à¸²à¸£", "à¸—à¸³à¸à¹‰à¸²", "à¸‡à¸²à¸™à¸à¹‰à¸²", "à¹€à¸—à¸žà¸·à¹‰à¸™", "à¸à¹ˆà¸­à¸‰à¸²à¸š", "à¸ªà¹ˆà¸‡à¸—à¸µà¹ˆ"])
        or (len(re.findall(r'[à¸-à¹™a-zA-Z0-9_\-\.\*\(\)#]+\s*\d+(?:\.\d+)?', text)) >= 2 and any(k in clean_text for k in ['à¸—à¸£à¸²à¸¢', 'à¸«à¸´à¸™', 'à¸›à¸¹à¸™', 'à¹€à¸ªà¸·à¸­', 'à¸­à¸´à¸', 'à¸¥à¸§à¸”', 'à¹€à¸«à¸¥à¹‡à¸', 'à¸•à¸°à¸›à¸¹', 'à¸ªà¸à¸£à¸¹', 'à¹„à¸¡à¹‰', 'à¸ªà¸µ', 'à¸‹à¸µà¸¥à¸²à¸¢', 'à¸¢à¸´à¸›à¸‹à¸±à¹ˆà¸¡', 'à¸¢à¸´à¸šà¸‹à¸±à¹ˆà¸¡']))
        or (len(re.findall(r'[à¸-à¹™a-zA-Z0-9_\-\.\*\(\)#]+\s*\d+(?:\.\d+)?\s*[à¸-à¹™a-zA-Z]+', text)) >= 2)
    ) and not any(k in clean_text for k in ["à¹ƒà¸Šà¹ˆà¹„à¸«à¸¡", "à¹„à¸”à¹‰à¹„à¸«à¸¡", "à¸—à¸³à¹„à¸”à¹‰", "à¸­à¸¢à¹ˆà¸²à¸‡à¹„à¸£", "à¸¢à¸±à¸‡à¹„à¸‡", "à¹„à¸”à¹‰à¸«à¸£à¸·à¸­", "à¸¢à¸­à¸”à¸‚à¸²à¸¢", "à¹€à¸—à¹ˆà¸²à¹„à¸«à¸£à¹ˆ", "à¸à¸µà¹ˆà¸šà¸²à¸—", "à¸à¸µà¹ˆà¹‚à¸¡à¸‡"])
    
    if is_quote_or_order:
        try:
            bot.send_chat_action(chat_id, 'typing')
        except Exception:
            pass
        q_res = build_smart_quotation(text)
        if q_res:
            qt_id = q_res["doc_no"]
            PENDING_QUOTATIONS[qt_id] = q_res
            
            markup = make_quotation_markup(qt_id, q_res.get("candidates", []), q_res.get("customerId"))
            
            record_chat_turn(chat_id, text, q_res["html"], "QUOTATION")
            bot.reply_to(message, q_res["html"], reply_markup=markup)
            return

    # 3. Inquiry about PO Capability
    if ("à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­" in clean_text or "à¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­" in clean_text or "à¹€à¸›à¸´à¸” po" in clean_text) and any(k in clean_text for k in ["à¹ƒà¸Šà¹ˆà¹„à¸«à¸¡", "à¹„à¸”à¹‰à¹„à¸«à¸¡", "à¸—à¸³à¹„à¸”à¹‰", "à¸­à¸¢à¹ˆà¸²à¸‡à¹„à¸£", "à¸¢à¸±à¸‡à¹„à¸‡", "à¹„à¸”à¹‰à¸«à¸£à¸·à¸­", "à¹„à¸”à¹‰à¸”à¹‰à¸§à¸¢"]):
        ans = (
            "ðŸ‘©â€ðŸ’¼ <b>à¸ªà¸£à¹‰à¸²à¸‡à¹„à¸”à¹‰à¹à¸™à¹ˆà¸™à¸­à¸™ 100% à¹€à¸¥à¸¢à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> ðŸ“‹âœ¨\n\n"
            "à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¸Šà¹ˆà¸§à¸¢à¸£à¸§à¸šà¸£à¸§à¸¡à¸ªà¸´à¸™à¸„à¹‰à¸²à¸—à¸µà¹ˆà¸‚à¸²à¸”à¸ªà¸•à¹‡à¸­à¸ / à¸–à¸¶à¸‡à¸ˆà¸¸à¸”à¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­ à¹à¸¥à¹‰à¸§<b>à¹€à¸›à¸´à¸”à¹€à¸›à¹‡à¸™à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¸‰à¸šà¸±à¸šà¸£à¹ˆà¸²à¸‡ (PO Draft) à¸¥à¸‡à¸£à¸°à¸šà¸šà¸ªà¸•à¹‡à¸­à¸à¸£à¹‰à¸²à¸™à¹ƒà¸«à¹‰à¸—à¸±à¸™à¸—à¸µ</b>à¸„à¹ˆà¸°!\n\n"
            "ðŸ”¹ <b>à¸§à¸´à¸˜à¸µà¸à¸²à¸£à¹ƒà¸Šà¹‰à¸‡à¸²à¸™:</b>\n"
            "â€¢ à¹€à¸žà¸µà¸¢à¸‡à¸žà¸´à¸¡à¸žà¹Œà¸šà¸­à¸à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸§à¹ˆà¸² <i>'à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¸ªà¸´à¸™à¸„à¹‰à¸²à¸‚à¸²à¸”à¸ªà¸•à¹‡à¸­à¸'</i> à¸«à¸£à¸·à¸­ <i>'à¹€à¸›à¸´à¸” PO à¸ªà¸´à¸™à¸„à¹‰à¸²à¸‚à¸²à¸”à¸ªà¸•à¹‡à¸­à¸'</i>\n"
            "â€¢ à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸ˆà¸°à¸„à¸³à¸™à¸§à¸“à¸ˆà¸³à¸™à¸§à¸™à¸—à¸µà¹ˆà¸„à¸§à¸£à¸ªà¸±à¹ˆà¸‡à¹à¸¥à¸°à¸šà¸±à¸™à¸—à¸¶à¸à¹€à¸¥à¸‚à¸—à¸µà¹ˆ PO à¸¥à¸‡à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸£à¹‰à¸²à¸™à¹ƒà¸«à¹‰à¸—à¸±à¸™à¸—à¸µ\n"
            "â€¢ à¸žà¸µà¹ˆà¸•à¸´à¸«à¸£à¸·à¸­à¹à¸„à¸Šà¹€à¸Šà¸µà¸¢à¸£à¹Œà¸ªà¸²à¸¡à¸²à¸£à¸–à¹€à¸›à¸´à¸”à¸”à¸¹à¹à¸¥à¸°à¸à¸”à¸¢à¸·à¸™à¸¢à¸±à¸™à¸ªà¸±à¹ˆà¸‡à¸‚à¸­à¸‡/à¸£à¸±à¸šà¸‚à¸­à¸‡à¹€à¸‚à¹‰à¸²à¸ªà¸•à¹‡à¸­à¸à¹„à¸”à¹‰à¸ˆà¸²à¸à¸«à¸™à¹‰à¸²à¸ˆà¸­ <b>POS Desktop</b> à¸«à¸£à¸·à¸­à¹à¸­à¸› <b>S-Link</b> à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸„à¹ˆà¸°\n\n"
            "<i>à¸žà¸µà¹ˆà¸•à¸´à¸•à¹‰à¸­à¸‡à¸à¸²à¸£à¹ƒà¸«à¹‰à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¹€à¸›à¸´à¸”à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¸ªà¸´à¸™à¸„à¹‰à¸²à¸‚à¸²à¸”à¸ªà¸•à¹‡à¸­à¸à¸•à¸­à¸™à¸™à¸µà¹‰à¹€à¸¥à¸¢à¹„à¸«à¸¡à¸„à¸°? à¸žà¸´à¸¡à¸žà¹Œà¸šà¸­à¸à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸°! ðŸ˜ŠðŸ’–</i>"
        )
        record_chat_turn(chat_id, text, ans, "SUPPLIER")
        bot.reply_to(message, ans)
        return

    # 3.8 Server Infrastructure, Disk Space, Uptime & Hardware Sentinel
    server_kw = ["à¹€à¸‹à¸´à¸£à¹Œà¸Ÿà¹€à¸§à¸­à¸£à¹Œ", "à¹€à¸‹à¸´à¸Ÿà¹€à¸§à¸­à¸£à¹Œ", "server", "à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¹à¸¡à¹ˆ", "proxmox", "à¹‚à¸®à¸ªà¸•à¹Œ", "host"]
    hw_kw = ["à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆ", "à¸§à¹ˆà¸²à¸‡", "à¹€à¸«à¸¥à¸·à¸­", "à¹€à¸—à¹ˆà¸²à¹„à¸«à¸£à¹ˆ", "à¹€à¸—à¹ˆà¸²à¹„à¸£", "à¸ªà¹€à¸›à¸", "à¸ªà¹€à¸›à¸„", "à¸ªà¸–à¸²à¸™à¸°", "à¸„à¸§à¸²à¸¡à¸ˆà¸¸", "à¸®à¸²à¸£à¹Œà¸”à¸”à¸´à¸ªà¸à¹Œ", "à¸”à¸´à¸ªà¸à¹Œ", "disk", "storage", "à¹à¸£à¸¡", "ram", "cpu", "à¹‚à¸«à¸¥à¸”", "à¸à¸µà¹ˆ gb", "à¸à¸µà¹ˆà¸à¸´à¹Šà¸", "à¸à¸´à¸", "à¸ˆà¸¸", "à¸à¸µà¹ˆ core", "à¸à¸´à¸™à¹„à¸Ÿ", "à¹„à¸Ÿà¸ªà¸³à¸£à¸­à¸‡", "uptime", "à¸­à¸±à¸žà¹„à¸—à¸¡à¹Œ", "à¸­à¸±à¸šà¹„à¸—à¸¡à¹Œ", "à¸à¸µà¹ˆà¸§à¸±à¸™", "à¸à¸µà¹ˆà¸Šà¸±à¹ˆà¸§à¹‚à¸¡à¸‡", "à¸¥à¹ˆà¸¡", "à¸”à¸±à¸š", "à¹€à¸›à¹‡à¸™à¹„à¸‡", "à¸ªà¸ à¸²à¸ž", "à¸ªà¸ à¸²à¸žà¹à¸§à¸”à¸¥à¹‰à¸­à¸¡"]
    business_filter = ["à¸¢à¸­à¸”à¸‚à¸²à¸¢", "à¸ªà¸´à¸™à¸„à¹‰à¸²", "à¸ªà¸•à¹‡à¸­à¸", "à¸ªà¸•à¹Šà¸­à¸", "à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰", "à¸šà¸´à¸¥", "à¸Šà¹ˆà¸²à¸‡", "à¸›à¸¹à¸™", "à¸—à¸£à¸²à¸¢", "à¸£à¸²à¸„à¸²", "à¸„à¸™à¸‚à¸±à¸š"]
    
    is_server_query = (
        any(k in clean_text for k in server_kw) and 
        any(k in clean_text for k in hw_kw) and
        not any(k in clean_text for k in business_filter)
    ) or any(k in clean_text for k in [
        "à¸®à¸²à¸£à¹Œà¸”à¸”à¸´à¸ªà¸à¹Œ", "à¹€à¸™à¸·à¹‰à¸­à¸—à¸µà¹ˆ server", "à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆ server", "à¸ªà¹€à¸›à¸ server", "à¸ªà¹€à¸›à¸„ server", "à¸ªà¸–à¸²à¸™à¸° server", 
        "à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸§à¹ˆà¸²à¸‡ server", "à¸„à¸§à¸²à¸¡à¸ˆà¸¸ server", "à¹à¸£à¸¡ server", "cpu server", "uptime server", "à¸ªà¸ à¸²à¸ž server", 
        "à¸•à¸£à¸§à¸ˆà¸ªà¸ à¸²à¸ž server", "à¹€à¸Šà¹‡à¸„ server", "à¹€à¸Šà¹‡à¸„à¹€à¸‹à¸´à¸£à¹Œà¸Ÿà¹€à¸§à¸­à¸£à¹Œ", "à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸§à¹ˆà¸²à¸‡à¸—à¸µà¹ˆà¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¹„à¸”à¹‰à¹ƒà¸Šà¹‰à¸‡à¸²à¸™", "à¸”à¸´à¸ªà¸à¹Œà¸§à¹ˆà¸²à¸‡", "à¹à¸£à¸¡à¸§à¹ˆà¸²à¸‡"
    ])
    
    if is_server_query:
        server_res = get_live_server_infrastructure_report(text)
        record_chat_turn(chat_id, text, server_res, "SERVER")
        bot.reply_to(message, server_res)
        return

    # 4. Database Queries / Analytics / Store Operations âž” Handled by Smart Text-to-SQL + Dynamic Schema RAG
    db_trigger_keywords = [
        "à¸¢à¸­à¸”", "à¸‚à¸²à¸¢", "à¸«à¸™à¸µà¹‰", "à¸£à¸²à¸¢à¹„à¸”à¹‰", "à¸à¸³à¹„à¸£", "à¸„à¹ˆà¸²à¹ƒà¸Šà¹‰à¸ˆà¹ˆà¸²à¸¢", "à¸šà¸´à¸¥", "à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰", "à¸ªà¸•à¹‡à¸­à¸", "à¸ªà¸•à¹Šà¸­à¸", "à¸ªà¸´à¸™à¸„à¹‰à¸²", "à¸¥à¸¹à¸à¸„à¹‰à¸²", "à¸£à¸²à¸„à¸²", "à¸›à¸£à¸°à¸§à¸±à¸•à¸´", "à¹ƒà¸„à¸£", "à¸à¸µà¹ˆà¸Šà¸´à¹‰à¸™", "à¹€à¸«à¸¥à¸·à¸­", "à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡", "à¸„à¸™à¸‚à¸±à¸š", "à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œ", "à¸ªà¸±à¹ˆà¸‡", "à¸‹à¸·à¹‰à¸­", "à¹à¸™à¸§à¹‚à¸™à¹‰à¸¡", "à¸—à¸´à¸¨à¸—à¸²à¸‡", "à¸§à¸´à¹€à¸„à¸£à¸²à¸°à¸«à¹Œ", "à¸‚à¸²à¸¢à¸”à¸µ", "à¸«à¸¡à¸”", "à¹€à¸„à¸¥à¸·à¹ˆà¸­à¸™à¹„à¸«à¸§", "à¸ˆà¸¸à¸”à¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­", "à¸žà¸™à¸±à¸à¸‡à¸²à¸™", "à¹€à¸‡à¸´à¸™à¹€à¸šà¸´à¸", "à¹€à¸šà¸´à¸", "à¹€à¸‚à¹‰à¸²à¸‡à¸²à¸™", "à¸ªà¸²à¸¢", "à¹€à¸‡à¸´à¸™à¹€à¸”à¸·à¸­à¸™", "à¸£à¸–", "à¸—à¸°à¹€à¸šà¸µà¸¢à¸™", "à¸ˆà¹ˆà¸²à¸¢", "à¸­à¸­à¸™à¹„à¸¥à¸™à¹Œ", "à¸„à¸™à¸‡à¸²à¸™", "à¸¥à¸¹à¸à¸ˆà¹‰à¸²à¸‡", "à¸„à¸¹à¹ˆà¸„à¹‰à¸²", "à¹€à¸«à¸¥à¸·à¸­à¸„à¹‰à¸²à¸‡", "à¸„à¹‰à¸²à¸‡à¸ˆà¹ˆà¸²à¸¢", "à¸„à¹‰à¸²à¸‡à¸Šà¸³à¸£à¸°", "à¸¢à¸­à¸”à¸„à¹‰à¸²à¸‡", "à¸„à¹‰à¸²à¸‡à¸­à¸µà¸", "à¸„à¹‰à¸²à¸‡à¹€à¸—à¹ˆà¸²à¹„à¸«à¸£à¹ˆ", "à¹€à¸«à¸¥à¸·à¸­à¹€à¸—à¹ˆà¸²à¹„à¸«à¸£à¹ˆ", "à¸£à¸­à¸šà¸§à¸´à¹ˆà¸‡", "à¸à¸µà¹ˆà¸£à¸­à¸š",
        "à¹€à¸‡à¸´à¸™", "à¹€à¸‡à¸´à¸™à¹€à¸‚à¹‰à¸²", "à¹€à¸‡à¸´à¸™à¸­à¸­à¸", "à¹€à¸‡à¸´à¸™à¸ªà¸”", "à¹€à¸‡à¸´à¸™à¹€à¸‚à¹‰à¸²à¸£à¹‰à¸²à¸™", "à¸à¸£à¸°à¹à¸ªà¹€à¸‡à¸´à¸™à¸ªà¸”", "à¸£à¸²à¸¢à¸£à¸±à¸š", "à¸£à¸²à¸¢à¸ˆà¹ˆà¸²à¸¢", "à¹€à¸‡à¸´à¸™à¸«à¸¡à¸¸à¸™", "à¸ªà¸ à¸²à¸žà¸„à¸¥à¹ˆà¸­à¸‡", "à¸›à¸µà¸™à¸µà¹‰", "à¸—à¸±à¹‰à¸‡à¸›à¸µ", "à¹€à¸‡à¸´à¸™à¹€à¸‚à¹‰à¸²à¹€à¸—à¹ˆà¸²à¹„à¸«à¸£à¹ˆ", "à¹€à¸‡à¸´à¸™à¸­à¸­à¸à¹€à¸—à¹ˆà¸²à¹„à¸«à¸£à¹ˆ", "à¹€à¸—à¹ˆà¸²à¹„à¸«à¸£à¹ˆ", "à¸à¸µà¹ˆà¸šà¸²à¸—",
        "à¸•à¹‰à¸™à¸—à¸¸à¸™", "à¸£à¸²à¸„à¸²à¸—à¸¸à¸™", "à¸—à¸¸à¸™", "à¸›à¸£à¸±à¸šà¸ªà¸¹à¸‡à¸‚à¸¶à¹‰à¸™", "à¸ªà¸¹à¸‡à¸‚à¸¶à¹‰à¸™", "à¹à¸žà¸‡à¸‚à¸¶à¹‰à¸™", "à¹€à¸žà¸´à¹ˆà¸¡à¸‚à¸¶à¹‰à¸™", "à¸¥à¸”à¸¥à¸‡", "à¸–à¸¹à¸à¸¥à¸‡", "à¸ªà¹ˆà¸§à¸™à¸•à¹ˆà¸²à¸‡", "à¸¡à¸²à¸£à¹Œà¸ˆà¸´à¹‰à¸™", "à¸à¸³à¹„à¸£à¸«à¸”", "wac", "à¹€à¸‰à¸¥à¸µà¹ˆà¸¢à¸–à¹ˆà¸§à¸‡à¸™à¹‰à¸³à¸«à¸™à¸±à¸"
    ]
    is_db_query = any(k in text for k in db_trigger_keywords) and not any(k in text for k in ["à¹€à¸—à¸žà¸·à¹‰à¸™", "à¸œà¸ªà¸¡à¸›à¸¹à¸™", "à¸à¸µà¹ˆà¸„à¸´à¸§", "à¹ƒà¸Šà¹‰à¸›à¸¹à¸™à¸à¸µà¹ˆà¸–à¸¸à¸‡", "à¸à¹‰à¸²à¸à¸µà¹ˆà¹à¸œà¹ˆà¸™", "à¹ƒà¸Šà¹ˆà¹„à¸«à¸¡", "à¸—à¸³à¹„à¸”à¹‰à¹„à¸«à¸¡", "à¹ƒà¸šà¹€à¸ªà¸™à¸­à¸£à¸²à¸„à¸²", "à¹€à¸ªà¸™à¸­à¸£à¸²à¸„à¸²", "à¸•à¸µà¸£à¸²à¸„à¸²", "à¸›à¸£à¸°à¹€à¸¡à¸´à¸™à¸£à¸²à¸„à¸²"])
    
    if is_db_query:
        stop_heartbeat = threading.Event()
        heartbeat_thread = threading.Thread(target=send_typing_heartbeat, args=(chat_id, stop_heartbeat))
        heartbeat_thread.daemon = True
        heartbeat_thread.start()
        
        try:
            p_choice, _ = choose_persona(text)
            sql = generate_sql_for_query(text, chat_id)
            if sql:
                logger.info(f"Generated SQL: {sql}")
                data = execute_safe_select_query(sql)
                if data is not None:
                    if len(data) > 0:
                        formatted_answer = format_data_with_jennie(text, data, chat_id, forced_mode=current_mode, persona=p_choice)
                        if formatted_answer:
                            active_t = topic or get_last_active_topic(chat_id)
                            record_chat_turn(chat_id, text, formatted_answer, active_t)
                            bot.reply_to(message, formatted_answer)
                            return
                        else:
                            if p_choice == "ERIC":
                                ans = f"ðŸ¤µâ€â™‚ï¸ <b>à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸•à¸±à¸§à¹€à¸¥à¸‚à¸ˆà¸£à¸´à¸‡à¸ˆà¸²à¸à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸„à¸£à¸±à¸šà¸„à¸¸à¸“à¸¡à¸´à¸•à¸´:</b>\n\n{json.dumps(data, ensure_ascii=False, indent=2, default=str)}"
                            else:
                                ans = f"ðŸ‘©â€ðŸ’¼ <b>à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸„à¹‰à¸™à¸žà¸šà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ˆà¸²à¸à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸”à¸±à¸‡à¸™à¸µà¹‰à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´:</b>\n\n{json.dumps(data, ensure_ascii=False, indent=2, default=str)}"
                            record_chat_turn(chat_id, text, ans, topic)
                            bot.reply_to(message, ans)
                            return
                    else:
                        if any(k in clean_text for k in ["à¸›à¸£à¸±à¸šà¸£à¸²à¸„à¸²", "à¸‚à¸¶à¹‰à¸™à¸£à¸²à¸„à¸²", "à¸¥à¸”à¸£à¸²à¸„à¸²", "à¸›à¸£à¸°à¸§à¸±à¸•à¸´à¸£à¸²à¸„à¸²"]):
                            if p_choice == "ERIC":
                                ans = (
                                    "ðŸ¤µâ€â™‚ï¸ <b>à¸£à¸²à¸¢à¸‡à¸²à¸™à¸à¸²à¸£à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸›à¸£à¸°à¸§à¸±à¸•à¸´à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­/à¸£à¸±à¸šà¹€à¸‚à¹‰à¸² (PO) à¸„à¸£à¸±à¸šà¸„à¸¸à¸“à¸¡à¸´à¸•à¸´</b> ðŸ“‹\n\n"
                                    "à¹„à¸¡à¹ˆà¸žà¸šà¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸´à¸™à¸„à¹‰à¸²à¸—à¸µà¹ˆà¸¡à¸µà¸à¸²à¸£à¸›à¸£à¸±à¸šà¸£à¸²à¸„à¸²à¸—à¸¸à¸™à¹ƒà¸™à¸Šà¹ˆà¸§à¸‡à¹€à¸§à¸¥à¸²à¸—à¸µà¹ˆà¸£à¸°à¸šà¸¸à¸„à¸£à¸±à¸š à¸•à¹‰à¸™à¸—à¸¸à¸™à¸ªà¸´à¸™à¸„à¹‰à¸²à¸¢à¸±à¸‡à¸„à¸‡à¹€à¸”à¸´à¸¡à¸•à¸²à¸¡à¹ƒà¸šà¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸ˆà¸²à¸à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œà¸„à¸£à¸±à¸š"
                                )
                            else:
                                ans = (
                                    "ðŸ‘©â€ðŸ’¼ <b>à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸›à¸£à¸°à¸§à¸±à¸•à¸´à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­/à¸£à¸±à¸šà¹€à¸‚à¹‰à¸² (PO) à¹ƒà¸«à¹‰à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´</b> ðŸ“‹âœ¨\n\n"
                                    "à¹„à¸¡à¹ˆà¸žà¸šà¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸´à¸™à¸„à¹‰à¸²à¸—à¸µà¹ˆà¸¡à¸µà¸à¸²à¸£à¸›à¸£à¸±à¸šà¸£à¸²à¸„à¸²à¸—à¸¸à¸™à¹ƒà¸™à¸Šà¹ˆà¸§à¸‡à¹€à¸§à¸¥à¸²à¸—à¸µà¹ˆà¸£à¸°à¸šà¸¸à¹€à¸¥à¸¢à¸„à¹ˆà¸° (à¸•à¹‰à¸™à¸—à¸¸à¸™à¸‚à¸­à¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²à¸—à¸µà¹ˆà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¹€à¸‚à¹‰à¸²à¸¡à¸²à¸¢à¸±à¸‡à¸„à¸‡à¹€à¸”à¸´à¸¡à¸•à¸²à¸¡à¹ƒà¸šà¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸„à¹ˆà¸°) ðŸ˜ŠðŸ’–\n\n"
                                    "<i>(ðŸ’¡ à¸«à¸¡à¸²à¸¢à¹€à¸«à¸•à¸¸: à¸£à¸°à¸šà¸šà¸ªà¸•à¹‡à¸­à¸à¸«à¸¥à¸±à¸à¸‚à¸­à¸‡à¸£à¹‰à¸²à¸™à¹€à¸£à¸²à¹€à¸à¹‡à¸šà¹€à¸‰à¸žà¸²à¸°à¸£à¸²à¸„à¸²à¸›à¸±à¸ˆà¸ˆà¸¸à¸šà¸±à¸™ à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸›à¸£à¸°à¸§à¸±à¸•à¸´à¸£à¸²à¸„à¸²à¸ˆà¸¶à¸‡à¸­à¸´à¸‡à¸ˆà¸²à¸à¹ƒà¸šà¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸ªà¸´à¸™à¸„à¹‰à¸² PO à¸ˆà¸²à¸à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œà¸„à¹ˆà¸° à¸«à¸²à¸à¸žà¸µà¹ˆà¸•à¸´à¸•à¹‰à¸­à¸‡à¸à¸²à¸£à¸”à¸¹à¸£à¸²à¸„à¸²à¸›à¸±à¸ˆà¸ˆà¸¸à¸šà¸±à¸™à¸‚à¸­à¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²à¸•à¸±à¸§à¹„à¸«à¸™ à¸žà¸´à¸¡à¸žà¹Œà¸šà¸­à¸à¸Šà¸·à¹ˆà¸­à¸ªà¸´à¸™à¸„à¹‰à¸²à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸°)</i>"
                                )
                        else:
                            if p_choice == "ERIC":
                                ans = "ðŸ¤µâ€â™‚ï¸ à¸ˆà¸²à¸à¸à¸²à¸£à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥ à¹„à¸¡à¹ˆà¸žà¸šà¸£à¸²à¸¢à¸à¸²à¸£à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸—à¸µà¹ˆà¸•à¸£à¸‡à¸•à¸²à¸¡à¹€à¸‡à¸·à¹ˆà¸­à¸™à¹„à¸‚à¸„à¸£à¸±à¸šà¸„à¸¸à¸“à¸¡à¸´à¸•à¸´"
                            else:
                                ans = "ðŸ‘©â€ðŸ’¼ à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹ƒà¸™à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹ƒà¸«à¹‰à¹à¸¥à¹‰à¸§ à¹„à¸¡à¹ˆà¸žà¸šà¸£à¸²à¸¢à¸à¸²à¸£à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸—à¸µà¹ˆà¸•à¸£à¸‡à¸à¸±à¸šà¹€à¸‡à¸·à¹ˆà¸­à¸™à¹„à¸‚à¸™à¸µà¹‰à¹€à¸¥à¸¢à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´ ðŸ˜ŠðŸ’–"
                        record_chat_turn(chat_id, text, ans, topic)
                        bot.reply_to(message, ans)
                        return
                else:
                    if p_choice == "ERIC":
                        ans = "ðŸ¤µâ€â™‚ï¸ à¸‚à¸­à¸­à¸ à¸±à¸¢à¸„à¸£à¸±à¸šà¸„à¸¸à¸“à¸¡à¸´à¸•à¸´ à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸„à¸³à¸ªà¸±à¹ˆà¸‡à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ªà¹ˆà¸§à¸™à¸™à¸µà¹‰à¹à¸¥à¹‰à¸§à¹„à¸¡à¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¸”à¸¶à¸‡à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹„à¸”à¹‰à¹ƒà¸™à¸‚à¸“à¸°à¸™à¸µà¹‰ à¸à¸£à¸¸à¸“à¸²à¸£à¸°à¸šà¸¸à¹€à¸‡à¸·à¹ˆà¸­à¸™à¹„à¸‚à¸«à¸£à¸·à¸­à¸Šà¹ˆà¸§à¸‡à¹€à¸§à¸¥à¸²à¹ƒà¸«à¸¡à¹ˆà¸­à¸µà¸à¸„à¸£à¸±à¹‰à¸‡à¸„à¸£à¸±à¸š"
                    else:
                        ans = "ðŸ‘©â€ðŸ’¼ à¸‚à¸­à¸­à¸ à¸±à¸¢à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´ à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸„à¸³à¸ªà¸±à¹ˆà¸‡à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ªà¹ˆà¸§à¸™à¸™à¸µà¹‰à¹à¸¥à¹‰à¸§à¹„à¸¡à¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¸”à¸¶à¸‡à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹„à¸”à¹‰à¹ƒà¸™à¸‚à¸“à¸°à¸™à¸µà¹‰ à¸žà¸µà¹ˆà¸•à¸´à¸¥à¸­à¸‡à¸£à¸°à¸šà¸¸à¸Šà¹ˆà¸§à¸‡à¹€à¸§à¸¥à¸²à¸«à¸£à¸·à¸­à¸Šà¸·à¹ˆà¸­à¸ªà¸´à¸™à¸„à¹‰à¸²à¹ƒà¸«à¸¡à¹ˆà¸­à¸µà¸à¸„à¸£à¸±à¹‰à¸‡à¸™à¸°à¸„à¸° ðŸ˜ŠðŸ’–"
                    record_chat_turn(chat_id, text, ans, topic)
                    bot.reply_to(message, ans)
                    return
            else:
                if p_choice == "ERIC":
                    ans = "ðŸ¤µâ€â™‚ï¸ à¸à¸³à¸¥à¸±à¸‡à¸žà¸¢à¸²à¸¢à¸²à¸¡à¸„à¹‰à¸™à¸«à¸²à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ªà¹ˆà¸§à¸™à¸™à¸µà¹‰à¹ƒà¸«à¹‰à¸„à¸¸à¸“à¸¡à¸´à¸•à¸´ à¹à¸•à¹ˆà¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¸žà¸šà¸•à¸²à¸£à¸²à¸‡à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸—à¸µà¹ˆà¸•à¸£à¸‡à¸à¸±à¸™ à¸à¸£à¸¸à¸“à¸²à¸£à¸°à¸šà¸¸à¸„à¸³à¸–à¸²à¸¡à¹ƒà¸«à¹‰à¹€à¸ˆà¸²à¸°à¸ˆà¸‡à¸‚à¸¶à¹‰à¸™à¸„à¸£à¸±à¸š"
                else:
                    ans = "ðŸ‘©â€ðŸ’¼ à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸à¸³à¸¥à¸±à¸‡à¸žà¸¢à¸²à¸¢à¸²à¸¡à¸„à¹‰à¸™à¸«à¸²à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ªà¹ˆà¸§à¸™à¸™à¸µà¹‰à¹ƒà¸«à¹‰à¸žà¸µà¹ˆà¸•à¸´ à¹à¸•à¹ˆà¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¸žà¸šà¸•à¸²à¸£à¸²à¸‡à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸—à¸µà¹ˆà¸•à¸£à¸‡à¸à¸±à¸™ à¸žà¸µà¹ˆà¸•à¸´à¸¥à¸­à¸‡à¸–à¸²à¸¡à¹à¸šà¸šà¸£à¸°à¸šà¸¸à¹€à¸ˆà¸²à¸°à¸ˆà¸‡à¸”à¸¹à¸™à¸°à¸„à¸° ðŸ˜ŠðŸ’–"
                record_chat_turn(chat_id, text, ans, topic)
                bot.reply_to(message, ans)
                return
        finally:
            stop_heartbeat.set()

    # 5. General Conversation & Strategic Advice âž” Handled by Hybrid AI
    stop_heartbeat = threading.Event()
    heartbeat_thread = threading.Thread(target=send_typing_heartbeat, args=(chat_id, stop_heartbeat))
    heartbeat_thread.daemon = True
    heartbeat_thread.start()
    
    try:
        p_choice, _ = choose_persona(text)
        ai_response = ask_jennie(text, chat_id, forced_mode=current_mode, persona=p_choice)
    finally:
        stop_heartbeat.set()

    if ai_response:
        record_chat_turn(chat_id, text, ai_response, topic)
        bot.reply_to(message, ai_response)
    else:
        if p_choice == "ERIC":
            bot.reply_to(message, "ðŸ¤µâ€â™‚ï¸ à¸œà¸¡à¸žà¸£à¹‰à¸­à¸¡à¸”à¸¹à¹à¸¥à¸•à¸±à¸§à¹€à¸¥à¸‚à¹à¸¥à¸°à¸à¸²à¸£à¹€à¸‡à¸´à¸™à¹ƒà¸«à¹‰à¸„à¸¸à¸“à¸¡à¸´à¸•à¸´à¹€à¸ªà¸¡à¸­à¸„à¸£à¸±à¸š à¸¡à¸µà¸ªà¹ˆà¸§à¸™à¹„à¸«à¸™à¸•à¹‰à¸­à¸‡à¸à¸²à¸£à¹ƒà¸«à¹‰à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹à¸ˆà¹‰à¸‡à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸„à¸£à¸±à¸š")
        else:
            bot.reply_to(message, "ðŸ‘©â€ðŸ’¼ à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸žà¸£à¹‰à¸­à¸¡à¸Šà¹ˆà¸§à¸¢à¸‡à¸²à¸™à¸žà¸µà¹ˆà¸•à¸´à¹€à¸ªà¸¡à¸­à¸„à¹ˆà¸° à¸žà¸µà¹ˆà¸•à¸´à¸¥à¸­à¸‡à¸šà¸­à¸à¸ªà¸´à¹ˆà¸‡à¸—à¸µà¹ˆà¸•à¹‰à¸­à¸‡à¸à¸²à¸£à¹ƒà¸«à¹‰à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸Šà¹ˆà¸§à¸¢à¸”à¸¹à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸° ðŸ˜ŠðŸ’–")

@bot.callback_query_handler(func=lambda call: True)
def handle_callback_query(call):
    chat_id = call.message.chat.id
    data = call.data
    
    # Bill Manager Action Callbacks
    if data.startswith(("view_bill:", "view_photo:", "pay_bill:", "unpay_bill:", "pay_all:")):
        from invoice_engine import bill_manager
        bill_manager.handle_bill_callback(bot, types, call)
        return

    # Fuel Price Action Callbacks
    if data.startswith("fuel_price:"):
        parts = data.split(":")
        action = parts[1]
        if action == "update":
            price_val = float(parts[2])
            date_val = parts[3] if len(parts) > 3 else datetime.now().strftime("%Y-%m-%d")
            conn = get_db_connection()
            if conn:
                try:
                    with conn.cursor() as cur:
                        cur.execute("""
                            INSERT INTO fuel_prices (effective_date, price_per_liter, note)
                            VALUES (%s, %s, 'à¸›à¸£à¸±à¸šà¸£à¸²à¸„à¸²à¸œà¹ˆà¸²à¸™ Telegram à¹‚à¸”à¸¢à¸žà¸µà¹ˆà¸•à¸´')
                            ON DUPLICATE KEY UPDATE price_per_liter = VALUES(price_per_liter), note = VALUES(note)
                        """, (date_val, price_val))
                    conn.commit()
                    bot.answer_callback_query(call.id, f"âœ… à¸šà¸±à¸™à¸—à¸¶à¸à¸£à¸²à¸„à¸² à¸¿{price_val:.2f} à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°!")
                    try:
                        bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
                    except Exception:
                        pass
                    bot.send_message(
                        chat_id,
                        f"âœ… <b>à¸­à¸±à¸›à¹€à¸”à¸•à¸£à¸²à¸„à¸²à¸•à¹‰à¸™à¸—à¸¸à¸™à¸™à¹‰à¸³à¸¡à¸±à¸™à¸”à¸µà¹€à¸‹à¸¥à¹ƒà¸™à¸£à¸°à¸šà¸šà¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> â›½ðŸ’¨\n\n"
                        f"â€¢ <b>à¸£à¸²à¸„à¸²à¸™à¹‰à¸³à¸¡à¸±à¸™à¸”à¸µà¹€à¸‹à¸¥ (à¹„à¸®à¸”à¸µà¹€à¸‹à¸¥ S):</b> <code>à¸¿{price_val:.2f}</code> à¸š./à¸¥à¸´à¸•à¸£\n"
                        f"â€¢ <b>à¸§à¸±à¸™à¸—à¸µà¹ˆà¸¡à¸µà¸œà¸¥:</b> {date_val}\n"
                        f"â€¢ <b>à¸ªà¸–à¸²à¸™à¸°:</b> à¸£à¸°à¸šà¸šà¸ˆà¸±à¸”à¸ªà¹ˆà¸‡à¹à¸¥à¸°à¸„à¸³à¸™à¸§à¸“à¸„à¹ˆà¸²à¸™à¹‰à¸³à¸¡à¸±à¸™ POS Desktop à¸ˆà¸°à¹ƒà¸Šà¹‰à¸£à¸²à¸„à¸²à¸™à¸µà¹‰à¸—à¸±à¸™à¸—à¸µà¸„à¹ˆà¸° ðŸššâœ¨",
                        parse_mode="HTML"
                    )
                except Exception as e:
                    logger.error(f"Error updating fuel price via callback: {e}")
                    bot.answer_callback_query(call.id, f"âŒ à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”: {e}", show_alert=True)
                finally:
                    conn.close()
            else:
                bot.answer_callback_query(call.id, "âŒ à¹„à¸¡à¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¹€à¸Šà¸·à¹ˆà¸­à¸¡à¸•à¹ˆà¸­à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹„à¸”à¹‰à¸„à¹ˆà¸°", show_alert=True)
            return

        elif action == "ignore":
            bot.answer_callback_query(call.id, "ðŸ‘Œ à¸£à¸±à¸šà¸—à¸£à¸²à¸šà¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´ à¹ƒà¸Šà¹‰à¸£à¸²à¸„à¸²à¹€à¸”à¸´à¸¡à¹ƒà¸™à¸£à¸°à¸šà¸š")
            try:
                bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
            except Exception:
                pass
            return


    # Direct photo action selectors
    if data.startswith("proc_ord:"):
        p_path = data.split(":", 1)[1]
        try:
            bot.delete_message(chat_id, call.message.message_id)
        except Exception:
            pass
        process_order_photo(chat_id, p_path, caption="")
        return
    elif data.startswith("proc_inv:"):
        p_path = data.split(":", 1)[1]
        try:
            bot.delete_message(chat_id, call.message.message_id)
        except Exception:
            pass
        process_invoice_photo(chat_id, p_path)
        return
    elif data.startswith("proc_paint:"):
        p_path = data.split(":", 1)[1]
        try:
            bot.delete_message(chat_id, call.message.message_id)
        except Exception:
            pass
        if chat_id not in PHOTO_BATCH_BUFFERS:
            PHOTO_BATCH_BUFFERS[chat_id] = {'photos': [], 'timer': None}
        PHOTO_BATCH_BUFFERS[chat_id]['photos'].append(p_path)
        process_buffered_photos(chat_id)
        return

    if data.startswith("conf_exp:"):
        draft_id = data.split(":", 1)[1]
        draft = PENDING_EXPENSE_DRAFTS.pop(draft_id, None)
        if not draft:
            bot.answer_callback_query(call.id, "âš ï¸ à¸£à¸²à¸¢à¸à¸²à¸£à¸™à¸µà¹‰à¸«à¸¡à¸”à¸­à¸²à¸¢à¸¸ à¸–à¸¹à¸à¸šà¸±à¸™à¸—à¸¶à¸ à¸«à¸£à¸·à¸­à¸–à¸¹à¸à¸¢à¸à¹€à¸¥à¸´à¸à¹„à¸›à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°", show_alert=True)
            return

        exp_res = record_expense_to_db(
            title=draft['title'],
            amount=draft['amount'],
            category=draft['category'],
            note=draft['note'],
            expense_date=draft.get('expense_date')
        )
        if not exp_res:
            bot.answer_callback_query(call.id, "âŒ à¹„à¸¡à¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¸šà¸±à¸™à¸—à¸¶à¸à¸¥à¸‡à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹„à¸”à¹‰ à¸à¸£à¸¸à¸“à¸²à¸¥à¸­à¸‡à¹ƒà¸«à¸¡à¹ˆà¸­à¸µà¸à¸„à¸£à¸±à¹‰à¸‡à¸„à¹ˆà¸°", show_alert=True)
            return

        bot.answer_callback_query(call.id, "âœ… à¸šà¸±à¸™à¸—à¸¶à¸à¸£à¸²à¸¢à¸à¸²à¸£à¸ˆà¹ˆà¸²à¸¢à¸¥à¸‡à¸£à¸°à¸šà¸šà¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°!")

        cat_emoji = {
            "à¸™à¹‰à¸³à¸¡à¸±à¸™": "â›½",
            "à¸ªà¸´à¸™à¸„à¹‰à¸²à¸ªà¸´à¹‰à¸™à¹€à¸›à¸¥à¸·à¸­à¸‡": "ðŸ“¦",
            "à¸‹à¹ˆà¸­à¸¡à¸šà¸³à¸£à¸¸à¸‡": "ðŸ”§",
            "à¹€à¸‡à¸´à¸™à¹€à¸”à¸·à¸­à¸™": "ðŸ‘¥",
            "à¸—à¸±à¹ˆà¸§à¹„à¸›": "ðŸ“‘"
        }.get(exp_res['category'], "ðŸ’¸")

        post_markup = types.InlineKeyboardMarkup()
        post_markup.add(types.InlineKeyboardButton("ðŸ—‘ï¸ à¸‚à¸­à¸¢à¸à¹€à¸¥à¸´à¸à¸£à¸²à¸¢à¸à¸²à¸£à¸™à¸µà¹‰", callback_data=f"del_exp:{exp_res['id']}"))

        resp = (
            f"ðŸ’¸ <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸šà¸±à¸™à¸—à¸¶à¸à¸£à¸²à¸¢à¸à¸²à¸£à¸ˆà¹ˆà¸²à¸¢à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°!</b> âœ…âœ¨\n\n"
            f"â€¢ ðŸ·ï¸ <b>à¸£à¸²à¸¢à¸à¸²à¸£:</b> <b>{exp_res['title']}</b>\n"
            f"â€¢ ðŸ’µ <b>à¸ˆà¸³à¸™à¸§à¸™à¹€à¸‡à¸´à¸™:</b> <b>à¸¿{exp_res['amount']:,.2f}</b>\n"
            f"â€¢ {cat_emoji} <b>à¸«à¸¡à¸§à¸”à¸«à¸¡à¸¹à¹ˆ:</b> <b>{exp_res['category']}</b>\n"
            f"â€¢ ðŸ“… <b>à¸§à¸±à¸™à¹€à¸§à¸¥à¸²:</b> {exp_res['expense_date']}\n\n"
            f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
            f"ðŸ“Š <b>à¸¢à¸­à¸”à¸£à¸§à¸¡à¸£à¸²à¸¢à¸ˆà¹ˆà¸²à¸¢à¸§à¸±à¸™à¸™à¸µà¹‰:</b> <b>à¸¿{exp_res['today_total']:,.2f}</b>\n"
            f"<i>(à¸šà¸±à¸™à¸—à¸¶à¸à¹€à¸‚à¹‰à¸²à¸£à¸°à¸šà¸š POS à¸—à¸±à¸™à¸—à¸µ à¸«à¸²à¸à¸•à¹‰à¸­à¸‡à¸à¸²à¸£à¸¥à¸šà¸ªà¸²à¸¡à¸²à¸£à¸–à¸à¸”à¸¢à¸à¹€à¸¥à¸´à¸à¹„à¸”à¹‰à¸„à¹ˆà¸°)</i>"
        )
        try:
            bot.edit_message_text(
                resp,
                chat_id,
                call.message.message_id,
                parse_mode="HTML",
                reply_markup=post_markup
            )
        except Exception as e:
            logger.error(f"Error editing message on conf_exp: {e}")
        return

    if data.startswith("cancel_exp:"):
        draft_id = data.split(":", 1)[1]
        draft = PENDING_EXPENSE_DRAFTS.pop(draft_id, None)
        title_str = f" ({draft['title']})" if draft and draft.get('title') else ""
        bot.answer_callback_query(call.id, "âŒ à¸¢à¸à¹€à¸¥à¸´à¸à¸£à¸²à¸¢à¸à¸²à¸£à¸™à¸µà¹‰à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°")
        try:
            bot.edit_message_text(
                f"âŒ <b>à¸¢à¸à¹€à¸¥à¸´à¸à¸£à¸²à¸¢à¸à¸²à¸£à¸ˆà¹ˆà¸²à¸¢{title_str}à¹à¸¥à¹‰à¸§</b>\n<i>(à¹„à¸¡à¹ˆà¸¡à¸µà¸à¸²à¸£à¸šà¸±à¸™à¸—à¸¶à¸à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹ƒà¸”à¹† à¸¥à¸‡à¸£à¸°à¸šà¸šà¸„à¹ˆà¸°)</i>",
                chat_id,
                call.message.message_id,
                parse_mode="HTML"
            )
        except Exception as e:
            logger.error(f"Error editing message on cancel_exp: {e}")
        return

    if data.startswith("del_exp:"):
        exp_id = int(data.split(":")[1])
        conn = get_db_connection()
        if conn:
            try:
                with conn.cursor() as cur:
                    cur.execute("SELECT title, amount FROM expense WHERE id = %s", (exp_id,))
                    row = cur.fetchone()
                    if row:
                        cur.execute("DELETE FROM expense WHERE id = %s", (exp_id,))
                        conn.commit()
                        bot.edit_message_text(
                            f"ðŸ—‘ï¸ <i>à¸¢à¸à¹€à¸¥à¸´à¸à¸£à¸²à¸¢à¸à¸²à¸£à¸ˆà¹ˆà¸²à¸¢ ID {exp_id} ({row['title']} - à¸¿{float(row['amount']):,.2f}) à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°</i>",
                            chat_id,
                            call.message.message_id,
                            parse_mode="HTML"
                        )
                    else:
                        bot.answer_callback_query(call.id, "à¹„à¸¡à¹ˆà¸žà¸šà¸£à¸²à¸¢à¸à¸²à¸£à¸™à¸µà¹‰à¸«à¸£à¸·à¸­à¸–à¸¹à¸à¸¥à¸šà¹„à¸›à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°")
            except Exception as e:
                logger.error(f"Error deleting expense: {e}")
                bot.answer_callback_query(call.id, f"à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”: {e}")
            finally:
                conn.close()
        return

    if data.startswith("set_cust:"):
        parts = data.split(":")
        qt_id = parts[1]
        target_cust_id = int(parts[2])
        qt = PENDING_QUOTATIONS.get(qt_id)
        if not qt:
            bot.answer_callback_query(call.id, "âš ï¸ à¸£à¸²à¸¢à¸à¸²à¸£à¸™à¸µà¹‰à¸«à¸¡à¸”à¸­à¸²à¸¢à¸¸à¸«à¸£à¸·à¸­à¸”à¸³à¹€à¸™à¸´à¸™à¸à¸²à¸£à¹„à¸›à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°", show_alert=True)
            return
            
        candidates = qt.get("candidates", [])
        if target_cust_id == 0:
            qt["customerId"] = None
            qt["customer_name"] = "à¸¥à¸¹à¸à¸„à¹‰à¸²à¸—à¸±à¹ˆà¸§à¹„à¸› (à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™)"
            qt["phone"] = ""
            qt["line_user_id"] = None
        else:
            chosen = next((c for c in candidates if c["id"] == target_cust_id), None)
            if chosen:
                qt["customerId"] = chosen["id"]
                qt["customer_name"] = f"{chosen['firstName']} {chosen['lastName'] or ''}".strip()
                qt["phone"] = chosen.get("phone", "")
                qt["line_user_id"] = chosen.get("line_user_id")
                
        new_html = render_quotation_html(qt)
        qt["html"] = new_html
        new_markup = make_quotation_markup(qt_id, candidates, target_cust_id)
        
        bot.answer_callback_query(call.id, f"âœ… à¹€à¸¥à¸·à¸­à¸: {qt['customer_name']}")
        try:
            bot.edit_message_text(new_html, chat_id, call.message.message_id, parse_mode="HTML", reply_markup=new_markup)
        except Exception as e:
            logger.warning(f"Error editing message for set_cust: {e}")

    elif data.startswith("pos_push:"):
        qt_id = data.split(":", 1)[1]
        qt = PENDING_QUOTATIONS.get(qt_id)
        if not qt:
            bot.answer_callback_query(call.id, "âš ï¸ à¸£à¸²à¸¢à¸à¸²à¸£à¸™à¸µà¹‰à¸«à¸¡à¸”à¸­à¸²à¸¢à¸¸à¸«à¸£à¸·à¸­à¸”à¸³à¹€à¸™à¸´à¸™à¸à¸²à¸£à¹„à¸›à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°", show_alert=True)
            return
            
        res = create_online_order_from_quote(qt)
        if res.get("success"):
            bot.answer_callback_query(call.id, "âœ… à¸ªà¹ˆà¸‡à¹€à¸‚à¹‰à¸² POS à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™à¸ªà¸³à¹€à¸£à¹‡à¸ˆ!")
            try:
                bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
            except Exception:
                pass
            ans = (
                f"ðŸ›’ <b>à¸ªà¹ˆà¸‡à¸£à¸²à¸¢à¸à¸²à¸£à¹€à¸‚à¹‰à¸²à¸«à¸™à¹‰à¸²à¸ˆà¸­ POS à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> âœ¨\n\n"
                f"â€¢ ðŸ“‘ <b>à¹€à¸¥à¸‚à¸—à¸µà¹ˆà¸­à¸­à¹€à¸”à¸­à¸£à¹Œ:</b> <code>{res['orderNumber']}</code>\n"
                f"â€¢ ðŸ‘¤ <b>à¸¥à¸¹à¸à¸„à¹‰à¸²:</b> <b>{qt['customer_name']}</b>\n"
                f"â€¢ ðŸ“ <b>à¸ªà¸–à¸²à¸™à¸—à¸µà¹ˆà¸ªà¹ˆà¸‡:</b> {qt.get('deliveryAddress', 'à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™')}\n"
                f"â€¢ ðŸ’µ <b>à¸¢à¸­à¸”à¸£à¸§à¸¡:</b> <b>à¸¿{qt['grand_total']:,.2f}</b>\n\n"
                f"ðŸ’¡ <i>à¸£à¸²à¸¢à¸à¸²à¸£à¸ˆà¸°à¹„à¸›à¹€à¸”à¹‰à¸‡à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸—à¸µà¹ˆà¹à¸–à¸š <b>'à¸­à¸­à¹€à¸”à¸­à¸£à¹Œà¸­à¸­à¸™à¹„à¸¥à¸™à¹Œ'</b> à¸šà¸™à¸«à¸™à¹‰à¸²à¸ˆà¸­ POS Desktop à¸‚à¸­à¸‡à¹à¸„à¸Šà¹€à¸Šà¸µà¸¢à¸£à¹Œà¸—à¸±à¸™à¸—à¸µ à¹à¸„à¸Šà¹€à¸Šà¸µà¸¢à¸£à¹Œà¸ªà¸²à¸¡à¸²à¸£à¸–à¸à¸” <b>'à¸¢à¸·à¸™à¸¢à¸±à¸™à¸­à¸­à¹€à¸”à¸­à¸£à¹Œ'</b> à¹€à¸žà¸·à¹ˆà¸­à¹‚à¸«à¸¥à¸”à¸‚à¸¶à¹‰à¸™à¸ˆà¸­à¸‚à¸²à¸¢ à¸•à¸£à¸§à¸ˆà¹€à¸Šà¹‡à¸„à¸¢à¸µà¹ˆà¸«à¹‰à¸­à¸ªà¸´à¸™à¸„à¹‰à¸² à¹à¸¥à¸°à¸„à¸´à¸”à¹€à¸‡à¸´à¸™à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸„à¹ˆà¸°! ðŸ˜ŠðŸ’–</i>"
            )
            bot.send_message(chat_id, ans)
        else:
            bot.answer_callback_query(call.id, f"âŒ à¹„à¸¡à¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¸ªà¸£à¹‰à¸²à¸‡à¸­à¸­à¹€à¸”à¸­à¸£à¹Œà¹„à¸”à¹‰: {res.get('error')}", show_alert=True)

    elif data.startswith("line_push:"):
        qt_id = data.split(":", 1)[1]
        qt = PENDING_QUOTATIONS.get(qt_id)
        if not qt:
            bot.answer_callback_query(call.id, "âš ï¸ à¹ƒà¸šà¹€à¸ªà¸™à¸­à¸£à¸²à¸„à¸²à¸™à¸µà¹‰à¸«à¸¡à¸”à¸­à¸²à¸¢à¸¸à¸«à¸£à¸·à¸­à¸”à¸³à¹€à¸™à¸´à¸™à¸à¸²à¸£à¹„à¸›à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°", show_alert=True)
            return
            
        line_uid = qt.get("line_user_id")
        cust_name = qt.get("customer_name", "à¸¥à¸¹à¸à¸„à¹‰à¸²")
        
        if not line_uid:
            bot.answer_callback_query(call.id, f"âš ï¸ à¸„à¸¸à¸“ {cust_name} à¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¹„à¸”à¹‰à¸œà¸¹à¸ LINE OA à¸‚à¸­à¸‡à¸£à¹‰à¸²à¸™à¸„à¹ˆà¸° (à¸žà¸µà¹ˆà¸•à¸´à¸ªà¸²à¸¡à¸²à¸£à¸–à¸„à¸±à¸”à¸¥à¸­à¸à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¸”à¹‰à¸²à¸™à¸šà¸™à¸ªà¹ˆà¸‡à¸•à¹ˆà¸­à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸°)", show_alert=True)
            return
            
        success = push_quotation_to_line(line_uid, qt["line_text"])
        if success:
            bot.answer_callback_query(call.id, "âœ… à¸ªà¹ˆà¸‡à¹€à¸‚à¹‰à¸² LINE à¸¥à¸¹à¸à¸„à¹‰à¸²à¸ªà¸³à¹€à¸£à¹‡à¸ˆ!")
            try:
                bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
            except Exception:
                pass
            bot.send_message(chat_id, f"âœ… <b>à¸ªà¹ˆà¸‡à¹ƒà¸šà¹€à¸ªà¸™à¸­à¸£à¸²à¸„à¸² <code>{qt_id}</code> à¹€à¸‚à¹‰à¸² LINE à¸‚à¸­à¸‡à¸„à¸¸à¸“ {cust_name} à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°!</b> ðŸ“±ðŸŽ‰âœ¨")
        else:
            bot.answer_callback_query(call.id, "âŒ à¹„à¸¡à¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¸ªà¹ˆà¸‡ LINE à¹„à¸”à¹‰à¹ƒà¸™à¸‚à¸“à¸°à¸™à¸µà¹‰ à¸à¸£à¸¸à¸“à¸²à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸ªà¸–à¸²à¸™à¸°à¹€à¸‹à¸´à¸£à¹Œà¸Ÿà¹€à¸§à¸­à¸£à¹Œ", show_alert=True)
            
    elif data.startswith("approve_paint:"):
        paint_id = data.split(":", 1)[1]
        paint_info = PENDING_PAINTS.get(paint_id)
        if not paint_info:
            drafts = get_paint_drafts()
            paint_info = drafts.get(paint_id)
            
        if not paint_info:
            bot.answer_callback_query(call.id, "âš ï¸ à¸£à¸²à¸¢à¸à¸²à¸£à¸™à¸µà¹‰à¸«à¸¡à¸”à¸­à¸²à¸¢à¸¸à¸«à¸£à¸·à¸­à¹„à¸”à¹‰à¸£à¸±à¸šà¸à¸²à¸£à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¹„à¸›à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°", show_alert=True)
            return
            
        # Create in MySQL product & product_components
        conn = get_db_connection()
        try:
            with conn.cursor() as cur:
                # 1. Barcode
                barcode = f"{paint_info['color_code'].replace('-', '')[:4]}{random.randint(1000, 9999)}"
                cur.execute("SELECT id FROM product WHERE barcode = %s", (barcode,))
                if cur.fetchone():
                    barcode = f"{random.randint(10000000, 99999999)}"
                    
                # 2. Check existing name & ensure price has no satang (Floor)
                final_retail_price = float(math.floor(float(paint_info['total_price'])))
                cur.execute("SELECT id, barcode FROM product WHERE name = %s", (paint_info['prod_name'],))
                existing = cur.fetchone()
                if existing:
                    pid = existing['id']
                    barcode_to_show = existing['barcode']
                    cur.execute("""
                        UPDATE product
                        SET retailPrice = %s, costPrice = %s, productType = 3, isActive = 1, deletedAt = NULL, updatedAt = NOW()
                        WHERE id = %s
                    """, (final_retail_price, paint_info['cost_price'], pid))
                else:
                    barcode_to_show = barcode
                    cur.execute("""
                        INSERT INTO product (
                            barcode, name, alias, productType, categoryId, unitId, supplierId,
                            costPrice, retailPrice, wholesalePrice, memberRetailPrice, memberWholesalePrice,
                            vatType, allowPriceEdit, points, stockQuantity, trackStock, reorderPoint,
                            shelfLocation, branchId, isActive, createdAt, updatedAt
                        ) VALUES (
                            %s, %s, '', 3, 10, 4, 1,
                            %s, %s, 0.00, 0.00, 0.00,
                            0, 0, 0, %s, 1, 0.00,
                            '', 1, 1, NOW(), NOW()
                        )
                    """, (barcode, paint_info['prod_name'], paint_info['cost_price'], final_retail_price, paint_info['base_stock']))
                    pid = cur.lastrowid
                    
                # 3. BOM Link (Base + à¹à¸¡à¹ˆà¸ªà¸µ 1-12)
                cur.execute("DELETE FROM product_components WHERE parent_product_id = %s", (pid,))
                # Insert Base
                cur.execute("""
                    INSERT INTO product_components (parent_product_id, child_product_id, quantity)
                    VALUES (%s, %s, 1.0)
                """, (pid, paint_info['base_id']))
                
                # Insert Colorants (ml / 1000)
                for item in paint_info.get('recipe_items', []):
                    cur.execute("""
                        INSERT INTO product_components (parent_product_id, child_product_id, quantity)
                        VALUES (%s, %s, %s)
                    """, (pid, item['id'], item['qty']))
                    
                conn.commit()
                
            update_paint_draft_status(paint_id, "APPROVED", {
                "productId": pid,
                "barcode": barcode_to_show,
                "name": paint_info['prod_name'],
                "retailPrice": float(paint_info['total_price']),
                "costPrice": float(paint_info['cost_price'])
            })
            
            bot.answer_callback_query(call.id, "âœ… à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¹à¸¥à¸°à¸šà¸±à¸™à¸—à¸¶à¸à¹€à¸‚à¹‰à¸² POS à¸ªà¸³à¹€à¸£à¹‡à¸ˆ!")
            try:
                bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
            except Exception:
                pass
                
            col_summary = "\n".join([f"  - {it['name']}: {it['qty']:.4f} à¸à¸¥. ({it['ml']}ml)" for it in paint_info.get('recipe_items', [])])
            if col_summary:
                col_summary_text = f"â€¢ ðŸ§ª <b>à¸•à¸±à¸”à¸ªà¸•à¹‡à¸­à¸à¹à¸¡à¹ˆà¸ªà¸µ:</b>\n{col_summary}\n"
            else:
                col_summary_text = ""
                
            if existing:
                action_title = "à¸­à¸±à¸›à¹€à¸”à¸•à¸£à¸²à¸„à¸²à¹à¸¥à¸°à¸ªà¸¹à¸•à¸£à¸œà¸ªà¸¡à¹ƒà¸™ POS à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!"
            else:
                action_title = "à¸ªà¸£à¹‰à¸²à¸‡à¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸µà¸œà¸ªà¸¡à¹€à¸‚à¹‰à¸² POS à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!"

            ans = (
                f"âœ… <b>{action_title}</b> ðŸŽ‰âœ¨\n\n"
                f"â€¢ ðŸŽ¨ <b>à¸Šà¸·à¹ˆà¸­à¸ªà¸´à¸™à¸„à¹‰à¸²:</b> <b>{paint_info['prod_name']}</b>\n"
                f"â€¢ ðŸ†” <b>à¸£à¸«à¸±à¸ªà¸ªà¸´à¸™à¸„à¹‰à¸² (ID):</b> <code>{pid}</code>\n"
                f"â€¢ ðŸ·ï¸ <b>à¸šà¸²à¸£à¹Œà¹‚à¸„à¹‰à¸”:</b> <code>{barcode_to_show}</code>\n"
                f"â€¢ ðŸ’µ <b>à¸£à¸²à¸„à¸²à¸‚à¸²à¸¢à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™:</b> <b>à¸¿{paint_info['total_price']:,.2f}</b>\n"
                f"â€¢ ðŸ”— <b>à¸•à¸±à¸”à¸ªà¸•à¹‡à¸­à¸à¸ªà¸µà¹€à¸šà¸ª:</b> <b>{paint_info['base_name']}</b> (1 à¸à¸£à¸°à¸›à¹‹à¸­à¸‡)\n"
                f"{col_summary_text}"
                f"â€¢ ðŸ“¦ <b>à¸ªà¸•à¹‡à¸­à¸à¸žà¸£à¹‰à¸­à¸¡à¸‚à¸²à¸¢:</b> <b>{paint_info['base_stock']:.0f}</b> à¸à¸£à¸°à¸›à¹‹à¸­à¸‡\n\n"
                f"ðŸ’¡ <i>à¹à¸„à¸Šà¹€à¸Šà¸µà¸¢à¸£à¹Œà¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™à¸ªà¸²à¸¡à¸²à¸£à¸–à¸¢à¸´à¸‡à¸šà¸²à¸£à¹Œà¹‚à¸„à¹‰à¸”à¸«à¸£à¸·à¸­à¸„à¹‰à¸™à¸«à¸²à¸Šà¸·à¹ˆà¸­à¹€à¸žà¸·à¹ˆà¸­à¹€à¸›à¸´à¸”à¸šà¸´à¸¥à¸‚à¸²à¸¢à¸”à¹‰à¸§à¸¢à¸£à¸²à¸„à¸²à¸¥à¹ˆà¸²à¸ªà¸¸à¸”à¹„à¸”à¹‰à¸—à¸±à¸™à¸—à¸µà¹€à¸¥à¸¢à¸„à¹ˆà¸°! ðŸ˜ŠðŸ’–</i>"
            )
            bot.send_message(chat_id, ans)
            if paint_id in PENDING_PAINTS:
                del PENDING_PAINTS[paint_id]
        except Exception as e:
            logger.error(f"Error approving paint: {e}")
            bot.answer_callback_query(call.id, f"âŒ à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”: {e}", show_alert=True)
        finally:
            conn.close()

    elif data.startswith("cancel_paint:"):
        paint_id = data.split(":", 1)[1]
        update_paint_draft_status(paint_id, "REJECTED")
        if paint_id in PENDING_PAINTS:
            del PENDING_PAINTS[paint_id]
        bot.answer_callback_query(call.id, "âŒ à¸¢à¸à¹€à¸¥à¸´à¸à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢")
        try:
            bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
        except Exception:
            pass
        bot.send_message(chat_id, "âŒ <i>à¸›à¸à¸´à¹€à¸ªà¸˜/à¸¢à¸à¹€à¸¥à¸´à¸à¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸µà¸œà¸ªà¸¡à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¸„à¹ˆà¸°</i>")

    elif data.startswith("approve_inv:"):
        draft_id = data.split(":", 1)[1]
        try:
            import invoice_engine
            draft_check = invoice_engine.get_invoice_drafts().get(draft_id, {})
            if draft_check.get("ownerChatId") != chat_id:
                bot.answer_callback_query(call.id, "à¸à¸£à¸¸à¸“à¸²à¸­à¹ˆà¸²à¸™à¸šà¸´à¸¥à¹ƒà¸«à¸¡à¹ˆà¹ƒà¸™à¸«à¹‰à¸­à¸‡à¸™à¸µà¹‰à¸à¹ˆà¸­à¸™à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´", show_alert=True)
                return
            res = invoice_engine.create_purchase_order_from_invoice(draft_id)
            if not res.get('success'):
                bot.answer_callback_query(call.id, f"âŒ {res.get('error', 'à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”')}", show_alert=True)
                return
                
            po_id = res['po_id']
            if res.get("warning"):
                bot.send_message(chat_id, res["warning"])
            draft = res['draft']
            created = res['created_items']
            bot.answer_callback_query(call.id, f"âœ… à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­ PO #{po_id} à¸ªà¸³à¹€à¸£à¹‡à¸ˆ!")
            try:
                bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
            except Exception:
                pass
                
            items_summary = ""
            for it in created[:6]:
                items_summary += f"  â€¢ <b>{it['name']}</b>: {it['qty']:.0f} à¸«à¸™à¹ˆà¸§à¸¢ (@ à¸¿{it['cost']:.2f})\n"
            if len(created) > 6:
                items_summary += f"  <i>...à¹à¸¥à¸°à¸­à¸µà¸ {len(created) - 6} à¸£à¸²à¸¢à¸à¸²à¸£ (à¸£à¸§à¸¡ {len(created)} à¸£à¸²à¸¢à¸à¸²à¸£)</i>\n"
                
            ans = (
                f"âœ… <b>à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¹ƒà¸™à¸£à¸°à¸šà¸š POS à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> ðŸ“‹ðŸŽ‰\n\n"
                f"â€¢ ðŸ†” <b>à¸£à¸«à¸±à¸ªà¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­:</b> <b>PO #{po_id}</b> (à¸ªà¸–à¸²à¸™à¸°: à¸£à¸­à¸•à¸£à¸§à¸ˆà¸£à¸±à¸š / ORDERED)\n"
                f"â€¢ ðŸ¢ <b>à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œ:</b> {draft['supplierName']}\n"
                f"â€¢ ðŸ“„ <b>à¸­à¹‰à¸²à¸‡à¸­à¸´à¸‡à¸šà¸´à¸¥:</b> <code>{draft['invoiceNo']}</code>\n"
                f"â€¢ ðŸ’µ <b>à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™à¸£à¸§à¸¡:</b> <b>à¸¿{draft['grandTotal']:,.2f}</b>\n"
                f"â€¢ ðŸ“¦ <b>à¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸´à¸™à¸„à¹‰à¸² ({len(created)} à¸£à¸²à¸¢à¸à¸²à¸£):</b>\n{items_summary}\n"
                f"ðŸ“‘ <b>à¹€à¸­à¸à¸ªà¸²à¸£à¸ªà¸£à¸¸à¸›à¸•à¸£à¸§à¸ˆà¸£à¸±à¸š & à¸šà¸´à¸¥à¸•à¹‰à¸™à¸‰à¸šà¸±à¸š (PDF):</b>\n"
                f"ðŸ”— <a href='{draft['pdfUrl']}'>à¹€à¸›à¸´à¸”à¸”à¸¹à¹„à¸Ÿà¸¥à¹Œ PDF à¸—à¸µà¹ˆà¸™à¸µà¹ˆ</a>\n\n"
                f"ðŸ›¡ï¸ <b>à¸„à¸§à¸²à¸¡à¸›à¸¥à¸­à¸”à¸ à¸±à¸¢à¸ªà¸¹à¸‡à¸ªà¸¸à¸”:</b>\n"
                f"<i>à¸ªà¸´à¸™à¸„à¹‰à¸²à¹ƒà¸«à¸¡à¹ˆà¸–à¸¹à¸à¸ªà¸£à¹‰à¸²à¸‡à¸•à¸²à¸¡à¸—à¸µà¹ˆà¸¢à¸·à¸™à¸¢à¸±à¸™à¹à¸¥à¸°à¹€à¸£à¸´à¹ˆà¸¡à¸ªà¸•à¹‡à¸­à¸ 0 à¸„à¹ˆà¸° à¸žà¸µà¹ˆà¸•à¸´à¸«à¸£à¸·à¸­à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™à¸ªà¸²à¸¡à¸²à¸£à¸–à¹„à¸›à¸—à¸µà¹ˆà¹€à¸¡à¸™à¸¹ <b>'à¸£à¸±à¸šà¸ªà¸´à¸™à¸„à¹‰à¸²à¹€à¸‚à¹‰à¸²à¸ªà¸•à¹‡à¸­à¸' âž” à¹à¸–à¸š 'à¸£à¸²à¸¢à¸à¸²à¸£à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­'</b> à¸šà¸™à¸«à¸™à¹‰à¸²à¸ˆà¸­ POS à¹€à¸žà¸·à¹ˆà¸­à¸•à¸£à¸§à¸ˆà¸™à¸±à¸šà¸‚à¸­à¸‡à¸ˆà¸£à¸´à¸‡à¹à¸¥à¸°à¸à¸”à¸¢à¸·à¸™à¸¢à¸±à¸™à¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸”à¹‰à¸§à¸¢à¸•à¸±à¸§à¹€à¸­à¸‡à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸„à¹ˆà¸°! ðŸ˜ŠðŸ’–</i>"
            )
            bot.send_message(chat_id, ans, parse_mode="HTML")
        except Exception as e:
            logger.error(f"Error creating PO from invoice: {e}")
            bot.answer_callback_query(call.id, f"âŒ à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”: {e}", show_alert=True)

    elif data.startswith("cancel_inv:"):
        draft_id = data.split(":", 1)[1]
        try:
            import invoice_engine
            invoice_engine.update_invoice_draft_status(draft_id, "REJECTED")
            bot.answer_callback_query(call.id, "âŒ à¸¢à¸à¹€à¸¥à¸´à¸à¸šà¸´à¸¥à¹à¸¥à¸°à¸¥à¸šà¹„à¸Ÿà¸¥à¹Œà¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°")
            try:
                bot.edit_message_reply_markup(chat_id, call.message.message_id, reply_markup=None)
            except Exception:
                pass
            bot.send_message(chat_id, f"âŒ <i>à¸›à¸à¸´à¹€à¸ªà¸˜/à¸¢à¸à¹€à¸¥à¸´à¸à¸à¸²à¸£à¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸šà¸´à¸¥ <code>{draft_id}</code> à¹à¸¥à¸°à¸—à¸³à¸¥à¸²à¸¢à¹€à¸­à¸à¸ªà¸²à¸£ PDF à¸šà¸™à¹€à¸‹à¸´à¸£à¹Œà¸Ÿà¹€à¸§à¸­à¸£à¹Œà¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¸„à¹ˆà¸° ðŸ—‘ï¸âœ¨</i>", parse_mode="HTML")
        except Exception as e:
            logger.error(f"Error cancelling invoice: {e}")
            bot.answer_callback_query(call.id, f"âŒ à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”: {e}", show_alert=True)

def process_buffered_photos(chat_id):
    if chat_id not in PHOTO_BATCH_BUFFERS:
        return
    photos = PHOTO_BATCH_BUFFERS[chat_id].get('photos', [])
    if not photos:
        return
    del PHOTO_BATCH_BUFFERS[chat_id]
    
    try:
        bot.send_chat_action(chat_id, 'typing')
        parsed = parse_paint_screens(photos)
        if not parsed or not parsed.get('color_code'):
            bot.send_message(chat_id, "âš ï¸ <i>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸­à¹ˆà¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ˆà¸²à¸à¸«à¸™à¹‰à¸²à¸ˆà¸­à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸œà¸ªà¸¡à¸ªà¸µà¹„à¸¡à¹ˆà¸Šà¸±à¸”à¹€à¸ˆà¸™ à¸£à¸šà¸à¸§à¸™à¸žà¸µà¹ˆà¸•à¸´à¸¥à¸­à¸‡à¸–à¹ˆà¸²à¸¢à¸¡à¸¸à¸¡à¸•à¸£à¸‡à¹ƒà¸«à¹‰à¹€à¸«à¹‡à¸™à¸«à¸±à¸§à¸‚à¹‰à¸­à¹à¸¥à¸°à¸£à¸²à¸„à¸²à¸Šà¸±à¸”à¹† à¸­à¸µà¸à¸„à¸£à¸±à¹‰à¸‡à¸™à¸°à¸„à¸° ðŸ™</i>", parse_mode="HTML")
            return
            
        # Check existing product and compare price
        conn = get_db_connection()
        base_stock = 0.0
        existing_prod = None
        try:
            with conn.cursor() as cur:
                # 1. Base Stock
                cur.execute("SELECT stockQuantity FROM product WHERE id = %s", (parsed['base_id'],))
                row = cur.fetchone()
                if row:
                    base_stock = float(row['stockQuantity'] or 0)
                    
                # 2. Check Existing Mixed Paint Product
                cur.execute("""
                    SELECT id, barcode, name, retailPrice, costPrice, stockQuantity
                    FROM product
                    WHERE name = %s AND isActive = 1 AND deletedAt IS NULL
                """, (parsed['prod_name'],))
                existing_prod = cur.fetchone()
        finally:
            conn.close()
            
        parsed['base_stock'] = base_stock
        parsed['existing_prod'] = existing_prod
        draft_id = f"PAINT-{time.strftime('%Y%m%d%H%M%S')}-{random.randint(100, 999)}"
        PENDING_PAINTS[draft_id] = parsed
        
        # Colorant list string
        col_items_text = ""
        if parsed.get('recipe_items'):
            col_lines = [f"  - {it['name']} ({it['code']}): {it['qty']:.4f} à¸à¸¥. ({it['ml']:.1f} ml)" for it in parsed['recipe_items']]
            col_items_text = f"\nâ€¢ ðŸ§ª <b>à¸ªà¸¹à¸•à¸£à¸•à¸±à¸”à¸ªà¸•à¹‡à¸­à¸à¹à¸¡à¹ˆà¸ªà¸µ:</b>\n" + "\n".join(col_lines)
            
        # Determine Card UI according to price change status
        markup = types.InlineKeyboardMarkup()
        if existing_prod:
            old_price = float(existing_prod['retailPrice'] or 0)
            new_price = float(parsed['total_price'])
            price_diff = new_price - old_price
            
            if abs(price_diff) > 0.01:
                diff_sign = "+" if price_diff > 0 else ""
                header_icon = "âš ï¸"
                header_title = "<b>à¸•à¸£à¸§à¸ˆà¸žà¸šà¸ªà¸´à¸™à¸„à¹‰à¸²à¹€à¸”à¸´à¸¡à¹ƒà¸™à¸£à¸°à¸šà¸š â€” [à¸£à¸²à¸„à¸²à¸‚à¸²à¸¢à¸¡à¸µà¸à¸²à¸£à¹€à¸›à¸¥à¸µà¹ˆà¸¢à¸™à¹à¸›à¸¥à¸‡!]</b>"
                price_line = f"â€¢ ðŸ’µ <b>à¸£à¸²à¸„à¸²à¹€à¸”à¸´à¸¡à¹ƒà¸™ POS:</b> <s>à¸¿{old_price:,.2f}</s> âž” <b>à¸£à¸²à¸„à¸²à¹ƒà¸«à¸¡à¹ˆ:</b> <b>à¸¿{new_price:,.2f}</b> (<i>{diff_sign}à¸¿{price_diff:,.2f}</i>)"
                btn_text = "ðŸ”„ à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¸­à¸±à¸›à¹€à¸”à¸•à¸£à¸²à¸„à¸² & à¸ªà¸¹à¸•à¸£à¹ƒà¸™ POS"
            else:
                header_icon = "â„¹ï¸"
                header_title = "<b>à¸•à¸£à¸§à¸ˆà¸žà¸šà¸ªà¸´à¸™à¸„à¹‰à¸²à¹€à¸”à¸´à¸¡à¹ƒà¸™à¸£à¸°à¸šà¸š â€” [à¸£à¸²à¸„à¸²à¸•à¸£à¸‡à¸à¸±à¸™ à¹„à¸¡à¹ˆà¹€à¸›à¸¥à¸µà¹ˆà¸¢à¸™à¹à¸›à¸¥à¸‡]</b>"
                price_line = f"â€¢ ðŸ’µ <b>à¸£à¸²à¸„à¸²à¸‚à¸²à¸¢à¸›à¸±à¸ˆà¸ˆà¸¸à¸šà¸±à¸™:</b> <b>à¸¿{old_price:,.2f}</b> (<i>à¸•à¸£à¸‡à¸à¸±à¸šà¸«à¸™à¹‰à¸²à¸ˆà¸­à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸œà¸ªà¸¡à¸ªà¸µ</i>)"
                btn_text = "âœ… à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¸‹à¸´à¸‡à¸„à¹Œà¸ªà¸¹à¸•à¸£à¸•à¸±à¸”à¸ªà¸•à¹‡à¸­à¸à¸¥à¹ˆà¸²à¸ªà¸¸à¸”"
                
            btn_approve = types.InlineKeyboardButton(btn_text, callback_data=f"approve_paint:{draft_id}")
            btn_cancel = types.InlineKeyboardButton("âŒ à¸›à¸´à¸”à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡", callback_data=f"cancel_paint:{draft_id}")
            markup.row(btn_approve)
            markup.row(btn_cancel)
            
            card_text = (
                f"{header_icon} {header_title} âœ¨\n"
                f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                f"â€¢ ðŸ†” <b>à¸£à¸«à¸±à¸ªà¹€à¸”à¸´à¸¡:</b> <code>{existing_prod['id']}</code> | <b>à¸šà¸²à¸£à¹Œà¹‚à¸„à¹‰à¸”:</b> <code>{existing_prod['barcode']}</code>\n"
                f"â€¢ ðŸ“ <b>à¸Šà¸·à¹ˆà¸­à¸ªà¸´à¸™à¸„à¹‰à¸²:</b> <code>{parsed['prod_name']}</code>\n"
                f"â€¢ ðŸª£ <b>à¸‚à¸™à¸²à¸”à¸à¸£à¸°à¸›à¹‹à¸­à¸‡:</b> <b>{parsed['size_display']}</b> ({parsed['can_size']})\n"
                f"{price_line}\n"
                f"â€¢ ðŸ”— <b>à¸ªà¸¹à¸•à¸£à¸•à¸±à¸”à¸ªà¸•à¹‡à¸­à¸à¸ªà¸µà¹€à¸šà¸ª:</b> <b>[{parsed['base_id']}] {parsed['base_name']}</b> (1 à¸à¸£à¸°à¸›à¹‹à¸­à¸‡ | à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­: <b>{base_stock:.0f}</b> à¸à¸¥.){col_items_text}\n"
                f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                f"à¸žà¸µà¹ˆà¸•à¸´à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹à¸¥à¹‰à¸§à¸à¸”à¸›à¸¸à¹ˆà¸¡à¸”à¹‰à¸²à¸™à¸¥à¹ˆà¸²à¸‡à¹€à¸žà¸·à¹ˆà¸­à¸”à¸³à¹€à¸™à¸´à¸™à¸à¸²à¸£à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸° ðŸ‘‡ðŸ’–"
            )
        else:
            header_icon = "âœ¨"
            header_title = "<b>à¸•à¸£à¸§à¸ˆà¸žà¸šà¸ªà¸´à¸™à¸„à¹‰à¸²à¹ƒà¸«à¸¡à¹ˆ â€” [à¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¸¡à¸µà¹ƒà¸™à¸£à¸°à¸šà¸š POS]</b>"
            btn_approve = types.InlineKeyboardButton("âž• à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¸ªà¸£à¹‰à¸²à¸‡à¸£à¸²à¸¢à¸à¸²à¸£à¹ƒà¸«à¸¡à¹ˆà¹ƒà¸™ POS", callback_data=f"approve_paint:{draft_id}")
            btn_cancel = types.InlineKeyboardButton("âŒ à¸¢à¸à¹€à¸¥à¸´à¸", callback_data=f"cancel_paint:{draft_id}")
            markup.row(btn_approve, btn_cancel)
            
            card_text = (
                f"{header_icon} {header_title} âœ¨\n"
                f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                f"â€¢ ðŸ·ï¸ <b>à¸£à¸«à¸±à¸ªà¹€à¸‰à¸”à¸ªà¸µ:</b> <b>{parsed['color_code']}</b>\n"
                f"â€¢ ðŸª£ <b>à¸‚à¸™à¸²à¸”à¸à¸£à¸°à¸›à¹‹à¸­à¸‡:</b> <b>{parsed['size_display']}</b> ({parsed['can_size']})\n"
                f"â€¢ ðŸ“ <b>à¸Šà¸·à¹ˆà¸­à¸ªà¸´à¸™à¸„à¹‰à¸²à¸¡à¸²à¸•à¸£à¸à¸²à¸™:</b> <code>{parsed['prod_name']}</code>\n"
                f"â€¢ ðŸ’° <b>à¸£à¸²à¸„à¸²à¸‚à¸²à¸¢à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™:</b> <b>à¸¿{parsed['total_price']:,.2f}</b> <i>(à¹€à¸šà¸ª à¸¿{parsed['base_price']:,.2f} + à¹à¸¡à¹ˆà¸ªà¸µ à¸¿{parsed['col_price']:,.2f} + VAT)</i>\n"
                f"â€¢ ðŸ”— <b>à¸ªà¸¹à¸•à¸£à¸•à¸±à¸”à¸ªà¸•à¹‡à¸­à¸à¸ªà¸µà¹€à¸šà¸ª:</b> <b>[{parsed['base_id']}] {parsed['base_name']}</b> (1 à¸à¸£à¸°à¸›à¹‹à¸­à¸‡ | à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­: <b>{base_stock:.0f}</b> à¸à¸¥.){col_items_text}\n"
                f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
                f"à¸žà¸µà¹ˆà¸•à¸´à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸„à¸§à¸²à¸¡à¸–à¸¹à¸à¸•à¹‰à¸­à¸‡à¹à¸¥à¹‰à¸§à¸à¸” <b>'à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¸ªà¸£à¹‰à¸²à¸‡à¸£à¸²à¸¢à¸à¸²à¸£à¹ƒà¸«à¸¡à¹ˆà¹ƒà¸™ POS'</b> à¸”à¹‰à¸²à¸™à¸¥à¹ˆà¸²à¸‡à¹€à¸žà¸·à¹ˆà¸­à¸ªà¹ˆà¸‡à¹€à¸‚à¹‰à¸²à¸£à¸°à¸šà¸šà¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸° ðŸ‘‡ðŸ’–"
            )
            
        # Send photo(s) along with card to let user verify against the real machine screen
        photo_sent = False
        if photos:
            valid_photos = [p for p in photos if isinstance(p, str) and os.path.exists(p)]
            if valid_photos:
                try:
                    if len(valid_photos) == 1:
                        if len(card_text) <= 1024:
                            with open(valid_photos[0], 'rb') as pf:
                                bot.send_photo(chat_id, pf, caption=card_text, parse_mode="HTML", reply_markup=markup)
                            photo_sent = True
                        else:
                            with open(valid_photos[0], 'rb') as pf:
                                bot.send_photo(chat_id, pf, caption="ðŸ“¸ <b>à¸ à¸²à¸žà¸«à¸™à¹‰à¸²à¸ˆà¸­à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸œà¸ªà¸¡à¸ªà¸µà¸—à¸µà¹ˆà¸–à¹ˆà¸²à¸¢à¸¡à¸²à¸„à¹ˆà¸°</b> ðŸ‘‡", parse_mode="HTML")
                    else:
                        media = []
                        opened_files = []
                        for idx, p in enumerate(valid_photos):
                            f = open(p, 'rb')
                            opened_files.append(f)
                            cap = "ðŸ“¸ <b>à¸ à¸²à¸žà¸«à¸™à¹‰à¸²à¸ˆà¸­à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸œà¸ªà¸¡à¸ªà¸µà¸—à¸µà¹ˆà¸–à¹ˆà¸²à¸¢à¸¡à¸²à¸„à¹ˆà¸°</b>" if idx == 0 else None
                            media.append(types.InputMediaPhoto(f, caption=cap, parse_mode="HTML"))
                        try:
                            bot.send_media_group(chat_id, media)
                        finally:
                            for f in opened_files:
                                try: f.close()
                                except Exception: pass
                except Exception as pe:
                    logger.error(f"Error sending paint photo: {pe}")

        if not photo_sent:
            bot.send_message(chat_id, card_text, parse_mode="HTML", reply_markup=markup)
    except Exception as e:
        logger.error(f"Error in process_buffered_photos: {e}")
        bot.send_message(chat_id, f"âŒ à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”à¹ƒà¸™à¸à¸²à¸£à¸›à¸£à¸°à¸¡à¸§à¸¥à¸œà¸¥à¸£à¸¹à¸›à¸ à¸²à¸ž: {e}")

INVOICE_BATCH_BUFFERS = {}

def process_buffered_invoice_photos(chat_id):
    if chat_id not in INVOICE_BATCH_BUFFERS:
        return
    photos = INVOICE_BATCH_BUFFERS[chat_id].get('photos', [])
    if not photos:
        return
    del INVOICE_BATCH_BUFFERS[chat_id]
    arg = photos[0] if len(photos) == 1 else photos
    process_invoice_photo(chat_id, arg)

def process_invoice_photo(chat_id, photo_path, promo_caption=None):
    try:
        num_pages = len(photo_path) if isinstance(photo_path, list) else 1
        page_suffix = f" ({num_pages} à¸«à¸™à¹‰à¸²)" if num_pages > 1 else ""
        wait_msg = bot.send_message(chat_id, f"ðŸ” <i>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸à¸³à¸¥à¸±à¸‡à¸­à¹ˆà¸²à¸™à¸šà¸´à¸¥{page_suffix} à¹à¸¥à¸°à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸ªà¸´à¸™à¸„à¹‰à¸²à¹ƒà¸™à¸£à¸°à¸šà¸š POS à¸ªà¸±à¸à¸„à¸£à¸¹à¹ˆà¸™à¸°à¸„à¸°...</i>", parse_mode="HTML")
        import invoice_engine
        res = invoice_engine.parse_and_process_invoice(photo_path, promo_text=promo_caption)
        res["ownerChatId"] = chat_id
        invoice_engine.save_invoice_draft(res["draftId"], res)
        
        markup = types.InlineKeyboardMarkup()
        btn_approve = types.InlineKeyboardButton(f"ðŸ“‹ à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²à¹à¸¥à¸°à¹ƒà¸šà¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸£à¸­à¸•à¸£à¸§à¸ˆà¸£à¸±à¸š", callback_data=f"approve_inv:{res['draftId']}")
        btn_cancel = types.InlineKeyboardButton("âŒ à¸›à¸à¸´à¹€à¸ªà¸˜ / à¸¢à¸à¹€à¸¥à¸´à¸", callback_data=f"cancel_inv:{res['draftId']}")
        markup.row(btn_approve)
        markup.row(btn_cancel)
        from invoice_engine.product_setup import add_buttons
        add_buttons(markup, types, res)
        
        cost_status = "à¸•à¸£à¸‡à¸•à¸²à¸¡à¸£à¸°à¸šà¸šà¹€à¸”à¸´à¸¡ 100% (à¹„à¸¡à¹ˆà¸¡à¸µà¸£à¸²à¸¢à¸à¸²à¸£à¸›à¸£à¸±à¸šà¸‚à¸¶à¹‰à¸™)" if res['priceChangeCount'] == 0 else f"âš ï¸ à¸¡à¸µ {res['priceChangeCount']} à¸£à¸²à¸¢à¸à¸²à¸£à¸—à¸µà¹ˆà¸£à¸²à¸„à¸²à¸—à¸¸à¸™à¸›à¸£à¸±à¸šà¸‚à¸¶à¹‰à¸™"
        price_diff_text = ""
        if res.get('priceChanges'):
            price_diff_text = "\nâš ï¸ <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸£à¸²à¸„à¸²à¸—à¸¸à¸™à¸›à¸£à¸±à¸šà¹€à¸›à¸¥à¸µà¹ˆà¸¢à¸™:</b>\n"
            for pc in res['priceChanges']:
                diff_sign = f"+à¸¿{pc['diff']:.2f}" if pc['diff'] > 0 else f"-à¸¿{abs(pc['diff']):.2f}"
                price_diff_text += f"  â€¢ <b>{pc['name']}</b>: <s>à¸¿{pc['old_cost']:.2f}</s> âž” <b>à¸¿{pc['new_cost']:.2f}</b> ({diff_sign})\n"

        items_list_text = ""
        items_raw_list = res.get('items', [])
        if items_raw_list:
            items_list_text = "ðŸ“¦ <b>à¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸´à¸™à¸„à¹‰à¸²à¹ƒà¸™à¸šà¸´à¸¥:</b>\n"
            for idx, it in enumerate(items_raw_list, 1):
                item_name = it.get('pos_name') or it.get('name')
                item_qty = it.get('qty', 0)
                item_cost = it.get('cost_price', 0)
                item_amount = it.get('amount', 0)
                qty_str = f"{int(item_qty)}" if item_qty == int(item_qty) else f"{item_qty:.2f}"
                pid_str = f"[{it['product_id']}] " if it.get('product_id') else ""
                note = f" {it.get('promo_note')}" if it.get('promo_note') else ""
                items_list_text += f"  {idx}. {pid_str}<b>{item_name}</b>{note}\n     â”” à¸ˆà¸³à¸™à¸§à¸™ {qty_str} @ à¸¿{item_cost:,.2f} = <b>à¸¿{item_amount:,.2f}</b>\n"

        credit_info = ""
        cdays = res.get('creditDays') or res.get('credit_days')
        if cdays:
            due_str = f" (à¸„à¸£à¸šà¸à¸³à¸«à¸™à¸” {res.get('dueDate')})" if res.get('dueDate') else ""
            credit_info = f"â€¢ â³ <b>à¹€à¸„à¸£à¸”à¸´à¸•:</b> {cdays} à¸§à¸±à¸™{due_str}\n"

        card_text = (
            f"ðŸ“¦ <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸•à¸£à¸§à¸ˆà¸žà¸šà¹ƒà¸šà¸ªà¹ˆà¸‡à¸‚à¸­à¸‡ {res['supplierName']} à¸„à¹ˆà¸°!</b> ðŸ§¾âœ¨\n"
            f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
            f"â€¢ ðŸ“„ <b>à¹€à¸¥à¸‚à¸—à¸µà¹ˆà¸šà¸´à¸¥:</b> <code>{res['invoiceNo']}</code>\n"
            f"â€¢ ðŸ“… <b>à¸§à¸±à¸™à¸—à¸µà¹ˆ:</b> {res['invoiceDate']} (Ref: {res['orderRef']})\n"
            f"{credit_info}"
            f"â€¢ ðŸ’° <b>à¸¢à¸­à¸”à¸£à¸§à¸¡à¸ªà¸¸à¸—à¸˜à¸´:</b> <b>à¸¿{res['grandTotal']:,.2f}</b>\n"
            f"â€¢ ðŸ“¦ <b>à¸ˆà¸³à¸™à¸§à¸™:</b> <b>{res['totalCount']} à¸£à¸²à¸¢à¸à¸²à¸£</b> (à¸žà¸šà¹ƒà¸™à¸ªà¸•à¹‡à¸­à¸ POS à¸„à¸£à¸š <b>{res['foundCount']}/{res['totalCount']}</b>)\n"
            f"â€¢ ðŸ’µ <b>à¸£à¸²à¸„à¸²à¸—à¸¸à¸™:</b> {cost_status}{price_diff_text}\n"
            f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
            f"{items_list_text}"
            f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
            f"ðŸ“‘ <b>à¹€à¸­à¸à¸ªà¸²à¸£à¸ªà¸£à¸¸à¸›à¸•à¸£à¸§à¸ˆà¸£à¸±à¸š & à¸šà¸´à¸¥à¸•à¹‰à¸™à¸‰à¸šà¸±à¸š (PDF):</b>\n"
            f"ðŸ”— <a href='{res['pdfUrl']}'>à¸„à¸¥à¸´à¸à¹€à¸›à¸´à¸”à¸”à¸¹à¹„à¸Ÿà¸¥à¹Œ PDF à¸—à¸µà¹ˆà¸™à¸µà¹ˆ</a>\n\n"
            f"à¸žà¸µà¹ˆà¸•à¸´à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸„à¸§à¸²à¸¡à¸–à¸¹à¸à¸•à¹‰à¸­à¸‡à¹à¸¥à¹‰à¸§à¸à¸” <b>'à¸­à¸™à¸¸à¸¡à¸±à¸•à¸´à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­ (PO)'</b> à¹€à¸žà¸·à¹ˆà¸­à¸ªà¹ˆà¸‡à¹€à¸‚à¹‰à¸²à¸£à¸­à¸•à¸£à¸§à¸ˆà¸£à¸±à¸šà¸—à¸µà¹ˆà¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸° ðŸ‘‡ðŸ’–\n"
            f"<i>(ðŸ›¡ï¸ à¸£à¸°à¸šà¸šà¸ˆà¸°à¹„à¸¡à¹ˆà¹à¸•à¸°à¸•à¹‰à¸­à¸‡à¸ªà¸•à¹‡à¸­à¸à¸«à¸£à¸·à¸­à¸£à¸²à¸„à¸²à¸‚à¸²à¸¢ à¸ˆà¸™à¸à¸§à¹ˆà¸²à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸ˆà¸°à¸•à¸£à¸§à¸ˆà¸£à¸±à¸šà¸‚à¸­à¸‡à¸ˆà¸£à¸´à¸‡à¹ƒà¸™ POS à¸„à¹ˆà¸°)</i>"
        )
        
        try:
            bot.delete_message(chat_id, wait_msg.message_id)
        except Exception:
            pass
            
        # Send photo(s) along with card so user can verify against actual physical bill
        photos_to_send = photo_path if isinstance(photo_path, list) else [photo_path]
        valid_photos = [p for p in photos_to_send if isinstance(p, str) and os.path.exists(p)]
        if valid_photos:
            try:
                if len(valid_photos) == 1:
                    with open(valid_photos[0], 'rb') as pf:
                        bot.send_photo(chat_id, pf, caption="ðŸ“¸ <b>à¸ à¸²à¸žà¸–à¹ˆà¸²à¸¢à¸šà¸´à¸¥à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡à¸•à¹‰à¸™à¸‰à¸šà¸±à¸šà¸„à¹ˆà¸°</b> ðŸ‘‡", parse_mode="HTML")
                else:
                    media = []
                    opened_files = []
                    for idx, p in enumerate(valid_photos):
                        f = open(p, 'rb')
                        opened_files.append(f)
                        cap = "ðŸ“¸ <b>à¸ à¸²à¸žà¸–à¹ˆà¸²à¸¢à¸šà¸´à¸¥à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡à¸•à¹‰à¸™à¸‰à¸šà¸±à¸šà¸„à¹ˆà¸°</b>" if idx == 0 else None
                        media.append(types.InputMediaPhoto(f, caption=cap, parse_mode="HTML"))
                    try:
                        bot.send_media_group(chat_id, media)
                    finally:
                        for f in opened_files:
                            try: f.close()
                            except Exception: pass
            except Exception as pe:
                logger.error(f"Error sending invoice photo: {pe}")

        bot.send_message(chat_id, card_text, parse_mode="HTML", reply_markup=markup)
    except Exception as e:
        logger.error(f"Error processing invoice photo: {e}")
        bot.send_message(chat_id, f"âŒ à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”à¹ƒà¸™à¸à¸²à¸£à¸­à¹ˆà¸²à¸™à¹ƒà¸šà¸ªà¹ˆà¸‡à¸‚à¸­à¸‡: {e}")

def process_expense_photo(chat_id, photo_path, caption=""):
    """Extracts expense details from a slip, receipt, or cash bill using Gemini Vision and saves to MySQL"""
    wait_msg = bot.send_message(chat_id, "ðŸ” <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸à¸³à¸¥à¸±à¸‡à¸­à¹ˆà¸²à¸™à¸ªà¸¥à¸´à¸› / à¸šà¸´à¸¥à¸„à¹ˆà¸²à¹ƒà¸Šà¹‰à¸ˆà¹ˆà¸²à¸¢à¸ªà¸±à¸à¸„à¸£à¸¹à¹ˆà¸™à¸°à¸„à¸°...</b> â³", parse_mode="HTML")
    try:
        ocr_prompt = (
            "You are an expert accountant OCR assistant for a Thai business (à¸£à¹‰à¸²à¸™ à¸ª.à¸šà¸£à¸´à¸à¸²à¸£ à¸—à¹ˆà¸²à¸‚à¹‰à¸²à¸¡).\n"
            "Analyze this payment slip, transfer slip, receipt, or cash bill to extract expense details.\n"
            "1. 'amount': total paid amount in Thai Baht (THB) as a positive float number (e.g. 500.0, 1700.0). Look for 'à¸ˆà¸³à¸™à¸§à¸™à¹€à¸‡à¸´à¸™', 'à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™', 'Total', 'Amount', 'à¸¢à¸­à¸”à¸Šà¸³à¸£à¸°'.\n"
            "2. 'title': brief clear description of the expense or payee name in Thai (e.g. 'à¸›à¸±à¹Šà¸¡ à¸›à¸•à¸—. à¸™à¹‰à¸³à¸¡à¸±à¸™à¸”à¸µà¹€à¸‹à¸¥', 'à¸£à¹‰à¸²à¸™à¸­à¸°à¹„à¸«à¸¥à¹ˆà¸¢à¸™à¸•à¹Œ', 'à¸„à¹ˆà¸²à¸­à¸²à¸«à¸²à¸£à¸à¸¥à¸²à¸‡à¸§à¸±à¸™', 'à¸„à¹ˆà¸²à¸§à¸±à¸ªà¸”à¸¸à¸à¹ˆà¸­à¸ªà¸£à¹‰à¸²à¸‡').\n"
            "3. 'category': strictly ONE of ['à¸™à¹‰à¸³à¸¡à¸±à¸™', 'à¸ªà¸´à¸™à¸„à¹‰à¸²à¸ªà¸´à¹‰à¸™à¹€à¸›à¸¥à¸·à¸­à¸‡', 'à¸‹à¹ˆà¸­à¸¡à¸šà¸³à¸£à¸¸à¸‡', 'à¹€à¸‡à¸´à¸™à¹€à¸”à¸·à¸­à¸™', 'à¸—à¸±à¹ˆà¸§à¹„à¸›']. Choose the most accurate category.\n"
            "4. 'date': transaction date in 'YYYY-MM-DD HH:MM:SS' if visible on slip, else null.\n"
            "5. 'note': reference number, slip ref, or additional notes if visible, else empty string.\n"
            "Return ONLY valid JSON matching this structure: "
            "{\"amount\": float, \"title\": string, \"category\": string, \"date\": string_or_null, \"note\": string}"
        )
        res_str = call_gemini_vision([photo_path], ocr_prompt, is_json=True)
        if not res_str:
            bot.edit_message_text(
                "âŒ <i>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸­à¹ˆà¸²à¸™à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™à¸ˆà¸²à¸à¸£à¸¹à¸›à¹„à¸¡à¹ˆà¸Šà¸±à¸”à¹€à¸ˆà¸™ à¸£à¸šà¸à¸§à¸™à¸žà¸µà¹ˆà¸•à¸´à¸¥à¸­à¸‡à¸–à¹ˆà¸²à¸¢à¹ƒà¸«à¸¡à¹ˆà¸­à¸µà¸à¸„à¸£à¸±à¹‰à¸‡ à¸«à¸£à¸·à¸­à¸žà¸´à¸¡à¸žà¹Œ 'ex <à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™> <à¸£à¸²à¸¢à¸à¸²à¸£>' à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸°</i>",
                chat_id,
                wait_msg.message_id,
                parse_mode="HTML"
            )
            return
            
        clean_json = res_str.strip()
        if clean_json.startswith('```'):
            clean_json = re.sub(r'^```(?:json)?\s*', '', clean_json, flags=re.IGNORECASE)
            clean_json = re.sub(r'\s*```$', '', clean_json)
        
        try:
            data = json.loads(clean_json)
        except Exception:
            bot.edit_message_text(
                "âŒ <i>à¸‚à¸­à¸­à¸ à¸±à¸¢à¸„à¹ˆà¸° à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸—à¸µà¹ˆà¸­à¹ˆà¸²à¸™à¹„à¸”à¹‰à¹„à¸¡à¹ˆà¸ªà¸¡à¸šà¸¹à¸£à¸“à¹Œ à¸£à¸šà¸à¸§à¸™à¸žà¸µà¹ˆà¸•à¸´à¸ªà¹ˆà¸‡à¹ƒà¸«à¸¡à¹ˆà¸­à¸µà¸à¸„à¸£à¸±à¹‰à¸‡ à¸«à¸£à¸·à¸­à¸žà¸´à¸¡à¸žà¹Œ 'ex <à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™> <à¸£à¸²à¸¢à¸à¸²à¸£>' à¸™à¸°à¸„à¸°</i>",
                chat_id,
                wait_msg.message_id,
                parse_mode="HTML"
            )
            return

        amount = float(data.get('amount') or 0.0)
        if amount <= 0:
            bot.edit_message_text(
                "âŒ <i>à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™à¹€à¸›à¹‡à¸™ 0 à¸«à¸£à¸·à¸­à¸­à¹ˆà¸²à¸™à¹„à¸¡à¹ˆà¸ªà¸³à¹€à¸£à¹‡à¸ˆ à¸£à¸šà¸à¸§à¸™à¸žà¸µà¹ˆà¸•à¸´à¸–à¹ˆà¸²à¸¢à¹ƒà¸«à¸¡à¹ˆà¸­à¸µà¸à¸„à¸£à¸±à¹‰à¸‡à¸™à¸°à¸„à¸°</i>",
                chat_id,
                wait_msg.message_id,
                parse_mode="HTML"
            )
            return
            
        title = (data.get('title') or '').strip()
        clean_cap = re.sub(r'^(?:ex|à¸£à¸ˆ|expense|pv|à¸ªà¸¥à¸´à¸›|à¸šà¸´à¸¥à¸ˆà¹ˆà¸²à¸¢)\s*', '', caption, flags=re.IGNORECASE).strip()
        if clean_cap:
            title = f"{clean_cap} ({title})" if title else clean_cap
        if not title:
            title = "à¸„à¹ˆà¸²à¹ƒà¸Šà¹‰à¸ˆà¹ˆà¸²à¸¢à¸•à¸²à¸¡à¸ªà¸¥à¸´à¸›"
            
        category = data.get('category') or auto_detect_expense_category(title)
        now_str = datetime.now().strftime('%Y-%m-%d %H:%M:%S')
        slip_date = data.get('date') or now_str
        slip_note = f"à¸ªà¸¥à¸´à¸›/à¸šà¸´à¸¥: {data.get('note', '')}".strip()
        final_note = f"{slip_note} (à¸­à¹ˆà¸²à¸™à¸ˆà¸²à¸à¸£à¸¹à¸›à¸ à¸²à¸žà¹‚à¸”à¸¢à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ AI)".strip()
        
        draft_id = f"exp_{int(time.time())}_{random.randint(100, 999)}"
        PENDING_EXPENSE_DRAFTS[draft_id] = {
            'title': title,
            'amount': amount,
            'category': category,
            'note': final_note,
            'expense_date': slip_date,
            'chat_id': chat_id,
            'source': 'photo'
        }

        cat_emoji = {
            "à¸™à¹‰à¸³à¸¡à¸±à¸™": "â›½",
            "à¸ªà¸´à¸™à¸„à¹‰à¸²à¸ªà¸´à¹‰à¸™à¹€à¸›à¸¥à¸·à¸­à¸‡": "ðŸ“¦",
            "à¸‹à¹ˆà¸­à¸¡à¸šà¸³à¸£à¸¸à¸‡": "ðŸ”§",
            "à¹€à¸‡à¸´à¸™à¹€à¸”à¸·à¸­à¸™": "ðŸ‘¥",
            "à¸—à¸±à¹ˆà¸§à¹„à¸›": "ðŸ“‘"
        }.get(category, "ðŸ’¸")

        markup = types.InlineKeyboardMarkup(row_width=2)
        markup.add(
            types.InlineKeyboardButton("âœ… à¸¢à¸·à¸™à¸¢à¸±à¸™à¸¥à¸‡à¸£à¸²à¸¢à¸à¸²à¸£à¸™à¸µà¹‰", callback_data=f"conf_exp:{draft_id}"),
            types.InlineKeyboardButton("âŒ à¸¢à¸à¹€à¸¥à¸´à¸", callback_data=f"cancel_exp:{draft_id}")
        )

        resp = (
            f"ðŸ§¾ <b>à¸•à¸£à¸§à¸ˆà¹€à¸Šà¹‡à¸„à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸ˆà¸²à¸à¸ªà¸¥à¸´à¸›/à¸šà¸´à¸¥ (à¸£à¸­à¸¢à¸·à¸™à¸¢à¸±à¸™)</b> ðŸ’–âœ¨\n\n"
            f"â€¢ ðŸ·ï¸ <b>à¸£à¸²à¸¢à¸à¸²à¸£:</b> <b>{title}</b>\n"
            f"â€¢ ðŸ’µ <b>à¸ˆà¸³à¸™à¸§à¸™à¹€à¸‡à¸´à¸™:</b> <b>à¸¿{amount:,.2f}</b>\n"
            f"â€¢ {cat_emoji} <b>à¸«à¸¡à¸§à¸”à¸«à¸¡à¸¹à¹ˆ:</b> <b>{category}</b>\n"
            f"â€¢ ðŸ“… <b>à¸§à¸±à¸™à¹€à¸§à¸¥à¸²:</b> {slip_date}\n"
            f"â€¢ ðŸ“ <b>à¸«à¸¡à¸²à¸¢à¹€à¸«à¸•à¸¸:</b> {data.get('note') or '-'}\n\n"
            f"â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
            f"<i>à¸à¸£à¸¸à¸“à¸²à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸„à¸§à¸²à¸¡à¸–à¸¹à¸à¸•à¹‰à¸­à¸‡à¸à¹ˆà¸­à¸™à¸à¸”à¸šà¸±à¸™à¸—à¸¶à¸à¸™à¸°à¸„à¸° ðŸ‘‡</i>"
        )

        try:
            bot.delete_message(chat_id, wait_msg.message_id)
        except Exception:
            pass

        bot.send_message(chat_id, resp, parse_mode="HTML", reply_markup=markup)
    except Exception as e:
        logger.error(f"Error processing expense photo: {e}")
        bot.send_message(chat_id, f"âŒ à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”à¹ƒà¸™à¸à¸²à¸£à¸­à¹ˆà¸²à¸™à¸šà¸´à¸¥à¸£à¸²à¸¢à¸ˆà¹ˆà¸²à¸¢: {e}")

@bot.message_handler(content_types=['photo'])
def handle_photo_message(message):
    chat_id = message.chat.id
    save_subscriber(chat_id)
    caption = (message.caption or "").strip().lower()
    
    try:
        # 1. ALWAYS download the photo first into temp_path
        file_info = bot.get_file(message.photo[-1].file_id)
        downloaded_file = bot.download_file(file_info.file_path)
        temp_path = f"/tmp/photo_{chat_id}_{message.message_id}.jpg"
        with open(temp_path, 'wb') as f:
            f.write(downloaded_file)
            
        # 2. Check active states first
        if USER_ORDER_STATES.get(chat_id):
            USER_ORDER_STATES.pop(chat_id, None)
            process_order_photo(chat_id, temp_path, caption=caption)
            return

        if USER_INVOICE_STATES.get(chat_id):
            USER_INVOICE_STATES.pop(chat_id, None)
            if chat_id not in INVOICE_BATCH_BUFFERS:
                INVOICE_BATCH_BUFFERS[chat_id] = {'photos': [], 'timer': None}
            if INVOICE_BATCH_BUFFERS[chat_id]['timer']:
                INVOICE_BATCH_BUFFERS[chat_id]['timer'].cancel()
            INVOICE_BATCH_BUFFERS[chat_id]['photos'].append(temp_path)
            if caption:
                INVOICE_BATCH_BUFFERS[chat_id]['caption'] = caption
            t = threading.Timer(2.0, process_buffered_invoice_photos, args=[chat_id])
            INVOICE_BATCH_BUFFERS[chat_id]['timer'] = t
            t.start()
            return

        if USER_PAINT_STATES.get(chat_id):
            USER_PAINT_STATES.pop(chat_id, None)
            if chat_id not in PHOTO_BATCH_BUFFERS:
                PHOTO_BATCH_BUFFERS[chat_id] = {'photos': [], 'timer': None}
            if PHOTO_BATCH_BUFFERS[chat_id]['timer']:
                PHOTO_BATCH_BUFFERS[chat_id]['timer'].cancel()
            PHOTO_BATCH_BUFFERS[chat_id]['photos'].append(temp_path)
            t = threading.Timer(1.5, process_buffered_photos, args=[chat_id])
            PHOTO_BATCH_BUFFERS[chat_id]['timer'] = t
            t.start()
            return

        # 3. Check explicit caption keywords
        is_expense_caption = (
            caption in ["ex", "à¸£à¸ˆ", "expense", "à¸£à¸²à¸¢à¸ˆà¹ˆà¸²à¸¢", "pv", "à¸šà¸´à¸¥à¸ˆà¹ˆà¸²à¸¢", "à¸ªà¸¥à¸´à¸›", "à¸ªà¸¥à¸´à¸›à¸ˆà¹ˆà¸²à¸¢"] or
            any(caption.startswith(k) for k in ["ex ", "à¸£à¸ˆ ", "expense ", "pv ", "à¸ªà¸¥à¸´à¸› ", "à¸ˆà¹ˆà¸²à¸¢ "])
        )
        if is_expense_caption:
            process_expense_photo(chat_id, temp_path, caption=caption)
            return

        is_order_caption = (
            caption in ["or", "à¸ªà¸‚", "order", "à¸ªà¸±à¹ˆà¸‡à¸‚à¸­à¸‡", "à¸­à¸­à¹€à¸”à¸­à¸£à¹Œ", "à¸à¸£à¸°à¸”à¸²à¸©", "à¸¥à¸²à¸¢à¸¡à¸·à¸­", "à¸ˆà¸”à¸‚à¸­à¸‡", "à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‚à¸­à¸‡"] or
            any(k in caption for k in ["or ", "à¸ªà¸‚ ", "order ", "à¸ªà¸±à¹ˆà¸‡à¸‚à¸­à¸‡ ", "à¸­à¸­à¹€à¸”à¸­à¸£à¹Œ ", "à¸¥à¸¹à¸à¸„à¹‰à¸²à¸ªà¸±à¹ˆà¸‡", "à¹€à¸›à¸´à¸”à¸šà¸´à¸¥", "à¸¥à¸²à¸¢à¸¡à¸·à¸­", "à¸à¸£à¸°à¸”à¸²à¸©", "à¸ˆà¸”à¸£à¸²à¸¢à¸à¸²à¸£"])
        )
        if is_order_caption:
            process_order_photo(chat_id, temp_path, caption=caption)
            return

        is_invoice_caption = (
            caption == "po" or caption.startswith("po ") or
            any(k in caption for k in ["po", "à¸šà¸´à¸¥", "à¹ƒà¸šà¸ªà¹ˆà¸‡à¸‚à¸­à¸‡", "à¹ƒà¸šà¸à¸³à¸à¸±à¸š", "inco", "incosource", "à¸ª.à¸§à¸±à¸ªà¸”à¸¸", "à¸à¸¸à¸¥à¸ à¸±à¸—à¸£à¹Œ", "à¸‰à¸¥à¸§à¸¢", "wurth", "à¹€à¸§à¸·à¸­à¸£à¹Œà¸—", "wuerth", "à¸§à¸¹à¸£à¹Œà¸—", "à¸«à¸§à¸·à¸­", "gtg", "siam gtg", "tn", "à¹à¸–à¸¡", "à¸¡à¸µà¹‚à¸›à¸£", "à¹‚à¸›à¸£", "à¸£à¸±à¸šà¸‚à¸­à¸‡", "à¸£à¸±à¸šà¹€à¸‚à¹‰à¸²"])
        )
        if is_invoice_caption:
            if chat_id not in INVOICE_BATCH_BUFFERS:
                INVOICE_BATCH_BUFFERS[chat_id] = {'photos': [], 'timer': None}
            if INVOICE_BATCH_BUFFERS[chat_id]['timer']:
                INVOICE_BATCH_BUFFERS[chat_id]['timer'].cancel()
            INVOICE_BATCH_BUFFERS[chat_id]['photos'].append(temp_path)
            if caption:
                INVOICE_BATCH_BUFFERS[chat_id]['caption'] = caption
            t = threading.Timer(2.0, process_buffered_invoice_photos, args=[chat_id])
            INVOICE_BATCH_BUFFERS[chat_id]['timer'] = t
            t.start()
            return

        is_paint_caption = any(k in caption for k in ["à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸¹à¸•à¸£à¸ªà¸µ", "à¸ªà¸µà¸œà¸ªà¸¡", "à¸ªà¸¹à¸•à¸£à¸ªà¸µ", "à¸œà¸ªà¸¡à¸ªà¸µ", "à¸ªà¸µ", "à¹€à¸šà¸ª", "à¹à¸¡à¹ˆà¸ªà¸µ", "beger", "à¹€à¸šà¹€à¸¢à¸­à¸£à¹Œ"])
        if is_paint_caption:
            if chat_id not in PHOTO_BATCH_BUFFERS:
                PHOTO_BATCH_BUFFERS[chat_id] = {'photos': [], 'timer': None}
            if PHOTO_BATCH_BUFFERS[chat_id]['timer']:
                PHOTO_BATCH_BUFFERS[chat_id]['timer'].cancel()
            PHOTO_BATCH_BUFFERS[chat_id]['photos'].append(temp_path)
            t = threading.Timer(1.5, process_buffered_photos, args=[chat_id])
            PHOTO_BATCH_BUFFERS[chat_id]['timer'] = t
            t.start()
            return

        # 4. Auto-classification via Gemini Vision if no caption provided
        try:
            bot.send_chat_action(chat_id, 'typing')
            classify_prompt = (
                "Classify this store photo into exactly ONE category:\n"
                "1. 'EXPENSE' if it is a payment slip, bank transfer slip, receipt for fuel/food/materials, or cash payment bill\n"
                "2. 'ORDER' if it is a handwritten paper note, customer order on paper/notebook, or LINE chat screenshot\n"
                "3. 'INVOICE' if it is a supplier delivery bill, official tax invoice, or purchase order document\n"
                "4. 'PAINT' if it is a computer screen of a paint tinting machine showing formulas, base, and ml\n"
                "5. 'UNKNOWN' otherwise.\n"
                "Output ONLY ONE WORD: EXPENSE, ORDER, INVOICE, PAINT, or UNKNOWN."
            )
            pred = (call_gemini_vision([temp_path], classify_prompt, is_json=False) or "").strip().upper()
            logger.info(f"Auto-classified photo type: {pred}")
            
            if "EXPENSE" in pred:
                process_expense_photo(chat_id, temp_path, caption=caption)
                return
            elif "ORDER" in pred:
                process_order_photo(chat_id, temp_path, caption=caption)
                return
            elif "INVOICE" in pred:
                if chat_id not in INVOICE_BATCH_BUFFERS:
                    INVOICE_BATCH_BUFFERS[chat_id] = {'photos': [], 'timer': None}
                INVOICE_BATCH_BUFFERS[chat_id]['photos'].append(temp_path)
                t = threading.Timer(2.0, process_buffered_invoice_photos, args=[chat_id])
                INVOICE_BATCH_BUFFERS[chat_id]['timer'] = t
                t.start()
                return
            elif "PAINT" in pred:
                if chat_id not in PHOTO_BATCH_BUFFERS:
                    PHOTO_BATCH_BUFFERS[chat_id] = {'photos': [], 'timer': None}
                PHOTO_BATCH_BUFFERS[chat_id]['photos'].append(temp_path)
                t = threading.Timer(1.5, process_buffered_photos, args=[chat_id])
                PHOTO_BATCH_BUFFERS[chat_id]['timer'] = t
                t.start()
                return
        except Exception as ce:
            logger.warning(f"Auto-classification error: {ce}")

        # 5. Interactive Fallback Markup if classification is unknown
        markup = types.InlineKeyboardMarkup()
        markup.row(
            types.InlineKeyboardButton("ðŸ›’ à¸ªà¸£à¹‰à¸²à¸‡à¸­à¸­à¹€à¸”à¸­à¸£à¹Œ / à¹à¸à¸°à¸¥à¸²à¸¢à¸¡à¸·à¸­", callback_data=f"proc_ord:{temp_path}"),
            types.InlineKeyboardButton("ðŸ“¥ à¸šà¸±à¸™à¸—à¸¶à¸à¸£à¸±à¸šà¹€à¸‚à¹‰à¸² PO", callback_data=f"proc_inv:{temp_path}")
        )
        markup.row(
            types.InlineKeyboardButton("ðŸŽ¨ à¸œà¸ªà¸¡à¸ªà¸µà¸„à¸­à¸¡à¸žà¸´à¸§à¹€à¸•à¸­à¸£à¹Œ", callback_data=f"proc_paint:{temp_path}")
        )
        bot.send_message(chat_id,
            "ðŸ“¸ <b>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¹„à¸”à¹‰à¸£à¸±à¸šà¸£à¸¹à¸›à¸ à¸²à¸žà¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> âœ¨\n\n"
            "à¸žà¸µà¹ˆà¸•à¸´à¸•à¹‰à¸­à¸‡à¸à¸²à¸£à¹ƒà¸«à¹‰à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸Šà¹ˆà¸§à¸¢à¸—à¸³à¸£à¸²à¸¢à¸à¸²à¸£à¹ƒà¸™à¸ªà¹ˆà¸§à¸™à¹„à¸«à¸™à¸„à¸°? ðŸ‘‡",
            parse_mode="HTML",
            reply_markup=markup
        )
    except Exception as e:
        logger.error(f"Error handling photo: {e}")
        bot.reply_to(message, f"âŒ à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”à¹ƒà¸™à¸à¸²à¸£à¸£à¸±à¸šà¸£à¸¹à¸›à¸ à¸²à¸ž: {e}")

if __name__ == '__main__':
    logger.info("=== Starting SmartPOS Telegram Super Secretary Bot (Version 5.0 Precision Context Ready) ===")
    bot.infinity_polling(timeout=20, long_polling_timeout=10)
