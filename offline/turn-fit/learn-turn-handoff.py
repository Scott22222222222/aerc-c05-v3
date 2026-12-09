"""Learn transition timing from observed practice trajectories. Offline only."""
import argparse
from collections import defaultdict
from datetime import datetime
import json
import math
from pathlib import Path
from statistics import median

import numpy as np
from scipy.optimize import nnls


OUTPUT = Path(__file__).resolve().parent
TODAY = ("20261209-193245-562-32816", "20261209-200221-512-7388",
         "20261209-200937-910-41340")
EXCLUDED = ("20261209-201438-889-22852", "20261209-201644-436-31044")
MAX_SAMPLE_GAP = 2.5
DRIVE_STATES = {"following_route", "diamond_final_approach"}


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def seconds(stamp):
    return datetime.fromisoformat(stamp.replace("Z", "+00:00")).timestamp()


def angle_delta(a, b):
    return abs(math.remainder(a - b, 2 * math.pi))


def read_run(directory):
    rows = []
    for line in (directory / "dashboard.jsonl").read_text(encoding="utf-8-sig").splitlines():
        row = json.loads(line)
        data = row["data"]
        route = data.get("route") or {}
        if data.get("phase") == "running" and route.get("pose"):
            rows.append((seconds(row["utc"]), route))
    return rows


def sample_motion(rows, begin, end):
    pivot = path = turn = wait = unknown = 0.0
    for (t0, r0), (t1, r1) in zip(rows[begin:end], rows[begin + 1:end + 1]):
        dt = t1 - t0
        if dt <= 0 or dt > MAX_SAMPLE_GAP:
            unknown += max(0, dt)
            continue
        p0, p1 = r0["pose"], r1["pose"]
        distance = math.dist(p0[:2], p1[:2])
        rotation = angle_delta(p1[2], p0[2])
        path += distance
        turn += rotation
        if distance / dt < .035 and rotation / dt >= .12:
            pivot += dt
        if r0.get("drive_state") not in DRIVE_STATES or r1.get("drive_state") not in DRIVE_STATES:
            wait += dt
    return dict(path_m=path, cumulative_turn_rad=turn, sampled_pivot_s=pivot,
                off_route_sample_s=wait, unknown_sample_s=unknown)


def get_transitions(directory):
    rows = read_run(directory)
    if len(rows) < 2:
        raise ValueError(f"Missing running pose evidence in {directory.name}")
    events = []
    seen = {(t["id"], t["attempted"]) for t in rows[0][1].get("tracks", []) if t["attempted"] > 0}
    for i, (_, route) in enumerate(rows[1:], 1):
        for track in route.get("tracks", []):
            key = track["id"], track["attempted"]
            if key[1] > 0 and key not in seen:
                events.append((key[1], i, track))
                seen.add(key)
    events.sort(key=lambda event: event[0])
    pairs = []
    for (start, begin, source), (end, finish, target) in zip(events, events[1:]):
        if end <= start or finish <= begin or source["id"] == target["id"]:
            continue
        _, entry = rows[begin]
        _, previous = rows[begin - 1]
        names = {int(item[0]) for item in previous.get("targets", []) + entry.get("targets", [])}
        x, y, heading = entry["pose"]
        # Read next-bottle geometry from the starting sample, not its later estimate.
        next_track = next((t for t in entry.get("tracks", []) if t["id"] == target["id"]), None)
        motion = sample_motion(rows, begin, finish)
        distance = None
        angle = None
        if next_track is not None:
            dx, dy = next_track["x"] - x, next_track["y"] - y
            distance = math.hypot(dx, dy)
            angle = angle_delta(math.atan2(dy, dx), heading)
        # Adjacent samples only locate the first observed marker to one sample interval.
        anchor_gap = rows[begin][0] - rows[begin - 1][0]
        eligible = (target["id"] in names and distance is not None and distance >= .12
                    and 0 < anchor_gap <= MAX_SAMPLE_GAP and not motion["unknown_sample_s"]
                    and motion["off_route_sample_s"] <= 2.5)
        pairs.append(dict(run=directory.name, from_id=source["id"], to_id=target["id"],
                          from_survey=source.get("survey_id"), to_survey=target.get("survey_id"),
                          from_color=source["color"], to_color=target["color"],
                          duration_s=end - start, next_planned_near_marker=target["id"] in names,
                          entry_sample_uncertainty_s=anchor_gap,
                          straight_to_next_m=distance, entry_turn_rad=angle,
                          eligible=eligible, **motion))
    return dict(run=directory.name, pose_samples=len(rows), contact_markers=len(events),
                elapsed_s=rows[-1][0] - rows[0][0], **sample_motion(rows, 0, len(rows) - 1)), pairs


