"""Rolling forward-only planner. Run this at planning rate; follow the saved trajectory at control rate."""
import math as m
from dataclasses import dataclass
from . import pockets
from .world import FIELD,POINTS,Pose,advance,clamp,wrap

DT=.14
WHEEL_SPAN=.160
WHEEL_TOP=.22

@dataclass
class Step:
    p:object
    v:float
    w:float
    marker_zone:int|None=None
    finish_pass:bool=False
    yellow_follow_on:int|None=None
@dataclass
class Route:
    steps:list
    key:object
    contacts:set
    score:float
    precision:bool=False
    tracked:bool=False

def wheel_limit(v, w, cap):
    outer = max(abs(v + WHEEL_SPAN * w / 2), abs(v - WHEEL_SPAN * w / 2))
    if outer <= cap:
        return v, w
    scale = cap / outer
    return v * scale, w * scale


def slew(current,wanted,rate,dt): return current+clamp(wanted-current,-rate*dt,rate*dt)
def steering(p,x,y):
    dx,dy=x-p.x,y-p.y
    d=m.hypot(dx,dy)
    e=wrap(m.atan2(dy,dx)-p.a)
    # Follow a progressively tighter arc as the bearing error increases.
    k=2*m.sin(e)/clamp(d,.19,.44)
    if abs(e)>1.4: k=m.copysign(6.5,e)
    return clamp(k,-6.5,6.5)
def command(k,v0,w0,cruise,dt):
    vt=min(cruise/(1+.08*abs(k)),WHEEL_TOP/(1+.5*WHEEL_SPAN*abs(k)))
    w=slew(w0,k*vt,2.0,dt)
    v=min(slew(v0,vt,.45,dt),WHEEL_TOP-abs(w)*WHEEL_SPAN/2)
    return max(0.,v),w

def rollout(state,x,y,g,cruise,limit,side=0.):
    steps=[]; p,v,w=state.p,state.v,state.w
    best=m.inf; retreat=0
    planning_pad=.045 if g.clear(p,.045) else 0.
    for _ in range(max(0,int(limit/DT))):
        dx,dy=x-p.x,y-p.y
        d=m.hypot(dx,dy); a=m.atan2(dy,dx)
        # Lateral aim offsets let the push plate catch a bottle on either side.
        k=steering(p,x-side*m.sin(a),y+side*m.cos(a))
        v,w=command(k,v,w,cruise,DT)
        mid=advance(p,v,w,DT/2); nxt=advance(mid,v,w,DT/2)
        if not g.clear(mid,planning_pad) or not g.clear(nxt,planning_pad): break
        if any(pockets.inside(nxt,gate) and not pockets.inside(state.p,gate) for gate in FIELD["gates"]): break
        steps.append(Step(nxt,v,w)); p=nxt
        if d<.045 or (d<.115 and d>best+.003): break
        retreat=retreat+1 if d>best+.025 else 0
        if retreat>10 and len(steps)>18: break
        best=min(d,best)
    return steps

def gate_approach(state,x,y,heading,g,cruise,budget):
    # Arrive normal to the gate. A point goal alone leaves the arrival heading free.
    start=state.p
    distance=m.hypot(x-start.x,y-start.y)
    if distance<.075 and abs(wrap(start.a-heading))<.22: return [state]
    if distance<.12 or distance>1.55: return []
    for ratio in (.34,.50,.68):
        arm=max(.12,distance*ratio)
        p0=(start.x,start.y); p1=start.xy(arm,0.)
        p3=(x,y); p2=(x-arm*m.cos(heading),y-arm*m.sin(heading))
        t=0.;steps=[];v=state.v
        while t<1 and len(steps)*DT<budget:
            r=1-t
            d=[3*(r*r*(p1[i]-p0[i])+2*r*t*(p2[i]-p1[i])+t*t*(p3[i]-p2[i])) for i in (0,1)]
            dd=[6*(r*(p2[i]-2*p1[i]+p0[i])+t*(p3[i]-2*p2[i]+p1[i])) for i in (0,1)]
            speed=m.hypot(*d)
            if speed<.01: break
            k=(d[0]*dd[1]-d[1]*dd[0])/speed**3
            if abs(k)>6.5: break
            v,_=command(k,v,v*k,cruise,DT)
            t=min(1.,t+max(.015,v)*DT/speed); r=1-t
            q=[r**3*p0[i]+3*r*r*t*p1[i]+3*r*t*t*p2[i]+t**3*p3[i] for i in (0,1)]
            a=m.atan2(d[1],d[0]) if t<1 else heading
            pose=Pose(*q,a)
            if not g.clear(pose,.022): break
            steps.append(Step(pose,v,v*k))
            if t==1: return steps
    return []

