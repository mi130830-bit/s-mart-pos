set -eu
umask 077
save=/opt/pos_backups/20261009_chat_push
mkdir -p "$save"
test ! -e "$save/backend_before.tar.gz"
tar -czf "$save/backend_before.tar.gz" -C /opt pos_backend
cp /etc/systemd/system/smartpos-backend.service "$save/"
sha256sum "$save/backend_before.tar.gz"
mkdir /opt/pos_chat_stage_20261009
tar -xzf "$save/backend_before.tar.gz" -C /opt/pos_chat_stage_20261009 --strip-components=1
