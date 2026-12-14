/* Presentation only: retain existing authorized anchors, routes and event handlers. */
(()=>{'use strict';
 const nav=document.querySelector('#navigation');if(!nav)return;
 const groups=[
 ['home','الرئيسية',['overview']],
 ['operations','التشغيل والشواحن',['control','live','monitor','operations19','loadMonitor93','loadControl96','equipment','queue','bookings','maintenance','alerts','policy126','policySettings126','policyDecisions126','policyFaults126']],
 ['customers','الزبائن والمركبات',['customers','customerActivation68','profileRequests44','vehicleRegistry76','macVehicles74','fleets','fleetInvoiceQueue68','points_admin','loyalty25']],
 ['finance','المالية والتحصيل',['orders','settlement58','finance','handovers','shifts19','statements','wallets','walletTopups73','tariffs','attempts']],
 ['team','الفريق والصلاحيات',['operators','accounts19','cards']],
 ['marketing','العروض والتواصل',['promotions37','products44','announcements44','customerFeedback68','services116','mobileRequests113','coupons113']],
 ['settings','الإعدادات والسجلات',['settings','audit','archives']]
 ];
 const families=[
 ['مركز التشغيل',['control','live','monitor','operations19']],
 ['الأحمال',['loadMonitor93','loadControl96']],
 ['الصيانة والتنبيهات',['maintenance','alerts','policyFaults126']],
 ['المركبات',['vehicleRegistry76','macVehicles74']],
 ['طلبات الزبائن',['customers','customerActivation68','profileRequests44']],
 ['الشركات والأساطيل',['fleets','fleetInvoiceQueue68']],
 ['النقاط والمكافآت',['points_admin','loyalty25']],
 ['المحافظ',['wallets','walletTopups73']],
 ['التحصيل والشفتات',['settlement58','finance','handovers','shifts19','statements']],
 ['دعم الزبائن',['customerFeedback68','services116','mobileRequests113']]
 ];
 const make=(tag,cls,text)=>{const e=document.createElement(tag);e.className=cls;if(text)e.textContent=text;return e};
 const all=()=>[...nav.querySelectorAll('a[data-page]')];
 const allowed=a=>!a.hidden&&a.getAttribute('aria-hidden')!=='true'&&getComputedStyle(a).display!=='none'&&getComputedStyle(a).visibility!=='hidden';
 const key=a=>a.dataset.page;
 const current=()=>location.hash.slice(1).split('?')[0]||'overview';
 let rebuilding=false,scheduled=false;
 const stateKey='tartory.navigation128.expanded';
 let opened=new Set(['home']);try{const x=JSON.parse(sessionStorage.getItem(stateKey));if(Array.isArray(x))opened=new Set(x)}catch{}
 const remember=()=>{try{sessionStorage.setItem(stateKey,JSON.stringify([...opened]))}catch{}};
 const search=make('input','nav128-search');search.type='search';search.placeholder='ابحث عن قسم أو خدمة';search.setAttribute('aria-label','البحث في أقسام الموقع');
 const searchMatches=()=>{
  const term=search.value.trim().toLocaleLowerCase('ar');
  nav.querySelectorAll('.nav128-search-miss').forEach(a=>a.classList.remove('nav128-search-miss'));
  for(const a of all())if(term&&!a.textContent.toLocaleLowerCase('ar').includes(term))a.classList.add('nav128-search-miss');
  for(const d of nav.querySelectorAll('details.nav128-group')){const links=[...d.querySelectorAll('a[data-page]')];d.hidden=!links.some(a=>allowed(a)&&!a.classList.contains('nav128-search-miss'));d.open=term? !d.hidden : opened.has(d.dataset.group)||links.some(a=>key(a)===current())}
 };
 search.addEventListener('input',searchMatches);
 const observer=new MutationObserver(records=>{if(records.some(r=>r.type==='childList'||r.target.matches('a[data-page]')))schedule()});
 function watch(){observer.observe(nav,{childList:true,subtree:true,attributes:true,attributeFilter:['style','hidden','aria-hidden']})}
 function regroup(){
  if(rebuilding)return;rebuilding=true;observer.disconnect();
  try{
   const anchors=all(),used=new Set(),fragment=document.createDocumentFragment();fragment.append(search);
   for(const [id,title,keys] of groups){
    const items=anchors.filter(a=>keys.includes(key(a)));if(id==='settings')items.push(...anchors.filter(a=>!groups.some(g=>g[2].includes(key(a)))));
    if(!items.length)continue;
    const section=make('details','nav128-group');section.dataset.group=id;
    section.append(make('summary','nav128-heading',title));
    for(const a of items){if(used.has(a))continue;section.append(a);used.add(a)}
    section.addEventListener('toggle',()=>{if(search.value.trim())return;section.open?opened.add(id):opened.delete(id);remember()});fragment.append(section);
   }
   nav.replaceChildren(fragment);nav.dataset.navigation128='1';searchMatches();updateTabs();updateBottom();
  }finally{rebuilding=false;watch()}
 }
 function updateTabs(){
  let host=document.querySelector('#navigation-workspace128');const content=document.querySelector('#content');if(!content)return;
  const family=families.find(f=>f[1].includes(current()));
  const members=family?all().filter(a=>family[1].includes(key(a))&&allowed(a)):[];
  if(members.length<2){host?.remove();return}
  if(!host){host=make('nav','nav128-workspace');host.id='navigation-workspace128';content.before(host)}
  host.setAttribute('aria-label',family[0]);host.replaceChildren(make('strong','nav128-workspace-title',family[0]));
  for(const original of members){const a=make('a','nav128-workspace-link',original.textContent.trim());a.href=original.getAttribute('href');if(key(original)===current())a.setAttribute('aria-current','page');a.addEventListener('click',e=>{if(!e.ctrlKey&&!e.metaKey&&!e.shiftKey&&!e.altKey){e.preventDefault();original.click()}});host.append(a)}
 }
 function updateBottom(){
  const bar=document.querySelector('#manager-bottom45');if(!bar)return;
  // Existing bar visibility/role rules are retained; do not create a bar for another role.
  const anchors=all().filter(allowed), entries=[['الرئيسية',['overview']],['التشغيل',['operations19','control','live']],['الزبائن',['customerActivation68','customers']],['المالية',['settlement58','finance','orders']]];
  const signature=entries.map(e=>anchors.find(a=>e[1].includes(key(a)))?.dataset.page||'').join('|');
  if(bar.dataset.navigation128===signature)return;
  bar.dataset.navigation128=signature;bar.replaceChildren();
  for(const [title,keys] of entries){const original=keys.map(k=>anchors.find(a=>key(a)===k)).find(Boolean);if(!original)continue;const a=make('a','manager-bottom-item45',title);a.href=original.getAttribute('href');a.dataset.page=key(original);a.addEventListener('click',e=>{if(!e.metaKey&&!e.ctrlKey&&!e.shiftKey&&!e.altKey){e.preventDefault();original.click()}});bar.append(a)}
  const more=make('button','manager-bottom-item45','المزيد');more.type='button';more.addEventListener('click',()=>document.querySelector('#menu-button')?.click());bar.append(more);
 }
 function schedule(){if(scheduled)return;scheduled=true;requestAnimationFrame(()=>{scheduled=false;regroup()})}
 window.addEventListener('hashchange',schedule);
 window.addEventListener('resize',schedule);
 regroup();
})();
