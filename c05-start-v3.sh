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
mode=--stationary-check
root=/root/ros2_ws
entry_hash=bc9c4333cca5d529aa59e291d8c7033ed9903c15f64fe5bdc3cba90db16c43ec
if (( $# > 2 )) || { (( $# == 2 )) && [[ $target != --stationary-retest ]]; }; then
    echo 'Usage: c05-start-v3.sh [--check|--check-health] [--stationary-check|--diamond-preview|--reviewed-race|--reviewed-full-race]' >&2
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
sys.argv[:] = [str(source_path), '--stationary-check']
exec(compile(source, str(source_path), 'exec'), {'__file__': str(source_path), '__name__': '__main__'})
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
sys.argv[:] = [str(path), selected_mode]
exec(compile(source, str(path), 'exec'), {'__file__': str(path), '__name__': '__main__'})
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

docker exec "${tty[@]}" -e "C05_HEALTH_PORT=$port" \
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
