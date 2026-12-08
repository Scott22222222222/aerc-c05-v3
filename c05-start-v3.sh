#!/usr/bin/env bash
# C05 V3 managed startup launcher
set -euo pipefail

check_only=false
health_only=false
if [[ ${1:-} == --check ]]; then
    check_only=true
    shift
fi
if [[ ${1:-} == --check-health ]]; then
    health_only=true
    shift
fi
target=${1:---stationary-check}
practice=false
if [[ $target == --reviewed-full-practice ]]; then
    target=--reviewed-full-race
    practice=true
fi
mode=--stationary-check
root=/root/ros2_ws
entry_hash=bc9c4333cca5d529aa59e291d8c7033ed9903c15f64fe5bdc3cba90db16c43ec
if (( $# > 2 )) || { (( $# == 2 )) && [[ $target != --stationary-retest ]]; }; then
    echo 'Usage: c05-start-v3.sh [--check|--check-health] [--stationary-check|--diamond-preview|--reviewed-race|--reviewed-full-race|--reviewed-full-practice]' >&2
    exit 2
fi
case "$target" in
    --stationary-check|--reviewed-race|--stationary-retest)
        project=$root/c05-half-reviewed-startup-20261207-v3
        operator_hash=30e232f131baa26e317072960c977e923a0b48fb4aa8db151aa7749e2c6a1f8d
        live_hash=eb5cac6f87a5a36ff131a9bb2c001618ffda0ec57e4c8e50d39dcb4b0118ad06
        settings_hash=13bb21b7e328099a5488a1172cb87ecfbac04f33edb51cdfec1bcbaca9d67a19
        if [[ $target == --reviewed-race ]]; then mode=reviewed-race; fi
        ;;
    --diamond-preview)
        project=$root/c05-diamond-trial-09b6a3bc53
        operator_hash=4f570a677202666763a52a459ae7eec4410ffa1960c75a3dcae1cbeb6a59dd35
        live_hash=4fbc57f6c7b96e0c52501f89325d0ccd441ad802c73806d4496c803c44dcc0bd
        settings_hash=5e8bac0be051e31b88f664298c8762ea48af010cab822a01d0db3c3455282697
        ;;
    --reviewed-full-race)
        project=$root/c05-diamond-trial-09b6a3bc53
        operator_hash=4d998972089961054d18582559118e3fd21b9ca36a9c793c57bc58309dd93aae
        live_hash=185b0f18cb22b540151d3201086b179f83b165a9cd48270e275a105b1a505cce
        settings_hash=72cb4a8ca2db6191cbf6363509e442baf3f95ae806d21f14aedb00d765df862b
        mode=reviewed-full-race
        ;;
    *) echo "Unknown C05 V3 mode: $target" >&2; exit 2 ;;
esac

docker exec -w "$project" humble bash -c '
    set -e
    if ! printf "%s  %s\n" "$1" half.sh "$2" operator_run.py "$3" c05/live.py "$4" settings.b3.json | sha256sum --check --status; then
        echo "C05 version changed. Compare the deployed files before continuing." >&2
        exit 3
    fi
    if [[ ! -x .venv/bin/python || ! -r weights/bottles_a_v3.pt ]]; then
        echo "C05 Python or model file is unavailable." >&2
        exit 4
    fi
' bash "$entry_hash" "$operator_hash" "$live_hash" "$settings_hash"

if [[ $target == --reviewed-full-race ]]; then
    docker exec -w "$project" humble bash -c '
        if ! printf "%s  %s\n" \
            794cfbbed78edb64fdba1a9e38677229ebe0d6f4b9aa993eec7dd8e26a452335 start_guard.py \
            8c710b5dd4f0d3b356139de2f54499abb59d960caf5203f7694324e98d179041 restore_stock_after_trial.py \
            ca8198e31303050ad3a4f383f5289f871d3db10a7d4de60183100c6834bdaeb9 diamond_watch.py \
            909a897301c8b3de892e37ad80e2f4467aa995194b0690a7eb4028b5cdc1e6f9 c05/ros_input.py \
            | sha256sum --check --status; then
            echo "Full-field Guard or diamond watcher changed. Review before starting." >&2
            exit 3
        fi
    '
fi

if $check_only; then
    if [[ $target == --reviewed-full-race ]]; then
        docker exec -w "$project" humble bash -c 'printf "%s  c05/race.py\n" "$1" | sha256sum --check --status' bash 'c1a07d27686fb5adf60fced67e128fec817012f6a6d7de784621d786951e7064'
        docker exec -w "$project" humble bash -c 'printf "%s  c05/yellow_contact.py\n%s  c05/half_planner.py\n%s  yellow-marker-guard/guard-profile-candidate.json\n" "$1" "$2" "$3" | sha256sum --check --status' bash '8966e604b7c4873e6b2aacbb968a6e77613bcb0ef656a88986ef445b4f09a1eb' '863c11b162c76a756976a542156dfe5044b4be32d903e8d7e8bef44fbc654761' 'e42a1cc02cf93b5b799b0dcad8b59ea87661783cfc5fbbb7439bc7bac11663fc'
        docker exec -w "$project" humble bash -c 'printf "%s  c05/world.py\n%s  c05/half_paths.py\n" "$1" "$2" | sha256sum --check --status' bash '8b8c3469b82350c260e1099a7b8a3d287a1bb281759faa5c9e0306fc8c78553b' '09d8e554470d6219f13420d51816c739b5743212edd72229bb3be8904f2c9f70'
        docker exec -w "$project" humble bash -c 'printf "%s  c05/planner.py\n" "$1" | sha256sum --check --status' bash 'f050425f41253ea3eb44056a3322c7871cc53830b8043518829c9387fa5611d0'
        printf 'C05_FULL_CONTINUATION_PROFILE cruise=0.18 yaw=0.38 yellow_straight=0.18 perimeter=whole_vehicle yellow_handoff=white_lower batch=grouped_score diamond_input=raw\n'
    fi
    printf 'C05_PREFLIGHT_OK %s %s\n' "$mode" "$project"
    exit 0
fi
if ! $health_only && [[ ! -t 0 || ! -t 1 ]]; then
    echo 'C05 needs an interactive terminal. Use SSH with -tt.' >&2
    exit 5
fi

diagnostic=
port=8778
if [[ $target == --stationary-retest ]]; then
    expected_legacy=e707d496ea48e4e0ab3451e086ae5d9e72073e398163a990a326a3407a623640
    if [[ -n ${2:-} ]]; then
        fingerprint=$(printf %s "$2" | base64 -d | sha256sum)
    else
        fingerprint=$expected_legacy
    fi
    if [[ ${fingerprint%% *} != "$expected_legacy" ]]; then
        echo 'Stationary retest version does not match this launcher.' >&2
        exit 3
    fi
    port=8787
