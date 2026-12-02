"""Build the unfolded remote's layered stage. Run with Blender -b --factory-startup -P design/studio_room.py."""
import json
import math
from pathlib import Path
import random
import sys
import tempfile
import bpy
import numpy as np
import OpenImageIO as oiio
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "ios/Otoha/Studio"
OUT.mkdir(exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.samples = 22
scene.cycles.use_denoising = True
scene.render.threads_mode = 'FIXED'
scene.render.threads = 5
scene.render.resolution_x, scene.render.resolution_y = 1600, 1000
scene.render.resolution_percentage = 100
scene.view_settings.view_transform = 'AgX'
scene.render.image_settings.file_format = 'WEBP'
scene.render.image_settings.quality = 94
scene.render.image_settings.color_mode = 'RGBA'
scene.world = bpy.data.worlds.new("Daylight")
scene.world.use_nodes = True
scene.world.node_tree.nodes['Background'].inputs[0].default_value = (.83,.87,1,1)
scene.world.node_tree.nodes['Background'].inputs[1].default_value = .42
layers = {name: [] for name in ('interior','television','phono','disc','tray','speakerLeft','speakerRight')}
group = 'interior'

def mat(name, color, rough=.55, metal=0, grain=False):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bs = m.node_tree.nodes['Principled BSDF']
    bs.inputs['Base Color'].default_value = (*color,1)
    bs.inputs['Roughness'].default_value = rough
    bs.inputs['Metallic'].default_value = metal
    if grain:
        nt = m.node_tree
        coords = nt.nodes.new('ShaderNodeTexCoord')
        scale = nt.nodes.new('ShaderNodeVectorMath')
        scale.operation = 'MULTIPLY'
        scale.inputs[1].default_value = (1.5, 26, 28)
        noise = nt.nodes.new('ShaderNodeTexNoise')
        noise.inputs['Scale'].default_value = 4
        nt.links.new(coords.outputs['Object'],scale.inputs[0])
        nt.links.new(scale.outputs[0], noise.inputs['Vector'])
        ramp = nt.nodes.new('ShaderNodeValToRGB')
        ramp.color_ramp.elements[0].color = tuple(v*.58 for v in color)+(1,)
        ramp.color_ramp.elements[1].color = tuple(min(1,v*1.27) for v in color)+(1,)
        nt.links.new(noise.outputs['Fac'], ramp.inputs[0])
        nt.links.new(ramp.outputs[0], bs.inputs['Base Color'])
    return m

def finish(obj, name, material):
    obj.name = name
    obj.data.materials.append(material)
    layers[group].append(obj)
    return obj

def box(name, pos, size, material, bevel=.012):
    bpy.ops.mesh.primitive_cube_add(size=1,location=pos)
    obj=bpy.context.object
    # Mesh-space sizes leave bevels and object-space wood grain in metres.
    for v in obj.data.vertices:
        v.co.x *= size[0]; v.co.y *= size[1]; v.co.z *= size[2]
    if bevel:
        mod=obj.modifiers.new("Soft edge",'BEVEL')
        mod.width=min(bevel,min(size)*.42); mod.segments=3
        obj.modifiers.new('Plane normals','WEIGHTED_NORMAL')
    return finish(obj,name,material)

def cyl(name,pos,r,h,material,rot=(0,0,0),top=None):
    bpy.ops.mesh.primitive_cone_add(vertices=64,radius1=r,radius2=r if top is None else top,depth=h,location=pos,rotation=rot)
    obj=bpy.context.object
    for poly in obj.data.polygons: poly.use_smooth=len(poly.vertices)==4
    return finish(obj,name,material)

def rod(name,start,end,r,material):
    a,b=Vector(start),Vector(end)
    return cyl(name,(a+b)/2,r,(b-a).length,material,(b-a).to_track_quat('Z','Y').to_euler())

def ellipsoid(name,pos,scale,material,tilt=0):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32,ring_count=16,location=pos)
    obj=bpy.context.object; obj.scale=scale; obj.rotation_euler.y=tilt
    for p in obj.data.polygons: p.use_smooth=True
    return finish(obj,name,material)

