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
        "import base64\nimport gzip\n\nmodule_path = Path('c05/world.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '8b8c3469b82350c260e1099a7b8a3d287a1bb281759faa5c9e0306fc8c78553b':\n    raise SystemExit('Full-field world source changed; warm-up cancelled.')\nfrom c05 import world as module\nexec(compile(gzip.decompress(base64.b64decode('@EMBED(overlays/c05/world.py)@')),\n             str(module_path), 'exec'), module.__dict__)\nmodule_path = Path('c05/planner.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != 'f050425f41253ea3eb44056a3322c7871cc53830b8043518829c9387fa5611d0':\n    raise SystemExit('Full-field planner changed; warm-up cancelled.')\nfrom c05 import planner as module\nexec(compile(gzip.decompress(base64.b64decode('@EMBED(overlays/c05/planner.py)@')),\n             str(module_path), 'exec'), module.__dict__)\nmodule_path = Path('c05/half_paths.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '09d8e554470d6219f13420d51816c739b5743212edd72229bb3be8904f2c9f70':\n    raise SystemExit('Full-field half_paths source changed; warm-up cancelled.')\nfrom c05 import half_paths as module\nexec(compile(gzip.decompress(base64.b64decode('@EMBED(overlays/c05/half_paths.py)@')),\n             str(module_path), 'exec'), module.__dict__)\nrace_path = Path('c05/race.py').resolve()\nif sha256(race_path.read_bytes()).hexdigest() != 'c1a07d27686fb5adf60fced67e128fec817012f6a6d7de784621d786951e7064':\n    raise SystemExit('V3 full-field race source changed; warm-up cancelled.')\nmodule_path = Path('c05/yellow_contact.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '8966e604b7c4873e6b2aacbb968a6e77613bcb0ef656a88986ef445b4f09a1eb':\n    raise SystemExit('Full-field yellow_contact source changed; warm-up cancelled.')\nfrom c05 import yellow_contact as module\nexec(compile(gzip.decompress(base64.b64decode('@EMBED(overlays/c05/yellow_contact.py)@')),\n             str(module_path), 'exec'), module.__dict__)\nmodule_path = Path('c05/half_planner.py').resolve()\nif sha256(module_path.read_bytes()).hexdigest() != '863c11b162c76a756976a542156dfe5044b4be32d903e8d7e8bef44fbc654761':\n    raise SystemExit('Full-field half_planner source changed; warm-up cancelled.')\nfrom c05 import half_planner as module\nexec(compile(gzip.decompress(base64.b64decode('@EMBED(overlays/c05/half_planner.py)@')),\n             str(module_path), 'exec'), module.__dict__)\nfrom c05 import race as race_module\nexec(compile(gzip.decompress(base64.b64decode('@EMBED(overlays/c05/race.py)@')),\n             str(race_path), 'exec'), race_module.__dict__)\nsource = gzip.decompress(base64.b64decode('@EMBED(overlays/c05/live.py)@')).decode('utf-8')\n\nfrom types import ModuleType\nimport sys\nmodule = ModuleType('c05.rolling_batch')\nmodule.__package__ = 'c05'\nsys.modules['c05.rolling_batch'] = module\nexec(compile(gzip.decompress(base64.b64decode('@EMBED(overlays/c05/rolling_batch.py)@')), 'c05/rolling_batch.py', 'exec'), module.__dict__)\nmodule = ModuleType('c05.white_lower_planner')\nmodule.__package__ = 'c05'\nsys.modules['c05.white_lower_planner'] = module\nexec(compile(gzip.decompress(base64.b64decode('@EMBED(overlays/c05/white_lower_planner.py)@')), 'c05/white_lower_planner.py', 'exec'), module.__dict__)\n\nimport json\n")
    if 'gzip.decompress(' not in planner_bootstrap:
        raise SystemExit('V3 full-field continuation overlay did not attach.')

