// Export the original subdivided meshes for the Qt vertex shader.
import { readFileSync } from 'node:fs';
const load = path => readFileSync(new URL('../../src/renderer/vendor/amlbg/src/' + path, import.meta.url), 'utf8').replace(/^import .*;$/gm, '').replace(/^export .*;$/gm, '');
const { makePinchMesh, pairIndex } = new Function(load('mesh/grids.js') + load('util/seed.js') + load('util/math.js') + load('mesh/pinch.js') + '; return { makePinchMesh, pairIndex };')();
import { writeFileSync } from 'node:fs';
import { deflateSync } from 'node:zlib';

function crc32(bytes) {
    let crc = 0xffffffff;
    for (const b of bytes) { crc ^= b; for (let i=0;i<8;i++) crc = (crc>>>1) ^ (0xedb88320 & -(crc&1)); }
    return (crc ^ 0xffffffff) >>> 0;
}
function chunk(name, data) {
    const type = Buffer.from(name), size = Buffer.alloc(4), crc = Buffer.alloc(4);
    size.writeUInt32BE(data.length); crc.writeUInt32BE(crc32(Buffer.concat([type,data])));
    return Buffer.concat([size,type,data,crc]);
}
for (const landscape of [true,false]) for (let index=0;index<5;index++) {
    let seed=0; while(pairIndex(seed)!==index) seed++;
    const mesh=makePinchMesh(landscape, seed, 1), n=mesh.width;
    for (const [label,offset] of [['from',2],['to',4]]) {
        const bytes=Buffer.alloc(n*(1+n*4));
        for(let y=0;y<n;y++) for(let x=0;x<n;x++) {
            const values=[0,1].map(c=>Math.round((mesh.vertices[(y*n+x)*6+offset+c]/8+0.5)*4095));
            const o=y*(1+n*4)+1+x*4;
            bytes[o]=values[0]>>>4; bytes[o+1]=values[1]>>>4;
            bytes[o+2]=((values[0]&15)<<4)|(values[1]&15); bytes[o+3]=255;
        }
        const header=Buffer.alloc(13); header.writeUInt32BE(n); header.writeUInt32BE(n,4); header[8]=8; header[9]=6;
        writeFileSync(new URL(`../assets/amlbg/${landscape?'landscape':'portrait'}-${index}-${label}.png`,import.meta.url),Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),chunk('IHDR',header),chunk('IDAT',deflateSync(bytes)),chunk('IEND',Buffer.alloc(0))]));
    }
}