oak=mat('Oiled walnut',(.30,.127,.052),grain=True)
end=mat('Walnut end grain',(.18,.064,.024),grain=True)
floor=mat('Honey oak floor',(.49,.28,.125),grain=True)
ivory=mat('Ivory enamel',(.86,.76,.55))
wall=mat('Mineral plaster',(.59,.59,.43),.92)
sage=mat('Moss wool',(.185,.302,.235),.95)
rust=mat('Burnt sienna',(.58,.17,.079),.8)
gold=mat('Spun brass',(.55,.335,.095),.31,.65)
graphite=mat('Soft black',(.026,.031,.031),.4)
black=mat('Graphite glass',(.013,.022,.024),.20,.18)
alum=mat('Champagne alloy',(.58,.57,.50),.32,.58)
forest=mat('Forest',(.055,.18,.115),.67)
leaf=mat('Yucca leaves',(.16,.30,.13))
clay=mat('Terracotta stoneware',(.53,.245,.12),.8)
linen=mat('Raw linen',(.76,.63,.44),.9)
sky=mat('Winter sky',(.40,.66,.71))
teal=mat('Celadon',(.27,.47,.395))
orange=mat('Persimmon',(.75,.24,.105))
blue=mat('Vintage blue',(.085,.23,.285))
record=mat('Pressed vinyl',(.012,.014,.014),.21,.32)

# A physical floor, skirting and heavy timber plinth anchor the system.
box('Plaster wall',(0,1.17,3.4),(17,.15,7.0),wall)
box('Skirting',(0,1.05,.079),(16,.075,.16),ivory)
for i in range(58):
    box('Oak floorboard',(0,1.06-i*.224,-.04),(17,.221,.075),floor,.0015)
box('Wool rug',(.12,-1.36,.012),(4.18,1.58,.024),sage,.035)
for x in [-1.84,-1.80,2.04,2.08]:
    box('Woven pinstripe',(x,-1.36,.027),(.014,1.50,.004),linen,.001)
for y in [-2.065,-2.022,-.70,-.742]:
    box('Woven pinstripe',(.12,y,.027),(4.02,.014,.004),linen,.001)
for x in [-1.88+i*.055 for i in range(75)]:
    for y in [-2.17,-.55]:
        box('Fringe',(x,y,.012),(.016,.095,.014),linen,.003)

# Recessed window with a layered landscape and three louvres casting real shadows.
box('Window surround',(-1.70,1.035,1.84),(1.24,.115,1.57),ivory)
box('Window view',(-1.70,.966,1.84),(1.12,.03,1.45),sky)
disc_rot=(math.pi/2,0,0)
cyl('Sun',(-1.98,.943,2.17),.135,.008,ivory,disc_rot)
def shape(name,points,material):
    mesh=bpy.data.meshes.new(name); mesh.from_pydata(points,[],[tuple(range(len(points)))]); mesh.update()
    obj=bpy.data.objects.new(name,mesh); scene.collection.objects.link(obj); return finish(obj,name,material)
for y,profile,material in [(.934,[1.46,1.57,1.53,1.74,1.65,1.58],teal),(.925,[1.37,1.42,1.38,1.47,1.53,1.50],forest)]:
    xs=[-2.25,-2.06,-1.84,-1.62,-1.40,-1.15]
    shape('Distant ridge',[(xs[0],y,1.13),(xs[-1],y,1.13)]+list(reversed([(x,y,z) for x,z in zip(xs,profile)])),material)
box('Sash',(-1.70,.91,1.84),(.031,.045,1.45),ivory)
box('Meeting rail',(-1.70,.91,1.84),(1.12,.045,.026),ivory)
box('Sill',(-1.70,.88,1.06),(1.34,.28,.056),oak)
for i in range(3):
    box('Wooden blind',(-1.70,.865,2.52-i*.06),(1.20,.09,.018),oak,.004).rotation_euler.x=-.3

