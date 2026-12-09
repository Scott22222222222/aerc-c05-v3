"""Offline opening planner for the white lower marker on the practice field."""

import math

from .half_planner import HalfPlanner
from .planner import Step
from .rolling_batch import distinct_targets
from .world import Pose, World
from .yellow_contact import PUSH_M


class WhiteLowerPlanner(HalfPlanner):
    ordinary_push_options_m = (.040,)
    ordered_lower = True

    def __init__(self, geometry, cruise, yaw_limit, probes):
        super().__init__(geometry, cruise, yaw_limit, probes, prefer_rolling=True)
        # No painted stripe at the lower target. Keep all other geometry and probes.
        self.params = self.yellow_link_params
        bottle = World(True).tracks[0]
        self.yellow = []
        before_contact = .055
        travel = before_contact + PUSH_M + .025
        samples = math.ceil(travel / .005)
        for degrees in range(0, 360, 15):
            heading = math.radians(degrees)
            center = Pose(bottle.x, bottle.y, heading)
            entry = Pose(*center.xy(-geometry.front-before_contact, 0.), heading)
            steps = [Step(Pose(*entry.xy(travel*i/samples, 0.), heading), cruise, 0.)
                     for i in range(1, samples+1)]
            port = self.port(bottle, entry, steps, 0)
            if port is not None:
                self.yellow.append(port)
        if not self.yellow:
            raise ValueError('No clear centered path through the lower yellow bottle.')

    def choose(self, state, targets, remaining, visited=frozenset(),
               initial_pivot=False, prefer_diamond=False, *, audit=None):
        return super().choose(state, distinct_targets(targets), remaining, visited,
                              initial_pivot, False, audit=audit)
