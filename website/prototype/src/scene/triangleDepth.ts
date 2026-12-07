export interface VerticalFacet {points:number[][];object?:string;triangle?:number;}
export interface VerticalBounds {min:number[];max:number[];}
export interface ExactDyadicDepth {numerator:string;denominator:string;binaryExponent:number;}
export interface TriangleDepthWitness {point:number[];barycentric:number[];insideBarycentric:number[];exitFace:number;exitObject?:string;exitTriangle?:number;oneSided:boolean;ordinaryVertexDepth:number;exitPoint?:number[];}
export interface TriangleDepthResult {depth:number;exactDepth:ExactDyadicDepth;witness:TriangleDepthWitness|null;candidateFaces:number;partitionLines:number;orderLines:number;cells:number;insideCells:number;partitionArea:number;exactPartitionArea:string;pointQueryCoordinateOffset:number[];coplanarEventRule:string;kernelMode:string;}
export interface PointDepthResult {depth:number;exactDepth:ExactDyadicDepth;}
export interface CompiledPointDepth {readonly query:(position:number[],candidateIndices?:readonly number[])=>PointDepthResult;readonly faceCount:number;readonly projectedFaceCount:number;}
interface CompiledPointFacet {den:bigint;gx:bigint;gz:bigint;constant:bigint;coverage:bigint[][];sign:number;}
interface CompiledPointHit extends CompiledPointFacet {height:bigint;delta:bigint;values:bigint[];}
type Rational=[bigint,bigint];
interface Coverage {line:bigint[];gradient:bigint[];key:string;}
interface ExactFacet {index:number;source:VerticalFacet;coverage:Coverage[];height:bigint[];heightGradient:bigint[];delta:bigint[];den:bigint;poly:bigint[][];sign:number;}
interface ExactDiagnostic {sharedEdges?:number;power?:number;cells?:{poly:number[][];exactHomogeneousUV:string[][];area:number;center:number[];chosenExit:{object?:string;triangle?:number}|null}[];}
/** Exact dyadic/rational reference for the upward-exit supremum of a complete triangle.
 * Every input IEEE-754 number is treated as its exact dyadic value. Shared projected
 * edges, clipping signs, cell dimension and crossing-height ties are exact.
 * No area/depth epsilon is used. This is a bounded reference; production use awaits
 * independent verification and performance measurement.
 */
