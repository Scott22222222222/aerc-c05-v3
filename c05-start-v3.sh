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
        printf 'C05_FULL_CONTINUATION_PROFILE cruise=0.18 moving_yaw=0.38 pivot_yaw=%s yellow_straight=0.18 perimeter=whole_vehicle yellow_handoff=white_lower batch=grouped_score diamond_input=raw\n' "$(if $practice; then echo 0.38; else echo 0.42; fi)"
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
        "            cfg['cruise_mps']=.18\n"
        "            cfg['practice_turn_cap_rps']=.38\n"
        "            cfg['white_lower_diamond']=True")
    planner_bootstrap = planner_bootstrap.replace(
        "source = raw.decode('utf-8').replace('\\r\\n', '\\n')",
        "import base64\nimport gzip\n\nmodule_path = Path('c05/world.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '8b8c3469b82350c260e1099a7b8a3d287a1bb281759faa5c9e0306fc8c78553b':\n    raise SystemExit('Full-field world source changed; warm-up cancelled.')\nfrom c05 import world as module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(module_path), 'exec'), module.__dict__)\nmodule_path = Path('c05/planner.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != 'f050425f41253ea3eb44056a3322c7871cc53830b8043518829c9387fa5611d0':\n    raise SystemExit('Full-field planner changed; warm-up cancelled.')\nfrom c05 import planner as module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(module_path), 'exec'), module.__dict__)\nmodule_path = Path('c05/half_paths.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '09d8e554470d6219f13420d51816c739b5743212edd72229bb3be8904f2c9f70':\n    raise SystemExit('Full-field half_paths source changed; warm-up cancelled.')\nfrom c05 import half_paths as module\nexec(compile(gzip.decompress(base64.b64decode('H4sIAAAAAAACCqVa3XKjOBa+91NoemqrwAhi7E53JtWktmqn5nb3Yu5SKZcMsk0HAwPYgbnad9g33CfZc44EiB876Z10dQzS+dfROZ/kfPr06beseBNFxEQR/vff/ymrQsSHYwWPMMByUR1Lts8KVh0lO0lRngsZsSR7kwU7imTvsV/jshJpKEuQgCRVIUvv06dPi/iUZ0XFTiBi0b6k51PeMFGyNF/si+yEAzvB2tnvcbVQ495BVLKUYMOxnQ2TOG8nC5F346fsIheLxd+R2wpFeJTBbyIppb2I5J7lWZxW20gbuS3/sGrOGs6SOJX244LBj4ARAUM7+Nw1LKA5molgJMKRXc1cooN5eGho9gwTpzi1fI+Dl7W1gk/Lql1R28uoZg6zGlc08NzY7I5ZUa1GowZHbJtkFLI6FykjLvcMBPZyuW5ZcaDBgVvulXIbJhAo7ZcAW7JIgt3xqQR7s3MaweebSJISB8UpSyPO8iLbyVIHAIKaVhxsEQVnZRxJcAzZafItjqojp8XeHiXmBmch6ApBWSGi+AxicbG2tf6keJHa58evLyQjF0UVi2SbyyKGDIHcgSDL1FJkNntiX5lIo5bt6wv7KWArj3jjPaWQd2zyrII4oe7GDSGm37R+CBcZ7TBv5T8ol4zYUrQ6URAbFL4mfTXIULYrZhps2sFGDd4QGPIScwDNC7PSEjan5xKSQtitSsPRp19MNx+0m70CyDdKt7B2ax42btPN7NUu5QkYVogEF6hehg7kUsldeCzxMezIh0HD5HRxdd1WjP501cqvPDS8tsSutLQC28WQ4gzEOdCBdiAaK0db/8sLvq5742+FPAg25LmRRW7zzVs9rD6wXEHANgxK0CSLet6f2b+K7LsMK6pT+1gmEekbVK3wKMoyLhm4nDHYD6yUIFJUcXqAvQ1VyxD3zzNm6S4R4SvohRLCgHG9YqcTbggJMkA2DOWFCKs41Dp7Cacaloiy6n5pUZRpAWxjjU640s0MSWmuOktrnjYshhqBhQaXCguNj5+QfvDbLXlo28N1yPb7UlYgH5fUOtUu7eK7tb1MqTCdGtdYChht7NE6QqEB9s40R5mG4kKQ4ZTIojcejbolDocTSRSXrd6oAdN2EEtaowTDDjU6EgBZoL150mY5Q6G0SVfw4Uv3l2EYZtMKg7qngLqq4pGDRgCRIFEEtAnIyVGAa6xCuIDo8x6cT+AdorKH12Rs/yDrm2+Bt1p/wYS2ML1/0lsjzaqZOokz2GNAX9Nwip5b17aSYX/QW2hc0N+gve0okagXPJq1AlurZVBx0MYFVyuPRZVjpNQTBoOe7He2PsWZUyBVt+npPxa9Ue3QYQBGzvpAQBzu3zHEkPXTLVlQ9y0PMsmoOz6TIAUS7MsX+wNaKHMAPMxEWRsxA0doZQmOgAHeavMVGv4HFnbU0Pwhi2mJbvpTmR+zZzVrz6xNeuD34jyLyDgk+SFOApxX8AW0HiQYEGZpCtU7K6wyOxchUFaiOEiAGlihTwRggKysZN6CFoCY/8hOOYJO3c1YmJ1OWJiV0BLBWgX7iAnVFqBSn6F1omtC7axGvLFQ5AqvUgNG0KQxk4JMLWJSKQxxOcUVFjJlFzFdQAR/o19HKRN4IAyJhDRPmwmGlGs0dKj5oeEHHFWO0igoqFo8Ead7Db8gMoiX0tz7UxaAMqwNX2v0iKusqyCWK8/3ued/4d7686ic7eMCRFNJ87k/SmXa+LgZXSJbKolLA8rg7pzOKcgzTTtxXRV5SXUogBi4SDpRd0B9h8aZTKK+w0ihiZp2CKJBtiuaKU0bV4WIiGUqqWubFipX4bC1DXO7J0Js1CInxWxDa5buV3t+x0CeA9w4y8mkztnWSgHvaytqOBwIXDWCoVEq7qKp5bjvfOBWq2Rpca6w2d+YtVbxy+N5vjWmKwYboutqzvf4wHml8ol1VC55/tjZsvKusa2vsa2vsmGUSTAnOjwz+N7mvhXyg+Fuj7ltvMs/CgWTAVpFy8hVgV7qJZ26f6n02Y/2vt6DS6oBrC0Cd5YPffLhTk3OCCkl2BdhMWnNuUNxgGS0POWwoxy+u1RzcWmFPAVUPn4wDnC+Rv2W0qQznVMStXZzq7VOgU+ypqXEtLnuoGolAqsc1cBpGEUS486khjGexFrSNib+ihUFrb3m4LnfPKGME6vlvCOoMsuECrYot8Cct0jGlX078gavHKz2nXeqSAJ/ta+KgPUimGcc2lshK/5e77lhmhnLIUKY+9kBmHtd3LCPRD1eoQMaNT8rQbcwnZVXwx73Yd/c8Es1v+eYr1549+y/4LkGUuE5flkYVvcIAbE1jqhGWu7jNK6khabZk+MmjnJsrvKUV41lrfi9zuQ2p1aLd6xWhI6ZfYbhRgIq4wJDm8qYVmMc1QN9w+xXMsdqP5Dzl0GtwiJ1h6UOiDj2rVfbnhStpZ6wFz+wWVqco3YHnSBubw2KxzN4jSuqOS78shyRYVgguv5ivGzE/zGgGZ53cTiFmRpligK2nkaaBaRuEWnXPogHAwMNkhvBDNYLDKQXBQYYOeBtz6FxGyPvAlyhB26sLS7qprs1LM9JFYzyCDeCsl6dWvpURqjyjS7H2vi1GJMrUYsOmAW1g9F4Xr0sIxPm8WY8btxyhXhbFYAfROIPWBHOgXOjGQ30iFsmAMFlFOjGjz1lW1Nr2TbqA1IukUHfQ0abcZyMVWDFjm+rpOtGz4Hvuf1rXgfn5XKzrJ3N8gz/quVOPVbwL6ydCicPdU/fKPqmp296+kbTN8ZdXrBZWkhpATCtbWdNtFZYuzt4Qy5c+bA2NlnU9DyYDx1P4+6alocuPw0eUPQFmVDyGp0g6Sh7jX7sBgpAgyZukLhxGkWMb+DEzpRc5lIOEnWEmhF9IAlk1sq/mVn48xrQDXjUuHgBDrj2jpghah2JWuYJAO4r3hFy2zQoV0cIyJa8UU+GeZFMKhGQTLfPooWJfAMsc4a+LjWJV9/mYhKrdyM2P7NfZRFfRBVfJCvFKU9kCUfJlKBcFCVw2oSaU+Ye+x1OnkcJECk9IAH2pUJeZGE06Z/haAonuxJ48Gjq4jlPOYv3jKI937pZmjTtLaa3GGHqJw2o6aCgv5bw7pe+7z0sSZZtO75077E5qur+hHNtrzQwSY7h5BStH4cl72TBJUDTVNWEWqLrJxSGSUvSM+uXqy1J1w2HaiW5eHfhFIu7TuwgW1VxfFQmAXoIBq5e+Ovy0tNfLUMGj9mRtDWtwx/rSlf6kW5FkzuPvusFV29OrororwOhFKsLZW+z5t7mAVC9d7/i3ucVPn2Bsc9r80ZZozkenouLDD7eSsfKh0eWb3ReMX0a6LnW7a99ERZfsmqbxOnrfCAGbf0v9+gd7BPY0GatwkmOZBrrYXGjs6q6FdIQ4dn1FWil8oN7oSeBDq9Rmzp3lsFsbdK6XbM+9WN6cMQDB3tNYjAZgybkbdUS7OgvNnC72mDi53t7DEvW5ojJ4bccGrZkb6UBWsrzSbXu0r4OXb4HPR7OofTJeQw+hwjKZ2J4GVWoATpoaSb3tDgaBP70bKK2/xHKxVtQ60ZbIzxSbbSxuQ4qVykwus5A96ZC6cQdaKWr6e0VtbJuHdBAdaNHwfJfbhpp1SP6A5hrNeNBMNwSo8E2PcA3MgGcadMnb8r4oLNXdcfF7ZNua9KGL/VWeIS9YD9OGgYkyfPjarIibfHG6e9d6SYXh6q/O8HgqBApoOGMc9kZZap9h+SO95lMuFpo4Ox7SLc7CRkntydRvMriVsXhqjDhPfS2DEUi++vr39G6OKW76SyXKccn6Pc5NFb8nou+vCQFCgboW5zsXNLfZXSX1ljNNMIwa9pMjVIGgrNQqvTz6qWtWI14M4rUs84qLL3B4EYaR7atPv3ZbVF9g6quf701d70H+P8ZEwd+wwsMGvtRdVRtqaOYRwBurpwpUKd1GxVtOG4Pj8rBsEappFXlqQf5tFggqgoMGojMcryMi1GmqxMYFqlOxFMwvZGb3MRpdgBWW0y/Le6YsvuLjm5h1R7j6hitVsl+RzKawLdB36jVCRtDZI9SVae3+Y0gMDu9K+zbzO0ipcaIcELQZUoPmLTLut7/6F3N3FXN9UwxTZhJmNnp4TH8Zs5sW0w0DLIpdhxrhf5m2iEpdPCvRUim3Xn3zmmXKiKCWSNdHGpxqmjru5dJ6Yas1pW7N+eZaB9fgnkIpgrj9cr4/+bwOx7OXJvedHXcYhZ/5UtL5dsuq6pEvosvOcQge9vSfphU/sDHJcB6vo0gmnEKp8cs1VoMgE958Q6u13C23U+G2sdhAcigixTBB9HxYvz9iAmB+4ahRODxrW8oegwRn9FEjDZORbWV61j46rav9s3yiqTqsGCGp/Vt+DdP4+iOa2QXkb/cxsf4pLdSJ9TIxMk++h+2wx5FfCkAAA==')),\n             str(module_path), 'exec'), module.__dict__)\nrace_path = Path('c05/race.py').resolve()\nif sha256(race_path.read_bytes()).hexdigest() != 'c1a07d27686fb5adf60fced67e128fec817012f6a6d7de784621d786951e7064':\n    raise SystemExit('V3 full-field race source changed; warm-up cancelled.')\nmodule_path = Path('c05/yellow_contact.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '8966e604b7c4873e6b2aacbb968a6e77613bcb0ef656a88986ef445b4f09a1eb':\n    raise SystemExit('Full-field yellow_contact source changed; warm-up cancelled.')\nfrom c05 import yellow_contact as module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(module_path), 'exec'), module.__dict__)\nmodule_path = Path('c05/half_planner.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '863c11b162c76a756976a542156dfe5044b4be32d903e8d7e8bef44fbc654761':\n    raise SystemExit('Full-field half_planner source changed; warm-up cancelled.')\nfrom c05 import half_planner as module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(module_path), 'exec'), module.__dict__)\nfrom c05 import race as race_module\nexec(compile(gzip.decompress(base64.b64decode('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')),\n             str(race_path), 'exec'), race_module.__dict__)\nsource = gzip.decompress(base64.b64decode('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')).decode('utf-8')\n\nfrom types import ModuleType\nimport sys\nmodule = ModuleType('c05.rolling_batch')\nmodule.__package__ = 'c05'\nsys.modules['c05.rolling_batch'] = module\nexec(compile(gzip.decompress(base64.b64decode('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')), 'c05/rolling_batch.py', 'exec'), module.__dict__)\nmodule = ModuleType('c05.white_lower_planner')\nmodule.__package__ = 'c05'\nsys.modules['c05.white_lower_planner'] = module\nexec(compile(gzip.decompress(base64.b64decode('H4sIAAAAAAACCo1UTW/bMAy9+1cQ2aF2q6rptuxQIMcNBfZVoNt6KApBselYqCwZktI2+/WjbDmJsw6YD7Ejkk+Pjx+z2ex7XWtlEGyHRpk1dFoagw5q6yA0CM+NCgjaPtNZK90jvazpLZ2TZVAlQq1QV3w2m2WZajvrAjmGJstqZ1vgjdS1GFGT/ZrOboaj5HXkcBuwSxZnNRFci5UMZTPaK+WDMmUQQbo1Bp98n63T1ehzYz0yuItHybxFTYmI0ppA1Hd+P2+vxdcsy0otvYe7mPCXmG9imB+wLa4yoMe6ShnptqLb+EbYLihrvGhhCTmfv5+zYvRCh5UYxFvCD7fBrLdUWIMQyqggRO5R1wzWaFsMbsugdBsVmW/ls9CqVYGR1HaFPl0eH7/piFjBdyD/ER7fWKMTSdFl5FPsIN/ANwudVCZgBT441SHI0Fd6SGCQmsNnxA6k1mDJ5nbEQZoq3cT3PCk33kknW08C9P9SEYjBoxgsO++VDUEjOfZFy3t+PFCbPfr7+cMUdIAh3/u9YYXUtbir7xL4fLHYWQnoCTWdHrmdpQ6gDz5/u/f3su00Rt6xnXmJSucJ44I854u9dnFYKlw7JHdlwEmzxnzO4N0H+rlcHBQuPg3KKo5aAnb0TxqfJ4Bi4lsi1SM2T+zmfBCIv7AkFad6J7RpGEVRRVLU6QDCX7b5+VgtThNhwvlUCgZzXvwD0dNERi3u42jmA25/S4QdZDlVF0mzI6B9U9LxBBUOFVR77S7ZKP/ZZfEwCelnNvVS/E6isCFnNhClm6YXqXoIVB6MDdTqBq/+YnLQWFx2tBCrPAbtkQglRh/4TUGcpCzhl9Qb/OicdfkJzVSpUbpUSBqtjmpOU+XsZt0cTFfq51TXk2K/KMrGRrWHNeGDDJRrWnsMHLY0siQygyflaXNVS6rsbzQeQ16w4xTjtlBSi0492bD8JHUsSloL1IWtNdV4espAbioVllGrgw52GDbO7DbQyG7gdbyX8/QuXmPKXm+F18kySLwGUv1vkf0BOk/ILcEGAAA=')), 'c05/white_lower_planner.py', 'exec'), module.__dict__)\n\nimport json\nmodule = ModuleType('c05.survey_course')\nmodule.__package__ = 'c05'\nsys.modules[module.__name__] = module\nexec(compile(gzip.decompress(base64.b64decode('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')), 'c05/survey_course.py', 'exec'), module.__dict__)\nmodule.SURVEY_RESOURCE = json.loads(gzip.decompress(base64.b64decode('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')))\n")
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
                        session_settings.update(speed_mps=.18, turn_rps=cfg['pivot_turn_cap_rps'])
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
                                and guard_state.get('speed_mps') == .18 and guard_state.get('turn_rps') == cfg['pivot_turn_cap_rps']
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
    cfg['practice_no_time_limit'] = practice
    cfg['survey_course'] = task == 'reviewed-full-race'
    if cfg['survey_course']:
        cfg['pivot_turn_cap_rps'] = .38 if practice else .42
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
if full:
    source = add_managed_stop(source)
