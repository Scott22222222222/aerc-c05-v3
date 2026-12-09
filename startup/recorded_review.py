"""Render a camera/route session using the existing field replay layout."""
from pathlib import Path
import json
import re
import sys
from datetime import datetime, timezone

HERE = Path(__file__).resolve().parent


def render(directory, data, title):
    page = (HERE/'C05-Preview-Replay.html').read_text(encoding='utf8')
    page = re.sub(r'<label>測試 .*?</label>', '<small>'+title+'</small>',page)
    page = page.replace('<a id="download" class="download" hidden>下載本輪</a>', '')
    page = page.replace('<main>', '<p id="power"></p><main>')
    page = page.replace('<script>', '<section><h2>逐瓶核對</h2><p>按本輪順序跳到紀錄前 1 秒。# 為原始瓶號，座標從場地左下角起算，單位公尺。</p><div id="list"></div><p id="coords"></p></section><script>')
    page = page.replace("'/run/'+encodeURIComponent($('run').value)+'/frame/'+frame", "data.images[frame]")
    page = page.replace("    const state=pose>=0", """    const sample=(rows,maxAge)=>{const j=latest(rows,elapsed,r=>r[0]);return j>=0 && elapsed-rows[j][0]<=maxAge?rows[j][1]:null};
    const health=sample(data.health,7), bat=sample(data.battery,5);
    const fmt=(v,n)=>Number.isFinite(v)?v.toFixed(n):'—';
    const flags=health?.flags;
    const power=flags?.raw==='0x0'?'無告警':flags?.current?.join('、')||flags?.raw||'—';
    $('power').textContent='CPU '+fmt(health?.temperature_c,1)+' °C　5 V 輸入 '+fmt(health?.input_v,2)+' V　供電 '+power+'　電池 '+fmt(bat?.voltage_v,2)+' V（估計 '+fmt(bat?.estimated_percent,0)+'%）';
    const selected=data.contacts[choice], label=num=>String(num+1).padStart(2,'0');
    const col={red:'紅',blue:'藍',yellow:'黃',green:'綠'};
    const car=pose>=0?data.poses[pose][1]:null;
    $('coords').textContent=(selected?label(choice)+' '+(col[selected[2]]||selected[2])+'瓶 #'+selected[1]+'　紀錄 '+selected[0].toFixed(2)+' 秒　瓶位 ('+fmt(selected[3],3)+', '+fmt(selected[4],3)+')　':'')+'車位 '+(car?'('+fmt(car[0],3)+', '+fmt(car[1],3)+')':'—')+'　影格 '+(frame>=0?fmt(data.frames[frame],2)+' 秒':'—');
    if(selected){const marker=$('selected');marker.setAttribute('x',selected[3]);marker.setAttribute('y',y(selected[4])-.045);marker.textContent=label(choice)+' / #'+selected[1]}
    const state=pose>=0""")
    page = page.replace('<g id="targets"></g>', '<g id="targets"></g><text id="selected" font-size=".09" fill="#8c3800" stroke="white" stroke-width=".016" paint-order="stroke"></text>')
    if data.get('survey_cm'):
        page = page.replace('<text id="selected"', '<g id="comparison"></g><text id="selected"')
        page = page.replace('    const state=pose>=0', """    const [mx,my]=data.survey_cm[choice], [,, ,ex,ey]=selected;
    const dx=100*ex-mx, dy=100*ey-my;
    const signed=v=>(v>=0?'+':'')+v.toFixed(1);
    $('coords').textContent+='　實測 ('+mx+', '+my+') cm　估計減實測 ΔX '+signed(dx)+'、ΔY '+signed(dy)+' cm　相距 '+Math.hypot(dx,dy).toFixed(1)+' cm';
    const layer=$('comparison');
    if(layer.dataset.choice!==String(choice)){
      layer.dataset.choice=choice;layer.replaceChildren();
      svg(layer,'line',{x1:ex,y1:y(ey),x2:mx/100,y2:y(my/100),stroke:'#a43f13','stroke-width':'.014'});
      svg(layer,'circle',{cx:ex,cy:y(ey),r:'.034',fill:'#a43f13'});
      svg(layer,'circle',{cx:mx/100,cy:y(my/100),r:'.043',fill:'none',stroke:'#078170','stroke-width':'.015'});
    }
    const state=pose>=0""")
        page = page.replace('單位公尺。</p>', '單位公尺。棕色實點是接觸標記時的估計瓶位，綠色空圈是實測。</p>')
    page = page.replace(" : (states[state]||'此時沒有路線');"," : (states[state]||'此時沒有路線');")
    a=page.index('  async function select()')
    b=page.index("  $('scrub').addEventListener",a)
    page=page[:a]+page[b:]
    page=page[:page.index("  fetch('/runs')")]+"""
    data=PAYLOAD;
    let choice=0;
    field();trailPoints=data.poses.map(row=>point(row[1]));
    $('scrub').max=data.duration;$('play').disabled=$('scrub').disabled=false;
    data.contacts.forEach(([t,id,c],i)=>{const b=document.createElement('button');b.textContent=String(i+1).padStart(2,'0')+' '+({red:'紅',blue:'藍',yellow:'黃',green:'綠'}[c]||c)+' #'+id;b.onclick=()=>{pause();choice=i;elapsed=Math.max(0,t-1);draw()};$('list').append(b)});
    if(!data.contacts.length)$('list').textContent='此輪沒有取得接觸標記。';
    draw();
    </script></html>""".replace('PAYLOAD',json.dumps(data,separators=(',',':')).replace('<','\\u003c'))
    (directory/'camera-route.html').write_text(page,encoding='utf8')


def from_dashboard(directory):
    files=sorted(directory.glob('*.jpg'))
    if not files or not (directory/'dashboard.jsonl').exists():
        return
    times=[datetime.strptime(p.stem.split('_')[-1],'%Y%m%dT%H%M%S%fZ').replace(tzinfo=timezone.utc).timestamp() for p in files]
    origin=times[0]
    data=dict(frames=[t-origin for t in times],images=[p.name for p in files],poses=[],plans=[],contacts=[],health=[],battery=[])
    seen=set()
    for line in (directory/'dashboard.jsonl').read_text(encoding='utf-8-sig').splitlines():
        try:
            row=json.loads(line)
        except json.JSONDecodeError:
            continue
        t=datetime.fromisoformat(row['utc'].replace('Z','+00:00')).timestamp()-origin
        snap=row['data']; data['field']=snap['field']
        age=snap.get('sample_age_seconds')
        data['health'].append([t,snap.get('health') if age is not None and age<7 else None])
        data['battery'].append([t,snap.get('battery')])
        route=snap.get('route') or {}
        data['plans'].append([t,route.get('points') or [],route.get('targets') or []])
        if route.get('pose'):
            data['poses'].append([t,route['pose'],snap.get('phase')])
        for tr in route.get('tracks') or []:
            if isinstance(tr,dict) and tr.get('state')=='attempted' and tr['id'] not in seen:
                seen.add(tr['id']);data['contacts'].append([t,tr['id'],tr['color'],tr['x'],tr['y']])
    if 'field' in data:
        data['duration']=max(data['frames'][-1],data['plans'][-1][0])
        render(directory,data,'電腦端預覽取樣 · 第一張影格為 0 秒')


if __name__=='__main__':
    directory = Path(sys.argv[1])
    from_dashboard(directory)
    if (directory/'dashboard.jsonl').exists():
        from baseline_review import compare_session
        print('Baseline comparison:', compare_session(directory))
