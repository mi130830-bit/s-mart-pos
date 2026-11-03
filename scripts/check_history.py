import os
import subprocess

cmd = "history | tail -n 50; ls -lt /root/ /tmp/ | head -n 30"
p = subprocess.run(cmd, shell=True, capture_output=True, text=True)
print(p.stdout)

