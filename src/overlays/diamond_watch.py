"""Image-time TF registration of mapped diamond stripes. Publishes observations only."""
import json
import math
import sys
from pathlib import Path
import cv2
import rclpy
from cv_bridge import CvBridge
from rclpy.qos import DurabilityPolicy, HistoryPolicy, QoSProfile, qos_profile_sensor_data
from rclpy.time import Time
from sensor_msgs.msg import Image, CameraInfo
from std_msgs.msg import String
from tf2_msgs.msg import TFMessage
from tf2_ros import Buffer, TransformException
from c05.ros_input import subscribe
from diamond_model import DiamondCamera, NODE, TOPIC

root=Path(__file__).resolve().parent
cfg=json.loads(Path(sys.argv[1]).read_text())
field=json.loads((root/'yellow-marker-guard/diamond_field_candidate.json').read_text())
polys=sorted(field['vision_lines']['passable_markers_xy_m'],key=lambda p:sum(y for x,y in p))
bias=cfg['diamond_camera_bias_m']
rclpy.init()
node=rclpy.create_node(NODE)
tf=Buffer()
bridge=CvBridge()
pub=node.create_publisher(String,TOPIC,5)
pending=None
info=None
detector=None
key=None
last=-math.inf
cv2.setNumThreads(1)

def rgb(msg):
    global pending
    pending=msg
def calibration(msg):
    global info
    info=msg

def dynamic_transforms(msg):
    for transform in msg.transforms:
        tf.set_transform(transform, 'default_authority')

def static_transforms(msg):
    for transform in msg.transforms:
        tf.set_transform_static(transform, 'default_authority')

def update():
    global pending,detector,key,last
    if pending is None or info is None: return
    img=pending
    stamp=Time.from_msg(img.header.stamp)
    t=stamp.nanoseconds*1e-9
    age=node.get_clock().now().nanoseconds*1e-9-t
    if t<=last or not 0<=age<=.35: pending=None;return
    try: tr=tf.lookup_transform('field','base_link',stamp).transform
    except TransformException: return
    if (img.width,img.height,img.header.frame_id)!=(info.width,info.height,info.header.frame_id):return
    k=(info.k[0],info.k[4],info.k[2],info.k[5])
    if min(k[:2])<=0: return
    if key!=k:
        detector=DiamondCamera(k,cfg['camera_mount_m_deg']);key=k
    last=t;pending=None
    q=tr.rotation
    a=math.atan2(2*(q.w*q.z+q.x*q.y),1-2*(q.y*q.y+q.z*q.z))
    p=(tr.translation.x,tr.translation.y,a)
    if not all(map(math.isfinite,p)) or abs(q.x)>.1 or abs(q.y)>.1:return
    image=bridge.imgmsg_to_cv2(img,'bgr8')
    for zone,poly in enumerate(polys):
        delta=detector.observe(image,p,poly)
        if delta is None: continue
        c,s=math.cos(a),math.sin(a)
        shift=[delta[0]+c*bias[0]-s*bias[1],delta[1]+s*bias[0]+c*bias[1]]
        msg=String();msg.data=json.dumps([zone,t,p,shift]);pub.publish(msg)
subscribe(node, Image, cfg['topics']['rgb'], rgb, qos_profile_sensor_data)
subscribe(node, CameraInfo, cfg['topics']['info'], calibration, qos_profile_sensor_data)
subscribe(node, TFMessage, '/tf', dynamic_transforms, QoSProfile(
    depth=100, durability=DurabilityPolicy.VOLATILE, history=HistoryPolicy.KEEP_LAST))
subscribe(node, TFMessage, '/tf_static', static_transforms, QoSProfile(
    depth=100, durability=DurabilityPolicy.TRANSIENT_LOCAL, history=HistoryPolicy.KEEP_LAST))
timer=node.create_timer(.20,update)
try:
    rclpy.spin(node)
except KeyboardInterrupt:
    pass
finally:
    node.destroy_node()
    if rclpy.ok():rclpy.shutdown()
