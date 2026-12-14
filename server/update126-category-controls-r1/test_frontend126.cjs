const assert=require('node:assert/strict'),fs=require('fs'),{JSDOM}=require(process.env.JSDOM116_MODULE||'/tmp/parity116-node/node_modules/jsdom');
const dom=new JSDOM('<dialog id="modal"><div id="body"></div></dialog><nav id="navigation"></nav><div class="top-actions"></div>',{url:'https://testserver/',runScripts:'outside-only',pretendToBeVisual:true});
const w=dom.window,calls=[];w.structuredClone=structuredClone;w.user={role:'owner'};w.pages={};w.renderers={};w.toast=()=>{};w.dialog=(title,root)=>{w.document.querySelector('#body').replaceChildren(root);w.document.querySelector('#modal').open=true;};
const groups=Object.fromEntries(['chinese','korean','tesla','european'].map(k=>[k,{limits_enabled:false,mode:'either',soc_limit:80,minutes_limit:30,low_enabled:false,amps_limit:30,low_seconds:120,startup_seconds:60}]));
w.api=async(path,method='GET',body)=>{calls.push({path,method,body});if(path==='/owner/policy126/settings')return {version:2,dispatcher_ready:false,config:{groups:structuredClone(groups),mapping:{GBT:'chinese',NACS:'tesla',CCS1:null,CCS2:null,Type2:null}},outlets:[]};if(path.startsWith('/staff/policy126/monitor'))return {items:[{id:1001,charger_name:'Test charger',connector_id:6,category:'tesla',elapsed_seconds:600,low_current:true,telemetry:{current_a:{value:24,at:new Date().toISOString()},soc_percent:{value:72}},policy:{}}],alerts:[],runtime:{healthy:true,dispatcher_ready:false}};if(path.startsWith('/staff/policy126/decisions'))return {items:[{kind:'limit_soc',session_id:1001,charger_name:'Test charger',connector_id:6,details:{},command_id:'test',command_status:'accepted',command_detail:'Accepted'}],stopped:[{session_id:1000,charger_name:'Test charger',connector_id:1,stop_label:'غير محدد',stop_reason:'Other'}],note:'Acceptance is separate from completion'};return {items:[],note:'test'};};
w.eval(fs.readFileSync(__dirname+'/files/static/policy126.js','utf8'));
const settle=()=>new Promise(r=>setTimeout(r,30));
(async()=>{
 await w.evPolicy126.settings();await settle();
 const selects=w.document.querySelectorAll('select');selects[2].value='european';selects[2].dispatchEvent(new w.Event('change'));
 const amp=[...w.document.querySelectorAll('label')].find(x=>x.textContent==='حد الأمبير').querySelector('input');amp.value='25';amp.dispatchEvent(new w.Event('input'));
 const checks=w.document.querySelectorAll('input[type=checkbox]');checks[0].checked=true;checks[0].dispatchEvent(new w.Event('change'));checks[checks.length-1].checked=true;
 [...w.document.querySelectorAll('button')].find(x=>x.textContent==='حفظ إعدادات الفئات').click();await settle();
 const saved=calls.find(x=>x.method==='PUT');assert.equal(saved.body.expected_version,2);assert.equal(saved.body.confirmed,true);assert.equal(saved.body.config.groups.chinese.amps_limit,25);assert.equal(saved.body.config.mapping.CCS2,'european');assert.equal(saved.body.config.mapping.CCS1,null);
 await w.evPolicy126.monitor();await settle();assert(w.document.querySelector('.p126-low').textContent.includes('24'));
 await w.evPolicy126.decisions(1001);await settle();assert(w.document.body.textContent.includes('غير محدد'));assert(w.document.body.textContent.includes('قبول')||w.document.body.textContent.includes('Acceptance'));
 assert(!calls.some(x=>/\/control\/|\/start$|\/stop$/.test(x.path)));
 w.evPolicy126.release();dom.window.close();console.log('PASS: real web forms preserve version, mapping, confirmation and custom amps; red warning and evidence log render without direct commands');process.exit(0);
})().catch(e=>{console.error(e);dom.window.close();process.exitCode=1});
