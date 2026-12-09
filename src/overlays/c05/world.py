"""Static field, planar poses, perception geometry and persistent bottle tracks (SI units)."""
import json
import math as m
from dataclasses import dataclass
from pathlib import Path
from statistics import median

FIELD=json.loads(Path(__file__).with_name("field.json").read_text())
POINTS={"blue":1,"red":2,"yellow":3,"green":3}
def clamp(x,lo,hi): return max(lo,min(hi,x))
def wrap(a): return m.atan2(m.sin(a),m.cos(a))

@dataclass(frozen=True)
class Pose:
    x:float
    y:float
    a:float
    def xy(self,f,l):
        c,s=m.cos(self.a),m.sin(self.a)
        return self.x+c*f-s*l,self.y+s*f+c*l

def start(name="right"):
    x,y,deg=FIELD["starts"][name]
    return Pose(x,y,m.radians(deg))

def advance(p,v,w,dt):
    half=w*dt/2
    d=v*dt*(m.sin(half)/half if abs(half)>1e-6 else 1.)
    return Pose(p.x+d*m.cos(p.a+half),p.y+d*m.sin(p.a+half),wrap(p.a+2*half))

def segment_distance(x,y,seg):
    a,b,c,d=seg
    dx,dy=c-a,d-b
    t=clamp(((x-a)*dx+(y-b)*dy)/(dx*dx+dy*dy),0,1)
    return m.hypot(x-a-t*dx,y-b-t*dy)

def crosses_box(seg,p,front,rear,side):
    # Clip the field segment against a rotated body-aligned rectangle.
    ax,ay,bx,by=seg
    co,si=m.cos(p.a),m.sin(p.a)
    a=(ax-p.x)*co+(ay-p.y)*si
    b=-(ax-p.x)*si+(ay-p.y)*co
    dx=(bx-ax)*co+(by-ay)*si
    dy=-(bx-ax)*si+(by-ay)*co
    low,high=0.,1.
    for val,slope,lo,hi in [(a,dx,-rear,front),(b,dy,-side,side)]:
        if abs(slope)<1e-8:
            if val<lo or val>hi: return False
        else:
            t1,t2=(lo-val)/slope,(hi-val)/slope
            low,high=max(low,min(t1,t2)),min(high,max(t1,t2))
            if high<low: return False
    return True

@dataclass(frozen=True)
class Geometry:
    front:float=.062
    rear:float=.110
    body_half:float=.091
    plate_half:float=.108
    hit_half:float=.070
    margin:float=.004
    wheel_cap_mps:float=.20
    def clear(self,p,planning_pad=0.):
        edge=.028+self.margin+planning_pad
        if not (edge<p.x<FIELD['width']-edge and edge<p.y<FIELD['height']-edge): return False
        return self.clear_obstacles(p, planning_pad)

    def clear_obstacles(self,p,planning_pad=0.):
        cx,cy,r=FIELD['circle']
        if m.hypot(cx-p.x,cy-p.y)<r+.014+self.margin+planning_pad: return False
        for seg in FIELD['walls']:
            if segment_distance(p.x,p.y,seg)<.020+self.margin+planning_pad: return False
        # Obstacle-zone access must go through the opening including both plate ends.
        pad=FIELD['black_line_width']/2+self.margin
        reach=m.hypot(max(self.rear,self.front)+pad,max(self.plate_half,self.body_half)+pad)
        for seg in FIELD['gate_walls']:
            distance=segment_distance(p.x,p.y,seg)
            if distance>max(reach,.02+self.margin+planning_pad): continue
            if seg[0]==seg[2]:
                # Painted side boundary. The axle cannot cross it. A plate corner may overhang.
                if distance<.02+self.margin+planning_pad: return False
                # Check the corner of the opening itself as a full-width bottleneck.
                mouth_y=min(FIELD["gates"],key=lambda gate:abs(gate["mouth"][0]-seg[0]))["mouth"][1]
                seg=(seg[0],mouth_y,seg[0],mouth_y)
            if crosses_box(seg,p,self.front+pad,self.rear+pad,self.body_half+pad): return False
            # The widened strip lies on the nose; the rear corners belong to the narrower chassis.
            if crosses_box(seg,p,self.front+pad,-self.front+.008+pad,self.plate_half+pad): return False
        return True
    def fully_outside(self, pose, polygon, paint_half):
        """Test separation of both chassis and front plate from a convex region."""
        shapes = ((-self.rear,self.front,self.body_half),
                  (self.front-.008,self.front,self.plate_half))
        edges = list(zip(polygon,polygon[1:]+polygon[:1]))
        axes = [(m.cos(pose.a),m.sin(pose.a)),(-m.sin(pose.a),m.cos(pose.a))]
        for a,b in edges:
            dx,dy = b[0]-a[0],b[1]-a[1]
            length = m.hypot(dx,dy)
            axes.append((-dy/length,dx/length))
        for back,front,side in shapes:
            corners = [pose.xy(f,l) for f in (back,front) for l in (-side,side)]
            for nx,ny in axes:
                body = [x*nx+y*ny for x,y in corners]
                field = [x*nx+y*ny for x,y in polygon]
                if min(body)>max(field)+paint_half+1e-9 or max(body)<min(field)-paint_half-1e-9:
                    break
            else:
                return False
        return True

    def outside_field(self, pose):
        w,h = FIELD['width'],FIELD['height']
        return self.fully_outside(pose,[(0.,0.),(w,0.),(w,h),(0.,h)],FIELD['black_line_width']/2)

    def touched(self,p,x,y,previous=None):
        # Bottle centre enters a swept empirical contact strip in front of the axle.
        c,s=m.cos(p.a),m.sin(p.a)
        dx,dy=x-p.x,y-p.y
        f,l=dx*c+dy*s,-dx*s+dy*c
        return abs(l)<=self.hit_half and abs(f-self.front)<=.022

