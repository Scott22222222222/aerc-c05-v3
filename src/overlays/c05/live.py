"""ROS 2 consumer. Shadow outputs are the default. Start and stop use explicit ROS services."""
import argparse
from collections import deque
from concurrent.futures import ThreadPoolExecutor
from copy import deepcopy
from dataclasses import dataclass
import json
import math as m
import os
from pathlib import Path
import time

from .ros_input import subscribe
from .reviewed_start import START_SERVICE, route_token
from .planner import Step,follow,route_preview,wheel_limit
from .world import FIELD,Pose,Geometry,World,advance,clamp,crosses_box,wrap,start,ir_block


@dataclass(frozen=True)
class FieldGeometry(Geometry):
    field_height: float = FIELD['height']
    allow_partial_perimeter: bool = False
    central_footprint: bool = False
    race_pivot_cap: float = .23

    def central_clear(self, pose, planning_pad=0.):
        cx,cy,radius = FIELD['circle']
        dx,dy = cx-pose.x,cy-pose.y
        c,s = m.cos(pose.a),m.sin(pose.a)
        forward,lateral = dx*c+dy*s, -dx*s+dy*c
        clearance = radius + FIELD['black_line_width']/2 + self.margin + planning_pad
        for back,front,half in ((-self.rear,self.front,self.body_half),
                                (self.front-.008,self.front,self.plate_half)):
            distance = m.hypot(max(back-forward,forward-front,0.),max(abs(lateral)-half,0.))
            if distance <= clearance:
                return False
        return True

    def perimeter_clear(self, pose, margin=0.):
        width, height = FIELD['width'], self.field_height
        if margin < pose.x < width-margin and margin < pose.y < height-margin:
            return True
        field = ((margin, margin), (width-margin, margin),
                 (width-margin, height-margin), (margin, height-margin))
        return not self.fully_outside(pose, field, FIELD['black_line_width']/2)

    def clear(self, pose, planning_pad=0.):
        if self.central_footprint and not self.central_clear(pose,planning_pad):
            return False
        if self.allow_partial_perimeter:
            if not self.perimeter_clear(pose, planning_pad) or not self.clear_obstacles(pose, planning_pad):
                return False
        else:
            if not super().clear(pose, planning_pad):
                return False
            for f in (-self.rear, self.front):
                for l in (-self.body_half, self.body_half):
                    x,y = pose.xy(f,l)
                    if not (.025 < x < FIELD['width']-.025 and .025 < y < self.field_height-.025):
                        return False
        return not any(crosses_box(seg, pose, self.front+.01, self.rear+.01, self.body_half+.01)
                       for seg in FIELD['walls']+FIELD['gate_walls'])

    def perimeter_command(self, pose, v, w):
        """Leave 2.5 cm of overlap through reaction time and braking."""
        for scale in (1., .72, .44):
            linear, angular = v*scale, w*scale
            horizon = .15 + max(abs(linear)/.65, abs(angular)/2.)
            predictions = [advance(pose,linear,angular,horizon*fraction)
                           for fraction in (.25,.50,.75,1.)]
            if all(self.perimeter_clear(p,.025) and
                   (not self.central_footprint or self.central_clear(p,.012)) for p in predictions):
                return linear, angular
        return 0., 0.

def waiting_for_plan(route, index, age, v, w):
    return not (v or w) and (route is None or index >= len(route.steps) or age > 1.55)


def stationary_plan_fresh(age, requested_pose, pose, waiting):
    # A slow result is usable only if the robot is still at the pose it was planned from.
    return (requested_pose is not None and waiting and .70 < age <= 8.
            and m.hypot(pose.x-requested_pose.x, pose.y-requested_pose.y) <= .025
            and abs(wrap(pose.a-requested_pose.a)) <= .12)


def field_from_odom(origin, anchor):
    yaw = wrap(origin.a-anchor.a)
    x = origin.x-anchor.x*m.cos(yaw)+anchor.y*m.sin(yaw)
    y = origin.y-anchor.x*m.sin(yaw)-anchor.y*m.cos(yaw)
    return Pose(x,y,yaw)

def interp(history,t):
    if not history or t<history[0][0] or t>history[-1][0]+.012: return None
    for (a,p),(b,q) in zip(history,list(history)[1:]):
        if a<=t<=b:
            if b-a>.20: return None
            f=(t-a)/max(.000001,b-a)
            return Pose(p.x+f*(q.x-p.x),p.y+f*(q.y-p.y),wrap(p.a+f*wrap(q.a-p.a)))
    return history[-1][1]

