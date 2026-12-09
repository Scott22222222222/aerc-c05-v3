"""Forward-only batches planned from the active route's expected exit."""

from copy import deepcopy
from collections import Counter, deque
from dataclasses import dataclass
import math
from time import monotonic

from .curves import hermite
from .planner import Route, Step, follow, wheel_limit
from .sectors import GATE_SECTORS, GUIDES, VIEWS
from .world import FIELD, POINTS, Pose, World, advance, diamond_vertices, wrap
from .yellow_contact import approach as approach_fixed_yellow

LOWER_LEFT_RESERVE_S = 15.
UPPER_YELLOW_RESERVE_S = 18.
UPPER_YELLOW_SLACK_S = 2.
RIGHT_UPPER_RESERVE_S = 6.


def upper_yellow_pending(targets, excluded=frozenset()):
    # Reserve time for the marked location before it enters the camera view.
    # A yellow strike itself still requires an observed target in latest_targets.
    return any(b.id not in excluded and b.fixed and b.zone==1 and
               b.state=='standing' for b in targets)


def distinct_targets(targets):
    selected = []
    for bottle in sorted(targets, key=lambda b: (-b.seen, b.id)):
        if (bottle.color in ('red', 'blue') and any(
                b.color == bottle.color and math.dist((b.x,b.y),(bottle.x,bottle.y))<=.045
                for b in selected)):
            continue
        selected.append(bottle)
    return selected


def latest_targets(targets, passed, now):
    return {b.id: b for b in distinct_targets([
        b for b in targets if b.id not in passed and b.state == 'standing' and (
            (b.color in ('red','blue') and b.zone is None and b.seen >= 2 and
             0 <= now-b.last <= (8. if b.views>=3 and b.seen>=8 else 3.))
            or (b.fixed and b.color=='yellow' and b.zone==1 and b.seen>2)
        )
    ])}


def sweep_zone(x, y):
    left = x < FIELD['width']/2
    if y < FIELD['height']/2:
        return 1 if left else 0
    return 2 if left else 3


def target_zone(bottle):
    if bottle.fixed and bottle.color=='yellow':
        return 0 if bottle.zone==0 else 2
    return sweep_zone(bottle.x,bottle.y)


def ordered_targets(targets, zone, left_surveyed=True, can_advance=True):
    if zone is None:
        return targets
    upper_limit=zone+int(can_advance)
    if zone in (1,2) and any(b.color in ('red','blue') and target_zone(b)==zone for b in targets.values()):
        upper_limit=zone
    return {i:b for i,b in targets.items() if zone<=target_zone(b)<=upper_limit and
            (left_surveyed or not (target_zone(b)==3 or (b.fixed and b.zone==1)))}


def in_sweep_strip(steps, zone, last=None):
    if zone is None:
        return True
    limit = zone+1 if last is None else last
    for step in steps:
        x,y = step.p.x,step.p.y
        # A little room at a quadrant division lets a following arc blend through.
        possible = {sweep_zone(x+dx,y+dy) for dx in (-.035,.035) for dy in (-.035,.035)}
        if not any(zone<=value<=limit for value in possible):
            return False
    return True


def route_seconds(pose, path, yaw_limit):
    total = 0.
    for step in path:
        speed = step.v * min(1., yaw_limit/max(yaw_limit, abs(step.w)))
        distance = math.dist((pose.x,pose.y),(step.p.x,step.p.y))
        if speed>0.:
            total += distance/speed
        elif distance>1e-6:
            return float('inf')
        elif step.w:
            total += abs(wrap(step.p.a-pose.a))/min(yaw_limit,abs(step.w))
        pose = step.p
    return total


def route_timing(pose, path, yaw_limit):
    moving = pivot = 0.
    for step in path:
        seconds = route_seconds(pose, (step,), yaw_limit)
        if step.v:
            moving += seconds
        else:
            pivot += seconds
        pose = step.p
    return dict(moving_s=round(moving, 3), pivot_s=round(pivot, 3),
                total_s=round(moving + pivot, 3))


def retraces_view(pose, path, history):
    """Recognize a return through a previously driven corridor after leaving the anchor."""
    walked = overlap = 0.
    for step in path:
        point = step.p
        distance = math.hypot(point.x-pose.x, point.y-pose.y)
        walked += distance
        if walked > .22 and any(math.hypot(point.x-x, point.y-y) < .115 for x,y in history):
            overlap += distance
        pose = point
    return overlap >= .25 and overlap >= .45 * max(0., walked-.22)


