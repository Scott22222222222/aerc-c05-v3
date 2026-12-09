"""Plan within the lower half for the time actually left on the practice clock."""
import math
import time
from dataclasses import dataclass, replace
from functools import lru_cache

import numpy as np
from . import pockets
from .graph import move
from .half_paths import connector, pose_clear, bottle_link, pivot_link
from .planner import Route, Step
from .world import FIELD, POINTS, Pose, World, diamond_vertices
from .yellow_contact import LATERAL_LIMIT, PUSH_M, straight_marker_pass


def xyz(p):
    return (p.x,p.y,p.a)


@dataclass
class Port:
    bottle: object
    entry: tuple
    exit: tuple
    steps: list
    seconds: float
    early_turn: bool = False


class HalfPlanner:
    ordinary_push_options_m = (.075,)
    ordered_lower = False

    def __init__(self, geometry, cruise, yaw_limit, probes, *, diamond_outward_shift=0., prefer_rolling=False):
        self.g = geometry
        self.diamond_outward_shift = diamond_outward_shift
        self.cruise = cruise
        self.yaw_limit = yaw_limit
        self.prefer_rolling = prefer_rolling
        self.pivot_time_scale = 1.30 if prefer_rolling else 1.
        gate = FIELD['gates'][0]
        vertices = diamond_vertices(0)
        self.params = tuple(np.asarray(x,dtype=float) for x in (
            (geometry.front,geometry.rear,max(geometry.body_half,geometry.plate_half)),
            (FIELD['width'],FIELD['height']/2,*FIELD['circle'],*gate['bounds'][2:],
             float(getattr(geometry,'allow_partial_perimeter',False)),
             float(getattr(geometry,'central_footprint',False)),geometry.margin),
            FIELD['walls']+FIELD['gate_walls'],
            [(*a,*b) for a,b in zip(vertices,vertices[1:]+vertices[:1])],
            probes,(cruise,yaw_limit,geometry.wheel_cap_mps)))
        # The early connector can cross the mapped diamond while still checking walls and borders.
        self.yellow_link_params = (*self.params[:3], np.empty((0,4)), *self.params[4:])
        # Keep the full passage available when a following bottle cannot be joined.
        yellow = World(True).tracks[0]
        self.yellow = []
        offsets = (0., .017)
        paint_and_clearance = FIELD['black_line_width']/2 + .022
        for degrees in (175, 180, 185, -5, 0, 5):
            for offset in offsets:
                if offset >= geometry.hit_half - .022:
                    continue
                passage = straight_marker_pass(yellow, cruise, math.radians(degrees),
                                               inward_offset=offset)
                if abs(offset*math.cos(math.radians(degrees))) <= LATERAL_LIMIT/2:
                    # End this candidate just after reaching the existing contact/push threshold.
                    end = next((i for i,step in enumerate(passage)
                                if (yellow.x-step.p.x)*math.cos(step.p.a)
                                + (yellow.y-step.p.y)*math.sin(step.p.a)
                                <= geometry.front-PUSH_M-.012),None)
                    if end is not None:
                        for extra in (0,12,24):
                            turning_at=end+extra
                            if turning_at>=len(passage):
                                continue
                            push=passage[:turning_at+1]
                            if not all(geometry.clear(replace(step.p,y=step.p.y-diamond_outward_shift))
                                       for step in push):
                                continue
                            early=self.port(yellow,push[0].p,push[1:],1)
                            if early and not geometry.fully_outside(Pose(*early.exit),vertices,.010):
                                self.yellow.append(replace(early,early_turn=True))
                if diamond_outward_shift and not all(
                        geometry.clear(replace(step.p, y=step.p.y-diamond_outward_shift))
                        for step in passage):
                    continue
                port = self.port(yellow, passage[0].p, passage[1:], 1)
                if port is not None and all(
                        geometry.fully_outside(replace(Pose(*port.exit), y=port.exit[1]-shift),
                                               vertices, paint_and_clearance)
                        for shift in (0., diamond_outward_shift)):
                    self.yellow.append(port)
        if not any(not port.early_turn for port in self.yellow):
            raise ValueError('No clear straight passage for the lower diamond')
        self.views=[(x,y) for x,y in FIELD['explore'] if .24<y<FIELD['height']/2-.08
                    and all(math.hypot(x-a,y-b)>.22 for a,b in FIELD['diamonds'])]
        pockets.catalog(geometry,0,cruise)
        connector(self.yellow[0].exit,self.yellow[0].entry,self.params,False)

    def port(self,bottle,entry,steps,mode):
        if not pose_clear(*xyz(entry),mode,*self.params[:-1]):
            return None
        last=entry
        seconds=0.
        for s in steps:
            if not pose_clear(*xyz(s.p),mode,*self.params[:-1]):
                return None
            length=math.dist((s.p.x,s.p.y),(last.x,last.y))
            seconds+=max(length/max(.005,s.v), abs(math.remainder(s.p.a-last.a,2*math.pi))/self.yaw_limit)
            last=s.p
        return Port(bottle,xyz(entry),xyz(last),steps,seconds)

    def edge_ports(self, bottle):
        """Keep the chassis in the arena and put the bottle in its measured contact strip."""
        distance, inward = min(((bottle.y, math.pi/2), (bottle.x, 0.),
                                (FIELD['width']-bottle.x, math.pi),
                                (FIELD['height']/2-bottle.y, -math.pi/2)))
        side = max(self.g.body_half, self.g.plate_half)
        if distance >= side+.026:
            return []
        offset = self.g.hit_half-self.g.margin
        if offset <= 0:
            return []

        ports = []
        for sign in (-1, 1):
            heading = inward-sign*math.pi/2
            target = Pose(bottle.x, bottle.y, heading)

            def sample(pose, curvature):
                speed = min(self.cruise, self.yaw_limit/max(.001, abs(curvature)),
                            self.g.wheel_cap_mps/(1+.08*abs(curvature)))
                return Step(pose, speed, speed*curvature)

            def add(steps):
                port = self.port(bottle, steps[0].p, steps[1:], 3)
                if port is None:
                    return
                # Use the same stroke check as the live map before scoring the pass.
                model = World()
                model.tracks = [replace(bottle)]
                for i, step in enumerate(steps):
                    model.sweep(step.p, i*.05, self.g)
                    if model.tracks[0].state == 'attempted':
                        for step in port.steps:
                            step.finish_pass = True
                        ports.append(port)
                        if i+4<len(steps):
                            short=self.port(bottle,steps[0].p,steps[1:i+5],3)
                            if short and not any(q.exit==short.exit for q in ports): ports.append(short)
                        break

            # Parallel contact and a gradual departure leave the back corner room to turn.
            if distance+offset > 0:
                steps = []
                for i in range(46):
                    x = -.065+i*.505/45
                    t = max(0., (x-.020)/.40)
                    shift = .008*t**3
                    slope = 3*.008*t*t/.40
                    curvature = sign*6*.008*t/(.40**2*(1+slope*slope)**1.5)
                    pose = Pose(*target.xy(x-self.g.front, sign*(offset+shift)),
                                heading+sign*math.atan(slope))
                    steps.append(sample(pose, curvature))
                add(steps)

            # If the bottle lies closer to the line, let the nose meet it while
            # turning. The arc straightens beside it, then bends back into the field.
            for radius, entry_angle in ((.10, 1.30), (.13, .70), (.17, .55), (.22, .45)):
                reach = math.hypot(radius+offset, self.g.front+.010)-radius
                tangent = Pose(*target.xy(0., sign*reach), heading)
                count = math.ceil(radius*entry_angle/.006)
                entry = []
                for i in range(count+1):
                    angle = entry_angle*(1-i/count)
                    pose = Pose(*tangent.xy(-radius*math.sin(angle),
                                            sign*radius*(1-math.cos(angle))),
                                heading-sign*angle)
                    entry.append(sample(pose, sign/radius))
                for initial_curvature in (.28, .48, .95):
                    steps = entry.copy()
                    pose = tangent
                    for i in range(80):
                        curvature = sign*min(8., initial_curvature*math.exp(i*.009/self.g.rear))
                        pose = Pose(*move(*xyz(pose), .009, curvature))
                        steps.append(sample(pose, curvature))
                        if abs(math.remainder(pose.a-heading, 2*math.pi)) >= 1.50:
                            add(steps)
                            break
        return ports

    def eligible(self,targets):
        available = [b for b in targets if b.state=='standing' and b.seen>=2 and 0<b.y<FIELD['height']/2 and
                ((b.color=='yellow' and b.fixed and b.zone==0) or
                 (b.color=='green' and b.zone==0) or (b.color in ('red','blue') and b.zone is None))]

        # Reserve the lower pocket until every currently tracked field target has been attempted.
        field_targets = [b for b in available if b.color!='green']
        return field_targets or available

    def ports(self,b,state):
        if b.fixed:
            return self.yellow
        if b.color=='green':
            path=pockets.for_bottle(self.g,0,b,self.cruise)
            if not path: return []
            steps=[Step(n.p,pockets.speed_at(n.curvature,self.cruise),
                        pockets.speed_at(n.curvature,self.cruise)*n.curvature) for n in path.samples]
            port=self.port(b,steps[0].p,steps[1:],2)
            return [port] if port else []
        # Several through-headings let the nose continue towards the following target.
        bearing=math.atan2(b.y-state.p.y,b.x-state.p.x)
        headings=[i*math.pi/8 for i in range(16)]
        if all(abs(math.remainder(bearing-h,2*math.pi))>.06 for h in headings): headings.append(bearing)
        if self.prefer_rolling:
            entry_x,entry_y,_ = min((port.entry for port in self.yellow if not port.early_turn),
                                    key=lambda entry:math.hypot(entry[0]-b.x,entry[1]-b.y))
            onward=math.atan2(entry_y-b.y,entry_x-b.x)
            for angle in (onward-.20,onward,onward+.20):
                if all(abs(math.remainder(angle-h,2*math.pi))>.06 for h in headings):
                    headings.append(angle)
        ports=[]
        for h in headings:
            center=Pose(b.x,b.y,h)
            offsets=(0.,)
            if self.prefer_rolling and abs(math.remainder(h-onward,2*math.pi))<.65:
                offset=min(.04,self.g.hit_half*.4)
                offsets+=(offset,-offset)
            for offset in offsets:
                entry=Pose(*center.xy(-self.g.front-.060,offset),h)
                for push in self.ordinary_push_options_m:
                    span = .060 + push
                    samples = math.ceil(span / .015 - 1e-9)
                    steps=[Step(Pose(*entry.xy(span*i/samples,0.),h),self.cruise,0.)
                           for i in range(1,samples+1)]
                    port=self.port(b,entry,steps,0)
                    if port: ports.append(port)
        return ports + self.edge_ports(b)

    def scout(self,origin,remaining,visited):
        best=None
        for idx,(x,y) in enumerate(self.views):
            if idx in visited or x>origin[0]+.10 or math.dist(origin[:2],(x,y))<.18: continue
            angle=math.atan2(y-origin[1],x-origin[0])
            for heading in (angle,angle+.55,angle-.55):
                dest=(x,y,heading)
                secs,_=connector(origin,dest,self.params,False)
                if secs+.35<=remaining and (best is None or secs<best[0]):
                    best=secs,dest,idx
        if best:
            _,rows=connector(origin,best[1],self.params,True)
            return Route([Step(Pose(x,y,a),v,w) for x,y,a,v,w in rows],
                         ('half_scout',best[2]),set(),0,tracked=True)
        return Route([],None,set(),0,tracked=True)

    def choose(self,state,targets,remaining,visited=frozenset(),initial_pivot=False,prefer_diamond=True,*,audit=None):
        visible=self.eligible(targets)
        ports=[p for b in visible for p in self.ports(b,state)]
        origin=xyz(state.p)
        @lru_cache(None)
        def early_connection(prev,idx):
            start,end=ports[prev].exit,ports[idx].entry
            params=self.yellow_link_params
            vertices=diamond_vertices(0)
            for cost,rows in sorted((connector(start,end,params,True),
                                     pivot_link(start,end,params,True)),key=lambda choice:choice[0]):
                if not len(rows):
                    continue
                for x,y,a,_,_ in rows:
                    pose=Pose(x,y,a)
                    if self.g.fully_outside(pose,vertices,.045):
                        break
                    if not self.g.clear(replace(pose,y=y-self.diamond_outward_shift)):
                        break
                else:
                    return cost,rows
                if self.g.fully_outside(pose,vertices,.045):
                    return cost,rows
            return math.inf,()

        @lru_cache(None)
        def leg_time(prev,idx):
            start=origin if prev<0 else ports[prev].exit
            if prev>=0 and ports[prev].early_turn:
                return early_connection(prev,idx)[0]+ports[idx].seconds
            pivot=initial_pivot if prev<0 else ports[prev].bottle.color in ('blue','red')
            return bottle_link(start,ports[idx].entry,self.params,False,pivot,self.pivot_time_scale,
                               self.prefer_rolling and ports[idx].bottle.fixed)[0]+ports[idx].seconds
        # With few targets, keep every distinct (visited set, exit). A narrow
        # beam discards the slower edge-first prefix before seeing its full score.
        exact = len({p.bottle.id for p in ports}) <= 6
        # Prefer clearing this strip before crossing to the next one when
        # both choices earn the same score. Only count targets with a legal approach.
        sweep_sign = -1  # Right-hand start, lower-left pocket last.
        progress={p.bottle.id:sweep_sign*(p.bottle.x-origin[0]) for p in ports}
        @lru_cache(None)
        def skipped_in_strip(ids):
            front=max(progress[i] for i in ids)
            return sum(0<=d<front-.10 and i not in ids for i,d in progress.items())
        best=(0,0,0,0,0,0,0.)
        chosen=()
        chosen_points=0
        rejected={}

        def reject(reason):
            if audit is not None:
                rejected[reason]=rejected.get(reason,0)+1

        frontier=[(0.,(),frozenset(),0,0.)]
        deadline=time.monotonic()+.32
        diamond = next((b for b in visible if prefer_diamond and b.fixed and b.x < origin[0]), None)
        for depth in range(len(visible)):
            extended={}
            for elapsed,order,seen,score,backtrack in frontier:
                prev=order[-1] if order else -1
                for idx,p in enumerate(ports):
                    bid=p.bottle.id
                    if bid in seen: continue
                    if (self.ordered_lower and prev>=0 and
                            ports[prev].bottle.x<FIELD['width']/2<=p.bottle.x):
                        reject('reverse_sector')
                        continue
                    if diamond and diamond.id not in seen and p.bottle.x < diamond.x - .10:
                        continue
                    # Reassess a long return after new observations instead of
                    # scheduling it behind a future contact in this sweep.
                    if prev>=0 and p.bottle.color in ('red','blue') and p.bottle.x>ports[prev].bottle.x+.30:
                        reject('long_reverse_approach')
                        continue
                    if p.bottle.fixed:
                        previous_x = origin[0] if prev < 0 else ports[prev].exit[0]
                        if (p.bottle.x-previous_x)*(p.exit[0]-p.entry[0]) < 0:
                            reject('fixed_marker_wrong_direction')
                            continue
                    total=elapsed+leg_time(prev,idx)
                    if total+.35>remaining:
                        reject('no_legal_connection' if not math.isfinite(total) else 'time_budget')
                        continue
                    seq=(*order,idx)
                    ids=seen|{bid}
                    points=score+POINTS[p.bottle.color]
                    # Charge rightward travel both on approach and after contact.
                    start_x=origin[0] if prev<0 else ports[prev].exit[0]
                    xs=(start_x,p.entry[0],p.bottle.x,p.exit[0])
                    retreat=backtrack+sum(max(0.,b-a) for a,b in zip(xs,xs[1:]))
                    cost=total+retreat/self.cruise
                    # Prefer a reachable yellow passage before driving past the diamond.
                    yellow_first = any(
                        ports[j].bottle.fixed and all(
                            ports[prior].bottle.x >= ports[j].bottle.x - .10
                            for prior in seq[:at])
                        for at, j in enumerate(seq))
                    through_yellow = yellow_first and any(ports[j].bottle.fixed for j in seq[:-1])
                    # Count upstream bottles collected on the way to the diamond.
                    before_yellow = 0
                    if yellow_first:
                        for j in seq:
                            if ports[j].bottle.fixed:
                                break
                            before_yellow += 1
                    rank=(yellow_first,before_yellow,through_yellow,points,len(ids),-skipped_in_strip(ids),-cost)
                    if self.prefer_rolling:
                        rank=(yellow_first,points,-cost,len(ids),through_yellow,before_yellow,-skipped_in_strip(ids))
                    if self.ordered_lower and self.prefer_rolling:
                        # Additional points must justify the time and any reverse travel.
                        rank=(points-cost*.10,points,-cost,yellow_first,through_yellow,len(ids),-skipped_in_strip(ids))
                    if not p.early_turn and (not chosen or rank>best):
                        best,chosen=rank,seq
                        chosen_points=points
                    key=(ids,idx)
                    if key not in extended or total<extended[key][0]:
                        extended[key]=(total,seq,ids,points,retreat)
                if not exact and depth and time.monotonic()>deadline: break
            if not extended or (not exact and time.monotonic()>deadline): break
            if exact:
                frontier=extended.values()
                continue
            candidates=sorted(extended.values(),key=lambda item:(item[0]/item[3],item[0]))
            per_set={}
            frontier=[]
            for item in candidates:
                if per_set.get(item[2],0)>=3: continue
                frontier.append(item)
                per_set[item[2]]=per_set.get(item[2],0)+1
                if len(frontier)>=12: break
        steps=[]; ends=[]; ids=set()
        pos=origin
        pivot_ok=initial_pivot
        previous=None
        for idx in chosen:
            p=ports[idx]
            if previous is not None and ports[previous].early_turn:
                _,connection=early_connection(previous,idx)
                steps[-1]=replace(steps[-1],yellow_follow_on=p.bottle.id)
            else:
                _,connection=bottle_link(pos,p.entry,self.params,True,pivot_ok,self.pivot_time_scale,
                                        self.prefer_rolling and p.bottle.fixed)
            previous=idx
            pivot_ok=p.bottle.color in ('blue','red')
            steps.extend(Step(Pose(x,y,a),v,w,finish_pass=v==0) for x,y,a,v,w in connection)
            steps.extend(p.steps)
            ids.add(p.bottle.id); ends.append((len(steps)-1,p.bottle.id))
            pos=p.exit
        if not steps:
            if audit is not None:
                audit(dict(stage='opening_search', purpose='retry_or_observe', targets=[],
                           budget_s=round(remaining,3), rejected=rejected, initial_pivot=initial_pivot))
            if ports and not initial_pivot:
                return self.choose(state,targets,remaining,visited,initial_pivot=True,
                                   prefer_diamond=prefer_diamond,audit=audit)
            if diamond and initial_pivot:
                return self.choose(state, targets, remaining, visited, True, False, audit=audit)
            return self.scout(origin,remaining,visited),[]
        if audit is not None:
            audit(dict(stage='opening_search', purpose='score', targets=[bid for _,bid in ends],
                       points=chosen_points, budget_s=round(remaining,3), rejected=rejected,
                       initial_pivot=initial_pivot))
        return Route(steps,'half',ids,chosen_points,tracked=True),ends
