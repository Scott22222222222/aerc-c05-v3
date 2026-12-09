"""Offline comparison of physical turn approaches. It has no robot interface."""
from dataclasses import asdict, dataclass
from datetime import datetime, timedelta
from itertools import pairwise
import json
import math
from pathlib import Path
import sys

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "work" / "v3-survey-integration"))
from c05.live import FieldGeometry
from c05.world import FIELD, Pose, wrap

AXLE = .16
WHEEL_CAP = .20
LINEAR_CAP = .18
TURN_CAP = .38
FRONT = .11
PLATE_HALF = .11
RADIUS = .034
POSITION_MARGIN = .03
OVERLAP = .025
GEOM = FieldGeometry(front=FRONT, rear=.13, body_half=.11, plate_half=PLATE_HALF,
                     central_footprint=True, allow_partial_perimeter=True)
SOURCES = HERE.parent / "C05-Recordings" / "YOLO"


@dataclass(frozen=True)
class Speeds:
    forward: float
    angular: float

    def wheels(self, linear, angular):
        delta = angular * AXLE / 2
        return linear - delta, linear + delta

    def for_curve(self, curvature):
        return min(self.forward, self.angular / max(abs(curvature), 1e-9),
                   WHEEL_CAP / (1 + AXLE * abs(curvature) / 2))


def rows_for(name):
    return [row for line in (SOURCES / name / "dashboard.jsonl").read_text(encoding="utf-8-sig").splitlines()
            if (row := json.loads(line))["data"].get("phase") == "running"
            and (row["data"].get("route") or {}).get("pose")]


def time_of(row):
    return datetime.fromisoformat(row["utc"].rstrip("Z"))


def estimate_speeds(runs):
    straight, turning, pivot, outer = [], [], [], []
    for rows in runs.values():
        for u, v in pairwise(rows):
            pa, pb = (r["data"]["route"]["pose"] for r in (u, v))
            dt = (time_of(v) - time_of(u)).total_seconds()
            if not .7 <= dt <= 1.6:
                continue
            dyaw = wrap(pb[2] - pa[2])
            heading = pa[2] + dyaw / 2
            linear = ((pb[0]-pa[0])*math.cos(heading) + (pb[1]-pa[1])*math.sin(heading))/dt
            angular = abs(dyaw / dt)
            if linear > .06 and angular < .10:
                straight.append(linear)
            if angular >= .12 and linear >= .035:
                turning.append(angular)
                outer.append(linear + angular * AXLE / 2)
            if angular >= .12 and abs(linear) < .035:
                pivot.append(angular)
    def summary(samples):
        return dict(samples=len(samples), median=float(np.median(samples)),
                    p85=float(np.quantile(samples, .85)))
    evidence = {name: summary(samples) for name, samples in
                (("straight_mps", straight), ("moving_turn_rad_s", turning),
                 ("pivot_rad_s", pivot), ("moving_outer_wheel_mps", outer))}
    pace = Speeds(min(LINEAR_CAP, evidence["straight_mps"]["p85"]),
                  min(TURN_CAP, evidence["moving_turn_rad_s"]["p85"]))
    return pace, min(TURN_CAP, evidence["pivot_rad_s"]["p85"]), evidence


def bearing(a, b):
    return math.atan2(b[1] - a.y, b[0] - a.x)


def viable(poses, obstacles):
    for p in poses:
        if not GEOM.clear(p, .008):
            return False
        for x, y in obstacles:
            dx, dy = x-p.x, y-p.y
            c, s = math.cos(p.a), math.sin(p.a)
            forward, side = dx*c+dy*s, -dx*s+dy*c
            if math.hypot(max(-.13-forward, forward-FRONT, 0),
                          max(abs(side)-PLATE_HALF, 0)) < RADIUS + POSITION_MARGIN:
                return False
    return True


def straight(a, b, pace):
    length = math.hypot(b.x-a.x, b.y-a.y)
    n = max(1, math.ceil(length/.012))
    poses = [Pose(a.x+(b.x-a.x)*i/n, a.y+(b.y-a.y)*i/n, b.a) for i in range(n+1)]
    seconds = length/pace.forward
    return poses, seconds, pace.forward, [seconds*i/n for i in range(n+1)]