def aligned_approach(state,goal,g,cruise,budget):
    smooth=gate_approach(state,goal.x,goal.y,goal.a,g,cruise,budget)
    if smooth: return smooth
    # Common tangent between start and arrival turning circles. This also
    # handles a bottle detected beside or behind the current direction of travel.
    p=state.p; options=[]
    for radius in (.16,.22):
        for first in (-1,1):
            ax,ay=p.xy(0.,first*radius)
            for last in (-1,1):
                bx,by=goal.xy(0.,last*radius)
                dx,dy=bx-ax,by-ay; d=m.hypot(dx,dy)
                offset=(last-first)*radius
                if d<max(abs(offset),1e-6): continue
                tangent=m.atan2(dy,dx)-m.asin(clamp(offset/d,-1.,1.))
                angle1=(first*(tangent-p.a))%(2*m.pi)
                angle2=(last*(goal.a-tangent))%(2*m.pi)
                if angle1>2*m.pi-1e-7: angle1=0.
                if angle2>2*m.pi-1e-7: angle2=0.
                straight=m.sqrt(max(0.,d*d-offset*offset))
                length=radius*(angle1+angle2)+straight
                if length<=min(cruise*budget,2.25):
                    options.append((length,((angle1*radius,first/radius),(straight,0.),(angle2*radius,last/radius))))
    for length,arcs in sorted(options):
        steps=[];q=p
        for dist,k in arcs:
            n=m.ceil(dist/.023)
            for _ in range(n):
                ds=dist/n; q=advance(q,1.,k,ds)
                if not g.clear(q,.018): break
                v=pockets.speed_at(k,cruise);steps.append(Step(q,v,v*k))
            else: continue
            break
        else:
            if steps: return steps
    return []

def contacts(steps,targets,g):
    return {b.id for b in targets if any(g.touched(s.p,b.x,b.y) for s in steps)}

