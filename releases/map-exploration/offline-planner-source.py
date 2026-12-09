"""Offline test of a new observation leg and the left-gate braking forecast."""
import ast
import json
import math

from check_candidate import HERE, PROJECT, rolling_batch
from check_central_line import NEW, OLD
from c05 import live

RUN = HERE.parent/"C05-Recordings"/"YOLO"/"20261209-215604-846-9628"
OLD_FORECAST = "if all(self.perimeter_clear(p,.025) and"
NEW_FORECAST = "if all(self.perimeter_clear(p,.025) and self.clear(p,.012) and"


def estimated_visible_cells(pose):
    """Conservative camera coverage hint, never evidence that a cell is clear."""
    from c05.rolling_batch import FIELD
    c,s = math.cos(pose.a),math.sin(pose.a)
    cx,cy,radius=FIELD["circle"]
    cells=set()
    for ix in range(math.floor(FIELD["width"]/.20+1e-6)):
        for iy in range(math.floor(FIELD["height"]/.20+1e-6)):
            x,y=.10+.20*ix,.10+.20*iy
            if (math.hypot(x-cx,y-cy)<=radius
                    or any(a <= x <= b and c0 <= y <= d
                           for a,c0,b,d in (gate["bounds"] for gate in FIELD["gates"]))):
                continue
            dx,dy=x-pose.x,y-pose.y
            forward,lateral=dx*c+dy*s,-dx*s+dy*c
            if .35<=forward and dx*dx+dy*dy<=1.20**2 and abs(lateral)<=.53*forward:
                cells.add((ix,iy))
    return cells


def explore_unvisited(tail, visited, remaining, geometry, cruise, yaw_limit, zone,
                      history, audit=None, coverage=frozenset()):
    """Pick a reachable observation point using actual travelled positions."""
    from c05.rolling_batch import (FIELD, Route, Step, Pose, advance, diamond_vertices,
                                  hermite, in_sweep_strip, retraces_view, route_seconds,
                                  sweep_zone, wrap)
    if zone is None or remaining <= 1. or not geometry.clear(tail.p,.012):
        return None
    upper = min(3,zone+1)
    start = tail.p
    marker = diamond_vertices(1)
    options = []
    for ix in range(1,18):
        for iy in range(1,10):
            x,y = .20*ix,.20*iy
            ident = 1000+ix*10+iy
            area = sweep_zone(x,y)
            distance = math.hypot(start.x-x,start.y-y)
            if ident in visited or area not in (zone,upper) or not .23 <= distance <= .90:
                continue
            if any(math.hypot(x-u,y-v) < .18 for u,v in history):
                continue
            if any(a <= x <= c and b <= y <= d for a,b,c,d in
                   (gate["bounds"] for gate in FIELD["gates"])):
                continue
            if zone == 1 and start.x <= 1.2 and area == 1 and x > start.x+.20:
                continue
            heading = math.atan2(y-start.y,x-start.x)
            turn = abs(wrap(heading-start.a))
            goal = Pose(x,y,heading)
            if turn > (2.10 if area != zone else 1.70) or not all(
                    geometry.clear(advance(goal,.15,0.,dt),.012) for dt in (0.,.4,.8,1.2)):
                continue
            duration = distance/cruise + turn/yaw_limit
            gain = len(estimated_visible_cells(goal)-coverage)
            # Uniform prior over unobserved cells. Time and heading change still matter.
            score = duration + (1.4 if area == zone else 0) - min(2.5, .22*gain)
            options.append((score,ident,x,y,heading,turn,gain))
    for _,ident,x,y,heading,turn,gain in sorted(options)[:8]:
        for pivot_first in (False,True):
            if pivot_first and (abs(tail.v)>.005 or abs(tail.w)>.04 or turn<.04):
                continue
            pivot = []
            if pivot_first:
                delta = wrap(heading-start.a)
                steps = math.ceil(turn/.04)
                pivot = [Step(Pose(start.x,start.y,start.a+delta*i/steps),0.,math.copysign(yaw_limit,delta))
                         for i in range(1,steps+1)]
            entry = pivot[-1].p if pivot else start
            curve = hermite((start.x,start.y,entry.a,.36),(x,y,heading,.34),geometry,cruise)
            if not curve:
                continue
            path = [*pivot,*curve]
            if (not in_sweep_strip(path,zone,upper)
                    or any(not geometry.clear(step.p,.012)
                           or not geometry.fully_outside(step.p,marker,.025)
                           or geometry.perimeter_command(step.p,step.v,step.w)==(0.,0.)
                           for step in path if step.v or step.w)
                    or retraces_view(start,path,history)
                    or route_seconds(start,path,yaw_limit)+.5 > remaining):
                continue
            if audit:
                audit(dict(stage="unvisited_view",from_sector=zone,to_sector=sweep_zone(x,y),
                           waypoint=[round(x,2),round(y,2)],kind="pivot" if pivot_first else "arc",
                           estimated_new_view_cells=gain))
            return Route([tail,*path],("region_view",ident),set(),0.,tracked=True)
    return None


