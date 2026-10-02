# core/__init__.py
from .config import (
    ENV_VARS, BOT_TOKEN, GEMINI_API_KEY, GEMINI_API_KEY_BACKUP, GEMINI_API_KEYS,
    LOCAL_MODEL, NVIDIA_NIM_API_KEY, NVIDIA_MODEL, DB_CONFIG,
    OLLAMA_URL, SUBSCRIBERS_FILE, KNOWLEDGE_FILE, PAINT_DRAFTS_FILE,
    logger, get_db_connection, load_shop_knowledge, save_subscriber
)