# Cabinet with genuine open bays and sleeves resting on its shelves.
for x in [-1.24,1.24]:
    for y in [-.17,.36]:
        rod('Tapered foot',(x*1.035,y,.018),(x,y,.24),.033,end)
box('Low shelf',(0,.14,.25),(2.88,.64,.065),oak)
box('Cabinet top',(0,.14,.83),(2.98,.70,.08),oak)
box('Cabinet back',(0,.425,.54),(2.81,.035,.53),end)
for x in [-1.405,-.49,.55,1.405]:
    box('Cabinet partition',(x,.14,.535),(.048,.61,.54),oak)
box('Sliding door',(-.94,-.174,.535),(.87,.048,.51),end)
for i in range(27):
    box('Reeded walnut',(-1.35+i*.0315,-.207,.535),(.017,.023,.485),oak,.007)
box('Bay shelf',(.024,.14,.54),(1.00,.56,.032),oak,.006)
random.seed(12)
for i in range(19):
    x=.61+i*.036
    h=random.uniform(.32,.42)
    tilt = -.035
    z = .2825 + (h*math.cos(tilt) + .026*abs(math.sin(tilt)))/2
    sleeve=box('Record sleeve',(x,-.025,z),(.026,.34,h),random.choice([linen,blue,rust,teal,ivory,graphite]),.002)
    sleeve.rotation_euler.y=tilt
for i,m in enumerate([linen,rust,teal]):
    box('Art book',(-.20+i*.028,-.025,.304+i*.043),(.49-i*.035,.28,.043),m,.004)

# Side chair, lamp and broad-leaved plant give the equipment a domestic scale.
cx,cy=2.76,-.43
for x in [-.27,.27]:
    for y in [-.25,.24]: rod('Chair foot',(cx+x*1.12,cy+y,.02),(cx+x,cy+y,.39),.028,end)
box('Chair seat',(cx,cy,.425),(.78,.73,.20),sage,.085)
chair=box('Upholstered back',(cx,cy+.285,.69),(.81,.21,.66),sage,.087); chair.rotation_euler.x=-.14
for x in [-.42,.42]:
    box('Chair arm',(cx+x,cy,.596),(.095,.68,.087),oak,.037)
    rod('Chair upright',(cx+x,cy-.24,.34),(cx+x,cy-.24,.57),.024,oak)
lx,ly=2.21,.58
cyl('Lamp foot',(lx,ly,.038),.178,.067,gold)
rod('Brass standard',(lx,ly,.05),(lx,ly,1.63),.019,gold)
cyl('Pleated linen shade',(lx,ly,1.68),.304,.38,linen,top=.185)
for i in range(52):
    a=2*math.pi*i/52
    rod('Pleat',(lx+.304*math.cos(a),ly+.304*math.sin(a),1.49),
        (lx+.185*math.cos(a),ly+.185*math.sin(a),1.87),.0038,ivory)
px,py=-2.48,-.16
cyl('Plant pot',(px,py,.20),.14,.36,clay,top=.19)
cyl('Pot lip',(px,py,.388),.198,.049,clay)
cyl('Soil',(px,py,.413),.178,.005,end)
for i in range(17):
    a=i*2.399
    h=.60+(i%5)*.082
    base=(px+.02*math.cos(a),py+.02*math.sin(a),.407)
    tip=(px+.18*math.cos(a),py+.165*math.sin(a),h)
    rod('Leaf stem',base,tip,.007,forest)
    vec=Vector((.13*math.cos(a),.14*math.sin(a),.12+(i%3)*.018))
    ob=ellipsoid('Rubber leaf',Vector(tip)+vec*.5,(.056,.016,vec.length*.65),leaf if i%2 else forest)
    ob.rotation_euler=vec.to_track_quat('Z','Y').to_euler()

# Small framed print covers the wall even on music-only systems.
box('Print frame',(1.92,1.045,2.28),(.53,.055,.68),oak)
box('Print mount',(1.92,1.012,2.28),(.49,.009,.64),ivory)
box('Ink field',(1.92,1.003,2.28),(.36,.006,.46),rust)
for i in range(5):
    box('Printed bar',(1.81+i*.054,.994,2.27+math.sin(i)*.032),(.024,.004,.26-i*.015),linen,.008)

