"""Numbered field sweep with local ordering and a reserve for the final entrance."""

import math
import numpy as np
from .coverage import CoveragePlanner, tangent_paths
from .localorder import rank_order
from .curveopt import fit, port
from .curves import hermite
from .world import FIELD, POINTS, Pose, advance, wrap
from .planner import Route, Step, aligned_approach, nearest_step, follow_passage
from . import pockets, approaches, doorway, gatesearch
from .finish import finish_inside
from .sectors import VIEWS, guide_order
from .yellow_contact import PUSH_M, approach as approach_fixed_yellow
from .yellow_chain import route_to_yellow
from .topple import Bench, BottlePhysics


class ReviewedPasses:
    """Remember forward passes separately from contact or knockdown evidence."""

    def __init__(self, geometry, *, white_lower=False):
        self.geometry = geometry
        self.white_lower = white_lower
        self.passed = set()
        self.approaches = {}
        self.armed = set()

    def set_route(self, route, targets):
        previous = self.approaches
        self.approaches = {}
        if route is not None:
            for bottle in targets:
                if bottle.id not in route.contacts or bottle.id in self.passed:
                    continue
                for step in route.steps:
                    if (step.v > 0 and (not bottle.fixed or step.marker_zone == bottle.zone
                                      or (self.white_lower and bottle.zone == 0 and step.marker_zone is None))
                            and self.geometry.touched(step.p, bottle.x, bottle.y)):
                        approach = (bottle.x, bottle.y, step.p.a, PUSH_M if bottle.fixed else .012)
                        old = previous.get(bottle.id)
                        if old and (abs(wrap(old[2]-step.p.a)) > .15
                                    or math.dist(old[:2], approach[:2]) > .03):
                            self.armed.discard(bottle.id)
                        self.approaches[bottle.id] = approach
                        break
                else:
                    # A saved route may trim the original approach as the robot advances.
                    if bottle.id in previous:
                        self.approaches[bottle.id] = previous[bottle.id]
        self.armed.intersection_update(self.approaches)

    def observe(self, pose):
        front = self.geometry.front
        for target, (x, y, heading, push) in self.approaches.items():
            if target in self.passed:
                continue
            if abs(wrap(pose.a-heading)) > .35:
                self.armed.discard(target)
                continue
            dx, dy = x-pose.x, y-pose.y
            c, s = math.cos(heading), math.sin(heading)
            forward, lateral = dx*c + dy*s, -dx*s + dy*c
            if abs(lateral) > self.geometry.hit_half or forward > front+.24:
                self.armed.discard(target)
            elif forward >= front+.015:
                self.armed.add(target)
            elif target in self.armed and front-.12 <= forward <= front-push:
                self.passed.add(target)
                self.armed.remove(target)