fi
if [[ $target == --stationary-check || $target == --stationary-retest ]]; then
    diagnostic=$(gzip -c <<'C05_STATIONARY_PREVIEW' | base64 -w0
"""Run the verified V3 stationary entry with its own logger registered after validation."""
from hashlib import sha256
from pathlib import Path
import sys

source_path = Path('operator_run.py').resolve()
raw = source_path.read_bytes()
if sha256(raw).hexdigest() != '30e232f131baa26e317072960c977e923a0b48fb4aa8db151aa7749e2c6a1f8d':
    raise SystemExit('V3 startup file changed; diagnostic cancelled.')
source = raw.decode('utf-8').replace('\r\n', '\n')
original = '''        if stationary_check:
            motor_sources = n.get_publishers_info_by_topic(t['motor'])
            if ([source.node_name for source in motor_sources] != ['c05_v5_robot_guard']
                    or n.count_publishers(t['cmd'])
                    or n.count_subscribers(t['shadow'])):
                raise RuntimeError('Existing Guard or command graph is incompatible; cancelled before launching.')
'''
diagnostic = '''        if stationary_check:
            discovery_deadline = time.monotonic() + 12.
            last_graph = None
            while time.monotonic() < discovery_deadline:
                motor_names = [endpoint.node_name for endpoint in n.get_publishers_info_by_topic(t['motor'])]
                command_sources = n.count_publishers(t['cmd'])
                shadow_sinks = n.count_subscribers(t['shadow'])
                observed = (motor_names, command_sources, shadow_sinks)
                if observed != last_graph:
                    print('STATIONARY_GRAPH', json.dumps(observed), flush=True)
                    last_graph = observed
                if command_sources or shadow_sinks or len(motor_names) > 1:
                    raise RuntimeError('Conflicting command publisher or shadow subscriber; cancelled before launching.')
                if motor_names == ['c05_v5_robot_guard']:
                    break
                if motor_names and motor_names != ['_NODE_NAME_UNKNOWN_']:
                    raise RuntimeError('Unexpected motor publisher; cancelled before launching.')
                spin()
            else:
                raise RuntimeError('Guard node identity did not resolve; cancelled before launching.')
            listen(TwistStamped,t['shadow'],'request',lambda m:velocity(m.twist))
'''
early_logger = "        listen(TwistStamped,t['cmd'] if live else t['shadow'],'request',lambda m:velocity(m.twist))"
save_and_exit = "                        print('STATIONARY_ROUTE_READY', dest/'stationary-route.json', flush=True)\n                        return"
readiness_line = '                if fresh:\n                    odom_v, odom_w'
candidate_display = '''                plan = latest.get('plan', {})
                status = latest.get('status', {})
                if (plan.get('next') and status.get('pose') and state == 'ready'
                        and now-received_at.get('plan', -1e9) < .75
                        and now-received_at.get('status', -1e9) < .5):
                    pose = status['pose']
                    panel.route = dict(points=[pose[:2], *plan['next']], targets=plan['targets'],
                                       pose=pose, tracks=latest.get('tracks', []),
                                       extents=cfg['measured_front_rear_bodyhalf_platehalf_m'][:3])
                    guard_snapshot = latest.get('guard', {})
                    locked = guard_snapshot.get('ir_locked') or guard_snapshot.get('boundary_latched')
                    panel.phase = 'candidate_locked' if locked else 'candidate_checking'
                elif panel.route is not None:
                    panel.phase = 'candidate_stale'
'''
show_route = '''                        plan = latest['plan']
                        pose = latest['status']['pose']
                        panel.route = dict(points=[pose[:2], *plan['next']], targets=plan['targets'],
                                           pose=pose, tracks=latest.get('tracks', []),
                                           extents=cfg['measured_front_rear_bodyhalf_platehalf_m'][:3])
                        panel.phase = 'stationary_complete'
                        print('STATIONARY_ROUTE_READY', dest/'stationary-route.json', flush=True)
                        print('Preview available for 90 seconds. Ctrl+C closes it.', flush=True)
                        until = time.monotonic() + 90.
                        while time.monotonic() < until:
                            spin()
                            update_health()
                            if (n.count_publishers(t['cmd']) or n.count_publishers(t['motor']) != 1
                                    or latest.get('torque') is not False):
                                raise RuntimeError('The stationary graph changed; closing preview.')
                            if latest.get('guard', {}).get('ir_locked'):
                                panel.phase = 'stationary_locked'
                        return'''
if any(source.count(block) != 1 for block in (original, early_logger, save_and_exit, readiness_line)):
    raise SystemExit('V3 stationary graph, logger or result layout does not match.')
source = source.replace(early_logger, '        if not stationary_check:\n    ' + early_logger)
source = source.replace(original, diagnostic).replace(save_and_exit, show_route)
source = source.replace(readiness_line, candidate_display + readiness_line)

from c05 import health_panel

health_panel.PAGE = health_panel.PAGE.replace(
    "const phases={checking:",
    "const phases={stationary_complete:'靜止自檢通過，路線已存檔',"
    "stationary_locked:'IR 鎖停，保留本輪已存路線',"
    "candidate_locked:'候選路線 · IR 鎖停，自檢未通過',"
    "candidate_checking:'候選路線 · 等待靜止自檢通過',"
    "candidate_stale:'保留上一張候選路線 · 等待新資料',checking:",
)

"""Archive the existing preview JPEGs against the operator's telemetry clock."""
import json
import math
from os import fstat
import shutil
import time
from threading import Event, Thread


def battery_reading(message):
    # The stock TurtleBot3 Humble node exposes OpenCR's value on a 0–100 scale.
    volts = float(message.voltage)
    percent = float(message.percentage)
    if not message.present or not math.isfinite(volts) or volts <= 0:
        return None
    return {
        'voltage_v': volts,
        'estimated_percent': percent if math.isfinite(percent) and 0 <= percent <= 100 else None,
    }


def current_battery(sample, now):
    if sample is None:
        return None
    received, reading = sample
    return reading if now - received < 5.0 else None


class CameraArchive:
    def __init__(self, directory, clock_start):
        self.directory = directory
        self.clock_start = clock_start
        self.stop = Event()
        self.frame_count = 0
        self.error = None
        self.thread = Thread(target=self._write, daemon=True)

    def start(self):
        self.thread.start()

    def _write(self):
        source = self.directory / 'dashboard-camera.jpg'
        last_frame = None
        next_disk_check = 0.
        try:
            with (self.directory / 'camera.mjpeg').open('xb') as stream, (
                self.directory / 'camera-index.jsonl'
            ).open('x', encoding='utf-8', buffering=1) as index:
                while True:
                    now = time.monotonic()
                    if now >= next_disk_check:
                        if shutil.disk_usage(self.directory).free < 256 * 1024**2:
                            raise OSError('Less than 256 MiB free for camera recording.')
                        next_disk_check = now + 2.
                    try:
                        with source.open('rb') as image:
                            stamp = fstat(image.fileno()).st_mtime_ns
                            if stamp != last_frame:
                                data = image.read()
                                if data.startswith(b'\xff\xd8') and data.endswith(b'\xff\xd9'):
                                    offset = stream.tell()
                                    stream.write(data)
                                    stream.flush()
                                    index.write(json.dumps({
                                        'elapsed_s': round(time.monotonic() - self.clock_start, 5),
                                        'offset': offset, 'bytes': len(data),
                                    }) + '\n')
                                    self.frame_count += 1
                                    last_frame = stamp
                    except FileNotFoundError:
                        pass
                    if self.stop.wait(.08):
                        break
        except OSError as error:
            self.error = str(error)

    def close(self):
        self.stop.set()
        self.thread.join(timeout=2.)
        if self.thread.is_alive():
            self.error = 'Timed out closing the camera archive.'

VISION = "import inspect\nimport runpy\nfrom c05 import vision\nsource = inspect.getsource(vision.serve)\nanchor = 'next_dashboard=time.monotonic()+1.'\nif source.count(anchor) != 1:\n    raise RuntimeError('V3 camera recorder source changed.')\nexec(compile(source.replace(anchor, 'next_dashboard=time.monotonic()+.25'),\n             vision.__file__, 'exec'), vars(vision))\nrunpy.run_module('c05.live', run_name='__main__')\n"

def once(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f'Expected a single V3 patch location: {old[:100]}')
    return text.replace(old, new, 1)

def patch_operator(source):
    source = once(source, '    from nav_msgs.msg import Odometry',
                  '    from nav_msgs.msg import Odometry\n    from sensor_msgs.msg import BatteryState')
    source = once(source, "    cfg['planner']='three' if trial else 'race'",
                  """    practice = task == 'reviewed-full-race' and os.environ.get('C05_V3_PRACTICE') == 'true'
    cfg['practice_no_time_limit'] = practice
    cfg['planner']='three' if trial else 'race'""")
    full_vision_anchor = "        if kind in ('vision', 'diamond'):"
    if full_vision_anchor in source:
        source = once(source, full_vision_anchor,
                      "        if kind == 'vision':\n"
                      f"            args = [sys.executable, '-u', '-c', {VISION!r}, kind, '--config', str(profile)]\n"
                      + full_vision_anchor)
    source = once(source, '    panel=None\n    last_health=None',
                  """    panel=None
    last_health=None
    archive=CameraArchive(dest,start_at) if health is not None else None
    archive_reported=False

    def battery_callback(message):
        now = time.monotonic()
        reading = battery_reading(message)
        previous = panel.battery
        panel.battery = (now, reading)
        if now - received_at.get('battery', -1e9) >= 1. or (
            previous is not None and (previous[1] is None) != (reading is None)
        ):
            event('battery', reading)""")
    source = once(source, '        nonlocal last_health',
                  '        nonlocal last_health, archive_reported')
    source = once(source, '        health.poll()',
                  """        panel.recording = archive.frame_count > 0 and archive.error is None
        panel.recording_error = archive.error is not None
        if archive.error is not None and not archive_reported:
            archive_reported=True
            event('camera_archive_error', archive.error)
            print('鏡頭存檔中斷', archive.error, flush=True)
        health.poll()""")
    source = once(source, "            print(f'Browser dashboard: http://127.0.0.1:{panel.port}/',flush=True)",
                  """            panel.practice=practice
            subscribe(n,BatteryState,'/battery_state',battery_callback,qos)
            archive.start()
            event('recording_started', dict(practice=practice, camera='camera.mjpeg',
                                            frame_index='camera-index.jsonl'))
            if practice:
                print('全場練習 · 無 60 秒上限 · 出發後按 Ctrl+C 結束',flush=True)
            print(f'Browser dashboard: http://127.0.0.1:{panel.port}/',flush=True)""")
    source = once(source, "        event('start',task);deadline=time.monotonic()+(18 if trial else 63)",
                  """        event('start',task)
        deadline=float('inf') if practice else time.monotonic()+(18 if trial else 63)""")
    return once(source, "        if scoped_guard:\n            subprocess.run(",
                """        if archive is not None and archive.thread.ident is not None:
            archive.close()
            event('camera_archive_closed', dict(frames=archive.frame_count,error=archive.error))
        if scoped_guard:
            subprocess.run(""")

def patch_panel(health_panel):
    import inspect

    health_panel.current_battery = current_battery
    source = inspect.getsource(health_panel.HealthPanel)
    source = once(source, '        self.health = None', """        self.health = None
        self.battery = None
        self.practice = False
        self.recording = False
        self.recording_error = False""")
    source = once(source, 'sample_age_seconds=None)',
                  """sample_age_seconds=None, practice=panel.practice,
                                recording=panel.recording, recording_error=panel.recording_error,
                                battery=current_battery(panel.battery,time.monotonic()))""")
    exec(compile(source, health_panel.__file__, 'exec'), vars(health_panel))
    page = health_panel.PAGE
    page = once(page, '<small id="updated"', '<span>電池 <b id="battery">—</b></span>\n  <small id="updated"')
    page = once(page, '<span id="cameraState">等待影像</span></div>',
                '<span id="cameraState">等待影像</span></div><p id="recording" class="meta"></p>')
    page = once(page, "['temp','volts','supply']", "['temp','volts','supply','battery']")
    page = once(page, "  drawMap(d.field,route);", """  const battery=d.battery;
  by('battery').textContent=battery
    ? (battery.estimated_percent===null?'':'約 '+Math.round(battery.estimated_percent)+'% · ')
      +battery.voltage_v.toFixed(2)+' V'
    : '—';
  by('recording').textContent=d.recording_error?'鏡頭存檔中斷':d.recording?'鏡頭記錄中':'等待鏡頭記錄';
  if(d.practice)document.querySelector('h1').textContent='AERC C05 V3 全場練習 · 無 60 秒上限';
  drawMap(d.field,route);""")
    health_panel.PAGE = once(page, "}catch{clearHealth();",
                            "}catch{clearHealth();by('recording').textContent='';")

source = patch_operator(source)
patch_panel(health_panel)
sys.argv[:] = [str(source_path), '--stationary-check']
exec(compile(source, str(source_path), 'exec'), {'__file__': str(source_path), '__name__': '__main__', 'CameraArchive': CameraArchive, 'battery_reading': battery_reading})
C05_STATIONARY_PREVIEW
    )
