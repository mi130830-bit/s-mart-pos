"""Authentication, password hashing, and signed session cookies."""
from __future__ import annotations

import hashlib
import hmac
import secrets
from typing import Any

from fastapi import Request
from itsdangerous import BadSignature, SignatureExpired, URLSafeTimedSerializer

from .config import settings

_SERIALIZER = URLSafeTimedSerializer(settings.secret_key, salt="sorborikan-docs-session")
SESSION_COOKIE_NAME = "sbr_docs_session"
SESSION_MAX_AGE_SECONDS = 60 * 60 * 24 * 14  # 14 days


def hash_password(password: str) -> str:
    salt = secrets.token_hex(16)
    dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt.encode("utf-8"), 120_000)
    return f"pbkdf2_sha256${salt}${dk.hex()}"


def verify_password(password: str, stored_hash: str) -> bool:
    try:
        scheme, salt, hex_digest = stored_hash.split("$", 2)
        if scheme != "pbkdf2_sha256":
            return False
        dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt.encode("utf-8"), 120_000)
        return hmac.compare_digest(dk.hex(), hex_digest)
    except Exception:
        return False


def create_session_token(user_id: int, role: str) -> str:
    return _SERIALIZER.dumps({"uid": user_id, "role": role})


def parse_session_token(token: str | None) -> dict[str, Any] | None:
    if not token:
        return None
    try:
        data = _SERIALIZER.loads(token, max_age=SESSION_MAX_AGE_SECONDS)
        if isinstance(data, dict) and "uid" in data:
            return data
    except (BadSignature, SignatureExpired):
        return None
    return None


def get_session_user_id(request: Request) -> int | None:
    token = request.cookies.get(SESSION_COOKIE_NAME)
    data = parse_session_token(token)
    return int(data["uid"]) if data else None
