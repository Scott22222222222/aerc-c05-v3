"""Replay actual C05 camera frames and plans on the same session clock."""
import argparse
import base64
from functools import lru_cache
import gzip
from hashlib import sha256
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import io
import json
from pathlib import Path
import re
from tempfile import NamedTemporaryFile
from threading import Thread
from urllib.request import urlopen
from urllib.parse import urlsplit
import zipfile


HERE = Path(__file__).resolve().parent
DATA_KEYS = {'plan','status','start'}
LOCAL_RECORDINGS = HERE.parent/'C05-Recordings'
CAMERA_FILES = ('camera.mjpeg','camera-index.jsonl')
RECEIPT = 'camera-copied-to-pc.json'
RUN_ID = re.compile(r'\d{8}-\d{6}-[a-z-]+-[A-Za-z0-9_]+')


def file_sha(path):
    with path.open('rb') as stream:
        digest = sha256()
        for block in iter(lambda:stream.read(1<<20),b''):
            digest.update(block)
        return digest.hexdigest()


def closed_camera(run):
    with (run/'telemetry.jsonl').open('rb') as stream:
        stream.seek(max(0,(run/'telemetry.jsonl').stat().st_size-65536))
        tail = stream.read()
    return b'"camera_archive_closed"' in tail


def jsonl(lines):
    for line in lines:
        if line.endswith(b'\n'):
            yield json.loads(line)


class Runs:
    def __init__(self, downloads, native_folders):
        self.downloads = downloads
        self.native_folders = native_folders

    def available(self):
        runs = {}
        for folder in self.downloads:
            for archive in folder.glob('*-preview.zip'):
                name = archive.name.removesuffix('-preview.zip')
                runs[name] = (archive,'bundle')
            for timeline in sorted(folder.glob('v3-latest-route-timeline-*.json.gz')):
                with gzip.open(timeline,'rt',encoding='utf-8') as stream:
                    entry = json.load(stream).get('latest_started')
                if not entry:
                    continue
                name = Path(entry['run']).name
                archive = folder/f'{name}-camera.zip'
                if archive.is_file():
                    runs[name] = (timeline,archive)
        for folder in self.native_folders:
            for run in folder.glob('*'):
                if (RUN_ID.fullmatch(run.name) and not run.is_symlink()
                        and all((run/item).is_file() and not (run/item).is_symlink()
                                for item in ('telemetry.jsonl',*CAMERA_FILES))
                        and closed_camera(run)):
                    runs[run.name] = (run,'native')
        return runs

    @lru_cache(maxsize=1)
    def load(self, metadata, camera):
        if camera == 'bundle':
            with zipfile.ZipFile(metadata) as archive:
                return (json.loads(archive.read('preview.json')),
                        json.loads(archive.read('frame-index.json')),archive.read('camera.mjpeg'))
        elif camera == 'native':
            with (metadata/'telemetry.jsonl').open('rb') as stream:
                events = [row for row in jsonl(stream) if row[1] in DATA_KEYS]
            start = next((stamp for stamp,key,_ in events if key=='start'),0.)
            trace = [(stamp-start,key,value) for stamp,key,value in events]
            with (metadata/'camera-index.jsonl').open('rb') as stream:
                index = list(jsonl(stream))
            video = metadata/'camera.mjpeg'
        else:
            with gzip.open(metadata,'rt',encoding='utf-8') as stream:
                run = json.load(stream)['latest_started']
            start,trace = run['start_at'],run['trace']
            with zipfile.ZipFile(camera) as archive:
                index = list(jsonl(archive.read('camera-index.jsonl').splitlines(keepends=True)))
                video = archive.read('camera.mjpeg')
        frames = [[round(row['elapsed_s']-start,3),row['offset'],row['bytes']] for row in index]
        plans,poses = [],[]
        for t,key,value in trace:
            if key=='plan':
                plans.append([round(t,3),value.get('next',[]),value.get('targets',[])])
            elif key=='status' and value.get('pose'):
                poses.append([round(t,3),value['pose'],value.get('state','')])
        return dict(frames=[row[0] for row in frames],plans=plans,poses=poses,
                    duration=max([0., *(row[0] for row in frames), *(row[0] for row in poses)])),frames,video

    def bundle(self, entry):
        if entry[1]=='bundle':
            return entry[0].read_bytes()
        data,frames,video = self.load(*entry)
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer,'w') as archive:
            archive.writestr('preview.json',json.dumps(data,separators=(',',':')))
            archive.writestr('frame-index.json',json.dumps(frames,separators=(',',':')))
            if isinstance(video,Path):
                archive.write(video,'camera.mjpeg')
                archive.write(video.with_name('camera-index.jsonl'),'camera-index.jsonl')
            else:
                archive.writestr('camera.mjpeg',video)
        return buffer.getvalue()