elif [[ $target == --reviewed-race || $target == --reviewed-full-race ]] && ! $health_only; then
    snapshot=$(docker top humble -eo pid,args)
    if grep -Eq '(^|[ /])(operator_run\.py|c05_start\.py|c05\.live|diamond_watch\.py|teleop_keyboard|reviewed-full-race)([[:space:]]|$)|ros2 topic pub .*cmd_vel' <<< "$snapshot"; then
        echo 'Another C05 task is active; reviewed startup cancelled.' >&2
        exit 7
    fi
    diagnostic=$(gzip -c <<'C05_REVIEWED_PREVIEW' | base64 -w0
"""Expose readiness in the V3 dashboard while retaining the reviewed start handshake."""
from hashlib import sha256
from pathlib import Path
import sys

from c05 import health_panel

selected_mode = globals().get('launch_mode', 'reviewed-race')
full = selected_mode == 'reviewed-full-race'
path = Path('operator_run.py').resolve()
raw = path.read_bytes()
operator_hash = ('4d998972089961054d18582559118e3fd21b9ca36a9c793c57bc58309dd93aae' if full else
                 '30e232f131baa26e317072960c977e923a0b48fb4aa8db151aa7749e2c6a1f8d')
if sha256(raw).hexdigest() != operator_hash:
    raise SystemExit('V3 startup file changed; reviewed preview cancelled.')
source = raw.decode('utf-8').replace('\r\n', '\n')


def replace_once(old, new):
    global source
    if source.count(old) != 1:
        raise SystemExit('Reviewed startup layout changed; cancelled.')
    source = source.replace(old, new)


planner_bootstrap = r'''
from hashlib import sha256
from pathlib import Path

path = Path('c05/live.py').resolve()
raw = path.read_bytes()
if sha256(raw).hexdigest() != 'eb5cac6f87a5a36ff131a9bb2c001618ffda0ec57e4c8e50d39dcb4b0118ad06':
    raise SystemExit('V3 planner version changed; warm-up cancelled.')
source = raw.decode('utf-8').replace('\r\n', '\n')
ros_start = "    rclpy.init(); n=rclpy.create_node('c05_motion')"
if source.count(ros_start) != 1:
    raise SystemExit('V3 planner startup layout changed; warm-up cancelled.')
pose_gate = """    gate = Path(os.environ['C05_REVIEWED_POSE_GATE'])
    from .world import Bottle
    warm_targets = [Bottle(10001, 'blue', 2.45, .45, seen=2),
                    Bottle(10002, 'red', 2.2, .22, seen=2)]
    half.planner.choose(Step(origin, 0., 0.), warm_targets, 60.)
    gate.with_suffix('.warm').touch()
    while not gate.is_file():
        time.sleep(.05)
"""
exec(compile(source.replace(ros_start, pose_gate + ros_start), str(path), 'exec'),
     {'__name__': '__main__', '__package__': 'c05', '__file__': str(path)})
'''
guard_recovery = '"""Recreate the recorded stock Guard, while the robot is stationary and disarmed."""\nimport fcntl\nimport json\nimport os\nfrom pathlib import Path\nimport signal\nimport subprocess\nimport time\n\nimport rclpy\nfrom geometry_msgs.msg import Twist\nfrom nav_msgs.msg import Odometry\nfrom rclpy.qos import qos_profile_sensor_data\nfrom std_msgs.msg import String, UInt8MultiArray\nfrom turtlebot3_msgs.msg import SensorState\n\nPROJECT = Path(\'/root/C05-V6-fast-prepared-20261206\')\nGUARD = \'c05_v5_robot_guard\'\nARGS = [\'-B\', \'-m\', \'mission.v5_robot_guard\', \'--profile\', str(PROJECT / \'mission/config/v6_preview_profile.json\')]\nWHITE = [0, 0, 0, 0]\n\n\ndef recorded_guard():\n    matches = []\n    for proc in Path(\'/proc\').iterdir():\n        if not proc.name.isdecimal():\n            continue\n        try:\n            argv = [os.fsdecode(arg) for arg in (proc / \'cmdline\').read_bytes().split(b\'\\0\') if arg]\n            if argv[1:] == ARGS and (proc / \'cwd\').resolve(strict=True) == PROJECT:\n                matches.append((proc, argv))\n        except (FileNotFoundError, PermissionError, ProcessLookupError):\n            continue\n    if len(matches) != 1:\n        raise RuntimeError(\'Expected exactly one running stock Guard with its recorded profile.\')\n    return matches[0]\n\n\ndef verify(node, samples, require_unlocked):\n    deadline = time.monotonic() + 8\n    started = time.monotonic()\n    for values in samples.values():\n        values.clear()\n    while time.monotonic() < deadline:\n        rclpy.spin_once(node, timeout_sec=.10)\n        now = time.monotonic()\n        if now - started < 2:\n            continue\n        names = lambda topic: [p.node_name for p in node.get_publishers_info_by_topic(topic)]\n        if names(\'/cmd_vel\') != [GUARD] or names(\'/c05/v5/guard\') != [GUARD]:\n            continue\n        if names(\'/c05/v5/cmd_vel\') or names(\'/c05/preview_cmd\'):\n            raise RuntimeError(\'An existing control or preview publisher is active.\')\n        summaries = {k: [v for stamp, v in values if now - stamp < 2] for k, values in samples.items()}\n        if any(len(values) < 2 for values in summaries.values()):\n            continue\n        if not all(values == WHITE for values in summaries[\'ir\']):\n            continue\n        if any(summaries[\'torque\']) or not all(summaries[\'odom\']) or not all(summaries[\'motor\']):\n            raise RuntimeError(\'Torque off and stationary zero output were not confirmed.\')\n        guard = summaries[\'guard\'][-1]\n        if not guard.get(\'ir_fresh\') or guard.get(\'ir_raw\') != WHITE or guard.get(\'forwarding\'):\n            continue\n        if require_unlocked and (not guard.get(\'ready\') or guard.get(\'ir_locked\') or guard.get(\'boundary_latched\')):\n            continue\n        print(json.dumps(dict(stage=\'after\' if require_unlocked else \'before\',\n                              ir_samples=len(summaries[\'ir\']), torque=False, zero_output=True,\n                              guard_reason=guard.get(\'reason\'), guard_locked=guard.get(\'ir_locked\'),\n                              boundary_latched=guard.get(\'boundary_latched\'),\n                              boundary_event=guard.get(\'boundary_event\'))), flush=True)\n        return guard\n    raise RuntimeError(\'Did not verify stable white IR, torque off, zero output and expected Guard graph.\')\n\n\ndef operator_lock():\n    path = f\'/tmp/c05-b3-operator-{os.getuid()}.lock\'\n    inherited = os.environ.get(\'C05_REVIEWED_RECOVERY_LOCK_FD\')\n    if inherited is None:\n        return open(path, \'a\')\n    fd = int(inherited)\n    if not os.path.samestat(os.fstat(fd), os.stat(path)):\n        raise RuntimeError(\'The inherited operator lock does not match this session.\')\n    return os.fdopen(fd, \'a\')\n\n\ndef main():\n    with operator_lock() as lock:\n        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)\n        rclpy.init()\n        node = rclpy.create_node(\'c05_v3_guard_recovery_audit\')\n        samples = {key: [] for key in (\'ir\', \'torque\', \'odom\', \'motor\', \'guard\')}\n\n        def watch(message_type, topic, key, transform):\n            def receive(msg):\n                data = samples[key]\n                data.append((time.monotonic(), transform(msg)))\n                del data[:-256]\n            node.create_subscription(message_type, topic, receive, qos_profile_sensor_data)\n\n        def stationary(msg):\n            return abs(msg.linear.x) < .005 and abs(msg.angular.z) < .04\n\n        try:\n            watch(UInt8MultiArray, \'/c05/ir_sensors\', \'ir\', lambda m: list(m.data))\n            watch(SensorState, \'/sensor_state\', \'torque\', lambda m: bool(m.torque))\n            watch(Odometry, \'/odom\', \'odom\', lambda m: stationary(m.twist.twist))\n            watch(Twist, \'/cmd_vel\', \'motor\', lambda m: m.linear.x == 0 and m.angular.z == 0)\n            watch(String, \'/c05/v5/guard\', \'guard\', lambda m: json.loads(m.data))\n            guard = verify(node, samples, False)\n            if guard.get(\'ir_locked\') or guard.get(\'boundary_latched\'):\n                proc, argv = recorded_guard()\n                exe = (proc / \'exe\').resolve(strict=True)\n                env = dict(os.fsdecode(item).split(\'=\', 1) for item in\n                           (proc / \'environ\').read_bytes().split(b\'\\0\') if b\'=\' in item)\n                with open(\'/tmp/c05-v3-stock-guard-recovery.log\', \'ab\') as log:\n                    pid = os.pidfd_open(int(proc.name))\n                    try:\n                        signal.pidfd_send_signal(pid, signal.SIGTERM)\n                        deadline = time.monotonic() + 6\n                        while proc.exists() and time.monotonic() < deadline:\n                            try:\n                                if (proc / \'stat\').read_text().split(\') \', 1)[1][0] == \'Z\':\n                                    break\n                            except FileNotFoundError:\n                                break\n                            time.sleep(.05)\n                        else:\n                            if proc.exists():\n                                raise RuntimeError(\'Stock Guard did not exit after SIGTERM.\')\n                    finally:\n                        os.close(pid)\n                    child = subprocess.Popen(argv, executable=exe, cwd=PROJECT, env=env,\n                                             stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT,\n                                             start_new_session=True)\n                    print(f\'STOCK_GUARD_RESTARTED {child.pid}\', flush=True)\n            verify(node, samples, True)\n        finally:\n            node.destroy_node()\n            rclpy.shutdown()\n\n\nif __name__ == \'__main__\':\n    main()\n'
if full:
    planner_bootstrap = planner_bootstrap.replace(
        'eb5cac6f87a5a36ff131a9bb2c001618ffda0ec57e4c8e50d39dcb4b0118ad06',
        '185b0f18cb22b540151d3201086b179f83b165a9cd48270e275a105b1a505cce',
    ).replace('half.planner.choose(', 'opening_planner.choose(')
    replace_once(
        "            cfg['half_field_practice']=False",
        "            cfg['half_field_practice']=False\n"
        "            cfg['cruise_mps']=.18\n"
        "            cfg['practice_turn_cap_rps']=.38\n"
        "            cfg['white_lower_diamond']=True")
    planner_bootstrap = planner_bootstrap.replace(
        "source = raw.decode('utf-8').replace('\\r\\n', '\\n')",
        "import base64\nimport gzip\n\nmodule_path = Path('c05/world.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '8b8c3469b82350c260e1099a7b8a3d287a1bb281759faa5c9e0306fc8c78553b':\n    raise SystemExit('Full-field world source changed; warm-up cancelled.')\nfrom c05 import world as module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(module_path), 'exec'), module.__dict__)\nmodule_path = Path('c05/planner.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != 'f050425f41253ea3eb44056a3322c7871cc53830b8043518829c9387fa5611d0':\n    raise SystemExit('Full-field planner changed; warm-up cancelled.')\nfrom c05 import planner as module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(module_path), 'exec'), module.__dict__)\nmodule_path = Path('c05/half_paths.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '09d8e554470d6219f13420d51816c739b5743212edd72229bb3be8904f2c9f70':\n    raise SystemExit('Full-field half_paths source changed; warm-up cancelled.')\nfrom c05 import half_paths as module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(module_path), 'exec'), module.__dict__)\nrace_path = Path('c05/race.py').resolve()\nif sha256(race_path.read_bytes()).hexdigest() != 'c1a07d27686fb5adf60fced67e128fec817012f6a6d7de784621d786951e7064':\n    raise SystemExit('V3 full-field race source changed; warm-up cancelled.')\nmodule_path = Path('c05/yellow_contact.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '8966e604b7c4873e6b2aacbb968a6e77613bcb0ef656a88986ef445b4f09a1eb':\n    raise SystemExit('Full-field yellow_contact source changed; warm-up cancelled.')\nfrom c05 import yellow_contact as module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(module_path), 'exec'), module.__dict__)\nmodule_path = Path('c05/half_planner.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '863c11b162c76a756976a542156dfe5044b4be32d903e8d7e8bef44fbc654761':\n    raise SystemExit('Full-field half_planner source changed; warm-up cancelled.')\nfrom c05 import half_planner as module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(module_path), 'exec'), module.__dict__)\nfrom c05 import race as race_module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(race_path), 'exec'), race_module.__dict__)\nsource = gzip.decompress(base64.b64decode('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')).decode('utf-8')\n\nfrom types import ModuleType\nimport sys\nmodule = ModuleType('c05.rolling_batch')\nmodule.__package__ = 'c05'\nsys.modules['c05.rolling_batch'] = module\nexec(compile(gzip.decompress(base64.b64decode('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')), 'c05/rolling_batch.py', 'exec'), module.__dict__)\nmodule = ModuleType('c05.white_lower_planner')\nmodule.__package__ = 'c05'\nsys.modules['c05.white_lower_planner'] = module\nexec(compile(gzip.decompress(base64.b64decode('H4sIAAAAAAACCo1UyW7bMBC96ysG7iFSojBKW/cQwMcWAboCaZtDEBC0NLKIUKRA0nHcr+9QpBe5LVAdLJkz8/jmzTKbzb62rZIawQyopV7BoITWaKE1FnyHsOmkR1BmQ2e9sE/0Mnq0DFbUXtYIrUTVsNlslmWyH4z15Oi7LGut6YF1QrV8h5rst3T2LR4lrxOHO49DslijiOCKL4Wvu529kc5LXXvuhV2hd8l3Y6xqdj7fjMMS7sNRMm9RUSK8NtoT9b3fj7tb/jnLsloJ5+A+JPwp5JsY5kdsi5sM6DG2kVrYLR/WruNm8NJox3tYQM6qt1VZ7LzQYsOjeAv4bteYjZYGW+Bcauk5zx2qtoQVmh693ZZQ27UMzLdiw5XspS9JarNEly4Pj1sPRKxge5D/CA9vbNHypOgi8Cn2kK/gi4FBSO2xAeetHBCEHysdE4hSM/iIOIBQCgzZ7J44CN2km9iBJ+XGBmFF70iA8V8qAjF44tGy914a7xWS41i0fOTHPLXZk3uoHqegEYZ8Hw6GJVLX4r6+C2DVfL63EtAzKjo9cbtIHUAfrHp98HeiHxQG3qGdWY1S5Qnjijyr+UG7MCwNriySu9RghV5hXpXw5h39XM+PCheeDkUTRi0BW/ontMsTQDHxrZHqEZondHMeBWIvZZKKUb0T2jSMoqgiKeo8grCXbX65qxajidD+cipFCRUr/oHoaCKDFg9hNPOIO94SYKMs5/IqaXYCdGhKOp6gwrGC8qDddbmT/+K6eJyEjDObeil8J1HKmHMZidJN04tkGwOlA208tbrGmz+YHDUWEwMtxCYPQQckQgnRR35TECsoS/gp1BrfW2tsfkYzVSsUNhWSRmugmtNUWbNedUfTlfo51fWsOCyKujNB7bgmnBeeck1rrwSLPY0siVzCs3S0uZoFVfYXaoc+L8rTFMO2kELxQT4bv/ggVChKWgvUhb3RTTw9almLfm31fuXs6EQip4s4T+/ib9TK6f0lxKuy33VQytmHBgAA')), 'c05/white_lower_planner.py', 'exec'), module.__dict__)\n")
    if 'gzip.decompress(' not in planner_bootstrap:
        raise SystemExit('V3 full-field continuation overlay did not attach.')

diamond_bootstrap = "import base64, gzip\nfrom hashlib import sha256\nfrom pathlib import Path\npath = Path('diamond_watch.py').resolve()\nif sha256(path.read_bytes()).hexdigest() != 'ca8198e31303050ad3a4f383f5289f871d3db10a7d4de60183100c6834bdaeb9':\n    raise SystemExit('V3 diamond watcher changed before startup.')\nif sha256(Path('c05/ros_input.py').read_bytes()).hexdigest() != '909a897301c8b3de892e37ad80e2f4467aa995194b0690a7eb4028b5cdc1e6f9':\n    raise SystemExit('V3 ROS decoder changed before startup.')\nsource = gzip.decompress(base64.b64decode('H4sIAAAAAAACCq1X3U/kNhB/z1/h8pKE8+ZYWqR2wZU4jlPRUaBl1ZfVKnISJ+tuYgfbAXJ/fcd2kl3gql6r7kPwx2/G8z3DwcHBVUMrNjO8YWj5CSlWcW0UNVwKJEvU0LZlBSo4baQoEFzxlukE3XVZzfWGaSQzzdSjI4CNqPvk4OAg4E0rlUF/ainGdUPNZlzrXgelkg1q4bDmGRrO7/Yw+ePxuFR53faeIH9MM8WLio0kF48f3N5fO2TyIPV4/bFTNOM1N/2drHneY/QLKCjVtP1N3t8pWfKaYQR0aes3qWZCS5UW1NB91s5QA+8lrP3dAG50pRP4jABnW4wuaMMUvRKlHNCmeAO9B8uKyt+b8vjN/fLTr0xrOuppIWqn5YeuLJnCaKmo0KVUzeVzzlrrk8FqRycJwFMu2s6MRLrLdK54NrAcfJw2smD1ZD5/6DXA6Ob24yW8cnt3dREESkpDrMeiNHUmS+NEMS3rRxbFSUsVEybIy4rYKEhqSQsdOTh4P6GqelzN15aCFqlhzyaK46DkrC728ZF95H3Ys7qWT7OGqi1Ts6qjqng/yuto0pyKgoOzWGKpw1d8W1n3moCLDCsiR7AKH7kG+6Q1F0yH61XYUrBvBmr4V3T63KdNuMZb1pOaNllBUbvQXRP1CCyMnnGPuEAtcM841QQUXYWjTLmzV2ovLI/Axw4XHKQJBBiY+JMcpDQstSeRtW0cmJJ4ZwLQBzoZIxxO2i4jFjwStkMaqsjHD3auwSeAZGAPUZEbKVjAIfT8qmCG5RD+fmdVc4uaakNmNkNByDKA1Es0Mzdds9xYO+poHgdAWyJVZRFEZbwIEPyqWma0RsNb7mh8F0COIKeQ3r6evCW0crm9E9CSOJqiF7TheWrGaNZ7pNb204X1AFwlO6QH2Z8prQ47JtG0wiiEZ2hXm5R2ZiMVVIdwUFAbkPX/fjr1XL9Ngq61YRx91cR49J+NSmy95s1XjgDENbIeRSCqNeq4X0BlN50SHt5UZN9nIF3TElvNElsJbO2JAJNswPVMJe46dkhD3CYRVEjNcgh1fThns5/cJRQnH5wV6J7XMt9CGRDyyX5f4WeT3OaMWDWsvEIadHRGgM0ZSb4/WaD9GD7dk9+ofgEfAmaupdx27Z6TQ5fdIQ4zqplN7m2IvQI7TzkmzFXIr1TMl6YqkTPFEy/MBnuj8Gpj8J59SgXZnvIi/o5E1uYj2C5HtF+/hC/23tkOpNvV0RoPqx+m1fG0OlnHo1wNF9F2tThex2fk6LXQEB7fke0uIqe8f1HQoy12ZWsoV43shEmbtGBVuI5PbXXYOg6uPJjTFzXFnj8Qo6CvGJfePgaIKyLQNMVxdHwYPSRPhw/Jl3cPyTP87WM8n7nT3u7g9Iu9jb1OLYEE8V6qHcfkGb866DGd9LfhQus6ghEl8pVLl7bCMgw12cYTzTS89Bz/nMx3295uFy+SwcatL7UJeBWCPzUyhRJoHQ9xVKkfw3jK/y+gO7btxOY/E501HGSrazDxvr1rQ8lo9cQPSSxyj+HWMYgnMCjj8LtkhUwxXHRsguRYe8vmUkc0xm6tIQLojo3e8NKQlWMFYfQuP7T9B1Yz7VfzNfaX8/U7PV6OsPl6PXECGxDfUKL41BY5OwX5tlx0TaujlTODAU3coxAs0ImSoRu5ihlM00VkawIeZyEXb0a2PHdNF/oJtFjbVv52+nrLajdPveFn08Qy3Gs7/4LxNGRBfX5vyhB/pRXtT4xR4H3dmg2ZHx0BfJo2yevBM/nj9vp8eXUN89PGT6DkxSSafL68vEuvz++X8T8KNvQTkO9Nu/rP4i1/P7+5v7q8WabXtxfn198ipZ2F1Yt5xJ1EyfER9l0MMFCrnRh+4NEtxKyliIOhAH9mfSZhnrsShinVtcbD7TQG46CADB8YuHcKBv+CyN5PTFMp8Lwl9JvF8MymM4V8EgD5C7eC6V3jDAAA'))\nexec(compile(source, str(path), 'exec'), {'__file__': str(path), '__name__': '__main__'})\n"

guard_program = r'''
from hashlib import sha256
import json
from pathlib import Path
import subprocess
import sys
import time

action, session_guard, *args = sys.argv[1:]
files = {
    'start_guard.py': '794cfbbed78edb64fdba1a9e38677229ebe0d6f4b9aa993eec7dd8e26a452335',
    'restore_stock_after_trial.py': '8c710b5dd4f0d3b356139de2f54499abb59d960caf5203f7694324e98d179041',
}
path = Path(action).resolve()
raw = path.read_bytes()
if sha256(raw).hexdigest() != files[action]:
    raise SystemExit('Full-field Guard entry changed.')
source = raw.decode('utf-8')
old = "candidate=root/'yellow-marker-guard'" if action == 'start_guard.py' else "candidate=Path.cwd()/'yellow-marker-guard'"
if source.count(old) != 1:
    raise SystemExit('Full-field Guard layout changed.')
candidate = Path(session_guard)
if action == 'start_guard.py':
    vehicle = candidate.parent / 'settings.b3.json'
    if (not (candidate / 'v5_robot_guard.py').is_file() or not vehicle.is_file()
            or json.loads(vehicle.read_bytes()) != json.loads(Path('settings.b3.json').read_bytes())):
        raise SystemExit('Full-field Guard session files are incomplete; stock Guard was not changed.')
    source = source.replace('    time.sleep(1.)\n    if child.poll()', '    time.sleep(2.)\n    if child.poll()')
else:
    commands = []
    for proc in Path('/proc').iterdir():
        if proc.name.isdecimal():
            try:
                commands.append((proc / 'cmdline').read_bytes().split(b'\0'))
            except (FileNotFoundError, PermissionError):
                pass
    if not any(str(candidate / 'v5_robot_guard.py').encode() in command for command in commands):
        if any(b'mission.v5_robot_guard' in command for command in commands):
            raise SystemExit(0)
        if any(any(arg.endswith(b'/v5_robot_guard.py') for arg in command) for command in commands):
            raise SystemExit('Another Guard is active; stock Guard was not restarted.')
        record = json.loads((candidate / 'stock-guard-process.json').read_bytes())
        stock = '/root/C05-V6-fast-prepared-20261206'
        argv = ['python3', '-B', '-m', 'mission.v5_robot_guard', '--profile', stock + '/mission/config/v6_preview_profile.json']
        if record['argv'] != argv or record['cwd'] != stock or record['exe'] != '/usr/bin/python3.10':
            raise SystemExit('Recorded stock Guard differs from the validated launch command.')
        with open('/tmp/c05-v3-full-stock-recovery.log', 'a') as log:
            child = subprocess.Popen(argv, executable=record['exe'], cwd=stock, stdin=subprocess.DEVNULL,
                                     stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
        time.sleep(1.5)
        if child.poll() is not None:
            raise SystemExit('Restoring stock Guard after the scoped Guard exit failed.')
        print('Restored stock Guard after scoped Guard exit', child.pid, flush=True)
        raise SystemExit(0)
sys.argv[:] = [str(path), *args]
exec(compile(source.replace(old, f'candidate=Path({session_guard!r})'), str(path), 'exec'),
     {'__name__': '__main__', '__file__': str(path)})
'''

full_guard_prep = """                nonlocal scoped_guard
                from shutil import copy2, copytree
                guard_dir = dest / 'yellow-marker-guard'
                if not scoped_guard:
                    clear_since = None
                    disarm_requested = False
                    until = time.monotonic() + 6.
                    while time.monotonic() < until:
                        spin()
                        now = time.monotonic()
                        guard_state = latest.get('guard', {})
                        odom = latest.get('odom')
                        torque = latest.get('torque')
                        if (all(now-received_at.get(key, -1e9) < .25 for key in ('guard', 'ir', 'torque', 'motor', 'odom'))
                                and latest.get('ir') == [0, 0, 0, 0]
                                and latest.get('motor') == [0., 0.] and guard_state.get('ir_fresh')
                                and guard_state.get('ir_raw') == [0, 0, 0, 0]
                                and guard_state.get('forwarding') is False
                                and odom is not None and abs(odom[-2]) < .005 and abs(odom[-1]) < .04
                                and n.count_publishers(t['cmd']) == 0
                                and [p.node_name for p in n.get_publishers_info_by_topic(t['motor'])]
                                    == ['c05_v5_robot_guard']):
                            if clear_since is None:
                                clear_since = now
                            elif torque is False and now-clear_since >= .45:
                                break
                            elif torque is True and not disarm_requested and now-clear_since >= .80:
                                disarm_requested = True
                                event('prestart_disarm', dict(result='requested'))
                                try:
                                    motor_power(False)
                                except RuntimeError as error:
                                    event('prestart_disarm', dict(result='service_failed', detail=str(error)))
                                    print('起跑前無法確認馬達扭力已關閉，請查看 OpenCR 回報。', flush=True)
                                    return subprocess.CompletedProcess([], 1)
                                latest.pop('torque', None)
                                received_at.pop('torque', None)
                                clear_since = None
                                until = time.monotonic() + 3.
                        else:
                            clear_since = None
                    else:
                        if disarm_requested:
                            event('prestart_disarm', dict(result='stationary_feedback_unconfirmed'))
                        if latest.get('torque') is True:
                            print('馬達仍回報扭力開啟，未切換全場 Guard。', flush=True)
                        return subprocess.CompletedProcess([], 1)
                    if disarm_requested:
                        event('prestart_disarm', dict(result='torque_off_confirmed'))
                    if not guard_dir.is_dir():
                        copytree(ROOT / 'yellow-marker-guard', guard_dir, symlinks=False)
                        guard_profile = guard_dir / 'guard-profile-candidate.json'
                        profile_bytes = guard_profile.read_bytes()
                        from hashlib import sha256
                        if sha256(profile_bytes).hexdigest() != 'e42a1cc02cf93b5b799b0dcad8b59ea87661783cfc5fbbb7439bc7bac11663fc':
                            raise RuntimeError('Scoped Guard profile changed; full-field start cancelled.')
                        session_settings = json.loads(profile_bytes)
                        session_settings.update(speed_mps=.18, turn_rps=.38)
                        guard_profile.write_text(json.dumps(session_settings, indent=2))
                    copy2(CONFIG, dest / 'settings.b3.json')
                    switch = subprocess.run([sys.executable, '-B', '-c', """ + repr(guard_program) + """,
                                             'start_guard.py', str(guard_dir),
                                             '--outer-stop-from-line-center-m', '0.046', '--uncertainty-m', '0.015'])
                    if switch.returncode:
                        print('菱形 Guard 未啟動，請查看本輪 Guard 日誌。', flush=True)
                        return switch
                    scoped_guard = True
                    switched_at = n.get_clock().now().nanoseconds / 1e9
                    until = time.monotonic() + 4.
                    while time.monotonic() < until:
                        spin()
                        guard_state = latest.get('guard', {})
                        now = time.monotonic()
                        if (guard_state.get('ros_time', 0.) >= switched_at
                                and now-received_at.get('guard', -1e9) < .35
                                and guard_state.get('ir_fresh') and not guard_state.get('forwarding')
                                and guard_state.get('speed_mps') == .18 and guard_state.get('turn_rps') == .38
                                and guard_state.get('wheel_speed_limit_mps') == .20):
                            print('已收到全場 Guard 的即時狀態，正在檢查起跑條件。', flush=True)
                            break
                    else:
                        print('菱形 Guard 沒有回報新狀態，取消起跑並恢復原 Guard。', flush=True)
                        raise RuntimeError('Full-field Guard did not publish fresh state.')
"""

replace_once('    if stationary_check or reviewed:\n        answer = input(',
             '    if stationary_check:\n        answer = input(')
if full:
    begin = source.index('        if scoped_drive:\n')
    end = source.index('        if stationary_check:\n', begin)
    source = source[:begin] + source[end:]
    replace_once(
        '        if reviewed: child(\'diamond\')\n', '',
    )
    replace_once(
        "        proc=subprocess.Popen(args,",
        """        if reviewed and kind == 'drive':
            env['C05_REVIEWED_POSE_GATE'] = str(dest / 'pose.confirmed')
            args = [sys.executable, '-u', '-c', """ + repr(planner_bootstrap) + """, kind, '--config', str(profile)]
        elif reviewed and kind == 'diamond':
            args = [sys.executable, '-u', '-c', """ + repr(diamond_bootstrap) + """, str(profile)]
        if kind in ('vision', 'diamond'):
            env.update(OMP_NUM_THREADS='1', MKL_NUM_THREADS='1', OPENBLAS_NUM_THREADS='1',
                       NUMEXPR_NUM_THREADS='1', OPENCV_FOR_THREADS_NUM='1')
            args = ['nice', '-n', '7', *args]
        proc=subprocess.Popen(args,""",
    )
    replace_once(
        "        if scoped_guard:\n            subprocess.run([sys.executable,'restore_stock_after_trial.py'],check=True)",
        """        if scoped_guard:
            subprocess.run([sys.executable, '-B', '-c', """ + repr(guard_program) + """,
                            'restore_stock_after_trial.py', str(dest / 'yellow-marker-guard')], check=True)""",
    )
else:
    replace_once('    subprocess.run([sys.executable,"field_tools.py","drive-check" if live and not half_drive else "check"],check=True)',
                 '    subprocess.run([sys.executable,"field_tools.py","drive-check" if live and not half_drive and not reviewed else "check"],check=True)')
    replace_once(
        "        proc=subprocess.Popen([sys.executable,'-u','-m','c05.live',kind,'--config',str(profile)],",
        """        entry = ['-m', 'c05.live']
        if reviewed and kind == 'drive':
            env['C05_REVIEWED_POSE_GATE'] = str(dest / 'pose.confirmed')
            entry = ['-c', """ + repr(planner_bootstrap) + """ ]
        proc=subprocess.Popen([sys.executable,'-u',*entry,kind,'--config',str(profile)],""",
    )
replace_once(
    "        child('vision');child('drive' if live else 'shadow')",
    """        child('vision')
        if reviewed:
            child('drive')
            panel.phase = 'warming'
            print('正在暖機，相機辨識與規劃器會先就緒。', flush=True)
            warm_deadline = time.monotonic() + 90.
            while time.monotonic() < warm_deadline:
                spin()
                update_health()
                vision_fresh = time.monotonic() - received_at.get('vision', -1e9) < .85
                if vision_fresh and (dest / 'pose.warm').is_file():
                    break
            else:
                raise RuntimeError('相機辨識或規劃器未完成暖機，尚未定位。')
            event('warmup_ready', dict(vision=True, planner=True))
            panel.phase = 'waiting_pose'
            print('暖機完成，請把車放穩再確認起點。', flush=True)
            from termios import TCIFLUSH, tcflush
            tcflush(sys.stdin, TCIFLUSH)
            print('Confirm the stationary robot is at the marked right start, facing left (type POSE): ', end='', flush=True)
            while not select.select([sys.stdin], [], [], 0)[0]:
                spin()
                update_health()
            if sys.stdin.readline().strip() != 'POSE':
                raise SystemExit('起點未確認，已取消。')
            event('pose_confirmed', dict(anchor='right-start-facing-left'))
            def guard_preflight():
""" + (full_guard_prep if full else '') + """\
                args = [sys.executable, 'field_tools.py', 'drive-check']
                try:
                    return subprocess.run(args, capture_output=True, text=True, timeout=8.)
                except subprocess.TimeoutExpired:
                    return subprocess.CompletedProcess(args, 124)

            def recheck_guard():
                guard_state = latest.get('guard', {})
                now = time.monotonic()
                safe_data = (all(now-received_at.get(key, -1e9) < .5
                                 for key in ('guard', 'ir', 'torque', 'motor'))
                             and latest.get('ir') == [0, 0, 0, 0]
                             and guard_state.get('ir_fresh') and guard_state.get('ir_raw') == [0, 0, 0, 0]
                             and latest.get('torque') is False and latest.get('motor') == [0., 0.])
                if not safe_data:
                    print('四路 IR 尚未全白、狀態過期或車未停妥，暫不能重查。', flush=True)
                    return False
""" + ("""                if scoped_guard and (guard_state.get('ir_locked') or guard_state.get('boundary_latched')):
                    print('菱形 Guard 本輪已鎖停，請按 Q 結束並恢復原 Guard。', flush=True)
                    return False
                return True
""" if full else """\
                if guard_state.get('ir_locked') or guard_state.get('boundary_latched'):
                    recovery_env = dict(os.environ, C05_REVIEWED_RECOVERY_LOCK_FD=str(lock.fileno()))
                    outcome = subprocess.run([sys.executable, '-B', '-c', """ + repr(guard_recovery) + """],
                                             env=recovery_env, pass_fds=(lock.fileno(),), check=False)
                    return outcome.returncode == 0
                return True
""") + """\

            panel.phase = 'checking'
            preflight = guard_preflight()
            display_reason = None
            while preflight.returncode:
                spin()
                update_health()
                guard_state = latest.get('guard', {})
                ir = latest.get('ir')
                if ir is not None and len(ir) == 4 and any(ir):
                    panel.phase = 'review_ir_black'
                    reason = 'IR 讀黑 ' + str(ir)
                elif guard_state.get('ir_locked') or guard_state.get('boundary_latched'):
                    panel.phase = 'review_ir_retry'
                    reason = '四路讀白，Guard 尚有鎖停紀錄'
                else:
                    panel.phase = 'review_check_failed'
                    reason = 'Guard 或控制來源未就緒'
                if reason != display_reason:
                    print(reason + '。暖機已保留，確認右下起點與朝向後按 R 重查，Q 結束。', flush=True)
                    display_reason = reason
                if not select.select([sys.stdin], [], [], 0)[0]:
                    continue
                answer = sys.stdin.readline()
                if not answer or answer.strip().lower() == 'q':
                    return
                if answer.strip().lower() == 'r' and recheck_guard():
                    event('pose_confirmed', dict(anchor='right-start-facing-left', retry=True))
                    preflight = guard_preflight()
            panel.phase = 'checking'
            latest.pop('vision', None)
            received_at.pop('vision', None)
""" + ("            child('diamond')\n" if full else '') + """\
            (dest / 'pose.confirmed').touch()
        else:
            child('drive' if live else 'shadow')""",
)


if not full:
    replace_once(
        "                    and names(n.get_subscriptions_info_by_topic(t['cmd'])) == ['c05_v5_robot_guard']",
        "                    and sorted(names(n.get_subscriptions_info_by_topic(t['cmd'])))\n"
        "                        == sorted([n.get_name(), 'c05_v5_robot_guard'])",
    )
else:
    replace_once(
        """                args = [sys.executable, 'field_tools.py', 'drive-check']
                try:
                    return subprocess.run(args, capture_output=True, text=True, timeout=8.)
                except subprocess.TimeoutExpired:
                    return subprocess.CompletedProcess(args, 124)""",
        """                deadline = time.monotonic() + 5.
                clear_since = None
                reason = 'guard_or_graph_not_ready'
                while time.monotonic() < deadline:
                    spin()
                    update_health()
                    now = time.monotonic()
                    guard_state = latest.get('guard', {})
                    lock_event = guard_state.get('boundary_event')
                    if lock_event and guard_state.get('boundary_latched'):
                        reason = lock_event.get('cause', 'boundary_latched')
                        break
                    odom = latest.get('odom')
                    safe = (all(now-received_at.get(key, -1e9) < .25
                                for key in ('guard', 'ir', 'torque', 'motor', 'odom'))
                            and guard_state.get('ready') is True and guard_state.get('forwarding') is False
                            and guard_state.get('ir_fresh') is True and guard_state.get('ir_raw') == [0, 0, 0, 0]
                            and not guard_state.get('ir_locked') and not guard_state.get('boundary_latched')
                            and guard_state.get('speed_mps') == cfg['cruise_mps']
                            and guard_state.get('turn_rps') == cfg['practice_turn_cap_rps']
                            and guard_state.get('wheel_speed_limit_mps') == cfg['guard_wheel_cap_mps']
                            and latest.get('ir') == [0, 0, 0, 0] and latest.get('torque') is False
                            and latest.get('motor') == [0., 0.]
                            and odom is not None and abs(odom[-2]) < .005 and abs(odom[-1]) < .04
                            and n.count_publishers(t['cmd']) == 0
                            and [p.node_name for p in n.get_publishers_info_by_topic(t['motor'])]
                                == ['c05_v5_robot_guard']
                            and [p.node_name for p in n.get_publishers_info_by_topic(t['guard'])]
                                == ['c05_v5_robot_guard']
                            and 'c05_v5_robot_guard' in
                                [s.node_name for s in n.get_subscriptions_info_by_topic(t['cmd'])]
                            and 'geometry_msgs/msg/TwistStamped' in
                                dict(n.get_topic_names_and_types()).get(t['cmd'], []))
                    if not safe:
                        clear_since = None
                    elif clear_since is None:
                        clear_since = now
                    elif now-clear_since >= .65:
                        event('inline_guard_preflight', dict(result='ready'))
                        return subprocess.CompletedProcess([], 0)
                event('inline_guard_preflight', dict(result=reason))
                return subprocess.CompletedProcess([], 1)""",
    )
    replace_once(
        "            display_reason = None\n            while preflight.returncode:",
        """            display_reason = None
            timeout_retry_used = False

            def recover_prestart_ir_timeout():
                nonlocal scoped_guard
                clear_since = None
                deadline = time.monotonic() + 7.
                while time.monotonic() < deadline:
                    spin()
                    update_health()
                    if select.select([sys.stdin], [], [], 0)[0]:
                        return None
                    now = time.monotonic()
                    guard_state = latest.get('guard', {})
                    lock_event = guard_state.get('boundary_event') or {}
                    odom = latest.get('odom')
                    safe = (all(now-received_at.get(key, -1e9) < .25
                                for key in ('guard', 'ir', 'torque', 'motor', 'odom'))
                            and latest.get('ir') == [0, 0, 0, 0]
                            and guard_state.get('ir_fresh') and guard_state.get('ir_raw') == [0, 0, 0, 0]
                            and guard_state.get('ready') and guard_state.get('forwarding') is False
                            and guard_state.get('ir_locked') and guard_state.get('boundary_latched')
                            and lock_event.get('cause') == 'IR_TIMEOUT'
                            and lock_event.get('raw') == [0, 0, 0, 0]
                            and lock_event.get('approach_was_forward') is False
                            and latest.get('torque') is False and latest.get('motor') == [0., 0.]
                            and odom is not None and abs(odom[-2]) < .005 and abs(odom[-1]) < .04
                            and n.count_publishers(t['cmd']) == 0
                            and [p.node_name for p in n.get_publishers_info_by_topic(t['motor'])]
                                == ['c05_v5_robot_guard'])
                    if not safe:
                        clear_since = None
                    elif clear_since is None:
                        clear_since = now
                    elif now-clear_since >= 2.:
                        break
                else:
                    event('prestart_ir_timeout_recovery', dict(result='stationary_conditions_unconfirmed'))
                    return None
                event('prestart_ir_timeout_recovery', dict(result='restarting_scoped_guard', evidence=lock_event))
                print('四路 IR 已連續讀白且車已停穩，重新自檢一次。', flush=True)
                result = subprocess.run([sys.executable, '-B', '-c', """ + repr(guard_program) + """,
                                         'restore_stock_after_trial.py', str(dest / 'yellow-marker-guard')],
                                        timeout=15., check=False)
                if result.returncode:
                    event('prestart_ir_timeout_recovery', dict(result='stock_restore_failed', code=result.returncode))
                    return result
                scoped_guard = False
                latest.pop('guard', None)
                received_at.pop('guard', None)
                result = guard_preflight()
                event('prestart_ir_timeout_recovery', dict(result='self_check', code=result.returncode))
                return result

            while preflight.returncode:""",
    )
    replace_once(
        "                ir = latest.get('ir')\n                if ir is not None",
        """                ir = latest.get('ir')
                lock_event = guard_state.get('boundary_event') or {}
                if (scoped_guard and not timeout_retry_used and guard_state.get('ir_locked')
                        and lock_event.get('cause') == 'IR_TIMEOUT'
                        and lock_event.get('approach_was_forward') is False
                        and not select.select([sys.stdin], [], [], 0)[0]):
                    timeout_retry_used = True
                    print('啟動時 IR 曾短暫中斷，正在確認四路讀值與停車狀態。', flush=True)
                    recovered = recover_prestart_ir_timeout()
                    if recovered is not None:
                        preflight = recovered
                        continue
                if ir is not None""",
    )


replace_once(
    "            elif reviewed:\n                token=current_review(latest.get('plan',{}), latest.get('status',{}))",
    """            elif reviewed:
                plan = latest.get('plan', {})
                status = latest.get('status', {})
                guard_state = latest.get('guard', {})
                if (status.get('pose') and status.get('state') == 'ready' and plan.get('next')
                        and time.monotonic() - received_at.get('plan', -1e9) < .75):
                    panel.route = dict(points=[status['pose'][:2], *plan['next']], targets=plan['targets'],
                                       pose=status['pose'], tracks=latest.get('tracks', []),
                                       extents=cfg['measured_front_rear_bodyhalf_platehalf_m'][:3])
                if guard_state.get('ir_locked') or guard_state.get('boundary_latched'):
                    if panel.phase != 'review_ir_locked':
                        failure = guard_state.get('boundary_event') or {}
                        print('等待確認路線時 Guard 鎖停：', failure.get('cause', guard_state.get('reason')),
                              '，IR 中斷秒數：', failure.get('ir_gap_seconds'), flush=True)
                    panel.phase = 'review_ir_locked'
                elif panel.route is not None:
                    panel.phase = 'review_checking'
                if select.select([sys.stdin], [], [], 0)[0]:
                    answer = sys.stdin.readline()
                    if not answer or answer.strip().lower() == 'q':
                        raise KeyboardInterrupt
                    print('自檢尚未通過，Enter 不會出發。', flush=True)
                token=current_review(latest.get('plan',{}), latest.get('status',{}))""",
)
replace_once(
    "                    print('Press Enter to start this route, or Q to quit.',flush=True)",
    """                    panel.phase = 'review'
                    print('自檢通過，已核對相機定位、里程計、四路 IR、Guard、扭力關閉與控制來源。', flush=True)
""" + ("""                    yellow_positions = [str(i) for i, target in enumerate(plan['targets'], 1) if target[1] == 'yellow']
                    print('黃瓶已排入第 ' + '、'.join(yellow_positions) + ' 個目標' if yellow_positions
                          else '黃瓶未排入本輪首條路線。', flush=True)
""" if full else '') + """\
                    print('看完本輪路線後按 Enter 出發，或輸入 Q 結束。', flush=True)""",
)
replace_once(
    "                    panel.phase='review' if valid and token==shown_token else 'stale'",
    """                    guard_state = latest.get('guard', {})
                    if valid and token == shown_token:
                        panel.phase = 'review'
                    elif guard_state.get('ir_locked') or guard_state.get('boundary_latched'):
                        panel.phase = 'review_ir_locked'
                    else:
                        panel.phase = 'stale'""",
)
replace_once(
    "        if live:\n            armed=True",
    """        if reviewed and (current_review(latest.get('plan', {}), latest.get('status', {})) != shown_token
                         or not reviewed_graph()
                         or not stationary_inputs(latest, received_at, time.monotonic())):
            raise RuntimeError('自檢或路線已變更，未啟用馬達。')
        if live:
            armed=True""",
)

health_panel.PAGE = health_panel.PAGE.replace(
    "checking:'啟動自檢與規劃中',review:'請檢視首條路線，再回終端按 Enter'",
    "checking:'啟動自檢與規劃中',"
    "warming:'正在暖機 · 相機辨識與規劃器',"
    "waiting_pose:'暖機完成 · 車放穩後在終端輸入 POSE',"
    "review_checking:'候選路線 · 等待自檢通過',"
    "review_ir_black:'IR 正在讀黑 · 保留暖機，確認探頭下方後按 R',"
    "review_ir_retry:'IR 已讀白，Guard 仍鎖停 · 回終端按 R 重查',"
    "review_check_failed:'Guard 或控制來源未就緒 · 保留暖機，R 重查',"
    "review_ir_locked:'IR 鎖停 · 自檢未通過，禁止出發',"
    "review:'自檢通過 · 看完本輪路線後，回終端按 Enter 出發'",
).replace(
    '<p id="targets" class="meta">等待首條路線</p>',
    '<p id="targets" class="meta">等待首條路線</p><p id="selfCheck" class="meta" hidden></p>',
).replace(
    "  by('phase').textContent=phases[d.phase]||'等待啟動狀態';",
    "  by('phase').textContent=phases[d.phase]||'等待啟動狀態';\n"
    "  by('selfCheck').hidden=d.phase!=='review';\n"
    "  by('selfCheck').textContent='已核對相機定位、里程計、四路 IR、Guard、扭力關閉與控制來源。';",
).replace(
    "}catch{clearHealth();by('phase').textContent='啟動監看已斷線';",
    "}catch{clearHealth();by('selfCheck').hidden=true;by('phase').textContent='啟動監看已斷線';",
)
if full:
    health_panel.PAGE = health_panel.PAGE.replace('AERC C05 連續預覽', 'AERC C05 V3 全場預覽').replace(
        '<p id="selfCheck" class="meta" hidden></p>',
        '<p id="selfCheck" class="meta" hidden></p><p id="yellowTargets" class="meta" hidden></p>',
    ).replace(
        "  by('targets').textContent=(route&&d.phase==='stale'?'保留上一條路線 · ':'')+order;",
        "  by('targets').textContent=(route&&d.phase==='stale'?'保留上一條路線 · ':'')+order;\n"
        "  const yellow = route ? route.targets.flatMap((row,i)=>row[1]==='yellow'?[i+1]:[]) : [];\n"
        "  by('yellowTargets').hidden=!route;\n"
        "  by('yellowTargets').textContent=yellow.length?'黃瓶已排入第 '+yellow.join('、')+' 個目標':'本輪首條路線未排入黃瓶';",
    )
if full:
    anchor = "            guard=latest.get('guard',{})\n            plans=latest.get('plan',{}).get('targets',[])"
    replace_once(anchor, "\n            if panel is not None:\n                live_plan = latest.get('plan', {})\n                status = latest.get('status', {})\n                now = time.monotonic()\n                if (status.get('pose') and now-received_at.get('plan', -1e9) < 1.0\n                        and now-received_at.get('status', -1e9) < .5):\n                    pose = status['pose']\n                    panel.route = dict(points=[pose[:2], *live_plan.get('next', [])],\n                        targets=live_plan.get('targets', []), pose=pose,\n                        extents=cfg['measured_front_rear_bodyhalf_platehalf_m'][:3],\n                        tracks=latest.get('tracks', []), sweep_zone=live_plan.get('sweep_zone'),\n                        next_batch=live_plan.get('next_batch', []),\n                        batch_pending=live_plan.get('batch_pending', False),\n                        drive_state=status.get('state'))\n" + anchor)
    health_panel.PAGE = health_panel.PAGE.replace(
        '<p id="targets" class="meta">等待首條路線</p>',
        '<p id="targets" class="meta">等待首條路線</p><p id="batchStatus" class="meta"></p>',
    ).replace(
        "  drawMap(d.field,route);",
        "  drawMap(d.field,route);\n"
        "  const sweep = ['右下','左下','左上','右上'];\n"
        "  const batch = route?.next_batch || [];\n"
        "  by('batchStatus').textContent = d.phase==='running' && Number.isInteger(route?.sweep_zone) ? " 
        "  sweep[route.sweep_zone] + (batch.length ? ' · 下一批已排 '+batch.length+' 個目標' : " 
        "  route.batch_pending ? ' · 正在規劃下一批' : route.drive_state==='waiting_for_route' ? ' · 等待接續路線' : '') : '';\n",
    )

"""Archive the existing preview JPEGs against the operator's telemetry clock."""
import json
import math
from os import fstat
import shutil
import time
from threading import Event, Thread


def battery_reading(message):
    # The stock TurtleBot3 Humble node exposes OpenCR's value on a 0–100 scale.
    volts = float(message.voltage)
    percent = float(message.percentage)
    if not message.present or not math.isfinite(volts) or volts <= 0:
        return None
    return {
        'voltage_v': volts,
        'estimated_percent': percent if math.isfinite(percent) and 0 <= percent <= 100 else None,
    }


def current_battery(sample, now):
    if sample is None:
        return None
    received, reading = sample
    return reading if now - received < 5.0 else None


class CameraArchive:
    def __init__(self, directory, clock_start):
        self.directory = directory
        self.clock_start = clock_start
        self.stop = Event()
        self.frame_count = 0
        self.error = None
        self.thread = Thread(target=self._write, daemon=True)

    def start(self):
        self.thread.start()

    def _write(self):
        source = self.directory / 'dashboard-camera.jpg'
        last_frame = None
        next_disk_check = 0.
        try:
            with (self.directory / 'camera.mjpeg').open('xb') as stream, (
                self.directory / 'camera-index.jsonl'
            ).open('x', encoding='utf-8', buffering=1) as index:
                while True:
                    now = time.monotonic()
                    if now >= next_disk_check:
                        if shutil.disk_usage(self.directory).free < 256 * 1024**2:
                            raise OSError('Less than 256 MiB free for camera recording.')
                        next_disk_check = now + 2.
                    try:
                        with source.open('rb') as image:
                            stamp = fstat(image.fileno()).st_mtime_ns
                            if stamp != last_frame:
                                data = image.read()
                                if data.startswith(b'\xff\xd8') and data.endswith(b'\xff\xd9'):
                                    offset = stream.tell()
                                    stream.write(data)
                                    stream.flush()
                                    index.write(json.dumps({
                                        'elapsed_s': round(time.monotonic() - self.clock_start, 5),
                                        'offset': offset, 'bytes': len(data),
                                    }) + '\n')
                                    self.frame_count += 1
                                    last_frame = stamp
                    except FileNotFoundError:
                        pass
                    if self.stop.wait(.08):
                        break
        except OSError as error:
            self.error = str(error)

    def close(self):
        self.stop.set()
        self.thread.join(timeout=2.)
        if self.thread.is_alive():
            self.error = 'Timed out closing the camera archive.'

VISION = "import inspect\nimport runpy\nfrom c05 import vision\nsource = inspect.getsource(vision.serve)\nanchor = 'next_dashboard=time.monotonic()+1.'\nif source.count(anchor) != 1:\n    raise RuntimeError('V3 camera recorder source changed.')\nexec(compile(source.replace(anchor, 'next_dashboard=time.monotonic()+.25'),\n             vision.__file__, 'exec'), vars(vision))\nrunpy.run_module('c05.live', run_name='__main__')\n"

def once(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f'Expected a single V3 patch location: {old[:100]}')
    return text.replace(old, new, 1)

def patch_operator(source):
    source = once(source, '    from nav_msgs.msg import Odometry',
                  '    from nav_msgs.msg import Odometry\n    from sensor_msgs.msg import BatteryState')
    source = once(source, "    cfg['planner']='three' if trial else 'race'",
                  """    practice = task == 'reviewed-full-race' and os.environ.get('C05_V3_PRACTICE') == 'true'
    cfg['practice_no_time_limit'] = practice
    cfg['planner']='three' if trial else 'race'""")
    full_vision_anchor = "        if kind in ('vision', 'diamond'):"
    if full_vision_anchor in source:
        source = once(source, full_vision_anchor,
                      "        if kind == 'vision':\n"
                      f"            args = [sys.executable, '-u', '-c', {VISION!r}, kind, '--config', str(profile)]\n"
                      + full_vision_anchor)
    source = once(source, '    panel=None\n    last_health=None',
                  """    panel=None
    last_health=None
    archive=CameraArchive(dest,start_at) if health is not None else None
    archive_reported=False

    def battery_callback(message):
        now = time.monotonic()
        reading = battery_reading(message)
        previous = panel.battery
        panel.battery = (now, reading)
        if now - received_at.get('battery', -1e9) >= 1. or (
            previous is not None and (previous[1] is None) != (reading is None)
        ):
            event('battery', reading)""")
    source = once(source, '        nonlocal last_health',
                  '        nonlocal last_health, archive_reported')
    source = once(source, '        health.poll()',
                  """        panel.recording = archive.frame_count > 0 and archive.error is None
        panel.recording_error = archive.error is not None
        if archive.error is not None and not archive_reported:
            archive_reported=True
            event('camera_archive_error', archive.error)
            print('鏡頭存檔中斷', archive.error, flush=True)
        health.poll()""")
    source = once(source, "            print(f'Browser dashboard: http://127.0.0.1:{panel.port}/',flush=True)",
                  """            panel.practice=practice
            subscribe(n,BatteryState,'/battery_state',battery_callback,qos)
            archive.start()
            event('recording_started', dict(practice=practice, camera='camera.mjpeg',
                                            frame_index='camera-index.jsonl'))
            if practice:
                print('全場練習 · 無 60 秒上限 · 出發後按 Ctrl+C 結束',flush=True)
            print(f'Browser dashboard: http://127.0.0.1:{panel.port}/',flush=True)""")
    source = once(source, "        event('start',task);deadline=time.monotonic()+(18 if trial else 63)",
                  """        event('start',task)
        deadline=float('inf') if practice else time.monotonic()+(18 if trial else 63)""")
    return once(source, "        if scoped_guard:\n            subprocess.run(",
                """        if archive is not None and archive.thread.ident is not None:
            archive.close()
            event('camera_archive_closed', dict(frames=archive.frame_count,error=archive.error))
        if scoped_guard:
            subprocess.run(""")

def patch_panel(health_panel):
    import inspect

    health_panel.current_battery = current_battery
    source = inspect.getsource(health_panel.HealthPanel)
    source = once(source, '        self.health = None', """        self.health = None
        self.battery = None
        self.practice = False
        self.recording = False
        self.recording_error = False""")
    source = once(source, 'sample_age_seconds=None)',
                  """sample_age_seconds=None, practice=panel.practice,
                                recording=panel.recording, recording_error=panel.recording_error,
                                battery=current_battery(panel.battery,time.monotonic()))""")
    exec(compile(source, health_panel.__file__, 'exec'), vars(health_panel))
    page = health_panel.PAGE
    page = once(page, '<small id="updated"', '<span>電池 <b id="battery">—</b></span>\n  <small id="updated"')
    page = once(page, '<span id="cameraState">等待影像</span></div>',
                '<span id="cameraState">等待影像</span></div><p id="recording" class="meta"></p>')
    page = once(page, "['temp','volts','supply']", "['temp','volts','supply','battery']")
    page = once(page, "  drawMap(d.field,route);", """  const battery=d.battery;
  by('battery').textContent=battery
    ? (battery.estimated_percent===null?'':'約 '+Math.round(battery.estimated_percent)+'% · ')
      +battery.voltage_v.toFixed(2)+' V'
    : '—';
  by('recording').textContent=d.recording_error?'鏡頭存檔中斷':d.recording?'鏡頭記錄中':'等待鏡頭記錄';
  if(d.practice)document.querySelector('h1').textContent='AERC C05 V3 全場練習 · 無 60 秒上限';
  drawMap(d.field,route);""")
    health_panel.PAGE = once(page, "}catch{clearHealth();",
                            "}catch{clearHealth();by('recording').textContent='';")

source = patch_operator(source)
patch_panel(health_panel)
sys.argv[:] = [str(path), selected_mode]
exec(compile(source, str(path), 'exec'), {'__file__': str(path), '__name__': '__main__', 'CameraArchive': CameraArchive, 'battery_reading': battery_reading})
C05_REVIEWED_PREVIEW
    )
