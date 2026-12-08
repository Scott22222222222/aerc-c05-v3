"""Restore the registered idle hardware services following a container restart."""
import json
from pathlib import Path
import re
import subprocess
import time


inside = r"""
import json
import os
from pathlib import Path
import subprocess
import sys
import time

project = Path('/root/C05-V6-fast-prepared-20261206')
os.chdir(project)
sys.path.insert(0, str(project))
import c05_services
from c05_start import DEVICE_NODES, process_hints

profile = project/'mission/config/v6_preview_profile.json'
registry = c05_services.ServiceRegistry(project, profile)
devices = {'chassis': {'\u5e95\u76e4', '\u8eca\u8eab TF'}, 'camera': {'\u76f8\u6a5f'}, 'ir': {'IR'}, 'guard': {'Guard'}}
def read_graph():
    return subprocess.run(['ros2','node','list','--no-daemon','--spin-time','1.0'],
                          capture_output=True, text=True, timeout=12, check=True)

graph = read_graph()
node_names = {row.strip().rsplit('/',1)[-1] for row in graph.stdout.splitlines()}
def restored_guard(nodes):
    entries = [s.strip() for s in nodes.splitlines() if s.strip().rsplit('/', 1)[-1] == 'c05_v5_robot_guard']
    if entries != ['/c05_v5_robot_guard']:
        raise SystemExit('Guard node discovery mismatch: '+repr(entries))
    matches = []
    expected = ['-B', '-m', 'mission.v5_robot_guard', '--profile', str(profile)]
    for proc in Path('/proc').glob('[0-9]*'):
        try:
            args = [os.fsdecode(v) for v in (proc/'cmdline').read_bytes().split(b'\0') if v]
            if 'mission.v5_robot_guard' not in args:
                continue
            if (args[1:] != expected or (proc/'cwd').resolve(strict=True) != project
                    or (proc/'exe').resolve(strict=True) != Path('/usr/bin/python3.10')
                    or os.readlink(proc/'fd/1') not in ('/tmp/c05-yellow-continuous-guard.log',
                                                       '/tmp/c05-v3-full-stock-recovery.log')):
                raise SystemExit('Guard process mismatch: '+str((proc.name,args[1:],
                                os.readlink(proc/'cwd'),os.readlink(proc/'exe'),os.readlink(proc/'fd/1'))))
            pid = int(proc.name)
            identity = c05_services.process_identity(pid)
            if not identity:
                return None
            matches.append((pid,identity))
        except (FileNotFoundError, ProcessLookupError):
            continue
    if len(matches) != 1:
        raise SystemExit('Expected one restored Guard process; found '+str(len(matches)))
    return matches[0]

reused = None
hints, controllers = process_hints()
state = registry.status()
if controllers or state['preview']['running']:
    raise SystemExit('Another C05 task is active; abandoned recovery.')
missing = []
for component, labels in devices.items():
    if state[component]['running']:
        if state[component].get('profile') != str(profile):
            raise SystemExit('Registered service profile differs; left untouched.')
        continue
    if any(DEVICE_NODES[label] & node_names or label in hints for label in labels):
        if component == 'guard':
            for attempt in range(3):
                if any(line.strip().rsplit('/',1)[-1]=='c05_v5_robot_guard'
                       for line in graph.stdout.splitlines()):
                    break
                print('Waiting for Guard ROS discovery',attempt+1,flush=True)
                graph=read_graph()
            reused = restored_guard(graph.stdout)
            if reused:
                print('C05_REUSING_RESTORED_STOCK_GUARD', reused[0], flush=True)
                continue
        raise SystemExit('Unowned ROS device exists: '+component)
    missing.append(component)
print(json.dumps(dict(existing=sorted(node_names), restore=missing), ensure_ascii=True),flush=True)
registry.start(missing)
from c05_services import confirm_motors_off
confirm_motors_off(timeout=12)
print('C05_TORQUE_OFF_AND_ODOMETRY_STOPPED', flush=True)
system = registry.status()
if any(not system[name]['running'] for name in devices if not (name == 'guard' and reused)):
    print(json.dumps(system,ensure_ascii=True),flush=True)
    raise SystemExit('A device did not stay running; check its recorded log.')
graph = read_graph()
print('C05_ROS_NODE_LIST', graph.stdout.strip(), flush=True)
if reused and restored_guard(graph.stdout) != reused:
    raise SystemExit('Restored stock Guard changed during recovery.')
"""
processes = subprocess.check_output(['docker', 'top', 'humble', '-eo', 'pid,args'], text=True)
active = re.search(r'operator_run\.py|c05_start\.py|diamond_watch\.py|c05\.live\b|'
                   r'c05-start-v3\.sh|teleop_keyboard|ros2 topic pub .*cmd_vel|'
                   r'yellow-marker-guard/v5_robot_guard\.py', processes)
if active:
    raise SystemExit('Another C05 task is active: ' + active.group() + '. Recovery cancelled.')

shell = ('set -e; source /opt/ros/humble/setup.bash; '
         'source /root/c05_ir_ws/install/setup.bash; '
         'source /root/ros2_ws/AERC_C05_integration_v1.1/.venv/bin/activate; '
         'exec python3 -B -')
subprocess.run(['docker','exec','-i','humble','bash','-c',shell],
               input=inside,text=True,check=True)
