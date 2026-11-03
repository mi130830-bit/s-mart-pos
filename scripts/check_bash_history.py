import subprocess

out = subprocess.check_output("cat /root/.bash_history | tail -n 80", shell=True, text=True)
print(out)

