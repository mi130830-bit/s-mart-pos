#!/bin/bash
# Backup Jenny AI Code, Config, Knowledge, and Memory Database (< 15MB)
BACKUP_FILE="/root/jenny_backup_latest.tar.gz"
tar -czf "$BACKUP_FILE" \
    --exclude='venv' \
    --exclude='__pycache__' \
    --exclude='backups' \
    --exclude='*.bak*' \
    /opt/smartpos_ai/ 2>/dev/null
