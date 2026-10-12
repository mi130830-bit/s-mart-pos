import os
import sys
import json
import logging
import urllib.request
import xml.etree.ElementTree as ET
from datetime import datetime
import re
import time
import socket
import subprocess
import argparse
import telebot

# Configure Logging
logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')

BOT_TOKEN = "8726567035:AAFuCzKNp0fUkuidpGVaW-kAlXNrPFG8uRQ"
bot = telebot.TeleBot(BOT_TOKEN, parse_mode='HTML')

# Open-Meteo GPS Coordinates (Tha Kham, Chon Daen, Phetchabun)
LAT = 16.160189
LNG = 100.802307

# Ollama API Config
OLLAMA_URL = "http://127.0.0.1:11434/api/generate"

# Load Environment Variables from /opt/smartpos_ai/.env
ENV_VARS = {}
if os.path.exists('/opt/smartpos_ai/.env'):
    with open('/opt/smartpos_ai/.env', 'r', encoding='utf-8') as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith('#') and '=' in line:
                k, v = line.split('=', 1)
                ENV_VARS[k.strip()] = v.strip()

NVIDIA_NIM_API_KEY = ENV_VARS.get("NVIDIA_NIM_API_KEY", "")
NVIDIA_MODEL = ENV_VARS.get("NVIDIA_MODEL", "meta/llama-3.2-11b-vision-instruct")

# World Economy / Financial RSS Feed
RSS_URL = "https://feeds.bbci.co.uk/news/business/rss.xml"