def manage(args, operation, params):
    storage = Runs([],args.robot_runs)
    if operation == 'prune':
        for folder in args.robot_runs:
            for run in folder.glob('*'):
                marker = run/RECEIPT
                if not RUN_ID.fullmatch(run.name) or run.is_symlink() or not marker.is_file() or marker.is_symlink():
                    continue
                try:
                    if not closed_camera(run):
                        continue
                    checks = json.loads(marker.read_text(encoding='utf-8'))
                    paths = [run/name for name in CAMERA_FILES if (run/name).exists() or (run/name).is_symlink()]
                    if any(path.is_symlink() or not path.is_file()
                           or file_sha(path)!=checks.get(path.name) for path in paths):
                        print(f'C05_REPLAY_TEMP_RETAINED {run.name}',flush=True)
                        continue
                    for path in paths:
                        path.unlink()
                        print(f'C05_REPLAY_TEMP_REMOVED {run.name}/{path.name}',flush=True)
                    if all(not (run/name).exists() for name in CAMERA_FILES):
                        marker.unlink()
                except (OSError,ValueError):
                    print(f'C05_REPLAY_TEMP_RETAINED {run.name}',flush=True)
        return
    available = storage.available()
    requested = params[0]
    if requested=='latest' and operation=='export':
        requested = max(available,default='')
    if requested not in available:
        raise SystemExit('C05 recording has not finished, was already cleaned, or is missing.')
    entry = available[requested]
    run = entry[0]
    checks = {name:file_sha(run/name) for name in CAMERA_FILES}
    if operation == 'export':
        blob = storage.bundle(entry)
        print('C05_EXPORT',requested,*checks.values(),sha256(blob).hexdigest(),flush=True)
        for i in range(0,len(blob),30000):
            print('C05_PART '+base64.b64encode(blob[i:i+30000]).decode())
    elif operation == 'acknowledge':
        if dict(zip(CAMERA_FILES,params[1:])) != checks:
            raise SystemExit('C05 archive does not match the verified PC copy.')
        with NamedTemporaryFile(mode='w',dir=run,prefix='.camera-copied-',encoding='utf-8',delete=False) as stream:
            json.dump(checks,stream)
        temporary = Path(stream.name)
        try:
            temporary.replace(run/RECEIPT)
        finally:
            temporary.unlink(missing_ok=True)
        print(f'C05_PC_COPY_CONFIRMED {requested}',flush=True)


def serve(args, page=None, field=None):
    storage = Runs(args.downloads or [HERE,LOCAL_RECORDINGS],args.robot_runs)
    catalog = storage.available()
    if page is None:
        page = (HERE/'C05-Preview-Replay.html').read_bytes()
    if field is None:
        field_path = HERE.parents[1]/'work/v3-full-field-fast-yellow/c05/field.json'
        field = json.loads((args.field or field_path).read_text(encoding='utf-8'))

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def send(self, data, content_type, filename=None):
            self.send_response(200)
            self.send_header('Content-Type',content_type)
            self.send_header('Cache-Control','no-store')
            self.send_header('Content-Length',str(len(data)))
            if filename is not None:
                self.send_header('Content-Disposition',f'attachment; filename="{filename}"')
            self.end_headers()
            self.wfile.write(data)

        def send_json(self, value):
            self.send(json.dumps(value,separators=(',',':'),ensure_ascii=False).encode(),'application/json; charset=utf-8')

        def do_GET(self):
            path = urlsplit(self.path).path
            try:
                if path=='/':
                    self.send(page,'text/html; charset=utf-8')
                elif path=='/runs':
                    catalog.update(storage.available())
                    self.send_json(sorted(catalog,reverse=True))
                else:
                    parts = path.strip('/').split('/')
                    if len(parts)<2 or parts[0]!='run':
                        self.send_error(404)
                        return
                    data,frames,video = storage.load(*catalog[parts[1]])
                    if len(parts)==2:
                        self.send_json(dict(data,field=field))
                    elif len(parts)==3 and parts[2]=='download':
                        self.send(storage.bundle(catalog[parts[1]]),'application/zip',parts[1]+'-preview.zip')
                    elif len(parts)==4 and parts[2]=='frame' and parts[3].isdigit():
                        _,start,length = frames[int(parts[3])]
                        if isinstance(video,Path):
                            with video.open('rb') as fh:
                                fh.seek(start)
                                jpeg = fh.read(length)
                        else:
                            jpeg = video[start:start+length]
                        if len(jpeg)!=length or not jpeg.startswith(b'\xff\xd8'):
                            self.send_error(404)
                        else:
                            self.send(jpeg,'image/jpeg')
                    else:
                        self.send_error(404)
            except (IndexError,KeyError,FileNotFoundError):
                self.send_error(404)
            except (BrokenPipeError,ConnectionResetError):
                pass

    with ThreadingHTTPServer(('127.0.0.1',0 if args.check else args.port),Handler) as server:
        if args.check:
            check_http(server)
            return
        print(f'C05 preview replay: http://127.0.0.1:{server.server_port}/',flush=True)
        server.serve_forever()


