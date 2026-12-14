const fs=require('node:fs'),assert=require('node:assert/strict');
const {JSDOM}=require(process.env.JSDOM_PATH||'/tmp/navigation128-node/node_modules/jsdom');
const js=fs.readFileSync(__dirname+'/files/navigation128.js','utf8'),css=fs.readFileSync(__dirname+'/files/navigation128.css','utf8');
const wait=w=>new Promise(r=>w.setTimeout(r,60));
async function test(role){
 const keys=['promotions37','overview','control','live','operations19','loadMonitor93','loadControl96','vehicleRegistry76','macVehicles74','customers','customerActivation68','fleets','fleetInvoiceQueue68','wallets','walletTopups73','settlement58','shifts19','points_admin','loyalty25','queue','bookings','maintenance','alerts','settings','future129','accounts19'];
 const dom=new JSDOM('<style>'+css+'</style><main id="shell"><button id="menu-button">قائمة</button><aside id="sidebar"><nav id="navigation"></nav></aside><div id="content"></div><nav id="manager-bottom45"></nav></main>',{url:'https://example.test/#vehicleRegistry76',runScripts:'outside-only',pretendToBeVisual:true});
 const w=dom.window,d=w.document,n=d.querySelector('#navigation');let calls=[],network=0;w.fetch=()=>{network++;throw Error('navigation must not fetch')};
 const originals=keys.map(k=>{const a=d.createElement('a');a.dataset.page=k;a.href='#'+k;a.className='nav-item';a.textContent=k==='vehicleRegistry76'?'المركبات':k;a.addEventListener('click',e=>{e.preventDefault();calls.push(k);w.location.hash=k});if(role==='restricted'&&['accounts19','walletTopups73'].includes(k))a.hidden=true;n.append(a);return a});
 w.eval(js);await wait(w);
 assert.equal(n.querySelectorAll('details.nav128-group').length,7);
 assert.equal(n.querySelectorAll('a[data-page]').length,keys.length);
 for(const a of originals)assert.equal(n.querySelector('a[data-page="'+a.dataset.page+'"]'),a,'retain handlers, hidden state and identity');
 assert.equal(n.querySelector('[data-page=future129]').closest('details').dataset.group,'settings');
 assert.equal(n.querySelector('[data-page=queue]').closest('details').dataset.group,'operations');
 assert.equal(n.querySelector('[data-page=bookings]').closest('details').dataset.group,'operations');
 assert.equal(n.querySelector('[data-page=points_admin]').closest('details').dataset.group,'customers');
 assert.equal(n.querySelector('[data-page=wallets]').closest('details').dataset.group,'finance');
 assert.equal(d.querySelector('#navigation-workspace128').getAttribute('aria-label'),'المركبات');
 d.querySelector('#navigation-workspace128 a[href="#macVehicles74"]').click();await wait(w);assert.deepEqual(calls,['macVehicles74']);assert.equal(w.location.hash,'#macVehicles74');
 const q=n.querySelector('input');q.focus();q.value='المركبات';q.dispatchEvent(new w.Event('input'));await wait(w);assert.equal(d.activeElement,q,'typing must retain focus');assert.equal(n.querySelector('[data-group=customers]').hidden,false);q.value='';q.dispatchEvent(new w.Event('input'));
 w.location.hash='wallets';await wait(w);
 if(role==='restricted'){assert(n.querySelector('[data-page=walletTopups73]').hidden);assert.equal(d.querySelector('#navigation-workspace128'),null,'do not expose a hidden service via workspace tabs')}
 else assert(d.querySelector('#navigation-workspace128 a[href="#walletTopups73"]'));
 const future=d.createElement('a');future.dataset.page='future130';future.href='#future130';future.textContent='جديد';n.append(future);await wait(w);assert.equal(future.closest('details').dataset.group,'settings');
 const count=n.querySelectorAll('a').length;w.dispatchEvent(new w.Event('resize'));await wait(w);assert.equal(n.querySelectorAll('a').length,count,'no duplicate links after refresh/resize');
 originals.find(a=>a.dataset.page==='wallets').style.display='none';await wait(w);assert(!d.querySelector('#navigation-workspace128 a[href="#wallets"]'),'runtime permission changes propagate');
 assert.equal(network,0);dom.window.close();
}
(async()=>{await test('owner');await test('restricted');console.log('PASS: 7 groups, original links/handlers, future services, live role visibility, search, deep links and zero API calls')})().catch(e=>{console.error(e);process.exitCode=1});