# WMO Weather Code Translations
WMO_CODE_MAP = {
    0: ("â˜€ï¸ à¸—à¹‰à¸­à¸‡à¸Ÿà¹‰à¸²à¹à¸ˆà¹ˆà¸¡à¹ƒà¸ª", "à¹€à¸«à¸¡à¸²à¸°à¹à¸à¹ˆà¸à¸²à¸£à¸‚à¸™à¸ªà¹ˆà¸‡à¹à¸¥à¸°à¹€à¸—à¸›à¸¹à¸™à¸à¸¥à¸²à¸‡à¹à¸ˆà¹‰à¸‡à¸­à¸¢à¹ˆà¸²à¸‡à¸¢à¸´à¹ˆà¸‡à¸„à¹ˆà¸°"),
    1: ("ðŸŒ¤ï¸ à¸—à¹‰à¸­à¸‡à¸Ÿà¹‰à¸²à¹‚à¸›à¸£à¹ˆà¸‡à¹€à¸›à¹‡à¸™à¸ªà¹ˆà¸§à¸™à¹ƒà¸«à¸à¹ˆ", "à¸ªà¸ à¸²à¸žà¸­à¸²à¸à¸²à¸¨à¸”à¸µà¹€à¸¢à¸µà¹ˆà¸¢à¸¡ à¹€à¸”à¸´à¸™à¸—à¸²à¸‡à¸ªà¸°à¸”à¸§à¸à¸„à¹ˆà¸°"),
    2: ("â›… à¸¡à¸µà¹€à¸¡à¸†à¸šà¸²à¸‡à¸ªà¹ˆà¸§à¸™", "à¸­à¸²à¸à¸²à¸¨à¸à¸³à¸¥à¸±à¸‡à¸”à¸µ à¸‚à¸™à¸ªà¹ˆà¸‡à¸£à¸²à¸šà¸£à¸·à¹ˆà¸™à¸„à¹ˆà¸°"),
    3: ("â˜ï¸ à¸—à¹‰à¸­à¸‡à¸Ÿà¹‰à¸²à¸¡à¸µà¹€à¸¡à¸†à¸›à¸à¸„à¸¥à¸¸à¸¡à¸«à¸™à¸²à¹à¸™à¹ˆà¸™", "à¸£à¸°à¸§à¸±à¸‡à¸à¸™à¸•à¸à¹‚à¸›à¸£à¸¢à¸›à¸£à¸²à¸¢à¸Šà¹ˆà¸§à¸‡à¸šà¹ˆà¸²à¸¢-à¹€à¸¢à¹‡à¸™à¸„à¹ˆà¸°"),
    45: ("ðŸŒ«ï¸ à¸¡à¸µà¸«à¸¡à¸­à¸à¸¥à¸‡à¸«à¸™à¸²", "âš ï¸ à¹‚à¸›à¸£à¸”à¹à¸ˆà¹‰à¸‡à¸„à¸™à¸‚à¸±à¸šà¸£à¸–à¹€à¸›à¸´à¸”à¹„à¸Ÿà¸•à¸±à¸”à¸«à¸¡à¸­à¸à¹à¸¥à¸°à¸£à¸°à¸¡à¸±à¸”à¸£à¸°à¸§à¸±à¸‡à¸—à¸²à¸‡à¹‚à¸„à¹‰à¸‡à¸™à¸°à¸„à¸°"),
    48: ("ðŸŒ«ï¸ à¸¡à¸µà¸«à¸¡à¸­à¸à¸ˆà¸±à¸”à¸«à¸™à¸²à¸—à¸¶à¸š", "âš ï¸ à¸‚à¸±à¸šà¸‚à¸µà¹ˆà¸”à¹‰à¸§à¸¢à¸„à¸§à¸²à¸¡à¹€à¸£à¹‡à¸§à¸•à¹ˆà¸³à¹€à¸žà¸·à¹ˆà¸­à¸„à¸§à¸²à¸¡à¸›à¸¥à¸­à¸”à¸ à¸±à¸¢à¸™à¸°à¸„à¸°"),
    51: ("ðŸŒ¦ï¸ à¸à¸™à¸•à¸à¸›à¸£à¸­à¸¢à¹† à¹€à¸¥à¹‡à¸à¸™à¹‰à¸­à¸¢", "à¹€à¸•à¸£à¸µà¸¢à¸¡à¸œà¹‰à¸²à¹ƒà¸šà¸„à¸¥à¸¸à¸¡à¸ªà¸´à¸™à¸„à¹‰à¸²à¸šà¸™à¸—à¹‰à¸²à¸¢à¸£à¸–à¸”à¹‰à¸§à¸¢à¸™à¸°à¸„à¸°"),
    53: ("ðŸŒ¦ï¸ à¸à¸™à¸•à¸à¹‚à¸›à¸£à¸¢à¸›à¸£à¸²à¸¢à¸›à¸²à¸™à¸à¸¥à¸²à¸‡", "âš ï¸ à¸›à¸¹à¸™à¸œà¸‡à¹à¸¥à¸°à¹€à¸«à¸¥à¹‡à¸à¹€à¸ªà¹‰à¸™à¸•à¹‰à¸­à¸‡à¸„à¸¥à¸¸à¸¡à¸œà¹‰à¸²à¹ƒà¸šà¸¡à¸´à¸”à¸Šà¸´à¸”à¸™à¸°à¸„à¸°"),
    55: ("ðŸŒ§ï¸ à¸à¸™à¸•à¸à¸›à¸£à¸­à¸¢à¹† à¸«à¸™à¸²à¹à¸™à¹ˆà¸™", "âš ï¸ à¹€à¸Šà¹‡à¸„à¸œà¹‰à¸²à¹ƒà¸šà¸„à¸¥à¸¸à¸¡à¸£à¸–à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡à¸à¹ˆà¸­à¸™à¸­à¸­à¸à¹€à¸”à¸´à¸™à¸—à¸²à¸‡à¸—à¸¸à¸à¹€à¸—à¸µà¹ˆà¸¢à¸§à¸„à¹ˆà¸°"),
    61: ("ðŸŒ§ï¸ à¸à¸™à¸•à¸à¹€à¸¥à¹‡à¸à¸™à¹‰à¸­à¸¢", "à¸£à¸°à¸§à¸±à¸‡à¸–à¸™à¸™à¸¥à¸·à¹ˆà¸™ à¹à¸¥à¸°à¹€à¸Šà¹‡à¸„à¸œà¹‰à¸²à¹ƒà¸šà¸„à¸¥à¸¸à¸¡à¸›à¸¹à¸™/à¹€à¸«à¸¥à¹‡à¸à¸„à¹ˆà¸°"),
    63: ("ðŸŒ§ï¸ à¸à¸™à¸•à¸à¸›à¸²à¸™à¸à¸¥à¸²à¸‡", "âš ï¸ à¹à¸™à¸°à¸™à¸³à¹ƒà¸«à¹‰à¸„à¸¥à¸¸à¸¡à¸œà¹‰à¸²à¹ƒà¸š 2 à¸Šà¸±à¹‰à¸™à¸ªà¸³à¸«à¸£à¸±à¸šà¸šà¸´à¸¥à¸ªà¹ˆà¸‡à¸›à¸¹à¸™à¸œà¸‡à¸™à¸°à¸„à¸°"),
    65: ("ðŸŒ§ï¸ à¸à¸™à¸•à¸à¸«à¸™à¸±à¸", "âš ï¸ à¸à¸™à¸•à¸à¸«à¸™à¸±à¸ à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸ªà¸´à¸™à¸„à¹‰à¸²à¸—à¸µà¹ˆà¹„à¸§à¸•à¹ˆà¸­à¸™à¹‰à¸³à¸à¹ˆà¸­à¸™à¸ªà¹ˆà¸‡à¸™à¸°à¸„à¸°"),
    80: ("ðŸŒ¦ï¸ à¸¡à¸µà¸à¸™à¸Ÿà¹‰à¸²à¸„à¸°à¸™à¸­à¸‡à¸à¸£à¸°à¸ˆà¸²à¸¢à¸•à¸±à¸§", "à¹€à¸•à¸£à¸µà¸¢à¸¡à¹à¸œà¸™à¸£à¸±à¸šà¸¡à¸·à¸­à¸à¸™à¸•à¸à¸à¸°à¸—à¸±à¸™à¸«à¸±à¸™à¸„à¹ˆà¸°"),
    81: ("ðŸŒ§ï¸ à¸à¸™à¸‹à¸¹à¹ˆà¸›à¸²à¸™à¸à¸¥à¸²à¸‡", "à¸£à¸°à¸§à¸±à¸‡à¸à¸™à¸ªà¸²à¸”à¹‚à¸”à¸™à¸à¸£à¸°à¸ªà¸­à¸šà¸›à¸¹à¸™à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™à¸„à¹ˆà¸°"),
    82: ("â›ˆï¸ à¸à¸™à¸•à¸à¸«à¸™à¸±à¸à¸¡à¸²à¸à¹à¸šà¸šà¸‰à¸±à¸šà¸žà¸¥à¸±à¸™", "âš ï¸ à¸žà¸±à¸à¸à¸²à¸£à¸‚à¸™à¸ªà¹ˆà¸‡à¸à¸¥à¸²à¸‡à¹à¸ˆà¹‰à¸‡à¸Šà¸±à¹ˆà¸§à¸„à¸£à¸²à¸§à¸«à¸²à¸à¸—à¸±à¸¨à¸™à¸§à¸´à¸ªà¸±à¸¢à¸•à¹ˆà¸³à¸„à¹ˆà¸°"),
    95: ("â›ˆï¸ à¸žà¸²à¸¢à¸¸à¸à¸™à¸Ÿà¹‰à¸²à¸„à¸°à¸™à¸­à¸‡", "âš ï¸ à¸£à¸°à¸§à¸±à¸‡à¸Ÿà¹‰à¸²à¸œà¹ˆà¸² à¸¥à¸¡à¸à¸£à¸£à¹‚à¸Šà¸à¹à¸£à¸‡ à¸„à¸¥à¸¸à¸¡à¸œà¹‰à¸²à¹ƒà¸šà¸£à¸–à¹ƒà¸«à¹‰à¹à¸™à¹ˆà¸™à¸«à¸™à¸² 100% à¸™à¸°à¸„à¸°"),
    96: ("â›ˆï¸ à¸žà¸²à¸¢à¸¸à¸à¸™à¸Ÿà¹‰à¸²à¸„à¸°à¸™à¸­à¸‡ à¸¥à¸¡à¸à¸£à¸°à¹‚à¸Šà¸à¹à¸£à¸‡ (à¸à¸™à¸•à¸à¸«à¸™à¸±à¸à¸šà¸²à¸‡à¹à¸«à¹ˆà¸‡)", "âš ï¸ à¸ˆà¸­à¸”à¸£à¸–à¹ƒà¸™à¸—à¸µà¹ˆà¸£à¹ˆà¸¡à¹à¸¥à¸°à¸„à¸¥à¸¸à¸¡à¸œà¹‰à¸²à¹ƒà¸šà¹ƒà¸«à¹‰à¹à¸™à¹ˆà¸™à¸«à¸™à¸² 100% à¸„à¹ˆà¸°"),
    99: ("â›ˆï¸ à¸žà¸²à¸¢à¸¸à¸à¸™à¸Ÿà¹‰à¸²à¸„à¸°à¸™à¸­à¸‡à¸£à¸¸à¸™à¹à¸£à¸‡", "âš ï¸ à¸£à¸°à¸¡à¸±à¸”à¸£à¸°à¸§à¸±à¸‡à¸„à¸§à¸²à¸¡à¸›à¸¥à¸­à¸”à¸ à¸±à¸¢à¸‚à¸±à¹‰à¸™à¸ªà¸¹à¸‡à¸ªà¸¸à¸”à¸™à¸°à¸„à¸°")
}

def get_weather_forecast():
    url = f"https://api.open-meteo.com/v1/forecast?latitude={LAT}&longitude={LNG}&daily=weathercode,temperature_2m_max,temperature_2m_min,precipitation_probability_max,precipitation_sum,windspeed_10m_max&current_weather=true&timezone=Asia%2FBangkok"
    try:
        req = urllib.request.Request(url, headers={'User-Agent': 'SmartPOS/1.0'})
        with urllib.request.urlopen(req, timeout=10) as resp:
            return json.loads(resp.read().decode('utf-8'))
    except Exception as e:
        logging.error(f"Error fetching weather: {e}")
        return None

