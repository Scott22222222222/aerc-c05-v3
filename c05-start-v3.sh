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
moved_stationary=false
if [[ ${1:-} == --stationary-check && ${2:-} == --moved-layout && $# == 2 ]]; then
    moved_stationary=true
    set -- --reviewed-full-race
fi
target=${1:---stationary-check}
c05_replay() {
    local replay_tty=()
    if [[ -t 0 && -t 1 ]]; then replay_tty=(-it); fi
    docker exec "${replay_tty[@]}" humble python3 -B -c 'exec(compile(__import__("gzip").decompress(__import__("base64").b64decode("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")), "<V3 replay>", "exec"), {"__name__":"c05_readonly_replay","__file__":"/root/ros2_ws/Replay-C05-Preview.py"})' "$@"
}
case "$target" in
    --replay)
        if $health_only || (( $# != 1 )); then exit 2; fi
        if $check_only; then c05_replay check; else c05_replay serve; fi
        exit
        ;;
    --replay-export)
        if $check_only || $health_only || (( $# != 2 )); then exit 2; fi
        c05_replay export "$2"
        exit
        ;;
    --replay-mark-copied)
        if $check_only || $health_only || (( $# != 4 )); then exit 2; fi
        c05_replay acknowledge "$2" "$3" "$4"
        exit
        ;;
esac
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
        printf 'C05_FULL_CONTINUATION_PROFILE cruise=0.22 moving_yaw=0.50 pivot_yaw=0.50 wheel_cap=0.22 perimeter=whole_vehicle yellow_handoff=white_lower batch=grouped_score diamond_input=raw\n'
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

VISION = "import inspect\nimport runpy\nfrom c05 import vision\nsource = inspect.getsource(vision.serve)\nanchor = 'next_dashboard=time.monotonic()+1.'\nif source.count(anchor) != 1:\n    raise RuntimeError('V3 camera recorder source changed.')\nexec(compile(source.replace(anchor, 'next_dashboard=time.monotonic()+.25'),\n             vision.__file__, 'exec'), vars(vision))\nfrom c05 import perception\noriginal_measurement = perception.bottle_measurement\ndef corrected_measurement(*args, **kwargs):\n    result = original_measurement(*args, **kwargs)\n    if result is None or result[0] not in ('blue', 'red', 'yellow'):\n        return result\n    color, forward, left = result\n    corrected = (forward, left+-0.06373262069945135)\n    diagnostics = args[10] if len(args)>10 else kwargs.get('diagnostics')\n    if diagnostics is not None:\n        diagnostics['pre_lateral_correction_axle_xy_m'] = (forward, left)\n        diagnostics['lateral_offset_m'] = -0.06373262069945135\n        diagnostics['axle_xy_m'] = corrected\n    return color, *corrected\nperception.bottle_measurement = corrected_measurement\nprint('C05_BLUE_LATERAL_CORRECTION_ACTIVE', -0.06373262069945135, flush=True)\nrunpy.run_module('c05.live', run_name='__main__')\n"

def once(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f'Expected a single V3 patch location: {old[:100]}')
    return text.replace(old, new, 1)

def patch_operator(source):
    source = once(source, "    cfg=json.loads(CONFIG.read_text())", "    cfg=json.loads(CONFIG.read_text())\n    if stationary_check:\n        cfg['weights'] = '/root/ros2_ws/c05-diamond-trial-09b6a3bc53/weights/bottles_c05_5class-055ca41ccf1e.pt'\n        cfg['classes'] = {name + '_plastic_bottle': name for name in ('blue', 'green', 'red', 'yellow')}\n        print('STATIONARY_YOLO5_COLORS_LATERAL_ACTIVE', flush=True)")
    source = once(source, "left (type POSE): ')", "left (type POSE):" + chr(92) + "n')")
    child = "        proc=subprocess.Popen([sys.executable,'-u','-m','c05.live',kind,'--config',str(profile)],"
    source = once(source, child,
        "        args = [sys.executable,'-u','-m','c05.live',kind,'--config',str(profile)]" + chr(10)
        + "        if stationary_check and kind == 'vision':" + chr(10)
        + f"            args = [sys.executable,'-u','-c',{VISION!r},kind,'--config',str(profile)]" + chr(10)
        + "        proc=subprocess.Popen(args,")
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

def add_managed_stop(source, stationary=False):
    def once(old,new):
        nonlocal source
        if source.count(old)!=1:
            raise ValueError("Stop overlay anchor not unique: "+old[:100])
        source=source.replace(old,new)

    once("    rclpy.init();n=rclpy.create_node('c05_b3_field_logger')",
         "    from rclpy.signals import SignalHandlerOptions\n"
         "    rclpy.init(signal_handler_options=SignalHandlerOptions.NO)\n"
         "    n=rclpy.create_node('c05_b3_field_logger')")
    once('    def stop_signal(*_):raise KeyboardInterrupt\n'
         '    for sig in (signal.SIGTERM,signal.SIGHUP):signal.signal(sig,stop_signal)',
         '''    stop_reason = None

    def stop_signal(signum, _frame):
        nonlocal stop_reason
        stop_reason = signal.Signals(signum).name
        raise KeyboardInterrupt

    def running_stop_key():
        if not select.select([sys.stdin], [], [], 0)[0]:
            return None
        answer = sys.stdin.readline()
        if not answer:
            return 'terminal_eof'
        if answer.strip().lower() == 'q':
            return 'operator_q'
        return None

    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, stop_signal)''')
    if not stationary:
        once('        yellow_selected=False\n        while time.monotonic()<deadline:\n            spin()',
         '''        yellow_selected=False
        while time.monotonic()<deadline:
            stop_requested = running_stop_key()
            if stop_requested:
                stop_reason = stop_requested
                break
            spin()''')
    once("    finally:\n        if launched and rclpy.ok() and stop.service_is_ready():",
         """    except KeyboardInterrupt:
        if stop_reason is None:
            stop_reason = 'operator_interrupt'
    finally:
        for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            signal.signal(sig, signal.SIG_IGN)
        if stop_reason:
            event('operator_stop_requested', dict(reason=stop_reason))
            print('C05_STOP_REQUESTED', stop_reason, flush=True)
        if launched and rclpy.ok() and stop.service_is_ready():""")
    once("""                while latest.get('torque') is not False and time.monotonic()<until:
                    rclpy.spin_once(n,timeout_sec=.06)
                print('試跑後馬達扭力',latest.get('torque'),flush=True)""",
         """                powered_off = False
                requested_at = time.monotonic()
                while time.monotonic() < until:
                    rclpy.spin_once(n,timeout_sec=.06)
                    if (latest.get('torque') is False
                            and all(received_at.get(k, -1e9) >= requested_at for k in ('torque','motor','odom'))
                            and latest.get('motor') == [0.,0.] and abs(latest['odom'][-2]) < .005
                            and abs(latest['odom'][-1]) < .04):
                        powered_off = True
                        break
                event('operator_torque_off', dict(verified=powered_off))
                if powered_off:
                    print('試跑後馬達扭力 False', flush=True)
                else:
                    print('C05_TORQUE_OFF_UNVERIFIED', flush=True)""")
    if stationary:
        once("                        while time.monotonic() < until:\n                            spin()",
             """                        print('C05_STATIONARY_STOP_KEY_READY', flush=True)
                        while time.monotonic() < until:
                            stop_requested = running_stop_key()
                            if stop_requested:
                                stop_reason = stop_requested
                                break
                            spin()""")
        once("        if armed and rclpy.ok():",
             "        if (armed or (stationary_check and stop_reason)) and rclpy.ok():")
    once("                if powered_off:"+chr(10),
         """                if powered_off:
                    def fresh(name):
                        return received_at.get(name, -1e9) >= requested_at
                    if (fresh('motor') and latest.get('motor') == [0.,0.]
                            and fresh('odom') and abs(latest['odom'][-2]) < .005
                            and abs(latest['odom'][-1]) < .04):
                        print('C05_STOPPED_AND_TORQUE_OFF', flush=True)
""")
    source=source.replace('出發後按 Ctrl+C 結束','出發後可按 Q 再按 Enter，或按 Ctrl+C 結束')
    return source


source = patch_operator(source)
source = add_managed_stop(source, stationary=True)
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
    if $practice; then
        c05_replay prune || echo 'C05 camera cleanup did not complete; continuing practice.' >&2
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
        "            cfg['cruise_mps']=.22\n"
        "            cfg['practice_turn_cap_rps']=.50\n"
        "            cfg['white_lower_diamond']=True")
    planner_bootstrap = planner_bootstrap.replace(
        "source = raw.decode('utf-8').replace('\\r\\n', '\\n')",
        "import base64\nimport gzip\n\nmodule_path = Path('c05/world.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '8b8c3469b82350c260e1099a7b8a3d287a1bb281759faa5c9e0306fc8c78553b':\n    raise SystemExit('Full-field world source changed; warm-up cancelled.')\nfrom c05 import world as module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(module_path), 'exec'), module.__dict__)\nmodule_path = Path('c05/planner.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != 'f050425f41253ea3eb44056a3322c7871cc53830b8043518829c9387fa5611d0':\n    raise SystemExit('Full-field planner changed; warm-up cancelled.')\nfrom c05 import planner as module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(module_path), 'exec'), module.__dict__)\nmodule_path = Path('c05/half_paths.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '09d8e554470d6219f13420d51816c739b5743212edd72229bb3be8904f2c9f70':\n    raise SystemExit('Full-field half_paths source changed; warm-up cancelled.')\nfrom c05 import half_paths as module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(module_path), 'exec'), module.__dict__)\nrace_path = Path('c05/race.py').resolve()\nif sha256(race_path.read_bytes()).hexdigest() != 'c1a07d27686fb5adf60fced67e128fec817012f6a6d7de784621d786951e7064':\n    raise SystemExit('V3 full-field race source changed; warm-up cancelled.')\nmodule_path = Path('c05/yellow_contact.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '8966e604b7c4873e6b2aacbb968a6e77613bcb0ef656a88986ef445b4f09a1eb':\n    raise SystemExit('Full-field yellow_contact source changed; warm-up cancelled.')\nfrom c05 import yellow_contact as module\nexec(compile(gzip.decompress(base64.b64decode('H4sIAAAAAAACCqVYW2/jthJ+968g3IdIMa3YTuLdDaKHYM+2XZy0XWy3T4Fh0BZtCStLKkXX1h70v3dmSF0oO8kWx4AdhyLn8s3MN0MPh8P3MtNSyYiJolC5WMdMZBErtRLJNtas2Jcx2+SKrXKtU1kyodnXLD9kLErELoetaxJQBsPhcJDsilxpthM6Hgw2Kt+xYL1Xf8Ex+ySWapdoaZ8VqcgyqeqHn/O9lpz9rmVhNxxylUb14x8/fnj8D2ef8hI2rVVelrJcrvIjZwclisHg8eHLh88Pj8vHj798/MJCFkymbwef/vj95+Uv9N/1fPDw6dPn3x7e1ys3t4P3jx8ePj/8+v6DXZrMB4NIbqxXMlquUymUV5DSrcx3UqvKvxsweCUbluW6WQ26Wzty7W58Kan3KmM/irSUtFgmkQx34ug1QlZ5VC1jkW54swQwaUlrPh1a5wpQK0NSFRwrb8NTn4K0YUnGvHFzUoFBrRzANNNmY2o2onqOH77f9Uikqddx4P54T9g/XRySSMcXi3HnYeObfWH2dM9W9dlYYkK5h8mWI6/QGuvVS2jZBTIxq7xODnhpkklO0LvujjraeN/W/svBzTmJGHUX/HOiCFiwA72pAQMoy4vFyP67xUDaNd8k2k6or1ItC1GWYittupVQAiVnUJArWSPyA/uvlAXTsbTrDMoF7aKln/ZCRRe0JtWYrFhBKKA2Eh0zlUM1oXmIEJNK5SogoYWIKO3nt4PaA9SNHpANbTDoNOrFZ8aAOweE4siLCoThuaDAtLykbS5UkGG7JPNoM+9lFSz2c6Wo/PsQjLw7wfu55Pii9nJgoK0ZDeAUSCyGwtoyRhbZJ1itl5zJY6KXJhghCeVNaMjZ8NccMsw1g85EiZJrneQZ7bDBQpxDUhsU3co6Rys9Vun4ggJpbQWbk2wbIrEGQots5hlngmpMJFBx+//R/H/07blSh40UlLksCymjEGNgnQ+mE7M5liICJSXE0JsEfBxM5xzf4+B6xvE9Dm4nHN/j4A2svMGVd7cc3g17OJC1/jSiRyB7PA2mbzl9wNebGccPv8m/dSyyLWVZfepEToiE71lQRuZAm2ZaqK3UIfaJGqVjDU/FrYh2e5Itjxw+qtAcxMwduyQybvsGnwTtUQimqoyiRsqpAmyh4dOi+f8H9jFbp3so3FLnRQF7mc5TqUS2htr8S2bsEMOHgCoTkFiwqPYZ6IpKbJ8ycAQvU5ltdRy2Fo5MyxsFk9ms2VqKXQHd2yTQWiap1zl8BW3vne9UeoL4K8TVs0dHU98tQqDtkABAwJIru+2yI9fBqjY4gKoEXzzs8h5BB4Ia0LhNSjjZiVDblXr1UwZFWz6GvYieQE/P2jWEMcn2sivUSVZqXKjmLCGjRO7sf01+TT4S66kTfTRSqB3132D2lgc31zyYT6Gc5j2Rm0RB9dqJybPNnttypz+CgySfnyYfSJ34DTK8LfwTMvZICzn//fjSmbMtkAR5XRhtq1LncSVJPWB9/5TtWzTr/OnZUOdIs++V8BB1U4tzwwNyOp2gH5BMpLAdk+FpPF1Yam9IG6Dfozgqsrgqcu05ox1xCXeGDJ//i+HPRTzOVfINBJJJtm/amZy2Q2MS2xwsvliwUW3cCKdeFxmIWBKBjh4QhhoPMFXA+jRAYGoOZfes16evZkxCy2TA546AfLMppaaOEkDrgIEbPt5BV7mGLzNYwQK4fuOfViOJwzbkHHIRwHxsui8VFPQWPvWbIHYeltRMrVj3IT+XcBuxRmK2wSwSlNmKC0Nw1QibBCdnUTz5bIRw6lbm+7iRcRmAO6c19HwPPdWAzbQje9TKNoG7DOa3PrffrR9Xs1OdiKOJFIJoY3ZecQQDxRKnvCYXRvaA1Xn2FCnY66VlJ9RCHtw9O5C7LAnBxySY3/h3L47waB3iXnf9DiJttXDjA+8YBDk491+UrEWStlRMRABcbP5W9q9lYxT/OvWeibuHSp5lYpqq+2RsR3U86L92ufm31IxCv4OZ+691Dk2r3O88SrgoKbXnCcBKBBV0qhWOYvDtdWvdVOAr9PNbUnhPBPZi9PRnUNCzP2sEnu6Akxf89MHiO9S1NFg3GA894QTtSdekUb45cQrKSbtxW44Zv5vz/KuswlTsVpGAm9rhDt5Pk4X/NHWnBtOpwafnmlyRyDXMeLRvRE1qercYtWqdzRgZnDj/r1j1Y4NTCYSmtBEwwxhZVQfnzKN+eCiDavNgjJ1cX6KNYlXCPHJ4eQzBLoUkUPM93idA3D0uAqankaIbkgm1saa5ynTlPH8zM/Ek8TZczzP4C7frWlRgjwJVydDS2Ldal9VNP5PZnwi8i01yBJKoZJrmh4v6mpNEPv9f8/1vGKe5hsvEV7j54f3Ytxfk+le+ZYcAvPqWXN+Na47ES7Lh+KVh/BCGdOPBcDh8SJNtBpiBjxKuM/t1TPeaWDKwS9YUQxwU52lUS2V7KJSUEePQL4iUAER9QOTuFa7bcxxDGhtN7OhSYh+BkHEwuzG/blAlNOvQfwft1Wi5zsGUut/TDcnr7h87Yn12hb8V2nmkN0bS/SmL5LF/h7I6Rqx7lWrsccwesRe1X1oFV4717cUwT8gXwu/SwIm3tBouCFwPs8YN53pGctpMgCxiz+SnLWGboYZt/gHF1fOFXRYAAA==')),\n             str(module_path), 'exec'), module.__dict__)\nmodule_path = Path('c05/half_planner.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '863c11b162c76a756976a542156dfe5044b4be32d903e8d7e8bef44fbc654761':\n    raise SystemExit('Full-field half_planner source changed; warm-up cancelled.')\nfrom c05 import half_planner as module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(module_path), 'exec'), module.__dict__)\nfrom c05 import race as race_module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(race_path), 'exec'), race_module.__dict__)\nsource = gzip.decompress(base64.b64decode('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')).decode('utf-8')\n\nfrom types import ModuleType\nimport sys\nmodule = ModuleType('c05.rolling_batch')\nmodule.__package__ = 'c05'\nsys.modules['c05.rolling_batch'] = module\nexec(compile(gzip.decompress(base64.b64decode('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')), 'c05/rolling_batch.py', 'exec'), module.__dict__)\nmodule = ModuleType('c05.white_lower_planner')\nmodule.__package__ = 'c05'\nsys.modules['c05.white_lower_planner'] = module\nexec(compile(gzip.decompress(base64.b64decode('H4sIAAAAAAACCo1UTW/bMAy9+1cQ2aF2q6rptuxQIMcNBfZVoNt6KApBselYqCwZktI2+/WjbDmJsw6YD7Ejkk+Pjx+z2ex7XWtlEGyHRpk1dFoagw5q6yA0CM+NCgjaPtNZK90jvazpLZ2TZVAlQq1QV3w2m2WZajvrAjmGJstqZ1vgjdS1GFGT/ZrOboaj5HXkcBuwSxZnNRFci5UMZTPaK+WDMmUQQbo1Bp98n63T1ehzYz0yuItHybxFTYmI0ppA1Hd+P2+vxdcsy0otvYe7mPCXmG9imB+wLa4yoMe6ShnptqLb+EbYLihrvGhhCTmfv5+zYvRCh5UYxFvCD7fBrLdUWIMQyqggRO5R1wzWaFsMbsugdBsVmW/ls9CqVYGR1HaFPl0eH7/piFjBdyD/ER7fWKMTSdFl5FPsIN/ANwudVCZgBT441SHI0Fd6SGCQmsNnxA6k1mDJ5nbEQZoq3cT3PCk33kknW08C9P9SEYjBoxgsO++VDUEjOfZFy3t+PFCbPfr7+cMUdIAh3/u9YYXUtbir7xL4fLHYWQnoCTWdHrmdpQ6gDz5/u/f3su00Rt6xnXmJSucJ44I854u9dnFYKlw7JHdlwEmzxnzO4N0H+rlcHBQuPg3KKo5aAnb0TxqfJ4Bi4lsi1SM2T+zmfBCIv7AkFad6J7RpGEVRRVLU6QDCX7b5+VgtThNhwvlUCgZzXvwD0dNERi3u42jmA25/S4QdZDlVF0mzI6B9U9LxBBUOFVR77S7ZKP/ZZfEwCelnNvVS/E6isCFnNhClm6YXqXoIVB6MDdTqBq/+YnLQWFx2tBCrPAbtkQglRh/4TUGcpCzhl9Qb/OicdfkJzVSpUbpUSBqtjmpOU+XsZt0cTFfq51TXk2K/KMrGRrWHNeGDDJRrWnsMHLY0siQygyflaXNVS6rsbzQeQ16w4xTjtlBSi0492bD8JHUsSloL1IWtNdV4espAbioVllGrgw52GDbO7DbQyG7gdbyX8/QuXmPKXm+F18kySLwGUv1vkf0BOk/ILcEGAAA=')), 'c05/white_lower_planner.py', 'exec'), module.__dict__)\n\nimport json\n")
    if 'gzip.decompress(' not in planner_bootstrap:
        raise SystemExit('V3 full-field continuation overlay did not attach.')

if full:
    motion_entry = "exec(compile(source.replace(ros_start, pose_gate + ros_start), str(path), 'exec'),"
    if planner_bootstrap.count(motion_entry) != 1:
        raise SystemExit('Moved-layout bootstrap anchor changed; cancelled.')
    planner_bootstrap = planner_bootstrap.replace(motion_entry, 'from c05 import rolling_batch as c05_edge_experiment\nexec(compile("def bottle_legs(pose, bottle, remaining, geometry, cruise, yaw_limit, *, wider_sweep=False):\\n    if bottle.fixed or math.dist((pose.x,pose.y),(bottle.x,bottle.y)) > 1.8:\\n        return\\n    bearing = math.atan2(bottle.y-pose.y, bottle.x-pose.x)\\n    turn = abs(wrap(bearing-pose.a))\\n    if turn > (2.40 if wider_sweep else 1.65):\\n        return\\n    shapes=((bend,.35,.33) for bend in (0., -.30, .30, -.60, .60))\\n    if wider_sweep and turn>.75:\\n        turn_side=math.copysign(1.,wrap(bearing-pose.a))\\n        shapes=(*shapes, *((turn_side*bend,u,v) for bend,u,v in\\n                           ((.58,.30,.52),(.85,.56,.46),(1.05,.56,.46),(.85,.30,.52))))\\n    for bend,u,v in shapes:\\n        heading = bearing+bend\\n        center = Pose(bottle.x,bottle.y,heading)\\n        offsets = (0.,)\\n        if bottle.color in (\'blue\',\'red\') and geometry.hit_half >= .075:\\n            offsets += (-.04,.04)\\n        for offset in offsets:\\n            x,y = center.xy(-geometry.front+.040,offset)\\n            path = hermite((pose.x,pose.y,pose.a,u),(x,y,heading,v),geometry,cruise)\\n            if not path:\\n                continue\\n            # Require contact at the nominal position and the hard-to-reach side\\n            # of the +/-3 cm position band for a proposed off-centre pass.\\n            if offset:\\n                uncertain = (center.xy(.03, math.copysign(.03,-offset)),)\\n            else:\\n                uncertain = ()\\n            positions = ((bottle.x,bottle.y), *uncertain)\\n            if not all(any(geometry.touched(step.p,px,py) for step in path)\\n                       for px,py in positions):\\n                continue\\n            seconds = route_seconds(pose,path,yaw_limit)\\n            if seconds <= remaining:\\n                yield seconds,path", \'<V3 moved-layout bottle legs>\', \'exec\'), vars(c05_edge_experiment))\nexec(compile(\'EASTWARD_LIMIT_M = 0.2\\nLEFT_SWEEP_X_M = 1.2\\ndef reverses_southwest(origin, path, zone):\\n    """After reaching the left sweep, keep going left/up instead of chasing east."""\\n    if zone != 1:\\n        return False\\n    from c05.rolling_batch import sweep_zone\\n    westmost = origin.x\\n    for step in path:\\n        p = step.p\\n        if sweep_zone(p.x, p.y) == 1:\\n            westmost = min(westmost, p.x)\\n            if westmost <= LEFT_SWEEP_X_M and p.x > westmost + EASTWARD_LIMIT_M:\\n                return True\\n    return False\\n\\ndef plan_batch(tail, targets, remaining, geometry, cruise, yaw_limit, probes=(), zone=None,\\n               left_surveyed=True, upper_pending=False, *, audit=None, history=()):\\n    """Compare feasible forward sequences within the time left for this batch."""\\n    initial = Branch(0.,0,(),(),tail)\\n    best = initial\\n    targets=ordered_targets(targets,zone,left_surveyed)\\n    baseline = plan_greedy(tail,targets,remaining,geometry,cruise,yaw_limit) if zone is None else None\\n    if baseline is not None:\\n        best = Branch(route_seconds(tail.p,baseline.steps[1:],yaw_limit),baseline.score,\\n                      baseline.key[1],(baseline.steps[1:],),baseline.steps[-1])\\n    frontier = [initial]\\n    deadline = monotonic()+.45\\n    reserve=UPPER_YELLOW_RESERVE_S if upper_pending else LOWER_LEFT_RESERVE_S\\n    upper = next((b for b in targets.values() if b.fixed and b.zone==1),None)\\n    ordinary = [b for b in targets.values() if not b.fixed and\\n                (zone!=2 or upper is None or target_zone(b)==2)]\\n    budget=(remaining-reserve if zone==1 else remaining-8.\\n            if zone==2 and upper_pending and upper is None else remaining)\\n    finalists = {}\\n    rejected = Counter()\\n\\n    def select(route, reason):\\n        if audit is not None:\\n            decision = dict(stage=\\\'batch_search\\\', sector=zone, remaining_s=round(remaining,3),\\n                            available=sorted(targets), rejected=dict(rejected), reason=reason)\\n            if route is not None:\\n                decision.update(targets=sorted(route.contacts), points=route.score,\\n                                **route_timing(tail.p,route.steps,yaw_limit))\\n            audit(decision)\\n        return route\\n\\n    def rank(branch):\\n        if zone!=1 or not branch.targets:\\n            return branch.rank\\n        end=branch.tail.p\\n        onward=math.atan2(1.04-end.y,.86-end.x)\\n        return branch.score,-(branch.elapsed+.7*abs(wrap(onward-end.a))/yaw_limit),len(branch.targets)\\n\\n    for _ in range(min(5,len(ordinary))):\\n        candidates = {}\\n        for branch in frontier:\\n            for bottle in ordinary:\\n                if bottle.id in branch.targets:\\n                    continue\\n                first_zone = (target_zone(targets[branch.targets[-1]])\\n                              if zone is not None and branch.targets else zone)\\n                if first_zone is not None and target_zone(bottle)<first_zone:\\n                    rejected[\\\'reverse_sector\\\'] += 1\\n                    continue\\n                legs = bottle_legs(branch.tail.p,bottle,budget-branch.elapsed,\\n                                   geometry,cruise,yaw_limit,wider_sweep=zone==1)\\n                found = False\\n                for seconds,path in legs:\\n                    found = True\\n                    if not in_sweep_strip(path,first_zone,target_zone(bottle)):\\n                        rejected[\\\'outside_sweep\\\'] += 1\\n                        continue\\n                    if zone == 1 and reverses_southwest(\\n                            tail.p, (step for leg in (*branch.legs, path) for step in leg), zone):\\n                        rejected[\\\'southwest_backtrack\\\'] += 1\\n                        continue\\n                    proposal = Branch(branch.elapsed+seconds, branch.score+POINTS[bottle.color],\\n                                      (*branch.targets,bottle.id),(*branch.legs,path),path[-1])\\n                    if rank(proposal) > rank(best):\\n                        best = proposal\\n                    heading_bin = round(proposal.tail.p.a/.25)\\n                    key = (frozenset(proposal.targets),bottle.id,heading_bin)\\n                    previous = candidates.get(key)\\n                    if previous is None or proposal.elapsed < previous.elapsed:\\n                        candidates[key] = proposal\\n                if not found:\\n                    rejected[\\\'no_legal_leg_in_budget\\\'] += 1\\n            if monotonic() >= deadline:\\n                break\\n        top = sorted(candidates.values(),key=rank,reverse=True)[:12]\\n        if zone==1 or (zone==2 and upper is not None):\\n            for branch in top:\\n                key = (branch.targets,round(branch.tail.p.a/.25))\\n                if key not in finalists or rank(branch)>rank(finalists[key]):\\n                    finalists[key]=branch\\n        if not candidates or monotonic() >= deadline:\\n            break\\n        frontier = top\\n\\n    if zone==1 and finalists and hasattr(geometry,\\\'perimeter_command\\\'):\\n        fallback = None\\n        checked = set()\\n        ordered = sorted(finalists.values(),key=rank,reverse=True)\\n        # Compare distinct bottle counts as well as headings. A shorter group\\n        # can leave enough time to start a scoring pass in the upper-left.\\n        shortlist = ordered[:4]+[\\n            next(branch for branch in ordered if len(branch.targets)==count)\\n            for count in sorted({len(branch.targets) for branch in ordered},reverse=True)\\n        ]\\n        for branch in shortlist:\\n            signature=(branch.targets,round(branch.tail.p.a/.25))\\n            if signature in checked:\\n                continue\\n            checked.add(signature)\\n            route = rolling_route(tail,branch)\\n            seconds=follower_time(tail,route,geometry,cruise,yaw_limit,budget)\\n            if seconds is None:\\n                rejected[\\\'follower_budget_or_clearance\\\'] += 1\\n                continue\\n            if fallback is None:\\n                fallback=route\\n            if branch.tail.p.x>1.2:\\n                continue\\n            onward=plan_view(branch.tail,set(),budget-seconds,geometry,cruise,yaw_limit,\\n                             zone=1,left_surveyed=False,can_advance=True,require_upper_left=True,\\n                             history=history,audit=audit)\\n            if onward is not None:\\n                key=(*route.key,(\\\'region_view\\\',onward.key[1],len(route.steps)))\\n                joined=Route([*route.steps,*onward.steps[1:]],key,route.contacts,route.score,tracked=True)\\n                if follower_time(tail,joined,geometry,cruise,yaw_limit,budget) is not None:\\n                    return select(joined,\\\'score_with_upper_left_transition\\\')\\n        return select(fallback,\\\'scoring_prefix\\\' if fallback else \\\'no_followable_prefix\\\')\\n\\n    if zone==2 and upper is not None and probes:\\n        sequence=upper_sequence(tail,upper,finalists.values(),targets,remaining,\\n                                geometry,cruise,yaw_limit,probes)\\n        if sequence is not None:\\n            return select(sequence,\\\'upper_yellow_sequence\\\')\\n\\n    # The original marker fallback also serves profiles without an ordered sweep.\\n    if zone!=2 and best.score <= POINTS[\\\'yellow\\\'] and (zone!=1 or not best.targets):\\n        yellow = upper_yellow_leg(tail,targets,remaining,geometry,cruise,probes)\\n        if yellow is not None and in_sweep_strip(yellow.steps,zone):\\n            seconds = scoring_seconds(tail,yellow,targets,geometry,yaw_limit)\\n            if seconds <= remaining and (POINTS[\\\'yellow\\\'],-seconds,1)>best.rank:\\n                yellow.score = POINTS[\\\'yellow\\\']\\n                return select(yellow,\\\'yellow_fallback\\\')\\n    if best.targets:\\n        return select(rolling_route(tail,best),\\\'highest_ranked_scoring_batch\\\')\\n    return select(None,\\\'no_scoring_batch\\\')\\n\\ndef plan_view(tail, visited, remaining, geometry, cruise, yaw_limit, zone=None,\\n              left_surveyed=True, can_advance=True, *, require_upper_left=False, upper_pending=False,\\n              history=(), audit=None):\\n    """Continue towards a new mapped viewpoint while the camera gathers targets."""\\n    p = tail.p\\n    upper_marker = diamond_vertices(1)\\n    if not geometry.fully_outside(p, upper_marker, .025):\\n        if audit is not None:\\n            audit(dict(stage=\\\'view_search\\\',sector=zone,reason=\\\'inside_marker_clearance\\\',candidates=[]))\\n        return None\\n    candidates = []\\n    decisions = []\\n    # The upper sweep\\\'s intermediate guide gives the camera a view along the\\n    # row before approaching the upper diamond.\\n    # Additional left-side observation points approach the rows from the open side.\\n    for index, (x, y) in enumerate((*VIEWS, GUIDES[4][2], (.86,.55), (.65,.91), (.77,1.37))):\\n        distance = math.dist((p.x,p.y),(x,y))\\n        area = sweep_zone(x,y)\\n        rejection = None\\n        if (require_upper_left and area!=2) or (\\n                zone is not None and (not zone<=area<=zone+int(can_advance) or\\n                                      (not left_surveyed and area==3))):\\n            rejection = \\\'outside_observation_sector\\\'\\n        elif index in visited or index in GATE_SECTORS:\\n            rejection = \\\'visited_or_gate\\\'\\n        elif not .25 <= distance <= 1.20:\\n            rejection = \\\'view_distance\\\'\\n        if rejection is not None:\\n            if audit is not None:\\n                decisions.append(dict(view=index,purpose=\\\'observe\\\',sector=area,rejected=rejection))\\n            continue\\n        heading = math.atan2(y-p.y,x-p.x)\\n        turn = abs(wrap(heading-p.a))\\n        priority = int(zone is not None and area==zone)\\n        reserve=UPPER_YELLOW_RESERVE_S if upper_pending else LOWER_LEFT_RESERVE_S\\n        if zone==1 and can_advance and remaining<=reserve+4.:\\n            priority = int(area!=2)\\n        elif zone==2 and upper_pending:\\n            priority = int(area!=2 or index!=len(VIEWS))\\n        elif not left_surveyed and zone in (1,2):\\n            priority = int(area!=zone or x>1.2)\\n        candidates.append((priority,distance+.25*turn,index,x,y,heading,turn))\\n    horizon = .15+abs(tail.v)/.65\\n    can_stop = all(geometry.clear(advance(p,tail.v,tail.w,horizon*i/4),.012)\\n                   for i in range(1,5))\\n    options = []\\n    for priority, _, index, x, y, heading, turn in candidates:\\n        area = sweep_zone(x,y)\\n        for kind in (\\\'arc\\\', \\\'pivot\\\'):\\n            candidate = dict(view=index, purpose=\\\'observe\\\', connection=kind, sector=area)\\n            if kind == \\\'arc\\\':\\n                if turn > 1.05:\\n                    decisions.append(dict(candidate, rejected=\\\'arc_heading\\\'))\\n                    continue\\n                pivot = []\\n            else:\\n                if not can_stop or turn < .04 or (turn > 1.75 and area == zone):\\n                    decisions.append(dict(candidate, rejected=\\\'low_gain_pivot_or_no_stopping_room\\\'))\\n                    continue\\n                delta = wrap(heading-p.a)\\n                count = max(1,math.ceil(turn/.045))\\n                pivot = [Step(Pose(p.x,p.y,p.a+delta*i/count),0.,math.copysign(yaw_limit,delta))\\n                         for i in range(1,count+1)]\\n                if not all(geometry.clear(s.p,.012) and geometry.fully_outside(s.p,upper_marker,.025)\\n                           for s in pivot):\\n                    decisions.append(dict(candidate, rejected=\\\'pivot_clearance\\\'))\\n                    continue\\n            entry = pivot[-1].p if pivot else p\\n            path = hermite((p.x,p.y,entry.a,.34 if pivot else .36),(x,y,heading,.34),geometry,cruise)\\n            if (not path or not in_sweep_strip(path,zone,None if zone is None else zone+int(can_advance))\\n                    or any(not geometry.fully_outside(s.p,upper_marker,.025) for s in path)):\\n                decisions.append(dict(candidate, rejected=\\\'route_clearance_or_sector\\\'))\\n                continue\\n            if reverses_southwest(p,path,zone):\\n                decisions.append(dict(candidate, rejected=\\\'southwest_backtrack\\\'))\\n                continue\\n            timing = route_timing(p, (*pivot,*path), yaw_limit)\\n            candidate.update(timing)\\n            if timing[\\\'total_s\\\']+.15 > remaining:\\n                decisions.append(dict(candidate, rejected=\\\'time_budget\\\'))\\n                continue\\n            if history and retraces_view(p,path,history):\\n                decisions.append(dict(candidate, rejected=\\\'already_driven_corridor\\\'))\\n                continue\\n            # Account for the whole connection. Reward a useful next view without\\n            # letting its sector preference hide a long stationary turn.\\n            cost = timing[\\\'total_s\\\'] + .60*timing[\\\'pivot_s\\\'] + 1.5*priority\\n            candidate.update(cost=round(cost,3))\\n            options.append((cost,index,kind,[tail,*pivot,*path]))\\n            decisions.append(candidate)\\n    winner = min(options,key=lambda option:option[:3]) if options else None\\n    if audit is not None:\\n        for item in decisions:\\n            if \\\'rejected\\\' not in item:\\n                item[\\\'result\\\'] = (\\\'selected\\\' if winner and (item[\\\'view\\\'],item[\\\'connection\\\'])==winner[1:3]\\n                                  else \\\'higher_cost\\\')\\n        audit(dict(stage=\\\'view_search\\\',sector=zone,remaining_s=round(remaining,3),candidates=decisions))\\n    if winner is not None:\\n        _,index,_,path = winner\\n        return Route(path,(\\\'region_view\\\',index),set(),0.,tracked=True)\', \'<V3 no-backtrack experiment>\', \'exec\'), vars(c05_edge_experiment))\nif source.count("clearance = radius + FIELD[\'black_line_width\']/2 + self.margin + planning_pad") != 1:\n    raise SystemExit(\'Central line geometry changed; cancelled.\')\nsource = source.replace("clearance = radius + FIELD[\'black_line_width\']/2 + self.margin + planning_pad", "clearance = radius - FIELD[\'black_line_width\']/2 + self.margin + planning_pad", 1)\nexec(compile(\'def estimated_visible_cells(pose):\\n    """Conservative camera coverage hint, never evidence that a cell is clear."""\\n    from c05.rolling_batch import FIELD\\n    c,s = math.cos(pose.a),math.sin(pose.a)\\n    cx,cy,radius=FIELD["circle"]\\n    cells=set()\\n    for ix in range(math.floor(FIELD["width"]/.20+1e-6)):\\n        for iy in range(math.floor(FIELD["height"]/.20+1e-6)):\\n            x,y=.10+.20*ix,.10+.20*iy\\n            if (math.hypot(x-cx,y-cy)<=radius\\n                    or any(a <= x <= b and c0 <= y <= d\\n                           for a,c0,b,d in (gate["bounds"] for gate in FIELD["gates"]))):\\n                continue\\n            dx,dy=x-pose.x,y-pose.y\\n            forward,lateral=dx*c+dy*s,-dx*s+dy*c\\n            if .35<=forward and dx*dx+dy*dy<=1.20**2 and abs(lateral)<=.53*forward:\\n                cells.add((ix,iy))\\n    return cells\\n\\ndef explore_unvisited(tail, visited, remaining, geometry, cruise, yaw_limit, zone,\\n                      history, audit=None, coverage=frozenset()):\\n    """Pick a reachable observation point using actual travelled positions."""\\n    from c05.rolling_batch import (FIELD, Route, Step, Pose, advance, diamond_vertices,\\n                                  hermite, in_sweep_strip, retraces_view, route_seconds,\\n                                  sweep_zone, wrap)\\n    if zone is None or remaining <= 1. or not geometry.clear(tail.p,.012):\\n        return None\\n    upper = min(3,zone+1)\\n    start = tail.p\\n    marker = diamond_vertices(1)\\n    options = []\\n    for ix in range(1,18):\\n        for iy in range(1,10):\\n            x,y = .20*ix,.20*iy\\n            ident = 1000+ix*10+iy\\n            area = sweep_zone(x,y)\\n            distance = math.hypot(start.x-x,start.y-y)\\n            if ident in visited or area not in (zone,upper) or not .23 <= distance <= .90:\\n                continue\\n            if any(math.hypot(x-u,y-v) < .18 for u,v in history):\\n                continue\\n            if any(a <= x <= c and b <= y <= d for a,b,c,d in\\n                   (gate["bounds"] for gate in FIELD["gates"])):\\n                continue\\n            if zone == 1 and start.x <= 1.2 and area == 1 and x > start.x+.20:\\n                continue\\n            heading = math.atan2(y-start.y,x-start.x)\\n            turn = abs(wrap(heading-start.a))\\n            goal = Pose(x,y,heading)\\n            if turn > (2.10 if area != zone else 1.70) or not all(\\n                    geometry.clear(advance(goal,.15,0.,dt),.012) for dt in (0.,.4,.8,1.2)):\\n                continue\\n            duration = distance/cruise + turn/yaw_limit\\n            gain = len(estimated_visible_cells(goal)-coverage)\\n            # Uniform prior over unobserved cells. Time and heading change still matter.\\n            score = duration + (1.4 if area == zone else 0) - min(2.5, .22*gain)\\n            options.append((score,ident,x,y,heading,turn,gain))\\n    for _,ident,x,y,heading,turn,gain in sorted(options)[:8]:\\n        for pivot_first in (False,True):\\n            if pivot_first and (abs(tail.v)>.005 or abs(tail.w)>.04 or turn<.04):\\n                continue\\n            pivot = []\\n            if pivot_first:\\n                delta = wrap(heading-start.a)\\n                steps = math.ceil(turn/.04)\\n                pivot = [Step(Pose(start.x,start.y,start.a+delta*i/steps),0.,math.copysign(yaw_limit,delta))\\n                         for i in range(1,steps+1)]\\n            entry = pivot[-1].p if pivot else start\\n            curve = hermite((start.x,start.y,entry.a,.36),(x,y,heading,.34),geometry,cruise)\\n            if not curve:\\n                continue\\n            path = [*pivot,*curve]\\n            if (not in_sweep_strip(path,zone,upper)\\n                    or any(not geometry.clear(step.p,.012)\\n                           or not geometry.fully_outside(step.p,marker,.025)\\n                           or geometry.perimeter_command(step.p,step.v,step.w)==(0.,0.)\\n                           for step in path if step.v or step.w)\\n                    or retraces_view(start,path,history)\\n                    or route_seconds(start,path,yaw_limit)+.5 > remaining):\\n                continue\\n            if audit:\\n                audit(dict(stage="unvisited_view",from_sector=zone,to_sector=sweep_zone(x,y),\\n                           waypoint=[round(x,2),round(y,2)],kind="pivot" if pivot_first else "arc",\\n                           estimated_new_view_cells=gain))\\n            return Route([tail,*path],("region_view",ident),set(),0.,tracked=True)\\n    return None\\n\\ndef _regular_plan_view(tail, visited, remaining, geometry, cruise, yaw_limit, zone=None,\\n              left_surveyed=True, can_advance=True, *, require_upper_left=False, upper_pending=False,\\n              history=(), audit=None):\\n    """Continue towards a new mapped viewpoint while the camera gathers targets."""\\n    p = tail.p\\n    upper_marker = diamond_vertices(1)\\n    if not geometry.fully_outside(p, upper_marker, .025):\\n        if audit is not None:\\n            audit(dict(stage=\\\'view_search\\\',sector=zone,reason=\\\'inside_marker_clearance\\\',candidates=[]))\\n        return None\\n    candidates = []\\n    decisions = []\\n    # The upper sweep\\\'s intermediate guide gives the camera a view along the\\n    # row before approaching the upper diamond.\\n    # Additional left-side observation points approach the rows from the open side.\\n    for index, (x, y) in enumerate((*VIEWS, GUIDES[4][2], (.86,.55), (.65,.91), (.77,1.37))):\\n        distance = math.dist((p.x,p.y),(x,y))\\n        area = sweep_zone(x,y)\\n        rejection = None\\n        if (require_upper_left and area!=2) or (\\n                zone is not None and (not zone<=area<=zone+int(can_advance) or\\n                                      (not left_surveyed and area==3))):\\n            rejection = \\\'outside_observation_sector\\\'\\n        elif index in visited or index in GATE_SECTORS:\\n            rejection = \\\'visited_or_gate\\\'\\n        elif not .25 <= distance <= 1.20:\\n            rejection = \\\'view_distance\\\'\\n        if rejection is not None:\\n            if audit is not None:\\n                decisions.append(dict(view=index,purpose=\\\'observe\\\',sector=area,rejected=rejection))\\n            continue\\n        heading = math.atan2(y-p.y,x-p.x)\\n        turn = abs(wrap(heading-p.a))\\n        priority = int(zone is not None and area==zone)\\n        reserve=UPPER_YELLOW_RESERVE_S if upper_pending else LOWER_LEFT_RESERVE_S\\n        if zone==1 and can_advance and remaining<=reserve+4.:\\n            priority = int(area!=2)\\n        elif zone==2 and upper_pending:\\n            priority = int(area!=2 or index!=len(VIEWS))\\n        elif not left_surveyed and zone in (1,2):\\n            priority = int(area!=zone or x>1.2)\\n        candidates.append((priority,distance+.25*turn,index,x,y,heading,turn))\\n    horizon = .15+abs(tail.v)/.65\\n    can_stop = all(geometry.clear(advance(p,tail.v,tail.w,horizon*i/4),.012)\\n                   for i in range(1,5))\\n    options = []\\n    for priority, _, index, x, y, heading, turn in candidates:\\n        area = sweep_zone(x,y)\\n        for kind in (\\\'arc\\\', \\\'pivot\\\'):\\n            candidate = dict(view=index, purpose=\\\'observe\\\', connection=kind, sector=area)\\n            if kind == \\\'arc\\\':\\n                if turn > 1.05:\\n                    decisions.append(dict(candidate, rejected=\\\'arc_heading\\\'))\\n                    continue\\n                pivot = []\\n            else:\\n                if not can_stop or turn < .04 or (turn > 1.75 and area == zone):\\n                    decisions.append(dict(candidate, rejected=\\\'low_gain_pivot_or_no_stopping_room\\\'))\\n                    continue\\n                delta = wrap(heading-p.a)\\n                count = max(1,math.ceil(turn/.045))\\n                pivot = [Step(Pose(p.x,p.y,p.a+delta*i/count),0.,math.copysign(yaw_limit,delta))\\n                         for i in range(1,count+1)]\\n                if not all(geometry.clear(s.p,.012) and geometry.fully_outside(s.p,upper_marker,.025)\\n                           for s in pivot):\\n                    decisions.append(dict(candidate, rejected=\\\'pivot_clearance\\\'))\\n                    continue\\n            entry = pivot[-1].p if pivot else p\\n            path = hermite((p.x,p.y,entry.a,.34 if pivot else .36),(x,y,heading,.34),geometry,cruise)\\n            if (not path or not in_sweep_strip(path,zone,None if zone is None else zone+int(can_advance))\\n                    or any(not geometry.fully_outside(s.p,upper_marker,.025) for s in path)):\\n                decisions.append(dict(candidate, rejected=\\\'route_clearance_or_sector\\\'))\\n                continue\\n            timing = route_timing(p, (*pivot,*path), yaw_limit)\\n            candidate.update(timing)\\n            if timing[\\\'total_s\\\']+.15 > remaining:\\n                decisions.append(dict(candidate, rejected=\\\'time_budget\\\'))\\n                continue\\n            if history and retraces_view(p,path,history):\\n                decisions.append(dict(candidate, rejected=\\\'already_driven_corridor\\\'))\\n                continue\\n            # Account for the whole connection. Reward a useful next view without\\n            # letting its sector preference hide a long stationary turn.\\n            cost = timing[\\\'total_s\\\'] + .60*timing[\\\'pivot_s\\\'] + 1.5*priority\\n            candidate.update(cost=round(cost,3))\\n            options.append((cost,index,kind,[tail,*pivot,*path]))\\n            decisions.append(candidate)\\n    winner = min(options,key=lambda option:option[:3]) if options else None\\n    if audit is not None:\\n        for item in decisions:\\n            if \\\'rejected\\\' not in item:\\n                item[\\\'result\\\'] = (\\\'selected\\\' if winner and (item[\\\'view\\\'],item[\\\'connection\\\'])==winner[1:3]\\n                                  else \\\'higher_cost\\\')\\n        audit(dict(stage=\\\'view_search\\\',sector=zone,remaining_s=round(remaining,3),candidates=decisions))\\n    if winner is not None:\\n        _,index,_,path = winner\\n        return Route(path,(\\\'region_view\\\',index),set(),0.,tracked=True)\\n\\ndef plan_view(tail, visited, remaining, geometry, cruise, yaw_limit, zone=None,\\n              left_surveyed=True, can_advance=True, *, require_upper_left=False, upper_pending=False,\\n              history=(), audit=None, coverage=frozenset()):\\n    found = _regular_plan_view(tail,visited,remaining,geometry,cruise,yaw_limit,zone,left_surveyed,\\n                              can_advance,require_upper_left=require_upper_left,upper_pending=upper_pending,\\n                              history=history,audit=audit)\\n    if require_upper_left:\\n        return found\\n    if found is not None and not coverage:\\n        goal = found.steps[-1].p\\n        if (all(math.hypot(goal.x-x,goal.y-y) >= .18 for x,y in history)\\n                and all(geometry.clear(advance(goal,.15,0.,dt),.012) for dt in (.4,.8,1.2))):\\n            return found\\n    explored = explore_unvisited(tail,visited,remaining,geometry,cruise,yaw_limit,zone,history,audit,coverage)\\n    return explored if explored is not None else found\\n\\ndef update(self, route, index, pose, targets, passed, now, remaining):\\n        tail = route.steps[-1]\\n        self.observe_zone(pose)\\n        zone = self.planning_zone(tail.p)\\n        can_advance=self.can_advance(zone)\\n        distance = math.dist((pose.x, pose.y), (tail.p.x, tail.p.y))\\n        # Count remaining path length so a nearby parallel leg cannot trigger early.\\n        points = route.steps[index:]\\n        length = sum(math.dist((a.p.x, a.p.y), (b.p.x, b.p.y))\\n                     for a, b in zip(points, points[1:]))\\n        excluded=passed | route.contacts\\n        upper_pending=upper_yellow_pending(targets,excluded)\\n        if length > (1.30 if zone==2 and upper_pending else 1.0):\\n            return None\\n        surveyed_at_exit=self.left_surveyed or (\\n            zone==2 and 1 in self.left_seen and tail.p.x<=1.2 and sweep_zone(tail.p.x,tail.p.y)==2\\n        )\\n        available = ordered_targets(latest_targets(targets,excluded,now),\\n                                    zone,surveyed_at_exit,can_advance)\\n        upper_ids={i for i,b in available.items() if b.fixed and b.zone==1}\\n        budget = remaining-length/self.cruise\\n        if self.candidate is not None and (now-self.candidate_time>8. or\\n                self.candidate_seconds>budget or any(\\n                    target not in available or math.dist(\\n                        (available[target].x,available[target].y),self.candidate_positions[target])>.035\\n                    for target in self.candidate.contacts)):\\n            self.candidate = None\\n        if self.future is not None and self.future.done():\\n            result = self.future.result()\\n            self.future = None\\n            if (result is not None and now-self.requested <= 8. and all(\\n                    target in available and math.dist(\\n                        (available[target].x,available[target].y),self.snapshots[target])<=.035\\n                    for target in result.contacts)):\\n                seconds = scoring_seconds(tail,result,available,self.geometry,self.yaw_limit)\\n                preferred=(bool(result.contacts & upper_ids),result.score,-seconds)\\n                current=(bool(self.candidate.contacts & upper_ids),self.candidate.score,-self.candidate_seconds\\n                         ) if self.candidate is not None else None\\n                if seconds <= budget and (current is None or preferred >= current):\\n                    self.candidate = result\\n                    self.candidate_positions = self.snapshots\\n                    self.candidate_time = self.requested\\n                    self.candidate_seconds = seconds\\n        candidate = self.candidate\\n        new_view = any(key not in self.snapshots or math.dist((b.x,b.y),self.snapshots[key])>.018\\n                       for key,b in available.items())\\n        view_scope = (zone,surveyed_at_exit,can_advance,upper_pending)\\n        if self.view_scope != view_scope and length <= .65:\\n            if self.view_future is not None:\\n                self.view_future.cancel()\\n            self.view_scope = view_scope\\n            visited = self.visited_views\\n            if self.active_view is not None:\\n                visited = visited | {self.active_view[0]}\\n            self.view = None\\n            self.view_future = self.worker.submit(\\n                plan_view,tail,frozenset(visited),remaining-length/self.cruise,\\n                self.geometry,self.cruise,self.yaw_limit,zone,surveyed_at_exit,can_advance,\\n                upper_pending=upper_pending,history=tuple(self.history),audit=self.audit,\\n                coverage=frozenset(getattr(self,\\\'camera_coverage\\\',())))\\n        if self.view_future is not None and self.view_future.done():\\n            self.view = self.view_future.result()\\n            self.view_future = None\\n        if length <= .035 and distance <= .026 and abs(wrap(pose.a-tail.p.a)) <= .16:\\n            if candidate is not None and candidate.contacts & upper_ids and not self.left_surveyed:\\n                candidate=None\\n            chosen = candidate or self.view\\n            if chosen is not None:\\n                if not chosen.contacts and retraces_view(tail.p, chosen.steps, self.history):\\n                    if self.audit is not None:\\n                        self.audit(dict(stage=\\\'handoff_rejected\\\',reason=\\\'already_driven_corridor\\\',route=chosen.key))\\n                    self.view = None\\n                    return None\\n                self.accept(chosen)\\n                self.clear()\\n                return chosen\\n        if (available and self.future is None and now-self.requested >= .30\\n                and (candidate is None or new_view)):\\n            self.requested = now\\n            self.snapshots = {key: (b.x, b.y) for key, b in available.items()}\\n            self.future = self.worker.submit(plan_batch, tail, deepcopy(available),\\n                                             remaining-length/self.cruise, self.geometry,\\n                                             self.cruise, self.yaw_limit, self.probes,zone,surveyed_at_exit,\\n                                             upper_pending, audit=self.audit, history=tuple(self.history))\\n        return None\\nRollingBatch.update = update\\n\', \'<V3 unvisited view planner>\', \'exec\'), vars(c05_edge_experiment))\nfor old, new in ((\'if all(self.perimeter_clear(p,.025) and\', \'if all(self.perimeter_clear(p,.025) and self.clear(p,.012) and\'), (\'        if survey is None or route is not None:\\n            world.observe(\', "        if rolling is not None:\\n            from .rolling_batch import estimated_visible_cells\\n            if not hasattr(rolling,\'camera_coverage\'):\\n                rolling.camera_coverage = set()\\n            rolling.camera_coverage.update(estimated_visible_cells(camera_pose))\\n        if survey is None or route is not None:\\n            world.observe("), ("    reason=\'waiting_for_start\';", "    prefer_unvisited=False\\n    reason=\'waiting_for_start\';"), (\'        nonlocal locked_zone,released_zone,reason,done\\n\', \'        nonlocal locked_zone,released_zone,reason,done\\n        nonlocal route,idx,rolling_active,last_plan,pending,prefer_unvisited\\n\'), (\'                if survey is not None:\\n                    done=True\\n        msg=typ()\', \'                if survey is not None:\\n                    done=True\\n                elif route is not None and rolling is not None and locked_zone is None and g.clear(pose):\\n                    # Replan from the current safe pose rather than retrying the blocked leg.\\n                    route=None;idx=0;rolling_active=False;last_plan=-10.\\n                    if pending is not None:\\n                        pending.cancel()\\n                        pending=None\\n                    rolling.clear()\\n                    pass_memory.set_route(None,())\\n                    prefer_unvisited=True\\n        msg=typ()\'), (\'        nonlocal rolling_active\\n        now=time.monotonic(); elapsed\', \'        nonlocal rolling_active,prefer_unvisited\\n        now=time.monotonic(); elapsed\'), (\'                route=new;idx=0;route_birth=now if yellow_chain or stationary_result else request_time\', \'                route=new;idx=0;route_birth=now if yellow_chain or stationary_result else request_time\\n                prefer_unvisited=False\'), (\'            def compute(s,bs,rem,stamp,observed_at,passed,sweep,visited,surveyed,can_advance):\', "            def compute(s,bs,rem,stamp,observed_at,passed,sweep,visited,surveyed,can_advance,\\n                        prefer_unvisited=prefer_unvisited,\\n                        coverage=frozenset(getattr(rolling,\'camera_coverage\',()))):"), (\'surveyed,can_advance,upper_pending=upper_pending,history=history,\\n                                             audit=record_decision)\', \'surveyed,can_advance,upper_pending=upper_pending,history=history,\\n                                             audit=record_decision,coverage=coverage)\'), (\'                else:\\n                    planner.visit_pose(s.p,stamp)\', "                elif prefer_unvisited and sweep is not None:\\n                    from .rolling_batch import explore_unvisited\\n                    from .planner import Route\\n                    result=explore_unvisited(s,visited,rem,g,cruise,cfg[\'practice_turn_cap_rps\'],\\n                                             sweep,history,record_decision,coverage)\\n                    if result is None:\\n                        result=Route([],None,set(),0,tracked=True)\\n                else:\\n                    planner.visit_pose(s.p,stamp)")):\n    if source.count(old) != 1:\n        raise SystemExit(\'Unvisited-view live overlay anchor changed: \'+old[:60])\n    source = source.replace(old,new,1)\nexec(compile(\'def upper_sweep_reverses(start, path, zone, upper_pending):\\n    if zone != 2 or not upper_pending:\\n        return False\\n    north = start\\n    for step in path:\\n        pose = step.p\\n        if pose.y > north.y:\\n            north = pose\\n        if north.y >= 1.50 and pose.x < north.x-.22 and pose.y < north.y-.22:\\n            return True\\n    return False\\n\\ndef observation_clear(path, geometry, zone):\\n    """Keep steering reserve at the west wall ends during the upper-left sweep."""\\n    if zone != 2:\\n        return True\\n    return all(geometry.clear(step.p, .045) and\\n               all(geometry.clear(advance(step.p, step.v, step.w, dt), .025)\\n                   for dt in (.15, .35))\\n               for step in path)\\n\\nEASTWARD_LIMIT_M = 0.2\\nLEFT_SWEEP_X_M = 1.2\\ndef reverses_southwest(origin, path, zone):\\n    """After reaching the left sweep, keep going left/up instead of chasing east."""\\n    if zone != 1:\\n        return False\\n    from c05.rolling_batch import sweep_zone\\n    westmost = origin.x\\n    for step in path:\\n        p = step.p\\n        if sweep_zone(p.x, p.y) == 1:\\n            westmost = min(westmost, p.x)\\n            if westmost <= LEFT_SWEEP_X_M and p.x > westmost + EASTWARD_LIMIT_M:\\n                return True\\n    return False\\n\\ndef plan_batch(tail, targets, remaining, geometry, cruise, yaw_limit, probes=(), zone=None,\\n               left_surveyed=True, upper_pending=False, *, audit=None, history=()):\\n    """Compare feasible forward sequences within the time left for this batch."""\\n    initial = Branch(0.,0,(),(),tail)\\n    best = initial\\n    targets=ordered_targets(targets,zone,left_surveyed)\\n    baseline = plan_greedy(tail,targets,remaining,geometry,cruise,yaw_limit) if zone is None else None\\n    if baseline is not None:\\n        best = Branch(route_seconds(tail.p,baseline.steps[1:],yaw_limit),baseline.score,\\n                      baseline.key[1],(baseline.steps[1:],),baseline.steps[-1])\\n    frontier = [initial]\\n    deadline = monotonic()+.45\\n    reserve=UPPER_YELLOW_RESERVE_S if upper_pending else LOWER_LEFT_RESERVE_S\\n    upper = next((b for b in targets.values() if b.fixed and b.zone==1),None)\\n    ordinary = [b for b in targets.values() if not b.fixed and\\n                (zone!=2 or upper is None or target_zone(b)==2)]\\n    budget=(remaining-reserve if zone==1 else remaining-8.\\n            if zone==2 and upper_pending and upper is None else remaining)\\n    finalists = {}\\n    rejected = Counter()\\n\\n    def select(route, reason):\\n        if audit is not None:\\n            decision = dict(stage=\\\'batch_search\\\', sector=zone, remaining_s=round(remaining,3),\\n                            available=sorted(targets), rejected=dict(rejected), reason=reason)\\n            if route is not None:\\n                decision.update(targets=sorted(route.contacts), points=route.score,\\n                                **route_timing(tail.p,route.steps,yaw_limit))\\n            audit(decision)\\n        return route\\n\\n    def rank(branch):\\n        if zone!=1 or not branch.targets:\\n            return branch.rank\\n        end=branch.tail.p\\n        onward=math.atan2(1.04-end.y,.86-end.x)\\n        first=targets[branch.targets[0]]\\n        cost=branch.elapsed+.7*abs(wrap(onward-end.a))/yaw_limit\\n        if first.color==\\\'red\\\':\\n            cost-=1.5\\n        return branch.score,-cost,len(branch.targets)\\n\\n    for _ in range(min(5,len(ordinary))):\\n        candidates = {}\\n        for branch in frontier:\\n            for bottle in ordinary:\\n                if bottle.id in branch.targets:\\n                    continue\\n                first_zone = (target_zone(targets[branch.targets[-1]])\\n                              if zone is not None and branch.targets else zone)\\n                if first_zone is not None and target_zone(bottle)<first_zone:\\n                    rejected[\\\'reverse_sector\\\'] += 1\\n                    continue\\n                legs = bottle_legs(branch.tail.p,bottle,budget-branch.elapsed,\\n                                   geometry,cruise,yaw_limit,wider_sweep=zone==1)\\n                found = False\\n                for seconds,path in legs:\\n                    found = True\\n                    if not in_sweep_strip(path,first_zone,target_zone(bottle)):\\n                        rejected[\\\'outside_sweep\\\'] += 1\\n                        continue\\n                    if zone == 1 and reverses_southwest(\\n                            tail.p, (step for leg in (*branch.legs, path) for step in leg), zone):\\n                        rejected[\\\'southwest_backtrack\\\'] += 1\\n                        continue\\n                    if upper_sweep_reverses(\\n                            tail.p,(step for leg in (*branch.legs,path) for step in leg),zone,upper_pending):\\n                        rejected[\\\'upper_left_southwest_return\\\'] += 1\\n                        continue\\n                    proposal = Branch(branch.elapsed+seconds, branch.score+POINTS[bottle.color],\\n                                      (*branch.targets,bottle.id),(*branch.legs,path),path[-1])\\n                    if rank(proposal) > rank(best):\\n                        best = proposal\\n                    heading_bin = round(proposal.tail.p.a/.25)\\n                    key = (frozenset(proposal.targets),bottle.id,heading_bin)\\n                    previous = candidates.get(key)\\n                    if previous is None or proposal.elapsed < previous.elapsed:\\n                        candidates[key] = proposal\\n                if not found:\\n                    rejected[\\\'no_legal_leg_in_budget\\\'] += 1\\n            if monotonic() >= deadline:\\n                break\\n        top = sorted(candidates.values(),key=rank,reverse=True)[:12]\\n        if zone==1 or (zone==2 and upper is not None):\\n            for branch in top:\\n                key = (branch.targets,round(branch.tail.p.a/.25))\\n                if key not in finalists or rank(branch)>rank(finalists[key]):\\n                    finalists[key]=branch\\n        if not candidates or monotonic() >= deadline:\\n            break\\n        frontier = top\\n\\n    if zone==1 and finalists and hasattr(geometry,\\\'perimeter_command\\\'):\\n        fallback = None\\n        checked = set()\\n        ordered = sorted(finalists.values(),key=rank,reverse=True)\\n        # Compare distinct bottle counts as well as headings. A shorter group\\n        # can leave enough time to start a scoring pass in the upper-left.\\n        shortlist = ordered[:4]+[\\n            next(branch for branch in ordered if len(branch.targets)==count)\\n            for count in sorted({len(branch.targets) for branch in ordered},reverse=True)\\n        ]\\n        for branch in shortlist:\\n            signature=(branch.targets,round(branch.tail.p.a/.25))\\n            if signature in checked:\\n                continue\\n            checked.add(signature)\\n            route = rolling_route(tail,branch)\\n            seconds=follower_time(tail,route,geometry,cruise,yaw_limit,budget)\\n            if seconds is None:\\n                rejected[\\\'follower_budget_or_clearance\\\'] += 1\\n                continue\\n            if fallback is None:\\n                fallback=route\\n            if branch.tail.p.x>1.2:\\n                continue\\n            onward=plan_view(branch.tail,set(),budget-seconds,geometry,cruise,yaw_limit,\\n                             zone=1,left_surveyed=False,can_advance=True,require_upper_left=True,\\n                             history=history,audit=audit)\\n            if onward is not None:\\n                key=(*route.key,(\\\'region_view\\\',onward.key[1],len(route.steps)))\\n                joined=Route([*route.steps,*onward.steps[1:]],key,route.contacts,route.score,tracked=True)\\n                if follower_time(tail,joined,geometry,cruise,yaw_limit,budget) is not None:\\n                    return select(joined,\\\'score_with_upper_left_transition\\\')\\n        return select(fallback,\\\'scoring_prefix\\\' if fallback else \\\'no_followable_prefix\\\')\\n\\n    if zone==2 and upper is not None and probes:\\n        sequence=upper_sequence(tail,upper,finalists.values(),targets,remaining,\\n                                geometry,cruise,yaw_limit,probes)\\n        if sequence is not None:\\n            return select(sequence,\\\'upper_yellow_sequence\\\')\\n\\n    # The original marker fallback also serves profiles without an ordered sweep.\\n    if zone!=2 and best.score <= POINTS[\\\'yellow\\\'] and (zone!=1 or not best.targets):\\n        yellow = upper_yellow_leg(tail,targets,remaining,geometry,cruise,probes)\\n        if yellow is not None and in_sweep_strip(yellow.steps,zone):\\n            seconds = scoring_seconds(tail,yellow,targets,geometry,yaw_limit)\\n            if seconds <= remaining and (POINTS[\\\'yellow\\\'],-seconds,1)>best.rank:\\n                yellow.score = POINTS[\\\'yellow\\\']\\n                return select(yellow,\\\'yellow_fallback\\\')\\n    if best.targets:\\n        return select(rolling_route(tail,best),\\\'highest_ranked_scoring_batch\\\')\\n    return select(None,\\\'no_scoring_batch\\\')\\n\\ndef plan_view(tail, visited, remaining, geometry, cruise, yaw_limit, zone=None,\\n              left_surveyed=True, can_advance=True, *, require_upper_left=False, upper_pending=False,\\n              history=(), audit=None):\\n    """Continue towards a new mapped viewpoint while the camera gathers targets."""\\n    p = tail.p\\n    upper_marker = diamond_vertices(1)\\n    if not geometry.fully_outside(p, upper_marker, .025):\\n        if audit is not None:\\n            audit(dict(stage=\\\'view_search\\\',sector=zone,reason=\\\'inside_marker_clearance\\\',candidates=[]))\\n        return None\\n    candidates = []\\n    decisions = []\\n    # The upper sweep\\\'s intermediate guide gives the camera a view along the\\n    # row before approaching the upper diamond.\\n    # Additional left-side observation points approach the rows from the open side.\\n    for index, (x, y) in enumerate((*VIEWS, GUIDES[4][2], (.86,.55), (.65,.91), (.77,1.37))):\\n        distance = math.dist((p.x,p.y),(x,y))\\n        area = sweep_zone(x,y)\\n        rejection = None\\n        if (require_upper_left and area!=2) or (\\n                zone is not None and (not zone<=area<=zone+int(can_advance) or\\n                                      (not left_surveyed and area==3))):\\n            rejection = \\\'outside_observation_sector\\\'\\n        elif index in visited or index in GATE_SECTORS:\\n            rejection = \\\'visited_or_gate\\\'\\n        elif not .25 <= distance <= 1.20:\\n            rejection = \\\'view_distance\\\'\\n        if rejection is not None:\\n            if audit is not None:\\n                decisions.append(dict(view=index,purpose=\\\'observe\\\',sector=area,rejected=rejection))\\n            continue\\n        heading = math.atan2(y-p.y,x-p.x)\\n        turn = abs(wrap(heading-p.a))\\n        priority = int(zone is not None and area==zone)\\n        reserve=UPPER_YELLOW_RESERVE_S if upper_pending else LOWER_LEFT_RESERVE_S\\n        if zone==1 and can_advance and remaining<=reserve+4.:\\n            priority = int(area!=2)\\n        elif zone==2 and upper_pending:\\n            priority = int(area!=2 or index!=len(VIEWS))\\n        elif not left_surveyed and zone in (1,2):\\n            priority = int(area!=zone or x>1.2)\\n        candidates.append((priority,distance+.25*turn,index,x,y,heading,turn))\\n    horizon = .15+abs(tail.v)/.65\\n    can_stop = all(geometry.clear(advance(p,tail.v,tail.w,horizon*i/4),.012)\\n                   for i in range(1,5))\\n    options = []\\n    for priority, _, index, x, y, heading, turn in candidates:\\n        area = sweep_zone(x,y)\\n        for kind in (\\\'arc\\\', \\\'pivot\\\'):\\n            candidate = dict(view=index, purpose=\\\'observe\\\', connection=kind, sector=area)\\n            if kind == \\\'arc\\\':\\n                if turn > 1.05:\\n                    decisions.append(dict(candidate, rejected=\\\'arc_heading\\\'))\\n                    continue\\n                pivot = []\\n            else:\\n                if not can_stop or turn < .04 or (turn > 1.75 and area == zone):\\n                    decisions.append(dict(candidate, rejected=\\\'low_gain_pivot_or_no_stopping_room\\\'))\\n                    continue\\n                delta = wrap(heading-p.a)\\n                count = max(1,math.ceil(turn/.045))\\n                pivot = [Step(Pose(p.x,p.y,p.a+delta*i/count),0.,math.copysign(yaw_limit,delta))\\n                         for i in range(1,count+1)]\\n                if not all(geometry.clear(s.p,.012) and geometry.fully_outside(s.p,upper_marker,.025)\\n                           for s in pivot):\\n                    decisions.append(dict(candidate, rejected=\\\'pivot_clearance\\\'))\\n                    continue\\n            entry = pivot[-1].p if pivot else p\\n            path = hermite((p.x,p.y,entry.a,.34 if pivot else .36),(x,y,heading,.34),geometry,cruise)\\n            if (not path or not in_sweep_strip(path,zone,None if zone is None else zone+int(can_advance))\\n                    or any(not geometry.fully_outside(s.p,upper_marker,.025) for s in path)):\\n                decisions.append(dict(candidate, rejected=\\\'route_clearance_or_sector\\\'))\\n                continue\\n            if reverses_southwest(p,path,zone):\\n                decisions.append(dict(candidate, rejected=\\\'southwest_backtrack\\\'))\\n                continue\\n            timing = route_timing(p, (*pivot,*path), yaw_limit)\\n            candidate.update(timing)\\n            if timing[\\\'total_s\\\']+.15 > remaining:\\n                decisions.append(dict(candidate, rejected=\\\'time_budget\\\'))\\n                continue\\n            if history and retraces_view(p,path,history):\\n                decisions.append(dict(candidate, rejected=\\\'already_driven_corridor\\\'))\\n                continue\\n            # Account for the whole connection. Reward a useful next view without\\n            # letting its sector preference hide a long stationary turn.\\n            cost = timing[\\\'total_s\\\'] + .60*timing[\\\'pivot_s\\\'] + 1.5*priority\\n            candidate.update(cost=round(cost,3))\\n            options.append((cost,index,kind,[tail,*pivot,*path]))\\n            decisions.append(candidate)\\n    winner = min(options,key=lambda option:option[:3]) if options else None\\n    if audit is not None:\\n        for item in decisions:\\n            if \\\'rejected\\\' not in item:\\n                item[\\\'result\\\'] = (\\\'selected\\\' if winner and (item[\\\'view\\\'],item[\\\'connection\\\'])==winner[1:3]\\n                                  else \\\'higher_cost\\\')\\n        audit(dict(stage=\\\'view_search\\\',sector=zone,remaining_s=round(remaining,3),candidates=decisions))\\n    if winner is not None:\\n        _,index,_,path = winner\\n        return Route(path,(\\\'region_view\\\',index),set(),0.,tracked=True)\\ndef estimated_visible_cells(pose):\\n    """Conservative camera coverage hint, never evidence that a cell is clear."""\\n    from c05.rolling_batch import FIELD\\n    c,s = math.cos(pose.a),math.sin(pose.a)\\n    cx,cy,radius=FIELD["circle"]\\n    cells=set()\\n    for ix in range(math.floor(FIELD["width"]/.20+1e-6)):\\n        for iy in range(math.floor(FIELD["height"]/.20+1e-6)):\\n            x,y=.10+.20*ix,.10+.20*iy\\n            if (math.hypot(x-cx,y-cy)<=radius\\n                    or any(a <= x <= b and c0 <= y <= d\\n                           for a,c0,b,d in (gate["bounds"] for gate in FIELD["gates"]))):\\n                continue\\n            dx,dy=x-pose.x,y-pose.y\\n            forward,lateral=dx*c+dy*s,-dx*s+dy*c\\n            if .35<=forward and dx*dx+dy*dy<=1.20**2 and abs(lateral)<=.53*forward:\\n                cells.add((ix,iy))\\n    return cells\\n\\ndef explore_unvisited(tail, visited, remaining, geometry, cruise, yaw_limit, zone,\\n                      history, audit=None, coverage=frozenset()):\\n    """Pick a reachable observation point using actual travelled positions."""\\n    from c05.rolling_batch import (FIELD, Route, Step, Pose, advance, diamond_vertices,\\n                                  hermite, in_sweep_strip, retraces_view, route_seconds,\\n                                  sweep_zone, wrap)\\n    if zone is None or remaining <= 1. or not geometry.clear(tail.p,.012):\\n        return None\\n    upper = min(3,zone+1)\\n    start = tail.p\\n    marker = diamond_vertices(1)\\n    options = []\\n    for ix in range(1,18):\\n        for iy in range(1,10):\\n            x,y = .20*ix,.20*iy\\n            ident = 1000+ix*10+iy\\n            area = sweep_zone(x,y)\\n            distance = math.hypot(start.x-x,start.y-y)\\n            if ident in visited or area not in (zone,upper) or not .23 <= distance <= .90:\\n                continue\\n            if any(math.hypot(x-u,y-v) < .18 for u,v in history):\\n                continue\\n            if any(a <= x <= c and b <= y <= d for a,b,c,d in\\n                   (gate["bounds"] for gate in FIELD["gates"])):\\n                continue\\n            if zone == 1 and start.x <= 1.2 and area == 1 and x > start.x+.20:\\n                continue\\n            heading = math.atan2(y-start.y,x-start.x)\\n            turn = abs(wrap(heading-start.a))\\n            goal = Pose(x,y,heading)\\n            if turn > (2.10 if area != zone else 1.70) or not all(\\n                    geometry.clear(advance(goal,.15,0.,dt),.012) for dt in (0.,.4,.8,1.2)):\\n                continue\\n            duration = distance/cruise + turn/yaw_limit\\n            gain = len(estimated_visible_cells(goal)-coverage)\\n            # Uniform prior over unobserved cells. Time and heading change still matter.\\n            score = duration + (1.4 if area == zone else 0) - min(2.5, .22*gain)\\n            options.append((score,ident,x,y,heading,turn,gain))\\n    for _,ident,x,y,heading,turn,gain in sorted(options)[:8]:\\n        for pivot_first in (False,True):\\n            if pivot_first and (abs(tail.v)>.005 or abs(tail.w)>.04 or turn<.04):\\n                continue\\n            pivot = []\\n            if pivot_first:\\n                delta = wrap(heading-start.a)\\n                steps = math.ceil(turn/.04)\\n                pivot = [Step(Pose(start.x,start.y,start.a+delta*i/steps),0.,math.copysign(yaw_limit,delta))\\n                         for i in range(1,steps+1)]\\n            entry = pivot[-1].p if pivot else start\\n            curve = hermite((start.x,start.y,entry.a,.36),(x,y,heading,.34),geometry,cruise)\\n            if not curve:\\n                continue\\n            path = [*pivot,*curve]\\n            if (not in_sweep_strip(path,zone,upper)\\n                    or any(not geometry.clear(step.p,.012)\\n                           or not geometry.fully_outside(step.p,marker,.025)\\n                           or geometry.perimeter_command(step.p,step.v,step.w)==(0.,0.)\\n                           for step in path if step.v or step.w)\\n                    or not observation_clear(path,geometry,zone)\\n                    or retraces_view(start,path,history)\\n                    or route_seconds(start,path,yaw_limit)+.5 > remaining):\\n                continue\\n            if audit:\\n                audit(dict(stage="unvisited_view",from_sector=zone,to_sector=sweep_zone(x,y),\\n                           waypoint=[round(x,2),round(y,2)],kind="pivot" if pivot_first else "arc",\\n                           estimated_new_view_cells=gain))\\n            return Route([tail,*path],("region_view",ident),set(),0.,tracked=True)\\n    return None\\n\\ndef _regular_plan_view(tail, visited, remaining, geometry, cruise, yaw_limit, zone=None,\\n              left_surveyed=True, can_advance=True, *, require_upper_left=False, upper_pending=False,\\n              history=(), audit=None):\\n    """Continue towards a new mapped viewpoint while the camera gathers targets."""\\n    p = tail.p\\n    upper_marker = diamond_vertices(1)\\n    if not geometry.fully_outside(p, upper_marker, .025):\\n        if audit is not None:\\n            audit(dict(stage=\\\'view_search\\\',sector=zone,reason=\\\'inside_marker_clearance\\\',candidates=[]))\\n        return None\\n    candidates = []\\n    decisions = []\\n    # The upper sweep\\\'s intermediate guide gives the camera a view along the\\n    # row before approaching the upper diamond.\\n    # Additional left-side observation points approach the rows from the open side.\\n    for index, (x, y) in enumerate((*VIEWS, GUIDES[4][2], (.86,.55), (.65,.91), (.77,1.37))):\\n        distance = math.dist((p.x,p.y),(x,y))\\n        area = sweep_zone(x,y)\\n        rejection = None\\n        if (require_upper_left and area!=2) or (\\n                zone is not None and (not zone<=area<=zone+int(can_advance) or\\n                                      (not left_surveyed and area==3))):\\n            rejection = \\\'outside_observation_sector\\\'\\n        elif index in visited or index in GATE_SECTORS:\\n            rejection = \\\'visited_or_gate\\\'\\n        elif not .25 <= distance <= 1.20:\\n            rejection = \\\'view_distance\\\'\\n        if rejection is not None:\\n            if audit is not None:\\n                decisions.append(dict(view=index,purpose=\\\'observe\\\',sector=area,rejected=rejection))\\n            continue\\n        heading = math.atan2(y-p.y,x-p.x)\\n        turn = abs(wrap(heading-p.a))\\n        priority = int(zone is not None and area==zone)\\n        reserve=UPPER_YELLOW_RESERVE_S if upper_pending else LOWER_LEFT_RESERVE_S\\n        if zone==1 and can_advance and remaining<=reserve+4.:\\n            priority = int(area!=2)\\n        elif zone==2 and upper_pending:\\n            priority = int(area!=2 or index!=len(VIEWS))\\n        elif not left_surveyed and zone in (1,2):\\n            priority = int(area!=zone or x>1.2)\\n        candidates.append((priority,distance+.25*turn,index,x,y,heading,turn))\\n    horizon = .15+abs(tail.v)/.65\\n    can_stop = all(geometry.clear(advance(p,tail.v,tail.w,horizon*i/4),.012)\\n                   for i in range(1,5))\\n    options = []\\n    for priority, _, index, x, y, heading, turn in candidates:\\n        area = sweep_zone(x,y)\\n        for kind in (\\\'arc\\\', \\\'pivot\\\'):\\n            candidate = dict(view=index, purpose=\\\'observe\\\', connection=kind, sector=area)\\n            if kind == \\\'arc\\\':\\n                if turn > 1.05:\\n                    decisions.append(dict(candidate, rejected=\\\'arc_heading\\\'))\\n                    continue\\n                pivot = []\\n            else:\\n                if not can_stop or turn < .04 or (turn > 1.75 and area == zone):\\n                    decisions.append(dict(candidate, rejected=\\\'low_gain_pivot_or_no_stopping_room\\\'))\\n                    continue\\n                delta = wrap(heading-p.a)\\n                count = max(1,math.ceil(turn/.045))\\n                pivot = [Step(Pose(p.x,p.y,p.a+delta*i/count),0.,math.copysign(yaw_limit,delta))\\n                         for i in range(1,count+1)]\\n                if not all(geometry.clear(s.p,.012) and geometry.fully_outside(s.p,upper_marker,.025)\\n                           for s in pivot):\\n                    decisions.append(dict(candidate, rejected=\\\'pivot_clearance\\\'))\\n                    continue\\n            entry = pivot[-1].p if pivot else p\\n            path = hermite((p.x,p.y,entry.a,.34 if pivot else .36),(x,y,heading,.34),geometry,cruise)\\n            if (not path or not in_sweep_strip(path,zone,None if zone is None else zone+int(can_advance))\\n                    or any(not geometry.fully_outside(s.p,upper_marker,.025) for s in path)):\\n                decisions.append(dict(candidate, rejected=\\\'route_clearance_or_sector\\\'))\\n                continue\\n            if not observation_clear((*pivot,*path),geometry,zone):\\n                decisions.append(dict(candidate,rejected=\\\'upper_left_steering_clearance\\\'))\\n                continue\\n            timing = route_timing(p, (*pivot,*path), yaw_limit)\\n            candidate.update(timing)\\n            if timing[\\\'total_s\\\']+.15 > remaining:\\n                decisions.append(dict(candidate, rejected=\\\'time_budget\\\'))\\n                continue\\n            if history and retraces_view(p,path,history):\\n                decisions.append(dict(candidate, rejected=\\\'already_driven_corridor\\\'))\\n                continue\\n            # Account for the whole connection. Reward a useful next view without\\n            # letting its sector preference hide a long stationary turn.\\n            cost = timing[\\\'total_s\\\'] + .60*timing[\\\'pivot_s\\\'] + 1.5*priority\\n            candidate.update(cost=round(cost,3))\\n            options.append((cost,index,kind,[tail,*pivot,*path]))\\n            decisions.append(candidate)\\n    winner = min(options,key=lambda option:option[:3]) if options else None\\n    if audit is not None:\\n        for item in decisions:\\n            if \\\'rejected\\\' not in item:\\n                item[\\\'result\\\'] = (\\\'selected\\\' if winner and (item[\\\'view\\\'],item[\\\'connection\\\'])==winner[1:3]\\n                                  else \\\'higher_cost\\\')\\n        audit(dict(stage=\\\'view_search\\\',sector=zone,remaining_s=round(remaining,3),candidates=decisions))\\n    if winner is not None:\\n        _,index,_,path = winner\\n        return Route(path,(\\\'region_view\\\',index),set(),0.,tracked=True)\\n\\ndef plan_view(tail, visited, remaining, geometry, cruise, yaw_limit, zone=None,\\n              left_surveyed=True, can_advance=True, *, require_upper_left=False, upper_pending=False,\\n              history=(), audit=None, coverage=frozenset()):\\n    found = _regular_plan_view(tail,visited,remaining,geometry,cruise,yaw_limit,zone,left_surveyed,\\n                              can_advance,require_upper_left=require_upper_left,upper_pending=upper_pending,\\n                              history=history,audit=audit)\\n    if require_upper_left:\\n        return found\\n    if found is not None and not coverage:\\n        goal = found.steps[-1].p\\n        if (all(math.hypot(goal.x-x,goal.y-y) >= .18 for x,y in history)\\n                and all(geometry.clear(advance(goal,.15,0.,dt),.012) for dt in (.4,.8,1.2))):\\n            return found\\n    explored = explore_unvisited(tail,visited,remaining,geometry,cruise,yaw_limit,zone,history,audit,coverage)\\n    return explored if explored is not None else found\\n\\ndef update(self, route, index, pose, targets, passed, now, remaining):\\n        tail = route.steps[-1]\\n        self.observe_zone(pose)\\n        zone = self.planning_zone(tail.p)\\n        can_advance=self.can_advance(zone)\\n        distance = math.dist((pose.x, pose.y), (tail.p.x, tail.p.y))\\n        # Count remaining path length so a nearby parallel leg cannot trigger early.\\n        points = route.steps[index:]\\n        length = sum(math.dist((a.p.x, a.p.y), (b.p.x, b.p.y))\\n                     for a, b in zip(points, points[1:]))\\n        excluded=passed | route.contacts\\n        upper_pending=upper_yellow_pending(targets,excluded)\\n        if length > (1.30 if zone==2 and upper_pending else 1.0):\\n            return None\\n        surveyed_at_exit=self.left_surveyed or (\\n            zone==2 and 1 in self.left_seen and tail.p.x<=1.2 and sweep_zone(tail.p.x,tail.p.y)==2\\n        )\\n        available = ordered_targets(latest_targets(targets,excluded,now),\\n                                    zone,surveyed_at_exit,can_advance)\\n        upper_ids={i for i,b in available.items() if b.fixed and b.zone==1}\\n        budget = remaining-length/self.cruise\\n        if self.candidate is not None and (now-self.candidate_time>8. or\\n                self.candidate_seconds>budget or any(\\n                    target not in available or math.dist(\\n                        (available[target].x,available[target].y),self.candidate_positions[target])>.035\\n                    for target in self.candidate.contacts)):\\n            self.candidate = None\\n        if self.future is not None and self.future.done():\\n            result = self.future.result()\\n            self.future = None\\n            if (result is not None and now-self.requested <= 8. and all(\\n                    target in available and math.dist(\\n                        (available[target].x,available[target].y),self.snapshots[target])<=.035\\n                    for target in result.contacts)):\\n                seconds = scoring_seconds(tail,result,available,self.geometry,self.yaw_limit)\\n                preferred=(bool(result.contacts & upper_ids),result.score,-seconds)\\n                current=(bool(self.candidate.contacts & upper_ids),self.candidate.score,-self.candidate_seconds\\n                         ) if self.candidate is not None else None\\n                if seconds <= budget and (current is None or preferred >= current):\\n                    self.candidate = result\\n                    self.candidate_positions = self.snapshots\\n                    self.candidate_time = self.requested\\n                    self.candidate_seconds = seconds\\n        candidate = self.candidate\\n        new_view = any(key not in self.snapshots or math.dist((b.x,b.y),self.snapshots[key])>.018\\n                       for key,b in available.items())\\n        view_scope = (zone,surveyed_at_exit,can_advance,upper_pending)\\n        if self.view_scope != view_scope and length <= .65:\\n            if self.view_future is not None:\\n                self.view_future.cancel()\\n            self.view_scope = view_scope\\n            visited = self.visited_views\\n            if self.active_view is not None:\\n                visited = visited | {self.active_view[0]}\\n            self.view = None\\n            self.view_future = self.worker.submit(\\n                plan_view,tail,frozenset(visited),remaining-length/self.cruise,\\n                self.geometry,self.cruise,self.yaw_limit,zone,surveyed_at_exit,can_advance,\\n                upper_pending=upper_pending,history=tuple(self.history),audit=self.audit,\\n                coverage=frozenset(getattr(self,\\\'camera_coverage\\\',())))\\n        if self.view_future is not None and self.view_future.done():\\n            self.view = self.view_future.result()\\n            self.view_future = None\\n        if length <= .035 and distance <= .026 and abs(wrap(pose.a-tail.p.a)) <= .16:\\n            if candidate is not None and candidate.contacts & upper_ids and not self.left_surveyed:\\n                candidate=None\\n            chosen = candidate or self.view\\n            if chosen is not None:\\n                if not chosen.contacts and retraces_view(tail.p, chosen.steps, self.history):\\n                    if self.audit is not None:\\n                        self.audit(dict(stage=\\\'handoff_rejected\\\',reason=\\\'already_driven_corridor\\\',route=chosen.key))\\n                    self.view = None\\n                    return None\\n                self.accept(chosen)\\n                self.clear()\\n                return chosen\\n        if (available and self.future is None and now-self.requested >= .30\\n                and (candidate is None or new_view)):\\n            self.requested = now\\n            self.snapshots = {key: (b.x, b.y) for key, b in available.items()}\\n            self.future = self.worker.submit(plan_batch, tail, deepcopy(available),\\n                                             remaining-length/self.cruise, self.geometry,\\n                                             self.cruise, self.yaw_limit, self.probes,zone,surveyed_at_exit,\\n                                             upper_pending, audit=self.audit, history=tuple(self.history))\\n        return None\\nRollingBatch.update = update\\n\\ndef return_direction(pose, steps, history, zone):\\n    """Compare the planned suffix with recent odometry, not planned progress."""\\n    behind = next(((x,y) for x,y in reversed(history)\\n                   if math.hypot(pose.x-x,pose.y-y)>=.23),None)\\n    if behind is None or not steps:\\n        return None\\n    dx,dy = pose.x-behind[0],pose.y-behind[1]\\n    norm=math.hypot(dx,dy)\\n    ux,uy=dx/norm,dy/norm\\n    if zone==1 and pose.x<=1.20 and dx<-.10 and reverses_southwest(pose,steps,zone):\\n        return -1.,0.\\n    if retraces_view(pose,steps,history) and any(\\n            (s.p.x-pose.x)*ux+(s.p.y-pose.y)*uy<-.22 for s in steps):\\n        return ux,uy\\n    return None\\n\\ndef diversion_route(anchor, visited, remaining, geometry, cruise, yaw_limit, zone,\\n                    surveyed, can_advance, upper_pending, history, coverage):\\n    if not geometry.clear(anchor.p,.012):\\n        return None\\n    route=plan_view(anchor,visited,remaining,geometry,cruise,yaw_limit,zone,\\n                    surveyed,can_advance,upper_pending=upper_pending,history=history,\\n                    coverage=coverage)\\n    if route is None:\\n        return None\\n    end=route.steps[-1].p\\n    if (any(math.hypot(end.x-x,end.y-y)<.18 for x,y in history)\\n            or return_direction(anchor.p,route.steps,history,zone)\\n            or retraces_view(anchor.p,route.steps[1:],history)):\\n        return None\\n    if follower_time(anchor,route,geometry,cruise,yaw_limit,remaining) is None:\\n        return None\\n    return route\\n\\nclass EarlyExplorer:\\n    """Prepare one checked branch while the original route is still forward."""\\n\\n    def __init__(self, worker):\\n        self.worker=worker\\n        self.source=None\\n        self.direction=None\\n        self.future=None\\n        self.anchor=None\\n        self.result=None\\n        self.requested=-math.inf\\n\\n    def abandon(self):\\n        if self.future is not None:\\n            self.future.cancel()\\n        self.source=self.direction=self.future=self.anchor=self.result=None\\n        self.requested=-math.inf\\n\\n    def update(self, rolling, route, index, pose, v, w, now, remaining, upper_pending):\\n        if self.source is not route:\\n            self.abandon()\\n            self.source=route\\n        if not route.contacts or route.precision:\\n            return None,False\\n        # A reviewed marker passage is kept intact through the marked segment.\\n        suffix=route.steps[index:]\\n        if any(s.marker_zone is not None for s in suffix):\\n            return None,False\\n        zone=rolling.planning_zone(pose)\\n        history=tuple(rolling.history)\\n        if self.direction is None:\\n            self.direction=return_direction(pose,suffix,history,zone)\\n            if self.direction is None:\\n                return None,False\\n            if rolling.audit is not None:\\n                rolling.audit(dict(stage=\\\'early_exploration\\\',reason=\\\'planned_return_over_driven_progress\\\',\\n                                   pose=[pose.x,pose.y,pose.a],sector=zone))\\n        if self.future is not None and self.future.done():\\n            self.result=self.future.result()\\n            self.future=None\\n        if self.result is not None:\\n            p=self.anchor.p\\n            if (now-self.requested<=.85 and math.hypot(pose.x-p.x,pose.y-p.y)<=.045\\n                    and abs(wrap(pose.a-p.a))<=.18 and abs(v-self.anchor.v)<=.09\\n                    and abs(w-self.anchor.w)<=.30 and rolling.geometry.clear(pose,.012)\\n                    and route_seconds(pose,self.result.steps[1:],rolling.yaw_limit)<=remaining):\\n                result=self.result\\n                self.abandon()\\n                return result,False\\n            if now-self.requested>.50:\\n                self.result=None\\n        if self.future is None and self.result is None and now-self.requested>=.22:\\n            self.requested=now\\n            self.anchor=Step(advance(pose,v,w,.24),v,w)\\n            self.future=self.worker.submit(\\n                diversion_route,self.anchor,frozenset(rolling.visited_views),remaining-.24,\\n                rolling.geometry,rolling.cruise,rolling.yaw_limit,zone,\\n                rolling.left_surveyed,rolling.can_advance(zone),upper_pending,history,\\n                frozenset(getattr(rolling,\\\'camera_coverage\\\',())))\\n        # Until the new connection is ready, allow the still-forward tangent.\\n        # At the turn boundary hand off to stationary replanning if necessary.\\n        ux,uy=self.direction\\n        return None,math.cos(pose.a)*ux+math.sin(pose.a)*uy<.15\\n\', \'<V3 left sweep>\', \'exec\'), vars(c05_edge_experiment))\nfor old, new in ((\'                    result,_=opening_planner.choose(s,visible,min(rem,45.),\\n                                                    audit=record_decision if rolling is not None else None)\', "                    lower=next((b for b in visible if b.fixed and b.zone==0 and b.color==\'yellow\'),None)\\n                    # Give rolling search a fresh decision at the lower marker\'s exit.\\n                    prefix=visible if lower is None else [\\n                        b for b in visible if b.id==lower.id or b.x>=lower.x+.10]\\n                    audit=record_decision if rolling is not None else None\\n                    result,_=opening_planner.choose(s,prefix,min(rem,45.),audit=audit)\\n                    if prefix is not visible and lower.id not in result.contacts:\\n                        result,_=opening_planner.choose(s,visible,min(rem,45.),audit=audit)"), (\'                            if not result.contacts or not in_sweep_strip(result.steps,sweep,sweep+int(can_advance)):\', \'                            from .rolling_batch import upper_sweep_reverses\\n                            backwards=upper_sweep_reverses(s.p,result.steps,sweep,upper_pending)\\n                            if (not result.contacts or backwards\\n                                    or not in_sweep_strip(result.steps,sweep,sweep+int(can_advance))):\'), (\'    worker = ThreadPoolExecutor(max_workers=1)\', \'    worker = ThreadPoolExecutor(max_workers=1)\\n    from .rolling_batch import EarlyExplorer, upper_yellow_pending as diversion_upper_pending\\n    diversion_worker = ThreadPoolExecutor(max_workers=1)\\n    early_explorer = EarlyExplorer(diversion_worker)\'), (\'        if rolling_active:\\n            next_batch = (rolling.update(route,idx,pose,world.targets(),pass_memory.passed,now,remaining)\\n                          if locked_zone is None else None)\', "        if rolling_active:\\n            next_batch=None\\n            if locked_zone is None:\\n                targets=world.targets()\\n                next_batch,hold = early_explorer.update(\\n                    rolling,route,idx,pose,v,w,now,remaining,\\n                    diversion_upper_pending(targets,pass_memory.passed))\\n                if next_batch is not None:\\n                    rolling.clear()\\n                    rolling.accept(next_batch)\\n                    record_decision(dict(stage=\'early_exploration\',reason=\'handoff_to_new_view\',\\n                                         waypoint=[next_batch.steps[-1].p.x,next_batch.steps[-1].p.y]))\\n                elif hold:\\n                    early_explorer.abandon()\\n                    rolling.clear()\\n                    route=None;idx=0;v=w=0.;rolling_active=False;last_plan=-10.\\n                    pass_memory.set_route(None,())\\n                    prefer_unvisited=True\\n                    reason=\'waiting_for_route\'\\n                    emit(0.,0.);return\\n            else:\\n                early_explorer.abandon()\\n            if next_batch is None and early_explorer.direction is None and locked_zone is None:\\n                next_batch=rolling.update(route,idx,pose,world.targets(),pass_memory.passed,now,remaining)"), (\'        worker.shutdown(wait=True,cancel_futures=True);n.destroy_node()\', \'        early_explorer.abandon()\\n        diversion_worker.shutdown(wait=True,cancel_futures=True)\\n        worker.shutdown(wait=True,cancel_futures=True);n.destroy_node()\')):\n    if source.count(old) != 1:\n        raise SystemExit(\'Left sweep anchor changed: \'+old[:60])\n    source = source.replace(old,new,1)\n' + motion_entry, 1)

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
                        session_settings.update(speed_mps=cfg['cruise_mps'],
                                                turn_rps=cfg['pivot_turn_cap_rps'],
                                                wheel_speed_limit_mps=cfg['guard_wheel_cap_mps'])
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
                                and guard_state.get('speed_mps') == cfg['cruise_mps'] and guard_state.get('turn_rps') == cfg['pivot_turn_cap_rps']
                                and guard_state.get('wheel_speed_limit_mps') == cfg['guard_wheel_cap_mps']):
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
                    reason = (('已安裝全場 Guard' if scoped_guard else '等待切換全場 Guard')
                              + '，鎖停原因 ' + str((guard_state.get('boundary_event') or {}).get('cause') or guard_state.get('reason'))
                              + '，IR ' + str(ir) + '，逾時資料 ' + str([k for k in ('ir','guard','motor','torque','odom')
                                  if time.monotonic()-received_at.get(k,-1e9) >= .25]))
                else:
                    panel.phase = 'review_check_failed'
                    reason = 'Guard 或控制來源未就緒'
                if reason != display_reason:
                    print(reason + '。暖機已保留，啟動條件就緒會自動重查；全場 Guard 實際讀黑鎖停請排查。R 手動重查，Q 結束。', flush=True)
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
                            and guard_state.get('turn_rps') == cfg.get('pivot_turn_cap_rps', cfg['practice_turn_cap_rps'])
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
            next_auto_check = 0.

            def recover_prestart_ir_timeout():
                nonlocal scoped_guard, timeout_retry_used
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
                timeout_retry_used = True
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
                        and time.monotonic() >= next_auto_check
                        and not select.select([sys.stdin], [], [], 0)[0]):
                    next_auto_check = time.monotonic() + 9.
                    print('啟動時 IR 曾短暫中斷，正在確認四路讀值與停車狀態。', flush=True)
                    recovered = recover_prestart_ir_timeout()
                    if recovered is not None:
                        preflight = recovered
                        continue
                now = time.monotonic()
                pending_input = select.select([sys.stdin], [], [], 0)[0]
                if (not pending_input and now >= next_auto_check
                        and ir == [0, 0, 0, 0] and now-received_at.get('ir', -1e9) < .25
                        and (not scoped_guard or not (guard_state.get('boundary_latched') or guard_state.get('ir_locked')))):
                    next_auto_check = now + 9.
                    preflight = guard_preflight()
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

UNCORRECTED_VISION = "import inspect\nimport runpy\nfrom c05 import vision\nsource = inspect.getsource(vision.serve)\nanchor = 'next_dashboard=time.monotonic()+1.'\nif source.count(anchor) != 1:\n    raise RuntimeError('V3 camera recorder source changed.')\nexec(compile(source.replace(anchor, 'next_dashboard=time.monotonic()+.25'),\n             vision.__file__, 'exec'), vars(vision))\nrunpy.run_module('c05.live', run_name='__main__')\n"
VISION = "import inspect\nimport runpy\nfrom c05 import vision\nsource = inspect.getsource(vision.serve)\nanchor = 'next_dashboard=time.monotonic()+1.'\nif source.count(anchor) != 1:\n    raise RuntimeError('V3 camera recorder source changed.')\nexec(compile(source.replace(anchor, 'next_dashboard=time.monotonic()+.25'),\n             vision.__file__, 'exec'), vars(vision))\nfrom c05 import perception\noriginal_measurement = perception.bottle_measurement\ndef corrected_measurement(*args, **kwargs):\n    result = original_measurement(*args, **kwargs)\n    if result is None or result[0] not in ('blue', 'red', 'yellow'):\n        return result\n    color, forward, left = result\n    corrected = (forward, left+-0.06373262069945135)\n    diagnostics = args[10] if len(args)>10 else kwargs.get('diagnostics')\n    if diagnostics is not None:\n        diagnostics['pre_lateral_correction_axle_xy_m'] = (forward, left)\n        diagnostics['lateral_offset_m'] = -0.06373262069945135\n        diagnostics['axle_xy_m'] = corrected\n    return color, *corrected\nperception.bottle_measurement = corrected_measurement\nprint('C05_BLUE_LATERAL_CORRECTION_ACTIVE', -0.06373262069945135, flush=True)\nrunpy.run_module('c05.live', run_name='__main__')\n"

def once(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f'Expected a single V3 patch location: {old[:100]}')
    return text.replace(old, new, 1)

def patch_operator(source):
    source = once(source, '    from nav_msgs.msg import Odometry',
                  '    from nav_msgs.msg import Odometry\n    from sensor_msgs.msg import BatteryState')
    source = once(source, "    cfg['planner']='three' if trial else 'race'",
                  """    practice = task == 'reviewed-full-race' and os.environ.get('C05_V3_PRACTICE') == 'true'
    cfg['practice_no_time_limit'] = False
    cfg['survey_course'] = False
    if task == 'reviewed-full-race':
        cfg['cruise_mps'] = .22
        cfg['guard_wheel_cap_mps'] = .22
        cfg['practice_turn_cap_rps'] = .50
        cfg['pivot_turn_cap_rps'] = .50
        cfg['weights'] = 'weights/bottles_c05_5class-055ca41ccf1e.pt'
        cfg['classes'] = {'blue_plastic_bottle': 'blue', 'green_plastic_bottle': 'green', 'red_plastic_bottle': 'red', 'yellow_plastic_bottle': 'yellow'}
    cfg['planner']='three' if trial else 'race'""")
    full_vision_anchor = "        if kind in ('vision', 'diamond'):"
    if full_vision_anchor in source:
        source = once(source, full_vision_anchor,
                      "        if kind == 'vision':\n"
                      f"            args = [sys.executable, '-u', '-c', {(VISION if full else UNCORRECTED_VISION)!r}, kind, '--config', str(profile)]\n"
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
        deadline=time.monotonic()+(18 if trial else 63)""")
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

def add_managed_stop(source, stationary=False):
    def once(old,new):
        nonlocal source
        if source.count(old)!=1:
            raise ValueError("Stop overlay anchor not unique: "+old[:100])
        source=source.replace(old,new)

    once("    rclpy.init();n=rclpy.create_node('c05_b3_field_logger')",
         "    from rclpy.signals import SignalHandlerOptions\n"
         "    rclpy.init(signal_handler_options=SignalHandlerOptions.NO)\n"
         "    n=rclpy.create_node('c05_b3_field_logger')")
    once('    def stop_signal(*_):raise KeyboardInterrupt\n'
         '    for sig in (signal.SIGTERM,signal.SIGHUP):signal.signal(sig,stop_signal)',
         '''    stop_reason = None

    def stop_signal(signum, _frame):
        nonlocal stop_reason
        stop_reason = signal.Signals(signum).name
        raise KeyboardInterrupt

    def running_stop_key():
        if not select.select([sys.stdin], [], [], 0)[0]:
            return None
        answer = sys.stdin.readline()
        if not answer:
            return 'terminal_eof'
        if answer.strip().lower() == 'q':
            return 'operator_q'
        return None

    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, stop_signal)''')
    if not stationary:
        once('        yellow_selected=False\n        while time.monotonic()<deadline:\n            spin()',
         '''        yellow_selected=False
        while time.monotonic()<deadline:
            stop_requested = running_stop_key()
            if stop_requested:
                stop_reason = stop_requested
                break
            spin()''')
    once("    finally:\n        if launched and rclpy.ok() and stop.service_is_ready():",
         """    except KeyboardInterrupt:
        if stop_reason is None:
            stop_reason = 'operator_interrupt'
    finally:
        for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            signal.signal(sig, signal.SIG_IGN)
        if stop_reason:
            event('operator_stop_requested', dict(reason=stop_reason))
            print('C05_STOP_REQUESTED', stop_reason, flush=True)
        if launched and rclpy.ok() and stop.service_is_ready():""")
    once("""                while latest.get('torque') is not False and time.monotonic()<until:
                    rclpy.spin_once(n,timeout_sec=.06)
                print('試跑後馬達扭力',latest.get('torque'),flush=True)""",
         """                powered_off = False
                requested_at = time.monotonic()
                while time.monotonic() < until:
                    rclpy.spin_once(n,timeout_sec=.06)
                    if (latest.get('torque') is False
                            and all(received_at.get(k, -1e9) >= requested_at for k in ('torque','motor','odom'))
                            and latest.get('motor') == [0.,0.] and abs(latest['odom'][-2]) < .005
                            and abs(latest['odom'][-1]) < .04):
                        powered_off = True
                        break
                event('operator_torque_off', dict(verified=powered_off))
                if powered_off:
                    print('試跑後馬達扭力 False', flush=True)
                else:
                    print('C05_TORQUE_OFF_UNVERIFIED', flush=True)""")
    if stationary:
        once("                        while time.monotonic() < until:\n                            spin()",
             """                        print('C05_STATIONARY_STOP_KEY_READY', flush=True)
                        while time.monotonic() < until:
                            stop_requested = running_stop_key()
                            if stop_requested:
                                stop_reason = stop_requested
                                break
                            spin()""")
        once("        if armed and rclpy.ok():",
             "        if (armed or (stationary_check and stop_reason)) and rclpy.ok():")
    once("                if powered_off:"+chr(10),
         """                if powered_off:
                    def fresh(name):
                        return received_at.get(name, -1e9) >= requested_at
                    if (fresh('motor') and latest.get('motor') == [0.,0.]
                            and fresh('odom') and abs(latest['odom'][-2]) < .005
                            and abs(latest['odom'][-1]) < .04):
                        print('C05_STOPPED_AND_TORQUE_OFF', flush=True)
""")
    source=source.replace('出發後按 Ctrl+C 結束','出發後可按 Q 再按 Enter，或按 Ctrl+C 結束')
    return source


source = patch_operator(source)
if full:
    source = add_managed_stop(source)
patch_panel(health_panel)
if full:
    anchor = "    profile=dest/'settings.json';write_json(profile,cfg)\n"
    source = once(source, anchor, anchor + "    from hashlib import sha256\n    manifest = {'release': 'v3-survey-full-field', 'parent_launcher_sha256': '176f5cd17cbb9388c1fb9da5f8fa081d02c42c2721322eafdabca6a9f9c41858', 'modules': {'live': {'base_sha256': 'b5068d56663800b80fda9b531bb44416855f33784ac461bbb25ab0118aad0efb', 'sha256': '79d3dece49d7f3ef935269465c531d6f810e70384cd183a086a09cbfa400e33a'}, 'half_planner': {'base_sha256': 'b9a1b99b76ca812810731446eb24e5a4ada32dc143e47b1fb734fe155425ba90', 'sha256': 'd07d9d3ea0dac94ea52caf371043da2fbb9bb02fdebe0fac0c1599b49a9b795e'}, 'rolling_batch': {'base_sha256': 'c91fad6bdca2cd2e89ab409bd2691560c3ea5bf2ce44a305d64bdbb463686431', 'sha256': 'c4ff5c8aea67f87fae57c99e952a2223b0f17dac8467924fa12bb0424780ac23'}, 'white_lower_planner': {'base_sha256': '386dec63cbaf1157c1d1e6780e92209c8f326a9082f7d169b1245eec7e55bc66', 'sha256': '644fee71a0558f818f0d7f145f2b95a141737a067d1df1cb8973b1f776f6fed4'}}}\n    manifest.update(mode=task, operator_overlay_sha256=operator_overlay_sha256,\n                    session_settings_sha256=sha256(profile.read_bytes()).hexdigest(),\n                    decision_log='drive.log')\n    write_json(dest/'execution-version.json',manifest)\n")
if full:
    review_marker = "                    panel.phase = 'review'\n                    print('自檢通過"
    source = once(source, review_marker, "                    if os.environ.get('C05_MOVED_LAYOUT_STATIONARY') == 'true':\n                        import math\n                        now = time.monotonic()\n                        if cfg.get('survey_course') or cfg.get('practice_no_time_limit'):\n                            raise RuntimeError('Unexpected survey or timing configuration')\n                        if not stationary_inputs(latest, received_at, now):\n                            raise RuntimeError('Stationary checks aged out before saving')\n                        tracks = {item['id']: item for item in latest.get('tracks', [])}\n                        observed_targets = []\n                        for target in plan['targets']:\n                            key, color, x, y = target[:4]\n                            track = tracks.get(key, {})\n                            if (color in ('red', 'blue') and key < 1000 and track.get('seen',0) >= 2\n                                    and 0 <= now - track.get('last', -1e9) <= 3.):\n                                if math.hypot(x-track['x'], y-track['y']) <= .08:\n                                    observed_targets.append(dict(id=key,color=color,field_xy_m=[x,y],\n                                                                 observations=track['seen']))\n                        if not observed_targets or now - received_at.get('vision', -1e9) >= .75:\n                            raise RuntimeError('No fresh red or blue camera target in the reviewed opening route')\n                        proof = dict(targets=observed_targets, reviewed_route=plan, pose=status['pose'],\n                                     survey_course=False, torque=False, start_called=False, duration_s=60)\n                        write_json(dest/'stationary-moved-layout.json',proof)\n                        print('C05_MOVED_LAYOUT_STATIONARY_OK', json.dumps(proof),flush=True)\n                        return\n" + review_marker)

operator_overlay_sha256 = sha256(source.encode()).hexdigest()
sys.argv[:] = [str(path), selected_mode]
exec(compile(source, str(path), 'exec'), {'__file__': str(path), '__name__': '__main__', 'CameraArchive': CameraArchive, 'battery_reading': battery_reading, 'operator_overlay_sha256': operator_overlay_sha256})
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
PY
)

docker exec "${tty[@]}" -e "C05_HEALTH_PORT=$port" -e "C05_V3_PRACTICE=$practice" \
    -e "C05_MOVED_LAYOUT_STATIONARY=$moved_stationary" \
    -e "C05_HOST_HEALTH_FILE=/root/ros2_ws/${sample_dir##*/}/readings.json" \
    -w "$project" humble bash -c '
    set -e
    source /opt/ros/humble/setup.bash
    if [[ -d /dev/shm/c05-b3-stock-py310-0/site ]]; then
        export PYTHONPATH="/dev/shm/c05-b3-stock-py310-0/site${PYTHONPATH:+:$PYTHONPATH}"
        export NUMBA_CACHE_DIR=/dev/shm/c05-b3-stock-py310-0/jit
    fi
    export OPENBLAS_NUM_THREADS=1
    exec .venv/bin/python -B -c "$1" "$2" "$3" "$4" "$5"
' bash "$bootstrap" "$health_only" "$mode" "${diagnostic:0:100000}" "${diagnostic:100000}"