def design(rows, include_turn):
    return np.array([[1, row["straight_to_next_m"]]
                     + ([row["entry_turn_rad"]] if include_turn else []) for row in rows], dtype=float)


def fit(rows, include_turn):
    matrix = design(rows, include_turn)
    actual = np.array([row["duration_s"] for row in rows])
    weights = np.ones(len(rows))
    for _ in range(20):
        model, _ = nnls(matrix * weights[:, None], actual * weights)
        # Huber loss reduces the effect of pauses and missed marker detections.
        residual = np.maximum(abs(matrix @ model - actual), 1e-6)
        weights = np.sqrt(np.minimum(1, 2.5 / residual))
    return model


def validation(folds):
    errors = {False: [], True: []}
    for train, test in folds:
        if not train or not test:
            continue
        actual = np.array([row["duration_s"] for row in test])
        for include_turn, scores in errors.items():
            predicted = design(test, include_turn) @ fit(train, include_turn)
            scores.extend(abs(predicted - actual).tolist())
    def metrics(values):
        return dict(samples=len(values), mean_abs_error_s=round(sum(values) / len(values), 3),
                    median_abs_error_s=round(median(values), 3)) if values else None
    return dict(distance_only=metrics(errors[False]), distance_and_turn=metrics(errors[True]))


def bucket_summary(pairs):
    buckets = defaultdict(list)
    for row in pairs:
        angle = math.degrees(row["entry_turn_rad"])
        group = "under_45" if angle < 45 else "45_to_90" if angle < 90 else "90_up"
        buckets[group].append(row)
    return {group: dict(samples=len(rows),
                        median_transition_s=round(median(r["duration_s"] for r in rows), 2),
                        median_sampled_pivot_s=round(median(r["sampled_pivot_s"] for r in rows), 2),
                        median_straight_m=round(median(r["straight_to_next_m"] for r in rows), 3))
            for group, rows in buckets.items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--local-output", type=Path, default=OUTPUT / "results.json")
    args = parser.parse_args()
    yesterday = tuple(item["run"] for item in read_json(
        OUTPUT.parent / "C05-six-runs-share-20261209" / "runs-manifest.json"))
    selected = yesterday + TODAY
    if len(set(selected + EXCLUDED)) != 11 or len(selected) != 9:
        raise ValueError("Expected nine distinct selected and two excluded recordings")
    recordings = OUTPUT.parent / "C05-Recordings" / "YOLO"
    reports, pairs = [], []
    for name in selected:
        report, transitions = get_transitions(recordings / name)
        reports.append(report)
        pairs.extend(transitions)
    usable = [r for r in pairs if r["eligible"]]
    leave_run_out = validation(
        ([r for r in usable if r["run"] != name], [r for r in usable if r["run"] == name])
        for name in selected
    )
    day_holdout = validation([([r for r in usable if r["run"] in yesterday],
                               [r for r in usable if r["run"] in TODAY])])
    model = fit(usable, True)
    naive = leave_run_out["distance_only"]["mean_abs_error_s"]
    adjusted = leave_run_out["distance_and_turn"]["mean_abs_error_s"]
    result = dict(selected=selected, excluded_camera_stops=EXCLUDED, run_summary=reports,
                  transition_count=len(pairs), fit_count=len(usable),
                  verified_knockdowns=None, angle_buckets=bucket_summary(usable),
                  leave_run_out=leave_run_out, yesterday_train_today_holdout=day_holdout,
                  candidate_seconds=dict(intercept=model[0], per_metre=model[1], per_radian=model[2]),
                  predictive_error_delta_s=round(adjusted - naive, 3), transitions=pairs)
    args.local_output.write_text(json.dumps(result, indent=2, allow_nan=False) + "\n",
                                 encoding="utf-8")
    print(json.dumps({k:v for k,v in result.items() if k not in ("transitions", "run_summary")},
                     indent=2))


if __name__ == "__main__":
    main()