def patch_view(source):
    tree=ast.parse(source)
    node=next(n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name=="plan_view")
    fn=ast.get_source_segment(source,node)
    head='def plan_view('
    fallback="""def plan_view(tail, visited, remaining, geometry, cruise, yaw_limit, zone=None,
              left_surveyed=True, can_advance=True, *, require_upper_left=False, upper_pending=False,
              history=(), audit=None, coverage=frozenset()):
    found = _regular_plan_view(tail,visited,remaining,geometry,cruise,yaw_limit,zone,left_surveyed,
                              can_advance,require_upper_left=require_upper_left,upper_pending=upper_pending,
                              history=history,audit=audit)
    if require_upper_left:
        return found
    if found is not None and not coverage:
        goal = found.steps[-1].p
        if (all(math.hypot(goal.x-x,goal.y-y) >= .18 for x,y in history)
                and all(geometry.clear(advance(goal,.15,0.,dt),.012) for dt in (.4,.8,1.2))):
            return found
    explored = explore_unvisited(tail,visited,remaining,geometry,cruise,yaw_limit,zone,history,audit,coverage)
    return explored if explored is not None else found
"""
    return fn.replace(head,'def _regular_plan_view(',1)+"\n\n"+fallback


def patch_rolling_update(source):
    tree=ast.parse(source)
    controller=next(n for n in tree.body if isinstance(n,ast.ClassDef) and n.name=="RollingBatch")
    fn=ast.get_source_segment(source,next(n for n in controller.body
                                           if isinstance(n,ast.FunctionDef) and n.name=="update"))
    from textwrap import dedent
    fn=dedent(fn)
    old="upper_pending=upper_pending,history=tuple(self.history),audit=self.audit)"
    if fn.count(old) != 1:
        raise ValueError("Rolling observation handoff changed")
    fn=fn.replace(old,"upper_pending=upper_pending,history=tuple(self.history),audit=self.audit,\n"
                          "                coverage=frozenset(getattr(self,'camera_coverage',())))",1)
    return fn+"\nRollingBatch.update = update\n"


def live_patches():
    return (
        (OLD_FORECAST,NEW_FORECAST),
        ("        if survey is None or route is not None:\n            world.observe(",
         """        if rolling is not None:
            from .rolling_batch import estimated_visible_cells
            if not hasattr(rolling,'camera_coverage'):
                rolling.camera_coverage = set()
            rolling.camera_coverage.update(estimated_visible_cells(camera_pose))
        if survey is None or route is not None:
            world.observe("""),
        ("    reason='waiting_for_start';", "    prefer_unvisited=False\n    reason='waiting_for_start';"),
        ("        nonlocal locked_zone,released_zone,reason,done\n",
         "        nonlocal locked_zone,released_zone,reason,done\n"
         "        nonlocal route,idx,rolling_active,last_plan,pending,prefer_unvisited\n"),
        ("                if survey is not None:\n                    done=True\n        msg=typ()",
         """                if survey is not None:
                    done=True
                elif route is not None and rolling is not None and locked_zone is None and g.clear(pose):
                    # Replan from the current safe pose rather than retrying the blocked leg.
                    route=None;idx=0;rolling_active=False;last_plan=-10.
                    if pending is not None:
                        pending.cancel()
                        pending=None
                    rolling.clear()
                    pass_memory.set_route(None,())
                    prefer_unvisited=True
        msg=typ()"""),
        ("        nonlocal rolling_active\n        now=time.monotonic(); elapsed",
         "        nonlocal rolling_active,prefer_unvisited\n        now=time.monotonic(); elapsed"),
        ("                route=new;idx=0;route_birth=now if yellow_chain or stationary_result else request_time",
         "                route=new;idx=0;route_birth=now if yellow_chain or stationary_result else request_time\n"
         "                prefer_unvisited=False"),
        ("            def compute(s,bs,rem,stamp,observed_at,passed,sweep,visited,surveyed,can_advance):",
         "            def compute(s,bs,rem,stamp,observed_at,passed,sweep,visited,surveyed,can_advance,\n"
         "                        prefer_unvisited=prefer_unvisited,\n"
         "                        coverage=frozenset(getattr(rolling,'camera_coverage',()))):"),
        ("surveyed,can_advance,upper_pending=upper_pending,history=history,\n"
         "                                             audit=record_decision)",
         "surveyed,can_advance,upper_pending=upper_pending,history=history,\n"
         "                                             audit=record_decision,coverage=coverage)"),
        ("                else:\n                    planner.visit_pose(s.p,stamp)",
         """                elif prefer_unvisited and sweep is not None:
                    from .rolling_batch import explore_unvisited
                    from .planner import Route
                    result=explore_unvisited(s,visited,rem,g,cruise,cfg['practice_turn_cap_rps'],
                                             sweep,history,record_decision,coverage)
                    if result is None:
                        result=Route([],None,set(),0,tracked=True)
                else:
                    planner.visit_pose(s.p,stamp)"""),
    )