group='television'
box('TV housing',(.30,.854,1.82),(1.78,.073,1.035),graphite,.029)
box('Glass',(.30,.813,1.82),(1.731,.010,.976),black,.012)
box('TV lower edge',(.30,.804,1.321),(1.73,.012,.009),alum,.002)
group='phono'
tx,ty=-1.07,.055
for x in [-.26,.26]:
    for y in [-.15,.15]: cyl('Turntable foot',(tx+x,ty+y,.876),.026,.012,graphite)
box('Turntable plinth',(tx,ty,.936),(.66,.43,.109),oak,.022)
box('Anodised deck',(tx,ty,.994),(.64,.412,.018),alum,.009)
cyl('Platter',(tx-.053,ty,1.018),.186,.034,graphite)
cyl('Vinyl',(tx-.053,ty,1.037),.183,.005,record)
for r in [.09,.115,.137,.157,.170]:
    bpy.ops.mesh.primitive_torus_add(major_segments=80,minor_segments=6,location=(tx-.053,ty,1.040),major_radius=r,minor_radius=.001)
    finish(bpy.context.object,'Groove',graphite)
cyl('Record label',(tx-.053,ty,1.040),.061,.003,rust)
cyl('Spindle',(tx-.053,ty,1.049),.006,.016,alum)
cyl('Bearing pedestal',(tx+.216,ty+.100,1.031),.037,.057,graphite)
cyl('Bearing collar',(tx+.216,ty+.100,1.061),.030,.012,alum)
cyl('Arm rest',(tx+.216,ty-.039,1.038),.012,.070,graphite)
box('Arm saddle',(tx+.216,ty-.039,1.075),(.035,.016,.014),graphite,.005)
silver=mat('Brushed tonearm alloy',(.76,.79,.79),.28,.58)
bpy.ops.object.empty_add(type='PLAIN_AXES',location=(tx+.216,ty+.100,1.080))
arm=bpy.context.object
arm.name='Tonearm cue pivot'
# Build in pivot-local coordinates. The cartridge tip sits at groove height at zero pitch.
arm_start=len(layers[group])
rod('Pivot axle',(-.028,0,0),(.028,0,0),.019,silver)
rod('Balance shaft',(0,-.018,0),(0,.077,0),.010,silver)
rod('Counterweight',(0,.032,0),(0,.071,0),.025,graphite)
rod('Counterweight trim',(0,.054,0),(0,.060,0),.026,silver)
rod('Arm tube',(0,0,0),(0,-.153,0),.0085,silver)
rod('Arm bend',(0,-.151,0),(-.024,-.215,-.004),.0085,silver)
shell=box('Slotted headshell',(-.030,-.226,-.007),(.028,.057,.012),graphite,.006)
shell.rotation_euler.z=math.radians(-20)
rod('Finger lift',(-.020,-.222,-.003),(.006,-.230,.009),.0035,silver)
box('Ochre cartridge',(-.033,-.244,-.020),(.022,.024,.015),gold,.003)
rod('Stylus',(-.033,-.244,-.026),(-.033,-.253,-.040),.0025,silver)
arm_parts=layers[group][arm_start:]
for ob in arm_parts:
    ob.parent=arm

def cue_tonearm(progress):
    def ease(start,end):
        t=min(1,max(0,(progress-start)/(end-start)))
        return t*t*(3-2*t)
    pitch=-1.5-9*ease(0,.22)+10.5*ease(.77,1)
    arm.rotation_euler=(math.radians(pitch),0,math.radians(-29)*ease(.18,.80))
    bpy.context.view_layer.update()

cue_tonearm(0)
cyl('Speed selector',(tx+.253,ty-.129,1.012),.020,.015,graphite)
group='disc'
dx,dy=1.085,.045
for x in [-.26,.26]:
    for y in [-.12,.12]: cyl('Transport foot',(dx+x,dy+y,.875),.026,.010,graphite)