const abs=(x:bigint)=>x<0n?-x:x;
const gcd=(a:bigint,b:bigint)=>{a=abs(a);b=abs(b);while(b){const r=a%b;a=b;b=r;}return a;};
const gcd3=(a:bigint,b:bigint,c:bigint)=>gcd(gcd(a,b),c);
const sign=(x:bigint)=>x<0n?-1:x>0n?1:0;
const view=new DataView(new ArrayBuffer(8));
function dyadic(value:number):[bigint,number]{
 if(!Number.isFinite(value))throw Error('Finite exact-coordinate input required.');
 if(value===0)return [0n,0];
 view.setFloat64(0,value,false);const bits=view.getBigUint64(0,false),exponent=Number((bits>>52n)&2047n);
 let numerator=(bits&((1n<<52n)-1n))+(exponent?1n<<52n:0n),power=exponent?exponent-1023-52:-1074;
 if(bits>>63n)numerator=-numerator;
 while((numerator&1n)===0n){numerator>>=1n;power++;}
 return [numerator,power];
}
/** Exact XZ orientation for source diagnostics and cap classification; it never removes a facet from the solid index. */
export function projectedFacetOrientation(triangle:number[][]){
 if(triangle.length!==3||triangle.some(p=>p.length!==3||!p.every(Number.isFinite)))throw Error('Complete finite actual facet required.');
 const parts=triangle.flatMap(p=>[dyadic(p[0]),dyadic(p[2])]),power=Math.min(0,...parts.filter(p=>p[0]!==0n).map(p=>p[1]));
 const q=parts.map(([n,e])=>n?n<<BigInt(e-power):0n);
 return sign((q[2]-q[0])*(q[5]-q[1])-(q[3]-q[1])*(q[4]-q[0]));
}
/** Correctly rounded IEEE-754 value; hard gates use the exact rational comparison below. */
function ratio(n:bigint,d:bigint,power=0):number{
 if(d<=0n)throw Error('Positive exact denominator required.');if(!n)return 0;
 const negative=n<0n;n=abs(n);
 let e=n.toString(2).length-d.toString(2).length;
 if(e>=0?n<(d<<BigInt(e)):(n<<BigInt(-e))<d)e--;
 let exponent=e+power;
 const rounded=(shift:number)=>{
  const a=shift>=0?n<<BigInt(shift):n,b=shift>=0?d:d<<BigInt(-shift),q=a/b,r=a%b;
  return 2n*r>b||2n*r===b&&(q&1n)!==0n?q+1n:q;
 };
 let bits:bigint;
 if(exponent< -1022)bits=rounded(power+1074);
 else{
  let mantissa=rounded(52-e);
  if(mantissa===1n<<53n){mantissa>>=1n;exponent++;}
  if(exponent>1023)throw Error('Exact physical value exceeds finite IEEE-754 range.');
  bits=(BigInt(exponent+1023)<<52n)+(mantissa-(1n<<52n));
 }
 view.setBigUint64(0,bits+(negative?1n<<63n:0n),false);return view.getFloat64(0,false);
}
export function compareExactDepthMillimetres(value:ExactDyadicDepth,limitMM:number){
 const [limit,exponent]=dyadic(limitMM),numerator=BigInt(value.numerator)*1000n,denominator=BigInt(value.denominator),shift=value.binaryExponent-exponent;
 if(denominator<=0n)throw Error('Positive exact denominator required.');
 return sign(shift>=0?(numerator<<BigInt(shift))-limit*denominator:numerator-((limit*denominator)<<BigInt(-shift)));
}
export function compareExactDepths(a:ExactDyadicDepth,b:ExactDyadicDepth){
 const an=BigInt(a.numerator)*BigInt(b.denominator),bn=BigInt(b.numerator)*BigInt(a.denominator),shift=a.binaryExponent-b.binaryExponent;
 return sign(shift>=0?(an<<BigInt(shift))-bn:an-(bn<<BigInt(-shift)));
}
function point(u:bigint,v:bigint,w:bigint):bigint[]{
 if(!w)throw Error('Finite rational intersection required.');
 if(w<0n){u=-u;v=-v;w=-w;}const d=gcd3(u,v,w);return [u/d,v/d,w/d];
}
const pointEqual=(a:bigint[],b:bigint[])=>a[0]===b[0]&&a[1]===b[1]&&a[2]===b[2];
const dot=(l:bigint[],p:bigint[])=>l[0]*p[2]+l[1]*p[0]+l[2]*p[1];
const coeff=(v:bigint[])=>[v[0],v[1]-v[0],v[2]-v[0]];
const subtract=(a:bigint[],b:bigint[])=>a.map((v,i)=>v-b[i]);
const multiply=(a:bigint[],s:bigint)=>a.map(v=>v*s);
const canonical=(line:bigint[])=>{const d=gcd3(line[0],line[1],line[2]);if(!d)return null;const s=line.find(v=>v!==0n)!<0n?-d:d;return line.map(v=>v/s);};
const base=()=>[[0n,0n,1n],[1n,0n,1n],[0n,1n,1n]];
function tidy(poly:bigint[][]):bigint[][]{
 const out:bigint[][]=[];for(const p of poly)if(!out.length||!pointEqual(p,out.at(-1)!))out.push(p);
 if(out.length>1&&pointEqual(out[0],out.at(-1)!))out.pop();return out;
}
function clip(poly:bigint[][],line:bigint[],direction=1n):bigint[][]{
 const out:bigint[][]=[];
 for(let i=0;i<poly.length;i++){
  const a=poly[i],b=poly[(i+1)%poly.length],da=direction*dot(line,a),db=direction*dot(line,b);
  if(da>=0n)out.push(a);
  if((da>=0n)!==(db>=0n))out.push(point(da*b[0]-db*a[0],da*b[1]-db*a[1],da*b[2]-db*a[2]));
 }
 return tidy(out);
}
const determinant=(a:bigint[],b:bigint[],c:bigint[])=>a[0]*(b[1]*c[2]-b[2]*c[1])-a[1]*(b[0]*c[2]-b[2]*c[0])+a[2]*(b[0]*c[1]-b[1]*c[0]);
function interiorTriangle(poly:bigint[][]):bigint[][]|null{
 if(poly.length<3)return null;const a=poly[0];
 for(let i=1;i+1<poly.length;i++){
  const b=poly[i],c=poly[i+1];if(determinant(a,b,c))return [a,b,c];
 }
 return null;
}
function interior(poly:bigint[][]):bigint[]|null{
 const triangle=interiorTriangle(poly);if(!triangle)return null;
 const [a,b,c]=triangle;
 return point(a[0]*b[2]*c[2]+b[0]*a[2]*c[2]+c[0]*a[2]*b[2],a[1]*b[2]*c[2]+b[1]*a[2]*c[2]+c[1]*a[2]*b[2],3n*a[2]*b[2]*c[2]);
}
function fractionAdd(a:Rational,b:Rational):Rational{
 const common=gcd(a[1],b[1]),n=a[0]*(b[1]/common)+b[0]*(a[1]/common),d=a[1]/common*b[1],reduce=gcd(n,d);
 return [n/reduce,d/reduce];
}
function area(poly:bigint[][]):Rational{
 let sum:Rational=[0n,1n];for(let i=0;i<poly.length;i++){const a=poly[i],b=poly[(i+1)%poly.length];sum=fractionAdd(sum,[a[0]*b[1]-a[1]*b[0],a[2]*b[2]]);}
 const n=abs(sum[0]),d=sum[1]*2n,reduce=gcd(n,d);return [n/reduce,d/reduce];
}
function exactDirections(normals:bigint[][]):bigint[][]{
 if(!normals.length)return [[1n,0n]];
 const rays=new Map<string,bigint[]>();
 for(const n of normals){const d=gcd(n[0],n[1]);if(!d)continue;const r=[-n[1]/d,n[0]/d];rays.set(r.join(','),r);rays.set(r.map(v=>-v).join(','),r.map(v=>-v));}
 if(!rays.size)return [[1n,0n]];
 const half=(r:bigint[])=>r[1]>0n||r[1]===0n&&r[0]>=0n?0:1;
 const order=[...rays.values()].sort((a,b)=>half(a)-half(b)||-sign(a[0]*b[1]-a[1]*b[0])),out=[];
 for(let i=0;i<order.length;i++){
  const a=order[i],b=order[(i+1)%order.length],cross=a[0]*b[1]-a[1]*b[0];
  out.push(cross===0n?[-a[1],a[0]]:[a[0]+b[0],a[1]+b[1]]);
 }
 return out;
}
export function triangleUpwardDepth(triangle:number[][],allFaces:readonly VerticalFacet[],bounds:VerticalBounds,{coordinateOffset=[0,0],maximumCells=100000,diagnostics=null}:{coordinateOffset?:number[];maximumCells?:number;diagnostics?:ExactDiagnostic|null}={}):TriangleDepthResult{
 if(triangle.length!==3||triangle.some(p=>p.length!==3)||coordinateOffset.length!==2||bounds.min.length!==3||bounds.max.length!==3)throw Error('Complete coordinate tuples required.');
 const finiteBounds=allFaces.length?bounds:{min:triangle[0],max:triangle[0]};
 const numbers=[...triangle.flat(),...finiteBounds.min,...finiteBounds.max,...coordinateOffset,...allFaces.flatMap(f=>f.points.flat())],parts=new Map<number,[bigint,number]>(numbers.map(x=>[x,dyadic(x)])),power=Math.min(0,...[...parts.values()].filter(p=>p[0]!==0n).map(p=>p[1]));
 const integer=(value:number)=>{const [n,e]=parts.get(value)!;return n? n<<BigInt(e-power):0n;},skin=triangle.map(p=>p.map(integer)),offset=coordinateOffset.map(integer),limits={min:finiteBounds.min.map(integer),max:finiteBounds.max.map(integer)};
 const e1=subtract(skin[1],skin[0]),e2=subtract(skin[2],skin[0]),normal=[e1[1]*e2[2]-e1[2]*e2[1],e1[2]*e2[0]-e1[0]*e2[2],e1[0]*e2[1]-e1[1]*e2[0]];
 if(normal.every(v=>v===0n))throw Error('A degenerate triangle has no surface interior.');
 if(!allFaces.length)return {depth:0,exactDepth:{numerator:'0',denominator:'1',binaryExponent:0},witness:null,candidateFaces:0,partitionLines:0,orderLines:0,cells:1,insideCells:0,partitionArea:.5,exactPartitionArea:'1/2',pointQueryCoordinateOffset:[...coordinateOffset],coplanarEventRule:'Coincident heights use exact local 3D-interior classification; the first non-interior event is the exit.',kernelMode:'exact-dyadic-rational'};
 const skinCoordinates=[0,1,2].map(axis=>coeff(skin.map(p=>p[axis]))),skinY=skinCoordinates[1],faces:ExactFacet[]=[],lines:bigint[][]=[],lineKeys=new Set<string>(),edges=new Map<string,{line:bigint[];gradient:bigint[]}>();
 const addLine=(line:bigint[])=>{const normalized=canonical(line);if(!normalized)return;const key=normalized.join(',');if(!lineKeys.has(key)){lineKeys.add(key);lines.push(normalized);}};
 for(let axis=0;axis<3;axis++){addLine(subtract(skinCoordinates[axis],[limits.min[axis],0n,0n]));addLine(subtract([limits.max[axis],0n,0n],skinCoordinates[axis]));}
 function sharedEdge(a:bigint[],b:bigint[],orientation:bigint):Coverage{
  const ak=a[0]+','+a[2],bk=b[0]+','+b[2],forward=ak<bk,p=forward?a:b,q=forward?b:a,key=forward?ak+'|'+bk:bk+'|'+ak;
  let edge=edges.get(key);
  if(!edge){const dx=q[0]-p[0],dz=q[2]-p[2];edge={line:coeff(skin.map(s=>dx*(s[2]+offset[1]-p[2])-dz*(s[0]+offset[0]-p[0]))),gradient:[-dz,dx]};edges.set(key,edge);}
  const direction=orientation*(forward?1n:-1n);return {line:multiply(edge.line,direction),gradient:multiply(edge.gradient,direction),key};
 }
 for(let index=0;index<allFaces.length;index++){
  const source=allFaces[index];if(source.points.length!==3||source.points.some(p=>p.length!==3))throw Error('Complete actual facet required.');
  const [a,b,c]=source.points.map(p=>p.map(integer)),det=(b[0]-a[0])*(c[2]-a[2])-(b[2]-a[2])*(c[0]-a[0]);
  if(!det)continue;const orientation=det>0n?1n:-1n,den=abs(det),coverage=[[a,b],[b,c],[c,a]].map(([p,q])=>sharedEdge(p,q,orientation));
  let poly=base();for(const edge of coverage){poly=clip(poly,edge.line);if(!interiorTriangle(poly))break;}if(!interiorTriangle(poly))continue;
  const height=coeff(skin.map(s=>{const x=s[0]+offset[0]-a[0],z=s[2]+offset[1]-a[2];return orientation*(a[1]*det+(x*(c[2]-a[2])-z*(c[0]-a[0]))*(b[1]-a[1])+((b[0]-a[0])*z-(b[2]-a[2])*x)*(c[1]-a[1]));})),delta=subtract(height,multiply(skinY,den));
  if(poly.every(p=>dot(delta,p)<0n))continue;
  const heightGradient=[orientation*((c[2]-a[2])*(b[1]-a[1])-(b[2]-a[2])*(c[1]-a[1])),orientation*((b[0]-a[0])*(c[1]-a[1])-(c[0]-a[0])*(b[1]-a[1]))];
  const face={index,source,coverage,height,heightGradient,delta,den,poly,sign:det<0n?1:-1};faces.push(face);coverage.forEach(e=>addLine(e.line));addLine(delta);
 }
 let orderLines=0;
 for(let i=0;i<faces.length;i++)for(let j=0;j<i;j++){
  const a=faces[i],b=faces[j],line=subtract(multiply(a.height,b.den),multiply(b.height,a.den));if(!canonical(line))continue;
  let common=a.poly;for(const edge of b.coverage){common=clip(common,edge.line);if(!interiorTriangle(common))break;}if(!interiorTriangle(common))continue;
  const values=common.map(p=>dot(line,p));if(values.some(v=>v<0n)&&values.some(v=>v>0n)){addLine(line);orderLines++;}
 }
 let cells=[base()];
 for(const line of lines){
  const split=[];for(const poly of cells){const values=poly.map(p=>dot(line,p));if(values.some(v=>v<0n)&&values.some(v=>v>0n)){for(const direction of [1n,-1n]){const part=clip(poly,line,direction);if(interiorTriangle(part))split.push(part);}}else split.push(poly);}
  cells=split;if(cells.length>maximumCells)throw Error('Actual exact vertical partition exceeded the declared cell budget: '+cells.length);
 }
 const compareHeights=(a:ExactFacet,b:ExactFacet,p:bigint[])=>sign(dot(a.height,p)*b.den-dot(b.height,p)*a.den);
 function exit(p:bigint[]):ExactFacet|null{
  for(const axis of [0,2]){const value=dot(skinCoordinates[axis],p);if(value<limits.min[axis]*p[2]||value>limits.max[axis]*p[2])return null;}
  const covered=faces.filter(f=>f.coverage.every(e=>dot(e.line,p)>=0n)),edgeNormals=covered.flatMap(f=>f.coverage.filter(e=>dot(e.line,p)===0n).map(e=>e.gradient));
  function isStrictInterior(heightFace:ExactFacet|null=null){
   const height=heightFace?dot(heightFace.height,p):dot(skinCoordinates[1],p),heightDenominator=(heightFace?.den??1n)*p[2];
   if(height<=limits.min[1]*heightDenominator||height>=limits.max[1]*heightDenominator)return false;
   const relative=(f:ExactFacet)=>heightFace?dot(f.height,p)*heightFace.den-dot(heightFace.height,p)*f.den:dot(f.delta,p);
   const atPoint=covered.filter(f=>relative(f)===0n),normals=[...edgeNormals];
   // Check every local 3D direction, including gaps between coincident sloped boundaries.
   for(let i=0;i<atPoint.length;i++)for(let j=0;j<i;j++)normals.push(subtract(multiply(atPoint[i].heightGradient,atPoint[j].den),multiply(atPoint[j].heightGradient,atPoint[i].den)));
   for(const direction of exactDirections(normals)){
    const active=covered.filter(f=>f.coverage.every(e=>dot(e.line,p)>0n||e.gradient[0]*direction[0]+e.gradient[1]*direction[1]>0n));
    const above=active.filter(f=>relative(f)>0n),at=active.filter(f=>relative(f)===0n),winding=above.reduce((sum,f)=>sum+f.sign,0);
    let localWinding=winding+at.reduce((sum,f)=>sum+f.sign,0);if(winding<=0||localWinding<=0)return false;
    const firstOrder=(f:ExactFacet)=>f.heightGradient[0]*direction[0]+f.heightGradient[1]*direction[1],compareFirstOrder=(a:ExactFacet,b:ExactFacet)=>sign(firstOrder(a)*b.den-firstOrder(b)*a.den);
    at.sort(compareFirstOrder);
    for(let i=0;i<at.length;){let j=i+1,change=at[i].sign;while(j<at.length&&compareFirstOrder(at[i],at[j])===0){change+=at[j].sign;j++;}localWinding-=change;if(localWinding<=0)return false;i=j;}
   }
   return true;
  }
  if(!isStrictInterior())return null;
  const events=covered.filter(f=>dot(f.delta,p)>0n).sort((a,b)=>compareHeights(a,b,p));
  for(let i=0;i<events.length;){
   let j=i+1;while(j<events.length&&compareHeights(events[i],events[j],p)===0)j++;
   // A zero-length vertical contact may still leave the 3D interior; only a true interior seam is skipped.
   if(!isStrictInterior(events[i]))return events.slice(i,j).find(f=>f.sign>0)??events[i];
   i=j;
  }
  throw Error('The actual solid does not close above an exact interior point.');
 }
 const bary=(p:bigint[])=>[ratio(p[2]-p[0]-p[1],p[2]),ratio(p[0],p[2]),ratio(p[1],p[2])],position=(p:bigint[])=>skinCoordinates.map(l=>ratio(dot(l,p),p[2],power));
 let maximum:Rational=[0n,1n],witness:TriangleDepthWitness|null=null,insideCells=0,partitionArea:Rational=[0n,1n];
 if(diagnostics){diagnostics.cells=[];diagnostics.sharedEdges=edges.size;diagnostics.power=power;}
 for(const poly of cells){
  const center=interior(poly);if(!center)throw Error('Exact partition retained a zero-area cell.');
  const face=exit(center),cellArea=area(poly);partitionArea=fractionAdd(partitionArea,cellArea);
  if(diagnostics)diagnostics.cells!.push({poly:poly.map(bary),exactHomogeneousUV:poly.map(p=>p.map(String)),area:ratio(...cellArea),center:bary(center),chosenExit:face?{object:face.source.object,triangle:face.source.triangle}:null});
  if(!face)continue;insideCells++;
  for(const p of poly){
   const candidate:Rational=[dot(face.delta,p),face.den*p[2]];
   if(candidate[0]*maximum[1]<=maximum[0]*candidate[1])continue;maximum=candidate;
   const ordinary=exit(p),ordinaryValue:Rational=ordinary?[dot(ordinary.delta,p),ordinary.den*p[2]]:[0n,1n];
   witness={point:position(p),barycentric:bary(p),insideBarycentric:bary(center),exitFace:face.index,exitObject:face.source.object,exitTriangle:face.source.triangle,oneSided:candidate[0]*ordinaryValue[1]>ordinaryValue[0]*candidate[1],ordinaryVertexDepth:ratio(...ordinaryValue,power)};
  }
 }
 if(partitionArea[0]*2n!==partitionArea[1])throw Error('Exact cells do not partition the original triangle.');
 return {depth:ratio(...maximum,power),exactDepth:{numerator:String(maximum[0]),denominator:String(maximum[1]),binaryExponent:power},witness,candidateFaces:faces.length,partitionLines:lines.length,orderLines,cells:cells.length,insideCells,partitionArea:ratio(...partitionArea),exactPartitionArea:partitionArea.map(String).join('/'),pointQueryCoordinateOffset:[...coordinateOffset],coplanarEventRule:'Coincident heights use exact local 3D-interior classification; the first non-interior event is the exit.',kernelMode:'exact-dyadic-rational'};
}

