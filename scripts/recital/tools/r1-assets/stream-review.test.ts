import assert from 'node:assert/strict';
import { test } from 'node:test';
import { mkdtemp, readFile, rm, stat, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createReviewArray, writeReviewJSON } from './stream-review.ts';

test('spooled actual-pose arrays preserve the complete existing JSON schema',async()=>{
  const directory=await mkdtemp(join(tmpdir(),'hp-review-json-'));
  try {
    const output=join(directory,'report.json'),rows=createReviewArray(output),frames=createReviewArray(join(directory,'poses.json'));
    const expectedRows=Array.from({length:8},(_,index)=>({index,hand:index%2?'right':'left',
      bones:Array.from({length:61},(_,bone)=>({name:'骨'+bone,worldMatrix:Array.from({length:16},(_,i)=>i+index/10)})),
      keys:Array.from({length:88},(_,midi)=>({midi:midi+21,depth:index/8})),gapMM:.00001,missing:null}));
    expectedRows.forEach(row=>rows.append(row));frames.append({time:1,matrices:expectedRows[0].bones});
    const value={kind:'diagnostic-motion',status:'not-final',unknown:undefined,rows,packet:{frames},empty:[]};
    await writeReviewJSON(output,value);
    assert.deepEqual(JSON.parse(await readFile(output,'utf8')),{kind:'diagnostic-motion',status:'not-final',rows:expectedRows,
      packet:{frames:[{time:1,matrices:expectedRows[0].bones}]},empty:[]});
    await assert.rejects(stat(rows.path));await assert.rejects(stat(frames.path));
  } finally {await rm(directory,{recursive:true,force:true});}
});
test('serialization failure retains the prior report and recoverable observations',async()=>{
  const directory=await mkdtemp(join(tmpdir(),'hp-review-json-'));
  const output=join(directory,'report.json'),rows=createReviewArray(output);
  try {
    await writeFile(output,'{"prior":true}\n');rows.append({id:'observed',value:42});
    await assert.rejects(writeReviewJSON(output,{rows,unsupported:1n}),TypeError);
    rows.close();assert.equal(await readFile(output,'utf8'),'{"prior":true}\n');
    assert.deepEqual(JSON.parse(await readFile(rows.path,'utf8')),[{id:'observed',value:42}]);
    assert.throws(()=>rows.append({id:'late'}),/closed/);
  } finally {rows.close();await rm(directory,{recursive:true,force:true});}
});
test('ordinary nested arrays are emitted without one complete report string',async()=>{
  const directory=await mkdtemp(join(tmpdir(),'hp-review-json-'));
  try {
    const output=join(directory,'report.json'),value={bounds:{rows:Array.from({length:10000},(_,i)=>({i,values:[i,null,'指腹']}))}};
    await writeReviewJSON(output,value);assert.deepEqual(JSON.parse(await readFile(output,'utf8')),value);
  } finally {await rm(directory,{recursive:true,force:true});}
});
