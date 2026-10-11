from ai_engine.live_context import get_live_system_context, get_live_server_infrastructure_report, format_live_date_answer
# ai_engine/llm_client.py
import os
import json
import re
import time
import base64
import urllib.request
from datetime import datetime
from core.config import (
    GEMINI_API_KEY, GEMINI_API_KEY_BACKUP, GEMINI_API_KEYS,
    LOCAL_MODEL, NVIDIA_NIM_API_KEY, NVIDIA_MODEL,
    OLLAMA_URL, SUBSCRIBERS_FILE, KNOWLEDGE_FILE, logger
)
from ai_engine.prompts import SYSTEM_PROMPT_JENNIE, SYSTEM_PROMPT_ERIC
from ai_engine.conversation import record_chat_turn, get_recent_history_context, get_last_active_topic
from ai_engine.privacy import requires_local

# Initialize Mem0 Long-Term Memory for Persistent Context
JENNIE_MEMORY = None
try:
    from mem0 import Memory
    mem_config = {
        "llm": {
            "provider": "ollama",
            "config": {
                "model": LOCAL_MODEL,
                "temperature": 0.1,
                "max_tokens": 1500
            }
        },
        "embedder": {
            "provider": "ollama",
            "config": {
                "model": "nomic-embed-text",
                "embedding_dims": 768
            }
        },
        "vector_store": {
            "provider": "qdrant",
            "config": {
                "path": "/opt/smartpos_ai/memory_db",
                "embedding_model_dims": 768
            }
        }
    }
    JENNIE_MEMORY = Memory.from_config(mem_config)
    logger.info("✅ Mem0 Long-Term Memory initialized successfully")
except Exception as e:
    logger.error(f"⚠️ Mem0 initialization error (non-fatal): {e}")

def get_mem0_context(query, user_id="admin_miti"):
    """Retrieve relevant long-term memory for the user"""
    if not JENNIE_MEMORY or not query:
        return ""
    try:
        results = JENNIE_MEMORY.search(query=query, filters={"user_id": user_id})
        mem_list = results.get('results', []) if isinstance(results, dict) else results
        if not mem_list:
            return ""
        extracted = []
        for m in mem_list[:3]:
            txt = m.get('memory', m) if isinstance(m, dict) else str(m)
            if txt and txt != 'results':
                extracted.append(f"- {txt}")
        if extracted:
            return "\nความจำระยะยาวเกี่ยวกับพี่ติ/ร้าน:\n" + "\n".join(extracted) + "\n"
    except Exception as e:
        logger.warning(f"Mem0 search error: {e}")
    return ""

def add_mem0_fact(fact_text, user_id="admin_miti"):
    """Store explicit fact to Mem0 persistent vector memory"""
    if not JENNIE_MEMORY or not fact_text:
        return False
    try:
        clean_fact = fact_text.strip()
        for prefix in ["จำไว้ว่า", "จำว่า", "บันทึกว่า", "note that", "remember that"]:
            if clean_fact.lower().startswith(prefix):
                clean_fact = clean_fact[len(prefix):].strip()
                break
        if len(clean_fact) < 3:
            return False
        JENNIE_MEMORY.add(messages=[{"role": "user", "content": clean_fact}], user_id=user_id)
        logger.info(f"Added new Mem0 fact for {user_id}: {clean_fact}")
        return True
    except Exception as e:
        logger.error(f"Failed to add Mem0 fact: {e}")
        return False





GEMINI_MODELS_HIERARCHY = [
    "models/gemini-3.8-flash",
    "models/gemini-3.7-flash",
    "models/gemini-3.5-flash",
    "models/gemini-flash-latest",
    "models/gemini-3.1-pro-preview",
    "models/gemini-pro-latest"
]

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

def call_gemini_api(prompt, system_instruction=None, max_output_tokens=2048, is_json=False):
    """Bounded text request; the established vision pipeline stays separate."""
    from ai_engine.sql_cloud import generate_text
    return generate_text(prompt, system_instruction, max(4096, max_output_tokens), is_json)

def call_nvidia_nim_api(prompt, system_instruction=None, max_tokens=2048):
    """Executes prompt via NVIDIA NIM Cloud API (Free 40 req/min, Ultra Fast)"""
    if not NVIDIA_NIM_API_KEY or requires_local(prompt):
        return None
    url = "https://integrate.api.nvidia.com/v1/chat/completions"
    messages = []
    if system_instruction:
        messages.append({"role": "system", "content": system_instruction})
    messages.append({"role": "user", "content": prompt})
    
    payload = {
        "model": NVIDIA_MODEL,
        "messages": messages,
        "max_tokens": max_tokens,
        "temperature": 0.3
    }
    try:
        req = urllib.request.Request(
            url,
            data=json.dumps(payload).encode('utf-8'),
            headers={
                "Authorization": f"Bearer {NVIDIA_NIM_API_KEY}",
                "Content-Type": "application/json"
            }
        )
        with urllib.request.urlopen(req, timeout=25) as resp:
            data = json.loads(resp.read().decode('utf-8'))
            choices = data.get("choices", [])
            if choices:
                ans = choices[0].get("message", {}).get("content", "").strip()
                if ans:
                    logger.info(f"Generated via NVIDIA NIM Cloud ({NVIDIA_MODEL}) successfully")
                    return ans
    except Exception as e:
        logger.warning(f"NVIDIA NIM API error ({NVIDIA_MODEL}): {e}")
    return None