def nav(cfg,drive):
    import rclpy
    from rclpy.qos import qos_profile_sensor_data
    from geometry_msgs.msg import Twist,TwistStamped
    from nav_msgs.msg import Odometry
    from std_msgs.msg import String,UInt8MultiArray
    from std_srvs.srv import Trigger
    from example_interfaces.srv import AddTwoInts
    dims=cfg['measured_front_rear_bodyhalf_platehalf_m']; hit=cfg['hit_half_m']; probes=cfg['probe_xy_m']
    if drive and (not dims or len(dims)!=4 or not hit or not probes or len(probes)!=4):
        raise ValueError('Enter measured vehicle extents, validated hit half-width and four probe positions.')
    if dims and (len(dims)!=4 or any(not m.isfinite(float(x)) or x<=0 for x in dims) or (hit and not 0<hit<=dims[3])):
        raise ValueError('Invalid measured dimensions.')
    clearance=float(cfg.get('clearance_margin_m',.004))
    if not m.isfinite(clearance) or clearance<0: raise ValueError("Invalid field clearance margin.")
    cap = float(cfg.get('guard_wheel_cap_mps', .20))
    if not m.isfinite(cap) or not 0 < cap <= .20:
        raise ValueError('Stock competition profile expects a wheel limit up to 0.20 m/s.')
    lower_half = bool(cfg.get('half_field_practice'))
    partial_perimeter = drive and bool(cfg.get('reviewed_start')) and not lower_half
    g = FieldGeometry(*(dims or [.062,.110,.091,.108]),hit or .070,margin=clearance,wheel_cap_mps=cap,
                      field_height=FIELD['height']/(2 if lower_half else 1),
                      allow_partial_perimeter=partial_perimeter,
                      central_footprint=partial_perimeter and cfg.get('white_lower_diamond',False),
                      race_pivot_cap=cfg.get('pivot_turn_cap_rps',cfg.get('practice_turn_cap_rps',.23)))
    topics=cfg['topics']; cruise=cfg['cruise_mps']
    origin = start(cfg['start'])
    reviewed = bool(cfg.get('reviewed_start')) and drive
    start_nonce = int(os.environ.get('C05_REVIEWED_START_NONCE', '0')) if reviewed else 0
    if reviewed and (cfg.get('planner', 'race') != 'race' or start_nonce <= 0):
        raise ValueError('Reviewed start requires an operator race session.')
    world = World(fixed_yellow_centers=cfg.get('fixed_yellow_centers', False) and cfg.get('planner', 'race') != 'three')
    worker = ThreadPoolExecutor(max_workers=1)
    mode=cfg.get('planner','race')
    half_field = bool(cfg.get('half_field_practice')) and mode=='race'
    trial = mode=='three'
    trial_route=None
    if trial:
        from .field_trial import three_bottle_course
        trial_route=three_bottle_course(cfg,g)
        Planner=None
    elif half_field:
        from .half_planner import HalfPlanner
        from .half_session import HalfSession
        half=HalfSession(HalfPlanner(g,cruise,cfg['practice_turn_cap_rps'],probes),worker)
    elif mode=='race':
        from .race import RacePlanner as Planner
        from .warmup import prepare
        prepare()
    elif mode=='numbered':
        from .coverage import CoveragePlanner as Planner
    else:raise ValueError('Unknown planner mode')
    planner=None if trial or half_field else Planner(g,cruise,start_side=cfg['start'],control_dt=.05)
    yellow_chain = mode == 'race' and bool(cfg.get('opening_yellow_chain',False))
    full_reviewed = reviewed and not half_field
    white_lower = full_reviewed and cfg.get('white_lower_diamond', False)
    rolling_active = False
    rolling = None

    def record_decision(details):
        n.get_logger().info('C05_ROUTE_DECISION '+json.dumps(details,separators=(',',':')))

    def record_route(route, pose, source):
        sections = []
        view_start = len(route.steps)
        if not route.contacts:
            view_start = 0
        elif isinstance(route.key,tuple) and route.key[0]=='rolling_batch' and len(route.key)>2:
            view_start = route.key[2][2]
        for index, step in enumerate(route.steps):
            purpose = ('marker_pass' if step.marker_zone is not None else
                       'pivot' if not step.v and step.w else
                       'observe' if index>=view_start else 'travel')
            if not sections or sections[-1]['purpose'] != purpose:
                sections.append(dict(first_step=index,purpose=purpose))
        record_decision(dict(stage='route_accepted',source=source,key=route.key,
                             targets=sorted(route.contacts),estimated_points=route.score,
                             sections=sections,**route_timing(pose,route.steps,cfg['practice_turn_cap_rps'])))

    if full_reviewed:
        planner.continuous_field = True
        from .half_planner import HalfPlanner
        from .race import ReviewedPasses
        from .world import FIELD as full_field_map
        pass_memory = ReviewedPasses(g,white_lower=white_lower)
        if white_lower:
            from .rolling_batch import (RollingBatch, distinct_targets, in_sweep_strip,
                                        latest_targets, ordered_targets, plan_batch, plan_view,
                                        route_timing, upper_yellow_pending)
            from .white_lower_planner import WhiteLowerPlanner
            opening_planner = WhiteLowerPlanner(g,cruise,cfg['practice_turn_cap_rps'],probes)
            rolling = RollingBatch(worker,g,cruise,cfg['practice_turn_cap_rps'],probes,
                                   ordered=True,audit=record_decision)
        else:
            opening_planner = HalfPlanner(
                g,cruise,cfg['practice_turn_cap_rps'],probes,
                diamond_outward_shift=cfg.get('lower_diamond_outward_shift_m',0.),prefer_rolling=True)
    survey = None
    if white_lower and cfg.get('survey_course') is True:
        from .survey_course import SurveySession, SurveyWorld, SURVEY_RESOURCE
        world = SurveyWorld(SURVEY_RESOURCE['reference'])
        survey = SurveySession(worker,g,cruise,cfg['practice_turn_cap_rps'],probes,
                               SURVEY_RESOURCE,record_decision)
        survey.warm()
    preplan_opening = yellow_chain or reviewed
    if yellow_chain and not half_field and not full_reviewed:
        if not probes or len(probes) != 4:
            raise ValueError('Opening route needs four measured IR probe positions.')
        planner.yellow_chain_probes = probes
    yellow_passage = drive and mode=='race' and cfg.get('yellow_marker_event',False)
    if yellow_passage and not half_field:
        planner.exit_fixed_yellow = True
        planner.marker_probes = probes
    rclpy.init(); n=rclpy.create_node('c05_motion')
    field_broadcaster=None
    if yellow_passage and cfg.get('publish_field_registration',False):
        from geometry_msgs.msg import TransformStamped
        from tf2_ros import TransformBroadcaster
        field_broadcaster=TransformBroadcaster(n)
    typ=TwistStamped if cfg['twist_stamped'] else Twist
    dest=topics['cmd'] if drive else topics['shadow']
    pub=n.create_publisher(typ,dest,10)
    tracks_pub=n.create_publisher(String,"/c05/tracks",5)
    plan_pub=n.create_publisher(String,"/c05/plan",5)
    yellow_pub=n.create_publisher(String,'/c05/v5/yellow_passage',1) if yellow_passage else None
    history=deque(maxlen=300); anchor=None; pose=None
    start_t=None; done=False; route=None; pending=None; idx=0; v=w=0.
    last_ir=last_cam=last_odom=float('-inf'); ir=[]; last_obs_stamp=-1.; last_plan=-10.; route_birth=-10.; request_time=-10.
    stationary_request_pose=None
    first_camera_at=None
    if drive and (dest!='/c05/v5/cmd_vel' or not cfg['twist_stamped']):
        raise ValueError('B3 field kit expects the existing stamped Guard request input.')
    status_pub=n.create_publisher(String,topics['status'],10)
    reason='waiting_for_start'; guard_data={}; last_guard=float('-inf'); last_plan_ms=None
    def guard_cb(msg):
        nonlocal guard_data,last_guard
        try: data=json.loads(msg.data)
        except ValueError:return
        if isinstance(data,dict):guard_data=data;last_guard=time.monotonic()
    from diamond_model import MARKER_NEAR_M, PassageAnchor
    measured=PassageAnchor()
    observer_sub=measured.listen(n) if reviewed else None
    locked_zone=None
    released_zone=None
    yellow_follow_on=None
    from .world import diamond_vertices, advance
    def emit(lin,ang):
        nonlocal locked_zone,released_zone,reason,done
        if yellow_pub is not None:
            zone = None
            if lin>0 and route is not None and idx<len(route.steps):
                zone=route.steps[idx].marker_zone
            if reviewed and pose is not None:
                if released_zone is not None and g.fully_outside(
                        pose,diamond_vertices(released_zone),MARKER_NEAR_M):
                    released_zone=None
                current=locked_zone if locked_zone is not None else zone
                if current is not None and current!=released_zone:
                    polygon=diamond_vertices(current)
                    current_pose=(pose.x,pose.y,pose.a)
                    corrected=measured.corrected(
                        current,n.get_clock().now().nanoseconds*1e-9,current_pose,
                        exit_polygon=polygon if locked_zone is not None else None)
                    map_only=corrected is None and current not in measured.registered_zones
                    if map_only:
                        corrected=current_pose
                    if corrected is None and locked_zone is not None:
                        zone=locked_zone
                        lin=ang=0.
                    elif corrected is not None:
                        estimate=Pose(*corrected)
                        paint_clearance=.025 if map_only else .014
                        if not g.fully_outside(estimate,polygon,paint_clearance):
                            locked_zone=zone=current
                            ang=0.
                            if lin>0 and not all(
                                    g.clear(advance(estimate,lin,0.,dt)) for dt in (.10,.35,.50)):
                                lin=0.
                        elif locked_zone is not None:
                            released_zone=locked_zone
                            locked_zone=None
                            zone=released_zone
                if zone is None and locked_zone is None:
                    # Allow the guard to classify a mapped diamond contact during a turn.
                    # This scope never authorizes the reading by itself.
                    for nearby in ((0,) if half_field else (0,1)):
                        if not g.fully_outside(pose,diamond_vertices(nearby),MARKER_NEAR_M):
                            zone=nearby
                            break
            elif reviewed and locked_zone is not None:
                lin=ang=0.
            event=String()
            event.data=json.dumps([n.get_clock().now().nanoseconds/1e9,zone])
            yellow_pub.publish(event)
        turn_limit=cfg.get('practice_turn_cap_rps',.23)
        if lin == 0.:
            turn_limit=g.race_pivot_cap
        scale=min(1., cruise/max(cruise,abs(lin)), turn_limit/max(turn_limit,abs(ang)))
        lin=clamp(lin*scale,-cruise,cruise)
        ang=clamp(ang*scale,-turn_limit,turn_limit)
        if full_reviewed and pose is not None and (lin or ang):
            lin,ang=g.perimeter_command(pose,lin,ang)
            if not (lin or ang):
                reason='field_clearance_predicted' if g.central_footprint else 'perimeter_crossing_predicted'
                if survey is not None:
                    done=True
        msg=typ()
        if cfg['twist_stamped']:
            msg.header.stamp=n.get_clock().now().to_msg(); msg.header.frame_id=cfg.get('command_frame','base_link'); tw=msg.twist
        else: tw=msg
        tw.linear.x=float(lin);tw.angular.z=float(ang);pub.publish(msg)
    def odometry(msg):
        nonlocal anchor,pose,last_odom
        q=msg.pose.pose.orientation; pt=msg.pose.pose.position
        a=m.atan2(2*(q.w*q.z+q.x*q.y),1-2*(q.y*q.y+q.z*q.z))
        if not all(m.isfinite(k) for k in (a,pt.x,pt.y,msg.twist.twist.linear.x,msg.twist.twist.angular.z)): return
        now=time.monotonic(); h=msg.header.stamp; t=h.sec+1e-9*h.nanosec
        if history and t<=history[-1][0]: return
        if anchor is None: anchor=Pose(pt.x,pt.y,a)
        if field_broadcaster is not None and msg.header.frame_id==cfg.get('odom_frame','odom'):
            registration=field_from_odom(origin,anchor)
            transform=TransformStamped()
            transform.header.stamp=msg.header.stamp
            transform.header.frame_id='field'
            transform.child_frame_id=msg.header.frame_id
            transform.transform.translation.x=registration.x
            transform.transform.translation.y=registration.y
            transform.transform.rotation.z=m.sin(registration.a/2)
            transform.transform.rotation.w=m.cos(registration.a/2)
            field_broadcaster.sendTransform(transform)
        rot=origin.a-anchor.a; dx,dy=pt.x-anchor.x,pt.y-anchor.y
        pose=Pose(origin.x+dx*m.cos(rot)-dy*m.sin(rot),origin.y+dx*m.sin(rot)+dy*m.cos(rot),wrap(a+rot))
        history.append((t,pose)); last_odom=now
    def vision(msg):
        nonlocal first_camera_at,last_cam,last_obs_stamp
        try:
            ts,rows=json.loads(msg.data)
            if not history or ts<=last_obs_stamp or history[-1][0]-ts>.65: return
            camera_pose=interp(history,ts)
            if camera_pose is None: return
            obs=[(color,*camera_pose.xy(float(x),float(y))) for color,x,y in rows if m.isfinite(x) and m.isfinite(y)]
        except (ValueError,TypeError): return
        now=time.monotonic();last_obs_stamp=ts;last_cam=now
        if first_camera_at is None:
            first_camera_at=now
        if survey is None or route is not None:
            world.observe(obs,now-(history[-1][0]-ts),camera_pose)
    def sensors(msg):
        nonlocal last_ir,ir
        if len(msg.data)==4 and all(i in (0,1) for i in msg.data):
            ir=list(msg.data);last_ir=time.monotonic()
    def unavailable(now):
        if pose is None or now-last_odom>=.25:return 'waiting_odom'
        if g.central_footprint and not g.central_clear(pose):return 'central_footprint_blocked'
        if not g.clear(pose):return 'pose_clearance'
        if now-last_cam>=.85:return 'waiting_camera'
        if drive and now-last_ir>=.30:return 'waiting_ir'
        if drive and (now-last_guard>=.35 or not guard_data.get('ready')):return 'waiting_guard'
        if drive and (guard_data.get('ir_locked') or guard_data.get('boundary_latched')):return 'guard_boundary'
        return ''
    def ready(now):return not unavailable(now)
    def opening_token():
        return route_token(route.steps[idx:]) if reviewed and route is not None else 0

    def begin(req,res):
        nonlocal start_t, route_birth
        nonlocal rolling_active
        now=time.monotonic()
        if reviewed and (done or start_t is not None or not ready(now)
                         or (survey is not None and survey.route_revision != world.revision)
                         or route is None or idx >= len(route.steps) or req.b != start_nonce
                         or any(s.marker_zone not in ((None,0) if half_field else (None,0,1))
                                for s in route.steps)
                         or m.hypot(pose.x-route.steps[idx].p.x,pose.y-route.steps[idx].p.y)>.035
                         or abs(wrap(pose.a-route.steps[idx].p.a))>.15):
            res.sum=0
            return res
        if done or start_t is not None: res.message='Restart node at start pose for another match.'
        elif not ready(now): res.message=unavailable(now)
        elif reviewed and (not opening_token() or req.a != opening_token()):
            res.sum=0; return res
        elif not reviewed and preplan_opening and (
            route is None or m.hypot(pose.x-route.steps[0].p.x,pose.y-route.steps[0].p.y)>.07
            or abs(wrap(pose.a-route.steps[0].p.a))>.25
        ):
            res.message='waiting_for_opening_route_at_start_pose'
        else:
            start_t=now
            if preplan_opening:
                route_birth=now
            if reviewed:
                if half_field:
                    half.generation += 1
                    half.last_request = now
                elif full_reviewed:
                    if rolling is not None and route.contacts:
                        rolling_active = True
                    else:
                        planner.saved = (route,idx,now+60.,None)
                    pass_memory.set_route(route,world.targets())
                res.sum=req.a
                return res
            res.success=True
            res.message='Three-bottle trial started.' if trial else '60 s match started.'
        return res
    def halt(req,res):
        nonlocal done,reason
        done=True;reason='operator_stop';emit(0,0);res.success=True;res.message='Stopped.';return res
    def publish_tracks():
        if plan_pub.get_subscription_count():
            msg=String()
            route_tracks=world.tracks if survey is not None or not white_lower else distinct_targets(world.targets())
            preview=route_preview(route,idx,route_tracks,g)
            if survey is not None:
                preview['batch_pending']=survey.future is not None
                if route:
                    by_id={b.id:b for b in world.tracks}
                    preview['targets']=[[i,by_id[i].color,*route.survey_positions[i]] for i in route.key[1]
                                        if route.survey_ends[i]>=idx]
            if survey is None and rolling is not None and start_t is not None:
                preview.update(sweep_zone=rolling.zone,
                               next_batch=sorted(rolling.candidate.contacts) if rolling.candidate else [],
                               batch_pending=rolling.future is not None or pending is not None)
            msg.data=json.dumps(dict(preview,review_token=opening_token(),sector=('half' if half_field else 'three' if trial else getattr(planner,'sector',0)), deferred=(half.deferred if half_field else []), updates=(half.updates if half_field else None)))
            plan_pub.publish(msg)
        if tracks_pub.get_subscription_count():
            m_out=String();m_out.data=json.dumps([vars(b) for b in world.tracks]);tracks_pub.publish(m_out)
    def publish_status():
        msg=String()
        msg.data=json.dumps(dict(state=reason,mode=mode,review_token=opening_token(),finished=done,ir=ir,
            reviewed_passed_targets=sorted(pass_memory.passed) if full_reviewed else [],
            outside_field=g.outside_field(pose) if pose else None,
            guard=guard_data.get('reason'),planning_wall_ms=last_plan_ms,pose=[pose.x,pose.y,pose.a] if pose else None))
        status_pub.publish(msg)
    def tick():
        nonlocal v,w,route,idx,pending,last_plan,done,route_birth,request_time,reason,last_plan_ms
        nonlocal locked_zone,released_zone,yellow_follow_on
        nonlocal stationary_request_pose
        nonlocal rolling_active
        now=time.monotonic(); elapsed=now-start_t if start_t is not None else 0.
        practice = full_reviewed and cfg.get('practice_no_time_limit') is True
        remaining = 60. if practice else 60. - elapsed
        if not practice and not done and elapsed >= (15. if trial else 60.):
            done=True;reason='time_limit'
        if done or not ready(now):
            if not done:reason=unavailable(now)
            if survey is not None:
                if start_t is not None and not ready(now):
                    done=True
                v=w=0.
                emit(0.,0.)
                return
            if trial and start_t is not None:done=True
            if half_field: half.reset()
            v=w=0.;route=None;emit(v,w)
            if full_reviewed:
                pass_memory.set_route(None,())
            if rolling is not None:
                rolling.clear()
                rolling_active=False
            # Ignore stale planning results after a sensor loss.
            if pending and pending.done(): pending=None
            request_time=-100.;stationary_request_pose=None;return
        running=start_t is not None
        if survey is None and not half_field and not running and (not preplan_opening or route is not None):
            reason='ready'
            v=w=0.;emit(v,w);return
        if not running and now-first_camera_at<.45:
            reason='collecting_opening_observations'
            emit(0,0)
            return
        if running:
            if rolling is not None:
                rolling.observe_zone(pose)
            pending_yellow = [b for b in world.tracks if b.fixed and b.state == 'standing']
            standing = [b for b in world.tracks if b.state == 'standing'] if rolling is not None else []
            world.sweep(pose,now,g)
            for bottle in standing:
                if bottle.state == 'attempted':
                    record_decision(dict(stage='contact_attempt',target=bottle.id,
                                         color=bottle.color,knockdown_confirmed=None))
            if full_reviewed and route is not None:
                pass_memory.observe(pose)
            if reviewed:
                contacted = next((b.zone for b in pending_yellow if b.state == 'attempted'),None)
                if contacted is not None:
                    if route:
                        yellow_follow_on=next(
                            (step.yellow_follow_on for step in route.steps
                             if step.marker_zone==contacted and step.yellow_follow_on is not None),
                            None)
                    released_zone=contacted
                    locked_zone=None
        if survey is not None:
            budget=300. if practice else remaining
            route,idx,revised=survey.update(route,idx,Step(pose,v,w),world,pass_memory.passed,
                                           now,budget,running,locked_zone)
            last_plan_ms=survey.last_wall_ms
            if revised:
                pass_memory.set_route(route,world.targets())
                record_route(route,pose,'survey_correction' if running else 'survey_opening')
            if not running or route is None:
                reason='ready' if route and survey.route_revision==world.revision else 'waiting_for_route'
                v=w=0.
                emit(0.,0.)
                return
            v,w,idx=follow(pose,route,idx,v,w,cruise,.05,g,
                           straight_marker=locked_zone is not None,rolling_handoff=True)
            reason='following_route'
            if idx>=len(route.steps) or not (v or w):
                done=True
                reason=('survey_complete' if m.hypot(pose.x-route.steps[-1].p.x,
                                                      pose.y-route.steps[-1].p.y)<.026
                        else 'survey_follower_stopped')
                v=w=0.
            elif probes and ir_block(pose,v,w,ir,g,probes):
                done=True
                reason='mapped_ir_stop'
                v=w=0.
            v,w=wheel_limit(v,w,cfg['guard_wheel_cap_mps'])
            emit(v,w)
            return
        if yellow_follow_on is not None:
            if (route is not None and idx<len(route.steps)
                    and any(b.id==yellow_follow_on and b.state=='standing' for b in world.tracks)):
                v,w,idx=follow(pose,route,idx,v,w,cruise,.05,g)
                if half_field:
                    half.index=idx
                reason='following_planned_bottle_after_yellow'
                if probes and ir_block(pose,v,w,ir,g,probes):
                    v=w=0.
                    reason='mapped_ir_stop'
                v,w=wheel_limit(v,w,cfg['guard_wheel_cap_mps'])
                emit(v,w)
                return
            yellow_follow_on=None
        if trial:
            if route is None:route=trial_route
            v,w,idx=follow(pose,route,idx,v,w,cruise,.05,g)
            if idx>=len(route.steps):
                dest_pose=route.steps[-1].p;done=True;v=w=0.
                reason='course_end' if m.hypot(pose.x-dest_pose.x,pose.y-dest_pose.y)<.04 else 'no_clear_course'
            else:reason='following_course'
            if probes and ir_block(pose,v,w,ir,g,probes):
                done=True;reason='mapped_ir_stop';v=w=0.
            v,w=wheel_limit(v,w,cfg['guard_wheel_cap_mps'])
            emit(v,w);return
        if half_field:
            targets = world.targets()
            half.tick(Step(pose,v,w),targets,60.-elapsed,running,now)
            route,idx=half.route,half.index
            last_plan_ms=half.last_ms
            if not running or not route:
                reason='ready' if route and not running else 'waiting_for_route'
                v=w=0.;emit(v,w);return
            v,w,idx=follow(pose,route,idx,v,w,cruise,.05,g)
            half.index=idx
            reason='following_route' if v or w else 'route_hold'
            if probes and ir_block(pose,v,w,ir,g,probes):
                v=w=0.;half.reset();route=None;reason='mapped_ir_stop'
            v,w=wheel_limit(v,w,cfg['guard_wheel_cap_mps'])
            emit(v,w);return
        if rolling_active:
            next_batch = (rolling.update(route,idx,pose,world.targets(),pass_memory.passed,now,remaining)
                          if locked_zone is None else None)
            if next_batch is not None:
                route,idx,route_birth = next_batch,0,now
                pass_memory.set_route(route,world.targets())
                record_route(route,pose,'rolling_handoff')
                n.get_logger().info(f'C05_ROLLING_HANDOFF targets={sorted(route.contacts)}')
            v,w,idx=follow(pose,route,idx,v,w,cruise,.05,g,
                           straight_marker=locked_zone is not None,rolling_handoff=True)
            reason='following_route'
            if idx>=len(route.steps) or not (v or w):
                rolling.clear()
                rolling_active=False
                route=None;idx=0;v=w=0.
                pass_memory.set_route(None,())
                last_plan=-10.
                reason='waiting_for_route'
            elif probes and ir_block(pose,v,w,ir,g,probes):
                rolling.clear()
                rolling_active=False
                route=None;idx=0;v=w=0.
                pass_memory.set_route(None,())
                last_plan=-10.
                reason='mapped_ir_stop'
            v,w=wheel_limit(v,w,cfg['guard_wheel_cap_mps'])
            emit(v,w);return
        if pending is not None and pending.done():
            new,last_plan_ms=pending.result();pending=None
            if (full_reviewed and running and new.contacts & pass_memory.passed
                    and (route is None or new.key != route.key)):
                # A worker may have started planning just before this bottle was passed.
                planner.saved=None
                last_plan=-10.
                new=None
            plan_age=now-request_time
            stationary_result = full_reviewed and running and stationary_plan_fresh(
                plan_age, stationary_request_pose, pose,
                waiting_for_plan(route,idx,now-route_birth,v,w))
            plan_fresh = plan_age<=.70 or stationary_result or (
                yellow_chain and (not full_reviewed or not running) and route is None and not v and not w
                and request_time>0 and (plan_age<=8. or (preplan_opening and not running))
            )
            if new is not None and plan_fresh and not new.steps:
                route=None;idx=0
                if full_reviewed and running:
                    pass_memory.set_route(None,())
            if new is not None and plan_fresh and new.steps and m.hypot(pose.x-new.steps[0].p.x,pose.y-new.steps[0].p.y)<.14:
                route=new;idx=0;route_birth=now if yellow_chain or stationary_result else request_time
                if rolling is not None:
                    rolling.accept(route)
                    record_route(route,pose,'replan' if running else 'opening')
                if full_reviewed and running:
                    pass_memory.set_route(route,world.targets())
                    # Keep planning while following a fallback bottle route or a
                    # field-view approach. The next fresh sighting can take over at its exit.
                    marked_yellow = isinstance(route.key,tuple) and route.key[0] in ('fixed_yellow','rolling_batch')
                    if (rolling is not None and route.tracked and not route.precision
                            and route.steps[-1].v>0 and (marked_yellow or all(s.marker_zone is None for s in route.steps))
                            and (route.contacts or (isinstance(route.key,tuple) and
                                                    route.key[0]=='region_view'))):
                        rolling_active=True
        marker_tail=yellow_passage and route and route.steps and route.steps[-1].marker_zone is not None
        planned_done = mode=='race' and route and route.tracked and not route.precision and route.contacts and route.contacts.isdisjoint(b.id for b in world.targets()) and not marker_tail
        if pending is None and (now-last_plan>.65 or (planned_done and now-last_plan>.05) or ((route is None or idx>=len(route.steps)) and now-last_plan>.13)):
            # Snapshot all mutable inputs, so perception keeps running while the next route is evaluated.
            last_plan=request_time=now
            opening=full_reviewed and not running
            stationary_request_pose=pose if full_reviewed and running and waiting_for_plan(
                route,idx,now-route_birth,v,w) else None
            passed=frozenset(pass_memory.passed) if full_reviewed else frozenset()
            sweep = rolling.planning_zone(pose) if rolling is not None else None
            visited = frozenset(rolling.visited_views) if rolling is not None else frozenset()
            history = tuple(rolling.history) if rolling is not None else ()
            surveyed=rolling.left_surveyed if rolling is not None else True
            can_advance=rolling.can_advance(sweep) if rolling is not None else True
            def compute(s,bs,rem,stamp,observed_at,passed,sweep,visited,surveyed,can_advance):
                before=time.monotonic()
                if opening:
                    visible=[b for b in bs if b.y < full_field_map['height']/2]
                    result,_=opening_planner.choose(s,visible,min(rem,45.),
                                                    audit=record_decision if rolling is not None else None)
                else:
                    planner.visit_pose(s.p,stamp)
                    options={'observed_at': observed_at, 'passed_targets': passed} if full_reviewed else {}
                    if sweep is not None:
                        visible=ordered_targets(latest_targets(bs,passed,observed_at),sweep,surveyed,can_advance)
                        upper_pending=upper_yellow_pending(bs,passed)
                        result=plan_batch(s,visible,rem,g,cruise,cfg['practice_turn_cap_rps'],probes,sweep,
                                          surveyed,upper_pending,history=history,audit=record_decision)
                        if result is None:
                            result=plan_view(s,visited,rem,g,cruise,cfg['practice_turn_cap_rps'],sweep,
                                             surveyed,can_advance,upper_pending=upper_pending,history=history,
                                             audit=record_decision)
                        if result is None:
                            result=planner.choose(s,list(visible.values()),rem,stamp,**options)
                            if not result.contacts or not in_sweep_strip(result.steps,sweep,sweep+int(can_advance)):
                                record_decision(dict(stage='fallback_rejected',sector=sweep,
                                                     reason='targetless_fallback' if not result.contacts else 'outside_sweep'))
                                result.steps=[]
                                planner.saved=None
                    else:
                        result=planner.choose(s,bs,rem,stamp,**options)
                return result,round((time.monotonic()-before)*1000,2)
            pending=worker.submit(compute,Step(pose,v,w),deepcopy(world.targets()),remaining,
                                  elapsed,now,passed,sweep,visited,surveyed,can_advance)
        if not running or route is None or now-route_birth>1.55:
            reason='waiting_for_route'
            v=w=0.;emit(v,w);return
        v,w,idx=follow(pose,route,idx,v,w,cruise,.05,g,
                       straight_marker=full_reviewed and locked_zone is not None,
                       rolling_handoff=full_reviewed)
        reason='following_route' if v or w else 'route_hold'
        if probes and ir_block(pose,v,w,ir,g,probes):
            v=w=0.;route=None;reason='mapped_ir_stop'
            if full_reviewed:
                request_time=-100.;stationary_request_pose=None
                pass_memory.set_route(None,())
        v,w=wheel_limit(v,w,cfg['guard_wheel_cap_mps'])
        emit(v,w)
    handles=[subscribe(n,String,topics['guard'],guard_cb,qos_profile_sensor_data),n.create_timer(.1,publish_status),subscribe(n,Odometry,topics['odom'],odometry,qos_profile_sensor_data),
             subscribe(n,String,topics['detections'],vision,10),
             subscribe(n,UInt8MultiArray,topics['ir'],sensors,qos_profile_sensor_data),
             (n.create_service(AddTwoInts,START_SERVICE,begin) if reviewed else n.create_service(Trigger,'/c05/start',begin)),n.create_service(Trigger,'/c05/stop',halt),n.create_timer(.05,tick),n.create_timer(.5,publish_tracks)]
    n.get_logger().info('Velocity output '+dest)
    from rclpy.executors import ExternalShutdownException
    from rclpy._rclpy_pybind11 import RCLError
    try:
        rclpy.spin(n)
    except (ExternalShutdownException,RCLError):
        if rclpy.ok():
            raise
    except KeyboardInterrupt:
        pass
    finally:
        if rclpy.ok(): emit(0,0)
        worker.shutdown(wait=True,cancel_futures=True);n.destroy_node()
        if rclpy.ok(): rclpy.shutdown()