def diamond_half_diagonals(zone):
    horizontal = FIELD['diamond_half_diagonal']
    vertical = FIELD.get('diamond_vertical_half_diagonals')
    return horizontal, horizontal if vertical is None else vertical[zone]

def diamond_vertices(zone):
    measured = FIELD.get('diamond_vertices_xy_m')
    if measured and measured[zone] is not None:
        return tuple(tuple(point) for point in measured[zone])
    x,y = FIELD['diamonds'][zone]
    dx,dy = diamond_half_diagonals(zone)
    return ((x+dx,y),(x,y+dy),(x-dx,y),(x,y-dy))

def diamond_contains(zone, x, y, pad=0.):
    measured = FIELD.get('diamond_vertices_xy_m')
    if measured and measured[zone] is not None:
        vertices = diamond_vertices(zone)
        for (ax,ay),(bx,by) in zip(vertices,vertices[1:]+vertices[:1]):
            dx,dy = bx-ax,by-ay
            if dx*(y-ay)-dy*(x-ax) < -pad*m.hypot(dx,dy):
                return False
        return True
    cx, cy = FIELD['diamonds'][zone]
    horizontal, vertical = diamond_half_diagonals(zone)
    return abs(x-cx)/(horizontal+pad) + abs(y-cy)/(vertical+pad) <= 1.

def in_diamond(x,y):
    return any(diamond_contains(zone, x, y) for zone in range(len(FIELD['diamonds'])))

def near_black(x,y,margin):
    if min(x,y,FIELD['width']-x,FIELD['height']-y)<margin: return True
    cx,cy,r=FIELD['circle']
    return abs(m.hypot(x-cx,y-cy)-r)<margin or any(segment_distance(x,y,s)<margin for s in FIELD['walls']+FIELD['gate_walls'])

def ir_block(p,v,w,active,geometry,probe_xy):
    # An edge observation only interrupts motion that approaches a mapped unsafe pose.
    points=[p.xy(*q) for flag,q in zip(active,probe_xy) if flag]
    margin = .085
    if not any(
        min(x, y, FIELD['width']-x, FIELD['height']-y) < margin
        or (not in_diamond(x,y) and near_black(x,y,margin))
        for x,y in points
    ): return False
    return any(not geometry.clear(advance(p,v,w,t)) for t in (.10,.22,.36,.50))

def project(u,v,depths,intr,mount,p):
    vals=sorted(float(d) for d in depths if m.isfinite(d) and .20<d<4.0)
    if len(vals)<5: return None
    z=median(vals)
    if median(abs(d-z) for d in vals)>.065: return None
    fx,fy,cx,cy=intr
    right,down=(u-cx)*z/fx,(v-cy)*z/fy
    tx,ty,tz,pitch,yaw,roll,radius=mount
    cr,sr=m.cos(roll),m.sin(roll)
    right,down=right*cr-down*sr,right*sr+down*cr
    cp,sp=m.cos(pitch),m.sin(pitch)
    f,l=z*cp-down*sp,-right
    world_z=tz-z*sp-down*cp
    if not -.02<world_z<.38: return None
    scale=1+radius/max(.01,m.hypot(f,l))
    f,l=f*scale,l*scale
    co,si=m.cos(yaw),m.sin(yaw)
    return p.xy(tx+co*f-si*l,ty+si*f+co*l)

@dataclass
class Bottle:
    id:int
    color:str
    x:float
    y:float
    seen:int=1
    last:float=0
    attempted:float=-100.
    state:str="standing"
    upright_count:int=0
    weight:float=1.
    view_xy:tuple=None
    views:int=1
    zone:int=None
    fixed:bool=False

