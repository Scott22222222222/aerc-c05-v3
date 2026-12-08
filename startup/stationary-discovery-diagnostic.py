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
if any(source.count(block) != 1 for block in (original, early_logger, save_and_exit)):
    raise SystemExit('V3 stationary graph, logger or result layout does not match.')
source = source.replace(early_logger, '        if not stationary_check:\n    ' + early_logger)
source = source.replace(original, diagnostic).replace(save_and_exit, show_route)

from c05 import health_panel

health_panel.PAGE = health_panel.PAGE.replace(
    "const phases={checking:",
    "const phases={stationary_complete:'靜止自檢通過，路線已存檔',"
    "stationary_locked:'IR 鎖停，保留本輪已存路線',checking:",
)
sys.argv[:] = [str(source_path), '--stationary-check']
exec(compile(source, str(source_path), 'exec'), {'__file__': str(source_path), '__name__': '__main__'})
