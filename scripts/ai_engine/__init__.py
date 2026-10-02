# ai_engine/__init__.py
from .prompts import SYSTEM_PROMPT_JENNIE, SYSTEM_PROMPT_ERIC, choose_persona
from .llm_client import (
    JENNIE_MEMORY, get_mem0_context, add_mem0_fact,
    record_chat_turn, get_recent_history_context, get_last_active_topic,
    get_live_system_context, get_live_server_infrastructure_report, format_live_date_answer,
    load_shop_knowledge, save_subscriber,
    call_gemini_api, call_nvidia_nim_api, call_gemini_vision, call_local_ollama,
    is_store_internal_query, get_hybrid_ai_response
)