def call_gemini_vision(image_paths, prompt, is_json=True):
    """Executes Multimodal Vision via Gemini Cloud API (Primary: Gemini 3.8 Flash, Fallback: 3.7 / 2.5)"""
    if not GEMINI_API_KEY:
        logger.warning("GEMINI_API_KEY is not set for vision")
        return None
        
    if isinstance(image_paths, str):
        image_paths = [image_paths]
        
    parts = [{"text": prompt}]
    for img_p in image_paths:
        if not os.path.exists(img_p):
            continue
        try:
            with open(img_p, 'rb') as f:
                b64 = base64.b64encode(f.read()).decode('utf-8')
            mime = 'image/png' if img_p.lower().endswith('.png') else 'image/jpeg'
            parts.append({
                "inline_data": {
                    "mime_type": mime,
                    "data": b64
                }
            })
        except Exception as e:
            logger.error(f"Error reading image {img_p}: {e}")
            
    if len(parts) == 1:
        logger.warning("No valid images found to send to Gemini Vision")
        return None
        
    keys = GEMINI_API_KEYS if GEMINI_API_KEYS else ([GEMINI_API_KEY] if GEMINI_API_KEY else [])
    for model_name in GEMINI_MODELS_HIERARCHY:
        for current_key in keys:
            url = f"https://generativelanguage.googleapis.com/v1beta/{model_name}:generateContent?key={current_key}"
            payload = {
                "contents": [{"parts": parts}],
                "generationConfig": {
                    "temperature": 0.1,
                    "maxOutputTokens": 4096,
                }
            }
            if is_json:
                payload["generationConfig"]["response_mime_type"] = "application/json"
                
            for attempt in range(2):
                try:
                    req = urllib.request.Request(
                        url,
                        data=json.dumps(payload).encode('utf-8'),
                        headers={'Content-Type': 'application/json'}
                    )
                    with urllib.request.urlopen(req, timeout=35) as resp:
                        data = json.loads(resp.read().decode('utf-8'))
                        candidates = data.get('candidates', [])
                        if candidates and 'content' in candidates[0]:
                            c_parts = candidates[0]['content'].get('parts', [])
                            if c_parts and 'text' in c_parts[0]:
                                ans = c_parts[0]['text'].strip()
                                logger.info(f"Generated via Gemini Vision ({model_name}) successfully")
                                return ans
                except Exception as e:
                    err_str = str(e)
                    if ('429' in err_str or '503' in err_str) and attempt == 0:
                        logger.warning(f"Gemini Vision {model_name} busy ({err_str}), trying next key or retrying...")
                        time.sleep(1.2)
                        continue
                    logger.warning(f"Gemini vision model {model_name} key failed: {e}")
                    break

    logger.error("All Gemini Vision models failed.")
    return None

def call_local_ollama(prompt, max_tokens=1500):
    """Execute on Local Ollama 7B on LXC 104 CPU with warm keep_alive"""
    payload = {
        "model": LOCAL_MODEL,
        "prompt": prompt,
        "stream": False,
        "keep_alive": "24h",
        "options": {
            "num_ctx": 8192,
            "num_thread": 8,
            "num_predict": max_tokens,
            "temperature": 0.2,
            "top_p": 0.9
        }
    }
    try:
        req = urllib.request.Request(
            OLLAMA_URL,
            data=json.dumps(payload).encode('utf-8'),
            headers={'Content-Type': 'application/json'}
        )
        with urllib.request.urlopen(req, timeout=120) as resp:
            data = json.loads(resp.read().decode('utf-8'))
            return data.get("response", "").strip()
    except Exception as e:
        logger.error(f"Local Ollama error ({LOCAL_MODEL}): {e}")
        return None

def is_store_internal_query(text):
    """Detects if query is related to hardware store operations vs general world knowledge"""
    if not text:
        return False
    clean = text.lower()
    store_terms = [
        "ยอด", "ขาย", "สต็อก", "สต๊อก", "สินค้า", "บิล", "ลูกหนี้", "หนี้", "กำไร", "ต้นทุน", "cogs",
        "ปูน", "ทราย", "หิน", "เหล็ก", "กระเบื้อง", "สี", "ท่อ", "ฝ้า", "อิฐ", "concal", "เทพื้น", "คิว",
        "รถ", "คนขับ", "ทะเบียน", "ส่งของ", "พี่เอ็ม", "พี่เต้ย", "พี่โก่ย", "พี่ติ", "พี่กิ๊ก", "พี่แรม",
        "ซัพพลายเออร์", "po", "ซื้อ", "ใบสั่งซื้อ", "ภาษี", "vat", "ภพ30", "ภ.พ.30", "หัก ณ ที่จ่าย",
        "เงินสด", "ปิดกะ", "ลิ้นชัก", "s-link", "slink", "pos", "แคชเชียร์", "คนงาน", "ลูกจ้าง", "เข้างาน", "สาย",
        "เงิน", "เงินเข้า", "เงินออก", "เงินเข้าร้าน", "กระแสเงินสด", "เงินหมุน", "รายรับ", "รายจ่าย", "รายได้", "สภาพคล่อง", "ปีนี้", "ทั้งปี"
    ]
    return any(k in clean for k in store_terms)

