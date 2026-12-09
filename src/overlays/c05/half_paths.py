"""Forward arc–straight–arc paths for the measured lower half. Distances are metres."""
import math

import numpy as np
from numba import njit

from .gatesearch import clip
from .graph import move


@njit(cache=False)
def point_distance_sq(x, y, line):
    ax, ay, bx, by = line
    dx, dy = bx - ax, by - ay
    u = min(1., max(0., ((x-ax)*dx + (y-ay)*dy) / (dx*dx + dy*dy)))
    return (x-ax-u*dx)**2 + (y-ay-u*dy)**2


@njit(cache=False)
def pose_clear(x, y, a, mode, dims, bounds, walls, diamond, probes):
    front, rear, side = dims
    width, half_height, cx, cy, radius, gate_x, gate_y = bounds[:7]
    partial_perimeter = len(bounds) > 7 and bounds[7] != 0.
    if math.hypot(x-cx, y-cy) < radius + side + .018:
        return False
    if mode != 2 and x < gate_x + .01 and y < gate_y + .01:
        return False
    c,s = math.cos(a),math.sin(a)
    if len(bounds)>9 and bounds[8] != 0.:
        dx,dy = cx-x,cy-y
        forward,lateral = dx*c+dy*s,-dx*s+dy*c
        if math.hypot(max(-rear-forward,forward-front,0.),max(abs(lateral)-side,0.)) <= radius+.010+bounds[9]+.012:
            return False
    if mode==3 and half_height-y<.080:
        return False
    if mode == 3 or partial_perimeter:
        # Project the field and the measured chassis onto all separating axes.
        # Outer black paint is 20 mm wide on this practice field.
        mx = x + .5*(front-rear)*c
        my = y + .5*(front-rear)*s
        for nx,ny in ((1.,0.),(0.,1.),(c,s),(-s,c)):
            offset = abs((mx-width/2)*nx + (my-half_height)*ny)
            reach = .5*(front+rear)*abs(c*nx+s*ny) + side*abs(-s*nx+c*ny)
            field_radius = width/2*abs(nx) + half_height*abs(ny)
            if offset > reach + field_radius + .010 + 1e-9:
                return False
    for f in (-rear, front):
        for l in (-side, side):
            xx, yy = x+c*f-s*l, y+s*f+c*l
            if half_height-yy<=.026 or (mode!=3 and not partial_perimeter and min(xx,yy,width-xx)<=.026):
                return False
    for ax,ay,bx,by in walls:
        if clip(ax,ay,bx,by,x,y,a,front+.018,rear+.018,side+.018):
            return False
    for f,l in probes:
        xx, yy = x+c*f-s*l, y+s*f+c*l
        if mode==3 and min(xx, yy, width-xx)<.025:
            return False
        if mode!=3 and min(xx, yy, width-xx) < (.10 if mode == 1 else .066):
            return False
        for line in walls:
            if point_distance_sq(xx,yy,line) < .037**2:
                return False
        if mode != 1:
            for line in diamond:
                if point_distance_sq(xx,yy,line) < .030**2:
                    return False
    return True