box('CD transport',(dx,dy,.959),(.66,.355,.158),alum,.014)
box('Drive slot',(dx-.065,dy-.182,.968),(.375,.009,.037),black,.003)
box('Display',(dx+.205,dy-.182,.965),(.075,.008,.026),black,.002)
for i in range(3): cyl('Transport key',(dx+.13+i*.048,dy-.189,.919),.010,.008,graphite,disc_rot)
group='tray'
box('Tray',(dx-.065,dy-.323,.965),(.37,.267,.014),graphite,.008)
cyl('Compact disc',(dx-.065,dy-.318,.974),.123,.004,alum)
cyl('Disc hub',(dx-.065,dy-.318,.977),.021,.002,black)
box('Tray fascia',(dx-.065,dy-.456,.961),(.382,.025,.035),alum,.003)

# Two stand-mounted monitors, each built in its own local coordinate system.
shell = mat('Carbon satin', (.025,.033,.038), .41)
baffle = mat('Graphite baffle', (.039,.047,.050), .32)
surround = mat('Woofer surround', (.012,.014,.015), .77)
copper = mat('Brushed copper', (.67,.235,.091), .32, .58)
copper_edge = mat('Machined copper', (.90,.44,.20), .27, .65)
stand = mat('Powder-coated steel', (.067,.076,.076), .53, .36)
driver_points = {}

def speaker_mesh(name, vertices, faces, material):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    for face in mesh.polygons:
        face.use_smooth = True
    return finish(obj, name, material)

def driver_surface(profile, material):
    vertices, faces = [], []
    count = 96
    for index, (r, depth) in enumerate(profile):
        for i in range(count):
            a = math.tau*i/count
            vertices.append((r*math.cos(a), depth, .98+r*math.sin(a)))
            if index:
                n = index*count+i
                k = index*count+(i+1)%count
                faces.append((n-count, k-count, k, n))
    return speaker_mesh('Concentric diaphragm', vertices, faces, material)

for group, x, toe in [('speakerLeft', -1.81, .16), ('speakerRight', 2.02, -.16)]:
    y = -.235
    h, depth, width = .52, .482, .345
    z = .98
    pedestal = box('Stand base', (0,0,.038), (.38,.44,.055), stand, .023)
    box('Stand column', (0,.006,.381), (.115,.134,.666), stand, .019)
    box('Stand top', (0,0,.70), (.30,.34,.028), stand)
    box('Monitor enclosure', (0,.02,z), (width,depth-.04,h), shell, .030)
    # Elliptical rings with a superelliptical perimeter form a domed, continuous front.
    count = 96
    vertices, faces = [], []
    for row in range(19):
        t = row/18
        for i in range(count):
            a = math.tau*i/count
            def edge(v): return math.copysign(abs(v)**.31,v)
            vertices.append(((1-t)*.118*math.cos(a) + t*(width/2)*edge(math.cos(a)),
                             -.251 + .062*t**3,
                             z+(1-t)*.118*math.sin(a) + t*h/2*edge(math.sin(a))))
            if row:
                n = row*count+i
                k = row*count+(i+1)%count
                faces.append((n-count,n,k,k-count))
    speaker_mesh('Curved baffle', vertices, faces, baffle)
    driver_surface([(.126,-.243),(.124,-.258),(.116,-.266),(.110,-.264),(.106,-.254)],surround)
    driver_surface([(.108,-.256),(.104,-.268),(.098,-.270),(.064,-.251),(.030,-.231)],copper)
    driver_surface([(.101,-.271),(.099,-.272)],copper_edge)
    driver_surface([(.032,-.234),(.030,-.250),(.024,-.258),(.004,-.264),(.0001,-.264)],copper_edge)
    for i in range(12):
        a = math.tau*i/12
        rod('Waveguide fin',(.009*math.cos(a),-.266,z+.009*math.sin(a)),
            (.024*math.cos(a+.11),-.258,z+.024*math.sin(a+.11)), .0016,surround)
    # The foot pads, drivers and exported animation planes share the same toe-in.
    origin = bpy.data.objects.new(group+' placement',None)
    scene.collection.objects.link(origin)
    origin.location=(x,y,0)
    origin.rotation_euler.z=toe
    for obj in layers[group]: obj.parent=origin
    bpy.context.view_layer.update()
    driver_points[group]=[origin.matrix_world @ Vector(p) for p in
                          [(0,-.269,z),(.107,-.269,z),(0,-.269,z-.107)]]