def scoring_seconds(tail, route, targets, geometry, yaw_limit):
    if not any(step.marker_zone is not None for step in route.steps):
        return route_seconds(tail.p,route.steps,yaw_limit)
    # The upper-yellow exit remains in the route. Count the score at the
    # push, since the normal match timer may expire later in the exit.
    world = World()
    world.tracks = [deepcopy(targets[i]) for i in route.contacts]
    elapsed = 0.
    pose = tail.p
    for step in route.steps:
        elapsed += route_seconds(pose,(step,),yaw_limit)
        pose = step.p
        world.sweep(pose,elapsed,geometry)
        if all(b.state=='attempted' for b in world.tracks):
            return elapsed
    return float('inf')


def bottle_legs(pose, bottle, remaining, geometry, cruise, yaw_limit, *, wider_sweep=False):
    if bottle.fixed or math.dist((pose.x,pose.y),(bottle.x,bottle.y)) > 1.8:
        return
    bearing = math.atan2(bottle.y-pose.y, bottle.x-pose.x)
    turn = abs(wrap(bearing-pose.a))
    if turn > (2.40 if wider_sweep else 1.65):
        return
    shapes=((bend,.35,.33) for bend in (0., -.30, .30, -.60, .60))
    if wider_sweep and turn>.75:
        turn_side=math.copysign(1.,wrap(bearing-pose.a))
        shapes=(*shapes, *((turn_side*bend,u,v) for bend,u,v in
                           ((.58,.30,.52),(.85,.56,.46),(1.05,.56,.46),(.85,.30,.52))))
    for bend,u,v in shapes:
        heading = bearing+bend
        center = Pose(bottle.x,bottle.y,heading)
        x,y = center.xy(-geometry.front+.040,0.)
        path = hermite((pose.x,pose.y,pose.a,u),(x,y,heading,v),geometry,cruise)
        if not path or not any(geometry.touched(step.p,bottle.x,bottle.y) for step in path):
            continue
        seconds = route_seconds(pose,path,yaw_limit)
        if seconds <= remaining:
            yield seconds,path


def upper_yellow_leg(tail, targets, remaining, geometry, cruise, probes, *, exit_direction=None):
    if probes:
        bottle = next((b for b in targets.values() if b.fixed and b.zone==1),None)
        if bottle is not None and remaining>0.:
            distance=math.dist((tail.p.x,tail.p.y),(bottle.x,bottle.y))
            if distance <= min(1.8,cruise*remaining+geometry.front):
                return approach_fixed_yellow(tail,bottle,geometry,cruise,
                                             exit_marker=True,marker_probes=probes,exit_direction=exit_direction)
    return None


def plan_greedy(tail, targets, remaining, geometry, cruise, yaw_limit, probes=(), zone=None,
                left_surveyed=True, upper_pending=False):
    """Deployed selection retained as the offline A/B reference."""
    pose = tail.p
    steps = [tail]
    chosen = set()
    score = 0
    for _ in range(3):
        options = []
        for bottle in targets.values():
            if bottle.id in chosen:
                continue
            for seconds, path in bottle_legs(pose,bottle,remaining,geometry,cruise,yaw_limit):
                options.append((seconds/POINTS[bottle.color],seconds,bottle.id,path))
        if not options:
            break
        _,seconds,target,part = min(options,key=lambda row: row[:3])
        steps.extend(part)
        remaining -= seconds
        pose = part[-1].p
        chosen.add(target)
        score += POINTS[targets[target].color]
    if chosen:
        return Route(steps,('rolling_batch',tuple(sorted(chosen))),chosen,score,tracked=True)
    return upper_yellow_leg(tail,targets,remaining,geometry,cruise,probes)


@dataclass
class Branch:
    elapsed: float
    score: int
    targets: tuple
    legs: tuple
    tail: Step

    @property
    def rank(self):
        return self.score, -self.elapsed, len(self.targets)


def rolling_route(tail, branch):
    steps = [tail]
    for path in branch.legs:
        steps.extend(path)
    return Route(steps,('rolling_batch',branch.targets),set(branch.targets),branch.score,tracked=True)