def gpio(cfg):
    import rclpy
    from std_msgs.msg import UInt8MultiArray
    from gpiozero import DigitalInputDevice
    from gpiozero.pins.lgpio import LGPIOFactory
    pins=cfg['bcm_gpio_pins']; pol=cfg['ir_active_low']
    if not pins or len(set(pins))!=4 or len(pol)!=4 or cfg['lgpio_chip'] is None: raise ValueError('Set chip, four BCM input pins and their polarity.')
    factory=LGPIOFactory(chip=cfg['lgpio_chip'])
    inputs=[DigitalInputDevice(pin,pull_up=None,active_state=not low,pin_factory=factory) for pin,low in zip(pins,pol)]
    rclpy.init();n=rclpy.create_node('c05_ir');p=n.create_publisher(UInt8MultiArray,cfg['topics']['ir'],10)
    def send():
        msg=UInt8MultiArray();msg.data=[int(i.is_active) for i in inputs];p.publish(msg)
    tm=n.create_timer(.04,send)
    try: rclpy.spin(n)
    finally:
        for d in inputs:d.close()
        factory.close();n.destroy_node()
        if rclpy.ok():rclpy.shutdown()
if __name__=='__main__':
    a=argparse.ArgumentParser();a.add_argument('mode',choices=['vision','ir','shadow','drive'])
    a.add_argument('--config',type=Path,default=Path(__file__).with_name('live_settings.json'));args=a.parse_args()
    cfg=json.loads(args.config.read_text())
    if args.mode=='vision':
        from .vision import serve
        serve(cfg)
    elif args.mode=='ir':gpio(cfg)
    else:nav(cfg,args.mode=='drive')