# Use one orthographic lens for the room, all component layers and their interaction planes.
target=Vector((.015,.06,1.24))
direction=Vector((.52,-1.70,.54)).normalized()
bpy.ops.object.camera_add(location=target+direction*12)
cam=bpy.context.object; cam.rotation_euler=(-direction).to_track_quat('-Z','Y').to_euler()
cam.data.type='ORTHO'; cam.data.ortho_scale=5.48; scene.camera=cam
def light(name,pos,energy,color,size):
    bpy.ops.object.light_add(type='AREA',location=pos)
    ob=bpy.context.object; ob.name=name; ob.data.energy=energy; ob.data.color=color; ob.data.shape='DISK'; ob.data.size=size
    ob.rotation_euler=(Vector((0,0,.8))-ob.location).to_track_quat('-Z','Y').to_euler()
light('Window daylight',(-3.8,-2.3,5.0),425,(1,.86,.68),2.4)
light('Soft bounce',(3,-3.3,3.2),165,(.76,.85,1),4.0)
light('Warm lamp',(lx-.12,ly-.40,2.15),14,(1,.63,.32),.38)
bpy.context.view_layer.update()

def point(x,y,z):
    p=world_to_camera_view(scene,cam,Vector((x,y,z)))
    return [round(p.x,7),round(1-p.y,7)]
def plane(origin,right,down):
    return [point(*v) for v in (origin,right,down)]
metadata={
    'tv':plane((-.562,.805,2.306),(1.162,.805,2.306),(-.562,.805,1.334)),
    'vinyl':plane((tx-.053,ty,1.043),(tx+.130,ty,1.043),(tx-.053,ty-.183,1.043)),
    'slot':plane((dx-.256,dy-.198,.981),(dx+.126,dy-.198,.981),(dx-.256,dy-.198,.945)),
    'trayTravel':[point(dx,dy-.456,.961),point(dx,dy-.195,.961)],
    'playerLED':point(dx+.203,dy-.188,.965)
}

def isolate(hidden,transparent):
    for key,objects in layers.items():
        for ob in objects: ob.hide_render=key in hidden
    scene.render.film_transparent=transparent

def render(name,hidden,transparent):
    isolate(hidden,transparent)
    scene.render.filepath=str(OUT/(name+'.webp'))
    bpy.ops.render.render(write_still=True)

# Projected sprite bounds are cropped at export. Their normalized frames also drive hit testing.
def corners(objects):
    return [point(*(ob.matrix_world @ Vector(corner))) for ob in objects for corner in ob.bound_box]

def region(objects,extra=()):
    xs,ys=zip(*corners(objects),*extra)
    w,h=scene.render.resolution_x,scene.render.resolution_y
    x0=max(0,math.floor(min(xs)*w)-5); x1=min(w,math.ceil(max(xs)*w)+5)
    y0=max(0,math.floor(min(ys)*h)-5); y1=min(h,math.ceil(max(ys)*h)+5)
    scene.render.border_min_x=x0/w; scene.render.border_max_x=x1/w
    scene.render.border_min_y=1-y1/h; scene.render.border_max_y=1-y0/h
    return [x0/w,y0/h,(x1-x0)/w,(y1-y0)/h]

# A common camera crop includes the complete cue arc. Each pose bakes the moving
# shadow and the occlusion between the cartridge, bearing, rest and platter.
phono_grid=6
def phono_bounds():
    swept=[]
    for i in range(phono_grid**2):
        cue_tonearm(i/(phono_grid**2-1))
        swept.extend(corners(arm_parts))
    cue_tonearm(0)
    return swept

