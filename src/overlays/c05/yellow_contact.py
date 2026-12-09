"""Centered approach and straight push for bottles at known diamond centers."""
import math

from .curves import hermite
from .planner import Route, Step
from .world import FIELD, Pose, crosses_box, wrap

LATERAL_LIMIT = .018
PUSH_M = .036
APPROACH_M = .045
CLEARANCE_M = .006

def centered_clear(pose, geometry):
    if not geometry.clear(pose, CLEARANCE_M):
        return False
    side=max(geometry.body_half,geometry.plate_half)
    corners=(pose.xy(f,l) for f in (-geometry.rear,geometry.front) for l in (-side,side))
    if not all(CLEARANCE_M<x<FIELD['width']-CLEARANCE_M
               and CLEARANCE_M<y<FIELD['height']-CLEARANCE_M for x,y in corners):
        return False
    return not any(crosses_box(line,pose,geometry.front+CLEARANCE_M,
                               geometry.rear+CLEARANCE_M,side+CLEARANCE_M)
                   for line in FIELD['walls']+FIELD['gate_walls'])

def marker_passage_clear(steps, probes):
    # Keep the probes outside the Guard's outer-line band, with room for pose error.
    pad = .065
    for step in steps:
        for probe in probes:
            px,py = step.p.xy(*probe)
            if min(px,py,FIELD['width']-px,FIELD['height']-py)<=pad:
                return False
    return True


def approach(state, bottle, geometry, cruise, *, exit_marker=False, marker_probes=None,
             exit_direction=None):
    pose=state.p
    if not centered_clear(pose,geometry):
        return None
    bearing=math.atan2(bottle.y-pose.y,bottle.x-pose.x)
    best=None
    turn_speed=min(cruise,.10)
    headings = (0.,-.16,.16,-.32,.32,-.50,.50,-.72,.72,-.95,.95)
    if marker_probes:
        headings += (-1.18,1.18,-1.42,1.42)
    for change in headings:
        heading=wrap(bearing+change)
        target=Pose(bottle.x,bottle.y,heading)
        in_x,in_y=target.xy(-geometry.front-APPROACH_M,0.)
        entry=Pose(in_x,in_y,heading)
        push=[]
        # Include stopping tolerance even when a practice run ends here.
        push_length=APPROACH_M+PUSH_M+.022
        samples=math.ceil(push_length/.009)
        for i in range(samples+1):
            x,y=entry.xy(i/samples*push_length,0.)
            push.append(Step(Pose(x,y,heading),cruise,0.))
        if not all(centered_clear(s.p,geometry) for s in push):
            continue
        if marker_probes and not marker_passage_clear(push,marker_probes):
            continue
        approaches = []
        for arm in (.28,.43,.61,.76):
            first=hermite((pose.x,pose.y,pose.a,arm),(in_x,in_y,heading,.40),geometry,turn_speed)
            if (first and all(centered_clear(s.p,geometry) for s in first)
                    and (not marker_probes or marker_passage_clear(first,marker_probes))):
                approaches.append(first)
        if not approaches:
            continue
        exit_steps = []
        if exit_marker:
            final = push[-1].p
            radius = math.hypot(max(geometry.front,geometry.rear),max(geometry.body_half,geometry.plate_half))
            horizontal = FIELD['diamond_half_diagonal'] + radius + .04
            candidates = []
            inward = 1. if bottle.y < FIELD['height']/2 else -1.
            offsets = (.0,.045,.09,.135,.20,.28,.37) if marker_probes else (0.,.045,.09,.135)
            for direction in ((-1,1) if exit_direction is None else (exit_direction,)):
                facing = math.pi if direction == -1 else 0.
                exits = (facing,wrap(facing-direction*.35))
                if marker_probes:
                    exits += (wrap(facing+direction*inward*.65),inward*math.pi/2)
                for offset in offsets:
                    dest_y = bottle.y + offset*inward
                    for out_heading in exits:
                        for arm in (.29,.45,.64):
                            dest = (bottle.x+direction*horizontal,dest_y,out_heading,.36)
                            tail=hermite((final.x,final.y,final.a,arm),dest,geometry,turn_speed)
                            if (tail and all(centered_clear(step.p,geometry) for step in tail)
                                and (not marker_probes or marker_passage_clear(tail,marker_probes))):
                                cost=sum(math.dist((a.x,a.y),(b.x,b.y))
                                         for a,b in zip([final]+[q.p for q in tail[:-1]],[q.p for q in tail]))
                                candidates.append((cost,tail))
            if not candidates:
                continue
            exit_steps=min(candidates,key=lambda row:row[0])[1]
        for first in approaches:
            pieces=first+push[1:]+exit_steps
            distance=sum(math.dist((a.x,a.y),(b.x,b.y))
                         for a,b in zip([pose]+[s.p for s in pieces[:-1]],[s.p for s in pieces]))
            cost=distance+.003*sum(abs(s.w) for s in first)
            if best is None or cost<best[0]:
                best=(cost,pieces)
    if best is None:
        return None
    steps=best[1]
    if marker_probes:
        for step in steps:
            step.marker_zone=bottle.zone
    return Route(steps,('fixed_yellow',bottle.id),{bottle.id},0.,tracked=True)


def straight_marker_pass(bottle, cruise, heading, *, inward_offset=0.):
    """Align before touching the lower marker and hold heading until clear."""
    center = Pose(bottle.x, bottle.y + inward_offset, heading)
    entry_offset = -.245
    exit_offset = .35
    sample_count = math.ceil((exit_offset - entry_offset) / .005)
    steps = []
    for index in range(sample_count + 1):
        offset = entry_offset + (exit_offset - entry_offset) * index / sample_count
        point = Pose(*center.xy(offset, 0.), heading)
        steps.append(Step(point, cruise, 0., marker_zone=bottle.zone))
    return steps
