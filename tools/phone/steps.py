# Runs steps of build.yml by their names, so that the test app is made exactly like the real one.
import subprocess, sys, yaml
steps = {s.get('name'): s for s in yaml.safe_load(open('.github/workflows/build.yml'))['jobs']['build']['steps']}
for n in sys.argv[1:]:
    print('==', n, flush=True); subprocess.run(['bash', '-e', '-c', steps[n]['run']], check=True)