def render_phono():
    isolate(set(layers)-{'phono'},True)
    width,height=scene.render.resolution_x,scene.render.resolution_y
    scene.render.resolution_x,scene.render.resolution_y=width*2,height*2
    scene.render.image_settings.file_format='PNG'
    with tempfile.TemporaryDirectory() as directory:
        scene.render.filepath=str(Path(directory)/'pose.png')
        for i in range(phono_grid**2):
            cue_tonearm(i/(phono_grid**2-1))
            bpy.ops.render.render(write_still=True)
            source=oiio.ImageInput.open(scene.render.filepath)
            pixels=source.read_image(oiio.UINT8)
            source.close()
            h,w,channels=pixels.shape
            if i==0:
                atlas=np.empty((h*phono_grid,w*phono_grid,channels),dtype=np.uint8)
            row,col=divmod(i,phono_grid)
            atlas[row*h:(row+1)*h,col*w:(col+1)*w]=pixels
    path=str(OUT/'phono.webp')
    spec=oiio.ImageSpec(atlas.shape[1],atlas.shape[0],channels,oiio.UINT8)
    spec.attribute('CompressionQuality',94)
    output=oiio.ImageOutput.create(path)
    if not (output.open(path,spec) and output.write_image(atlas) and output.close()):
        raise RuntimeError(f'Could not write turntable poses: {output.geterror()}')
    scene.render.image_settings.file_format='WEBP'
    scene.render.resolution_x,scene.render.resolution_y=width,height
    cue_tonearm(0)

full_build = '--' not in sys.argv
args = [] if full_build else sys.argv[sys.argv.index('--')+1:]
device_batch = args[:1] == ['devices']
requested = set(layers) if full_build else set(args)
if device_batch:
    requested.clear()
for side, projections in driver_points.items():
    metadata[side+'Cone'] = plane(*projections)

# Overscan supplies real wall and floor when the inner display rotates or rests on a table.
cam.data.ortho_scale *= 1.65
scene.render.resolution_x, scene.render.resolution_y = 2112, 1760
if 'interior' in requested:
    render('interior', set(layers)-{'interior'},False)
metadata['interiorFrame'] = [-.325, -.6, 1.65, 2.2]
cam.data.ortho_scale /= 1.65
scene.render.resolution_x, scene.render.resolution_y = 1600, 1000
scene.render.use_border=True; scene.render.use_crop_to_border=True
for part in ('television','phono','disc','tray','speakerLeft','speakerRight'):
    if part=='phono':
        metadata['phonoGrid']=phono_grid
        metadata['phonoFrame']=region(layers[part],phono_bounds())
        if part in requested:
            render_phono()
        continue
    metadata[part+'Frame']=region(layers[part])
    if part in requested:
        render(part,set(layers)-{part},True)
# Reserve two unobstructed portrait slots between the rendered players, including the open tray.
phono = metadata['phonoFrame']
gap = .012
left = phono[0] + phono[2] + gap
right = min(metadata['discFrame'][0], metadata['trayFrame'][0]) - gap
hub_width = .048
shelf_left, shelf_right = point(-1.49,-.15,.87), point(1.49,-.15,.87)
tv = metadata['televisionFrame']
for name, x0, x1, max_height in [('equipmentFrame', left, right-hub_width-gap, .245),
                                 ('emitterFrame', right-hub_width, right, .067)]:
    center = (x0+x1)/2
    t = (center-shelf_left[0])/(shelf_right[0]-shelf_left[0])
    base = shelf_left[1] + t*(shelf_right[1]-shelf_left[1])
    top = max(base-max_height, tv[1]+tv[3]+gap)
    assert x1 > x0 and base > top, f'No clear shelf space for {name}'
    metadata[name] = [round(v,7) for v in (x0, top, x1-x0, base-top)]
(OUT/'stage.json').write_text(json.dumps(metadata,indent=2)+'\n')

if full_build or device_batch:
    sys.path.insert(0, str(ROOT/'design'))
    from studio_devices import render_devices
    render_devices(scene, layers, metadata, point, OUT, ROOT/'design/models', args[1:])