def check_http(server):
    root = f'http://127.0.0.1:{server.server_port}'
    worker = Thread(target=server.serve_forever)
    worker.start()
    try:
        def fetch(path):
            with urlopen(root+path,timeout=5) as response:
                return response.read()
        assert b'D435i' in fetch('/')
        runs = json.loads(fetch('/runs'))
        for name in runs:
            data = json.loads(fetch('/run/'+name))
            if data['frames'] and any(plan[1] for plan in data['plans']):
                assert fetch('/run/'+name+'/frame/0').startswith(b'\xff\xd8')
                print(f"C05_REPLAY_VERIFIED {name} frames={len(data['frames'])} plans={len(data['plans'])}")
                return
        print('C05_REPLAY_HTTP_OK_NO_COMPLETE_RECORDING')
    finally:
        server.shutdown()
        worker.join()


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port',type=int,default=8793)
    parser.add_argument('--downloads',type=Path,action='append')
    parser.add_argument('--robot-runs',type=Path,action='append',default=[])
    parser.add_argument('--field',type=Path)
    parser.add_argument('--check',action='store_true')
    serve(parser.parse_args())

import sys
args = argparse.Namespace(downloads=[Path('/nonexistent/c05-local-downloads')],
    robot_runs=[Path('/root/ros2_ws/c05-diamond-trial-09b6a3bc53/runs'),
                Path('/root/ros2_ws/c05-half-reviewed-startup-20261207-v3/runs')],
    port=8793,check=sys.argv[1]=='check')