def fetch_and_summarize_world_news():
    try:
        req = urllib.request.Request(RSS_URL, headers={'User-Agent': 'Mozilla/5.0'})
        with urllib.request.urlopen(req, timeout=10) as resp:
            content = resp.read()
            root = ET.fromstring(content)
            items = []
            for item in root.findall('.//item')[:4]:
                title = item.find('title').text if item.find('title') is not None else ""
                desc = item.find('description').text if item.find('description') is not None else ""
                if title:
                    items.append(f"â€¢ {title}: {desc}")
            news_raw = "\n".join(items)
    except Exception as e:
        logging.error(f"Error fetching RSS: {e}")
        return None

    if not news_raw:
        return None

    prompt = f"""à¸„à¸¸à¸“à¸„à¸·à¸­ à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ à¹€à¸¥à¸‚à¸²à¸ªà¹ˆà¸§à¸™à¸•à¸±à¸§à¸„à¸™à¹€à¸à¹ˆà¸‡ à¸ªà¸¸à¸ à¸²à¸ž à¸­à¸²à¸£à¸¡à¸“à¹Œà¸”à¸µ à¸‰à¸¥à¸²à¸”à¸£à¸­à¸šà¸£à¸¹à¹‰
à¸«à¸™à¹‰à¸²à¸—à¸µà¹ˆ: à¹à¸›à¸¥à¹à¸¥à¸°à¸ªà¸£à¸¸à¸›à¸‚à¹ˆà¸²à¸§à¹€à¸¨à¸£à¸©à¸à¸à¸´à¸ˆà¹à¸¥à¸°à¸à¸²à¸£à¹€à¸‡à¸´à¸™à¹‚à¸¥à¸à¸—à¸µà¹ˆà¸ªà¸³à¸„à¸±à¸à¸ˆà¸²à¸à¸«à¸±à¸§à¸‚à¹‰à¸­à¸‚à¹ˆà¸²à¸§à¸”à¹‰à¸²à¸™à¸¥à¹ˆà¸²à¸‡à¸™à¸µà¹‰à¹ƒà¸«à¹‰ "à¸žà¸µà¹ˆà¸•à¸´" à¸Ÿà¸±à¸‡à¸¢à¸²à¸¡à¹€à¸Šà¹‰à¸²
- à¸ªà¸£à¸¸à¸› 2-3 à¸›à¸£à¸°à¹€à¸”à¹‡à¸™à¹ƒà¸«à¸à¹ˆà¸—à¸µà¹ˆà¸ªà¸³à¸„à¸±à¸ à¸à¸£à¸°à¸Šà¸±à¸š à¹€à¸‚à¹‰à¸²à¹ƒà¸ˆà¸‡à¹ˆà¸²à¸¢
- à¸«à¹‰à¸²à¸¡à¸•à¸±à¸”à¸—à¸­à¸™à¸„à¸³ à¸•à¹‰à¸­à¸‡à¸ˆà¸šà¸›à¸£à¸°à¹‚à¸¢à¸„à¹ƒà¸«à¹‰à¸ªà¸¡à¸šà¸¹à¸£à¸“à¹Œà¸„à¸£à¸šà¸–à¹‰à¸§à¸™à¸—à¸¸à¸à¸‚à¹‰à¸­à¹€à¸ªà¸¡à¸­
- à¹ƒà¸Šà¹‰à¸ªà¹„à¸•à¸¥à¹Œà¹€à¸¥à¸‚à¸²à¹€à¸šà¸­à¸£à¹Œ 1 à¸ªà¸¸à¸ à¸²à¸ž à¸¡à¸µ à¸„à¹ˆà¸°/à¸™à¸°à¸„à¸°

à¸«à¸±à¸§à¸‚à¹‰à¸­à¸‚à¹ˆà¸²à¸§à¹‚à¸¥à¸à¸ªà¸”à¹ƒà¸«à¸¡à¹ˆ:
{news_raw}

à¸ªà¸£à¸¸à¸›à¸‚à¹ˆà¸²à¸§à¹€à¸¨à¸£à¸©à¸à¸à¸´à¸ˆà¹‚à¸¥à¸à¸¢à¸²à¸¡à¹€à¸Šà¹‰à¸²à¹‚à¸”à¸¢à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ:"""

    # Try NVIDIA NIM first (High Speed & Natural Language)
    if NVIDIA_NIM_API_KEY:
        nim_payload = {
            "model": NVIDIA_MODEL,
            "messages": [{"role": "user", "content": prompt}],
            "max_tokens": 800,
            "temperature": 0.2
        }
        try:
            req = urllib.request.Request(
                "https://integrate.api.nvidia.com/v1/chat/completions",
                data=json.dumps(nim_payload).encode('utf-8'),
                headers={
                    "Authorization": f"Bearer {NVIDIA_NIM_API_KEY}",
                    "Content-Type": "application/json"
                }
            )
            with urllib.request.urlopen(req, timeout=20) as resp:
                data = json.loads(resp.read().decode('utf-8'))
                choices = data.get("choices", [])
                if choices:
                    ans = choices[0].get("message", {}).get("content", "").strip()
                    if ans:
                        logging.info(f"Summarized morning news via NVIDIA NIM ({NVIDIA_MODEL}) successfully")
                        return ans
        except Exception as e:
            logging.warning(f"NVIDIA NIM error for morning news, falling back to Ollama: {e}")

    payload = {
        "model": ENV_VARS.get("LOCAL_OLLAMA_MODEL", "qwen2.5:14b"),
        "prompt": prompt,
        "stream": False,
        "options": {
            "num_thread": 8,
            "num_predict": 600,
            "temperature": 0.2
        }
    }
    try:
        req = urllib.request.Request(
            OLLAMA_URL,
            data=json.dumps(payload).encode('utf-8'),
            headers={'Content-Type': 'application/json'}
        )
        with urllib.request.urlopen(req, timeout=60) as resp:
            data = json.loads(resp.read().decode('utf-8'))
            return data.get("response", "").strip()
    except Exception as e:
        logging.error(f"Error summarizing news: {e}")
        return None

def get_current_system_fuel_price():
    """à¸”à¸¶à¸‡à¸£à¸²à¸„à¸²à¸•à¹‰à¸™à¸—à¸¸à¸™à¸™à¹‰à¸³à¸¡à¸±à¸™à¸”à¸µà¹€à¸‹à¸¥à¸¥à¹ˆà¸²à¸ªà¸¸à¸”à¸—à¸µà¹ˆà¸šà¸±à¸™à¸—à¸¶à¸à¹„à¸§à¹‰à¹ƒà¸™à¸•à¸²à¸£à¸²à¸‡ fuel_prices à¸‚à¸­à¸‡à¸£à¹‰à¸²à¸™"""
    try:
        import pymysql
        conn = pymysql.connect(
            host='192.168.1.201',
            user='admin',
            password='1234',
            database='sorborikan',
            charset='utf8mb4',
            cursorclass=pymysql.cursors.DictCursor,
            connect_timeout=3
        )
        with conn.cursor() as cur:
            cur.execute("SELECT price_per_liter, effective_date FROM fuel_prices WHERE effective_date <= CURDATE() ORDER BY effective_date DESC LIMIT 1")
            row = cur.fetchone()
            if row:
                return float(row['price_per_liter']), str(row['effective_date'])
    except Exception as e:
        logging.warning(f"Error fetching system fuel price: {e}")
    return 32.60, "2026-07-20"

