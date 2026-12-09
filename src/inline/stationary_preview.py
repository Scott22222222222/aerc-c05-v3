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