if sys.argv[1] in ('serve','check'):
    serve(args,page=b'<!doctype html>\n<html lang="zh-Hant">\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1">\n<title>AERC C05 \xe9\xa0\x90\xe8\xa6\xbd\xe5\x9b\x9e\xe6\x94\xbe</title>\n<style>\n  :root { font: 16px system-ui,sans-serif; color:#162738; background:#f1f4f6 }\n  * { box-sizing:border-box }\n  body { max-width:1700px; margin:auto; padding:clamp(16px,3vw,36px) }\n  header, .controls { display:flex; align-items:center; gap:12px; flex-wrap:wrap }\n  header { justify-content:space-between; margin-bottom:18px }\n  h1,h2 { margin:0 }\n  h1 { font-size:clamp(1.45rem,3vw,2.5rem) }\n  h2 { font-size:1.25rem; margin-bottom:12px }\n  label { display:flex; gap:.6rem; align-items:center; max-width:100% }\n  button, select, .download { font:inherit; border:1px solid #9caebe; background:white; border-radius:8px; padding:8px 12px }\n  .download { color:#1462a9; text-decoration:none }\n  select { max-width:75vw; text-overflow:ellipsis }\n  button { cursor:pointer }\n  main { display:grid; grid-template-columns:repeat(2,minmax(0,1fr)); gap:16px }\n  section,.controls { border-radius:14px; padding:16px; background:white }\n  .surface { aspect-ratio:16/10; background:#e9eef1; display:grid; place-items:center; overflow:hidden; border-radius:8px }\n  img,svg { width:100%; height:100%; object-fit:contain; min-height:0 }\n  .surface > * { grid-area:1/1 }\n  .surface p { z-index:1 }\n  .controls { margin-top:16px }\n  input[type=range] { flex:1; min-width:120px }\n  output { font-variant-numeric:tabular-nums }\n  small { display:block; margin-top:10px; color:#41576b }\n  @media(max-width:730px){ main { grid-template-columns:1fr } }\n</style>\n<header>\n  <h1>AERC C05 \xe9\xa0\x90\xe8\xa6\xbd\xe5\x9b\x9e\xe6\x94\xbe</h1>\n  <label>\xe6\xb8\xac\xe8\xa9\xa6 <select id="run"></select></label>\n</header>\n<main>\n  <section><h2>D435i \xe9\x8f\xa1\xe9\xa0\xad</h2><div class="surface"><img id="camera" alt="\xe6\x9c\xac\xe8\xbc\xaa\xe9\x8c\x84\xe5\xbd\xb1\xe5\xbd\xb1\xe6\xa0\xbc" hidden><p id="image-status">\xe7\xad\x89\xe5\xbe\x85\xe5\xbd\xb1\xe6\xa0\xbc</p></div></section>\n  <section><h2>\xe8\xb7\xaf\xe7\xb7\x9a</h2><div class="surface">\n    <svg id="map" role="img" aria-label="\xe8\xa6\x8f\xe5\x8a\x83\xe8\xb7\xaf\xe7\xb7\x9a\xe8\x88\x87\xe8\xbb\x8a\xe8\xbc\x9b\xe4\xbd\x8d\xe7\xbd\xae">\n      <g id="field"></g><polyline id="trail" fill="none" stroke="#899cac" opacity=".65" stroke-width=".012"/>\n      <polyline id="route" fill="none" stroke="#176bc3" stroke-width=".027" stroke-linecap="round" stroke-linejoin="round"/>\n      <g id="targets"></g><path id="robot" fill="#c3eeec" stroke="#176c72" stroke-width=".012" d="M.10,0 L.03,-.08 H-.09 V.08 H.03 Z"/>\n    </svg></div>\n    <small id="route-status" role="status">\xe7\xad\x89\xe5\xbe\x85\xe8\xb7\xaf\xe7\xb7\x9a\xe8\xb3\x87\xe6\x96\x99</small>\n  </section>\n</main>\n<div class="controls">\n  <button id="play" disabled>\xe6\x92\xad\xe6\x94\xbe</button>\n  <input id="scrub" aria-label="\xe5\x9b\x9e\xe6\x94\xbe\xe6\x99\x82\xe9\x96\x93" type="range" min="0" max="0" step=".05" value="0" disabled>\n  <output id="clock">0:00.0 / 0:00.0</output>\n  <a id="download" class="download" hidden>\xe4\xb8\x8b\xe8\xbc\x89\xe6\x9c\xac\xe8\xbc\xaa</a>\n</div>\n<script>\n  const $ = id => document.getElementById(id);\n  const svgNS = \'http://www.w3.org/2000/svg\';\n  const colors = {red:\'#d63e35\', blue:\'#246bc3\', yellow:\'#e5b32b\', green:\'#32815b\'};\n  const states = {waiting_for_route:\'\xe7\xad\x89\xe5\xbe\x85\xe8\xb7\xaf\xe7\xb7\x9a\', following_route:\'\xe5\x9f\xb7\xe8\xa1\x8c\xe8\xb7\xaf\xe7\xb7\x9a\', waiting_odom:\'\xe7\xad\x89\xe5\xbe\x85\xe9\x87\x8c\xe7\xa8\x8b\xe8\xb3\x87\xe6\x96\x99\',\n    pose_clearance:\'\xe5\xa7\xbf\xe6\x85\x8b\xe6\xb7\xa8\xe7\xa9\xba\xe9\x99\x90\xe5\x88\xb6\', operator_stop:\'\xe6\x93\x8d\xe4\xbd\x9c\xe8\x80\x85\xe5\x81\x9c\xe6\xad\xa2\', guard_boundary:\'\xe9\x82\x8a\xe7\x95\x8c\xe5\x81\x9c\xe6\xad\xa2\'};\n  let data, elapsed=0, speedAnchor=0, playing=false, lastImage=-2, lastPlan=-2, session=0;\n  let trailPoints=[];\n  const clock=t=>Math.floor(t/60)+\':\'+(t%60).toFixed(1).padStart(4,\'0\');\n  const y=coord=>data.field.height-coord;\n  const point=([x,coord])=>x+\',\'+y(coord);\n  function svg(parent,tag,attributes){\n    const el=document.createElementNS(svgNS,tag);\n    for(const [key,value] of Object.entries(attributes))el.setAttribute(key,value);\n    parent.append(el);\n    return el;\n  }\n  function latest(rows,at,read){\n    let low=0,high=rows.length;\n    while(low<high){ const mid=(low+high)>>1; if(read(rows[mid])<=at)low=mid+1; else high=mid; }\n    return low-1;\n  }\n  function field(){\n    const f=data.field, ground=$(\'field\');\n    $(\'map\').setAttribute(\'viewBox\',[\'-.08\',\'-.08\',f.width+.16,f.height+.16].join(\' \'));\n    ground.replaceChildren();\n    svg(ground,\'rect\',{x:0,y:0,width:f.width,height:f.height,fill:\'#fafbfd\',stroke:\'#252e38\',\'stroke-width\':\'.012\'});\n    svg(ground,\'circle\',{cx:f.circle[0],cy:y(f.circle[1]),r:f.circle[2],fill:\'#282e34\'});\n    for(const [x1,y1,x2,y2] of [...f.walls,...f.gate_walls]){\n      svg(ground,\'line\',{x1,y1:y(y1),x2,y2:y(y2),stroke:\'#282e34\',\'stroke-width\':\'.025\'});\n    }\n  }\n  function draw(){\n    if(!data)return;\n    $(\'scrub\').value=elapsed;\n    $(\'clock\').value=clock(elapsed)+\' / \'+clock(data.duration);\n    const frame=latest(data.frames,elapsed,t=>t);\n    if(frame!==lastImage){\n      lastImage=frame;\n      $(\'camera\').hidden=frame<0;\n      $(\'image-status\').hidden=frame>=0;\n      if(frame>=0)$(\'camera\').src=\'/run/\'+encodeURIComponent($(\'run\').value)+\'/frame/\'+frame;\n    }\n    const pose=latest(data.poses,elapsed,row=>row[0]);\n    $(\'robot\').style.display=pose<0?\'none\':\'\';\n    $(\'trail\').setAttribute(\'points\',trailPoints.slice(0,Math.max(0,pose+1)).filter((_,i)=>i%3===0).join(\' \'));\n    if(pose>=0){\n      const [x,coord,a]=data.poses[pose][1];\n      $(\'robot\').setAttribute(\'transform\',\'translate(\'+x+\' \'+y(coord)+\') rotate(\'+(-a*180/Math.PI)+\')\');\n    }\n    const n=latest(data.plans,elapsed,row=>row[0]), plan=data.plans[n];\n    if(n!==lastPlan){\n      lastPlan=n;\n      $(\'route\').setAttribute(\'points\',plan?plan[1].map(point).join(\' \'):\'\');\n      $(\'targets\').replaceChildren();\n      for(const [,color,x,coord] of plan?.[2]||[]){\n        svg($(\'targets\'),\'circle\',{cx:x,cy:y(coord),r:\'.028\',fill:colors[color]||\'#384c5e\'});\n      }\n    }\n    const state=pose>=0 ? data.poses[pose][2] : \'\';\n    $(\'route-status\').textContent=plan?.[1].length ? \'\xe8\x97\x8d\xe7\xb7\x9a\xe7\x82\xba\xe7\x95\xb6\xe6\x99\x82\xe7\x9a\x84\xe8\xa6\x8f\xe5\x8a\x83\xef\xbc\x8c\xe7\x81\xb0\xe7\xb7\x9a\xe7\x82\xba\xe5\xaf\xa6\xe9\x9a\x9b\xe8\xb5\xb0\xe9\x81\x8e\xe7\x9a\x84\xe8\xbb\x8c\xe8\xb7\xa1\'\n      : (states[state]||\'\xe6\xad\xa4\xe6\x99\x82\xe6\xb2\x92\xe6\x9c\x89\xe8\xb7\xaf\xe7\xb7\x9a\');\n  }\n  function pause(){ playing=false; $(\'play\').textContent=\'\xe6\x92\xad\xe6\x94\xbe\'; }\n  function tick(now){\n    if(!playing)return;\n    elapsed=Math.min(data.duration,(now-speedAnchor)/1000);\n    draw();\n    if(elapsed>=data.duration)pause();\n    else requestAnimationFrame(tick);\n  }\n  async function select(){\n    pause();\n    const id=++session;\n    $(\'play\').disabled=$(\'scrub\').disabled=true;\n    $(\'camera\').hidden=true;\n    $(\'image-status\').hidden=false;\n    const response=await fetch(\'/run/\'+encodeURIComponent($(\'run\').value));\n    if(!response.ok)throw Error(\'\xe8\xae\x80\xe5\x8f\x96\xe5\xa4\xb1\xe6\x95\x97\');\n    const loaded=await response.json();\n    if(id!==session)return;\n    data=loaded; elapsed=0; lastImage=lastPlan=-2;\n    field();\n    trailPoints=data.poses.map(row=>point(row[1]));\n    $(\'download\').href=\'/run/\'+encodeURIComponent($(\'run\').value)+\'/download\';\n    $(\'download\').hidden=false;\n    $(\'scrub\').max=data.duration;\n    $(\'play\').disabled=$(\'scrub\').disabled=false;\n    draw();\n  }\n  function error(){ $(\'route-status\').textContent=\'\xe7\x84\xa1\xe6\xb3\x95\xe8\xae\x80\xe5\x8f\x96\xe5\x9b\x9e\xe6\x94\xbe\xe7\xb4\x80\xe9\x8c\x84\'; }\n  $(\'run\').addEventListener(\'change\',()=>select().catch(error));\n  $(\'scrub\').addEventListener(\'input\',()=>{ elapsed=Number($(\'scrub\').value); speedAnchor=performance.now()-elapsed*1000; draw(); });\n  $(\'play\').addEventListener(\'click\',()=>{\n    if(playing){pause();return;}\n    if(elapsed>=data.duration)elapsed=0;\n    playing=true;\n    $(\'play\').textContent=\'\xe6\x9a\xab\xe5\x81\x9c\';\n    speedAnchor=performance.now()-elapsed*1000;\n    requestAnimationFrame(tick);\n  });\n  $(\'camera\').addEventListener(\'error\',()=>{ $(\'camera\').hidden=true; $(\'image-status\').hidden=false; });\n  $(\'camera\').addEventListener(\'load\',()=>{ if(lastImage>=0){ $(\'camera\').hidden=false; $(\'image-status\').hidden=true; } });\n  fetch(\'/runs\').then(r=>r.json()).then(runs=>{\n    for(const run of runs)$(\'run\').add(new Option(run,run));\n    if(runs.length)return select();\n    $(\'route-status\').textContent=\'\xe6\x89\xbe\xe4\xb8\x8d\xe5\x88\xb0\xe5\xb7\xb2\xe4\xbf\x9d\xe5\xad\x98\xe7\x9a\x84\xe6\xb8\xac\xe8\xa9\xa6\';\n  }).catch(error);\n</script>\n</html>\n',field={'units': 'm', 'origin': 'bottom left of official diagram; +x right, +y up, yaw CCW from +x', 'width': 3.6, 'height': 2.0, 'black_line_width': 0.02, 'circle': [1.8, 1.0, 0.3], 'walls': [[0.3, 1.5, 0.3, 2.0], [3.1, 0.3, 3.6, 0.3], [0.26, 0.85, 0.26, 1.15], [2.97, 1.06, 3.27, 1.06]], 'gate_walls': [[0.5, 0, 0.5, 0.5], [0, 0.5, 0.12, 0.5], [0.42, 0.5, 0.5, 0.5], [3.08, 1.5, 3.08, 2], [3.33, 1.5, 3.6, 1.5]], 'gates': [{'mouth': [0.27, 0.5], 'heading_deg': -90, 'approach_m': 0.2, 'bounds': [0, 0, 0.5, 0.5]}, {'mouth': [3.205, 1.5], 'heading_deg': 90, 'approach_m': 0.2, 'bounds': [3.08, 1.5, 3.6, 2]}], 'diamonds': [[1.8, 0.18], [1.8, 1.82]], 'diamond_half_diagonal': 0.15, 'starts': {'right': [3.35, 0.16, 180], 'left': [0.15, 1.75, -90]}, 'explore': [[2.58, 0.19], [1.8, 0.18], [0.82, 0.28], [0.28, 0.7], [0.85, 1.1], [0.8, 1.7], [1.8, 1.82], [2.72, 1.68], [3.17, 1.3], [2.78, 0.82], [2.04, 0.56], [1.2, 1.4]], 'note': 'Lengths and openings use AERC 2026.08.31 Fig. 1; positions without dimension arrows are estimates. Survey the printed field.', 'diamond_vertices_xy_m': [[[1.95, 0.17], [1.8, 0.32], [1.65, 0.19], [1.8, 0.04]], None]})
else:
    manage(args,sys.argv[1],sys.argv[2:])
