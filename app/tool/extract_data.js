// Usage: node tool/extract_data.js ../index.html assets/data.json
const fs=require('fs');
let src=fs.readFileSync(process.argv[2],'utf8');
// keep only data declarations
const lines=src.split('\n').filter(l=>/^(const (AREAS|RC|TYPES|SEED|REG|LV|BM|WHEN)=| )/.test(l)||l.startsWith(' '));
const code=src.slice(src.indexOf('const AREAS'),src.indexOf('let A,D'))+'\n'+src.slice(src.indexOf('const LV='),src.indexOf('const tr='));
const out=new Function(code+';return {AREAS,RC,TYPES,SEED,REG,LV,BM,WHEN}')();
fs.writeFileSync(process.argv[3],JSON.stringify(out));
const a=out.AREAS.duyong;console.log(Object.keys(a));console.log('D keys',Object.keys(a.D[0]),'FZ',a.FZ&&Object.keys(a.FZ[0]),'OUT len',a.OUT.length);
console.log(JSON.stringify(a.FZ.map(z=>({...z,poly:z.poly.length}))).slice(0,800));
console.log(JSON.stringify(out.SEED[0]),out.SEED.length);
console.log(JSON.stringify(out.LV));
