"""Configuration loader for Standalone Accounting Docs & AI Assistant."""
from __future__ import annotations

import os
from dataclasses import dataclass
from dotenv import load_dotenv

load_dotenv()


@dataclass(frozen=True)
class Settings:
    app_host: str = os.getenv("APP_HOST", "0.0.0.0")
    app_port: int = int(os.getenv("APP_PORT", "8090"))
    secret_key: str = os.getenv("APP_SECRET_KEY", "change-me-in-production-sorborikan")
    public_base_url: str = os.getenv("PUBLIC_BASE_URL", "http://192.168.1.208:8090")

    # MySQL (LXC 100)
    db_host: str = os.getenv("DB_HOST", "192.168.1.201")
    db_port: int = int(os.getenv("DB_PORT", "3306"))
    db_user: str = os.getenv("DB_USER", "docs_app")
    db_password: str = os.getenv("DB_PASSWORD", "")
    docs_db_name: str = os.getenv("DOCS_DB_NAME", "sorborikan_docs")
    pos_company_db: str = os.getenv("POS_COMPANY_DB", "sorborikan_company")
    pos_shop_db: str = os.getenv("POS_SHOP_DB", "sorborikan")

    # Storage paths
    upload_dir: str = os.getenv("UPLOAD_DIR", "/opt/accounting_docs/uploads")
    fonts_dir: str = os.getenv("FONTS_DIR", "/opt/accounting_docs/fonts")
    pos_storage_base_url: str = os.getenv("POS_STORAGE_BASE_URL", "http://192.168.1.202:8080")

    # AI (Gemini Vision + fallback)
    gemini_api_key: str = os.getenv("GEMINI_API_KEY", "")
    gemini_api_key_backup: str = os.getenv("GEMINI_API_KEY_BACKUP", "")
    gemini_model: str = os.getenv("GEMINI_MODEL", "gemini-2.5-flash")

    # Standalone Telegram Bot
    telegram_bot_token: str = os.getenv("TELEGRAM_BOT_TOKEN", "")


settings = Settings()
