import base64
from functools import partial
import json
import math
import os
from pathlib import Path
import runpy
import sys
import time
from urllib.request import urlopen

from c05 import pi_health


def host_sample():
    temp, volts, flags = pi_health.sample()
    try:
        timestamp, value, status = json.loads(Path(os.environ['C05_HOST_HEALTH_FILE']).read_text())
        if not 0 <= time.time() - timestamp <= 8:
            return temp, volts, flags
        if value and math.isfinite(number := float(value)) and number > 0:
            volts = number
        return temp, volts, pi_health.throttle_flags(status) or flags
    except (OSError, TypeError, ValueError):
        return temp, volts, flags


pi_health.HealthDisplay = partial(pi_health.HealthDisplay, sampler=host_sample)
kind, mode, first, second = sys.argv[1:]
diagnostic = first + second
if kind == 'true':
    from c05.health_panel import HealthPanel
    panel = HealthPanel(0)
    try:
        panel.health = time.monotonic(), host_sample()
        port = panel.server.server_address[1]
        with urlopen(f'http://127.0.0.1:{port}/status.json', timeout=2) as response:
            status = json.load(response)
        print(json.dumps(status['health']))
        if status['health']['input_v'] is None or status['health']['flags'] is None:
            raise SystemExit('Host power data unavailable.')
    finally:
        panel.close()
elif diagnostic:
    exec(compile(__import__('gzip').decompress(base64.b64decode(diagnostic)), '<V3 preview>', 'exec'),
         {'__name__': '__main__', 'launch_mode': mode})
else:
    sys.argv[:] = ['operator_run.py', mode]
    runpy.run_path('operator_run.py', run_name='__main__')