fi

sample_dir=$(mktemp -d "$HOME/ros2_ws/.c05-v3-health.XXXXXX")
sample_pid=
cleanup() {
    if [[ -n $sample_pid ]]; then
        kill "$sample_pid" 2>/dev/null || true
        wait "$sample_pid" 2>/dev/null || true
    fi
    rm -f -- "$sample_dir/readings.json" "$sample_dir/readings.next"
    rmdir -- "$sample_dir"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

sample_health() {
    local flags volts
    flags=$(timeout 1 /usr/bin/vcgencmd get_throttled 2>/dev/null) || flags=
    [[ $flags =~ ^throttled=0x[0-9a-fA-F]+$ ]] || flags=
    volts=$(timeout 1 /usr/bin/vcgencmd pmic_read_adc 2>/dev/null |
        awk '/^[[:space:]]*EXT5V_V / { split($0, val, "="); sub(/V$/, "", val[2]); print val[2] }') || volts=
    [[ $volts =~ ^[0-9]+\.[0-9]+$ ]] || volts=
    printf '[%s,"%s","%s"]\n' "$(date +%s.%N)" "$volts" "$flags" > "$sample_dir/readings.next"
    mv -fT -- "$sample_dir/readings.next" "$sample_dir/readings.json"
}
sample_health
tty=()
if ! $health_only; then
    (while sleep 2; do sample_health; done) &
    sample_pid=$!
    tty=(-it)
fi

bootstrap=$(cat <<'PY'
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
kind, mode, diagnostic = sys.argv[1:]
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
PY
)

docker exec "${tty[@]}" -e "C05_HEALTH_PORT=$port" -e "C05_V3_PRACTICE=$practice" \
    -e "C05_HOST_HEALTH_FILE=/root/ros2_ws/${sample_dir##*/}/readings.json" \
    -w "$project" humble bash -c '
    set -e
    source /opt/ros/humble/setup.bash
    if [[ -d /dev/shm/c05-b3-stock-py310-0/site ]]; then
        export PYTHONPATH="/dev/shm/c05-b3-stock-py310-0/site${PYTHONPATH:+:$PYTHONPATH}"
        export NUMBA_CACHE_DIR=/dev/shm/c05-b3-stock-py310-0/jit
    fi
    export OPENBLAS_NUM_THREADS=1
    exec .venv/bin/python -B -c "$1" "$2" "$3" "$4"
' bash "$bootstrap" "$health_only" "$mode" "$diagnostic"
