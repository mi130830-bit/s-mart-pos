set -eu
save=/opt/pos_backups/20261009_chat_push/revision1_before_async.tar.gz
umask 077
test ! -e "$save"
tar -czf "$save" -C /opt/pos_backend bin/server_bin lib/db_config.dart lib/controllers/chat_controller.dart
rollback() { systemctl stop smartpos-backend; tar -xzf "$save" -C /opt/pos_backend; systemctl start smartpos-backend; }
systemctl stop smartpos-backend
trap rollback ERR
cp /opt/pos_chat_stage_20261009/lib/db_config.dart /opt/pos_backend/lib/db_config.dart
cp /opt/pos_chat_stage_20261009/lib/controllers/chat_controller.dart /opt/pos_backend/lib/controllers/chat_controller.dart
cp /opt/pos_chat_stage_20261009/bin/server_bin_new /opt/pos_backend/bin/server_bin
systemctl start smartpos-backend
healthy=0
for i in $(seq 1 20); do
 if curl -fsS http://127.0.0.1:8080/health >/dev/null 2>&1; then healthy=1; break; fi
 sleep 1
done
test "$healthy" = 1
trap - ERR
systemctl is-active smartpos-backend
sha256sum /opt/pos_backend/bin/server_bin