@njit(cache=False, nogil=True)
def tangent_connector(source, target, params, want_steps):
    """Compare forward common tangents by time at the actual linear and yaw caps."""
    dims,bounds,walls,diamond,probes,limits = params
    vcap,wcap,wheelcap = limits
    x,y,a = source
    gx,gy,ga = target
    best = math.inf
    winner = np.zeros((3,2))
    for radius in (.11,.16,.24):
        for first in (-1,1):
            ax,ay = x-first*radius*math.sin(a), y+first*radius*math.cos(a)
            for last in (-1,1):
                bx,by = gx-last*radius*math.sin(ga), gy+last*radius*math.cos(ga)
                dx,dy = bx-ax,by-ay
                d = math.hypot(dx,dy)
                offset = (last-first)*radius
                if d <= max(abs(offset),1.e-7):
                    continue
                tangent = math.atan2(dy,dx)-math.asin(offset/d)
                turn1 = first*(tangent-a) % (2*math.pi)
                turn2 = last*(ga-tangent) % (2*math.pi)
                if turn1 > 2*math.pi-1.e-7: turn1 = 0.
                if turn2 > 2*math.pi-1.e-7: turn2 = 0.
                if max(turn1,turn2) > 1.35*math.pi:
                    continue
                straight = math.sqrt(max(0.,d*d-offset*offset))
                vt = min(vcap, radius*wcap, wheelcap/(1+.08/radius))
                seconds = straight/vcap + radius*(turn1+turn2)/vt
                if seconds >= best:
                    continue
                arcs = ((turn1*radius,first/radius),(straight,0.),(turn2*radius,last/radius))
                xx,yy,aa = x,y,a
                valid = True
                for distance,k in arcs:
                    count = math.ceil(distance/.018)
                    for _ in range(count):
                        xx,yy,aa = move(xx,yy,aa,distance/count,k)
                        if not pose_clear(xx,yy,aa,0,dims,bounds,walls,diamond,probes):
                            valid = False
                            break
                    if not valid: break
                if valid:
                    best = seconds
                    for i in range(3):
                        winner[i,0],winner[i,1] = arcs[i]
    if not want_steps or not math.isfinite(best):
        return best, np.empty((0,5))
    count = 0
    for i in range(3):
        count += math.ceil(winner[i,0]/.018)
    steps = np.empty((count,5))
    idx = 0
    for distance,k in winner:
        count = math.ceil(distance/.018)
        v = min(vcap, wcap/max(.01,abs(k)), wheelcap/(1+.08*abs(k)))
        for _ in range(count):
            x,y,a = move(x,y,a,distance/count,k)
            steps[idx] = (x,y,a,v,v*k)
            idx += 1
    return best,steps


@njit(cache=False, nogil=True)
def cubic_connector(source,target,arms,params,record):
    dims,bounds,walls,diamond,probes,limits=params
    x,y,a=source
    gx,gy,ga=target
    d=math.hypot(gx-x,gy-y)
    count=max(8,math.ceil(d/.013))
    result=np.empty((count if record else 0,5))
    if d<.018: return math.inf,result
    bx,by=x+arms[0]*d*math.cos(a),y+arms[0]*d*math.sin(a)
    cx,cy=gx-arms[1]*d*math.cos(ga),gy-arms[1]*d*math.sin(ga)
    elapsed=0.
    last_x,last_y,last_angle=x,y,a
    for i in range(count):
        t=(i+1)/count
        u=1.-t
        px=u**3*x+3*u*u*t*bx+3*u*t*t*cx+t**3*gx
        py=u**3*y+3*u*u*t*by+3*u*t*t*cy+t**3*gy
        dx=3*(u*u*(bx-x)+2*u*t*(cx-bx)+t*t*(gx-cx))
        dy=3*(u*u*(by-y)+2*u*t*(cy-by)+t*t*(gy-cy))
        ddx=6*(u*(cx-2*bx+x)+t*(gx-2*cx+bx))
        ddy=6*(u*(cy-2*by+y)+t*(gy-2*cy+by))
        speed=math.hypot(dx,dy)
        if speed<.001: return math.inf,result
        k=(dx*ddy-dy*ddx)/speed**3
        angle=math.atan2(dy,dx)
        chord=math.hypot(px-last_x,py-last_y)
        delta=angle-last_angle
        turn=abs(math.atan2(math.sin(delta),math.cos(delta)))
        # Derivative samples can straddle a cusp. The heading cannot reverse
        # across a near-zero chord on a forward-only chassis.
        if turn>2*math.asin(min(1.,.5*11.8*chord))+1e-5 or abs(k)>11.8 or not pose_clear(px,py,angle,0,dims,bounds,walls,diamond,probes):
            return math.inf,result
        v=min(limits[0],limits[1]/max(.01,abs(k)),limits[2]/(1+.08*abs(k)))
        elapsed+=max(chord/v, turn/limits[1])
        if record:result[i]=(px,py,angle,v,k*v)
        last_x,last_y,last_angle=px,py,angle
    return elapsed,result


