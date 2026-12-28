"""Run blender -b --factory-startup -P scripts/Studio.py from the project root."""
import bpy as b, math, json
from mathutils import Vector
from bpy_extras.object_utils import world_to_camera_view
from pathlib import Path
out=Path.cwd()/'build/qc/film'
out.mkdir(parents=True,exist_ok=True)
s=b.context.scene
b.ops.object.select_all(action='SELECT')
b.ops.object.delete()
s.render.engine='CYCLES'
s.cycles.samples=12
s.cycles.use_denoising=True
s.cycles.max_bounces=4
s.render.film_transparent=True
s.render.image_settings.color_mode='RGBA'
s.render.resolution_x=2200
s.render.resolution_y=1500
s.render.resolution_percentage=100
s.world.use_nodes=True
s.world.node_tree.nodes['Background'].inputs[0].default_value=(.09,.105,.14,1)
def mat(name,v,metal,rough):
 m=b.data.materials.new(name)
 m.use_nodes=True
 sh=m.node_tree.nodes.get('Principled BSDF')
 sh.inputs['Base Color'].default_value=(*v,1)
 sh.inputs['Metallic'].default_value=metal
 sh.inputs['Roughness'].default_value=rough
 return m
alu=mat('satin',(.29,.315,.36),.93,.27)
chrome=mat('machined',(.56,.59,.63),1,.14)
dark=mat('graphite',(.042,.048,.06),.85,.27)
key=mat('keys',(.011,.013,.016),.17,.39)
glass=mat('glass',(.001,.002,.004),.2,.085)
def box(x,y,z,w,d,h,r,m):
 b.ops.mesh.primitive_cube_add(location=(x,y,z))
 o=b.context.object
 o.dimensions=(w,d,h)
 b.ops.object.transform_apply(location=False,rotation=False,scale=True)
 o.parent=root
 o.data.materials.append(m)
 if r:
  bevel=o.modifiers.new('radius','BEVEL')
  bevel.width=r
  bevel.segments=8
  o.modifiers.new('normals','WEIGHTED_NORMAL')
 return o
def aim(o,target):
 o.rotation_euler=(Vector(target)-o.location).to_track_quat('-Z','Y').to_euler()
for xyz,power,size,height,color in [((-4,-3,6),750,5,.6,(1,.96,.9)),((4,1,3),950,1,5,(.8,.87,1)),((-4,1,1),700,.35,4,(.18,.48,1)),((1,-4,-3),195,5,.28,(.7,.82,1)),((0,2,5),520,5,2,(1,1,1))]:
 b.ops.object.light_add(type='AREA',location=xyz)
 o=b.context.object
 o.data.energy=power
 o.data.shape='RECTANGLE'
 o.data.size=size
 o.data.size_y=height
 o.data.color=color
 aim(o,(0,0,0))
b.ops.object.camera_add()
cam=b.context.object
s.camera=cam
cam.data.lens=62
for name,h,ang,dist,elev in [('mac',2.5,12,12.55,2.18),('tv',2.25,-5,9.1,.55),('phone',2.75,-14,9.35,1.15)]:
 b.ops.object.empty_add(type='PLAIN_AXES')
 root=b.context.object
 root.rotation_euler.z=math.radians(ang)
 cam.location=(0,-dist,elev)
 aim(cam,(0,0,-.54 if name=='mac' else (-.28 if name=='tv' else 0)))
 if name=='mac':
  box(0,.06,0,4.14,.115,h+.16,.055,alu)
  box(0,0,0,4.12,.033,h+.14,.016,glass)
  box(0,-1.29,-1.397,4.2,2.77,.158,.076,alu)
  box(0,-.19,-1.32,3.71,.12,.074,.035,dark)
  box(0,-.963,-1.315,3.57,1.35,.035,.016,dark)
  for j in range(6):
   for i in range(14):
    if j==5 and 4<i<10: continue
    box(0 if j==5 and i==4 else (i-6.5)*.251,-.43-j*.214,-1.278,1.48 if j==5 and i==4 else .229,.187,.048,.021,key)
    if j<5:
     box((i-6.5)*.251,-.43-j*.214,-1.253,.026,.01,.002,0,alu)
  box(0,-2.08,-1.316,1.68,.89,.01,.004,dark)
  box(0,-2.08,-1.31,1.665,.88,.01,.004,alu)
  box(0,-2.671,-1.345,.69,.033,.056,.016,dark)
  for i in [-1,1]:
   for k in range(5):
    box(i*(1.86+k*.029),-.98,-1.316,.009,1.22,.011,.004,dark)
   box(i*1.54,-2.28,-1.49,.52,.16,.05,.02,key)
 elif name=='tv':
  box(0,.06,0,4.075,.124,h+.077,.029,dark)
  box(0,-.008,0,4.036,.022,h+.04,.01,glass)
  box(0,.08,-1.395,.55,.24,.55,.035,dark)
  box(0,-.05,-1.66,1.99,.93,.08,.036,alu)
  box(0,-.02,-1.156,.2,.079,.034,.012,key)
 else:
  for y,m in [(.13,alu),(-.034,chrome),(-.063,glass)]:
   o=box(0,y,0,4.22 if y>0 else 4.18,.44,2.96 if y>0 else 2.92,.208,m)
  for x in (-1.24,.89,1.38):
   box(x,.04,1.473,.4,.1,.048,.021,chrome)
  for z in (-.96,.96):
   box(2.106,.04,z,.014,.24,.032,.005,dark)
  box(2.11,.04,0,.016,.104,.32,.008,key)
  for i in range(6):
   box(2.11,.04,-.68+.069*i,.016,.048,.033,.007,key)
 b.context.view_layer.update()
 coords=[]
 for x,z in [(-2,h/2),(2,h/2),(2,-h/2),(-2,-h/2)]:
  p=world_to_camera_view(s,cam,root.matrix_world@Vector((x,-.284 if name=='phone' else -.02,z)))
  coords.append([2200*p.x,1500*(1-p.y)])
 (out/(name+'.json')).write_text(json.dumps(coords))
 s.render.filepath=str(out/(name+'.png'))
 b.ops.render.render(write_still=True)
 for child in list(root.children):
  b.data.objects.remove(child,do_unlink=True)
 b.data.objects.remove(root,do_unlink=True)