def follower_time(tail, route, geometry, cruise, yaw_limit, budget):
    """Reject a geometric curve if the normal follower cannot finish it."""
    pose,v,w,index = tail.p,tail.v,tail.w,0
    dt = .05
    for tick in range(max(0,int(budget/dt)+1)):
        v,w,index=follow(pose,route,index,v,w,cruise,dt,geometry,rolling_handoff=True)
        if index>=len(route.steps):
            end=route.steps[-1].p
            if math.dist((pose.x,pose.y),(end.x,end.y))<=.026:
                return tick*dt
            break
        v,w=wheel_limit(v,w,geometry.wheel_cap_mps)
        scale=min(1.,yaw_limit/max(yaw_limit,abs(w)))
        v,w=geometry.perimeter_command(pose,v*scale,w*scale)
        if not (v or w):
            break
        pose=advance(pose,v,w,dt)
        if not geometry.clear(pose):
            break
    return None


def upper_sequence(tail, upper, finalists, targets, remaining, geometry, cruise, yaw_limit, probes):
    """Compare left contacts together with the entire checked yellow passage."""
    candidates = []
    started = monotonic()

    def consider(prefix, elapsed, exit_step, direction):
        slack = UPPER_YELLOW_SLACK_S if prefix is not None else 0.
        marker = upper_yellow_leg(exit_step,{upper.id:upper},remaining-elapsed-slack,geometry,cruise,probes,
                                  exit_direction=direction)
        if marker is None or not in_sweep_strip(marker.steps,2):
            return
        push_at=elapsed+scoring_seconds(exit_step,marker,targets,geometry,yaw_limit)
        exit_at=elapsed+route_seconds(exit_step.p,marker.steps,yaw_limit)
        if push_at+slack>remaining:
            return
        if prefix is None:
            marker.score=POINTS['yellow']
            route=marker
        else:
            order=(*prefix.key[1],upper.id)
            route=Route([*prefix.steps,*marker.steps],('rolling_batch',order),
                        set(order),prefix.score+POINTS['yellow'],tracked=True)
        right=sweep_zone(marker.steps[-1].p.x,marker.steps[-1].p.y)==3
        reserve=remaining-exit_at
        key=(1,route.score,-exit_at) if right and reserve>=RIGHT_UPPER_RESERVE_S else (0,-push_at,-exit_at)
        candidates.append((key,route))

    consider(None,0.,tail,1)
    # Try different left prefixes, including a shorter one if the highest
    # scoring group would leave no useful time after the yellow exit.
    def estimated_exit(branch):
        p = branch.tail.p
        heading = math.atan2(upper.y-p.y,upper.x-p.x)
        distance = math.dist((p.x,p.y),(upper.x,upper.y))
        turn = abs(wrap(heading-p.a))
        return branch.elapsed+distance/.12+.45/.10+.5*turn/yaw_limit

    ranked=sorted(finalists,key=lambda b:(estimated_exit(b)>remaining-RIGHT_UPPER_RESERVE_S,
                                         -b.score,estimated_exit(b)))
    shortlist=ranked[:1]
    if ranked:
        other=next((b for b in sorted(ranked,key=estimated_exit)
                    if b.targets!=ranked[0].targets),None)
        if other is None and len(ranked)>1:
            other=ranked[1]
        if other is not None:
            shortlist.append(other)
    for branch in shortlist:
        if monotonic()-started>4.0 or branch.elapsed>=remaining-4.:
            break
        reserved_score=max((key[1] for key,_ in candidates if key[0]==1),default=0)
        if branch.score+POINTS['yellow']<reserved_score:
            continue
        prefix=rolling_route(tail,branch)
        elapsed=follower_time(tail,prefix,geometry,cruise,yaw_limit,remaining)
        if elapsed is not None:
            consider(prefix,elapsed,branch.tail,1)
    if not candidates:
        consider(None,0.,tail,None)
    return max(candidates,key=lambda item:item[0])[1] if candidates else None