def make_geometry():
    source=(PROJECT/"c05"/"live.py").read_text(encoding="utf-8")
    tree=ast.parse(source.replace(OLD,NEW,1).replace(OLD_FORECAST,NEW_FORECAST,1))
    cls=next(n for n in tree.body if isinstance(n,ast.ClassDef) and n.name=="FieldGeometry")
    scope=live.__dict__.copy()
    exec(compile(ast.Module(body=[cls],type_ignores=[]),"<gate forecast>","exec"),scope)
    return scope["FieldGeometry"]


def main():
    rows=[json.loads(line)["data"] for line in (RUN/"dashboard.jsonl").read_text(encoding="utf-8-sig").splitlines()]
    states=[r.get("route") or {} for r in rows if r.get("phase")=="running"]
    stop=next(i for i,r in enumerate(states) if r.get("drive_state")=="pose_clearance")
    old_pose=live.Pose(*states[stop-1]["pose"])
    blocked=live.Pose(*states[stop]["pose"])
    g=make_geometry()(front=.11,rear=.13,body_half=.11,plate_half=.11,
                      allow_partial_perimeter=True,central_footprint=True)
    assert g.clear(old_pose) and not g.clear(blocked)
    representative = g.perimeter_command(old_pose,.10,-.38)
    assert representative[0]<.10
    # Test at the last sample before the narrow entrance, while the car still
    # has room to choose a different approach.
    wait_index=next(i for i,r in enumerate(states) if r.get("drive_state")=="waiting_for_route"
                    and r.get("sweep_zone")==1)
    safe_index=wait_index-1
    approach=live.Pose(*states[safe_index]["pose"])
    history=[tuple(r["pose"][:2]) for r in states[:safe_index] if r.get("pose")]
    # The dashboard stores sampled poses but not every accepted frame.
    # Use those poses as a proxy for the coverage before the test anchor.
    coverage=set().union(*(estimated_visible_cells(live.Pose(*r["pose"]))
                           for r in states[:safe_index] if r.get("pose")))
    assert coverage
    before_count=len(coverage)
    assert not estimated_visible_cells(live.Pose(1.8,1.0,0.)) == estimated_visible_cells(live.Pose(1.8,1.0,math.pi))
    audit=[]
    route=explore_unvisited(rolling_batch.Step(approach,0.,0.),set(),34.,g,.18,.38,1,history,
                            audit.append,frozenset(coverage))
    assert route is not None and not route.contacts
    endpoint=route.steps[-1].p
    assert all(math.hypot(endpoint.x-x,endpoint.y-y)>=.18 for x,y in history)
    coverage.update(estimated_visible_cells(endpoint))
    follow=explore_unvisited(rolling_batch.Step(endpoint,0.,0.),{route.key[1]},30.,g,.18,.38,1,
                             history+[(approach.x,approach.y)],audit.append,frozenset(coverage))
    assert follow is not None and follow.steps[-1].p.y>endpoint.y
    assert not explore_unvisited(rolling_batch.Step(blocked,0.,0.),set(),34.,g,.18,.38,1,history)
    stuck=live.Pose(*states[wait_index]["pose"])
    assert not explore_unvisited(rolling_batch.Step(stuck,0.,0.),set(),34.,g,.18,.38,1,history)
    assert not explore_unvisited(rolling_batch.Step(approach,0.,0.),set(),.5,g,.18,.38,1,history)
    result=dict(run=RUN.name,blocked_pose=states[stop]["pose"],last_clear_pose=states[stop-1]["pose"],
                early_route_from=states[safe_index]["pose"],goal_xy_m=[endpoint.x,endpoint.y],
                gate_approach_representative_command=[.10,-.38],
                gate_approach_forecast_output=representative,already_blocked_pose_does_not_move=True,
                narrow_entrance_had_no_clear_new_view_at_recorded_heading=True,
                next_goal_xy_m=[follow.steps[-1].p.x,follow.steps[-1].p.y],
                target_count=0,approximate_camera_cells_at_start=before_count,
                cell_width_m=.20,diagnostics=audit,hardware_tested=False)
    (HERE/"unvisited-exploration-replay.json").write_text(json.dumps(result,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(result,indent=2))


if __name__=="__main__":
    main()
