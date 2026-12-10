import { closeSync, createReadStream, createWriteStream, openSync, writeSync } from 'node:fs';
import { rename, unlink } from 'node:fs/promises';
import { pipeline } from 'node:stream/promises';

const arrayTag=Symbol('review-array');
let serial=0;
export interface ReviewArray {
  readonly [arrayTag]:true;readonly path:string;count:number;bytes:number;
  append(value:unknown):void;close():void;
}
/** Large actual-pose arrays are retained on disk as they are observed, not in a single JS string. */
export function createReviewArray(output:string):ReviewArray {
  const path=output+'.'+process.pid+'.'+(serial++)+'.array.json',fd=openSync(path,'wx');let closed=false;
  const write=(text:string)=>{const bytes=Buffer.from(text);let offset=0;while(offset<bytes.length)offset+=writeSync(fd,bytes,offset,bytes.length-offset);return bytes.length;};
  write('[\n');
  return {[arrayTag]:true,path,count:0,bytes:2,
    append(value:unknown){if(closed)throw new Error('Review array is closed.');const text=JSON.stringify(value);if(text===undefined)throw new Error('Invalid review row.');
      this.bytes+=write((this.count?',\n':'')+text);this.count++;},
    close(){if(!closed){this.bytes+=write('\n]');closeSync(fd);closed=true;}},
  };
}
function isReviewArray(value:unknown):value is ReviewArray {
  return Boolean(value&&typeof value==='object'&&arrayTag in value);
}
/** Same JSON object/array schema; commit only after all stream writes finish successfully. */
export async function writeReviewJSON(output:string,value:Record<string,unknown>) {
  const arrays:ReviewArray[]=[],temporary=output+'.'+process.pid+'.tmp';
  async function* chunks(value:unknown):AsyncGenerator<string|Buffer> {
    if(isReviewArray(value)) {
      value.close();arrays.push(value);yield*createReadStream(value.path);return;
    }
    if(Array.isArray(value)) {
      yield '[\n';for(let i=0;i<value.length;i++){if(i)yield ',\n';yield JSON.stringify(value[i])??'null';}yield '\n]';return;
    }
    if(value&&typeof value==='object') {
      yield '{';let first=true;
      for(const [key,item]of Object.entries(value)) {
        if(item===undefined||typeof item==='function'||typeof item==='symbol')continue;
        if(!first)yield ',';first=false;yield '\n'+JSON.stringify(key)+':';yield*chunks(item);
      }
      yield '\n}';return;
    }
    const text=JSON.stringify(value);if(text===undefined)throw new Error('Invalid JSON value.');yield text;
  }
  await pipeline(chunks(value),createWriteStream(temporary,{flags:'wx'}));
  await rename(temporary,output);
  await Promise.all(arrays.map(array=>unlink(array.path)));
}