def plan_batch(tail, targets, remaining, geometry, cruise, yaw_limit, probes=(), zone=None,
               left_surveyed=True, upper_pending=False, *, audit=None, history=()):
    """Compare feasible forward sequences within the time left for this batch."""
    initial = Branch(0.,0,(),(),tail)
    best = initial
    targets=ordered_targets(targets,zone,left_surveyed)
    baseline = plan_greedy(tail,targets,remaining,geometry,cruise,yaw_limit) if zone is None else None
    if baseline is not None:
        best = Branch(route_seconds(tail.p,baseline.steps[1:],yaw_limit),baseline.score,
                      baseline.key[1],(baseline.steps[1:],),baseline.steps[-1])
    frontier = [initial]
    deadline = monotonic()+.45
    reserve=UPPER_YELLOW_RESERVE_S if upper_pending else LOWER_LEFT_RESERVE_S
    upper = next((b for b in targets.values() if b.fixed and b.zone==1),None)
    ordinary = [b for b in targets.values() if not b.fixed and
                (zone!=2 or upper is None or target_zone(b)==2)]
    budget=(remaining-reserve if zone==1 else remaining-8.
            if zone==2 and upper_pending and upper is None else remaining)
    finalists = {}
    rejected = Counter()

    def select(route, reason):
        if audit is not None:
            decision = dict(stage='batch_search', sector=zone, remaining_s=round(remaining,3),
                            available=sorted(targets), rejected=dict(rejected), reason=reason)
            if route is not None:
                decision.update(targets=sorted(route.contacts), points=route.score,
                                **route_timing(tail.p,route.steps,yaw_limit))
            audit(decision)
        return route

    def rank(branch):
        if zone!=1 or not branch.targets:
            return branch.rank
        end=branch.tail.p
        onward=math.atan2(1.04-end.y,.86-end.x)
        return branch.score,-(branch.elapsed+.7*abs(wrap(onward-end.a))/yaw_limit),len(branch.targets)

    for _ in range(min(5,len(ordinary))):
        candidates = {}
        for branch in frontier:
            for bottle in ordinary:
                if bottle.id in branch.targets:
                    continue
                first_zone = (target_zone(targets[branch.targets[-1]])
                              if zone is not None and branch.targets else zone)
                if first_zone is not None and target_zone(bottle)<first_zone:
                    rejected['reverse_sector'] += 1
                    continue
                legs = bottle_legs(branch.tail.p,bottle,budget-branch.elapsed,
                                   geometry,cruise,yaw_limit,wider_sweep=zone==1)
                found = False
                for seconds,path in legs:
                    found = True
                    if not in_sweep_strip(path,first_zone,target_zone(bottle)):
                        rejected['outside_sweep'] += 1
                        continue
                    proposal = Branch(branch.elapsed+seconds, branch.score+POINTS[bottle.color],
                                      (*branch.targets,bottle.id),(*branch.legs,path),path[-1])
                    if rank(proposal) > rank(best):
                        best = proposal
                    heading_bin = round(proposal.tail.p.a/.25)
                    key = (frozenset(proposal.targets),bottle.id,heading_bin)
                    previous = candidates.get(key)
                    if previous is None or proposal.elapsed < previous.elapsed:
                        candidates[key] = proposal
                if not found:
                    rejected['no_legal_leg_in_budget'] += 1
            if monotonic() >= deadline:
                break
        top = sorted(candidates.values(),key=rank,reverse=True)[:12]
        if zone==1 or (zone==2 and upper is not None):
            for branch in top:
                key = (branch.targets,round(branch.tail.p.a/.25))
                if key not in finalists or rank(branch)>rank(finalists[key]):
                    finalists[key]=branch
        if not candidates or monotonic() >= deadline:
            break
        frontier = top

    if zone==1 and finalists and hasattr(geometry,'perimeter_command'):
        fallback = None
        checked = set()
        ordered = sorted(finalists.values(),key=rank,reverse=True)
        # Compare distinct bottle counts as well as headings. A shorter group
        # can leave enough time to start a scoring pass in the upper-left.
        shortlist = ordered[:4]+[
            next(branch for branch in ordered if len(branch.targets)==count)
            for count in sorted({len(branch.targets) for branch in ordered},reverse=True)
        ]
        for branch in shortlist:
            signature=(branch.targets,round(branch.tail.p.a/.25))
            if signature in checked:
                continue
            checked.add(signature)
            route = rolling_route(tail,branch)
            seconds=follower_time(tail,route,geometry,cruise,yaw_limit,budget)
            if seconds is None:
                rejected['follower_budget_or_clearance'] += 1
                continue
            if fallback is None:
                fallback=route
            if branch.tail.p.x>1.2:
                continue
            onward=plan_view(branch.tail,set(),budget-seconds,geometry,cruise,yaw_limit,
                             zone=1,left_surveyed=False,can_advance=True,require_upper_left=True,
                             history=history,audit=audit)
            if onward is not None:
                key=(*route.key,('region_view',onward.key[1],len(route.steps)))
                joined=Route([*route.steps,*onward.steps[1:]],key,route.contacts,route.score,tracked=True)
                if follower_time(tail,joined,geometry,cruise,yaw_limit,budget) is not None:
                    return select(joined,'score_with_upper_left_transition')
        return select(fallback,'scoring_prefix' if fallback else 'no_followable_prefix')

    if zone==2 and upper is not None and probes:
        sequence=upper_sequence(tail,upper,finalists.values(),targets,remaining,
                                geometry,cruise,yaw_limit,probes)
        if sequence is not None:
            return select(sequence,'upper_yellow_sequence')

    # The original marker fallback also serves profiles without an ordered sweep.
    if zone!=2 and best.score <= POINTS['yellow'] and (zone!=1 or not best.targets):
        yellow = upper_yellow_leg(tail,targets,remaining,geometry,cruise,probes)
        if yellow is not None and in_sweep_strip(yellow.steps,zone):
            seconds = scoring_seconds(tail,yellow,targets,geometry,yaw_limit)
            if seconds <= remaining and (POINTS['yellow'],-seconds,1)>best.rank:
                yellow.score = POINTS['yellow']
                return select(yellow,'yellow_fallback')
    if best.targets:
        return select(rolling_route(tail,best),'highest_ranked_scoring_batch')
    return select(None,'no_scoring_batch')



