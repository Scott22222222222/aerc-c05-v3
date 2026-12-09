"""Compare routes using the existing kinematic driver and field geometry."""
import json
import pickle
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
BASELINE = ROOT / 'work/v3-survey-integration'
OUTPUT = ROOT / 'outputs/C05-lower-opening-local'
sys.path.insert(0, str(BASELINE))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import check_survey_course as bench
from c05.planner import Step
from c05.survey_course import SurveyPlanner, SurveyWorld, measured_bottles, read_route, route_data
from c05.world import POINTS

resource = json.loads((ROOT/'outputs/C05-survey-planner-20261209/resource.json').read_text(encoding='utf-8'))
bottles = measured_bottles(bench.REFERENCE)
bottles_by_id = {b.id: b for b in bottles}
planner = SurveyPlanner(bench.G, .18, .38, bench.CFG['probe_xy_m'])
planner.link_costs = pickle.loads((BASELINE/'link-cache.pkl').read_bytes())
planner.prepare_guides()
origin = Step(bench.ORIGIN, 0., 0.)
existing = read_route(resource['initial_routes']['300'])
print('Comparing full-field routes', flush=True)
candidate = planner.plan_lower_opening(origin, bottles, 300., set())
assert candidate and candidate.key[1][:3] == (1021, 1017, 1024)
prefix = candidate.steps[:candidate.survey_ends[1024]+1]
assert all(b.p.x <= a.p.x+.002 for a,b in zip(prefix,prefix[1:]))

# Preserve the baseline follower unchanged and timestamp the same reviewed pass test.
OriginalPasses = bench.ReviewedPasses
class TimedPasses(OriginalPasses):
    instance = None

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        type(self).instance = self
        self.tick = 0
        self.times = {}

    def observe(self, pose):
        previous = self.passed.copy()
        super().observe(pose)
        for identifier in self.passed - previous:
            self.times[identifier] = round(self.tick*.05, 2)
        self.tick += 1

bench.ReviewedPasses = TimedPasses

def assess(route):
    sim = bench.simulate(route)
    times = TimedPasses.instance.times
    events = [dict(bottle=bottles_by_id[i].survey_id, color=bottles_by_id[i].color,
                   seconds=t, potential_points=POINTS[bottles_by_id[i].color])
              for i,t in sorted(times.items(), key=lambda row: row[1])]
    return dict(stop=sim['stop'], seconds=round(sim['seconds'],2),
                planned=[bottles_by_id[i].survey_id for i in route.key[1]],
                lower_yellow_seconds=times.get(1024), upper_yellow_seconds=times.get(1003),
                confirmed_simulated_passes=len(events),
                first_60_potential_points=sum(e['potential_points'] for e in events if e['seconds']<=60.),
                potential_points=sum(e['potential_points'] for e in events),
                pivot_seconds=sim['pivot_seconds'], events=events, frames=sim['frames'])

baseline_result, candidate_result = assess(existing), assess(candidate)
assert baseline_result['stop']=='complete'
assert candidate_result['stop']=='complete'
assert all(item['upper_yellow_seconds'] is not None for item in (baseline_result,candidate_result))
assert all(item['confirmed_simulated_passes']==len(item['planned']) for item in (baseline_result,candidate_result))
report = dict(scope='same full-field layout and controller; kinematic simulated passes, no physical knockdown or bonuses',
              baseline=baseline_result,candidate=candidate_result)
print('Comparing routes planned for the 60-second match', flush=True)
short_existing = read_route(resource['initial_routes']['60'])
short_candidate = planner.plan_lower_opening(origin, bottles, 55., set())
assert short_candidate and short_candidate.key[1][:3] == (1021, 1017, 1024)
report['match_60'] = dict(planning_budget_s=55, scoring_window_s=60,
                           baseline=assess(short_existing), candidate=assess(short_candidate))
assert all(row['seconds'] <= 60. for row in (report['match_60']['baseline'], report['match_60']['candidate']))
(OUTPUT/'comparison.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
(OUTPUT/'candidate-route.json').write_text(json.dumps(route_data(candidate),separators=(',',':')),encoding='utf-8')

rows=[]
world=SurveyWorld(bench.REFERENCE, rows.append)
p21=world.measured_positions[1021]
red='red'
world.observe([(red,p21[0]+.043,p21[1])],0.,bench.ORIGIN,camera_stamp=10.,update=False)
for frame in range(4):
    world.observe([(red,p21[0]+.043,p21[1])],frame+1.,bench.ORIGIN,camera_stamp=frame+11.)
world.observe([(red,p21[0]+.25,p21[1])],6.,bench.ORIGIN,camera_stamp=16.)
assert rows[0]['outcome']=='opening_observation'
assert abs(rows[0]['error_m']-.043)<1e-9
assert rows[-2]['outcome']=='position_corrected'
assert rows[-1]['outcome']=='outside_association_radius'
assert world.revision==1
(OUTPUT/'sample-coordinate-audit.jsonl').write_text(''.join(json.dumps(row)+chr(10) for row in rows),encoding='utf-8')
for name, data in report.items():
    if isinstance(data,dict) and name != 'match_60':
        print(name, json.dumps({k:v for k,v in data.items() if k not in ('events','frames')}),flush=True)
for name in ('baseline','candidate'):
    row=report['match_60'][name]
    print('match_60',name,json.dumps({k:v for k,v in row.items() if k not in ('events','frames')}),flush=True)