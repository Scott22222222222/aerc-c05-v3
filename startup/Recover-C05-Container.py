"""Restore the existing idle ROS container and check the V3 entry."""
import json
import os
from pathlib import Path
import subprocess
import time


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def inspect():
    return json.loads(run('docker', 'inspect', 'humble'))[0]


container = inspect()
state = container['State']
uptime = float(Path('/proc/uptime').read_text().split()[0])
command = [container['Path'], *container['Args']]
print(json.dumps(dict(stage='before', running=state['Running'], status=state['Status'],
                      finished_at=state['FinishedAt'], exit_code=state['ExitCode'],
                      oom_killed=state['OOMKilled'], uptime_s=round(uptime), entry=command)), flush=True)
if not state['Running']:
    executable = os.path.basename(command[0])
    args = command[1:]
    shell_entry = executable in ('bash', 'sh') and not args
    ros_shell_entry = executable == 'ros_entrypoint.sh' and len(args) == 1 and args[0] in (
        'bash', 'sh', '/bin/bash', '/bin/sh')
    idle_entry = (executable in ('sleep', 'tail') and args in (['infinity'], ['-f', '/dev/null']))
    if not (shell_entry or ros_shell_entry or idle_entry):
        raise SystemExit('Unreviewed container startup command; left stopped.')
    if state.get('Restarting') or state.get('Dead'):
        raise SystemExit('Container is restarting or dead; left unchanged.')
    subprocess.run(['docker','start','humble'],check=True)
    time.sleep(1)
    if not inspect()['State']['Running']:
        raise SystemExit('Container stopped again after start.')
print('C05_CONTAINER_RUNNING', flush=True)
launcher = str(Path.home() / 'c05-start-v3.sh')
subprocess.run(['bash',launcher,'--check','--reviewed-full-race'],check=True)
probe = ("ps -eo comm,args | awk "
         """'/[v]5_robot_guard|[r]ealsense2_camera_node|[t]urtlebot3_ros_node|[c]05_ir|[i]r_bridge/'""")
print('RELEVANT_ROS_PROCESSES',run('docker','exec','humble','sh','-c',probe) or '(none)',flush=True)
