"""Exercise actual GLB/Blender/USD author identities, including sub-micrometre neighbours.

Blender --background --factory-startup --python-exit-code 1 --python this_file --
  --source-dir /reviewed/identity-actor --legacy-source-dir /reviewed/legacy-actor --work-dir /isolated/checks
"""
from pathlib import Path
import argparse,copy,hashlib,importlib.util,json,struct,subprocess,sys,tempfile,time,unittest
import bpy,numpy as np

parser=argparse.ArgumentParser();parser.add_argument('--source-dir',type=Path,required=True);parser.add_argument('--legacy-source-dir',type=Path,required=True);parser.add_argument('--work-dir',type=Path,required=True)
ARGS=parser.parse_args(sys.argv[sys.argv.index('--')+1:]);ARGS.source_dir=ARGS.source_dir.resolve();ARGS.legacy_source_dir=ARGS.legacy_source_dir.resolve();ARGS.work_dir=ARGS.work_dir.resolve();ARGS.work_dir.mkdir(parents=True,exist_ok=False)
ROOT=(Path(__file__).resolve().parents[1] / "performer");CASES=[]
def module(name,filename):
 spec=importlib.util.spec_from_file_location(name,ROOT/filename);m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);return m
merge=module('tested_identity_merge','merge-performer-appearance.py');reader=module('tested_identity_reader','verify-performer-mechanics.py')
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()


def write_glb(path,document,binary):
 data=json.dumps(document,separators=(',',':')).encode();data+=b' '*((-len(data))%4)
 binary=bytes(binary);binary+=b'\0'*((-len(binary))%4)
 path.write_bytes(struct.pack('<4sII',b'glTF',2,28+len(data)+len(binary))+struct.pack('<II',len(data),0x4E4F534A)+data+struct.pack('<II',len(binary),0x004E4942)+binary)


