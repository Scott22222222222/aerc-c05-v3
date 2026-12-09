"""Embed a standalone replay so no web server or Raspberry Pi is needed."""
import json


def render(directory, field, report):
    replay = [case for case in report["results"] if all(case["plans"].values())]
    if not replay:
        return
    payload = json.dumps(dict(field=field, cases=replay, stats=report["median_matched_pair_s"]),
                         ensure_ascii=False, separators=(",",":")).replace("</", "<\\/")
    template = (directory/"replay-template.html").read_text(encoding="utf-8")
    (directory/"replay.html").write_text(template.replace("<!-- REPLAY_DATA -->",payload),
                                        encoding="utf-8")