def fetch_oil_prices():
    """
    à¸”à¸¶à¸‡à¸£à¸²à¸„à¸²à¸™à¹‰à¸³à¸¡à¸±à¸™à¸‚à¸²à¸¢à¸›à¸¥à¸µà¸ (à¸šà¸²à¸‡à¸ˆà¸²à¸) à¸ªà¸”à¹ƒà¸«à¸¡à¹ˆ
    à¸„à¸±à¸”à¹€à¸¥à¸·à¸­à¸à¹€à¸‰à¸žà¸²à¸°à¸Šà¸™à¸´à¸”à¸™à¹‰à¸³à¸¡à¸±à¸™à¸—à¸µà¹ˆà¸ªà¸³à¸„à¸±à¸à¸ªà¸³à¸«à¸£à¸±à¸šà¸£à¹‰à¸²à¸™à¸„à¹‰à¸²à¸§à¸±à¸ªà¸”à¸¸à¸à¹ˆà¸­à¸ªà¸£à¹‰à¸²à¸‡à¹à¸¥à¸°à¸¢à¸²à¸™à¸žà¸²à¸«à¸™à¸°à¸£à¹‰à¸²à¸™:
      - à¹„à¸®à¸”à¸µà¹€à¸‹à¸¥ S (à¸”à¸µà¹€à¸‹à¸¥à¸«à¸¥à¸±à¸ à¸ªà¸³à¸«à¸£à¸±à¸šà¸£à¸–à¸”à¸±à¹‰à¸¡à¹ƒà¸«à¸à¹ˆ, à¸£à¸–à¹€à¸„à¸£à¸™, à¸”à¸±à¹‰à¸¡à¹€à¸¥à¹‡à¸, à¹‚à¸Ÿà¸¥à¹Œà¸„à¸¥à¸´à¸Ÿà¸—à¹Œ)
      - à¸”à¸µà¹€à¸‹à¸¥ B20
      - à¹à¸à¹Šà¸ªà¹‚à¸‹à¸®à¸­à¸¥à¹Œ 95 S EVO
      - à¹à¸à¹Šà¸ªà¹‚à¸‹à¸®à¸­à¸¥à¹Œ E20 S EVO
    à¸žà¸£à¹‰à¸­à¸¡à¸•à¸£à¸§à¸ˆà¸ˆà¸±à¸šà¸à¸²à¸£à¸›à¸£à¸±à¸šà¹€à¸›à¸¥à¸µà¹ˆà¸¢à¸™à¸£à¸²à¸„à¸² (à¸§à¸±à¸™à¸™à¸µà¹‰ à¹à¸¥à¸° à¸žà¸£à¸¸à¹ˆà¸‡à¸™à¸µà¹‰) à¹à¸¥à¸°à¹€à¸›à¸£à¸µà¸¢à¸šà¹€à¸—à¸µà¸¢à¸šà¸à¸±à¸šà¸£à¸²à¸„à¸²à¹ƒà¸™à¸£à¸°à¸šà¸šà¸£à¹‰à¸²à¸™
    """
    url = "https://oil-price.bangchak.co.th/ApiOilPrice2/th"
    try:
        req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'})
        with urllib.request.urlopen(req, timeout=8) as resp:
            data = json.loads(resp.read().decode('utf-8'))
            if not data or not isinstance(data, list):
                return None
            item = data[0]
            oil_date_now = item.get('OilDateNow', '')
            oil_remark = item.get('OilRemark2', '')
            raw_oil_list = item.get('OilList', '[]')
            if isinstance(raw_oil_list, str):
                oil_list = json.loads(raw_oil_list)
            else:
                oil_list = raw_oil_list

            target_oils = []
            alerts = []

            for o in oil_list:
                name = o.get('OilName', '')
                try:
                    p_today = float(o.get('PriceToday', 0.0))
                    p_tomorrow = float(o.get('PriceTomorrow', 0.0))
                    diff_yesterday = float(o.get('PriceDifYesterday', 0.0))
                    diff_tomorrow = float(o.get('PriceDifTomorrow', 0.0))
                except (ValueError, TypeError):
                    continue

                icon = "ðŸšš"
                short_name = name
                is_target = False
                if "à¹„à¸®à¸”à¸µà¹€à¸‹à¸¥ S" in name or name == "à¸”à¸µà¹€à¸‹à¸¥ B7" or name == "à¹„à¸®à¸”à¸µà¹€à¸‹à¸¥":
                    icon = "ðŸšš"
                    short_name = "à¸”à¸µà¹€à¸‹à¸¥ (à¹„à¸®à¸”à¸µà¹€à¸‹à¸¥ S)"
                    is_target = True
                    order = 1
                elif "95 S EVO" in name or "à¹à¸à¹Šà¸ªà¹‚à¸‹à¸®à¸­à¸¥à¹Œ 95" in name:
                    icon = "ðŸš—"
                    short_name = "à¹à¸à¹Šà¸ªà¹‚à¸‹à¸®à¸­à¸¥à¹Œ 95"
                    is_target = True
                    order = 2

                if is_target:
                    diff_str = ""
                    if diff_yesterday > 0:
                        diff_str = f" (ðŸ”º +{diff_yesterday:.2f})"
                    elif diff_yesterday < 0:
                        diff_str = f" (ðŸ”» {diff_yesterday:.2f})"

                    target_oils.append({
                        'icon': icon,
                        'name': short_name,
                        'price': p_today,
                        'diff_str': diff_str,
                        'tomorrow_diff': diff_tomorrow,
                        'tomorrow_price': p_tomorrow,
                        'order': order
                    })

                # à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸§à¹ˆà¸²à¸¡à¸µà¸›à¸£à¸°à¸à¸²à¸¨à¸›à¸£à¸±à¸šà¹€à¸›à¸¥à¸µà¹ˆà¸¢à¸™à¸£à¸²à¸„à¸²à¹ƒà¸™à¸§à¸±à¸™à¸žà¸£à¸¸à¹ˆà¸‡à¸™à¸µà¹‰à¸«à¸£à¸·à¸­à¹„à¸¡à¹ˆ
                if diff_tomorrow != 0 and is_target:
                    chg_type = "à¸›à¸£à¸±à¸šà¸‚à¸¶à¹‰à¸™ ðŸ”º" if diff_tomorrow > 0 else "à¸›à¸£à¸±à¸šà¸¥à¸” ðŸ”»"
                    sign = "+" if diff_tomorrow > 0 else ""
                    alerts.append(f"â€¢ <b>{short_name}</b> à¸žà¸£à¸¸à¹ˆà¸‡à¸™à¸µà¹‰{chg_type} <code>{sign}{diff_tomorrow:.2f}</code> à¸š. à¹€à¸›à¹‡à¸™ <code>à¸¿{p_tomorrow:.2f}</code> à¸š./à¸¥à¸´à¸•à¸£")

            target_oils.sort(key=lambda x: x['order'])

            # à¹€à¸›à¸£à¸µà¸¢à¸šà¹€à¸—à¸µà¸¢à¸šà¸£à¸²à¸„à¸²à¸™à¹‰à¸³à¸¡à¸±à¸™à¸”à¸µà¹€à¸‹à¸¥à¸à¸±à¸šà¸•à¹‰à¸™à¸—à¸¸à¸™à¸›à¸±à¸ˆà¸ˆà¸¸à¸šà¸±à¸™à¹ƒà¸™à¸•à¸²à¸£à¸²à¸‡ fuel_prices
            sys_price, sys_date = get_current_system_fuel_price()
            diesel_today = None
            for to in target_oils:
                if "à¸”à¸µà¹€à¸‹à¸¥" in to['name']:
                    diesel_today = to['price']
                    break

            needs_update = False
            diff_from_sys = 0.0
            if diesel_today is not None:
                diff_from_sys = round(diesel_today - sys_price, 2)
                if abs(diff_from_sys) >= 0.01:
                    needs_update = True

            return {
                'date_now': oil_date_now,
                'remark': oil_remark,
                'oils': target_oils,
                'alerts': alerts,
                'sys_price': sys_price,
                'sys_date': sys_date,
                'diesel_today': diesel_today,
                'diff_from_sys': diff_from_sys,
                'needs_update': needs_update
            }
    except Exception as e:
        logging.warning(f"Failed to fetch oil prices: {e}")
        return None