def route_preview(route,index,tracks,g):
    steps=route.steps[index:] if route else []
    seen=set(); sequence=[]
    candidates=[b for b in tracks if b.seen>=2 and b.state=="standing"]
    for s in steps:
        for b in candidates:
            if b.id not in seen and g.touched(s.p,b.x,b.y):
                seen.add(b.id);sequence.append([b.id,b.color,round(b.x,3),round(b.y,3)])
    stride=max(1,len(steps)//18)
    return {"mode":"gate" if route and route.precision else "sweep",
            "next":[[round(s.p.x,3),round(s.p.y,3)] for s in steps[::stride]],
            "targets":sequence}

class Planner:
    def __init__(self,geometry,cruise=.20):
        if not 0<cruise<=WHEEL_TOP: raise ValueError("cruise outside wheel speed envelope")
        self.g=geometry; self.cruise=cruise; self.visit={}; self.active=None
        self.committed=None; self.cursor=0
        for i in range(len(FIELD["gates"])): pockets.catalog(geometry,i,cruise)
    def visit_pose(self,p,t):
        self.visit[(round(p.x/.20),round(p.y/.20))]=t
    def choose(self,state,targets,remaining,now):
        p=state.p; g=self.g
        if remaining<DT: return Route([],None,set(),0.)
        if self.committed:
            steps=self.committed.steps
            self.cursor=nearest_step(p,steps,self.cursor)
            ref=steps[self.cursor].p
            if (self.cursor<len(steps)-2 and m.hypot(p.x-ref.x,p.y-ref.y)<.11
                    and abs(wrap(p.a-ref.a))<.75):
                return Route(steps[self.cursor:],self.committed.key,self.committed.contacts,self.committed.score,True)
            self.committed=None
        values={b.id:POINTS[b.color] for b in targets}
        def distance(x,y): return m.hypot(x-p.x,y-p.y)
        def effort(b):
            bearing=m.atan2(b.y-p.y,b.x-p.x)
            return (distance(b.x,b.y)+.20*abs(wrap(bearing-p.a)))/(.82+.18*POINTS[b.color])
        ordered=sorted(targets,key=effort)
        picks=[]
        for b in ordered[:8]:
            if b.color=="green": continue
            for side in [0.,.72*g.hit_half,-.72*g.hit_half]:
                steps=rollout(state,b.x,b.y,g,self.cruise,min(remaining,13),side)
                if not steps: continue
                hit=contacts(steps,ordered,g)
                if b.id not in hit: continue
                gain=sum(values[j] for j in hit)
                travel=len(steps)*DT
                score=gain/(1.4+travel)+(.10 if b.id==self.active else 0)
                picks.append(Route(steps,b.id,hit,score))
        # Enter the first bottle already pointing toward the second. A lateral
        # offset lets the same strip catch both without steering to each centre.
        open_targets=[b for b in ordered if b.color!="green"]
        for first in open_targets[:5]:
            def connection_cost(other):
                d=m.hypot(other.x-first.x,other.y-first.y)
                h=m.atan2(other.y-first.y,other.x-first.x)
                approach=m.atan2(first.y-p.y,first.x-p.x)
                return d+.24*abs(wrap(h-approach))-.055*POINTS[other.color]
            neighbours=sorted((b for b in open_targets if b.id!=first.id),key=connection_cost)
            for second in neighbours[:3]:
                a=m.atan2(second.y-first.y,second.x-first.x)
                d=m.hypot(second.x-first.x,second.y-first.y)
                if d>1.45: continue
                along=Pose(first.x,first.y,a)
                for side in (0.,.70*g.hit_half,-.70*g.hit_half):
                    ex,ey=along.xy(-g.front-.035,side)
                    path=gate_approach(state,ex,ey,a,g,self.cruise,min(remaining,9.))
                    if not path: continue
                    tx,ty=along.xy(d+.016,side)
                    tail=rollout(path[-1],tx,ty,g,self.cruise,min(remaining-len(path)*DT,9.))
                    if not tail: continue
                    path+=tail; h=contacts(path,ordered,g)
                    if first.id not in h or second.id not in h: continue
                    gain=sum(values[j] for j in h)
                    score=gain/(1.4+len(path)*DT)+(.10 if first.id==self.active else 0.)
                    picks.append(Route(path,first.id,h,score))
        # Pair a sighted green with a checked, forward-only passage and a usable exit.
        for b in ordered:
            if b.color!="green": continue
            for gi,gate in enumerate(FIELD["gates"]):
                if not pockets.inside(b,gate): continue
                entry=pockets.gate_pose(gate,0.,-gate['approach_m'])
                if distance(entry.x,entry.y)>1.55: continue
                path=aligned_approach(state,entry,g,self.cruise,remaining)
                if not path: continue
                loop=pockets.for_bottle(g,gi,b,self.cruise)
                if not loop: continue
                gate_steps=[]
                for n in loop.samples:
                    v=pockets.speed_at(n.curvature,self.cruise)
                    gate_steps.append(Step(n.p,v,v*n.curvature))
                steps=path+gate_steps
                approach_time=sum(m.hypot(a.p.x-n.p.x,a.p.y-n.p.y)/max(.025,n.v) for a,n in zip([state]+path,path))
                duration=approach_time+loop.duration
                if approach_time>5. and remaining>14.: continue
                elapsed=0.; prev=state; first_hits={}
                for n in steps:
                    elapsed+=m.hypot(n.p.x-prev.p.x,n.p.y-prev.p.y)/max(.025,n.v)
                    if elapsed>remaining-.15: break
                    for u in ordered:
                        if u.id not in first_hits and g.touched(n.p,u.x,u.y):first_hits[u.id]=elapsed
                    prev=n
                if b.id not in first_hits:continue
                h=set(first_hits);gain=sum(values[j] for j in h)
                # At the end of the match, only the time through the last scored
                # bottle is charged if there is no opportunity after leaving the gate.
                cost=duration if duration+1.5<remaining else max(first_hits.values())+.35
                score=gain/(1.4+cost)
                # The second half returns to the same open area with a useful outbound heading.
                next_cost=min((m.hypot(entry.x-u.x,entry.y-u.y)/self.cruise for u in ordered if u.id not in h),default=9.)
                score+=.7/(2.+next_cost+duration)
                picks.append(Route(steps,('gate',b.id),h,score,True))
        # Compare plausible continuations of the best first passes. No rescan pause at handoff.
        for first in sorted((r for r in picks if not r.precision),key=lambda v:-v.score)[:4]:
            t1=len(first.steps)*DT
            end=first.steps[-1]
            pool=[b for b in ordered if b.id not in first.contacts]
            choices=sorted([b for b in pool if b.color!='green' or remaining-t1<12],key=lambda b:m.hypot(b.x-end.p.x,b.y-end.p.y))[:4]
            best=None
            for b in choices:
                s=rollout(end,b.x,b.y,g,self.cruise,min(remaining-t1,8))
                if not s: continue
                hits=contacts(s,pool,g)
                if b.id not in hits: continue
                bonus=.70*sum(values[i] for i in hits)/(1.4+t1+len(s)*DT)
                if best is None or bonus>best[0]: best=(bonus,s,hits)
            if best:
                first.score+=best[0]; first.steps+=best[1]; first.contacts|=best[2]
        if picks:
            result=max(picks,key=lambda v:v.score); self.active=result.key
            if result.precision:
                self.committed=result; self.cursor=0
            return result
        # Unseen space and gate approaches are navigable waypoints, never scored bottle positions.
        goals=[tuple(a) for a in FIELD['explore']]
        gates=[(.27,.71),(.27,.29),(3.205,1.30),(3.205,1.73)]
        goals+=gates if remaining<12 else gates[::2]
        for i,(gx,gy) in enumerate(goals):
            if distance(gx,gy)<.11: continue
            steps=rollout(state,gx,gy,g,self.cruise,min(remaining,9))
            if len(steps)<2: continue
            end=steps[-1].p
            left=m.hypot(gx-end.x,gy-end.y)
            if left>.18: continue
            cell=(round(gx/.20),round(gy/.20))
            age=min(25.,now-self.visit.get(cell,-100))
            novelty=clamp(age/15.,0,1)
            score=(.06+.75*novelty)/(1.5+len(steps)*DT)
            if any(m.hypot(gx-b.x,gy-b.y)<.48 for b in ordered): score+=.065*novelty
            key=('explore',i)
            if key==self.active: score+=.015
            picks.append(Route(steps,key,set(),score))
        if not picks:
            # Try short forward arcs to open a new sight line without a pivot.
            for k in (0.,-2.8,2.8,-5.,5.,-6.5,6.5,-10.,10.,-12.,12.):
                s=state; steps=[]
                for _ in range(int(min(2.4,remaining)/DT)):
                    v,w=command(k,s.v,s.w,self.cruise,DT)
                    nxt=advance(s.p,v,w,DT)
                    if not g.clear(advance(s.p,v,w,DT/2)) or not g.clear(nxt): break
                    s=Step(nxt,v,w); steps.append(s)
                if len(steps)>=4:
                    e=steps[-1].p
                    age=clamp((now-self.visit.get((round(e.x/.2),round(e.y/.2)),-100))/8.,0,1)
                    picks.append(Route(steps,('arc',k),set(),len(steps)*.02+.20*age))
        result=max(picks,key=lambda v:v.score) if picks else Route([],None,set(),0.)
        self.active=result.key
        return result

def nearest_step(p,steps,cursor):
    # Local search preserves progress where the entry and exit share coordinates.
    def error(i):
        q=steps[i].p
        return m.hypot(q.x-p.x,q.y-p.y)+.030*abs(wrap(q.a-p.a))
    return min(range(cursor,min(len(steps),cursor+20)),key=error)

def passage_reference(p, steps, idx):
    # Use the tangent at the axle's projection. A whole sample of lookahead
    # can start a tight turn several control ticks before the bottle.
    best = None
    for j in range(max(0,idx-1),min(idx+1,len(steps)-1)):
        a,b = steps[j].p,steps[j+1].p
        dx,dy = b.x-a.x,b.y-a.y
        length_sq = dx*dx+dy*dy
        if length_sq<=1e-12:
            continue
        t = clamp(((p.x-a.x)*dx+(p.y-a.y)*dy)/length_sq,0.,1.)
        if t>=1. and j==idx-1 and idx+1<len(steps):
            continue
        ref = Pose(a.x+t*dx,a.y+t*dy,wrap(a.a+t*wrap(b.a-a.a)))
        error = m.hypot(ref.x-p.x,ref.y-p.y)
        if best is None or error<best[0]:
            best = (error,ref,steps[j+1])
    return (best[1],best[2]) if best else (steps[idx].p,steps[min(idx+1,len(steps)-1)])

def follow_passage(p,route,index,v0,w0,cruise,dt,g,straight_marker=False,rolling_handoff=False):
    steps=route.steps; idx=nearest_step(p,steps,index); ref=steps[idx]
    if idx==len(steps)-1 and m.hypot(ref.p.x-p.x,ref.p.y-p.y)<.022: return 0.,0.,len(steps)
    # Pose feedback follows the sampled tangent even around the tip of the loop.
    desired=steps[min(idx+1,len(steps)-1)]
    if (route.key=='half' or
            (isinstance(route.key,tuple) and route.key[0] in ('region_view','rolling_batch','survey_full'))) and desired.v==0 and desired.w!=0:
        if rolling_handoff:
            # Look ahead within this pivot only, without skipping the transition
            # to the following arc or the straight marker alignment.
            for candidate in steps[idx+2:idx+5]:
                if (candidate.v != 0 or candidate.w*desired.w <= 0
                        or candidate.p.x != desired.p.x or candidate.p.y != desired.p.y):
                    break
                desired = candidate
        error=wrap(desired.p.a-p.a)
        pivot_cap=abs(desired.w)
        if pivot_cap == .38:
            pivot_cap=getattr(g,"race_pivot_cap",pivot_cap)
        angular=clamp(7*error,-pivot_cap,pivot_cap)
        if g.clear(advance(p,0.,angular,dt+.10)):
            return 0.,angular,idx
        return 0.,0.,len(steps)
    ref_pose = ref.p
    target_angle = desired.p.a
    if route.key=='half':
        ref_pose,desired = passage_reference(p,steps,idx)
        target_angle = ref_pose.a
    k=desired.w/max(.015,desired.v)
    heading_error=wrap(target_angle-p.a)
    dx,dy=ref_pose.x-p.x,ref_pose.y-p.y
    lateral=-dx*m.sin(p.a)+dy*m.cos(p.a)
    vt=min(cruise,desired.v)
    if straight_marker and desired.marker_zone is not None:
        # The marker interlock already enforces zero yaw. Do not budget wheel
        # speed for a steering correction the actuator will never receive.
        w=0.
    else:
        w=slew(w0,clamp(vt*k+6.0*heading_error+65.*lateral,-1.50,1.50),4.0,dt)
    v=min(slew(v0,vt,.45,dt),WHEEL_TOP-abs(w)*WHEEL_SPAN/2)
    w=clamp(w,-v/.081,v/.081)
    # Follow the curved reference. Shrink speed when a straight extrapolation
    # would overrun the next curvature change within the braking distance.
    for scale in (1.,.72,.44):
        a,b=v*scale,w*scale; horizon=dt+.09+a/.65
        if all(g.clear(advance(p,a,b,t)) for t in (dt*.5,dt,horizon*.25,horizon*.5,horizon*.75,horizon)):
            # Use the same curvature-preserving limit when forecasting and following a gate.
            linear, angular = wheel_limit(a, b, g.wheel_cap_mps)
            return linear, angular, idx
    return 0.,0.,len(steps)

def follow(p,route,index,v0,w0,cruise,dt,g,straight_marker=False,rolling_handoff=False):
    if not route or not route.steps or index>=len(route.steps): return 0.,0.,index
    if route.precision or route.tracked:
        return follow_passage(p,route,index,v0,w0,cruise,dt,g,straight_marker,rolling_handoff)
    s=route.steps
    while index<len(s)-1 and m.hypot(s[index].p.x-p.x,s[index].p.y-p.y)<.035: index+=1
    dest=s[min(index+3,len(s)-1)].p
    k=steering(p,dest.x,dest.y)
    # Blend planned curvature with feedback only for the short, visible reference segment.
    feed=s[index].w/max(.03,s[index].v)
    v,w=command(clamp(.58*feed+.42*k,-6.5,6.5),v0,w0,cruise,dt)
    if index==len(s)-1 and m.hypot(dest.x-p.x,dest.y-p.y)<.022: index+=1
    # Before committing another control tick, leave room for at least one
    # forward escape arc. This prevents arriving nose-first at a legal line.
    horizon=dt+.09+v/.65
    probe=advance(p,v,w,horizon)
    if g.clear(probe,.085) and all(g.clear(advance(p,v,w,t)) for t in (dt*.5,dt,horizon/3,2*horizon/3)):
        return v,w,index
    target_k=w/max(.01,v)
    options=[]
    for curvature in (target_k,-5.,5.,-9.,9.,-11.5,11.5):
        lv,lw=command(curvature,v0,w0,min(cruise,.14),dt)
        end=advance(p,lv,lw,dt)
        if not g.clear(end) or not g.clear(advance(p,lv,lw,dt*.5)):continue
        # A gradual change from current yaw rate, then a bounded-radius forward arc.
        q=end;sv,sw=lv,lw; safe=True
        for _ in range(16):
            sv,sw=command(curvature,sv,sw,min(cruise,.14),.10)
            q=advance(q,sv,sw,.10)
            if not g.clear(q):safe=False;break
        if safe and (g.clear(q,.055) or g.clear(advance(q,sv,0.,.45))):
            options.append((abs(curvature-target_k),lv,lw))
    if options:
        _,lv,lw=min(options)
        return lv,lw,index
    return 0.,0.,len(s)
