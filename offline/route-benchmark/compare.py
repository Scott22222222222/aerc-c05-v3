"""Locally compare a fixed westbound opening with several full-course continuations."""
import json
import math
from pathlib import Path
import pickle
import sys

ROOT=Path(__file__).resolve().parents[2]
REFERENCE=ROOT/'work/v3-survey-integration'
sys.path.insert(0,str(REFERENCE))
from c05.planner import Route, Step
from c05.rolling_batch import route_seconds
from c05.survey_course import SurveyPlanner, measured_bottles, read_route, route_data
from c05.world import POINTS
import check_survey_course as bench

OUT=ROOT/'outputs/C05-route-benchmark-v2'
PREVIOUS=json.loads((ROOT/'outputs/C05-lower-opening-local/comparison.json').read_text())
RESOURCE=json.loads((ROOT/'outputs/C05-survey-planner-20261209/resource.json').read_text())
OPENING=(1021,1017,1024)


class TimedPasses(bench.ReviewedPasses):
    last=None

    def __init__(self,*args,**kwargs):
        super().__init__(*args,**kwargs)
        type(self).last=self
        self.tick=0
        self.times={}

    def observe(self,pose):
        previous=set(self.passed)
        super().observe(pose)
        for i in self.passed-previous:
            self.times[i]=round(self.tick*.05,2)
        self.tick+=1


def join(first,second):
    if not second.contacts:
        return first
    if first.contacts & second.contacts or first.steps[-1]!=second.steps[0]:
        raise ValueError("Duplicate target or inconsistent segment junction")
    offset=len(first.steps)-1
    order=first.key[1]+second.key[1]
    route=Route(first.steps+second.steps[1:],('survey_full',order),
                first.contacts|second.contacts,first.score+second.score,tracked=True)
    route.survey_ends={**first.survey_ends,**{i:j+offset for i,j in second.survey_ends.items()}}
    route.survey_starts={**first.survey_starts,**{i:j+offset for i,j in second.survey_starts.items()}}
    route.survey_zones={**first.survey_zones,**second.survey_zones}
    route.survey_positions={**first.survey_positions,**second.survey_positions}
    return route


def measure(route, bottle_lookup):
    simulation=bench.simulate(route)
    times=TimedPasses.last.times
    scores={i:POINTS[bottle_lookup[i].color] for i in times}
    frames=simulation["frames"]
    prefix_end=times.get(1024,0)
    running_min=frames[0][1] if frames else 0.
    return_x=0.
    for t,x,*_ in frames:
        if t>prefix_end:
            break
        running_min=min(x,running_min)
        return_x=max(x-running_min,return_x)
    if simulation['stop']!='complete' or set(times)!=route.contacts:
        return None
    return dict(seconds=round(simulation["seconds"],2),lower=times.get(1024),upper=times.get(1003),
                points=sum(scores.values()),points60=sum(scores[i] for i,t in times.items() if t<=60),
                opening_eastward_m=round(return_x,3),pivot_seconds=simulation["pivot_seconds"],
                contacts=len(times),order=[bottle_lookup[i].survey_id for i in route.key[1]],
                path=[[round(s.p.x,4),round(s.p.y,4)] for s in route.steps],
                events=[dict(id=bottle_lookup[i].survey_id,t=t,points=scores[i])
                        for i,t in sorted(times.items(),key=lambda kv:kv[1])])