@njit(cache=False, nogil=True)
def connector(source,target,params,want_steps):
    best,steps=tangent_connector(source,target,params,want_steps)
    for arms in ((.32,.38),(.50,.40),(.62,.42)):
        seconds,curve=cubic_connector(source,target,arms,params,want_steps)
        if seconds<best: best,steps=seconds,curve
    return best,steps

@njit(cache=False)
def pivot_link(source,target,params,record):
    x,y,a=source
    gx,gy,ga=target
    d=math.hypot(gx-x,gy-y)
    bearing=math.atan2(gy-y,gx-x)
    speed,turn,wheel=params[-1]
    turn=min(turn,wheel/.08)
    offsets=(math.atan2(math.sin(bearing-a),math.cos(bearing-a)),math.atan2(math.sin(ga-bearing),math.cos(ga-bearing)))
    counts=(math.ceil(abs(offsets[0])/.045),math.ceil(d/.012),math.ceil(abs(offsets[1])/.045))
    rows=np.empty((sum(counts) if record else 0,5))
    j=0
    for phase in range(3):
        for i in range(counts[phase]):
            t=(i+1)/counts[phase]
            if phase==1:
                px,py,h,v,w=x+t*(gx-x),y+t*(gy-y),bearing,speed,0.
            else:
                first=phase==0
                delta=offsets[0 if first else 1]
                px,py,h,v,w=(x if first else gx),(y if first else gy),(a if first else bearing)+t*delta,0.,math.copysign(turn,delta)
            if not pose_clear(px,py,h,3,*params[:-1]):return math.inf,rows[:0]
            if record:rows[j]=(px,py,h,v,w)
            j+=1
    return d/speed+(abs(offsets[0])+abs(offsets[1]))/turn+.4,rows

@njit(cache=False)
def align_before_marker(source,target,params,record,pivot_time_scale):
    """Turn in the open, then approach the marker on a continuous path."""
    x,y,heading=source
    bearing=math.atan2(target[1]-y,target[0]-x)
    yaw=params[-1][1]
    best=math.inf
    best_heading=heading
    for offset in (-1.2,-.8,-.4,0.,.4,.8,1.2):
        angle=bearing+offset
        delta=math.atan2(math.sin(angle-heading),math.cos(angle-heading))
        count=math.ceil(abs(delta)/.045)
        pivot_cost=abs(delta)/yaw*pivot_time_scale
        if not count or pivot_cost>=best:
            continue
        if not all_turn_poses_clear(x,y,heading,delta,count,params):
            continue
        cost,_=connector((x,y,angle),target,params,False)
        if cost+pivot_cost < best:
            best=cost+pivot_cost
            best_heading=angle
    if not record or not math.isfinite(best):
        return best,np.empty((0,5))
    delta=math.atan2(math.sin(best_heading-heading),math.cos(best_heading-heading))
    count=math.ceil(abs(delta)/.045)
    _,curve=connector((x,y,best_heading),target,params,True)
    rows=np.empty((count+len(curve),5))
    for i in range(count):
        rows[i]=(x,y,heading+(i+1)*delta/count,0.,math.copysign(yaw,delta))
    rows[count:]=curve
    return best,rows


@njit(cache=False)
def all_turn_poses_clear(x,y,heading,delta,count,params):
    for i in range(count):
        if not pose_clear(x,y,heading+(i+1)*delta/count,3,*params[:-1]):
            return False
    return True


@njit(cache=False)
def bottle_link(source,target,params,record,allow_pivot,pivot_time_scale=1.,marker_destination=False):
    best,rows=connector(source,target,params,record)
    if allow_pivot:
        cost,other=pivot_link(source,target,params,record)
        straight=math.hypot(target[0]-source[0],target[1]-source[1])/params[-1][0]
        cost=straight+(cost-straight)*pivot_time_scale
        if cost<best:best,rows=cost,other
        if marker_destination:
            cost,other=align_before_marker(source,target,params,record,pivot_time_scale)
            if cost<best:return cost,other
    return best,rows