class AuthorVertexIdentityTests(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.glb=ARGS.source_dir/'performer.glb';cls.blend=ARGS.source_dir/'performer.blend';cls.inputs={str(p):sha(p)for p in [cls.glb,cls.blend,ARGS.source_dir/'performer-rig.json',ROOT/'merge-performer-appearance.py',ROOT/'performer.py',ROOT/'subdivide-performer-hands.py',ROOT/'verify-performer-mechanics.py',Path(__file__)]}
  cls.inputs.update({str(ARGS.legacy_source_dir/n):sha(ARGS.legacy_source_dir/n)for n in ['performer.blend','performer.glb','performer-rig.json']})
  bpy.ops.wm.open_mainfile(filepath=str(cls.blend));cls.asset=reader.load_glb(cls.glb)
  document=cls.asset[0];node=next(n for n in document['nodes']if n.get('name')=='Performer_Loafer_l');cls.mesh_index=node['mesh'];cls.primitive=document['meshes'][node['mesh']]['primitives'][0]
  cls.identity_accessor=cls.primitive['attributes']['_R1_AUTHOR_VERTEX'];ids=[int(v[0])for v in reader.accessor(cls.asset,cls.identity_accessor)[1]]
  from mathutils.kdtree import KDTree
  shoe=bpy.data.objects['Performer_Loafer_l'];tree=KDTree(len(shoe.data.vertices))
  for vertex in shoe.data.vertices:tree.insert(vertex.co,vertex.index)
  tree.balance();match=None
  for exported,actual in enumerate(ids):
   neighbours=sorted(tree.find_range(shoe.data.vertices[actual].co,.000002),key=lambda row:row[1])
   for _,other,distance in neighbours:
    if other!=actual and 0<distance<.000002:match=(exported,actual,other,distance);break
   if match:break
  assert match is not None,'The source fixture must retain the real Boolean near-point regression'
  cls.vertex,cls.actual_id,cls.other_id,cls.neighbour_distance=match

 def variant(self,name,edit,pattern):
  document=copy.deepcopy(self.asset[0]);binary=bytearray(self.asset[1]);edit(document,binary)
  with tempfile.TemporaryDirectory(prefix='identity-control-',dir=ARGS.work_dir)as folder:
   root=Path(folder).resolve();self.assertEqual(root.parent,ARGS.work_dir);path=root/(name+'.glb');write_glb(path,document,binary)
   try:
    with self.assertRaisesRegex((ValueError,RuntimeError),pattern)as caught:merge.authoring_skin_records(path,align=False)
    CASES.append({'name':name,'mutatedGLBSHA256':sha(path),'rejected':str(caught.exception)})
   finally:self.assertTrue(all(sha(Path(p))==h for p,h in self.inputs.items()))

 def scalar(self,document,binary,value):
  accessor=document['accessors'][self.identity_accessor];view=document['bufferViews'][accessor['bufferView']]
  start=view.get('byteOffset',0)+accessor.get('byteOffset',0)+self.vertex*view.get('byteStride',4)
  struct.pack_into('<f',binary,start,value)

 def test_every_actual_mesh_uses_explicit_ids_and_matches_full_skin(self):
  records,proof=merge.authoring_skin_records(self.glb,align=False);self.assertEqual(len(records),15)
  for row in records:self.assertTrue(np.array_equal(row['mapping'],row['authorVertexIDs']))
  self.assertTrue(all(row['mappingMethod']=='explicit author vertex ID'for row in proof.values()))
  actual=merge.verify_authoring_skin_pose(records);self.assertLessEqual(max(row['maxErrorM']for row in actual.values()),.00001)
  CASES.append({'name':'all 15 actual source meshes','vertices':sum(len(row['mapping'])for row in records),'maximumSkinErrorM':max(row['maxErrorM']for row in actual.values())})

 def test_appearance_merge_preserves_old_and_explicit_reference_profiles(self):
  for reference_name,reference in [('legacy',ARGS.legacy_source_dir),('explicit',ARGS.source_dir)]:
   for donor_name,donor in [('legacy',ARGS.legacy_source_dir),('explicit',ARGS.source_dir)]:
    name=reference_name+'-reference-'+donor_name+'-donor'
    with self.subTest(case=name):
     folder=ARGS.work_dir/name;folder.mkdir()
     output=folder/'candidate';log=folder/'run.log'
     command=[bpy.app.binary_path,'--background',str(reference/'performer.blend'),'--disable-autoexec','--python-exit-code','1','--python',str(ROOT/'merge-performer-appearance.py'),'--','--donor',str(donor),'--output-dir',str(output)]
     started=time.monotonic()
     with log.open('x')as stream:result=subprocess.run(command,stdout=stream,stderr=subprocess.STDOUT,timeout=600,check=False)
     receipt={'command':command,'exitCode':result.returncode,'elapsedSeconds':time.monotonic()-started}
     (folder/'terminal.json').write_text(json.dumps(receipt,indent=2)+'\n')
     self.assertEqual(result.returncode,0)
     reuse=folder/'source-reuse';reuse_log=folder/'reuse.log'
     code="import bpy,json,importlib.util;from pathlib import Path;"+f"p=Path({str(ROOT/'subdivide-performer-hands.py')!r});s=importlib.util.spec_from_file_location('actual_reference_consumer',p);m=importlib.util.module_from_spec(s);s.loader.exec_module(m);g=m.load_module('actual_reference_generator',p.with_name('performer.py'));g.RIG=bpy.data.objects['PerformerRig'];r=Path({str(output)!r});w=Path({str(reuse)!r});proof=m.validate_reference(r,json.loads((r/'performer-rig.json').read_text()),g,w);(w/'result.json').write_text(json.dumps(proof,indent=2)+chr(10))"
     command=[bpy.app.binary_path,'--background',str(output/'performer.blend'),'--disable-autoexec','--python-exit-code','1','--python-expr',code]
     started=time.monotonic()
     with reuse_log.open('x')as stream:result=subprocess.run(command,stdout=stream,stderr=subprocess.STDOUT,timeout=600,check=False)
     (folder/'reuse-terminal.json').write_text(json.dumps({'command':command,'exitCode':result.returncode,'elapsedSeconds':time.monotonic()-started},indent=2)+'\n')
     self.assertEqual(result.returncode,0,'Saved blend must pass the actual producer, including exact GLB re-export')
     proof=reader.compare(reference,output,allow_limit_metadata_relabel=True)
     (folder/'mechanical-identity.json').write_text(json.dumps(proof,indent=2)+'\n')
     self.assertTrue(proof['mechanicallyIdentical'] and proof['approvedDifferencesOnly'],json.dumps(proof))
     document=reader.load_glb(output/'performer.glb')[0]
     presence=['_R1_AUTHOR_VERTEX'in p['attributes']for m in document['meshes']for p in m['primitives']]
     self.assertTrue(presence)
     self.assertTrue(all(value==(reference_name=='explicit')for value in presence))
     metadata=json.loads((output/'performer-rig.json').read_text())
     self.assertEqual(metadata.get('authorVertexAttribute'),'_R1_AUTHOR_VERTEX'if reference_name=='explicit'else None)
     self.assertTrue(all(sha(Path(p))==h for p,h in self.inputs.items()))
     CASES.append({'name':name,'mechanicallyIdentical':proof['mechanicallyIdentical'],'identical':proof['identical'],'authorVertexProfilePreserved':True,'savedSourceProductionReusePassed':True,'outputs':{n:sha(output/n)for n in ['performer.blend','performer.glb','performer-rig.json']}})

 def test_malformed_blender_identity_rejects_before_regeneration_and_recovers(self):
  obj=bpy.data.objects['Performer_Loafer_l'];name='_R1_AUTHOR_VERTEX'
  original=np.array([value.value for value in obj.data.attributes[name].data],dtype=np.float32)
  for mutation in ['missing','integer-type','corner-domain','negative','fractional','out-of-range','nonfinite','swapped-neighbours']:
   with self.subTest(case=mutation):
    try:
     attribute=obj.data.attributes[name]
     if mutation in ['missing','integer-type','corner-domain']:
      obj.data.attributes.remove(attribute)
      if mutation!='missing':obj.data.attributes.new(name,'INT'if mutation=='integer-type'else 'FLOAT','CORNER'if mutation=='corner-domain'else 'POINT')
     elif mutation=='swapped-neighbours':
      attribute.data[self.actual_id].value=self.other_id;attribute.data[self.other_id].value=self.actual_id
     else:
      value={'negative':-1,'fractional':.5,'out-of-range':len(original),'nonfinite':float('nan')}[mutation]
      attribute.data[self.actual_id].value=value
     with self.assertRaisesRegex(RuntimeError,'Source author vertex identity')as caught:merge.authoring_skin_records(self.glb,align=False)
     CASES.append({'name':'source Blender identity '+mutation,'rejected':str(caught.exception),'inputFilesUnchanged':all(sha(Path(p))==h for p,h in self.inputs.items())})
    finally:
     current=obj.data.attributes.get(name)
     if current is not None:obj.data.attributes.remove(current)
     restored=obj.data.attributes.new(name,'FLOAT','POINT');restored.data.foreach_set('value',original)
    records,_=merge.authoring_skin_records(self.glb,align=False);self.assertEqual(len(records),15)
    self.assertTrue(all(sha(Path(p))==h for p,h in self.inputs.items()))

 def test_wrong_nearby_identity_rejects_even_inside_old_surface_tolerance(self):
  self.variant('wrong-near-point',lambda d,b:self.scalar(d,b,self.other_id),'raw POSITION mismatch')
  CASES[-1]['sourceDistanceM']=self.neighbour_distance

 def test_malformed_and_missing_glb_identity_cannot_fall_back_to_proximity(self):
  for name,value,pattern in [('negative',-1,'Invalid author vertex ID'),('fractional',.5,'Invalid author vertex ID'),('out-of-source-range',len(bpy.data.objects['Performer_Loafer_l'].data.vertices),'outside source mesh'),('nonfinite',float('nan'),'Nonfinite GLB accessor')]:
   with self.subTest(case=name):self.variant(name,lambda d,b,v=value:self.scalar(d,b,v),pattern)
  for name,key,value in [('wrong-dimension','type','VEC2'),('wrong-count','count',1),('normalized','normalized',True)]:
   with self.subTest(case=name):self.variant(name,lambda d,b,k=key,v=value:d['accessors'][self.identity_accessor].__setitem__(k,v),'Invalid author vertex identity accessor')
  self.variant('partially-missing',lambda d,b:d['meshes'][self.mesh_index]['primitives'][0]['attributes'].pop('_R1_AUTHOR_VERTEX'),'Incomplete author vertex identities')
  def omit_all(document,binary):
   for mesh in document['meshes']:
    for primitive in mesh['primitives']:primitive['attributes'].pop('_R1_AUTHOR_VERTEX',None)
  self.variant('all-missing',omit_all,'GLB omitted declared author vertex identities')

 def test_real_usd_export_rejects_wrong_declared_source_identity(self):
  shoe=bpy.data.objects['Performer_Loafer_l'];attribute=shoe.data.attributes['_R1_AUTHOR_VERTEX'];a,b=self.actual_id,self.other_id
  attribute.data[a].value=b;attribute.data[b].value=a
  bpy.ops.object.select_all(action='DESELECT');rig=bpy.data.objects['PerformerRig'];rig.select_set(True);bpy.context.view_layer.objects.active=rig
  for obj in bpy.context.scene.objects:
   if obj.type=='MESH':obj.select_set(True)
  try:
   with tempfile.TemporaryDirectory(prefix='usd-identity-control-',dir=ARGS.work_dir)as folder:
    path=Path(folder).resolve();self.assertEqual(path.parent,ARGS.work_dir)
    with self.assertRaisesRegex(RuntimeError,'USD author vertex ID/raw point mismatch')as caught:merge.export_usd(path,self.glb)
    CASES.append({'name':'real USD export with swapped near-point IDs','rejected':str(caught.exception),'sourceDistanceM':self.neighbour_distance})
  finally:attribute.data[a].value=a;attribute.data[b].value=b
  records,_=merge.authoring_skin_records(self.glb,align=False);self.assertEqual(len(records),15)
  self.assertTrue(all(sha(Path(p))==h for p,h in self.inputs.items()))


if __name__=='__main__':
 result=unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(AuthorVertexIdentityTests))
 (ARGS.work_dir/'result.json').write_text(json.dumps({'passed':result.wasSuccessful(),'tests':result.testsRun,'failures':len(result.failures),'errors':len(result.errors),'inputs':getattr(AuthorVertexIdentityTests,'inputs',{}),'cases':CASES,'scope':'Actual source/export identity and skin validation, not appearance, full motion or R1 acceptance.'},indent=2)+'\n')
 if not result.wasSuccessful():raise RuntimeError('Author vertex identity tests failed')