class RacePlanner(CoveragePlanner):
    def __init__(self, geometry, cruise=0.20, start_side="right", control_dt=0.10):
        super().__init__(geometry, cruise, start_side, control_dt)
        self.region_progress = {}
        self.viewed_regions = set()
        self.stage = 0
        self.start_side = start_side
        self.exit_fixed_yellow = False
        self.yellow_chain_probes = None
        self.marker_probes = None
        self.continuous_field = False
        self.cut = (12.0, 24.0, 0.0, 38.5, 46.5, 57.5)
        self.half_offset = min(0.05, 0.72 * geometry.hit_half)
        self.width = 100
        self.y_band = 0.62
        self.direct_key = None
        self.saved = None
        self.known = {}
        self.gate_cache = {}
        self.args = (
            np.array(FIELD["walls"] + FIELD["gate_walls"]),
            np.array([FIELD["width"], FIELD["height"]]),
            np.array(FIELD["circle"]),
            np.array([g["bounds"] for g in FIELD["gates"]]),
            cruise,
        )

    def use_saved(self, state, targets, now):
        if not self.saved:
            return
        route, index, deadline, expected = self.saved
        if not route.precision and now >= deadline:
            return
        if expected and not route.precision:
            for b in targets:
                if b.id == route.key and math.dist(expected, (b.x, b.y)) > 0.035:
                    return
        index = nearest_step(state.p, route.steps, index)
        ref = route.steps[index].p
        if (
            index >= len(route.steps) - 2
            or math.dist((ref.x, ref.y), (state.p.x, state.p.y)) > 0.085
            or abs(wrap(ref.a - state.p.a)) > 0.7
        ):
            return
        self.saved = (route, index, deadline, expected)
        return Route(
            route.steps[index:],
            route.key,
            route.contacts,
            route.score,
            route.precision,
            True,
        )

    def gate_path(self, state, b, approach):
        key = (b.zone, round(b.x / 0.01), round(b.y / 0.01))
        if key not in self.gate_cache:
            self.gate_cache[key] = [
                gatesearch.generate(self.g, b.zone, b, self.cruise, ds, res)
                for ds, res in ((0.034, 0.014), (0.05, 0.018), (0.043, 0.012))
            ]
        for tail in self.gate_cache[key]:
            if not tail:
                continue
            r = Route(list(approach) + tail, ("gate", b.id), {b.id}, 0.0, True, True)
            p = state.p
            v = state.v
            w = state.w
            idx = 0
            bench = Bench(BottlePhysics())
            truth = [[b.color, b.x, b.y, False]]
            for _ in range(math.ceil(23 / self.control_dt)):
                v, w, idx = follow_passage(
                    p, r, idx, v, w, self.cruise, self.control_dt, self.g
                )
                if idx >= len(r.steps) or v < 0.003:
                    break
                mid = advance(p, v, w, self.control_dt / 2)
                p = advance(p, v, w, self.control_dt)
                bench.update(truth, mid, v, self.g)
                bench.update(truth, p, v, self.g)
            if (
                truth[0][3]
                and math.dist((p.x, p.y), (tail[-1].p.x, tail[-1].p.y)) < 0.045
            ):
                return r.steps
        return super().gate_path(state, b, approach)

    def band(self, b):
        if b.color == "green":
            return 2 if b.zone == 0 else 6
        if b.color == "yellow":
            return 0 if b.zone == 0 else 4
        if b.x > 1.76 and b.y < self.y_band:
            return 0
        if b.x < 1.76 and b.y < 0.81:
            return 1
        if b.x < 1.70 and b.y < 1.22:
            return 3
        if b.x < 1.94:
            return 4
        return 5

    def forward_targets(self, pose, targets, zone):
        # Keep progress along the printed sweep, including when its direction turns.
        progress = max(self.region_progress.get(zone, 0.), guide_order(pose, zone))
        self.region_progress[zone] = progress
        return [b for b in targets if self.band(b) == zone
                and guide_order(b, zone) + self.g.front + self.g.hit_half >= progress]

    def reserve_later_regions(self, zone, targets, departure):
        """Estimate travel still needed for visible bottles and the two gate visits."""
        position = departure
        distance = 0.
        for later in range(zone+1,7):
            goals = [(b.x,b.y) for b in targets if self.band(b)==later]
            if later in (2,6):
                gate = FIELD['gates'][int(later==6)]
                mouth = tuple(gate['mouth'])
                distance += math.dist(position,mouth)
                position = mouth
                if not goals:
                    x0,y0,x1,y1 = gate['bounds']
                    goals = [((x0+x1)/2,(y0+y1)/2)]
            while goals:
                target = min(goals,key=lambda point:math.dist(position,point))
                goals.remove(target)
                distance += math.dist(position,target)
                position = target
        return distance/self.cruise

    def choose(self, state, targets, remaining, now, observed_at=None, passed_targets=()):
        if remaining <= 0:
            return Route([], None, set(), 0.0)
        if self.start_side == "left" and self.egress:
            if state.p.x < 0.32 and state.p.y > 1.32:
                path = min(
                    tangent_paths(
                        state, 0.16, 1.25, self.g, self.cruise, FIELD["gates"]
                    ),
                    key=len,
                    default=None,
                )
                if path:
                    return Route(path, ("start_exit", 0), set(), 0.0, tracked=True)
            self.egress = False
            self.stage = 2
        for b in targets:
            self.known[b.id] = b
        upright = {b.id for b in targets}
        if self.saved:
            current = self.saved[0]
            if (
                not current.precision
                and current.contacts
                and current.contacts.isdisjoint(upright)
                and not (
                    self.exit_fixed_yellow and current.steps
                    and (current.steps[-1].marker_zone is not None
                         or (isinstance(current.key,tuple) and current.key[0]=='fixed_yellow'))
                )
            ):
                self.saved = None
        keep = self.use_saved(state, targets, now)
        if keep:
            return keep
        self.saved = None
        if self.continuous_field:
            # Reconsider skipped sectors when the camera finds a new standing bottle.
            # Keep the field progress and completed observations between requests.
            self.stage = 0
            targets = [b for b in targets if b.color != "green" and b.id not in passed_targets
                       and (b.fixed or observed_at is None or observed_at - b.last <= 3.)]
        if self.yellow_chain_probes and self.stage == 0:
            if any(b.fixed and b.zone == 0 for b in self.forward_targets(state.p, targets, 0)):
                nearby = self.forward_targets(state.p, targets, 0)
                # Share the clock with the following regions of the arena.
                opening_seconds = max(18., 2.5/min(self.cruise,.20))
                spare = remaining-self.reserve_later_regions(0,targets,tuple(FIELD['diamonds'][0]))
                opening = route_to_yellow(state, nearby, self.g, self.cruise,
                                          self.yellow_chain_probes,
                                          remaining=min(remaining,max(opening_seconds,spare)),
                                          exit_marker=self.exit_fixed_yellow)
                if opening:
                    self.saved = (opening, 0, now + remaining, None)
                    return opening
                # A blocked opening must not prevent normal field exploration.
        while self.stage <= 6:
            zone = self.stage
            self.sector = zone
            if self.continuous_field and zone in (2, 6):
                self.stage += 1
                continue
            local = self.forward_targets(state.p, targets, zone)
            if math.dist((state.p.x,state.p.y), VIEWS[zone]) <= .15:
                self.viewed_regions.add(zone)
            if zone in (2, 6):
                gi = int(zone == 6)
                known = any(self.band(b) == zone for b in self.known.values())
                if not local and known:
                    self.stage += 1
                    continue
                if not local:
                    path = self.scout_gate(state, zone, False, remaining)
                    if path:
                        return path
                else:
                    b = local[0]
                    gate = FIELD["gates"][gi]
                    goal = pockets.gate_pose(gate, 0.0, -gate["approach_m"])
                    exit_pose = goal if gi else Pose(0.47, 0.79, 0.49)
                    key = (
                        gi,
                        round(state.p.x / 0.11),
                        round(state.p.y / 0.11),
                        round(state.p.a / 0.4),
                    )
                    if key != self.direct_key:
                        self.direct_key = key
                        direct = doorway.direct(
                            state,
                            b,
                            self.g,
                            self.cruise,
                            self.control_dt,
                            bool(gi),
                            exit_pose,
                        )
                        if direct:
                            self.saved = (direct, 0, now + 30.0, None)
                            return direct
                    # A valid closing pass may finish just after the horn. Controls stop
                    # at the horn; this lets it try while the independent bench scores time.
                    approach = aligned_approach(
                        state, goal, self.g, self.cruise, max(12.0, remaining)
                    )
                    if not approach:
                        approach = approaches.approach(state, goal, self.g, self.args)
                    if approach:
                        if gi:
                            steps = finish_inside(
                                state, b, approach, self.g, self.cruise, self.control_dt
                            )
                        else:
                            steps = self.gate_path(state, b, approach)
                        if steps:
                            r = Route(steps, ("gate", b.id), {b.id}, 0.0, True, True)
                            self.saved = (r, 0, now + 30.0, None)
                            return r
                gate = FIELD["gates"][gi]
                if gi and pockets.inside(state.p, gate):
                    return Route([], ("terminal_hold", gi), set(), 0.0)
                # Leave space to turn around the outside corner before lining up
                # with the opening. A point-only transfer can end facing the wall.
                staging = Pose(2.86, 1.22, 0.15) if gi else Pose(0.63, 0.78, 2.28)
                distance = math.hypot(state.p.x - staging.x, state.p.y - staging.y)
                if distance > 0.10:
                    transfer = approaches.approach(state, staging, self.g, self.args)
                    if transfer:
                        candidate = Route(
                            transfer, ("stage", gi), set(), 0.0, tracked=True
                        )
                        self.saved = (candidate, 0, now + 3.0, None)
                        return candidate
                ahead = pockets.gate_pose(gate, 0.0, -gate["approach_m"] - 0.19)
                path = self.transfer_to(state, (ahead.x, ahead.y))
                if path:
                    return Route(path, ("scout", gi), set(), 0.0, tracked=True)
                if gi:
                    return Route([], ("terminal_hold", gi), set(), 0.0)
                return self.choose_targets(state, local, remaining, now)
            end = np.array(
                (
                    (1.53, 0.44, 2.66),
                    (0.27, 0.70, -math.pi / 2),
                    (0.0, 0.0, 0.0),
                    (1.02, 1.40, 1.4),
                    (2.10, 1.62, -0.25),
                    (3.205, 1.30, math.pi / 2),
                )[zone]
            )
            # The intermediate exits are only direction hints, not mandatory detours.
            if not local:
                if not self.continuous_field and zone not in self.viewed_regions and now < self.cut[zone]:
                    path = self.transfer_to(state, VIEWS[zone])
                    if path:
                        return Route(path, ("region_view", zone), set(), 0., tracked=True)
                self.stage += 1
                continue
            origin = np.array((state.p.x, state.p.y, state.p.a))
            pts = np.array([(b.x, b.y) for b in local], dtype=float)
            weights = np.array(
                [POINTS[b.color] + (1.2 if b.color == "red" else 0.0) for b in local]
            )
            budget = remaining if self.continuous_field else self.cut[zone] - now
            if self.yellow_chain_probes and not self.continuous_field:
                reserve = self.reserve_later_regions(zone,targets,tuple(end[:2]))
                budget = min(remaining,max(budget,remaining-reserve))
            seq = rank_order(pts, weights, origin, end, self.cruise, budget, self.width)
            if not len(seq):
                nearby_yellow = [i for i,b in enumerate(local) if b.fixed
                                 and math.hypot(state.p.x-b.x,state.p.y-b.y)<.55]
                if nearby_yellow and remaining > 2.:
                    seq = nearby_yellow[:1]
                else:
                    self.stage += 1
                    continue
            order = [local[i] for i in seq]
            if order[0].fixed:
                selected = order[0]
                centered = approach_fixed_yellow(state, selected, self.g, self.cruise,
                                                 exit_marker=self.exit_fixed_yellow,
                                                 marker_probes=self.marker_probes)
                if centered:
                    self.saved = (centered, 0, now + (18.0 if self.exit_fixed_yellow else 8.0), None)
                    return centered
                # A close but misaligned yellow bottle is still upright. Leave
                # it pending instead of falling back to an offset hit.
                return Route([], ("align_fixed_yellow", selected.id), set(), 0.0)
            rows = [origin] + [[b.x, b.y, 0.0] for b in order[:6]] + [end]
            nodes = np.array(rows)
            gi = np.zeros(len(rows), dtype=np.int64)
            # Use a fixed exit heading at actual gate staging points.
            if zone in (1, 5):
                gi[-1] = 1 + int(zone == 5)
            costs, params = fit(
                nodes, gi, self.cruise, *self.args[:4], 3600, 61, self.half_offset
            )
            pose = [*origin, params[0, 2]]
            parts = []
            hits = []
            tt = 0.0
            for k, b in enumerate(order[:6], 1):
                if b.fixed:
                    break
                dest = port(nodes[k, :2], params[k], 0, False)
                part = hermite(pose, dest, self.g, self.cruise)
                if not part or not any(self.g.touched(s.p, b.x, b.y) for s in part):
                    break
                parts += part
                hits.append(b)
                tt += costs[k - 1]
                pose = dest
            # Carry the vehicle into the next band until its axle has passed the last
            # contact. Running out of samples at the bottle loses the final push.
            if parts and len(parts) > 2:
                q = parts[-1]
                for _ in range(3):
                    p = advance(q.p, 1.0, q.w / max(0.01, q.v), 0.012)
                    if not self.g.clear(p, 0.012) or any(
                        pockets.inside(p, gate) for gate in FIELD["gates"]
                    ):
                        break
                    q = Step(p, q.v, q.w)
                    parts.append(q)
                r = Route(parts, hits[0].id, {b.id for b in hits}, 0.0, tracked=True)
                self.saved = (r, 0, now + min(tt + 0.4, 10.0), None)
                return r
            plan = self.choose_targets(
                state, [order[0]], remaining, now, local_only=True
            )
            if plan and (not self.continuous_field or plan.contacts):
                return plan
            self.stage += 1
        if self.continuous_field and remaining > 2.:
            # A passed target does not prove coverage of its sector, but makes
            # earlier observation points poor return trips when nothing is seen.
            last_passed_sector = max((self.band(self.known[target]) for target in passed_targets
                                      if target in self.known), default=-1)
            for zone in (0, 1, 3, 4, 5):
                if zone <= last_passed_sector or zone in self.viewed_regions:
                    continue
                path = self.transfer_to(state, VIEWS[zone])
                if path and len(path) * .023 / self.cruise < remaining:
                    self.sector = zone
                    return Route(path, ("region_view", zone), set(), 0., tracked=True)
        return Route([], ("finished", 0), set(), 0.0)