if full:
    benchmark_anchor = "    profile=dest/'settings.json';write_json(profile,cfg)\n"
    source = once(source, benchmark_anchor, benchmark_anchor + '    benchmark = json.loads(\'{"schema_version":1,"baseline_id":"c05-six-runs-20261209","reference_units":"cm","reference_bottles":[{"id":"P01","color":"\\\\u85cd","x_cm":54.2,"y_cm":174.4},{"id":"P02","color":"\\\\u7d05","x_cm":118.0,"y_cm":173.2},{"id":"P03","color":"\\\\u9ec3","x_cm":180.0,"y_cm":183.0},{"id":"P04","color":"\\\\u85cd","x_cm":252.1,"y_cm":181.6},{"id":"P05","color":"\\\\u7da0","x_cm":339.5,"y_cm":177.2},{"id":"P06","color":"\\\\u85cd","x_cm":158.3,"y_cm":153.0},{"id":"P07","color":"\\\\u7d05","x_cm":205.0,"y_cm":154.4},{"id":"P08","color":"\\\\u85cd","x_cm":294.0,"y_cm":157.6},{"id":"P09","color":"\\\\u85cd","x_cm":79.0,"y_cm":139.5},{"id":"P10","color":"\\\\u85cd","x_cm":120.5,"y_cm":124.0},{"id":"P11","color":"\\\\u85cd","x_cm":221.0,"y_cm":130.5},{"id":"P12","color":"\\\\u7d05","x_cm":257.5,"y_cm":131.5},{"id":"P13","color":"\\\\u85cd","x_cm":310.5,"y_cm":117.0},{"id":"P14","color":"\\\\u85cd","x_cm":70.4,"y_cm":75.5},{"id":"P15","color":"\\\\u85cd","x_cm":118.2,"y_cm":83.5},{"id":"P16","color":"\\\\u85cd","x_cm":51.0,"y_cm":112.0},{"id":"P17","color":"\\\\u85cd","x_cm":194.5,"y_cm":50.0},{"id":"P18","color":"\\\\u85cd","x_cm":258.1,"y_cm":72.5},{"id":"P19","color":"\\\\u85cd","x_cm":329.0,"y_cm":70.0},{"id":"P20","color":"\\\\u85cd","x_cm":143.2,"y_cm":42.5},{"id":"P21","color":"\\\\u7d05","x_cm":236.0,"y_cm":30.0},{"id":"P22","color":"\\\\u7da0","x_cm":24.4,"y_cm":22.7},{"id":"P23","color":"\\\\u7d05","x_cm":82.2,"y_cm":22.7},{"id":"P24","color":"\\\\u9ec3","x_cm":180.0,"y_cm":17.0}],"coordinate_match_gate_m":0.2,"ambiguity_margin_m":0.08,"coordinate_association_status":"provisional nearest same-color references; manual video verification required","verified_knockdowns_available":false,"automatic_learning_enabled":false,"median_wait_first60_s":4.26,"median_contact_markers_first60":8.5,"run_summaries":[{"run":"20261208-234741-871-41256","status":"recorded_running","invalid_rows":0,"clock_origin":"first sampled running phase; start uncertainty up to one dashboard sampling interval","sampled_duration_s":198.9,"planned_contact_markers":12,"contact_markers_first60":7,"contact_potential_points_first60":12,"verified_knockdowns":null,"verified_score":null,"wait_for_route_s":74.83,"wait_for_route_first60_s":16.77,"longest_route_wait_s":58.06,"sampled_travel_m":6.699,"sampled_pivot_s":3.19,"sampled_stationary_s":121.44,"unknown_sampling_gap_s":0.0,"input_voltage_range_v":[4.73824,4.86956],"provisional_distinct_survey_contacts":8,"repeated_survey_matches":1},{"run":"20261208-235425-023-45008","status":"recorded_running","invalid_rows":0,"clock_origin":"first sampled running phase; start uncertainty up to one dashboard sampling interval","sampled_duration_s":125.85,"planned_contact_markers":19,"contact_markers_first60":9,"contact_potential_points_first60":13,"verified_knockdowns":null,"verified_score":null,"wait_for_route_s":46.95,"wait_for_route_first60_s":7.45,"longest_route_wait_s":32.16,"sampled_travel_m":8.74,"sampled_pivot_s":8.45,"sampled_stationary_s":45.71,"unknown_sampling_gap_s":0.0,"input_voltage_range_v":[4.76906,4.84946],"provisional_distinct_survey_contacts":10,"repeated_survey_matches":1},{"run":"20261208-235901-495-18220","status":"recorded_running","invalid_rows":0,"clock_origin":"first sampled running phase; start uncertainty up to one dashboard sampling interval","sampled_duration_s":104.11,"planned_contact_markers":13,"contact_markers_first60":9,"contact_potential_points_first60":14,"verified_knockdowns":null,"verified_score":null,"wait_for_route_s":14.92,"wait_for_route_first60_s":0.0,"longest_route_wait_s":14.92,"sampled_travel_m":8.589,"sampled_pivot_s":6.85,"sampled_stationary_s":14.92,"unknown_sampling_gap_s":0.0,"input_voltage_range_v":[4.74762,4.84008],"provisional_distinct_survey_contacts":8,"repeated_survey_matches":1},{"run":"20261209-000314-479-21752","status":"recorded_running","invalid_rows":0,"clock_origin":"first sampled running phase; start uncertainty up to one dashboard sampling interval","sampled_duration_s":104.81,"planned_contact_markers":15,"contact_markers_first60":8,"contact_potential_points_first60":12,"verified_knockdowns":null,"verified_score":null,"wait_for_route_s":17.88,"wait_for_route_first60_s":1.07,"longest_route_wait_s":10.88,"sampled_travel_m":8.728,"sampled_pivot_s":10.62,"sampled_stationary_s":17.88,"unknown_sampling_gap_s":0.0,"input_voltage_range_v":[4.76772,4.85884],"provisional_distinct_survey_contacts":9,"repeated_survey_matches":1},{"run":"20261209-000902-834-51668","status":"recorded_running","invalid_rows":0,"clock_origin":"first sampled running phase; start uncertainty up to one dashboard sampling interval","sampled_duration_s":94.71,"planned_contact_markers":9,"contact_markers_first60":8,"contact_potential_points_first60":13,"verified_knockdowns":null,"verified_score":null,"wait_for_route_s":9.84,"wait_for_route_first60_s":9.84,"longest_route_wait_s":9.84,"sampled_travel_m":6.264,"sampled_pivot_s":5.75,"sampled_stationary_s":23.98,"unknown_sampling_gap_s":0.0,"input_voltage_range_v":[4.75298,4.84544],"provisional_distinct_survey_contacts":7,"repeated_survey_matches":1},{"run":"20261209-001629-814-37316","status":"recorded_running","invalid_rows":0,"clock_origin":"first sampled running phase; start uncertainty up to one dashboard sampling interval","sampled_duration_s":118.23,"planned_contact_markers":16,"contact_markers_first60":16,"contact_potential_points_first60":26,"verified_knockdowns":null,"verified_score":null,"wait_for_route_s":57.29,"wait_for_route_first60_s":0.0,"longest_route_wait_s":57.29,"sampled_travel_m":6.545,"sampled_pivot_s":0.0,"sampled_stationary_s":57.29,"unknown_sampling_gap_s":0.0,"input_voltage_range_v":[4.75968,4.8441],"provisional_distinct_survey_contacts":7,"repeated_survey_matches":1}]}\')\n    write_json(dest/\'benchmark-reference.json\', benchmark)\n    write_json(dest/\'survey-reference.json\', dict(units=\'cm\', origin=\'bottom left\', bottles=benchmark[\'reference_bottles\']))\n    print(\'C05_BENCHMARK_READY c05-six-runs-20261209 median_contact_markers_first60=8.5 median_wait_first60_s=4.26\', flush=True)\n')
