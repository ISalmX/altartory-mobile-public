/* Category controls126: explicit opt-in, authenticated role gates, no direct charger commands. */
(()=>{'use strict';if(window.evPolicy126)return;
const cats={chinese:'الصيني',korean:'الكوري',tesla:'تسلا',european:'الأوروبي'},types=['GBT','CCS1','CCS2','NACS','Type2'];
const reason={limit_soc:'طلب إيقاف: حد البطارية',limit_time:'طلب إيقاف: مدة الجلسة',low_current:'تيار شحن منخفض',current_recovered:'عاد التيار واستقر'};
const E=(t,c='',s)=>{const e=document.createElement(t);e.className=c;if(s!==undefined)e.textContent=String(s??'—');return e};
const put=(p,...xs)=>{xs.forEach(x=>x&&p.append(x));return p},card=t=>put(E('section','p126-card'),t&&E('h3','',t));
const role=()=>typeof user!=='undefined'&&user?user.role:(typeof staffPerson19!=='undefined'&&staffPerson19?staffPerson19.role:'');
const permitted=()=>['owner','manager','attendant'].includes(role());
const date=x=>x?new Date(x).toLocaleString('ar-JO',{timeZone:'Asia/Amman'}):'—';
const number=x=>x==null?'—':Number(x).toLocaleString('en-US',{maximumFractionDigits:1});
const text=(x,f='—')=>x==null?f:String(x);
const B=(label,fn)=>{const b=E('button','',label);b.type='button';b.onclick=()=>Promise.resolve().then(()=>fn(b)).catch(e=>error(b.closest('.p126')||document.querySelector('.p126'),e));return b};
const error=(root,e)=>{if(root)root.append(E('p','p126-error',e?.message||'تعذر تحميل البيانات'))};
let generation=0,timeout=null,seen=new Set(),baseline=false;
function release(){generation++;clearTimeout(timeout);timeout=null;}
document.querySelector('#modal')?.addEventListener('close',release);
function screen(title){release();const root=E('div','p126');root.dir='rtl';dialog(title,root);return root;}
function valid(root,g){return root.isConnected&&g===generation&&permitted();}
function navigation(root){const nav=E('div','p126-tabs');nav.append(B('متابعة الجلسات',monitor),B('سجل القرارات',()=>decisions()));if(role()==='owner')nav.append(B('إعدادات الفئات',settings));if(['owner','manager'].includes(role()))nav.append(B('الأعطال المتكررة',()=>faults()));root.append(nav);}
function launch(){if(!permitted())return;monitor();}
async function monitor(){
 const root=screen('حدود الشحن والتنبيهات'),g=generation;navigation(root);const content=E('div');root.append(content);
 if('Notification'in window)root.append(B('السماح بتنبيهات المتصفح أثناء فتح اللوحة',async()=>{await Notification.requestPermission();}));
 seen=new Set();baseline=false;
 async function load(){
  try{
   const data=await api('/staff/policy126/monitor');if(!valid(root,g))return;content.replaceChildren();
   if(!data.runtime?.healthy)content.append(E('p','p126-error','دورة المتابعة غير حديثة؛ لا تعتمد على ألوان قديمة. أعد التحديث أو راجع السجل.'));
   if(!data.runtime?.dispatcher_ready)content.append(E('p','p126-muted','تنفيذ حدود الفصل ينتظر تفعيل الخدمة وقت فراغ المحطة.'));
   if(!data.items.length)content.append(card('لا توجد جلسات نشطة حاليًا'));
   for(const row of data.items){const t=row.telemetry||{},c=card(row.charger_name+' · فرد '+row.connector_id);c.append(E('p','','جلسة #'+row.id+' · '+(cats[row.category]||'فئة غير مفعلة لهذه الجلسة')));
    c.append(E('p','','المدة '+number(row.elapsed_seconds/60)+' دقيقة · البطارية '+number(t.soc_percent?.value)+'% · التيار '+number(t.current_a?.value)+' A'));
    if(row.low_current)c.append(E('p','p126-error p126-low','تيار الشحن منخفض · '+number(t.current_a?.value)+' أمبير'));
    if(!t.current_a)c.append(E('p','p126-muted','قراءة الأمبير غير متاحة أو أقدم من 30 ثانية'));
    const p=row.policy||{};
    if(p.limits_enabled&&!row.limits_cancelled)c.append(E('p','p126-muted','حد الجلسة المحفوظ: '+(p.mode!=='time'?p.soc_limit+'% ':'')+(p.mode==='either'?'أو ':'')+(p.mode!=='soc'?p.minutes_limit+' دقيقة':'')));
    c.append(B('سجل هذه الجلسة',()=>decisions(row.id)));content.append(c);
   }
   for(const a of data.alerts||[]){const id=String(a.id);if(!seen.has(id)&&baseline){const value=a.details?.current_a?.value,body=a.charger_name+' · فرد '+a.connector_id+' · جلسة #'+a.session_id+' · '+number(value)+' أمبير';if('Notification'in window&&Notification.permission==='granted')new Notification('الترتوري · تيار شحن منخفض',{body,tag:'p126:'+id});else if(typeof toast==='function')toast(body);}seen.add(id);}baseline=true;
  }catch(e){if(valid(root,g))error(content,e);}
  if(valid(root,g))timeout=setTimeout(load,10000);
 }await load();
}
function field(label,type='number',value='',min,max){const box=E('label','p126-field',label),input=E('input');input.type=type;if(type==='checkbox')input.checked=!!value;else input.value=value;if(min!==undefined)input.min=min;if(max!==undefined)input.max=max;input.step='1';box.append(input);return {box,input};}
async function settings(){
 const root=screen('إعدادات الفئات'),g=generation;navigation(root);
 try{const data=await api('/owner/policy126/settings');if(!valid(root,g))return;const config=structuredClone(data.config),form=E('form');form.onsubmit=e=>e.preventDefault();root.append(form);
 form.append(E('p','p126-muted','تغيير الحدود يطبق على الجلسات الجديدة. إطفاء الفئة يلغي أوامرها المعلقة؛ الأمر الذي أُرسل لا يمكن سحبه. لا يُعاد إرسال الأمر تلقائيًا إذا لم يتأكد الرد.'));
 if(!data.dispatcher_ready)form.append(E('p','p126-error','خدمة الفصل غير مفعلة بعد. يمكن ضبط تنبيه الأمبير؛ تفعيل الفصل يحتاج تفعيل الخدمة وقت فراغ المحطة.'));
 const map=card('تأكيد توزيع الموصلات على الفئات');form.append(map);
 for(const type of types){const box=E('label','p126-field',type),select=E('select');for(const [key,label]of [['','غير مصنّف'],...Object.entries(cats)]){const o=E('option','',label);o.value=key;select.append(o);}select.value=config.mapping[type]||'';select.onchange=()=>config.mapping[type]=select.value||null;box.append(select);map.append(box);}
 map.append(E('p','p126-muted','اختَر الكوري والأوروبي حسب التوزيع الفعلي لمحطتك؛ لا نستنتج الفئة من اسم السيارة.'));
 for(const port of data.outlets)map.append(E('div','p126-port',port.charger_name+' · '+port.connector_name+' · '+port.type));
 const inputs=[];
 for(const [key,label]of Object.entries(cats)){const c=card(label),p=config.groups[key];form.append(c);
  for(const [name,title]of [['limits_enabled','تشغيل حدود الفصل'],['low_enabled','تشغيل تنبيه الأمبير']]){const f=field(title,'checkbox',p[name]);f.input.onchange=()=>p[name]=f.input.checked;c.append(f.box);}
  const mode=E('select');for(const [v,t]of [['soc','نسبة البطارية فقط'],['time','مدة الجلسة فقط'],['either','أول حد يتحقق: النسبة أو المدة']]){const o=E('option','',t);o.value=v;mode.append(o);}mode.value=p.mode;mode.onchange=()=>p.mode=mode.value;c.append(put(E('label','p126-field','وضع الفصل'),mode));
  for(const [name,title,min,max]of [['soc_limit','نسبة البطارية %',1,100],['minutes_limit','مدة الجلسة بالدقائق',5,240],['amps_limit','حد الأمبير',1,1000],['low_seconds','استمرار الانخفاض بالثواني',15,900],['startup_seconds','تجاهل بداية الجلسة بالثواني',30,300]]){const f=field(title,'number',p[name],min,max);f.input.oninput=()=>p[name]=Number(f.input.value);inputs.push(f.input);c.append(f.box);}
 }
 const confirmation=field('أؤكد توزيع الفئات وقيم الحدود والتنبيهات','checkbox',false);form.append(confirmation.box);
 form.append(B('حفظ إعدادات الفئات',async b=>{if(inputs.some(i=>!i.reportValidity()))return;b.disabled=true;try{await api('/owner/policy126/settings','PUT',{expected_version:data.version,confirmed:confirmation.input.checked,config});if(valid(root,g)){if(typeof toast==='function')toast('تم الحفظ؛ القيم الجديدة للجلسات الجديدة');await settings();}}finally{b.disabled=false;}}));
 }catch(e){if(valid(root,g))error(root,e);}
}
async function decisions(sessionID=null,offset=0){
 const root=screen('سجل قرارات النظام'),g=generation;navigation(root);const f=field('رقم الجلسة (اختياري)','number',sessionID||'',1);root.append(f.box,B('بحث',()=>decisions(f.input.value?Number(f.input.value):null,0)));
 try{const params=new URLSearchParams({offset:String(offset)});if(sessionID)params.set('session_id',String(sessionID));const data=await api('/staff/policy126/decisions?'+params);if(!valid(root,g))return;root.append(E('p','p126-muted',data.note));
 for(const row of data.items){const c=card(reason[row.kind]||row.kind);c.append(E('p','',row.charger_name+' · فرد '+row.connector_id+' · جلسة #'+row.session_id),E('p','',date(row.at)));const d=row.details||{},t=d.telemetry||{};
 if(d.limits)c.append(E('p','','الإعداد وقت القرار: '+d.limits.soc_limit+'% / '+d.limits.minutes_limit+' دقيقة · مرجع الإعداد '+d.policy_version));
 c.append(E('p','','القراءة: '+number(t.soc_percent?.value)+'% · '+number(t.current_a?.value??d.current_a?.value)+' A · مدة '+number(d.elapsed_seconds==null?null:d.elapsed_seconds/60)+' دقيقة'));
 if(row.command_id)c.append(E('p','','حالة أمر الإيقاف: '+text(row.command_status)+' · '+text(row.command_detail)),E('p','','انتهاء الجلسة الفعلي: '+date(row.stopped_at)+' · سبب الماكينة: '+text(row.stop_reason)));
 root.append(c);}
 root.append(E('h3','','سجل انتهاء الجلسات'));
 for(const row of data.stopped){const c=card('جلسة #'+row.session_id+' · '+row.charger_name+' · فرد '+row.connector_id);c.append(E('p','',row.stop_label+' · '+text(row.stop_reason)),E('p','',date(row.stopped_at)));if(row.recorded_action)c.append(E('p','p126-muted','طلب مسجل: '+row.recorded_action+' · المنفّذ '+row.recorded_actor));root.append(c);}
 if(!data.items.length&&!data.stopped.length)root.append(card('لا توجد سجلات مطابقة'));
 root.append(put(E('div','p126-tabs'),B('السابق',()=>decisions(sessionID,Math.max(0,offset-50))),E('span','',offset/50+1),B('التالي',()=>decisions(sessionID,offset+50))));
 }catch(e){if(valid(root,g))error(root,e);}
}
async function faults(days=7){
 const root=screen('تقرير الأعطال المتكررة'),g=generation;navigation(root);const select=E('select');for(const d of [1,7,14,31]){const o=E('option','',d+' أيام');o.value=String(d);select.append(o);}select.value=String(days);select.onchange=()=>faults(Number(select.value));root.append(select);
 try{const data=await api('/staff/policy126/faults?days='+days);if(!valid(root,g))return;root.append(E('p','p126-muted',data.note));
 for(const row of data.items){const c=card(row.charger_name+' · فرد '+text(row.connector_id));for(const [key,title]of [['fault_episodes','مرات الدخول في عطل'],['rejected_starts','أوامر بدء مرفوضة'],['unconfirmed_starts','أوامر بدء غير مؤكدة'],['short_sessions','جلسات قصيرة للمراجعة']])c.append(E('p','',title+': '+row[key]));if(row.latest_fault)c.append(E('p','p126-muted','آخر عطل '+date(row.latest_fault)));root.append(c);}if(!data.items.length)root.append(card('لا توجد مؤشرات ضمن الفترة'));
 }catch(e){if(valid(root,g))error(root,e);}
}
function inject(){if(!permitted())return;const nav=document.querySelector('#navigation');if(nav&&!nav.querySelector('[data-page="policy126"]')){const a=E('a','nav-item','حدود الشحن والتنبيهات');a.href='#policy126';a.dataset.page='policy126';nav.append(a);}const tabs=document.querySelector('.staff-tabs19');if(tabs&&!tabs.querySelector('[data-policy126]')){const b=B('حدود الشحن والتنبيهات',launch);b.dataset.policy126='';tabs.append(b);}const top=document.querySelector('.top-actions');if(top&&!top.querySelector('[data-policy126]')){const b=B('حدود الشحن والتنبيهات',launch);b.dataset.policy126='';top.append(b);}}
if(typeof pages!=='undefined'&&typeof renderers!=='undefined'){pages.policy126=['حدود الشحن والتنبيهات','⚑','متابعة المحطة','حدود الفئات وسجل القرارات والأعطال'];renderers.policy126=async()=>{const r=E('div','p126');r.append(B('فتح المتابعة والإعدادات',launch));return r;};}
let scheduled=false;new MutationObserver(()=>{if(!scheduled){scheduled=true;requestAnimationFrame(()=>{scheduled=false;inject();});}}).observe(document.body,{childList:true,subtree:true});inject();
window.evPolicy126={launch,settings,monitor,decisions,faults,release};
})();