def get_hybrid_ai_response(prompt, system_instruction=SYSTEM_PROMPT_JENNIE, max_tokens=2048, prefer_gemini=False, forced_mode=None):
    """
    Tiered AI Routing:
    - forced_mode == 'LOCAL': Force Local Ollama 100% (qwen2.5)
    - forced_mode == 'GEMINI': Force Google Gemini Cloud (gemini-3.8-flash)
    - forced_mode == 'NVIDIA': Force NVIDIA NIM Free (Llama-3.2)
    - Default (None): Tiered Auto-Routing
    """
    if requires_local(prompt):
        forced_mode = 'LOCAL'
    elif forced_mode is None:
        forced_mode = 'GEMINI'
    # 1. FORCED MODE OVERRIDES (m1 / m2 / m3)
    if forced_mode == 'LOCAL':
        full_prompt = f"{system_instruction}\n\n{prompt}" if system_instruction else prompt
        local_resp = call_local_ollama(full_prompt, max_tokens)
        if local_resp and len(local_resp.strip()) > 0:
            logger.info(f"Generated via [M1 FORCED LOCAL] ({LOCAL_MODEL}) successfully")
            return local_resp.strip()
        logger.warning('Local-only request failed; no cloud fallback')
        return None

    if forced_mode == 'GEMINI':
        if GEMINI_API_KEY:
            gemini_resp = call_gemini_api(prompt, system_instruction, max_tokens)
            if gemini_resp and len(gemini_resp.strip()) > 0:
                logger.info("Generated via [M2 FORCED GEMINI] successfully")
                return gemini_resp.strip()
        logger.warning("M2 Gemini failed, falling back to Local Ollama")
        full_prompt = f"{system_instruction}\n\n{prompt}" if system_instruction else prompt
        local_resp = call_local_ollama(full_prompt, max_tokens)
        if local_resp and len(local_resp.strip()) > 0:
            return local_resp.strip()
        return "⚠️ [M2: Google Gemini ไม่ตอบสนอง และ Local ไม่ทำงานค่ะ]"

    if forced_mode == 'NVIDIA':
        if NVIDIA_NIM_API_KEY:
            nim_resp = call_nvidia_nim_api(prompt, system_instruction, max_tokens)
            if nim_resp and len(nim_resp.strip()) > 0:
                logger.info(f"Generated via [M3 FORCED NVIDIA NIM] ({NVIDIA_MODEL}) successfully")
                return nim_resp.strip()
        logger.warning("M3 NVIDIA NIM failed, falling back to Gemini / Local")
        if GEMINI_API_KEY:
            gemini_resp = call_gemini_api(prompt, system_instruction, max_tokens)
            if gemini_resp and len(gemini_resp.strip()) > 0:
                return gemini_resp.strip()
        full_prompt = f"{system_instruction}\n\n{prompt}" if system_instruction else prompt
        local_resp = call_local_ollama(full_prompt, max_tokens)
        if local_resp and len(local_resp.strip()) > 0:
            return local_resp.strip()
        return "⚠️ [M3: NVIDIA NIM ไม่ตอบสนองค่ะ]"

    # 2. DEFAULT AUTO HYBRID (m0 / Auto Mode)
    if prefer_gemini:
        if NVIDIA_NIM_API_KEY:
            nim_resp = call_nvidia_nim_api(prompt, system_instruction, max_tokens)
            if nim_resp and len(nim_resp.strip()) > 0:
                logger.info(f"Generated via NVIDIA NIM Cloud ({NVIDIA_MODEL}) successfully")
                return nim_resp.strip()
        if GEMINI_API_KEY:
            gemini_resp = call_gemini_api(prompt, system_instruction, max_tokens)
            if gemini_resp and len(gemini_resp.strip()) > 0:
                logger.info("Generated via Gemini Cloud (Out-of-Domain Route) successfully")
                return gemini_resp.strip()

    # Default to Local 7B/14B On-Premise
    full_prompt = f"{system_instruction}\n\n{prompt}" if system_instruction else prompt
    local_resp = call_local_ollama(full_prompt, max_tokens)
    if local_resp and len(local_resp.strip()) > 0:
        logger.info(f"Generated via Primary Local ({LOCAL_MODEL}) successfully")
        return local_resp.strip()

    # Fallback to NVIDIA NIM
    if NVIDIA_NIM_API_KEY:
        nim_resp = call_nvidia_nim_api(prompt, system_instruction, max_tokens)
        if nim_resp and len(nim_resp.strip()) > 0:
            return nim_resp.strip()

    # Final Fallback to Gemini
    return call_gemini_api(prompt, system_instruction, max_tokens)
