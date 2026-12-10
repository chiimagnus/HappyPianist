"""Run with Blender --background --factory-startup --python-exit-code 1 --python this_file."""
from pathlib import Path
import importlib.util,math,tempfile,unittest
import numpy as np
import bpy,bmesh
from mathutils import Quaternion,Vector

ROOT=(Path(__file__).resolve().parents[1] / "performer")
spec=importlib.util.spec_from_file_location('tested_performer',ROOT/'performer.py')
generator=importlib.util.module_from_spec(spec);spec.loader.exec_module(generator)


def signature(obj):
 return ([tuple(v.co)for v in obj.data.vertices],[tuple(p.vertices)for p in obj.data.polygons],
         [[(g.group,g.weight)for g in v.groups]for v in obj.data.vertices])


class FootwearSourceTests(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  bpy.ops.wm.read_factory_settings(use_empty=True)
  rig=bpy.data.objects.new('PerformerRig',bpy.data.armatures.new('PerformerSkeleton'))
  bpy.context.collection.objects.link(rig);generator.active(rig);generator.RIG=rig
  bpy.ops.object.mode_set(mode='EDIT')
  for side,sign in [('l',-1),('r',1)]:
   bone=rig.data.edit_bones.new('foot_'+side);bone.head=(sign*.13,-.35,.1);bone.tail=(sign*.13,-.18,.04)
  bpy.ops.object.mode_set(mode='OBJECT');cls.rig=rig;cls.before={}
  finish=generator.unify_footwear
  def capture(obj):
   clone=obj.copy();clone.data=obj.data.copy();cls.before[obj.name]=clone
   return finish(obj)
  generator.unify_footwear=capture
  try:cls.objects=generator.make_footwear(generator.material('Black soft leather',(.013,.016,.019),.38))
  finally:generator.unify_footwear=finish

 def test_real_generation_removes_component_crossings_and_leaves_one_closed_surface(self):
  for obj in self.objects:
   with self.subTest(shoe=obj.name):
    original=self.before[obj.name];original.data.calc_loop_triangles();obj.data.calc_loop_triangles()
    before,_=generator.garment_crossings([v.co.copy()for v in original.data.vertices],[tuple(t.vertices)for t in original.data.loop_triangles])
    after,_=generator.garment_crossings([v.co.copy()for v in obj.data.vertices],[tuple(t.vertices)for t in obj.data.loop_triangles])
    self.assertGreater(len(before),0);self.assertEqual(after,[])
    bm=bmesh.new();bm.from_mesh(obj.data)
    try:
     self.assertTrue(all(e.is_manifold for e in bm.edges));self.assertGreater(bm.calc_volume(signed=True),0)
     remaining=set(bm.verts);components=0
     while remaining:
      stack=[remaining.pop()];components+=1
      while stack:
       for edge in stack.pop().link_edges:
        for vertex in edge.verts:
         if vertex in remaining:remaining.remove(vertex);stack.append(vertex)
     self.assertEqual(components,1)
    finally:bm.free()

 def test_actual_export_has_no_zero_area_triangles(self):
  spec=importlib.util.spec_from_file_location('shoe_glb_reader',ROOT/'verify-performer-mechanics.py')
  reader=importlib.util.module_from_spec(spec);spec.loader.exec_module(reader)
  generator.stamp_author_vertex_ids(self.objects)
  bpy.ops.object.select_all(action='DESELECT');self.rig.select_set(True);bpy.context.view_layer.objects.active=self.rig
  for obj in self.objects:obj.select_set(True)
  with tempfile.TemporaryDirectory(prefix='r1-footwear-export-')as directory:
   path=Path(directory)/'shoes.glb'
   bpy.ops.export_scene.gltf(filepath=str(path),export_format='GLB',use_selection=True,export_yup=True,export_apply=False,export_animations=False,export_tangents=False,export_extras=True,export_attributes=True,export_morph=True,export_skins=True)
   loaded=reader.load_glb(path);tested=0
   for mesh in loaded[0]['meshes']:
    for primitive in mesh['primitives']:
     with self.subTest(mesh=mesh['name'],material=primitive['material']):
      points=np.asarray(reader.accessor(loaded,primitive['attributes']['POSITION'])[1],dtype=np.float64)
      indices=np.asarray(reader.accessor(loaded,primitive['indices'])[1],dtype=int).reshape(-1,3)
      triangles=points[indices];normal=np.cross(triangles[:,1]-triangles[:,0],triangles[:,2]-triangles[:,0])
      self.assertTrue(np.isfinite(normal).all());self.assertEqual(np.flatnonzero(np.sum(normal*normal,axis=1)==0).tolist(),[])
      tested+=len(indices)
   self.assertGreater(tested,20000)

 def test_union_preserves_source_outline_sole_contact_and_materials(self):
  for obj in self.objects:
   original=self.before[obj.name]
   with self.subTest(shoe=obj.name):
    for axis in range(3):
     for extremum in [min,max]:
      self.assertAlmostEqual(extremum(v.co[axis]for v in original.data.vertices),extremum(v.co[axis]for v in obj.data.vertices),delta=2e-7)
    floor=min(v.co.z for v in original.data.vertices);after={tuple(v.co)for v in obj.data.vertices}
    sole=[v.co for v in original.data.vertices if v.co.z<=floor+1e-7]
    self.assertGreater(len(sole),0);self.assertTrue(all(tuple(p)in after for p in sole))
    self.assertEqual([m.name for m in original.data.materials],[m.name for m in obj.data.materials])
    self.assertEqual(set(p.material_index for p in obj.data.polygons),set(range(len(obj.data.materials))))

 def test_actual_armature_keeps_every_new_vertex_rigid_through_ankle_poses(self):
  for obj in self.objects:
   foot='foot_'+obj.name.rsplit('_',1)[1];bone=self.rig.pose.bones[foot]
   self.assertEqual([g.name for g in obj.vertex_groups],[foot])
   self.assertTrue(all(len(v.groups)==1 and v.groups[0].weight==1 for v in obj.data.vertices))
   self.assertEqual(len(obj.modifiers),1);self.assertEqual(obj.modifiers[0].type,'ARMATURE')
   bone.rotation_mode='QUATERNION'
   try:
    for axis in [(1,0,0),(0,1,0),(0,0,1)]:
     for angle in [-20,20]:
      bone.rotation_quaternion=Quaternion(Vector(axis),math.radians(angle));bpy.context.view_layer.update()
      transform=bone.matrix@bone.bone.matrix_local.inverted()
      evaluated=obj.evaluated_get(bpy.context.evaluated_depsgraph_get());mesh=evaluated.to_mesh()
      try:
       self.assertEqual(len(mesh.vertices),len(obj.data.vertices))
       self.assertLess(max((actual.co-transform@source.co).length for actual,source in zip(mesh.vertices,obj.data.vertices)),2e-7)
      finally:evaluated.to_mesh_clear()
   finally:bone.rotation_quaternion=Quaternion();bpy.context.view_layer.update()

 def test_invalid_binding_and_second_application_reject_before_mutation(self):
  for obj in self.objects:
   obj.vertex_groups[0].add([0],.5,'REPLACE');before=signature(obj)
   try:
    with self.assertRaisesRegex(ValueError,'exact rigid foot weights'):generator.unify_footwear(obj)
    self.assertEqual(signature(obj),before)
   finally:obj.vertex_groups[0].add([0],1,'REPLACE')
   before=signature(obj)
   with self.assertRaisesRegex(ValueError,'four original open'):generator.unify_footwear(obj)
   self.assertEqual(signature(obj),before)


if __name__=='__main__':
 result=unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(FootwearSourceTests))
 if not result.wasSuccessful():raise RuntimeError('Footwear source regression tests failed')
