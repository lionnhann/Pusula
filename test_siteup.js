// Siteyi yönetim anahtarıyla zip'ten güncelleme: yetki, güvenli yol, uygulama kontrolü, yedek ve geri alma
const {spawn}=require("child_process");const fs=require("fs"),os=require("os"),path=require("path"),zlib=require("zlib");
const dir=fs.mkdtempSync(path.join(os.tmpdir(),"pusula-su-"));
for(const f of["server.js","package.json","langpacks.json"])if(fs.existsSync(path.join(__dirname,f)))fs.copyFileSync(path.join(__dirname,f),path.join(dir,f));
fs.mkdirSync(path.join(dir,"public"));fs.writeFileSync(path.join(dir,"public","index.html"),'<html><body id="main">ESKI</body></html>');
const port=3930+Math.floor(Math.random()*50),TOK="test-token-0123456789abcdef";
const p=spawn("node",["server.js"],{cwd:dir,env:{...process.env,PORT:port,DB_PATH:path.join(dir,"data","t.db"),ADMIN_TOKEN:TOK,REQUIRE_VERIFY:"0"},stdio:"ignore"});
const sleep=ms=>new Promise(r=>setTimeout(r,ms));let ok=0;const t=(c,m)=>{if(!c){console.error("FAIL",m);p.kill();process.exit(1)}ok++};
const T=(()=>{const a=[];for(let n=0;n<256;n++){let c=n;for(let k=0;k<8;k++)c=c&1?0xedb88320^(c>>>1):c>>>1;a[n]=c>>>0}return a})();
const crc=b=>{let c=0xffffffff;for(const x of b)c=T[(c^x)&255]^(c>>>8);return(c^0xffffffff)>>>0};
function zip(files,raw){const loc=[],cen=[];let off=0;for(const[name,data]of Object.entries(files)){const nb=Buffer.from(name),d=Buffer.from(data),c=zlib.deflateRawSync(d),m=raw?0:8,cd=raw?d:c;
 const h=Buffer.alloc(30);h.writeUInt32LE(0x04034b50,0);h.writeUInt16LE(20,4);h.writeUInt16LE(m,8);h.writeUInt32LE(crc(d),14);h.writeUInt32LE(cd.length,18);h.writeUInt32LE(d.length,22);h.writeUInt16LE(nb.length,26);
 const e=Buffer.alloc(46);e.writeUInt32LE(0x02014b50,0);e.writeUInt16LE(20,4);e.writeUInt16LE(20,6);e.writeUInt16LE(m,10);e.writeUInt32LE(crc(d),16);e.writeUInt32LE(cd.length,20);e.writeUInt32LE(d.length,24);e.writeUInt16LE(nb.length,28);e.writeUInt32LE(off,42);
 loc.push(h,nb,cd);cen.push(e,nb);off+=30+nb.length+cd.length}
 const cb=Buffer.concat(cen),eo=Buffer.alloc(22);eo.writeUInt32LE(0x06054b50,0);eo.writeUInt16LE(Object.keys(files).length,8);eo.writeUInt16LE(Object.keys(files).length,10);eo.writeUInt32LE(cb.length,12);eo.writeUInt32LE(off,16);return Buffer.concat([...loc,cb,eo])}
(async()=>{await sleep(1800);const B="http://127.0.0.1:"+port;
const up=(buf,tok)=>fetch(B+"/site-up",{method:"PUT",headers:{"x-admin-token":tok===undefined?TOK:tok,"content-type":"application/zip"},body:buf});
const idx=v=>'<html><head></head><body id="main">'+v+'</body></html>';
t((await up(zip({"index.html":idx("A")}),"yanlis")).status===401,"yanlış anahtar 401");
t((await up(zip({"index.html":idx("A")}),"")).status===401,"anahtarsız 401");
let r=await up(zip({"index.html":idx("SURUM1"),"sw.js":'const C="pusula-v900";',"lang/de.json":'{"a":"b"}',"css/a.css":"body{}","x.php":"<?php","run.sh":"rm","İkon.PNG":"x",".env":"SECRET"}));let j=await r.json();
t(r.status===200&&j.ok&&j.files>=4,"geçerli zip kabul: "+JSON.stringify(j));t(j.sw==="pusula-v900","sw sürümü");t(j.skipped.includes("x.php")&&j.skipped.includes("run.sh"),"yasak uzantılar atlandı");
t((await(await fetch(B+"/")).text()).includes("SURUM1"),"yeni index servis edildi");t((await(await fetch(B+"/sw.js")).text()).includes("pusula-v900"),"sw.js güncel");
t(!fs.existsSync(path.join(dir,"public",".env"))&&!fs.existsSync(path.join(dir,"public","x.php")),"gizli/yasak dosya yazılmadı");
t((await up(zip({"../evil.html":"x","index.html":idx("Z")}))).status===400,"../ yolu reddedildi");t(!fs.existsSync(path.join(dir,"evil.html")),"dışarı yazılmadı");
r=await up(zip({"a.css":"x"}));t(r.status===400&&(await r.json()).error==="no_index","index yoksa reddet");
r=await up(zip({"index.html":"<html>tanitim sayfasi</html>"}));t(r.status===400&&(await r.json()).error==="not_app","uygulama değilse reddet");t((await(await fetch(B+"/")).text()).includes("SURUM1"),"reddedilince eski site duruyor");
r=await up(Buffer.from("bu zip degil"));t(r.status===400&&(await r.json()).error==="zip_bad","bozuk zip reddet");
r=await up(zip({"Pusula-site/index.html":idx("SURUM2"),"Pusula-site/sw.js":'const C="pusula-v901";'},true));j=await r.json();t(r.status===200&&j.ok,"tek üst klasörlü zip + depolu yöntem");t((await(await fetch(B+"/")).text()).includes("SURUM2"),"SURUM2 yayında");
const info=await(await fetch(B+"/api/admin/site_info",{method:"POST",headers:{"x-admin-token":TOK,"content-type":"application/json"},body:"{}"})).json();t(info.ok&&info.sw==="pusula-v901"&&info.backups.length>=2,"site_info");
r=await fetch(B+"/api/admin/site_geri",{method:"POST",headers:{"x-admin-token":TOK,"content-type":"application/json"},body:"{}"});j=await r.json();t(r.status===200&&j.ok,"geri alma");t((await(await fetch(B+"/")).text()).includes("SURUM1"),"geri alınca SURUM1 döndü");
t((await fetch(B+"/site-up",{method:"PUT",body:"x"})).status===401,"anahtarsız PUT 401");
console.log("site güncelleme testleri geçti:",ok);p.kill();try{fs.rmSync(dir,{recursive:true,force:true})}catch(e){}})();