patch_panel(health_panel)
if full:
    anchor = "    profile=dest/'settings.json';write_json(profile,cfg)\n"
    source = once(source, anchor, anchor + "    from hashlib import sha256\n    manifest = {'release': 'v3-survey-full-field', 'parent_launcher_sha256': '176f5cd17cbb9388c1fb9da5f8fa081d02c42c2721322eafdabca6a9f9c41858', 'modules': {'live': {'base_sha256': 'b5068d56663800b80fda9b531bb44416855f33784ac461bbb25ab0118aad0efb', 'sha256': '79d3dece49d7f3ef935269465c531d6f810e70384cd183a086a09cbfa400e33a'}, 'half_planner': {'base_sha256': 'b9a1b99b76ca812810731446eb24e5a4ada32dc143e47b1fb734fe155425ba90', 'sha256': 'd07d9d3ea0dac94ea52caf371043da2fbb9bb02fdebe0fac0c1599b49a9b795e'}, 'rolling_batch': {'base_sha256': 'c91fad6bdca2cd2e89ab409bd2691560c3ea5bf2ce44a305d64bdbb463686431', 'sha256': 'c4ff5c8aea67f87fae57c99e952a2223b0f17dac8467924fa12bb0424780ac23'}, 'white_lower_planner': {'base_sha256': '386dec63cbaf1157c1d1e6780e92209c8f326a9082f7d169b1245eec7e55bc66', 'sha256': '644fee71a0558f818f0d7f145f2b95a141737a067d1df1cb8973b1f776f6fed4'}}}\n    manifest.update(mode=task, operator_overlay_sha256=operator_overlay_sha256,\n                    session_settings_sha256=sha256(profile.read_bytes()).hexdigest(),\n                    decision_log='drive.log')\n    write_json(dest/'execution-version.json',manifest)\n")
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