class World:
    def __init__(self, fixed_yellow_centers=False):
        self.tracks = []
        self.contact_start = {}
        if fixed_yellow_centers:
            for zone, (x, y) in enumerate(FIELD["diamonds"]):
                self.tracks.append(Bottle(
                    len(self.tracks), "yellow", x, y, seen=2, zone=zone, fixed=True
                ))
    def observe(self,observations,stamp,observer=None):
        used=set(); zone_hits={}; free=[]
        for color,x,y in observations:
            if color not in POINTS or not (0<x<FIELD['width'] and 0<y<FIELD['height']): continue
            if color=="yellow":
                options=[(m.hypot(x-a,y-b),i) for i,(a,b) in enumerate(FIELD["diamonds"])
                         if diamond_contains(i, x, y, .035)]
            elif color=="green":
                options=[]
                for i,gate in enumerate(FIELD["gates"]):
                    x0,y0,x1,y1=gate["bounds"]
                    if x0-.025<=x<=x1+.025 and y0-.025<=y<=y1+.025:
                        options.append((m.hypot(x-(x0+x1)/2,y-(y0+y1)/2),i))
            else:
                free.append((color,x,y,None)); continue
            if not options:continue
            dist,zone=min(options); key=(color,zone)
            existing=next((b for b in self.tracks if (b.color,b.zone)==key),None)
            if existing:dist=m.hypot(x-existing.x,y-existing.y)
            if key not in zone_hits or dist<zone_hits[key][0]:
                zone_hits[key]=(dist,color,x,y,zone)
        for color,x,y,zone in free+[v[1:] for v in zone_hits.values()]:
            opts=[b for b in self.tracks if b.color==color and b.id not in used
                  and ((zone is not None and b.zone==zone) or m.hypot(x-b.x,y-b.y)<.135)]
            d=m.hypot(x-observer.x,y-observer.y) if observer else 1.
            weight=1/max(.42,d)**2
            if opts:
                b=min(opts,key=lambda b:m.hypot(b.x-x,b.y-y))
                independent=observer is not None and (b.view_xy is None or m.hypot(observer.x-b.view_xy[0],observer.y-b.view_xy[1])>=.055)
                if independent:
                    b.views+=1; b.view_xy=(observer.x,observer.y)
                fresh=weight if independent else .22*weight
                # Limit the leverage of near-association-radius outliers.
                residual=m.hypot(x-b.x,y-b.y)
                fresh*=min(1.,.045/max(.001,residual))
                old=min(b.weight,8.)
                gain=fresh/(old+fresh)
                if not b.fixed:
                    b.x+=gain*(x-b.x); b.y+=gain*(y-b.y)
                b.weight=old+fresh; b.seen+=1; b.last=stamp
                if b.state=="attempted" and stamp-b.attempted>1.5:
                    b.upright_count+=1
                    if b.upright_count>=2: b.state="standing"
            else:
                b=Bottle(len(self.tracks),color,x,y,last=stamp,weight=weight,zone=zone,view_xy=(observer.x,observer.y) if observer else None); self.tracks.append(b)
            used.add(b.id)
    def sweep(self,p,t,g):
        for b in self.tracks:
            if b.state!="standing" or b.seen<2:
                self.contact_start.pop(b.id,None)
                continue
            contact=self.contact_start.get(b.id)
            co,si=m.cos(p.a),m.sin(p.a)
            dx,dy=b.x-p.x,b.y-p.y
            forward=dx*co+dy*si
            lateral=-dx*si+dy*co
            if b.fixed:
                from .yellow_contact import LATERAL_LIMIT, PUSH_M
                # An odometry-only pass must carry the centre of the nose past
                # the bottle. A glancing pass or a stop before the push stays pending.
                close = abs(lateral) <= min(g.hit_half, LATERAL_LIMIT)
                if not close:
                    self.contact_start.pop(b.id, None)
                elif contact is None and g.front <= forward <= g.front + .022:
                    self.contact_start[b.id] = (p.xy(g.front,0.),p.a,0.)
                elif contact is not None and g.front-.12 <= forward <= g.front-PUSH_M:
                    b.state = "attempted"
                    b.attempted = t
                    b.upright_count = 0
                    self.contact_start.pop(b.id, None)
                elif contact is not None and not g.front-.12 <= forward <= g.front+.022:
                    self.contact_start.pop(b.id,None)
                continue
            if contact is None:
                if g.touched(p,b.x,b.y):
                    self.contact_start[b.id]=(p.xy(g.front,lateral),p.a,lateral)
                continue
            origin,heading,offset=contact
            if abs(lateral)>g.hit_half or not g.front-.12<=forward<=g.front+.03:
                self.contact_start.pop(b.id)
                continue
            nose=p.xy(g.front,offset)
            stroke=(nose[0]-origin[0])*m.cos(heading)+(nose[1]-origin[1])*m.sin(heading)
            if stroke>=.012:
                b.state="attempted"; b.attempted=t; b.upright_count=0
                self.contact_start.pop(b.id)
    def targets(self): return [b for b in self.tracks if b.seen>=2 and b.state=="standing"]