def options(planner, state, bottles):
    """Compare fixed opening plus an early scoring prefix and a clockwise finish."""
    prefix=planner.repair(state,bottles,OPENING,None)
    if prefix is None or prefix.key[1]!=OPENING:
        raise ValueError("No valid westbound opening at this pose")
    cost=route_seconds(state.p,prefix.steps,planner.yaw_limit)
    for window in (49,52,55,57,60,64,68,72,80,90):
        early=planner.plan(prefix.steps[-1],bottles,window-cost,prefix.contacts,minimum_sector=1)
        if not early.contacts:
            continue
        route=join(prefix,early)
        end_zone=max(1,early.survey_zones[early.key[1][-1]])
        finish=planner.plan(route.steps[-1],bottles,300,route.contacts,minimum_sector=end_zone)
        route_end=join(route,finish)
        yield window,route,route_end
        # One final downward sweep from the already-completed upper-right sector.
        # Compare this against stopping there; do not revisit the left half.
        right_lower={1018,1019}
        if 1003 in route_end.contacts and max(route_end.survey_zones.values())==3:
            omit={b.id for b in bottles if b.id not in right_lower} | route_end.contacts
            final=planner.plan(route_end.steps[-1],bottles,25,omit,minimum_sector=0)
            if final.contacts:
                yield f'{window}+right-return',route,join(route_end,final)


def main():
    bench.ReviewedPasses=TimedPasses
    bottles=measured_bottles(bench.REFERENCE)
    by_id={b.id:b for b in bottles}
    planner=SurveyPlanner(bench.G,.18,.38,bench.CFG["probe_xy_m"])
    planner.link_costs=pickle.loads((REFERENCE/"link-cache.pkl").read_bytes())
    planner.prepare_guides()
    state=Step(bench.ORIGIN,0.,0.)
    base=measure(read_route(RESOURCE["initial_routes"]["300"]),by_id)
    match_base=measure(read_route(RESOURCE["initial_routes"]["60"]),by_id)
    choices=[]
    short_choices=[]
    OUT.mkdir(exist_ok=True)
    for window,short,full in options(planner,state,bottles):
        result=measure(full,by_id)
        match=measure(short,by_id)
        if result and result["upper"] is not None and result["opening_eastward_m"]<=.015:
            choices.append((window,full,result))
        if match and match["upper"] is not None and match["seconds"]<=60 and match["opening_eastward_m"]<=.015:
            short_choices.append((window,short,match))
        print(window,"full",summary(result),"match",summary(match),flush=True)

    if not choices:
        raise RuntimeError("No full-field candidate completed validation")
    # Keep only results that beat the current full-run 60-second points and upper yellow time.
    stronger=[row for row in choices if row[2]["points60"]>base["points60"]
              and row[2]["upper"]<=60. and row[2]["seconds"]<base["seconds"]]
    if not stronger:
        raise RuntimeError("No candidate improved all three practice metrics")
    window,route,selected=max(stronger,key=lambda row:(row[2]["points60"],-row[2]["upper"],row[2]["points"],-row[2]["seconds"]))
    practice=dict(window_s=window,metrics=selected)
    match_report=None
    if short_choices:
        cutoff,short,scored=max(short_choices,key=lambda row:(row[2]["points60"],-row[2]["upper"],-row[2]["seconds"]))
        match_report=dict(window_s=cutoff,metrics=scored)
        (OUT/"match-candidate-route.json").write_text(json.dumps(route_data(short)),encoding="utf-8")
    result=dict(baseline=base,previous_local={k:PREVIOUS["candidate"][k] for k in
                    ("seconds","upper_yellow_seconds","potential_points","first_60_potential_points")},
                practice=practice,match_baseline=match_base, match=match_report,
                alternatives=[dict(window_s=w,**summary(item)) for w,_,item in choices],
                references=bench.REFERENCE["bottles"],score_basis="kinematic pass events, no knockdowns or bonuses")
    (OUT/"comparison.json").write_text(json.dumps(result,indent=2),encoding="utf-8")
    (OUT/"practice-candidate-route.json").write_text(json.dumps(route_data(route)),encoding="utf-8")
    print("selected",window,summary(selected),"baseline",summary(base),flush=True)
    print("selected match",summary(match_report["metrics"]) if match_report else None,flush=True)


def summary(row):
    return {k:v for k,v in row.items() if k not in ("path","events","order")} if row else None


if __name__=="__main__":
    main()