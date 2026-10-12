import sys

bot_path = '/opt/smartpos_ai/telegram_ai_bot.py'
with open(bot_path, 'r', encoding='utf-8') as f:
    code = f.read()

# Increase timeout to 25s
code = code.replace('urllib.request.urlopen(req, timeout=12)', 'urllib.request.urlopen(req, timeout=25)')

# Set hierarchy: Flash 3.7 -> Flash 3.5 -> Pro 3.1 -> Flash latest -> Pro latest
old_h = """GEMINI_MODELS_HIERARCHY = [
    "models/gemini-3.7-flash",
    "models/gemini-3.1-pro-preview",
    "models/gemini-3.5-flash",
    "models/gemini-flash-latest",
    "models/gemini-pro-latest"
]"""

new_h = """GEMINI_MODELS_HIERARCHY = [
    "models/gemini-3.7-flash",
    "models/gemini-3.5-flash",
    "models/gemini-3.1-pro-preview",
    "models/gemini-flash-latest",
    "models/gemini-pro-latest"
]"""

if old_h in code:
    code = code.replace(old_h, new_h)

with open(bot_path, 'w', encoding='utf-8') as f:
    f.write(code)

print("Updated telegram_ai_bot.py with Flash 3.7 Primary (25s timeout)!")