/** Precompile one immutable solid (or one immutable grid-cell candidate set).
 * The caller owns candidate completeness. No float perturbation or tolerance is used.
 * All coordinates are copied into exact constants; later source edits cannot change this object.
 */
export function compilePointDepth(allFaces:readonly VerticalFacet[],bounds:VerticalBounds):CompiledPointDepth{
 if(bounds.min.length!==3||bounds.max.length!==3)throw Error('Complete coordinate tuples required.');
 const parts=new Map<number,[bigint,number]>();let power=0;
 const visit=(value:number)=>{if(!parts.has(value)){const pair=dyadic(value);parts.set(value,pair);if(pair[0]&&pair[1]<power)power=pair[1];}};
 for(const source of allFaces){
  if(source.points.length!==3||source.points.some(p=>p.length!==3))throw Error('Complete actual facet required.');
  for(const p of source.points)for(const v of p)visit(v);
 }
 if(allFaces.length)for(const v of [...bounds.min,...bounds.max])visit(v);
 const integer=(value:number)=>{const [n,e]=parts.get(value)!;return n?n<<BigInt(e-power):0n;};
 const limits=allFaces.length?{min:bounds.min.map(integer),max:bounds.max.map(integer)}:null;
 const planes:(CompiledPointFacet|null)[]=allFaces.map(source=>{
  const [a,b,c]=source.points.map(p=>p.map(integer)),det=(b[0]-a[0])*(c[2]-a[2])-(b[2]-a[2])*(c[0]-a[0]);
  if(!det)return null;
  const orientation=det>0n?1n:-1n;
  let den=abs(det),gx=orientation*((c[2]-a[2])*(b[1]-a[1])-(b[2]-a[2])*(c[1]-a[1])),
   gz=orientation*((b[0]-a[0])*(c[1]-a[1])-(c[0]-a[0])*(b[1]-a[1])),constant=a[1]*den-gx*a[0]-gz*a[2];
  const divisor=gcd(gcd3(den,gx,gz),constant);den/=divisor;gx/=divisor;gz/=divisor;constant/=divisor;
  const coverage=[[a,b],[b,c],[c,a]].map(([p,q])=>{
   const dx=q[0]-p[0],dz=q[2]-p[2],values=[-orientation*dz,orientation*dx,orientation*(dz*p[0]-dx*p[2])],divisor=gcd3(values[0],values[1],values[2]);
   return values.map(v=>v/divisor);
  });
  return {den,gx,gz,constant,coverage,sign:det<0n?1:-1};
 });
 const zero=():PointDepthResult=>({depth:0,exactDepth:{numerator:'0',denominator:'1',binaryExponent:0}});
 function query(position:number[],candidateIndices?:readonly number[]):PointDepthResult{
  if(position.length!==3)throw Error('Complete coordinate tuples required.');
  const values=position.map(dyadic),queryPower=values.reduce((p,[n,e])=>n&&e<p?e:p,power),factor=1n<<BigInt(power-queryPower);
  // Base coordinates are integer * 2^power. A finer query grid multiplies each base
  // coordinate by factor = 2^(power-queryPower), without rounding a physical value.
  // Its plane height is (gx*x + gz*z + constant*factor) / den in query-grid units.
  const [x,y,z]=values.map(([n,e])=>n?n<<BigInt(e-queryPower):0n);
  if(!limits)return zero();
  const pointLimits=limits;
  if(x<limits.min[0]*factor||x>limits.max[0]*factor||z<limits.min[2]*factor||z>limits.max[2]*factor
   ||y<=limits.min[1]*factor||y>=limits.max[1]*factor)return zero();
  let candidates=planes;
  if(candidateIndices!==undefined){
   const seen=new Set<number>();candidates=[];
   for(const i of candidateIndices){
    if(!Number.isInteger(i)||i<0||i>=planes.length||seen.has(i))throw Error('Unique actual candidate facet indices required.');
    seen.add(i);candidates.push(planes[i]);
   }
  }
  const covered:CompiledPointHit[]=[];
  for(const plane of candidates){
   if(!plane)continue;
   const coverage=plane.coverage.map(([nx,nz,c])=>nx*x+nz*z+c*factor);
   if(coverage.some(v=>v<0n))continue;
   const height=plane.gx*x+plane.gz*z+plane.constant*factor,delta=height-y*plane.den;
   if(delta<0n)continue;
   covered.push({...plane,height,delta,values:coverage});
  }
  const edgeNormals=covered.flatMap(f=>f.coverage.filter((_,i)=>f.values[i]===0n).map(e=>e.slice(0,2)));
  function strict(heightFace:CompiledPointHit|null=null){
   const height=heightFace?.height??y,denominator=heightFace?.den??1n;
   if(height<=pointLimits.min[1]*factor*denominator||height>=pointLimits.max[1]*factor*denominator)return false;
   const relative=(f:CompiledPointHit)=>heightFace?f.height*heightFace.den-heightFace.height*f.den:f.delta;
   const at=covered.filter(f=>relative(f)===0n),above=covered.filter(f=>relative(f)>0n);
   // Away from projected edges, identical local slopes have no angular gap.
   if(!edgeNormals.length&&(at.length<2||at.every(f=>f.gx*at[0].den===at[0].gx*f.den&&f.gz*at[0].den===at[0].gz*f.den))){
    const upper=above.reduce((n,f)=>n+f.sign,0);return upper>0&&upper+at.reduce((n,f)=>n+f.sign,0)>0;
   }
   const normals=[...edgeNormals];
   for(let i=0;i<at.length;i++)for(let j=0;j<i;j++)normals.push([at[i].gx*at[j].den-at[j].gx*at[i].den,at[i].gz*at[j].den-at[j].gz*at[i].den]);
   for(const direction of exactDirections(normals)){
    const active=(f:CompiledPointHit)=>f.coverage.every((e,i)=>f.values[i]>0n||e[0]*direction[0]+e[1]*direction[1]>0n);
    const a=at.filter(active),upper=above.filter(active).reduce((n,f)=>n+f.sign,0);
    let winding=upper+a.reduce((n,f)=>n+f.sign,0);if(upper<=0||winding<=0)return false;
    const firstOrder=(f:CompiledPointHit)=>f.gx*direction[0]+f.gz*direction[1],compare=(a:CompiledPointHit,b:CompiledPointHit)=>sign(firstOrder(a)*b.den-firstOrder(b)*a.den);
    a.sort(compare);
    for(let i=0;i<a.length;){let j=i+1,change=a[i].sign;while(j<a.length&&compare(a[i],a[j])===0){change+=a[j].sign;j++;}winding-=change;if(winding<=0)return false;i=j;}
   }
   return true;
  }
  if(!strict())return zero();
  const compare=(a:CompiledPointHit,b:CompiledPointHit)=>sign(a.height*b.den-b.height*a.den),events=covered.filter(f=>f.delta>0n).sort(compare);
  for(let i=0;i<events.length;){
   let j=i+1;while(j<events.length&&compare(events[i],events[j])===0)j++;
   if(!strict(events[i])){
    const face=events.slice(i,j).find(f=>f.sign>0)??events[i];
    return {depth:ratio(face.delta,face.den,queryPower),exactDepth:{numerator:String(face.delta),denominator:String(face.den),binaryExponent:queryPower}};
   }
   i=j;
  }
  throw Error('The actual solid does not close above an exact interior point.');
 }
 return Object.freeze({query,faceCount:planes.length,projectedFaceCount:planes.filter(Boolean).length});
}