def pivot_route(a, b, pace, pivot_rate):
    heading = bearing(a, (b.x, b.y))
    first = wrap(heading-a.a)
    last = wrap(b.a-heading)
    def pivot(p, change):
        steps = max(1, math.ceil(abs(change)/.04))
        return [Pose(p.x, p.y, wrap(p.a+change*i/steps)) for i in range(steps+1)]
    travel, seconds, wheel, times = straight(a, Pose(b.x, b.y, heading), pace)
    head, tail = pivot(a, first), pivot(travel[-1], last)
    t0, t1 = abs(first)/pivot_rate, abs(last)/pivot_rate
    timeline = [t0*i/(len(head)-1) for i in range(len(head))]
    timeline += [t0+t for t in times]
    timeline += [t0+seconds+t1*i/(len(tail)-1) for i in range(len(tail))]
    return (head + travel + tail, seconds+t0+t1, max(wheel, pivot_rate*AXLE/2), timeline)


def curve(a, b, pace, arm):
    origin = np.array([a.x, a.y])
    end = np.array([b.x, b.y])
    dist = float(np.linalg.norm(end-origin))
    if dist < .04:
        return None
    u = origin + dist*arm*np.array([math.cos(a.a), math.sin(a.a)])
    v = end - dist*arm*np.array([math.cos(b.a), math.sin(b.a)])
    n = max(22, math.ceil(dist/.011))
    t = np.linspace(0,1,n+1)[:,None]
    r = 1-t
    xy = r**3*origin+3*r*r*t*u+3*r*t*t*v+t**3*end
    derivative = 3*r*r*(u-origin)+6*r*t*(v-u)+3*t*t*(end-v)
    second = 6*r*(v-2*u+origin)+6*t*(end-2*v+u)
    length = np.linalg.norm(derivative,axis=1)
    if np.min(length) < .02:
        return None
    curvature = (derivative[:,0]*second[:,1]-derivative[:,1]*second[:,0])/length**3
    speed = np.array([pace.for_curve(k) for k in curvature])
    if min(speed) < .035:
        return None
    peak = max(max(map(abs,pace.wheels(l,k*l))) for l,k in zip(speed,curvature))
    head = np.arctan2(derivative[:,1],derivative[:,0])
    poses = [Pose(float(x),float(y),float(h)) for (x,y),h in zip(xy,head)]
    timeline = np.r_[0.,np.cumsum((length[:-1]/speed[:-1]+length[1:]/speed[1:])/(2*n))]
    return poses, float(timeline[-1]), peak, timeline.tolist()


def legs(start, target, pace, pivot_rate, allow_curve, allow_offset, obstacles):
    direct = bearing(start, target)
    # Each candidate holds a straight final approach so the nose, rather than a flank,
    # reaches the near side. Position uncertainty must still leave plate overlap.
    offsets = (0, -.04, .04, -.065, .065) if allow_offset else (0,)
    headings = (0, -15, 15, -30, 30, -45, 45) if allow_curve else (0,)
    options = []
    for delta in headings:
        h = wrap(direct+math.radians(delta))
        c, s = math.cos(h), math.sin(h)
        for offset in offsets:
            if abs(offset)+POSITION_MARGIN > PLATE_HALF-.01:
                continue
            x, y = target[0]+offset*s, target[1]-offset*c
            staging = Pose(x-(FRONT+RADIUS+.105)*c, y-(FRONT+RADIUS+.105)*s, h)
            finish = Pose(x-(FRONT+RADIUS-OVERLAP)*c, y-(FRONT+RADIUS-OVERLAP)*s, h)
            final, final_s, final_wheel, final_times = straight(staging,finish,pace)
            if not viable(final, obstacles):
                continue
            base = (("pivot", pivot_route(start,staging,pace,pivot_rate)),)
            if allow_curve:
                base += tuple(("curve", curve(start,staging,pace,arm)) for arm in (.24,.4,.63))
            for kind, leg in base:
                if leg is None:
                    continue
                path, cost, wheel, times = leg
                if viable(path, obstacles+[target]):
                    options.append(dict(kind=kind, seconds=cost+final_s, offset=offset,
                                        heading_change_deg=delta, peak_wheel=max(wheel,final_wheel),
                                        end=finish, path=path+final[1:],
                                        timeline=times+[cost+t for t in final_times[1:]]))
    return options