def fetch_system_health_and_errors():
    health_items = []
    error_items = []
    
    # 1. Check Container / Service Connectivity
    try:
        s = socket.create_connection(('192.168.1.201', 3306), timeout=2)
        s.close()
        health_items.append("MySQL Master (100): à¸›à¸à¸•à¸´ ðŸŸ¢")
    except Exception:
        error_items.append("âš ï¸ LXC 100 (MySQL) à¹„à¸¡à¹ˆà¸•à¸­à¸šà¸ªà¸™à¸­à¸‡à¸—à¸µà¹ˆà¸žà¸­à¸£à¹Œà¸• 3306")
        
    try:
        s = socket.create_connection(('192.168.1.202', 8080), timeout=2)
        s.close()
        health_items.append("Dart Backend API (101): à¸›à¸à¸•à¸´ ðŸŸ¢")
    except Exception:
        error_items.append("âš ï¸ LXC 101 (Backend API) à¹„à¸¡à¹ˆà¸•à¸­à¸šà¸ªà¸™à¸­à¸‡à¸—à¸µà¹ˆà¸žà¸­à¸£à¹Œà¸• 8080")

    # 2. Check Backend Server Errors via journalctl (LXC 101)
    try:
        cmd = "journalctl -u smartpos-backend -p err --since '24 hours ago' -n 10 --no-pager"
        res = subprocess.run(
            ["ssh", "-o", "StrictHostKeyChecking=no", "root@192.168.1.202", cmd],
            capture_output=True, text=True, timeout=8
        )
        if res.returncode == 0:
            lines = [line.strip() for line in res.stdout.splitlines() if line.strip() and not line.strip().startswith("--")]
            if lines:
                for l in lines[:5]:
                    error_items.append(f"â€¢ ðŸ”´ Backend Log: {l}")
    except Exception as e:
        logging.warning(f"Could not fetch backend error logs: {e}")

    # 3. Check Bug Reports recorded in /opt/smartpos_ai/bug_reports/ in past 24h
    try:
        bug_dir = "/opt/smartpos_ai/bug_reports"
        if os.path.exists(bug_dir):
            now = time.time()
            for fn in sorted(os.listdir(bug_dir)):
                if fn.startswith("incident_") and fn.endswith(".md"):
                    fp = os.path.join(bug_dir, fn)
                    if now - os.path.getmtime(fp) <= 86400:
                        with open(fp, "r", encoding="utf-8") as f:
                            content = f.read()
                        m = re.search(r"## ðŸ“ à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”à¸›à¸±à¸à¸«à¸².*?\n>\s*(.+)", content)
                        c_match = re.search(r"- \*\*System Component:\*\* `(.+?)`", content)
                        comp = c_match.group(1) if c_match else "à¸£à¸°à¸šà¸šà¸—à¸±à¹ˆà¸§à¹„à¸›"
                        desc = m.group(1) if m else fn
                        error_items.append(f"â€¢ ðŸ“ à¸£à¸²à¸¢à¸‡à¸²à¸™à¸›à¸±à¸à¸«à¸² ({comp}): {desc}")
    except Exception as e:
        logging.warning(f"Error reading bug reports: {e}")

    # 4. Check POS Desktop Errors recorded in MySQL activity_log in past 24h
    try:
        import pymysql
        conn = pymysql.connect(
            host='192.168.1.201',
            user='admin',
            password='1234',
            database='sorborikan',
            charset='utf8mb4',
            cursorclass=pymysql.cursors.DictCursor,
            connect_timeout=3
        )
        with conn.cursor() as cur:
            cur.execute("""
                SELECT details, createdAt 
                FROM activity_log 
                WHERE action = 'APP_ERROR' 
                  AND createdAt >= NOW() - INTERVAL 1 DAY 
                ORDER BY createdAt DESC 
                LIMIT 5;
            """)
            pos_errors = cur.fetchall()
            for pe in pos_errors:
                dt = str(pe.get('createdAt', ''))[:16]
                det = pe.get('details', '')
                if len(det) > 150:
                    det = det[:150] + "..."
                error_items.append(f"â€¢ ðŸ”´ POS à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™ ({dt}): {det}")
        conn.close()
    except Exception as e:
        logging.warning(f"Could not query activity_log for POS errors: {e}")

    # 5. Check Disk Space across infrastructure (< 30% free space threshold)
    try:
        disk_nodes = [
            ("Proxmox Host", ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", "ConnectTimeout=3", "root@192.168.1.200", "df -P /"]),
            ("LXC 100 (MySQL)", ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", "ConnectTimeout=3", "root@192.168.1.201", "df -P /"]),
            ("LXC 101 (Backend)", ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", "ConnectTimeout=3", "root@192.168.1.202", "df -P /"]),
            ("LXC 104 (AI)", ["df", "-P", "/"]),
        ]
        disk_low = False
        for dname, dcmd in disk_nodes:
            dres = subprocess.run(dcmd, capture_output=True, text=True, timeout=5)
            if dres.returncode == 0:
                dlines = dres.stdout.strip().splitlines()
                if len(dlines) >= 2:
                    dparts = dlines[1].split()
                    davail_gb = int(dparts[3]) / (1024 * 1024)
                    duse_pct = int(dparts[4].replace('%', ''))
                    dfree_pct = 100 - duse_pct
                    if dfree_pct < 30:
                        disk_low = True
                        error_items.append(f"â€¢ ðŸ’½ à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆ {dname} à¹€à¸«à¸¥à¸·à¸­ {davail_gb:.1f} GB (à¸§à¹ˆà¸²à¸‡ {dfree_pct}% ðŸ”´ à¸•à¹ˆà¸³à¸à¸§à¹ˆà¸²à¹€à¸à¸“à¸‘à¹Œ 30%)")
        if not disk_low:
            health_items.append("à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸®à¸²à¸£à¹Œà¸”à¸”à¸´à¸ªà¸à¹Œà¸—à¸¸à¸à¹‚à¸«à¸™à¸”: à¸§à¹ˆà¸²à¸‡ > 30% à¸›à¸à¸•à¸´ ðŸŸ¢")
    except Exception as e:
        logging.warning(f"Could not check disk space: {e}")

    return health_items, error_items

def build_morning_message(weather_data, news_summary, oil_data=None, health_data=None, error_data=None):
    if not weather_data or 'daily' not in weather_data:
        return None
    
    daily = weather_data['daily']
    w_code = daily['weathercode'][0]
    t_max = daily['temperature_2m_max'][0]
    t_min = daily['temperature_2m_min'][0]
    rain_prob = daily['precipitation_probability_max'][0]
    rain_sum = daily['precipitation_sum'][0]
    wind = daily['windspeed_10m_max'][0]

    weather_desc, advice = WMO_CODE_MAP.get(w_code, ("ðŸŒ¤ï¸ à¸ªà¸ à¸²à¸žà¸­à¸²à¸à¸²à¸¨à¸—à¸±à¹ˆà¸§à¹„à¸›", "à¸‚à¸±à¸šà¸‚à¸µà¹ˆà¹à¸¥à¸°à¸—à¸³à¸‡à¸²à¸™à¸”à¹‰à¸§à¸¢à¸„à¸§à¸²à¸¡à¸£à¸°à¸¡à¸±à¸”à¸£à¸°à¸§à¸±à¸‡à¸™à¸°à¸„à¸°"))
    today_str = datetime.now().strftime("%d/%m/%Y")

    msg = "ðŸŒ… <b>à¸­à¸£à¸¸à¸“à¸ªà¸§à¸±à¸ªà¸”à¸´à¹Œà¸¢à¸²à¸¡à¹€à¸Šà¹‰à¸² 05:00 à¸™. à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´ & à¸—à¸µà¸¡à¸‡à¸²à¸™ à¸ª.à¸šà¸£à¸´à¸à¸²à¸£ à¸—à¹ˆà¸²à¸‚à¹‰à¸²à¸¡</b> âœ¨\n"
    msg += f"ðŸ“… <i>à¸£à¸²à¸¢à¸‡à¸²à¸™à¸›à¸£à¸°à¸ˆà¸³à¸§à¸±à¸™: {today_str} (à¹‚à¸”à¸¢ à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ à¹€à¸¥à¸‚à¸²à¸„à¸™à¹€à¸à¹ˆà¸‡)</i>\n"
    msg += "â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
    msg += f"ðŸŒ¤ï¸ <b>à¸ªà¸ à¸²à¸žà¸­à¸²à¸à¸²à¸¨à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™:</b> {weather_desc}\n"
    msg += f"ðŸŒ¡ï¸ <b>à¸­à¸¸à¸“à¸«à¸ à¸¹à¸¡à¸´:</b> {t_min:.1f}Â°C â€“ {t_max:.1f}Â°C\n"
    msg += f"ðŸŒ§ï¸ <b>à¹‚à¸­à¸à¸²à¸ªà¹€à¸à¸´à¸”à¸à¸™:</b> <b>{rain_prob}%</b> (à¸™à¹‰à¸³à¸à¸™ ~{rain_sum:.1f} à¸¡à¸¡.)\n"
    msg += f"ðŸ’¨ <b>à¸„à¸§à¸²à¸¡à¹€à¸£à¹‡à¸§à¸¥à¸¡à¸ªà¸¹à¸‡à¸ªà¸¸à¸”:</b> {wind:.1f} à¸à¸¡./à¸Šà¸¡.\n\n"

    # Fuel Prices (à¸£à¸²à¸„à¸²à¸™à¹‰à¸³à¸¡à¸±à¸™à¸‚à¸²à¸¢à¸›à¸¥à¸µà¸ & à¸•à¹‰à¸™à¸—à¸¸à¸™à¸£à¹‰à¸²à¸™)
    if oil_data and oil_data.get('oils'):
        msg += "â›½ <b>à¸£à¸²à¸„à¸²à¸™à¹‰à¸³à¸¡à¸±à¸™à¸‚à¸²à¸¢à¸›à¸¥à¸µà¸à¸§à¸±à¸™à¸™à¸µà¹‰ (à¸šà¸²à¸‡à¸ˆà¸²à¸):</b>\n"
        for o in oil_data['oils']:
            msg += f"  â€¢ {o['icon']} <b>{o['name']}:</b> <code>à¸¿{o['price']:.2f}</code> à¸š./à¸¥à¸´à¸•à¸£{o['diff_str']}\n"
        
        if oil_data.get('needs_update'):
            diff_val = oil_data.get('diff_from_sys', 0.0)
            diff_sign = f"+{diff_val:.2f}" if diff_val > 0 else f"{diff_val:.2f}"
            icon_diff = "ðŸ”º" if diff_val > 0 else "ðŸ”»"
            msg += (
                f"\n  âš ï¸ <b>[à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸•à¹‰à¸™à¸—à¸¸à¸™à¸™à¹‰à¸³à¸¡à¸±à¸™à¸”à¸µà¹€à¸‹à¸¥à¸‚à¸­à¸‡à¸£à¹‰à¸²à¸™]:</b>\n"
                f"  â€¢ à¸£à¸²à¸„à¸²à¹ƒà¸™à¸£à¸°à¸šà¸šà¸£à¹‰à¸²à¸™à¸›à¸±à¸ˆà¸ˆà¸¸à¸šà¸±à¸™: <code>à¸¿{oil_data.get('sys_price', 0.0):.2f}</code> à¸š./à¸¥à¸´à¸•à¸£\n"
                f"  â€¢ à¸£à¸²à¸„à¸²à¸ˆà¸£à¸´à¸‡à¸§à¸±à¸™à¸™à¸µà¹‰ (à¹„à¸®à¸”à¸µà¹€à¸‹à¸¥ S): <b>à¸¿{oil_data.get('diesel_today', 0.0):.2f}</b> à¸š./à¸¥à¸´à¸•à¸£ ({icon_diff} {diff_sign} à¸š.)\n"
                f"  ðŸ’¡ <i>à¸žà¸µà¹ˆà¸•à¸´à¸•à¹‰à¸­à¸‡à¸à¸²à¸£à¹ƒà¸«à¹‰à¸­à¸±à¸›à¹€à¸”à¸•à¸£à¸²à¸„à¸²à¸•à¹‰à¸™à¸—à¸¸à¸™à¹ƒà¸™à¸£à¸°à¸šà¸šà¹€à¸žà¸·à¹ˆà¸­à¹ƒà¸Šà¹‰à¸„à¸³à¸™à¸§à¸“à¸‡à¸²à¸™à¸ˆà¸±à¸”à¸ªà¹ˆà¸‡ POS à¹€à¸¥à¸¢à¹„à¸«à¸¡à¸„à¸°? (à¸à¸”à¸›à¸¸à¹ˆà¸¡à¸”à¹‰à¸²à¸™à¸¥à¹ˆà¸²à¸‡à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸„à¹ˆà¸°)</i>\n"
            )
        elif oil_data.get('diesel_today'):
            msg += f"  â€¢ â„¹ï¸ à¸•à¹‰à¸™à¸—à¸¸à¸™à¸™à¹‰à¸³à¸¡à¸±à¸™à¹ƒà¸™à¸£à¸°à¸šà¸šà¸£à¹‰à¸²à¸™: <code>à¸¿{oil_data.get('sys_price', 0.0):.2f}</code> à¸š./à¸¥à¸´à¸•à¸£ (à¸•à¸£à¸‡à¸à¸±à¸šà¸£à¸²à¸„à¸²à¸ˆà¸£à¸´à¸‡ âœ…)\n"

        if oil_data.get('alerts'):
            msg += "\n  ðŸ”” <b>à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸›à¸£à¸±à¸šà¸£à¸²à¸„à¸²à¸§à¸±à¸™à¸žà¸£à¸¸à¹ˆà¸‡à¸™à¸µà¹‰:</b>\n"
            for a in oil_data['alerts']:
                msg += f"    {a}\n"
            msg += "    ðŸ’¡ <i>à¹à¸™à¸°à¸™à¸³à¸„à¸™à¸‚à¸±à¸šà¸£à¸–à¹à¸§à¸°à¹€à¸•à¸´à¸¡à¸™à¹‰à¸³à¸¡à¸±à¸™à¹ƒà¸«à¹‰à¹€à¸•à¹‡à¸¡à¸–à¸±à¸‡à¹€à¸¢à¹‡à¸™à¸™à¸µà¹‰à¸à¹ˆà¸­à¸™à¸£à¸²à¸„à¸²à¸›à¸£à¸±à¸šà¸‚à¸¶à¹‰à¸™à¸™à¸°à¸„à¸°!</i>\n"
        msg += "\n"

    # Executive Advice
    msg += "ðŸ‘©â€ðŸ’¼ <b>à¸„à¸³à¹à¸™à¸°à¸™à¸³à¸ˆà¸²à¸à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ:</b>\n"
    if rain_prob >= 70:
        msg += "  â€¢ âš ï¸ à¸§à¸±à¸™à¸™à¸µà¹‰à¹‚à¸­à¸à¸²à¸ªà¸à¸™à¸•à¸à¸ªà¸¹à¸‡à¸¡à¸²à¸à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´ à¸£à¸šà¸à¸§à¸™à¸„à¸™à¸‚à¸±à¸šà¸£à¸–à¸—à¸¸à¸à¸„à¸±à¸™ **à¸•à¸£à¸§à¸ˆà¹€à¸Šà¹‡à¸„à¹à¸¥à¸°à¸¡à¸±à¸”à¸œà¹‰à¸²à¹ƒà¸šà¸„à¸¥à¸¸à¸¡à¸›à¸¹à¸™/à¹€à¸«à¸¥à¹‡à¸à¹ƒà¸«à¹‰à¹à¸™à¹ˆà¸™à¸«à¸™à¸² 100%** à¸à¹ˆà¸­à¸™à¸­à¸­à¸à¹€à¸”à¸´à¸™à¸—à¸²à¸‡à¸™à¸°à¸„à¸°\n"
        msg += "  â€¢ ðŸ§± à¸ªà¸³à¸«à¸£à¸±à¸šà¸¥à¸¹à¸à¸„à¹‰à¸²à¸—à¸µà¹ˆà¸ªà¸±à¹ˆà¸‡à¸›à¸¹à¸™à¹„à¸›à¹€à¸—à¸žà¸·à¹‰à¸™à¸à¸¥à¸²à¸‡à¹à¸ˆà¹‰à¸‡ à¹à¸ˆà¹‰à¸‡à¸¥à¸¹à¸à¸„à¹‰à¸²à¹€à¸•à¸£à¸µà¸¢à¸¡à¸œà¹‰à¸²à¹ƒà¸šà¸„à¸¥à¸¸à¸¡à¸à¸±à¸™à¸™à¹‰à¸³à¸à¸™à¹€à¸‹à¸²à¸°à¸«à¸™à¹‰à¸²à¸›à¸¹à¸™à¸”à¹‰à¸§à¸¢à¸™à¸°à¸„à¸°\n"
    elif rain_prob >= 40:
        msg += "  â€¢ ðŸŒ¦ï¸ à¸§à¸±à¸™à¸™à¸µà¹‰à¸¡à¸µà¹‚à¸­à¸à¸²à¸ªà¹€à¸ˆà¸­à¸à¸™à¸šà¸²à¸‡à¸Šà¹ˆà¸§à¸‡ à¹€à¸•à¸£à¸µà¸¢à¸¡à¸œà¹‰à¸²à¹ƒà¸šà¸ªà¸³à¸£à¸­à¸‡à¹„à¸§à¹‰à¸šà¸™à¸£à¸–à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡à¸”à¹‰à¸§à¸¢à¸™à¸°à¸„à¸°\n"
        msg += "  â€¢ ðŸ§± à¸‡à¸²à¸™à¹€à¸—à¸„à¸­à¸™à¸à¸£à¸µà¸•à¸¢à¸±à¸‡à¸—à¸³à¹„à¸”à¹‰à¸›à¸à¸•à¸´ à¹à¸•à¹ˆà¸„à¸­à¸¢à¸ªà¸±à¸‡à¹€à¸à¸•à¸à¸¥à¸¸à¹ˆà¸¡à¹€à¸¡à¸†à¸à¸™à¹€à¸›à¹‡à¸™à¸£à¸°à¸¢à¸°à¸„à¹ˆà¸°\n"
    else:
        msg += "  â€¢ â˜€ï¸ à¸§à¸±à¸™à¸™à¸µà¹‰à¸—à¹‰à¸­à¸‡à¸Ÿà¹‰à¸²à¹à¸ˆà¹ˆà¸¡à¹ƒà¸ª à¹€à¸”à¸´à¸™à¸—à¸²à¸‡à¸ªà¸°à¸”à¸§à¸ à¸„à¸´à¸§à¸ªà¹ˆà¸‡à¸‚à¸­à¸‡à¹à¸¥à¸°à¸‡à¸²à¸™à¹€à¸—à¸žà¸·à¹‰à¸™à¸¥à¸¸à¸¢à¹„à¸”à¹‰à¹€à¸•à¹‡à¸¡à¸—à¸µà¹ˆà¹€à¸¥à¸¢à¸„à¹ˆà¸°!\n"

    # Global Economic News
    if news_summary:
        msg += "\nðŸŒ <b>à¸ªà¸£à¸¸à¸›à¸‚à¹ˆà¸²à¸§à¹€à¸¨à¸£à¸©à¸à¸à¸´à¸ˆà¹‚à¸¥à¸ & à¸à¸²à¸£à¹€à¸‡à¸´à¸™à¸ªà¸³à¸„à¸±à¸à¸¢à¸²à¸¡à¹€à¸Šà¹‰à¸²:</b>\n"
        msg += f"{news_summary}\n"

    # System Health & Error Digest
    if error_data and len(error_data) > 0:
        err_text = "\n".join(error_data)
        msg += (
            f"\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
            f"ðŸ› ï¸ <b>à¸ªà¸£à¸¸à¸›à¸ªà¸¸à¸‚à¸ à¸²à¸žà¸£à¸°à¸šà¸š & Error à¸šà¸±à¸™à¸—à¸¶à¸à¸£à¸­à¸š 24 à¸Šà¸¡.:</b>\n"
            f"â€¢ à¸žà¸šà¸£à¸²à¸¢à¸à¸²à¸£à¸—à¸µà¹ˆà¸šà¸±à¸™à¸—à¸¶à¸à¹„à¸§à¹‰ {len(error_data)} à¸£à¸²à¸¢à¸à¸²à¸£:\n"
            f"{err_text}\n\n"
            f"ðŸ’¡ <i>à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸£à¸§à¸šà¸£à¸§à¸¡à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹„à¸§à¹‰à¹ƒà¸«à¹‰à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸° à¸ªà¸²à¸¢à¹† à¸žà¸µà¹ˆà¸•à¸´à¸ªà¸°à¸”à¸§à¸à¹€à¸¡à¸·à¹ˆà¸­à¹„à¸«à¸£à¹ˆà¹€à¸žà¸µà¸¢à¸‡à¹à¸„à¹ˆà¸šà¸­à¸ Antigravity à¸§à¹ˆà¸² 'à¹€à¸Šà¹‡à¸„à¸à¸²à¸£à¸šà¹‰à¸²à¸™à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸«à¸™à¹ˆà¸­à¸¢' à¹€à¸”à¸µà¹‹à¸¢à¸§ Antigravity à¸ˆà¸±à¸”à¸à¸²à¸£à¹à¸à¹‰à¹ƒà¸«à¹‰à¸„à¹ˆà¸°! ðŸ˜ŠðŸ› ï¸</i>\n"
        )
    else:
        msg += (
            "\nâ”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
            "ðŸ›¡ï¸ <b>à¸ªà¸¸à¸‚à¸ à¸²à¸žà¸£à¸°à¸šà¸šà¹„à¸­à¸—à¸µà¸£à¸­à¸š 24 à¸Šà¸¡.:</b>\n"
            "â€¢ âœ… à¹€à¸‹à¸´à¸£à¹Œà¸Ÿà¹€à¸§à¸­à¸£à¹Œà¹à¸¥à¸°à¸£à¸°à¸šà¸šà¸£à¹‰à¸²à¸™à¸—à¸³à¸‡à¸²à¸™à¸£à¸²à¸šà¸£à¸·à¹ˆà¸™ 100% (MySQL Master, Backend API à¸›à¸à¸•à¸´ à¹„à¸¡à¹ˆà¸žà¸š Error à¸šà¸±à¸™à¸—à¸¶à¸à¸„à¹ˆà¸°)\n"
        )

    msg += "\n<i>à¸‚à¸­à¹ƒà¸«à¹‰à¸§à¸±à¸™à¸™à¸µà¹‰à¹€à¸›à¹‡à¸™à¸§à¸±à¸™à¸—à¸µà¹ˆà¸¢à¸­à¸”à¸‚à¸²à¸¢à¸›à¸±à¸‡à¹† à¸‚à¸™à¸ªà¹ˆà¸‡à¸£à¸²à¸šà¸£à¸·à¹ˆà¸™ à¹à¸¥à¸°à¹€à¸®à¸‡à¹† à¸›à¸¥à¸­à¸”à¸ à¸±à¸¢à¸—à¸¸à¸à¸„à¸™à¸™à¸°à¸„à¸°! ðŸ˜ŠðŸ’–ðŸš›ðŸ’¨</i>"
    return msg

def send_morning_alert(dry_run: bool = False):
    weather_data = get_weather_forecast()
    news_summary = fetch_and_summarize_world_news()
    oil_data = fetch_oil_prices()
    health_data, error_data = fetch_system_health_and_errors()
    msg = build_morning_message(weather_data, news_summary, oil_data, health_data, error_data)
    
    if not msg:
        logging.error("Failed to build morning message")
        return

    markup = None
    if oil_data and oil_data.get('needs_update') and oil_data.get('diesel_today'):
        from telebot import types
        today_ymd = datetime.now().strftime("%Y-%m-%d")
        new_p = oil_data['diesel_today']
        markup = types.InlineKeyboardMarkup()
        markup.row(
            types.InlineKeyboardButton(f"âœ… à¸›à¸£à¸±à¸šà¹€à¸›à¹‡à¸™ à¸¿{new_p:.2f}/à¸¥à¸´à¸•à¸£", callback_data=f"fuel_price:update:{new_p:.2f}:{today_ymd}"),
            types.InlineKeyboardButton("âŒ à¹ƒà¸Šà¹‰à¸£à¸²à¸„à¸²à¹€à¸”à¸´à¸¡", callback_data="fuel_price:ignore")
        )

    if dry_run:
        print("\n" + "=" * 50)
        print("--- [MORNING BRIEFING DRY RUN PREVIEW] ---")
        print("=" * 50)
        print(msg)
        if markup:
            print("\n[Inline Keyboard Buttons Attached]:")
            for row in markup.keyboard:
                for b in row:
                    print(f"  [{b.text}] -> callback_data: {b.callback_data}")
        print("=" * 50)
        return
    
    target_chats = []
    
    try:
        with open("/opt/smartpos_ai/subscribers.json", "r") as f:
            subs = json.load(f)
            for s in subs:
                if str(s) not in target_chats:
                    target_chats.append(str(s))
    except Exception:
        pass

    for chat_id in target_chats:
        try:
            bot.send_message(chat_id, msg, reply_markup=markup, parse_mode="HTML")
            logging.info(f"Successfully sent morning weather, oil prices, and global news alert to {chat_id}")
        except Exception as e:
            logging.error(f"Failed to send alert to {chat_id}: {e}")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description="à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ Morning Briefing (Weather + Oil + News)")
    parser.add_argument('--dry-run', action='store_true', help="Print morning briefing message without sending Telegram")
    args = parser.parse_args()
    logging.info("Executing Morning Briefing Dispatch (Weather + Oil Prices + Global Economy News)...")
    send_morning_alert(dry_run=args.dry_run)