def plan_view(tail, visited, remaining, geometry, cruise, yaw_limit, zone=None,
              left_surveyed=True, can_advance=True, *, require_upper_left=False, upper_pending=False,
              history=(), audit=None):
    """Continue towards a new mapped viewpoint while the camera gathers targets."""
    p = tail.p
    upper_marker = diamond_vertices(1)
    if not geometry.fully_outside(p, upper_marker, .025):
        if audit is not None:
            audit(dict(stage='view_search',sector=zone,reason='inside_marker_clearance',candidates=[]))
        return None
    candidates = []
    decisions = []
    # The upper sweep's intermediate guide gives the camera a view along the
    # row before approaching the upper diamond.
    # Additional left-side observation points approach the rows from the open side.
    for index, (x, y) in enumerate((*VIEWS, GUIDES[4][2], (.86,.55), (.65,.91), (.77,1.37))):
        distance = math.dist((p.x,p.y),(x,y))
        area = sweep_zone(x,y)
        rejection = None
        if (require_upper_left and area!=2) or (
                zone is not None and (not zone<=area<=zone+int(can_advance) or
                                      (not left_surveyed and area==3))):
            rejection = 'outside_observation_sector'
        elif index in visited or index in GATE_SECTORS:
            rejection = 'visited_or_gate'
        elif not .25 <= distance <= 1.20:
            rejection = 'view_distance'
        if rejection is not None:
            if audit is not None:
                decisions.append(dict(view=index,purpose='observe',sector=area,rejected=rejection))
            continue
        heading = math.atan2(y-p.y,x-p.x)
        turn = abs(wrap(heading-p.a))
        priority = int(zone is not None and area==zone)
        reserve=UPPER_YELLOW_RESERVE_S if upper_pending else LOWER_LEFT_RESERVE_S
        if zone==1 and can_advance and remaining<=reserve+4.:
            priority = int(area!=2)
        elif zone==2 and upper_pending:
            priority = int(area!=2 or index!=len(VIEWS))
        elif not left_surveyed and zone in (1,2):
            priority = int(area!=zone or x>1.2)
        candidates.append((priority,distance+.25*turn,index,x,y,heading,turn))
    horizon = .15+abs(tail.v)/.65
    can_stop = all(geometry.clear(advance(p,tail.v,tail.w,horizon*i/4),.012)
                   for i in range(1,5))
    options = []
    for priority, _, index, x, y, heading, turn in candidates:
        area = sweep_zone(x,y)
        for kind in ('arc', 'pivot'):
            candidate = dict(view=index, purpose='observe', connection=kind, sector=area)
            if kind == 'arc':
                if turn > 1.05:
                    decisions.append(dict(candidate, rejected='arc_heading'))
                    continue
                pivot = []
            else:
                if not can_stop or turn < .04 or (turn > 1.75 and area == zone):
                    decisions.append(dict(candidate, rejected='low_gain_pivot_or_no_stopping_room'))
                    continue
                delta = wrap(heading-p.a)
                count = max(1,math.ceil(turn/.045))
                pivot = [Step(Pose(p.x,p.y,p.a+delta*i/count),0.,math.copysign(yaw_limit,delta))
                         for i in range(1,count+1)]
                if not all(geometry.clear(s.p,.012) and geometry.fully_outside(s.p,upper_marker,.025)
                           for s in pivot):
                    decisions.append(dict(candidate, rejected='pivot_clearance'))
                    continue
            entry = pivot[-1].p if pivot else p
            path = hermite((p.x,p.y,entry.a,.34 if pivot else .36),(x,y,heading,.34),geometry,cruise)
            if (not path or not in_sweep_strip(path,zone,None if zone is None else zone+int(can_advance))
                    or any(not geometry.fully_outside(s.p,upper_marker,.025) for s in path)):
                decisions.append(dict(candidate, rejected='route_clearance_or_sector'))
                continue
            timing = route_timing(p, (*pivot,*path), yaw_limit)
            candidate.update(timing)
            if timing['total_s']+.15 > remaining:
                decisions.append(dict(candidate, rejected='time_budget'))
                continue
            if history and retraces_view(p,path,history):
                decisions.append(dict(candidate, rejected='already_driven_corridor'))
                continue
            # Account for the whole connection. Reward a useful next view without
            # letting its sector preference hide a long stationary turn.
            cost = timing['total_s'] + .60*timing['pivot_s'] + 1.5*priority
            candidate.update(cost=round(cost,3))
            options.append((cost,index,kind,[tail,*pivot,*path]))
            decisions.append(candidate)
    winner = min(options,key=lambda option:option[:3]) if options else None
    if audit is not None:
        for item in decisions:
            if 'rejected' not in item:
                item['result'] = ('selected' if winner and (item['view'],item['connection'])==winner[1:3]
                                  else 'higher_cost')
        audit(dict(stage='view_search',sector=zone,remaining_s=round(remaining,3),candidates=decisions))
    if winner is not None:
        _,index,_,path = winner
        return Route(path,('region_view',index),set(),0.,tracked=True)