if full:
    motion_entry = "exec(compile(source.replace(ros_start, pose_gate + ros_start), str(path), 'exec'),"
    if planner_bootstrap.count(motion_entry) != 1:
        raise SystemExit('Moved-layout bootstrap anchor changed; cancelled.')
    planner_bootstrap = planner_bootstrap.replace(motion_entry, 'from c05 import rolling_batch as c05_edge_experiment\nexec(compile("def bottle_legs(pose, bottle, remaining, geometry, cruise, yaw_limit, *, wider_sweep=False):\\n    if bottle.fixed or math.dist((pose.x,pose.y),(bottle.x,bottle.y)) > 1.8:\\n        return\\n    bearing = math.atan2(bottle.y-pose.y, bottle.x-pose.x)\\n    turn = abs(wrap(bearing-pose.a))\\n    if turn > (2.40 if wider_sweep else 1.65):\\n        return\\n    shapes=((bend,.35,.33) for bend in (0., -.30, .30, -.60, .60))\\n    if wider_sweep and turn>.75:\\n        turn_side=math.copysign(1.,wrap(bearing-pose.a))\\n        shapes=(*shapes, *((turn_side*bend,u,v) for bend,u,v in\\n                           ((.58,.30,.52),(.85,.56,.46),(1.05,.56,.46),(.85,.30,.52))))\\n    for bend,u,v in shapes:\\n        heading = bearing+bend\\n        center = Pose(bottle.x,bottle.y,heading)\\n        offsets = (0.,)\\n        if bottle.color in (\'blue\',\'red\') and geometry.hit_half >= .075:\\n            offsets += (-.04,.04)\\n        for offset in offsets:\\n            x,y = center.xy(-geometry.front+.040,offset)\\n            path = hermite((pose.x,pose.y,pose.a,u),(x,y,heading,v),geometry,cruise)\\n            if not path:\\n                continue\\n            # Require contact at the nominal position and the hard-to-reach side\\n            # of the +/-3 cm position band for a proposed off-centre pass.\\n            if offset:\\n                uncertain = (center.xy(.03, math.copysign(.03,-offset)),)\\n            else:\\n                uncertain = ()\\n            positions = ((bottle.x,bottle.y), *uncertain)\\n            if not all(any(geometry.touched(step.p,px,py) for step in path)\\n                       for px,py in positions):\\n                continue\\n            seconds = route_seconds(pose,path,yaw_limit)\\n            if seconds <= remaining:\\n                yield seconds,path", \'<V3 moved-layout bottle legs>\', \'exec\'), vars(c05_edge_experiment))\nexec(compile(\'EASTWARD_LIMIT_M = 0.2\\nLEFT_SWEEP_X_M = 1.2\\ndef reverses_southwest(origin, path, zone):\\n    """After reaching the left sweep, keep going left/up instead of chasing east."""\\n    if zone != 1:\\n        return False\\n    from c05.rolling_batch import sweep_zone\\n    westmost = origin.x\\n    for step in path:\\n        p = step.p\\n        if sweep_zone(p.x, p.y) == 1:\\n            westmost = min(westmost, p.x)\\n            if westmost <= LEFT_SWEEP_X_M and p.x > westmost + EASTWARD_LIMIT_M:\\n                return True\\n    return False\\n\\ndef plan_batch(tail, targets, remaining, geometry, cruise, yaw_limit, probes=(), zone=None,\\n               left_surveyed=True, upper_pending=False, *, audit=None, history=()):\\n    """Compare feasible forward sequences within the time left for this batch."""\\n    initial = Branch(0.,0,(),(),tail)\\n    best = initial\\n    targets=ordered_targets(targets,zone,left_surveyed)\\n    baseline = plan_greedy(tail,targets,remaining,geometry,cruise,yaw_limit) if zone is None else None\\n    if baseline is not None:\\n        best = Branch(route_seconds(tail.p,baseline.steps[1:],yaw_limit),baseline.score,\\n                      baseline.key[1],(baseline.steps[1:],),baseline.steps[-1])\\n    frontier = [initial]\\n    deadline = monotonic()+.45\\n    reserve=UPPER_YELLOW_RESERVE_S if upper_pending else LOWER_LEFT_RESERVE_S\\n    upper = next((b for b in targets.values() if b.fixed and b.zone==1),None)\\n    ordinary = [b for b in targets.values() if not b.fixed and\\n                (zone!=2 or upper is None or target_zone(b)==2)]\\n    budget=(remaining-reserve if zone==1 else remaining-8.\\n            if zone==2 and upper_pending and upper is None else remaining)\\n    finalists = {}\\n    rejected = Counter()\\n\\n    def select(route, reason):\\n        if audit is not None:\\n            decision = dict(stage=\\\'batch_search\\\', sector=zone, remaining_s=round(remaining,3),\\n                            available=sorted(targets), rejected=dict(rejected), reason=reason)\\n            if route is not None:\\n                decision.update(targets=sorted(route.contacts), points=route.score,\\n                                **route_timing(tail.p,route.steps,yaw_limit))\\n            audit(decision)\\n        return route\\n\\n    def rank(branch):\\n        if zone!=1 or not branch.targets:\\n            return branch.rank\\n        end=branch.tail.p\\n        onward=math.atan2(1.04-end.y,.86-end.x)\\n        return branch.score,-(branch.elapsed+.7*abs(wrap(onward-end.a))/yaw_limit),len(branch.targets)\\n\\n    for _ in range(min(5,len(ordinary))):\\n        candidates = {}\\n        for branch in frontier:\\n            for bottle in ordinary:\\n                if bottle.id in branch.targets:\\n                    continue\\n                first_zone = (target_zone(targets[branch.targets[-1]])\\n                              if zone is not None and branch.targets else zone)\\n                if first_zone is not None and target_zone(bottle)<first_zone:\\n                    rejected[\\\'reverse_sector\\\'] += 1\\n                    continue\\n                legs = bottle_legs(branch.tail.p,bottle,budget-branch.elapsed,\\n                                   geometry,cruise,yaw_limit,wider_sweep=zone==1)\\n                found = False\\n                for seconds,path in legs:\\n                    found = True\\n                    if not in_sweep_strip(path,first_zone,target_zone(bottle)):\\n                        rejected[\\\'outside_sweep\\\'] += 1\\n                        continue\\n                    if zone == 1 and reverses_southwest(\\n                            tail.p, (step for leg in (*branch.legs, path) for step in leg), zone):\\n                        rejected[\\\'southwest_backtrack\\\'] += 1\\n                        continue\\n                    proposal = Branch(branch.elapsed+seconds, branch.score+POINTS[bottle.color],\\n                                      (*branch.targets,bottle.id),(*branch.legs,path),path[-1])\\n                    if rank(proposal) > rank(best):\\n                        best = proposal\\n                    heading_bin = round(proposal.tail.p.a/.25)\\n                    key = (frozenset(proposal.targets),bottle.id,heading_bin)\\n                    previous = candidates.get(key)\\n                    if previous is None or proposal.elapsed < previous.elapsed:\\n                        candidates[key] = proposal\\n                if not found:\\n                    rejected[\\\'no_legal_leg_in_budget\\\'] += 1\\n            if monotonic() >= deadline:\\n                break\\n        top = sorted(candidates.values(),key=rank,reverse=True)[:12]\\n        if zone==1 or (zone==2 and upper is not None):\\n            for branch in top:\\n                key = (branch.targets,round(branch.tail.p.a/.25))\\n                if key not in finalists or rank(branch)>rank(finalists[key]):\\n                    finalists[key]=branch\\n        if not candidates or monotonic() >= deadline:\\n            break\\n        frontier = top\\n\\n    if zone==1 and finalists and hasattr(geometry,\\\'perimeter_command\\\'):\\n        fallback = None\\n        checked = set()\\n        ordered = sorted(finalists.values(),key=rank,reverse=True)\\n        # Compare distinct bottle counts as well as headings. A shorter group\\n        # can leave enough time to start a scoring pass in the upper-left.\\n        shortlist = ordered[:4]+[\\n            next(branch for branch in ordered if len(branch.targets)==count)\\n            for count in sorted({len(branch.targets) for branch in ordered},reverse=True)\\n        ]\\n        for branch in shortlist:\\n            signature=(branch.targets,round(branch.tail.p.a/.25))\\n            if signature in checked:\\n                continue\\n            checked.add(signature)\\n            route = rolling_route(tail,branch)\\n            seconds=follower_time(tail,route,geometry,cruise,yaw_limit,budget)\\n            if seconds is None:\\n                rejected[\\\'follower_budget_or_clearance\\\'] += 1\\n                continue\\n            if fallback is None:\\n                fallback=route\\n            if branch.tail.p.x>1.2:\\n                continue\\n            onward=plan_view(branch.tail,set(),budget-seconds,geometry,cruise,yaw_limit,\\n                             zone=1,left_surveyed=False,can_advance=True,require_upper_left=True,\\n                             history=history,audit=audit)\\n            if onward is not None:\\n                key=(*route.key,(\\\'region_view\\\',onward.key[1],len(route.steps)))\\n                joined=Route([*route.steps,*onward.steps[1:]],key,route.contacts,route.score,tracked=True)\\n                if follower_time(tail,joined,geometry,cruise,yaw_limit,budget) is not None:\\n                    return select(joined,\\\'score_with_upper_left_transition\\\')\\n        return select(fallback,\\\'scoring_prefix\\\' if fallback else \\\'no_followable_prefix\\\')\\n\\n    if zone==2 and upper is not None and probes:\\n        sequence=upper_sequence(tail,upper,finalists.values(),targets,remaining,\\n                                geometry,cruise,yaw_limit,probes)\\n        if sequence is not None:\\n            return select(sequence,\\\'upper_yellow_sequence\\\')\\n\\n    # The original marker fallback also serves profiles without an ordered sweep.\\n    if zone!=2 and best.score <= POINTS[\\\'yellow\\\'] and (zone!=1 or not best.targets):\\n        yellow = upper_yellow_leg(tail,targets,remaining,geometry,cruise,probes)\\n        if yellow is not None and in_sweep_strip(yellow.steps,zone):\\n            seconds = scoring_seconds(tail,yellow,targets,geometry,yaw_limit)\\n            if seconds <= remaining and (POINTS[\\\'yellow\\\'],-seconds,1)>best.rank:\\n                yellow.score = POINTS[\\\'yellow\\\']\\n                return select(yellow,\\\'yellow_fallback\\\')\\n    if best.targets:\\n        return select(rolling_route(tail,best),\\\'highest_ranked_scoring_batch\\\')\\n    return select(None,\\\'no_scoring_batch\\\')\\n\\ndef plan_view(tail, visited, remaining, geometry, cruise, yaw_limit, zone=None,\\n              left_surveyed=True, can_advance=True, *, require_upper_left=False, upper_pending=False,\\n              history=(), audit=None):\\n    """Continue towards a new mapped viewpoint while the camera gathers targets."""\\n    p = tail.p\\n    upper_marker = diamond_vertices(1)\\n    if not geometry.fully_outside(p, upper_marker, .025):\\n        if audit is not None:\\n            audit(dict(stage=\\\'view_search\\\',sector=zone,reason=\\\'inside_marker_clearance\\\',candidates=[]))\\n        return None\\n    candidates = []\\n    decisions = []\\n    # The upper sweep\\\'s intermediate guide gives the camera a view along the\\n    # row before approaching the upper diamond.\\n    # Additional left-side observation points approach the rows from the open side.\\n    for index, (x, y) in enumerate((*VIEWS, GUIDES[4][2], (.86,.55), (.65,.91), (.77,1.37))):\\n        distance = math.dist((p.x,p.y),(x,y))\\n        area = sweep_zone(x,y)\\n        rejection = None\\n        if (require_upper_left and area!=2) or (\\n                zone is not None and (not zone<=area<=zone+int(can_advance) or\\n                                      (not left_surveyed and area==3))):\\n            rejection = \\\'outside_observation_sector\\\'\\n        elif index in visited or index in GATE_SECTORS:\\n            rejection = \\\'visited_or_gate\\\'\\n        elif not .25 <= distance <= 1.20:\\n            rejection = \\\'view_distance\\\'\\n        if rejection is not None:\\n            if audit is not None:\\n                decisions.append(dict(view=index,purpose=\\\'observe\\\',sector=area,rejected=rejection))\\n            continue\\n        heading = math.atan2(y-p.y,x-p.x)\\n        turn = abs(wrap(heading-p.a))\\n        priority = int(zone is not None and area==zone)\\n        reserve=UPPER_YELLOW_RESERVE_S if upper_pending else LOWER_LEFT_RESERVE_S\\n        if zone==1 and can_advance and remaining<=reserve+4.:\\n            priority = int(area!=2)\\n        elif zone==2 and upper_pending:\\n            priority = int(area!=2 or index!=len(VIEWS))\\n        elif not left_surveyed and zone in (1,2):\\n            priority = int(area!=zone or x>1.2)\\n        candidates.append((priority,distance+.25*turn,index,x,y,heading,turn))\\n    horizon = .15+abs(tail.v)/.65\\n    can_stop = all(geometry.clear(advance(p,tail.v,tail.w,horizon*i/4),.012)\\n                   for i in range(1,5))\\n    options = []\\n    for priority, _, index, x, y, heading, turn in candidates:\\n        area = sweep_zone(x,y)\\n        for kind in (\\\'arc\\\', \\\'pivot\\\'):\\n            candidate = dict(view=index, purpose=\\\'observe\\\', connection=kind, sector=area)\\n            if kind == \\\'arc\\\':\\n                if turn > 1.05:\\n                    decisions.append(dict(candidate, rejected=\\\'arc_heading\\\'))\\n                    continue\\n                pivot = []\\n            else:\\n                if not can_stop or turn < .04 or (turn > 1.75 and area == zone):\\n                    decisions.append(dict(candidate, rejected=\\\'low_gain_pivot_or_no_stopping_room\\\'))\\n                    continue\\n                delta = wrap(heading-p.a)\\n                count = max(1,math.ceil(turn/.045))\\n                pivot = [Step(Pose(p.x,p.y,p.a+delta*i/count),0.,math.copysign(yaw_limit,delta))\\n                         for i in range(1,count+1)]\\n                if not all(geometry.clear(s.p,.012) and geometry.fully_outside(s.p,upper_marker,.025)\\n                           for s in pivot):\\n                    decisions.append(dict(candidate, rejected=\\\'pivot_clearance\\\'))\\n                    continue\\n            entry = pivot[-1].p if pivot else p\\n            path = hermite((p.x,p.y,entry.a,.34 if pivot else .36),(x,y,heading,.34),geometry,cruise)\\n            if (not path or not in_sweep_strip(path,zone,None if zone is None else zone+int(can_advance))\\n                    or any(not geometry.fully_outside(s.p,upper_marker,.025) for s in path)):\\n                decisions.append(dict(candidate, rejected=\\\'route_clearance_or_sector\\\'))\\n                continue\\n            if reverses_southwest(p,path,zone):\\n                decisions.append(dict(candidate, rejected=\\\'southwest_backtrack\\\'))\\n                continue\\n            timing = route_timing(p, (*pivot,*path), yaw_limit)\\n            candidate.update(timing)\\n            if timing[\\\'total_s\\\']+.15 > remaining:\\n                decisions.append(dict(candidate, rejected=\\\'time_budget\\\'))\\n                continue\\n            if history and retraces_view(p,path,history):\\n                decisions.append(dict(candidate, rejected=\\\'already_driven_corridor\\\'))\\n                continue\\n            # Account for the whole connection. Reward a useful next view without\\n            # letting its sector preference hide a long stationary turn.\\n            cost = timing[\\\'total_s\\\'] + .60*timing[\\\'pivot_s\\\'] + 1.5*priority\\n            candidate.update(cost=round(cost,3))\\n            options.append((cost,index,kind,[tail,*pivot,*path]))\\n            decisions.append(candidate)\\n    winner = min(options,key=lambda option:option[:3]) if options else None\\n    if audit is not None:\\n        for item in decisions:\\n            if \\\'rejected\\\' not in item:\\n                item[\\\'result\\\'] = (\\\'selected\\\' if winner and (item[\\\'view\\\'],item[\\\'connection\\\'])==winner[1:3]\\n                                  else \\\'higher_cost\\\')\\n        audit(dict(stage=\\\'view_search\\\',sector=zone,remaining_s=round(remaining,3),candidates=decisions))\\n    if winner is not None:\\n        _,index,_,path = winner\\n        return Route(path,(\\\'region_view\\\',index),set(),0.,tracked=True)\', \'<V3 no-backtrack experiment>\', \'exec\'), vars(c05_edge_experiment))\nif source.count("clearance = radius + FIELD[\'black_line_width\']/2 + self.margin + planning_pad") != 1:\n    raise SystemExit(\'Central line geometry changed; cancelled.\')\nsource = source.replace("clearance = radius + FIELD[\'black_line_width\']/2 + self.margin + planning_pad", "clearance = radius - FIELD[\'black_line_width\']/2 + self.margin + planning_pad", 1)\nexec(compile(\'def estimated_visible_cells(pose):\\n    """Conservative camera coverage hint, never evidence that a cell is clear."""\\n    from c05.rolling_batch import FIELD\\n    c,s = math.cos(pose.a),math.sin(pose.a)\\n    cx,cy,radius=FIELD["circle"]\\n    cells=set()\\n    for ix in range(math.floor(FIELD["width"]/.20+1e-6)):\\n        for iy in range(math.floor(FIELD["height"]/.20+1e-6)):\\n            x,y=.10+.20*ix,.10+.20*iy\\n            if (math.hypot(x-cx,y-cy)<=radius\\n                    or any(a <= x <= b and c0 <= y <= d\\n                           for a,c0,b,d in (gate["bounds"] for gate in FIELD["gates"]))):\\n                continue\\n            dx,dy=x-pose.x,y-pose.y\\n            forward,lateral=dx*c+dy*s,-dx*s+dy*c\\n            if .35<=forward and dx*dx+dy*dy<=1.20**2 and abs(lateral)<=.53*forward:\\n                cells.add((ix,iy))\\n    return cells\\n\\ndef explore_unvisited(tail, visited, remaining, geometry, cruise, yaw_limit, zone,\\n                      history, audit=None, coverage=frozenset()):\\n    """Pick a reachable observation point using actual travelled positions."""\\n    from c05.rolling_batch import (FIELD, Route, Step, Pose, advance, diamond_vertices,\\n                                  hermite, in_sweep_strip, retraces_view, route_seconds,\\n                                  sweep_zone, wrap)\\n    if zone is None or remaining <= 1. or not geometry.clear(tail.p,.012):\\n        return None\\n    upper = min(3,zone+1)\\n    start = tail.p\\n    marker = diamond_vertices(1)\\n    options = []\\n    for ix in range(1,18):\\n        for iy in range(1,10):\\n            x,y = .20*ix,.20*iy\\n            ident = 1000+ix*10+iy\\n            area = sweep_zone(x,y)\\n            distance = math.hypot(start.x-x,start.y-y)\\n            if ident in visited or area not in (zone,upper) or not .23 <= distance <= .90:\\n                continue\\n            if any(math.hypot(x-u,y-v) < .18 for u,v in history):\\n                continue\\n            if any(a <= x <= c and b <= y <= d for a,b,c,d in\\n                   (gate["bounds"] for gate in FIELD["gates"])):\\n                continue\\n            if zone == 1 and start.x <= 1.2 and area == 1 and x > start.x+.20:\\n                continue\\n            heading = math.atan2(y-start.y,x-start.x)\\n            turn = abs(wrap(heading-start.a))\\n            goal = Pose(x,y,heading)\\n            if turn > (2.10 if area != zone else 1.70) or not all(\\n                    geometry.clear(advance(goal,.15,0.,dt),.012) for dt in (0.,.4,.8,1.2)):\\n                continue\\n            duration = distance/cruise + turn/yaw_limit\\n            gain = len(estimated_visible_cells(goal)-coverage)\\n            # Uniform prior over unobserved cells. Time and heading change still matter.\\n            score = duration + (1.4 if area == zone else 0) - min(2.5, .22*gain)\\n            options.append((score,ident,x,y,heading,turn,gain))\\n    for _,ident,x,y,heading,turn,gain in sorted(options)[:8]:\\n        for pivot_first in (False,True):\\n            if pivot_first and (abs(tail.v)>.005 or abs(tail.w)>.04 or turn<.04):\\n                continue\\n            pivot = []\\n            if pivot_first:\\n                delta = wrap(heading-start.a)\\n                steps = math.ceil(turn/.04)\\n                pivot = [Step(Pose(start.x,start.y,start.a+delta*i/steps),0.,math.copysign(yaw_limit,delta))\\n                         for i in range(1,steps+1)]\\n            entry = pivot[-1].p if pivot else start\\n            curve = hermite((start.x,start.y,entry.a,.36),(x,y,heading,.34),geometry,cruise)\\n            if not curve:\\n                continue\\n            path = [*pivot,*curve]\\n            if (not in_sweep_strip(path,zone,upper)\\n                    or any(not geometry.clear(step.p,.012)\\n                           or not geometry.fully_outside(step.p,marker,.025)\\n                           or geometry.perimeter_command(step.p,step.v,step.w)==(0.,0.)\\n                           for step in path if step.v or step.w)\\n                    or retraces_view(start,path,history)\\n                    or route_seconds(start,path,yaw_limit)+.5 > remaining):\\n                continue\\n            if audit:\\n                audit(dict(stage="unvisited_view",from_sector=zone,to_sector=sweep_zone(x,y),\\n                           waypoint=[round(x,2),round(y,2)],kind="pivot" if pivot_first else "arc",\\n                           estimated_new_view_cells=gain))\\n            return Route([tail,*path],("region_view",ident),set(),0.,tracked=True)\\n    return None\\n\\ndef _regular_plan_view(tail, visited, remaining, geometry, cruise, yaw_limit, zone=None,\\n              left_surveyed=True, can_advance=True, *, require_upper_left=False, upper_pending=False,\\n              history=(), audit=None):\\n    """Continue towards a new mapped viewpoint while the camera gathers targets."""\\n    p = tail.p\\n    upper_marker = diamond_vertices(1)\\n    if not geometry.fully_outside(p, upper_marker, .025):\\n        if audit is not None:\\n            audit(dict(stage=\\\'view_search\\\',sector=zone,reason=\\\'inside_marker_clearance\\\',candidates=[]))\\n        return None\\n    candidates = []\\n    decisions = []\\n    # The upper sweep\\\'s intermediate guide gives the camera a view along the\\n    # row before approaching the upper diamond.\\n    # Additional left-side observation points approach the rows from the open side.\\n    for index, (x, y) in enumerate((*VIEWS, GUIDES[4][2], (.86,.55), (.65,.91), (.77,1.37))):\\n        distance = math.dist((p.x,p.y),(x,y))\\n        area = sweep_zone(x,y)\\n        rejection = None\\n        if (require_upper_left and area!=2) or (\\n                zone is not None and (not zone<=area<=zone+int(can_advance) or\\n                                      (not left_surveyed and area==3))):\\n            rejection = \\\'outside_observation_sector\\\'\\n        elif index in visited or index in GATE_SECTORS:\\n            rejection = \\\'visited_or_gate\\\'\\n        elif not .25 <= distance <= 1.20:\\n            rejection = \\\'view_distance\\\'\\n        if rejection is not None:\\n            if audit is not None:\\n                decisions.append(dict(view=index,purpose=\\\'observe\\\',sector=area,rejected=rejection))\\n            continue\\n        heading = math.atan2(y-p.y,x-p.x)\\n        turn = abs(wrap(heading-p.a))\\n        priority = int(zone is not None and area==zone)\\n        reserve=UPPER_YELLOW_RESERVE_S if upper_pending else LOWER_LEFT_RESERVE_S\\n        if zone==1 and can_advance and remaining<=reserve+4.:\\n            priority = int(area!=2)\\n        elif zone==2 and upper_pending:\\n            priority = int(area!=2 or index!=len(VIEWS))\\n        elif not left_surveyed and zone in (1,2):\\n            priority = int(area!=zone or x>1.2)\\n        candidates.append((priority,distance+.25*turn,index,x,y,heading,turn))\\n    horizon = .15+abs(tail.v)/.65\\n    can_stop = all(geometry.clear(advance(p,tail.v,tail.w,horizon*i/4),.012)\\n                   for i in range(1,5))\\n    options = []\\n    for priority, _, index, x, y, heading, turn in candidates:\\n        area = sweep_zone(x,y)\\n        for kind in (\\\'arc\\\', \\\'pivot\\\'):\\n            candidate = dict(view=index, purpose=\\\'observe\\\', connection=kind, sector=area)\\n            if kind == \\\'arc\\\':\\n                if turn > 1.05:\\n                    decisions.append(dict(candidate, rejected=\\\'arc_heading\\\'))\\n                    continue\\n                pivot = []\\n            else:\\n                if not can_stop or turn < .04 or (turn > 1.75 and area == zone):\\n                    decisions.append(dict(candidate, rejected=\\\'low_gain_pivot_or_no_stopping_room\\\'))\\n                    continue\\n                delta = wrap(heading-p.a)\\n                count = max(1,math.ceil(turn/.045))\\n                pivot = [Step(Pose(p.x,p.y,p.a+delta*i/count),0.,math.copysign(yaw_limit,delta))\\n                         for i in range(1,count+1)]\\n                if not all(geometry.clear(s.p,.012) and geometry.fully_outside(s.p,upper_marker,.025)\\n                           for s in pivot):\\n                    decisions.append(dict(candidate, rejected=\\\'pivot_clearance\\\'))\\n                    continue\\n            entry = pivot[-1].p if pivot else p\\n            path = hermite((p.x,p.y,entry.a,.34 if pivot else .36),(x,y,heading,.34),geometry,cruise)\\n            if (not path or not in_sweep_strip(path,zone,None if zone is None else zone+int(can_advance))\\n                    or any(not geometry.fully_outside(s.p,upper_marker,.025) for s in path)):\\n                decisions.append(dict(candidate, rejected=\\\'route_clearance_or_sector\\\'))\\n                continue\\n            timing = route_timing(p, (*pivot,*path), yaw_limit)\\n            candidate.update(timing)\\n            if timing[\\\'total_s\\\']+.15 > remaining:\\n                decisions.append(dict(candidate, rejected=\\\'time_budget\\\'))\\n                continue\\n            if history and retraces_view(p,path,history):\\n                decisions.append(dict(candidate, rejected=\\\'already_driven_corridor\\\'))\\n                continue\\n            # Account for the whole connection. Reward a useful next view without\\n            # letting its sector preference hide a long stationary turn.\\n            cost = timing[\\\'total_s\\\'] + .60*timing[\\\'pivot_s\\\'] + 1.5*priority\\n            candidate.update(cost=round(cost,3))\\n            options.append((cost,index,kind,[tail,*pivot,*path]))\\n            decisions.append(candidate)\\n    winner = min(options,key=lambda option:option[:3]) if options else None\\n    if audit is not None:\\n        for item in decisions:\\n            if \\\'rejected\\\' not in item:\\n                item[\\\'result\\\'] = (\\\'selected\\\' if winner and (item[\\\'view\\\'],item[\\\'connection\\\'])==winner[1:3]\\n                                  else \\\'higher_cost\\\')\\n        audit(dict(stage=\\\'view_search\\\',sector=zone,remaining_s=round(remaining,3),candidates=decisions))\\n    if winner is not None:\\n        _,index,_,path = winner\\n        return Route(path,(\\\'region_view\\\',index),set(),0.,tracked=True)\\n\\ndef plan_view(tail, visited, remaining, geometry, cruise, yaw_limit, zone=None,\\n              left_surveyed=True, can_advance=True, *, require_upper_left=False, upper_pending=False,\\n              history=(), audit=None, coverage=frozenset()):\\n    found = _regular_plan_view(tail,visited,remaining,geometry,cruise,yaw_limit,zone,left_surveyed,\\n                              can_advance,require_upper_left=require_upper_left,upper_pending=upper_pending,\\n                              history=history,audit=audit)\\n    if require_upper_left:\\n        return found\\n    if found is not None and not coverage:\\n        goal = found.steps[-1].p\\n        if (all(math.hypot(goal.x-x,goal.y-y) >= .18 for x,y in history)\\n                and all(geometry.clear(advance(goal,.15,0.,dt),.012) for dt in (.4,.8,1.2))):\\n            return found\\n    explored = explore_unvisited(tail,visited,remaining,geometry,cruise,yaw_limit,zone,history,audit,coverage)\\n    return explored if explored is not None else found\\n\\ndef update(self, route, index, pose, targets, passed, now, remaining):\\n        tail = route.steps[-1]\\n        self.observe_zone(pose)\\n        zone = self.planning_zone(tail.p)\\n        can_advance=self.can_advance(zone)\\n        distance = math.dist((pose.x, pose.y), (tail.p.x, tail.p.y))\\n        # Count remaining path length so a nearby parallel leg cannot trigger early.\\n        points = route.steps[index:]\\n        length = sum(math.dist((a.p.x, a.p.y), (b.p.x, b.p.y))\\n                     for a, b in zip(points, points[1:]))\\n        excluded=passed | route.contacts\\n        upper_pending=upper_yellow_pending(targets,excluded)\\n        if length > (1.30 if zone==2 and upper_pending else 1.0):\\n            return None\\n        surveyed_at_exit=self.left_surveyed or (\\n            zone==2 and 1 in self.left_seen and tail.p.x<=1.2 and sweep_zone(tail.p.x,tail.p.y)==2\\n        )\\n        available = ordered_targets(latest_targets(targets,excluded,now),\\n                                    zone,surveyed_at_exit,can_advance)\\n        upper_ids={i for i,b in available.items() if b.fixed and b.zone==1}\\n        budget = remaining-length/self.cruise\\n        if self.candidate is not None and (now-self.candidate_time>8. or\\n                self.candidate_seconds>budget or any(\\n                    target not in available or math.dist(\\n                        (available[target].x,available[target].y),self.candidate_positions[target])>.035\\n                    for target in self.candidate.contacts)):\\n            self.candidate = None\\n        if self.future is not None and self.future.done():\\n            result = self.future.result()\\n            self.future = None\\n            if (result is not None and now-self.requested <= 8. and all(\\n                    target in available and math.dist(\\n                        (available[target].x,available[target].y),self.snapshots[target])<=.035\\n                    for target in result.contacts)):\\n                seconds = scoring_seconds(tail,result,available,self.geometry,self.yaw_limit)\\n                preferred=(bool(result.contacts & upper_ids),result.score,-seconds)\\n                current=(bool(self.candidate.contacts & upper_ids),self.candidate.score,-self.candidate_seconds\\n                         ) if self.candidate is not None else None\\n                if seconds <= budget and (current is None or preferred >= current):\\n                    self.candidate = result\\n                    self.candidate_positions = self.snapshots\\n                    self.candidate_time = self.requested\\n                    self.candidate_seconds = seconds\\n        candidate = self.candidate\\n        new_view = any(key not in self.snapshots or math.dist((b.x,b.y),self.snapshots[key])>.018\\n                       for key,b in available.items())\\n        view_scope = (zone,surveyed_at_exit,can_advance,upper_pending)\\n        if self.view_scope != view_scope and length <= .65:\\n            if self.view_future is not None:\\n                self.view_future.cancel()\\n            self.view_scope = view_scope\\n            visited = self.visited_views\\n            if self.active_view is not None:\\n                visited = visited | {self.active_view[0]}\\n            self.view = None\\n            self.view_future = self.worker.submit(\\n                plan_view,tail,frozenset(visited),remaining-length/self.cruise,\\n                self.geometry,self.cruise,self.yaw_limit,zone,surveyed_at_exit,can_advance,\\n                upper_pending=upper_pending,history=tuple(self.history),audit=self.audit,\\n                coverage=frozenset(getattr(self,\\\'camera_coverage\\\',())))\\n        if self.view_future is not None and self.view_future.done():\\n            self.view = self.view_future.result()\\n            self.view_future = None\\n        if length <= .035 and distance <= .026 and abs(wrap(pose.a-tail.p.a)) <= .16:\\n            if candidate is not None and candidate.contacts & upper_ids and not self.left_surveyed:\\n                candidate=None\\n            chosen = candidate or self.view\\n            if chosen is not None:\\n                if not chosen.contacts and retraces_view(tail.p, chosen.steps, self.history):\\n                    if self.audit is not None:\\n                        self.audit(dict(stage=\\\'handoff_rejected\\\',reason=\\\'already_driven_corridor\\\',route=chosen.key))\\n                    self.view = None\\n                    return None\\n                self.accept(chosen)\\n                self.clear()\\n                return chosen\\n        if (available and self.future is None and now-self.requested >= .30\\n                and (candidate is None or new_view)):\\n            self.requested = now\\n            self.snapshots = {key: (b.x, b.y) for key, b in available.items()}\\n            self.future = self.worker.submit(plan_batch, tail, deepcopy(available),\\n                                             remaining-length/self.cruise, self.geometry,\\n                                             self.cruise, self.yaw_limit, self.probes,zone,surveyed_at_exit,\\n                                             upper_pending, audit=self.audit, history=tuple(self.history))\\n        return None\\nRollingBatch.update = update\\n\', \'<V3 unvisited view planner>\', \'exec\'), vars(c05_edge_experiment))\nfor old, new in ((\'if all(self.perimeter_clear(p,.025) and\', \'if all(self.perimeter_clear(p,.025) and self.clear(p,.012) and\'), (\'        if survey is None or route is not None:\\n            world.observe(\', "        if rolling is not None:\\n            from .rolling_batch import estimated_visible_cells\\n            if not hasattr(rolling,\'camera_coverage\'):\\n                rolling.camera_coverage = set()\\n            rolling.camera_coverage.update(estimated_visible_cells(camera_pose))\\n        if survey is None or route is not None:\\n            world.observe("), ("    reason=\'waiting_for_start\';", "    prefer_unvisited=False\\n    reason=\'waiting_for_start\';"), (\'        nonlocal locked_zone,released_zone,reason,done\\n\', \'        nonlocal locked_zone,released_zone,reason,done\\n        nonlocal route,idx,rolling_active,last_plan,pending,prefer_unvisited\\n\'), (\'                if survey is not None:\\n                    done=True\\n        msg=typ()\', \'                if survey is not None:\\n                    done=True\\n                elif route is not None and rolling is not None and locked_zone is None and g.clear(pose):\\n                    # Replan from the current safe pose rather than retrying the blocked leg.\\n                    route=None;idx=0;rolling_active=False;last_plan=-10.\\n                    if pending is not None:\\n                        pending.cancel()\\n                        pending=None\\n                    rolling.clear()\\n                    pass_memory.set_route(None,())\\n                    prefer_unvisited=True\\n        msg=typ()\'), (\'        nonlocal rolling_active\\n        now=time.monotonic(); elapsed\', \'        nonlocal rolling_active,prefer_unvisited\\n        now=time.monotonic(); elapsed\'), (\'                route=new;idx=0;route_birth=now if yellow_chain or stationary_result else request_time\', \'                route=new;idx=0;route_birth=now if yellow_chain or stationary_result else request_time\\n                prefer_unvisited=False\'), (\'            def compute(s,bs,rem,stamp,observed_at,passed,sweep,visited,surveyed,can_advance):\', "            def compute(s,bs,rem,stamp,observed_at,passed,sweep,visited,surveyed,can_advance,\\n                        prefer_unvisited=prefer_unvisited,\\n                        coverage=frozenset(getattr(rolling,\'camera_coverage\',()))):"), (\'surveyed,can_advance,upper_pending=upper_pending,history=history,\\n                                             audit=record_decision)\', \'surveyed,can_advance,upper_pending=upper_pending,history=history,\\n                                             audit=record_decision,coverage=coverage)\'), (\'                else:\\n                    planner.visit_pose(s.p,stamp)\', "                elif prefer_unvisited and sweep is not None:\\n                    from .rolling_batch import explore_unvisited\\n                    from .planner import Route\\n                    result=explore_unvisited(s,visited,rem,g,cruise,cfg[\'practice_turn_cap_rps\'],\\n                                             sweep,history,record_decision,coverage)\\n                    if result is None:\\n                        result=Route([],None,set(),0,tracked=True)\\n                else:\\n                    planner.visit_pose(s.p,stamp)")):\n    if source.count(old) != 1:\n        raise SystemExit(\'Unvisited-view live overlay anchor changed: \'+old[:60])\n    source = source.replace(old,new,1)\nexec(compile(\'def upper_sweep_reverses(start, path, zone, upper_pending):\\n    if zone != 2 or not upper_pending:\\n        return False\\n    north = start\\n    for step in path:\\n        pose = step.p\\n        if pose.y > north.y:\\n            north = pose\\n        if north.y >= 1.50 and pose.x < north.x-.22 and pose.y < north.y-.22:\\n            return True\\n    return False\\n\\ndef observation_clear(path, geometry, zone):\\n    """Keep steering reserve at the west wall ends during the upper-left sweep."""\\n    if zone != 2:\\n        return True\\n    return all(geometry.clear(step.p, .045) and\\n               all(geometry.clear(advance(step.p, step.v, step.w, dt), .025)\\n                   for dt in (.15, .35))\\n               for step in path)\\n\\nEASTWARD_LIMIT_M = 0.2\\nLEFT_SWEEP_X_M = 1.2\\ndef reverses_southwest(origin, path, zone):\\n    """After reaching the left sweep, keep going left/up instead of chasing east."""\\n    if zone != 1:\\n        return False\\n    from c05.rolling_batch import sweep_zone\\n    westmost = origin.x\\n    for step in path:\\n        p = step.p\\n        if sweep_zone(p.x, p.y) == 1:\\n            westmost = min(westmost, p.x)\\n            if westmost <= LEFT_SWEEP_X_M and p.x > westmost + EASTWARD_LIMIT_M:\\n                return True\\n    return False\\n\\ndef plan_batch(tail, targets, remaining, geometry, cruise, yaw_limit, probes=(), zone=None,\\n               left_surveyed=True, upper_pending=False, *, audit=None, history=()):\\n    """Compare feasible forward sequences within the time left for this batch."""\\n    initial = Branch(0.,0,(),(),tail)\\n    best = initial\\n    targets=ordered_targets(targets,zone,left_surveyed)\\n    baseline = plan_greedy(tail,targets,remaining,geometry,cruise,yaw_limit) if zone is None else None\\n    if baseline is not None:\\n        best = Branch(route_seconds(tail.p,baseline.steps[1:],yaw_limit),baseline.score,\\n                      baseline.key[1],(baseline.steps[1:],),baseline.steps[-1])\\n    frontier = [initial]\\n    deadline = monotonic()+.45\\n    reserve=UPPER_YELLOW_RESERVE_S if upper_pending else LOWER_LEFT_RESERVE_S\\n    upper = next((b for b in targets.values() if b.fixed and b.zone==1),None)\\n    ordinary = [b for b in targets.values() if not b.fixed and\\n                (zone!=2 or upper is None or target_zone(b)==2)]\\n    budget=(remaining-reserve if zone==1 else remaining-8.\\n            if zone==2 and upper_pending and upper is None else remaining)\\n    finalists = {}\\n    rejected = Counter()\\n\\n    def select(route, reason):\\n        if audit is not None:\\n            decision = dict(stage=\\\'batch_search\\\', sector=zone, remaining_s=round(remaining,3),\\n                            available=sorted(targets), rejected=dict(rejected), reason=reason)\\n            if route is not None:\\n                decision.update(targets=sorted(route.contacts), points=route.score,\\n                                **route_timing(tail.p,route.steps,yaw_limit))\\n            audit(decision)\\n        return route\\n\\n    def rank(branch):\\n        if zone!=1 or not branch.targets:\\n            return branch.rank\\n        end=branch.tail.p\\n        onward=math.atan2(1.04-end.y,.86-end.x)\\n        first=targets[branch.targets[0]]\\n        cost=branch.elapsed+.7*abs(wrap(onward-end.a))/yaw_limit\\n        if first.color==\\\'red\\\':\\n            cost-=1.5\\n        return branch.score,-cost,len(branch.targets)\\n\\n    for _ in range(min(5,len(ordinary))):\\n        candidates = {}\\n        for branch in frontier:\\n            for bottle in ordinary:\\n                if bottle.id in branch.targets:\\n                    continue\\n                first_zone = (target_zone(targets[branch.targets[-1]])\\n                              if zone is not None and branch.targets else zone)\\n                if first_zone is not None and target_zone(bottle)<first_zone:\\n                    rejected[\\\'reverse_sector\\\'] += 1\\n                    continue\\n                legs = bottle_legs(branch.tail.p,bottle,budget-branch.elapsed,\\n                                   geometry,cruise,yaw_limit,wider_sweep=zone==1)\\n                found = False\\n                for seconds,path in legs:\\n                    found = True\\n                    if not in_sweep_strip(path,first_zone,target_zone(bottle)):\\n                        rejected[\\\'outside_sweep\\\'] += 1\\n                        continue\\n                    if zone == 1 and reverses_southwest(\\n                            tail.p, (step for leg in (*branch.legs, path) for step in leg), zone):\\n                        rejected[\\\'southwest_backtrack\\\'] += 1\\n                        continue\\n                    if upper_sweep_reverses(\\n                            tail.p,(step for leg in (*branch.legs,path) for step in leg),zone,upper_pending):\\n                        rejected[\\\'upper_left_southwest_return\\\'] += 1\\n                        continue\\n                    proposal = Branch(branch.elapsed+seconds, branch.score+POINTS[bottle.color],\\n                                      (*branch.targets,bottle.id),(*branch.legs,path),path[-1])\\n                    if rank(proposal) > rank(best):\\n                        best = proposal\\n                    heading_bin = round(proposal.tail.p.a/.25)\\n                    key = (frozenset(proposal.targets),bottle.id,heading_bin)\\n                    previous = candidates.get(key)\\n                    if previous is None or proposal.elapsed < previous.elapsed:\\n                        candidates[key] = proposal\\n                if not found:\\n                    rejected[\\\'no_legal_leg_in_budget\\\'] += 1\\n            if monotonic() >= deadline:\\n                break\\n        top = sorted(candidates.values(),key=rank,reverse=True)[:12]\\n        if zone==1 or (zone==2 and upper is not None):\\n            for branch in top:\\n                key = (branch.targets,round(branch.tail.p.a/.25))\\n                if key not in finalists or rank(branch)>rank(finalists[key]):\\n                    finalists[key]=branch\\n        if not candidates or monotonic() >= deadline:\\n            break\\n        frontier = top\\n\\n    if zone==1 and finalists and hasattr(geometry,\\\'perimeter_command\\\'):\\n        fallback = None\\n        checked = set()\\n        ordered = sorted(finalists.values(),key=rank,reverse=True)\\n        # Compare distinct bottle counts as well as headings. A shorter group\\n        # can leave enough time to start a scoring pass in the upper-left.\\n        shortlist = ordered[:4]+[\\n            next(branch for branch in ordered if len(branch.targets)==count)\\n            for count in sorted({len(branch.targets) for branch in ordered},reverse=True)\\n        ]\\n        for branch in shortlist:\\n            signature=(branch.targets,round(branch.tail.p.a/.25))\\n            if signature in checked:\\n                continue\\n            checked.add(signature)\\n            route = rolling_route(tail,branch)\\n            seconds=follower_time(tail,route,geometry,cruise,yaw_limit,budget)\\n            if seconds is None:\\n                rejected[\\\'follower_budget_or_clearance\\\'] += 1\\n                continue\\n            if fallback is None:\\n                fallback=route\\n            if branch.tail.p.x>1.2:\\n                continue\\n            onward=plan_view(branch.tail,set(),budget-seconds,geometry,cruise,yaw_limit,\\n                             zone=1,left_surveyed=False,can_advance=True,require_upper_left=True,\\n                             history=history,audit=audit)\\n            if onward is not None:\\n                key=(*route.key,(\\\'region_view\\\',onward.key[1],len(route.steps)))\\n                joined=Route([*route.steps,*onward.steps[1:]],key,route.contacts,route.score,tracked=True)\\n                if follower_time(tail,joined,geometry,cruise,yaw_limit,budget) is not None:\\n                    return select(joined,\\\'score_with_upper_left_transition\\\')\\n        return select(fallback,\\\'scoring_prefix\\\' if fallback else \\\'no_followable_prefix\\\')\\n\\n    if zone==2 and upper is not None and probes:\\n        sequence=upper_sequence(tail,upper,finalists.values(),targets,remaining,\\n                                geometry,cruise,yaw_limit,probes)\\n        if sequence is not None:\\n            return select(sequence,\\\'upper_yellow_sequence\\\')\\n\\n    # The original marker fallback also serves profiles without an ordered sweep.\\n    if zone!=2 and best.score <= POINTS[\\\'yellow\\\'] and (zone!=1 or not best.targets):\\n        yellow = upper_yellow_leg(tail,targets,remaining,geometry,cruise,probes)\\n        if yellow is not None and in_sweep_strip(yellow.steps,zone):\\n            seconds = scoring_seconds(tail,yellow,targets,geometry,yaw_limit)\\n            if seconds <= remaining and (POINTS[\\\'yellow\\\'],-seconds,1)>best.rank:\\n                yellow.score = POINTS[\\\'yellow\\\']\\n                return select(yellow,\\\'yellow_fallback\\\')\\n    if best.targets:\\n        return select(rolling_route(tail,best),\\\'highest_ranked_scoring_batch\\\')\\n    return select(None,\\\'no_scoring_batch\\\')\\n\\ndef plan_view(tail, visited, remaining, geometry, cruise, yaw_limit, zone=None,\\n              left_surveyed=True, can_advance=True, *, require_upper_left=False, upper_pending=False,\\n              history=(), audit=None):\\n    """Continue towards a new mapped viewpoint while the camera gathers targets."""\\n    p = tail.p\\n    upper_marker = diamond_vertices(1)\\n    if not geometry.fully_outside(p, upper_marker, .025):\\n        if audit is not None:\\n            audit(dict(stage=\\\'view_search\\\',sector=zone,reason=\\\'inside_marker_clearance\\\',candidates=[]))\\n        return None\\n    candidates = []\\n    decisions = []\\n    # The upper sweep\\\'s intermediate guide gives the camera a view along the\\n    # row before approaching the upper diamond.\\n    # Additional left-side observation points approach the rows from the open side.\\n    for index, (x, y) in enumerate((*VIEWS, GUIDES[4][2], (.86,.55), (.65,.91), (.77,1.37))):\\n        distance = math.dist((p.x,p.y),(x,y))\\n        area = sweep_zone(x,y)\\n        rejection = None\\n        if (require_upper_left and area!=2) or (\\n                zone is not None and (not zone<=area<=zone+int(can_advance) or\\n                                      (not left_surveyed and area==3))):\\n            rejection = \\\'outside_observation_sector\\\'\\n        elif index in visited or index in GATE_SECTORS:\\n            rejection = \\\'visited_or_gate\\\'\\n        elif not .25 <= distance <= 1.20:\\n            rejection = \\\'view_distance\\\'\\n        if rejection is not None:\\n            if audit is not None:\\n                decisions.append(dict(view=index,purpose=\\\'observe\\\',sector=area,rejected=rejection))\\n            continue\\n        heading = math.atan2(y-p.y,x-p.x)\\n        turn = abs(wrap(heading-p.a))\\n        priority = int(zone is not None and area==zone)\\n        reserve=UPPER_YELLOW_RESERVE_S if upper_pending else LOWER_LEFT_RESERVE_S\\n        if zone==1 and can_advance and remaining<=reserve+4.:\\n            priority = int(area!=2)\\n        elif zone==2 and upper_pending:\\n            priority = int(area!=2 or index!=len(VIEWS))\\n        elif not left_surveyed and zone in (1,2):\\n            priority = int(area!=zone or x>1.2)\\n        candidates.append((priority,distance+.25*turn,index,x,y,heading,turn))\\n    horizon = .15+abs(tail.v)/.65\\n    can_stop = all(geometry.clear(advance(p,tail.v,tail.w,horizon*i/4),.012)\\n                   for i in range(1,5))\\n    options = []\\n    for priority, _, index, x, y, heading, turn in candidates:\\n        area = sweep_zone(x,y)\\n        for kind in (\\\'arc\\\', \\\'pivot\\\'):\\n            candidate = dict(view=index, purpose=\\\'observe\\\', connection=kind, sector=area)\\n            if kind == \\\'arc\\\':\\n                if turn > 1.05:\\n                    decisions.append(dict(candidate, rejected=\\\'arc_heading\\\'))\\n                    continue\\n                pivot = []\\n            else:\\n                if not can_stop or turn < .04 or (turn > 1.75 and area == zone):\\n                    decisions.append(dict(candidate, rejected=\\\'low_gain_pivot_or_no_stopping_room\\\'))\\n                    continue\\n                delta = wrap(heading-p.a)\\n                count = max(1,math.ceil(turn/.045))\\n                pivot = [Step(Pose(p.x,p.y,p.a+delta*i/count),0.,math.copysign(yaw_limit,delta))\\n                         for i in range(1,count+1)]\\n                if not all(geometry.clear(s.p,.012) and geometry.fully_outside(s.p,upper_marker,.025)\\n                           for s in pivot):\\n                    decisions.append(dict(candidate, rejected=\\\'pivot_clearance\\\'))\\n                    continue\\n            entry = pivot[-1].p if pivot else p\\n            path = hermite((p.x,p.y,entry.a,.34 if pivot else .36),(x,y,heading,.34),geometry,cruise)\\n            if (not path or not in_sweep_strip(path,zone,None if zone is None else zone+int(can_advance))\\n                    or any(not geometry.fully_outside(s.p,upper_marker,.025) for s in path)):\\n                decisions.append(dict(candidate, rejected=\\\'route_clearance_or_sector\\\'))\\n                continue\\n            if reverses_southwest(p,path,zone):\\n                decisions.append(dict(candidate, rejected=\\\'southwest_backtrack\\\'))\\n                continue\\n            timing = route_timing(p, (*pivot,*path), yaw_limit)\\n            candidate.update(timing)\\n            if timing[\\\'total_s\\\']+.15 > remaining:\\n                decisions.append(dict(candidate, rejected=\\\'time_budget\\\'))\\n                continue\\n            if history and retraces_view(p,path,history):\\n                decisions.append(dict(candidate, rejected=\\\'already_driven_corridor\\\'))\\n                continue\\n            # Account for the whole connection. Reward a useful next view without\\n            # letting its sector preference hide a long stationary turn.\\n            cost = timing[\\\'total_s\\\'] + .60*timing[\\\'pivot_s\\\'] + 1.5*priority\\n            candidate.update(cost=round(cost,3))\\n            options.append((cost,index,kind,[tail,*pivot,*path]))\\n            decisions.append(candidate)\\n    winner = min(options,key=lambda option:option[:3]) if options else None\\n    if audit is not None:\\n        for item in decisions:\\n            if \\\'rejected\\\' not in item:\\n                item[\\\'result\\\'] = (\\\'selected\\\' if winner and (item[\\\'view\\\'],item[\\\'connection\\\'])==winner[1:3]\\n                                  else \\\'higher_cost\\\')\\n        audit(dict(stage=\\\'view_search\\\',sector=zone,remaining_s=round(remaining,3),candidates=decisions))\\n    if winner is not None:\\n        _,index,_,path = winner\\n        return Route(path,(\\\'region_view\\\',index),set(),0.,tracked=True)\\ndef estimated_visible_cells(pose):\\n    """Conservative camera coverage hint, never evidence that a cell is clear."""\\n    from c05.rolling_batch import FIELD\\n    c,s = math.cos(pose.a),math.sin(pose.a)\\n    cx,cy,radius=FIELD["circle"]\\n    cells=set()\\n    for ix in range(math.floor(FIELD["width"]/.20+1e-6)):\\n        for iy in range(math.floor(FIELD["height"]/.20+1e-6)):\\n            x,y=.10+.20*ix,.10+.20*iy\\n            if (math.hypot(x-cx,y-cy)<=radius\\n                    or any(a <= x <= b and c0 <= y <= d\\n                           for a,c0,b,d in (gate["bounds"] for gate in FIELD["gates"]))):\\n                continue\\n            dx,dy=x-pose.x,y-pose.y\\n            forward,lateral=dx*c+dy*s,-dx*s+dy*c\\n            if .35<=forward and dx*dx+dy*dy<=1.20**2 and abs(lateral)<=.53*forward:\\n                cells.add((ix,iy))\\n    return cells\\n\\ndef explore_unvisited(tail, visited, remaining, geometry, cruise, yaw_limit, zone,\\n                      history, audit=None, coverage=frozenset()):\\n    """Pick a reachable observation point using actual travelled positions."""\\n    from c05.rolling_batch import (FIELD, Route, Step, Pose, advance, diamond_vertices,\\n                                  hermite, in_sweep_strip, retraces_view, route_seconds,\\n                                  sweep_zone, wrap)\\n    if zone is None or remaining <= 1. or not geometry.clear(tail.p,.012):\\n        return None\\n    upper = min(3,zone+1)\\n    start = tail.p\\n    marker = diamond_vertices(1)\\n    options = []\\n    for ix in range(1,18):\\n        for iy in range(1,10):\\n            x,y = .20*ix,.20*iy\\n            ident = 1000+ix*10+iy\\n            area = sweep_zone(x,y)\\n            distance = math.hypot(start.x-x,start.y-y)\\n            if ident in visited or area not in (zone,upper) or not .23 <= distance <= .90:\\n                continue\\n            if any(math.hypot(x-u,y-v) < .18 for u,v in history):\\n                continue\\n            if any(a <= x <= c and b <= y <= d for a,b,c,d in\\n                   (gate["bounds"] for gate in FIELD["gates"])):\\n                continue\\n            if zone == 1 and start.x <= 1.2 and area == 1 and x > start.x+.20:\\n                continue\\n            heading = math.atan2(y-start.y,x-start.x)\\n            turn = abs(wrap(heading-start.a))\\n            goal = Pose(x,y,heading)\\n            if turn > (2.10 if area != zone else 1.70) or not all(\\n                    geometry.clear(advance(goal,.15,0.,dt),.012) for dt in (0.,.4,.8,1.2)):\\n                continue\\n            duration = distance/cruise + turn/yaw_limit\\n            gain = len(estimated_visible_cells(goal)-coverage)\\n            # Uniform prior over unobserved cells. Time and heading change still matter.\\n            score = duration + (1.4 if area == zone else 0) - min(2.5, .22*gain)\\n            options.append((score,ident,x,y,heading,turn,gain))\\n    for _,ident,x,y,heading,turn,gain in sorted(options)[:8]:\\n        for pivot_first in (False,True):\\n            if pivot_first and (abs(tail.v)>.005 or abs(tail.w)>.04 or turn<.04):\\n                continue\\n            pivot = []\\n            if pivot_first:\\n                delta = wrap(heading-start.a)\\n                steps = math.ceil(turn/.04)\\n                pivot = [Step(Pose(start.x,start.y,start.a+delta*i/steps),0.,math.copysign(yaw_limit,delta))\\n                         for i in range(1,steps+1)]\\n            entry = pivot[-1].p if pivot else start\\n            curve = hermite((start.x,start.y,entry.a,.36),(x,y,heading,.34),geometry,cruise)\\n            if not curve:\\n                continue\\n            path = [*pivot,*curve]\\n            if (not in_sweep_strip(path,zone,upper)\\n                    or any(not geometry.clear(step.p,.012)\\n                           or not geometry.fully_outside(step.p,marker,.025)\\n                           or geometry.perimeter_command(step.p,step.v,step.w)==(0.,0.)\\n                           for step in path if step.v or step.w)\\n                    or not observation_clear(path,geometry,zone)\\n                    or retraces_view(start,path,history)\\n                    or route_seconds(start,path,yaw_limit)+.5 > remaining):\\n                continue\\n            if audit:\\n                audit(dict(stage="unvisited_view",from_sector=zone,to_sector=sweep_zone(x,y),\\n                           waypoint=[round(x,2),round(y,2)],kind="pivot" if pivot_first else "arc",\\n                           estimated_new_view_cells=gain))\\n            return Route([tail,*path],("region_view",ident),set(),0.,tracked=True)\\n    return None\\n\\ndef _regular_plan_view(tail, visited, remaining, geometry, cruise, yaw_limit, zone=None,\\n              left_surveyed=True, can_advance=True, *, require_upper_left=False, upper_pending=False,\\n              history=(), audit=None):\\n    """Continue towards a new mapped viewpoint while the camera gathers targets."""\\n    p = tail.p\\n    upper_marker = diamond_vertices(1)\\n    if not geometry.fully_outside(p, upper_marker, .025):\\n        if audit is not None:\\n            audit(dict(stage=\\\'view_search\\\',sector=zone,reason=\\\'inside_marker_clearance\\\',candidates=[]))\\n        return None\\n    candidates = []\\n    decisions = []\\n    # The upper sweep\\\'s intermediate guide gives the camera a view along the\\n    # row before approaching the upper diamond.\\n    # Additional left-side observation points approach the rows from the open side.\\n    for index, (x, y) in enumerate((*VIEWS, GUIDES[4][2], (.86,.55), (.65,.91), (.77,1.37))):\\n        distance = math.dist((p.x,p.y),(x,y))\\n        area = sweep_zone(x,y)\\n        rejection = None\\n        if (require_upper_left and area!=2) or (\\n                zone is not None and (not zone<=area<=zone+int(can_advance) or\\n                                      (not left_surveyed and area==3))):\\n            rejection = \\\'outside_observation_sector\\\'\\n        elif index in visited or index in GATE_SECTORS:\\n            rejection = \\\'visited_or_gate\\\'\\n        elif not .25 <= distance <= 1.20:\\n            rejection = \\\'view_distance\\\'\\n        if rejection is not None:\\n            if audit is not None:\\n                decisions.append(dict(view=index,purpose=\\\'observe\\\',sector=area,rejected=rejection))\\n            continue\\n        heading = math.atan2(y-p.y,x-p.x)\\n        turn = abs(wrap(heading-p.a))\\n        priority = int(zone is not None and area==zone)\\n        reserve=UPPER_YELLOW_RESERVE_S if upper_pending else LOWER_LEFT_RESERVE_S\\n        if zone==1 and can_advance and remaining<=reserve+4.:\\n            priority = int(area!=2)\\n        elif zone==2 and upper_pending:\\n            priority = int(area!=2 or index!=len(VIEWS))\\n        elif not left_surveyed and zone in (1,2):\\n            priority = int(area!=zone or x>1.2)\\n        candidates.append((priority,distance+.25*turn,index,x,y,heading,turn))\\n    horizon = .15+abs(tail.v)/.65\\n    can_stop = all(geometry.clear(advance(p,tail.v,tail.w,horizon*i/4),.012)\\n                   for i in range(1,5))\\n    options = []\\n    for priority, _, index, x, y, heading, turn in candidates:\\n        area = sweep_zone(x,y)\\n        for kind in (\\\'arc\\\', \\\'pivot\\\'):\\n            candidate = dict(view=index, purpose=\\\'observe\\\', connection=kind, sector=area)\\n            if kind == \\\'arc\\\':\\n                if turn > 1.05:\\n                    decisions.append(dict(candidate, rejected=\\\'arc_heading\\\'))\\n                    continue\\n                pivot = []\\n            else:\\n                if not can_stop or turn < .04 or (turn > 1.75 and area == zone):\\n                    decisions.append(dict(candidate, rejected=\\\'low_gain_pivot_or_no_stopping_room\\\'))\\n                    continue\\n                delta = wrap(heading-p.a)\\n                count = max(1,math.ceil(turn/.045))\\n                pivot = [Step(Pose(p.x,p.y,p.a+delta*i/count),0.,math.copysign(yaw_limit,delta))\\n                         for i in range(1,count+1)]\\n                if not all(geometry.clear(s.p,.012) and geometry.fully_outside(s.p,upper_marker,.025)\\n                           for s in pivot):\\n                    decisions.append(dict(candidate, rejected=\\\'pivot_clearance\\\'))\\n                    continue\\n            entry = pivot[-1].p if pivot else p\\n            path = hermite((p.x,p.y,entry.a,.34 if pivot else .36),(x,y,heading,.34),geometry,cruise)\\n            if (not path or not in_sweep_strip(path,zone,None if zone is None else zone+int(can_advance))\\n                    or any(not geometry.fully_outside(s.p,upper_marker,.025) for s in path)):\\n                decisions.append(dict(candidate, rejected=\\\'route_clearance_or_sector\\\'))\\n                continue\\n            if not observation_clear((*pivot,*path),geometry,zone):\\n                decisions.append(dict(candidate,rejected=\\\'upper_left_steering_clearance\\\'))\\n                continue\\n            timing = route_timing(p, (*pivot,*path), yaw_limit)\\n            candidate.update(timing)\\n            if timing[\\\'total_s\\\']+.15 > remaining:\\n                decisions.append(dict(candidate, rejected=\\\'time_budget\\\'))\\n                continue\\n            if history and retraces_view(p,path,history):\\n                decisions.append(dict(candidate, rejected=\\\'already_driven_corridor\\\'))\\n                continue\\n            # Account for the whole connection. Reward a useful next view without\\n            # letting its sector preference hide a long stationary turn.\\n            cost = timing[\\\'total_s\\\'] + .60*timing[\\\'pivot_s\\\'] + 1.5*priority\\n            candidate.update(cost=round(cost,3))\\n            options.append((cost,index,kind,[tail,*pivot,*path]))\\n            decisions.append(candidate)\\n    winner = min(options,key=lambda option:option[:3]) if options else None\\n    if audit is not None:\\n        for item in decisions:\\n            if \\\'rejected\\\' not in item:\\n                item[\\\'result\\\'] = (\\\'selected\\\' if winner and (item[\\\'view\\\'],item[\\\'connection\\\'])==winner[1:3]\\n                                  else \\\'higher_cost\\\')\\n        audit(dict(stage=\\\'view_search\\\',sector=zone,remaining_s=round(remaining,3),candidates=decisions))\\n    if winner is not None:\\n        _,index,_,path = winner\\n        return Route(path,(\\\'region_view\\\',index),set(),0.,tracked=True)\\n\\ndef plan_view(tail, visited, remaining, geometry, cruise, yaw_limit, zone=None,\\n              left_surveyed=True, can_advance=True, *, require_upper_left=False, upper_pending=False,\\n              history=(), audit=None, coverage=frozenset()):\\n    found = _regular_plan_view(tail,visited,remaining,geometry,cruise,yaw_limit,zone,left_surveyed,\\n                              can_advance,require_upper_left=require_upper_left,upper_pending=upper_pending,\\n                              history=history,audit=audit)\\n    if require_upper_left:\\n        return found\\n    if found is not None and not coverage:\\n        goal = found.steps[-1].p\\n        if (all(math.hypot(goal.x-x,goal.y-y) >= .18 for x,y in history)\\n                and all(geometry.clear(advance(goal,.15,0.,dt),.012) for dt in (.4,.8,1.2))):\\n            return found\\n    explored = explore_unvisited(tail,visited,remaining,geometry,cruise,yaw_limit,zone,history,audit,coverage)\\n    return explored if explored is not None else found\\n\\ndef update(self, route, index, pose, targets, passed, now, remaining):\\n        tail = route.steps[-1]\\n        self.observe_zone(pose)\\n        zone = self.planning_zone(tail.p)\\n        can_advance=self.can_advance(zone)\\n        distance = math.dist((pose.x, pose.y), (tail.p.x, tail.p.y))\\n        # Count remaining path length so a nearby parallel leg cannot trigger early.\\n        points = route.steps[index:]\\n        length = sum(math.dist((a.p.x, a.p.y), (b.p.x, b.p.y))\\n                     for a, b in zip(points, points[1:]))\\n        excluded=passed | route.contacts\\n        upper_pending=upper_yellow_pending(targets,excluded)\\n        if length > (1.30 if zone==2 and upper_pending else 1.0):\\n            return None\\n        surveyed_at_exit=self.left_surveyed or (\\n            zone==2 and 1 in self.left_seen and tail.p.x<=1.2 and sweep_zone(tail.p.x,tail.p.y)==2\\n        )\\n        available = ordered_targets(latest_targets(targets,excluded,now),\\n                                    zone,surveyed_at_exit,can_advance)\\n        upper_ids={i for i,b in available.items() if b.fixed and b.zone==1}\\n        budget = remaining-length/self.cruise\\n        if self.candidate is not None and (now-self.candidate_time>8. or\\n                self.candidate_seconds>budget or any(\\n                    target not in available or math.dist(\\n                        (available[target].x,available[target].y),self.candidate_positions[target])>.035\\n                    for target in self.candidate.contacts)):\\n            self.candidate = None\\n        if self.future is not None and self.future.done():\\n            result = self.future.result()\\n            self.future = None\\n            if (result is not None and now-self.requested <= 8. and all(\\n                    target in available and math.dist(\\n                        (available[target].x,available[target].y),self.snapshots[target])<=.035\\n                    for target in result.contacts)):\\n                seconds = scoring_seconds(tail,result,available,self.geometry,self.yaw_limit)\\n                preferred=(bool(result.contacts & upper_ids),result.score,-seconds)\\n                current=(bool(self.candidate.contacts & upper_ids),self.candidate.score,-self.candidate_seconds\\n                         ) if self.candidate is not None else None\\n                if seconds <= budget and (current is None or preferred >= current):\\n                    self.candidate = result\\n                    self.candidate_positions = self.snapshots\\n                    self.candidate_time = self.requested\\n                    self.candidate_seconds = seconds\\n        candidate = self.candidate\\n        new_view = any(key not in self.snapshots or math.dist((b.x,b.y),self.snapshots[key])>.018\\n                       for key,b in available.items())\\n        view_scope = (zone,surveyed_at_exit,can_advance,upper_pending)\\n        if self.view_scope != view_scope and length <= .65:\\n            if self.view_future is not None:\\n                self.view_future.cancel()\\n            self.view_scope = view_scope\\n            visited = self.visited_views\\n            if self.active_view is not None:\\n                visited = visited | {self.active_view[0]}\\n            self.view = None\\n            self.view_future = self.worker.submit(\\n                plan_view,tail,frozenset(visited),remaining-length/self.cruise,\\n                self.geometry,self.cruise,self.yaw_limit,zone,surveyed_at_exit,can_advance,\\n                upper_pending=upper_pending,history=tuple(self.history),audit=self.audit,\\n                coverage=frozenset(getattr(self,\\\'camera_coverage\\\',())))\\n        if self.view_future is not None and self.view_future.done():\\n            self.view = self.view_future.result()\\n            self.view_future = None\\n        if length <= .035 and distance <= .026 and abs(wrap(pose.a-tail.p.a)) <= .16:\\n            if candidate is not None and candidate.contacts & upper_ids and not self.left_surveyed:\\n                candidate=None\\n            chosen = candidate or self.view\\n            if chosen is not None:\\n                if not chosen.contacts and retraces_view(tail.p, chosen.steps, self.history):\\n                    if self.audit is not None:\\n                        self.audit(dict(stage=\\\'handoff_rejected\\\',reason=\\\'already_driven_corridor\\\',route=chosen.key))\\n                    self.view = None\\n                    return None\\n                self.accept(chosen)\\n                self.clear()\\n                return chosen\\n        if (available and self.future is None and now-self.requested >= .30\\n                and (candidate is None or new_view)):\\n            self.requested = now\\n            self.snapshots = {key: (b.x, b.y) for key, b in available.items()}\\n            self.future = self.worker.submit(plan_batch, tail, deepcopy(available),\\n                                             remaining-length/self.cruise, self.geometry,\\n                                             self.cruise, self.yaw_limit, self.probes,zone,surveyed_at_exit,\\n                                             upper_pending, audit=self.audit, history=tuple(self.history))\\n        return None\\nRollingBatch.update = update\\n\\ndef return_direction(pose, steps, history, zone):\\n    """Compare the planned suffix with recent odometry, not planned progress."""\\n    behind = next(((x,y) for x,y in reversed(history)\\n                   if math.hypot(pose.x-x,pose.y-y)>=.23),None)\\n    if behind is None or not steps:\\n        return None\\n    dx,dy = pose.x-behind[0],pose.y-behind[1]\\n    norm=math.hypot(dx,dy)\\n    ux,uy=dx/norm,dy/norm\\n    if zone==1 and pose.x<=1.20 and dx<-.10 and reverses_southwest(pose,steps,zone):\\n        return -1.,0.\\n    if retraces_view(pose,steps,history) and any(\\n            (s.p.x-pose.x)*ux+(s.p.y-pose.y)*uy<-.22 for s in steps):\\n        return ux,uy\\n    return None\\n\\ndef diversion_route(anchor, visited, remaining, geometry, cruise, yaw_limit, zone,\\n                    surveyed, can_advance, upper_pending, history, coverage):\\n    if not geometry.clear(anchor.p,.012):\\n        return None\\n    route=plan_view(anchor,visited,remaining,geometry,cruise,yaw_limit,zone,\\n                    surveyed,can_advance,upper_pending=upper_pending,history=history,\\n                    coverage=coverage)\\n    if route is None:\\n        return None\\n    end=route.steps[-1].p\\n    if (any(math.hypot(end.x-x,end.y-y)<.18 for x,y in history)\\n            or return_direction(anchor.p,route.steps,history,zone)\\n            or retraces_view(anchor.p,route.steps[1:],history)):\\n        return None\\n    if follower_time(anchor,route,geometry,cruise,yaw_limit,remaining) is None:\\n        return None\\n    return route\\n\\nclass EarlyExplorer:\\n    """Prepare one checked branch while the original route is still forward."""\\n\\n    def __init__(self, worker):\\n        self.worker=worker\\n        self.source=None\\n        self.direction=None\\n        self.future=None\\n        self.anchor=None\\n        self.result=None\\n        self.requested=-math.inf\\n\\n    def abandon(self):\\n        if self.future is not None:\\n            self.future.cancel()\\n        self.source=self.direction=self.future=self.anchor=self.result=None\\n        self.requested=-math.inf\\n\\n    def update(self, rolling, route, index, pose, v, w, now, remaining, upper_pending):\\n        if self.source is not route:\\n            self.abandon()\\n            self.source=route\\n        if not route.contacts or route.precision:\\n            return None,False\\n        # A reviewed marker passage is kept intact through the marked segment.\\n        suffix=route.steps[index:]\\n        if any(s.marker_zone is not None for s in suffix):\\n            return None,False\\n        zone=rolling.planning_zone(pose)\\n        history=tuple(rolling.history)\\n        if self.direction is None:\\n            self.direction=return_direction(pose,suffix,history,zone)\\n            if self.direction is None:\\n                return None,False\\n            if rolling.audit is not None:\\n                rolling.audit(dict(stage=\\\'early_exploration\\\',reason=\\\'planned_return_over_driven_progress\\\',\\n                                   pose=[pose.x,pose.y,pose.a],sector=zone))\\n        if self.future is not None and self.future.done():\\n            self.result=self.future.result()\\n            self.future=None\\n        if self.result is not None:\\n            p=self.anchor.p\\n            if (now-self.requested<=.85 and math.hypot(pose.x-p.x,pose.y-p.y)<=.045\\n                    and abs(wrap(pose.a-p.a))<=.18 and abs(v-self.anchor.v)<=.09\\n                    and abs(w-self.anchor.w)<=.30 and rolling.geometry.clear(pose,.012)\\n                    and route_seconds(pose,self.result.steps[1:],rolling.yaw_limit)<=remaining):\\n                result=self.result\\n                self.abandon()\\n                return result,False\\n            if now-self.requested>.50:\\n                self.result=None\\n        if self.future is None and self.result is None and now-self.requested>=.22:\\n            self.requested=now\\n            self.anchor=Step(advance(pose,v,w,.24),v,w)\\n            self.future=self.worker.submit(\\n                diversion_route,self.anchor,frozenset(rolling.visited_views),remaining-.24,\\n                rolling.geometry,rolling.cruise,rolling.yaw_limit,zone,\\n                rolling.left_surveyed,rolling.can_advance(zone),upper_pending,history,\\n                frozenset(getattr(rolling,\\\'camera_coverage\\\',())))\\n        # Until the new connection is ready, allow the still-forward tangent.\\n        # At the turn boundary hand off to stationary replanning if necessary.\\n        ux,uy=self.direction\\n        return None,math.cos(pose.a)*ux+math.sin(pose.a)*uy<.15\\n\', \'<V3 left sweep>\', \'exec\'), vars(c05_edge_experiment))\nfor old, new in ((\'                    result,_=opening_planner.choose(s,visible,min(rem,45.),\\n                                                    audit=record_decision if rolling is not None else None)\', "                    lower=next((b for b in visible if b.fixed and b.zone==0 and b.color==\'yellow\'),None)\\n                    # Give rolling search a fresh decision at the lower marker\'s exit.\\n                    prefix=visible if lower is None else [\\n                        b for b in visible if b.id==lower.id or b.x>=lower.x+.10]\\n                    audit=record_decision if rolling is not None else None\\n                    result,_=opening_planner.choose(s,prefix,min(rem,45.),audit=audit)\\n                    if prefix is not visible and lower.id not in result.contacts:\\n                        result,_=opening_planner.choose(s,visible,min(rem,45.),audit=audit)"), (\'                            if not result.contacts or not in_sweep_strip(result.steps,sweep,sweep+int(can_advance)):\', \'                            from .rolling_batch import upper_sweep_reverses\\n                            backwards=upper_sweep_reverses(s.p,result.steps,sweep,upper_pending)\\n                            if (not result.contacts or backwards\\n                                    or not in_sweep_strip(result.steps,sweep,sweep+int(can_advance))):\'), (\'    worker = ThreadPoolExecutor(max_workers=1)\', \'    worker = ThreadPoolExecutor(max_workers=1)\\n    from .rolling_batch import EarlyExplorer, upper_yellow_pending as diversion_upper_pending\\n    diversion_worker = ThreadPoolExecutor(max_workers=1)\\n    early_explorer = EarlyExplorer(diversion_worker)\'), (\'        if rolling_active:\\n            next_batch = (rolling.update(route,idx,pose,world.targets(),pass_memory.passed,now,remaining)\\n                          if locked_zone is None else None)\', "        if rolling_active:\\n            next_batch=None\\n            if locked_zone is None:\\n                targets=world.targets()\\n                next_batch,hold = early_explorer.update(\\n                    rolling,route,idx,pose,v,w,now,remaining,\\n                    diversion_upper_pending(targets,pass_memory.passed))\\n                if next_batch is not None:\\n                    rolling.clear()\\n                    rolling.accept(next_batch)\\n                    record_decision(dict(stage=\'early_exploration\',reason=\'handoff_to_new_view\',\\n                                         waypoint=[next_batch.steps[-1].p.x,next_batch.steps[-1].p.y]))\\n                elif hold:\\n                    early_explorer.abandon()\\n                    rolling.clear()\\n                    route=None;idx=0;v=w=0.;rolling_active=False;last_plan=-10.\\n                    pass_memory.set_route(None,())\\n                    prefer_unvisited=True\\n                    reason=\'waiting_for_route\'\\n                    emit(0.,0.);return\\n            else:\\n                early_explorer.abandon()\\n            if next_batch is None and early_explorer.direction is None and locked_zone is None:\\n                next_batch=rolling.update(route,idx,pose,world.targets(),pass_memory.passed,now,remaining)"), (\'        worker.shutdown(wait=True,cancel_futures=True);n.destroy_node()\', \'        early_explorer.abandon()\\n        diversion_worker.shutdown(wait=True,cancel_futures=True)\\n        worker.shutdown(wait=True,cancel_futures=True);n.destroy_node()\')):\n    if source.count(old) != 1:\n        raise SystemExit(\'Left sweep anchor changed: \'+old[:60])\n    source = source.replace(old,new,1)\n' + motion_entry, 1)

diamond_bootstrap = "import base64, gzip\nfrom hashlib import sha256\nfrom pathlib import Path\npath = Path('diamond_watch.py').resolve()\nif sha256(path.read_bytes()).hexdigest() != 'ca8198e31303050ad3a4f383f5289f871d3db10a7d4de60183100c6834bdaeb9':\n    raise SystemExit('V3 diamond watcher changed before startup.')\nif sha256(Path('c05/ros_input.py').read_bytes()).hexdigest() != '909a897301c8b3de892e37ad80e2f4467aa995194b0690a7eb4028b5cdc1e6f9':\n    raise SystemExit('V3 ROS decoder changed before startup.')\nsource = gzip.decompress(base64.b64decode('@EMBED(overlays/diamond_watch.py)@'))\nexec(compile(source, str(path), 'exec'), {'__file__': str(path), '__name__': '__main__'})\n"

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