def plan_pair(start, first, second, pace, pivot, variant, obstacles, cache):
    use_curve = variant != "pivot_center"
    cap = {"pivot_center":0., "curve_center":0., "curve_4cm":.04, "curve_offset":.065}[variant]
    def cached_legs(pose, target, avoid):
        key = pose, target, use_curve, tuple(avoid)
        if key not in cache:
            cache[key] = legs(pose,target,pace,pivot,use_curve,use_curve,avoid)
        return [leg for leg in cache[key] if abs(leg["offset"]) <= cap]
    initial = cached_legs(start, first, obstacles+[second])
    # Preserve alternatives with differing exits. Repeated cubic arms do not consume beam slots.
    by_exit = {}
    for leg in sorted(initial,key=lambda leg:leg["seconds"]):
        by_exit.setdefault((leg["offset"],leg["heading_change_deg"]),leg)
    best = None
    exits = list(by_exit.values())
    # Retain the same centered exits when offsets add candidates.
    centered = [leg for leg in exits if leg["offset"] == 0]
    side4 = [leg for leg in exits if abs(leg["offset"]) == .04]
    side65 = [leg for leg in exits if abs(leg["offset"]) == .065]
    for one in centered + side4[:8] + side65[:8]:
        tail = cached_legs(one["end"],second,obstacles)
        if not tail:
            continue
        two = min(tail,key=lambda leg:leg["seconds"])
        cost = one["seconds"]+two["seconds"]
        if best is None or cost < best["seconds"]:
            best = dict(seconds=cost, legs=[one,two])
    if best is None:
        return None
    best["legs"] = [dict(leg, end=asdict(leg["end"]), path=[asdict(p) for p in leg["path"]])
                    for leg in best["legs"]]
    return best


def contact_under_error(plan, targets):
    hits = []
    for leg,target in zip(plan["legs"],targets):
        end = leg["end"]
        c, s = math.cos(end["a"]), math.sin(end["a"])
        tests = []
        for along in (-.03,0,.03):
            for across in (-.03,0,.03):
                bx,by = target[0]+c*along-s*across,target[1]+s*along+c*across
                touched = False
                for pose in leg["path"]:
                    dx,dy = bx-pose["x"],by-pose["y"]
                    co,si = math.cos(pose["a"]),math.sin(pose["a"])
                    u,v = dx*co+dy*si,-dx*si+dy*co
                    if math.hypot(max(FRONT-.008-u,u-FRONT,0),max(abs(v)-PLATE_HALF,0)) <= RADIUS:
                        touched = True
                        break
                tests.append(dict(along_cm=round(along*100), across_cm=round(across*100), contact=touched))
        hits.append(tests)
    return hits


def cases_for(runs):
    # Measured same-layout positions are replay reference only.
    ref = json.loads((HERE.parent/"C05-six-runs-share-20261209"/"bottle-coordinates.json").read_text(encoding="utf-8-sig"))
    locations = {t["id"]:(t["x_cm"]/100,t["y_cm"]/100) for t in ref["bottles"]}
    output = []
    for name, rows in runs.items():
        if "193245" not in name and "200221" not in name and "200937" not in name:
            continue
        events = {}
        for idx, row in enumerate(rows):
            for t in row["data"]["route"].get("tracks",[]):
                if t.get("survey_id") in locations and t["attempted"] > 0:
                    events.setdefault(t["survey_id"],(idx,t["attempted"]))
        for (bottle,(idx,t1)), (next_bottle,(_,t2)) in pairwise(sorted(events.items(),key=lambda x:x[1][1])):
            if idx < 2 or t2-t1 > 14:
                continue
            start = Pose(*rows[idx-2]["data"]["route"]["pose"])
            if not .27 <= math.hypot(start.x-locations[bottle][0],start.y-locations[bottle][1]) <= .65:
                continue
            output.append((name,bottle,next_bottle,start,locations[bottle],locations[next_bottle]))
    return output, [locations["P05"],locations["P22"]]


def evidence_sheet(name, rows):
    from PIL import Image, ImageDraw
    wanted = {1018,1019,1021,1017,1023,1001}
    seen = {}
    for row in rows:
        for t in row["data"]["route"].get("tracks",[]):
            if t["id"] in wanted and t["attempted"] > 0:
                seen.setdefault(t["id"],time_of(row))
    shots = [(datetime.strptime(p.stem.split("_")[1],"%Y%m%dT%H%M%S%fZ"),p)
             for p in sorted((SOURCES/name).glob("*.jpg"))]
    canvas = Image.new("RGB", (1180, max(1,len(seen))*155), "white")
    draw = ImageDraw.Draw(canvas)
    for i,(target,stamp) in enumerate(seen.items()):
        for j,delta in enumerate((-2.4,-1.65,-.9,-.15,.6)):
            moment = stamp+timedelta(seconds=delta)
            taken,p = min(shots,key=lambda item:abs((item[0]-moment).total_seconds()))
            with Image.open(p) as img:
                img.thumbnail((230,130))
                x,y = j*236,i*155
                canvas.paste(img,(x,y+21))
            draw.text((x+3,y+3), f"P{target-1000:02}   {(taken-stamp).total_seconds():+.2f}s   #{p.name[:6]}", fill="black")
    canvas.save(HERE/"camera-evidence.jpg",quality=90)


