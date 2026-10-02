import os
import logging
import pymysql

# Configure Logging
logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')
logger = logging.getLogger("SmartPOS-AI")

# Load Environment Variables from /opt/smartpos_ai/.env
ENV_VARS = {}
if os.path.exists('/opt/smartpos_ai/.env'):
    with open('/opt/smartpos_ai/.env', 'r', encoding='utf-8') as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith('#') and '=' in line:
                k, v = line.split('=', 1)
                ENV_VARS[k.strip()] = v.strip()

BOT_TOKEN = ENV_VARS.get("BOT_TOKEN", "8726567035:AAFuCzKNp0fUkuidpGVaW-kAlXNrPFG8uRQ")
GEMINI_API_KEY = ENV_VARS.get("GEMINI_API_KEY", "")
GEMINI_API_KEY_BACKUP = ENV_VARS.get("GEMINI_API_KEY_BACKUP", "")
GEMINI_API_KEYS = [k for k in [GEMINI_API_KEY, GEMINI_API_KEY_BACKUP] if k]
LOCAL_MODEL = ENV_VARS.get("LOCAL_OLLAMA_MODEL", "qwen2.5:14b")

NVIDIA_NIM_API_KEY = ENV_VARS.get("NVIDIA_NIM_API_KEY", "")
NVIDIA_MODEL = ENV_VARS.get("NVIDIA_MODEL", "meta/llama-3.2-11b-vision-instruct")

DB_CONFIG = {
    'host': ENV_VARS.get("DB_HOST", "192.168.1.201"),
    'user': ENV_VARS.get("DB_USER", "admin"),
    'password': ENV_VARS.get("DB_PASS", "1234"),
    'database': ENV_VARS.get("DB_NAME", "sorborikan"),
    'charset': 'utf8mb4',
    'cursorclass': pymysql.cursors.DictCursor
}

OLLAMA_URL = "http://127.0.0.1:11434/api/generate"
SUBSCRIBERS_FILE = "/opt/smartpos_ai/subscribers.json"
KNOWLEDGE_FILE = "/opt/smartpos_ai/shop_knowledge.json"
PAINT_DRAFTS_FILE = "/opt/smartpos_ai/paint_drafts.json"

def get_db_connection():
    try:
        return pymysql.connect(**DB_CONFIG)
    except Exception as e:
        logger.error(f"Database connection error: {e}")
        return None

def load_shop_knowledge():
    if os.path.exists(KNOWLEDGE_FILE):
        try:
            with open(KNOWLEDGE_FILE, 'r', encoding='utf-8') as f:
                return json.load(f)
        except Exception as e:
            logger.error(f"Error loading knowledge file: {e}")
    return {}

def save_subscriber(chat_id):
    try:
        subs = []
        if os.path.exists(SUBSCRIBERS_FILE):
            with open(SUBSCRIBERS_FILE, 'r') as f:
                subs = json.load(f)
        if str(chat_id) not in [str(s) for s in subs]:
            subs.append(str(chat_id))
            with open(SUBSCRIBERS_FILE, 'w') as f:
                json.dump(subs, f)
            logger.info(f"Saved new subscriber: {chat_id}")
    except Exception as e:
        logger.error(f"Error saving subscriber: {e}")

