import { Suspense, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { Canvas, useFrame, useThree } from '@react-three/fiber';
import { Box3, Camera, FloatType, Group, InstancedMesh, LinearSRGBColorSpace, Matrix4, Mesh, PlaneGeometry, REVISION, RGBAFormat, Scene, ShaderMaterial, Vector3, WebGLRenderer, WebGLRenderTarget } from 'three';
import { GLTFExporter } from 'three/addons/exporters/GLTFExporter.js';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { EXRExporter } from 'three/addons/exporters/EXRExporter.js';
import { EXRLoader } from 'three/addons/loaders/EXRLoader.js';
import { Room } from '../../src/scene/Room';
const exportPath = new URL('.', location.href).pathname;
const atmosphere = new URL(location.href).searchParams.get('atmosphere') === 'night' ? 'night' : 'warm';

declare global { interface Window { __environment: Record<string, unknown>; } }
window.__environment={state:'loading'};
window.addEventListener('error',e=>{window.__environment={state:'failed',error:e.message};});
window.addEventListener('unhandledrejection',e=>{window.__environment={state:'failed',error:String(e.reason)};});
const assert=(value:unknown,message:string)=>{if(!value)throw Error(message);};
const digest=async(bytes:BufferSource)=>[...new Uint8Array(await crypto.subtle.digest('SHA-256',bytes))].map(x=>x.toString(16).padStart(2,'0')).join('');
async function post(name:string,body:Blob|ArrayBuffer|string){const r=await fetch(exportPath+name,{method:'POST',body});if(!r.ok)throw Error(await r.text());return r.json();}
function texture(t:any){if(!t)return null;t.updateMatrix();return {source:t.image?.currentSrc?new URL(t.image.currentSrc).pathname:null,width:t.image?.width,height:t.image?.height,colorSpace:t.colorSpace,anisotropy:t.anisotropy,magFilter:t.magFilter,minFilter:t.minFilter,wrapS:t.wrapS,wrapT:t.wrapT,repeat:t.repeat.toArray(),offset:t.offset.toArray(),rotation:t.rotation,matrix:t.matrix.toArray(),flipY:t.flipY};}
function material(m:any){return {name:m.name,type:m.type,color:m.color?.toArray(),emissive:m.emissive?.toArray(),roughness:m.roughness,metalness:m.metalness,opacity:m.opacity,transparent:m.transparent,side:m.side,normalScale:m.normalScale?.toArray(),maps:Object.fromEntries(['map','normalMap','roughnessMap','metalnessMap','emissiveMap','aoMap'].map(k=>[k,texture(m[k])]))};}
function numericError(a:ArrayLike<number>,b:ArrayLike<number>){assert(a.length===b.length,'Different array length');let e=0;for(let i=0;i<a.length;i++){assert(Number.isFinite(a[i])&&Number.isFinite(b[i]),'Nonfinite source or export');e=Math.max(e,Math.abs(a[i]-b[i]));}return e;}

async function capturedEnvironment(scene:Scene,gl:WebGLRenderer){
  const source=scene.environment;assert(source,'Captured Room environment missing');
  const {width,height}=source!.image as {width:number,height:number};
  const maxMip=Math.log2(height)-2;
  assert(Number.isInteger(maxMip)&&width===3*Math.max(2**maxMip,112),'Unexpected PMREM CubeUV layout');
  const target=new WebGLRenderTarget(1024,512,{type:FloatType,format:RGBAFormat,depthBuffer:false});
  target.texture.colorSpace=LinearSRGBColorSpace;
  const shader=new ShaderMaterial({
    uniforms:{environment:{value:source}},
    defines:{ENVMAP_TYPE_CUBE_UV:'',CUBEUV_MAX_MIP:maxMip.toFixed(1),CUBEUV_TEXEL_WIDTH:(1/width).toPrecision(15),CUBEUV_TEXEL_HEIGHT:(1/height).toPrecision(15)},
    vertexShader:'varying vec2 sampleUV; void main(){sampleUV=uv;gl_Position=vec4(position.xy,0.0,1.0);}',
    fragmentShader:'uniform sampler2D environment; varying vec2 sampleUV;\n#include <cube_uv_reflection_fragment>\nvoid main(){float longitude=(sampleUV.x-0.5)*6.283185307179586;float latitude=(sampleUV.y-0.5)*3.141592653589793;vec3 direction=vec3(cos(latitude)*cos(longitude),sin(latitude),cos(latitude)*sin(longitude));gl_FragColor=vec4(textureCubeUV(environment,direction,0.0).rgb,1.0);}',
    toneMapped:false,depthTest:false,depthWrite:false,
  });
  const geometry=new PlaneGeometry(2,2),quad=new Mesh(geometry,shader),probeScene=new Scene();
  probeScene.add(quad);
  const prior=gl.getRenderTarget();
  try{
    gl.setRenderTarget(target);gl.render(probeScene,new Camera());
    gl.setRenderTarget(prior);
    const pixels=new Float32Array(1024*512*4);
    await gl.readRenderTargetPixelsAsync(target,0,0,1024,512,pixels);
    let minimum=Infinity,maximum=-Infinity,aboveOne=0;
    for(let i=0;i<pixels.length;i++){assert(Number.isFinite(pixels[i]),'Nonfinite environment radiance');if(i%4!==3){minimum=Math.min(minimum,pixels[i]);maximum=Math.max(maximum,pixels[i]);if(pixels[i]>1)aboveOne++;}else assert(pixels[i]===1,'Nonopaque environment');}
    const bytes=await new EXRExporter().parse(gl,target,{type:FloatType});
    const roundTrip=new EXRLoader().setDataType(FloatType).parse(bytes.buffer as ArrayBuffer);
    assert(roundTrip.width===1024&&roundTrip.height===512,'Environment dimensions changed');
    if(!(roundTrip.data instanceof Float32Array))throw Error('Environment EXR did not decode to Float32');
    const maximumError=numericError(pixels,roundTrip.data);
    assert(maximumError===0,'Linear EXR round trip changed radiance or orientation: '+maximumError);
    return {bytes,report:{file:'environment.exr',sha256:await digest(bytes as Uint8Array<ArrayBuffer>),bytes:bytes.byteLength,width:1024,height:512,
      colorSpace:'linear-srgb',layout:'equirectangular',floatBits:32,alpha:1,
      direction:'longitude=atan2(+Z,+X); u=longitude/(2pi)+0.5; top=+Y; bottom=-Y',
      source:'Actual Room PMREM highest-resolution roughness-zero radiance; excludes performer and piano',
      sourcePMREM:{width,height,maxMip},radiance:{minimum,maximum,aboveOne},roundTripMaximumError:maximumError,
      limitations:'RealityKit prefilters this finite-resolution capture again. Source direct area lights, tone mapping and native final pixels require separate validation.'}};
  }finally{gl.setRenderTarget(prior);target.dispose();shader.dispose();geometry.dispose();probeScene.clear();}
}

async function exportRoom(scene:Scene,gl:WebGLRenderer,camera:Camera){
  const source=scene.getObjectByName('RecitalArchitecture');assert(source,'Architecture missing');scene.updateMatrixWorld(true);
  const output=new Scene(),root=new Group();root.name='RecitalArchitecture';output.add(root);
  const instances:Mesh[]=[],lights:any[]=[],materials=new Map<any,any>();
  source!.traverse((o:any)=>{
    if(o.isLight){const row:any={type:o.type,color:o.color.toArray(),intensity:o.intensity,matrixWorld:o.matrixWorld.toArray(),castShadow:o.castShadow};
      for(const k of ['width','height','distance','decay','angle','penumbra'])if(o[k]!==undefined)row[k]=o[k];
      if(o.groundColor)row.groundColor=o.groundColor.toArray();
      if(o.target)row.targetWorld=o.target.getWorldPosition(new Vector3()).toArray();
      if(o.shadow)row.shadow={mapSize:o.shadow.mapSize.toArray(),bias:o.shadow.bias,normalBias:o.shadow.normalBias,radius:o.shadow.radius,camera:o.shadow.camera.toJSON()};
      lights.push(row);return;
    }
    if(!o.isMesh)return;
    assert(o.visible&&!Array.isArray(o.material),'Unexpected hidden or multi-material architecture');
    let m=materials.get(o.material);if(!m){m=o.material.clone();m.name='RoomMaterial_'+String(materials.size).padStart(2,'0');materials.set(o.material,m);}
    const count=o.isInstancedMesh?o.count:1;
    for(let i=0;i<count;i++){
      const mesh=new Mesh(o.geometry,m);mesh.name='Room_'+String(instances.length).padStart(3,'0')+'_'+(o.name||'Structure');
      mesh.matrixAutoUpdate=false;mesh.matrix.copy(o.matrixWorld);
      if(o.isInstancedMesh){const matrix=new Matrix4();(o as InstancedMesh).getMatrixAt(i,matrix);mesh.matrix.multiply(matrix);}
      mesh.castShadow=o.castShadow;mesh.receiveShadow=o.receiveShadow;root.add(mesh);instances.push(mesh);
    }
  });
  output.updateMatrixWorld(true);assert(instances.length > 0,'Source architecture is empty');assert(lights.length > 0,'Source lighting is empty');
  const sourceRows=[];
  for(const o of instances){const attributes:any={};for(const name of Object.keys(o.geometry.attributes)){
      const a=o.geometry.attributes[name];assert(!('isInterleavedBufferAttribute' in a),'Unexpected interleaved attribute');
      attributes[name]={count:a.count,itemSize:a.itemSize,normalized:a.normalized,componentType:a.array.constructor.name,sha256:await digest(new Uint8Array(new Uint8Array(a.array.buffer,a.array.byteOffset,a.array.byteLength)))};
    }
    const index=o.geometry.index;sourceRows.push({name:o.name,matrixWorld:o.matrixWorld.toArray(),attributes,indices:index?{count:index.count,sha256:await digest(new Uint8Array(new Uint8Array(index.array.buffer,index.array.byteOffset,index.array.byteLength)))}:null,
      triangles:(index?.count??o.geometry.attributes.position.count)/3,castShadow:o.castShadow,receiveShadow:o.receiveShadow,material:(o.material as any).name});
  }
  const glb=await new GLTFExporter().parseAsync(output,{binary:true,onlyVisible:true,trs:false,includeCustomExtensions:false});
  assert(glb instanceof ArrayBuffer,'Expected binary glTF');
  const loaded=await new GLTFLoader().parseAsync(glb as ArrayBuffer,'');loaded.scene.updateMatrixWorld(true);
  const actual=new Map<string,Mesh>();loaded.scene.traverse((o:any)=>{if(o.isMesh){assert(!actual.has(o.name),'Duplicate exported name');actual.set(o.name,o);}});
  assert(actual.size===instances.length,'Exported mesh count changed');
  const differences:any[]=[];let maxPosition=0,maxNormal=0,maxUV=0,maxMatrix=0;
  for(const expected of instances){
    const got=actual.get(expected.name);assert(got,'Missing exported mesh '+expected.name);
    const matrix=numericError(expected.matrixWorld.elements,got!.matrixWorld.elements);maxMatrix=Math.max(maxMatrix,matrix);assert(matrix<1e-6,'World transform changed');
    const e=expected.geometry,g=got!.geometry;
    for(const name of ['position','normal','uv']){
      const error=numericError(e.attributes[name].array,g.attributes[name].array);assert(error<1e-6,'Attribute changed '+expected.name+'/'+name);
      if(name==='position')maxPosition=Math.max(maxPosition,error);if(name==='normal')maxNormal=Math.max(maxNormal,error);if(name==='uv')maxUV=Math.max(maxUV,error);
    }
    assert(Boolean(e.index)===Boolean(g.index),'Index representation changed');
    if(e.index)assert(numericError(e.index.array,g.index!.array)===0,'Triangle indices changed');
    const sm=expected.material as any,dm=got!.material as any;assert(numericError(sm.color.toArray(),dm.color.toArray())<1e-6,'Base color changed');
    for(const k of ['roughness','metalness','opacity'])if(sm[k]!==undefined)assert(Math.abs(sm[k]-dm[k])<1e-6,'Material '+k+' changed');
    if(sm.normalMap)assert(numericError(sm.normalScale.toArray(),[dm.normalScale.x,-dm.normalScale.y])<1e-6,'Unexpected derivative-tangent normal scale');
    for(const k of ['map','normalMap','roughnessMap'])if(sm[k]){assert(dm[k],'Texture slot lost '+k);assert(numericError(sm[k].repeat.toArray(),dm[k].repeat.toArray())<1e-6,'Texture repeat changed');assert(numericError(sm[k].offset.toArray(),dm[k].offset.toArray())<1e-6,'Texture offset changed');}
    const sourceSampling=[];
    for(const k of ['map','normalMap','roughnessMap'])if(sm[k]){
      sourceSampling.push({slot:k,sourceAnisotropy:sm[k].anisotropy,decodedAnisotropy:dm[k].anisotropy});
      dm[k].anisotropy=sm[k].anisotropy;dm[k].needsUpdate=true;
    }
    differences.push({name:expected.name,matrixMaximumError:matrix,material:material(dm),sourceSampling});
  }
  const rendererTarget=new WebGLRenderTarget(512,384),priorTarget=gl.getRenderTarget();
  const beforePixels=new Uint8Array(512*384*4),afterPixels=new Uint8Array(beforePixels.length),visibility=new Map<Mesh,boolean>();
  for(const expected of instances){const got=actual.get(expected.name)!;got.castShadow=expected.castShadow;got.receiveShadow=expected.receiveShadow;}
  let renderComparison;
  try{
    gl.setRenderTarget(rendererTarget);gl.shadowMap.needsUpdate=true;gl.render(scene,camera);gl.readRenderTargetPixels(rendererTarget,0,0,512,384,beforePixels);
    source!.traverse((o:any)=>{if(o.isMesh){visibility.set(o,o.visible);o.visible=false;}});
    scene.add(loaded.scene);scene.updateMatrixWorld(true);gl.shadowMap.needsUpdate=true;gl.render(scene,camera);gl.readRenderTargetPixels(rendererTarget,0,0,512,384,afterPixels);
    let total=0,maximum=0,changedChannels=0;
    for(let i=0;i<beforePixels.length;i++){const d=Math.abs(beforePixels[i]-afterPixels[i]);total+=d;maximum=Math.max(maximum,d);if(d)changedChannels++;}
    renderComparison={width:512,height:384,maximumChannelDifference:maximum,meanChannelDifference:total/beforePixels.length,changedChannels,totalChannels:beforePixels.length,beforeSHA256:await digest(beforePixels),afterSHA256:await digest(afterPixels),scope:'Same actual WebGL renderer, camera, lights, environment, shadows and source scene; GLB replaces architecture mesh geometry/materials only. GLB does not store anisotropy; source anisotropy restored to corresponding maps before comparing. Source and decoded final pixels measured; source material and geometry swaps distinguish sampler/material from geometry changes. This is measurement, not native acceptance.'};
    const compare=()=>{const values=new Uint8Array(beforePixels.length);gl.shadowMap.needsUpdate=true;gl.render(scene,camera);gl.readRenderTargetPixels(rendererTarget,0,0,512,384,values);let maximum=0,total=0,changedChannels=0;for(let i=0;i<values.length;i++){const delta=Math.abs(beforePixels[i]-values[i]);maximum=Math.max(maximum,delta);total+=delta;if(delta)changedChannels++;}return {maximumChannelDifference:maximum,meanChannelDifference:total/values.length,changedChannels};};
    const decodedMaterials=new Map([...actual.values()].map(mesh=>[mesh,mesh.material]));
    for(const expected of instances)actual.get(expected.name)!.material=expected.material;
    const decodedGeometryWithSourceMaterials=compare();
    for(const expected of instances){const got=actual.get(expected.name)!;got.material=decodedMaterials.get(got)!;got.geometry=expected.geometry;}
    const sourceGeometryWithDecodedMaterials=compare();
    for(const expected of instances)actual.get(expected.name)!.material=expected.material;
    const expandedSourceMeshes=compare();
    renderComparison={...renderComparison,conservativePixelGate:{maximumAllowed:2,meanAllowed:.001,passed:maximum<=2&&renderComparison.meanChannelDifference<=.001},isolation:{decodedGeometryWithSourceMaterials,sourceGeometryWithDecodedMaterials,expandedSourceMeshes}};
  }finally{
    for(const [mesh,visible] of visibility)mesh.visible=visible;
    scene.remove(loaded.scene);gl.setRenderTarget(priorTarget);gl.shadowMap.needsUpdate=true;rendererTarget.dispose();
  }
  const environment=await capturedEnvironment(scene,gl);
  const box=new Box3().setFromObject(output);
  const report={state:'complete',atmosphere,scope:'Actual React Room scene exported by the local browser; static geometry, materials and source lighting only. No native rendering or full performance acceptance.',threeRevision:REVISION,coordinateSystem:{unit:'metre',up:'+Y',performerSide:'+Z'},sha256:await digest(glb as ArrayBuffer),bytes:(glb as ArrayBuffer).byteLength,
    meshes:instances.length,triangles:sourceRows.reduce((n,o)=>n+o.triangles,0),bounds:{min:box.min.toArray(),max:box.max.toArray()},sourceMeshes:sourceRows,sourceMaterials:[...materials.values()].map(material),sourceLights:lights,
    sourceEnvironment:{capturePosition:[0,1.1,-.65],captureSize:256,hdr:'studio_small_09_1k.hdr',hdrRotationY:.72,hdrInitialIntensity:atmosphere === 'night' ? .24 : .36,finalPMREMIntensity:scene.environmentIntensity,finalRotation:scene.environmentRotation.toArray(),background:(scene.background as any)?.toArray?.()},
    environmentProbe:environment.report,
    renderComparison,gltfRoundTrip:{meshes:actual.size,maxPositionError:maxPosition,maxNormalError:maxNormal,maxUVError:maxUV,maxWorldMatrixError:maxMatrix,allIndicesEqual:true,materials:differences}};
  const saved=await post('environment.glb',glb as ArrayBuffer);assert(saved.sha256===report.sha256,'Saved GLB identity changed');
  const probeSaved=await post('environment.exr',new Blob([environment.bytes as Uint8Array<ArrayBuffer>]));assert(probeSaved.sha256===environment.report.sha256,'Saved environment identity changed');
  await post('environment-review.json',JSON.stringify(report,null,2)+'\n');
  window.__environment={state:'complete',meshes:report.meshes,triangles:report.triangles,sha256:report.sha256,renderComparison:report.renderComparison};
}
function Probe({ready}:{ready:(scene:Scene,gl:WebGLRenderer,camera:Camera)=>void}){const {scene,camera,gl}=useThree();useFrame(()=>{if(window.__environment.state==='loading'&&scene.environment&&scene.environmentIntensity === 1&&scene.getObjectByName('RecitalArchitecture')){camera.lookAt(.1,1.8,-3);camera.updateMatrixWorld();window.__environment={state:'ready'};ready(scene,gl,camera);}});return null;}
function App(){const [source,setSource]=useState<{scene:Scene,gl:WebGLRenderer,camera:Camera}|null>(null),[status,setStatus]=useState('正在载入现有房间…'),[running,setRunning]=useState(false);return <>
  <header><h1>原生房间资源核验</h1><p>当前网页的同源建筑、材质与灯光。房间资源导出不代表完整演出已通过。</p><button disabled={!source||running} id="export" onClick={async()=>{setRunning(true);setStatus('正在导出并回读完整几何与材质…');window.__environment={state:'exporting'};try{await exportRoom(source!.scene,source!.gl,source!.camera);setStatus('已导出并回读；像素误差与未通过项目见报告。');}catch(e){window.__environment={state:'failed',error:String(e),stack:(e as Error).stack};setStatus(String(e));}}}>导出房间资源</button><p id="status" role="status">{status}</p></header>
  <Canvas shadows camera={{position:[3.5,2.1,3.4],fov:56,near:.05,far:50}} dpr={1}><Suspense fallback={null}><Room atmosphere={atmosphere}/><Probe ready={(scene,gl,camera)=>{setSource({scene,gl,camera});setStatus('已载入，可导出同源房间资源。');}}/></Suspense></Canvas>
</>;}
createRoot(document.getElementById('root')!).render(<App/>);