def render_comparison(cases, medians):
    from PIL import Image, ImageDraw
    case = max(cases, key=lambda row: row["plans"]["curve_center"]["seconds"] -
                                      row["plans"]["curve_offset"]["seconds"])
    image = Image.new("RGB",(920,590),"#f5f7fa")
    draw = ImageDraw.Draw(image)
    def xy(x, y):
        return 100+x*200, 474-y*200
    draw.rectangle((*xy(0,2),*xy(3.6,0)),fill="white",outline="#1c2938",width=2)
    cx,cy,r=FIELD["circle"]
    draw.ellipse((*xy(cx-r,cy+r),*xy(cx+r,cy-r)),fill="#2b3848")
    for x,y,u,v in FIELD["walls"]+FIELD["gate_walls"]:
        draw.line((xy(x,y),xy(u,v)),fill="#2b3848",width=4)
    draw.text((100,29),f'Local replay  |  {case["first"]} to {case["second"]}  |  {case["run"][:15]}',
              fill="#1c2938",font_size=20)
    for i,(name,label,color) in enumerate((
        ("pivot_center","Pivot / center","#858da0"),
        ("curve_center","Rolling / center","#2d66ca"),
        ("curve_offset","Rolling / optional offset","#168365"),
    )):
        plan = case["plans"][name]
        for leg in plan["legs"]:
            points = [xy(p["x"],p["y"]) for p in leg["path"]]
            draw.line(points,fill=color,width=4)
        y = 489+i*28
        draw.line((100,y+7,125,y+7),fill=color,width=4)
        draw.text((134,y),f'{label}   {plan["seconds"]:.2f} s in this example   |   '
                         f'{medians[name]:.2f} s median across matched examples',fill="#1c2938",font_size=15)
    for name,(x,y) in zip((case["first"],case["second"]),case["bottle_xy"]):
        xp,yp=xy(x,y)
        draw.ellipse((xp-7,yp-7,xp+7,yp+7),fill="#ecab38",outline="#542e17")
        draw.text((xp+10,yp-11),name,fill="#1c2938",font_size=14)
    image.save(HERE/"route-comparison.png")


def main():
    cohort = json.loads((HERE.parent/"C05-turn-handoff"/"results.json").read_text())
    runs = {name:rows_for(name) for name in cohort["selected"]}
    speed,pivot,evidence = estimate_speeds(runs)
    cases,obstacles = cases_for(runs)
    results = []
    variants = ("pivot_center","curve_center","curve_4cm","curve_offset")
    for name,bottle,next_bottle,start,first,second in cases:
        cache = {}
        plans = {variant: plan_pair(start,first,second,speed,pivot,variant,obstacles,cache)
                 for variant in variants}
        for plan in plans.values():
            if plan is not None:
                plan["contact_under_error"] = contact_under_error(plan,(first,second))
        results.append(dict(run=name, first=bottle, second=next_bottle, start=asdict(start),
                            bottle_xy=[first,second], plans=plans))
    comparable = [case for case in results if all(case["plans"].values())]
    medians = {v:float(np.median([case["plans"][v]["seconds"] for case in comparable]))
               if comparable else None for v in variants}
    report = dict(simulation_only=True, empirical_odom_estimates=evidence,
                  settings=dict(speed=asdict(speed),pivot_rad_s=pivot,
                                wheel_limit_mps=WHEEL_CAP, lateral_uncertainty_m=POSITION_MARGIN),
                  case_count=len(cases), matched_count=len(comparable),
                  feasible={v:sum(case["plans"][v] is not None for case in results) for v in variants},
                  median_matched_pair_s=medians,
                  paired_median_savings_s={v:float(np.median([
                      case["plans"]["pivot_center"]["seconds"]-case["plans"][v]["seconds"]
                      for case in comparable])) if comparable else None for v in variants[1:]},
                  offset_strict_improvement=sum(
                      case["plans"]["curve_offset"]["seconds"]+.05 < case["plans"]["curve_center"]["seconds"]
                      for case in comparable),
                  geometric_trials={v:dict(
                      successful=sum(test["contact"] for case in comparable
                                     for leg in case["plans"][v]["contact_under_error"] for test in leg),
                      count=len(comparable)*18)
                      for v in variants},
                  verified_knockdowns=None, results=results)
    (HERE/"simulation.json").write_text(json.dumps(report,indent=2,allow_nan=False)+"\n",encoding="utf-8")
    name = next(name for name in runs if "200937" in name)
    evidence_sheet(name,runs[name])
    if comparable:
        render_comparison(comparable,medians)
    from render_replay import render
    render(HERE, FIELD, report)
    print(json.dumps({k:v for k,v in report.items() if k!="results"},indent=2))


if __name__ == "__main__":
    main()
