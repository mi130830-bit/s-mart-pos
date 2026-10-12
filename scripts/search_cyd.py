with open(r'c:\pos_desktop\scripts\esp32_cyd_terminal\esp32_cyd_terminal.ino', 'r', encoding='utf-8', errors='ignore') as f:
    for i, line in enumerate(f, 1):
        if 'orderCompleted' in line or 'completedDismissed' in line or 'COMPLETED' in line or 'drawIdle' in line or 'drawCompleted' in line or 'lastActivity' in line:
            print(f"{i}: {line.strip()}")