class RollingBatch:
    def __init__(self, worker, geometry, cruise, yaw_limit, probes=(), *, ordered=False, audit=None):
        self.worker = worker
        self.geometry = geometry
        self.cruise = cruise
        self.yaw_limit = yaw_limit
        self.probes = probes
        self.visited_views = set()
        self.active_view = None
        self.history = deque(maxlen=55)
        self.audit = audit
        self.left_seen = set()
        self.zone = 0 if ordered else None
        self.clear()

    @property
    def left_surveyed(self):
        return self.zone is None or {1,2}.issubset(self.left_seen)

    def can_advance(self,zone):
        return zone not in (1,2) or zone in self.left_seen

    def accept(self, route):
        view = None
        if isinstance(route.key,tuple) and route.key[0]=='region_view':
            view = route.key[1]
        elif isinstance(route.key,tuple) and route.key[0]=='rolling_batch' and len(route.key)>2:
            view = route.key[2][1]
        goal = route.steps[-1].p if view is not None else None
        self.active_view = (view,goal.x,goal.y) if goal is not None else None

    def clear(self):
        for name in ('future','view_future'):
            future = getattr(self,name,None)
            if future is not None:
                future.cancel()
        self.future = None
        self.view_future = None
        self.requested = float('-inf')
        self.snapshots = {}
        self.candidate = None
        self.candidate_positions = {}
        self.candidate_time = float('-inf')
        self.candidate_seconds = float('inf')
        self.view = None
        self.view_scope = None

    def update(self, route, index, pose, targets, passed, now, remaining):
        tail = route.steps[-1]
        self.observe_zone(pose)
        zone = self.planning_zone(tail.p)
        can_advance=self.can_advance(zone)
        distance = math.dist((pose.x, pose.y), (tail.p.x, tail.p.y))
        # Count remaining path length so a nearby parallel leg cannot trigger early.
        points = route.steps[index:]
        length = sum(math.dist((a.p.x, a.p.y), (b.p.x, b.p.y))
                     for a, b in zip(points, points[1:]))
        excluded=passed | route.contacts
        upper_pending=upper_yellow_pending(targets,excluded)
        if length > (1.30 if zone==2 and upper_pending else 1.0):
            return None
        surveyed_at_exit=self.left_surveyed or (
            zone==2 and 1 in self.left_seen and tail.p.x<=1.2 and sweep_zone(tail.p.x,tail.p.y)==2
        )
        available = ordered_targets(latest_targets(targets,excluded,now),
                                    zone,surveyed_at_exit,can_advance)
        upper_ids={i for i,b in available.items() if b.fixed and b.zone==1}
        budget = remaining-length/self.cruise
        if self.candidate is not None and (now-self.candidate_time>8. or
                self.candidate_seconds>budget or any(
                    target not in available or math.dist(
                        (available[target].x,available[target].y),self.candidate_positions[target])>.035
                    for target in self.candidate.contacts)):
            self.candidate = None
        if self.future is not None and self.future.done():
            result = self.future.result()
            self.future = None
            if (result is not None and now-self.requested <= 8. and all(
                    target in available and math.dist(
                        (available[target].x,available[target].y),self.snapshots[target])<=.035
                    for target in result.contacts)):
                seconds = scoring_seconds(tail,result,available,self.geometry,self.yaw_limit)
                preferred=(bool(result.contacts & upper_ids),result.score,-seconds)
                current=(bool(self.candidate.contacts & upper_ids),self.candidate.score,-self.candidate_seconds
                         ) if self.candidate is not None else None
                if seconds <= budget and (current is None or preferred >= current):
                    self.candidate = result
                    self.candidate_positions = self.snapshots
                    self.candidate_time = self.requested
                    self.candidate_seconds = seconds
        candidate = self.candidate
        new_view = any(key not in self.snapshots or math.dist((b.x,b.y),self.snapshots[key])>.018
                       for key,b in available.items())
        view_scope = (zone,surveyed_at_exit,can_advance,upper_pending)
        if self.view_scope != view_scope and length <= .65:
            if self.view_future is not None:
                self.view_future.cancel()
            self.view_scope = view_scope
            visited = self.visited_views
            if self.active_view is not None:
                visited = visited | {self.active_view[0]}
            self.view = None
            self.view_future = self.worker.submit(
                plan_view,tail,frozenset(visited),remaining-length/self.cruise,
                self.geometry,self.cruise,self.yaw_limit,zone,surveyed_at_exit,can_advance,
                upper_pending=upper_pending,history=tuple(self.history),audit=self.audit)
        if self.view_future is not None and self.view_future.done():
            self.view = self.view_future.result()
            self.view_future = None
        if length <= .035 and distance <= .026 and abs(wrap(pose.a-tail.p.a)) <= .16:
            if candidate is not None and candidate.contacts & upper_ids and not self.left_surveyed:
                candidate=None
            chosen = candidate or self.view
            if chosen is not None:
                if not chosen.contacts and retraces_view(tail.p, chosen.steps, self.history):
                    if self.audit is not None:
                        self.audit(dict(stage='handoff_rejected',reason='already_driven_corridor',route=chosen.key))
                    self.view = None
                    return None
                self.accept(chosen)
                self.clear()
                return chosen
        if (available and self.future is None and now-self.requested >= .30
                and (candidate is None or new_view)):
            self.requested = now
            self.snapshots = {key: (b.x, b.y) for key, b in available.items()}
            self.future = self.worker.submit(plan_batch, tail, deepcopy(available),
                                             remaining-length/self.cruise, self.geometry,
                                             self.cruise, self.yaw_limit, self.probes,zone,surveyed_at_exit,
                                             upper_pending, audit=self.audit, history=tuple(self.history))
        return None

    def observe_zone(self, pose):
        point = pose.x,pose.y
        if not self.history or math.dist(point,self.history[-1]) >= .04:
            self.history.append(point)
        if self.active_view is not None:
            view,x,y = self.active_view
            if math.dist(point,(x,y)) <= .12:
                self.visited_views.add(view)
                self.active_view = None
        if self.zone is None:
            return
        observed=sweep_zone(pose.x,pose.y)
        if observed in (1,2) and observed in (self.zone,self.zone+1) and pose.x<=1.2:
            self.left_seen.add(observed)
        if observed==self.zone+1 and (self.zone==0 or self.zone in self.left_seen):
            self.zone += 1

    def planning_zone(self, pose):
        if self.zone is None:
            return None
        latest = self.zone+1 if self.zone==0 or self.zone in self.left_seen else self.zone
        return max(self.zone,min(latest,sweep_zone(pose.x,pose.y)))
