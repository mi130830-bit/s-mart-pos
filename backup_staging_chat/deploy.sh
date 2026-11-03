set -eu
live=/opt/pos_backend
stage=/opt/pos_chat_stage_20261009
python3 - <<'PY'
import tarfile,pathlib
root=pathlib.Path('/opt/pos_backend')
with tarfile.open('/opt/pos_backups/20261009_chat_push/backend_before.tar.gz') as archive:
 for name in ['.env','bin/server_bin','lib/controllers/chat_controller.dart','lib/controllers/employee_controller.dart']:
  if (root/name).read_bytes()!=archive.extractfile('pos_backend/'+name).read(): raise RuntimeError('Production file changed since backup: '+name)
print('Preflight passed')
PY
rollback() {
  systemctl stop smartpos-backend
  python3 - <<'PY'
import tarfile,pathlib
root=pathlib.Path('/opt/pos_backend')
with tarfile.open('/opt/pos_backups/20261009_chat_push/backend_before.tar.gz') as archive:
 for name in ['.env','bin/server_bin','lib/controllers/chat_controller.dart','lib/controllers/employee_controller.dart']:
  (root/name).write_bytes(archive.extractfile('pos_backend/'+name).read())
PY
  chmod +x "$live/bin/server_bin"
  systemctl start smartpos-backend
}
systemctl stop smartpos-backend
trap rollback ERR
cp "$stage/lib/controllers/chat_controller.dart" "$live/lib/controllers/chat_controller.dart"
cp "$stage/lib/controllers/employee_controller.dart" "$live/lib/controllers/employee_controller.dart"
cp "$stage/lib/services/chat_push_service.dart" "$live/lib/services/chat_push_service.dart"
cp "$stage/.env" "$live/.env"
chmod 600 "$live/.env"
cp "$stage/bin/server_bin_new" "$live/bin/server_bin"
chmod +x "$live/bin/server_bin"
systemctl start smartpos-backend
healthy=0
for i in $(seq 1 20); do
 if curl -fsS http://127.0.0.1:8080/health >/dev/null 2>&1; then healthy=1; break; fi
 sleep 1
done
test "$healthy" = 1
systemctl is-active --quiet smartpos-backend
trap - ERR
sha256sum "$live/bin/server_bin"
systemctl show smartpos-backend -p ActiveState -p SubState -p MainPID -p ActiveEnterTimestamp
