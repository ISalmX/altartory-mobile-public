/* Al Tartory frontend bundle r3: after jsQR; source order preserved. */

/* ---- update11.js ---- */
;
/* The scanner reads only; the authenticated server resolves registered outlets.
   Customer authorises one start before scanning. Never retry an uncertain POST. */
async function scanner11(portal) {
  if (!portal.vehicles.length) { toast('أضف سيارتك أولًا'); return; }
  const body=node('div'), select=node('select'), consent=node('input'), status=node('p','muted');
  consent.type='checkbox';
  for(const car of portal.vehicles){const opt=node('option','',car.plate_number+' · '+car.vehicle_type);opt.value=car.id;select.append(opt);}
  const label=node('label');add(label,consent,node('span','',' أوافق على بدء شحن سيارتي عند مسح رمز المنفذ الذي شبكتها فيه، والخصم من رصيدي وفق تعرفة المحطة.'));
  const video=node('video'), canvas=document.createElement('canvas');video.muted=true;video.autoplay=true;video.playsInline=true;video.setAttribute('playsinline','');video.width=280;video.hidden=true;
  let stream=null, timer=null, busy=false, closed=false, authorisedVehicle=null;
  const modal=$('#modal');
  function release(){if(timer)clearTimeout(timer);timer=null;if(stream)stream.getTracks().forEach(t=>t.stop());stream=null;video.srcObject=null;}
  function close(){closed=true;release();modal.removeEventListener('close',close);modal.removeEventListener('cancel',close);}
  async function consume(raw){
    if(closed||busy)return;
    if(!consent.checked){status.textContent='اختر السيارة ووافق على التشغيل أولًا';return;}
    busy=true;release();select.disabled=true;consent.disabled=true;camera.disabled=true;manual.disabled=true;
    status.textContent='قراءة الرمز والتحقق من المنفذ…';
    let sent=false;
    try {
      const outlet=await api('/customer/qr-scan','POST',{code:raw});
      if(closed)return;
      const vehicle=authorisedVehicle||Number(select.value);
      status.textContent='إرسال طلب تشغيل '+(outlet.display_name||outlet.charger_id)+' · المنفذ '+outlet.connector_id;
      sent=true;
      const reply=await api('/customer/qr/'+outlet.token+'/start','POST',{request_id:crypto.randomUUID(),vehicle_id:vehicle,confirmed:true});
      sessionStorage.removeItem('ev-qr-outlet');
      status.textContent='تم تسجيل طلب التشغيل للمنفذ '+reply.connector_id+'. انتظر تأكيد الماكينة؛ قبول الطلب لا يعني أن الشحن بدأ.';
      if(!closed)await refreshCustomer09();
    } catch(e) {
      status.textContent=sent?'تعذر تأكيد نتيجة التشغيل: '+e.message+' . أغلق النافذة وراجع طلبات التشغيل وحالة الماكينة قبل المحاولة مجددًا.':e.message;
      // After sending, stay locked even if transport failed: no accidental duplicate start.
      if(!sent&&!closed){busy=false;select.disabled=false;consent.disabled=false;camera.disabled=false;manual.disabled=false;authorisedVehicle=null;}
    }
  }
  async function frame(){
    if(closed||busy||!stream)return;
    if(video.readyState>=2&&video.videoWidth){
      const scale=Math.min(1,720/video.videoWidth);canvas.width=Math.round(video.videoWidth*scale);canvas.height=Math.round(video.videoHeight*scale);
      const ctx=canvas.getContext('2d',{willReadFrequently:true});ctx.drawImage(video,0,0,canvas.width,canvas.height);
      const pixels=ctx.getImageData(0,0,canvas.width,canvas.height), code=jsQR(pixels.data,pixels.width,pixels.height,{inversionAttempts:'attemptBoth'});
      if(code){await consume(code.data);return;}
    }
    timer=setTimeout(()=>frame().catch(e=>{release();status.textContent='تعذرت قراءة الكاميرا؛ استخدم إدخال الرمز.';}),220);
  }
  const camera=button('فتح الكاميرا ومسح الرمز',async()=>{
    if(!consent.checked){status.textContent='اختر سيارتك ووافق على التشغيل أولًا';return;}
    if(!navigator.mediaDevices?.getUserMedia){status.textContent='الكاميرا غير متاحة هنا؛ افتح الموقع في Safari أو Chrome عبر HTTPS، أو أدخل الرمز.';return;}
    release();authorisedVehicle=Number(select.value);select.disabled=true;consent.disabled=true;camera.disabled=true;
    try{
      const acquired=await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'}},audio:false});
      if(closed){acquired.getTracks().forEach(t=>t.stop());return;}
      stream=acquired;video.srcObject=stream;video.hidden=false;await video.play();status.textContent='وجّه الكاميرا نحو QR الماكينة. يبدأ طلب التشغيل بمجرد قراءة الرمز.';frame().catch(e=>{release();status.textContent='تعذرت القراءة؛ أغلق وأعد المحاولة أو أدخل الرمز.';});
    }catch(e){release();if(!closed){select.disabled=false;consent.disabled=false;camera.disabled=false;authorisedVehicle=null;status.textContent='تعذر فتح الكاميرا. اسمح باستخدامها أو أدخل الرمز يدويًا.';}}
  },'primary');
  const input=node('input');input.type='text';input.placeholder='مثل BYDC2024082011121';input.maxLength=200;
  const manual=button('قراءة الرمز وبدء الشحن',()=>{if(!input.value.trim()){status.textContent='أدخل نص الرمز';return;}consume(input.value.trim());});
  add(body,notice('شبك السيارة، وحدد المبلغ أو الوقت أو الطاقة على الماكينة، ثم اختر طريقة QR. الموقع لا يغيّر اختيار الماكينة؛ يلزم التحقق منه في أول تجربة.'),node('label','','سيارتي'),select,label,camera,video,node('p','','بديل الكاميرا: انسخ نص QR وأدخله هنا'),input,manual,status);
  dialog('مسح QR الماكينة وتشغيل الشحن',body);modal.addEventListener('close',close);modal.addEventListener('cancel',close);
}
const refreshBefore11=refreshCustomer09;
refreshCustomer09=async function(){await refreshBefore11();if(!customerUser)return;const root=$('#customer-portal09'),portal=await api('/customer/portal');root.prepend(button('مسح QR الماكينة وبدء الشحن',()=>scanner11(portal),'primary'));};

;

/* ---- update12.js ---- */
;
async function meterInterval12(){
 const equipment=await api('/api/equipment');
 editForm('فترة إرسال قراءات العداد: 10 ثوانٍ',[
  ['الشاحن','charger','','text',equipment.filter(x=>x.enabled).map(x=>[x.id,x.display_name])],
  ['أؤكد تعديل فترة القراءات بعد انتهاء الشحن','confirmed',false,'checkbox']
 ],async data=>{
  if(!data.confirmed)throw Error('أكد التعديل أولًا');
  const id=crypto.randomUUID();
  await api('/api/control/'+encodeURIComponent(data.charger)+'/meter-interval','POST',{command_id:id,confirmed:true});
  toast('تم تسجيل طلب تعديل فترة القراءات. افتح «نتيجة تعديل القراءات» بعد ثوانٍ.');
 },'يعدّل MeterValueSampleInterval فقط. يرفض النظام التعديل أثناء شحن سيارة، ولا يعيد الأمر تلقائيًا. اقرأ الإعدادات أولًا إذا لم تتوفر قراءة سابقة.');
}
async function meterResult12(){
 const data=await api('/api/control'),r=data.commands.find(x=>x.action==='set_meter_interval');
 if(!r){toast('لا يوجد طلب تعديل بعد');return;}
 const body=node('div');add(body,node('p','','الشاحن: '+r.charger_id),node('p','','حالة الطلب: '+(commandLabels[r.status]||r.status)),node('p','','رد الجهاز: '+(r.detail||'بانتظار الرد')));
 if(r.detail==='RebootRequired')body.append(notice('الجهاز يطلب إعادة تشغيل لتطبيق الإعداد. لا تعِد تشغيله تلقائيًا؛ تحقق من عدم وجود شحن وراجع الإدارة.'));
 body.append(button('قراءة القيمة من الشاحن',async()=>{
   try{await api('/api/control/'+encodeURIComponent(r.charger_id)+'/configuration','POST',{command_id:crypto.randomUUID(),keys:['MeterValueSampleInterval']});
   toast('أُرسل فحص القيمة. افتح «آخر نتيجة قراءة» بعد ثوانٍ وتأكد أنها 10.');}catch(e){toast(e.message);}
 }));dialog('نتيجة تعديل فترة القراءات',body);
}
const controlBefore12=renderers.control;
renderers.control=async()=>{const root=await controlBefore12();root.prepend(add(node('div','section-actions'),button('ضبط القراءات كل 10 ثوانٍ',meterInterval12),button('نتيجة تعديل القراءات',meterResult12)));return root;};

;

/* ---- update13.js ---- */
;
/* Station identity and operational workflows. Text-only rendering for server values. */
const payments13={prepaid:'مخصوم من رصيد مسبق',employee_due:'على ذمة الموظف',active:'شحن جارٍ',review:'بانتظار المراجعة',unconfirmed:'التحصيل غير مثبت'};
const queueLabels13={waiting:'بانتظار الدور',called:'النداء الحالي',admitted:'تم النداء · بانتظار بدء الشحن',paused:'معلّق',started:'بدأ الشحن',cancelled:'ملغي',expired:'انتهى'};
const local13=()=>new Date(Date.now()+3*3600000).toISOString().slice(0,16);
const zoned13=v=>v?v+':00+03:00':null;
function params13(values){const p=new URLSearchParams();Object.entries(values).forEach(([k,v])=>{if(v!==''&&v!=null)p.set(k,v)});return p.toString()}
function safe13(fn){return async()=>{try{await fn()}catch(e){toast(e.message)}}}
async function file13(path,name){const r=await fetch(path,{credentials:'same-origin'});if(!r.ok){let d;try{d=(await r.json()).detail}catch{}throw Error(d||'تعذر تصدير الكشف')}const url=URL.createObjectURL(await r.blob()),a=node('a');a.href=url;a.download=name;a.click();setTimeout(()=>URL.revokeObjectURL(url),1000)}
function printReport13(){document.body.classList.add('report-print13');try{window.print()}finally{document.body.classList.remove('report-print13')}}
function photo13(){const section=node('section','station-photo13'),img=node('img');img.src='/station-photo.jpeg';img.alt='محطة الترتوري لشحن السيارات الكهربائية';img.loading='lazy';section.append(img);return section}
const overviewBefore13=renderers.overview;renderers.overview=async()=>{const root=await overviewBefore13();root.prepend(photo13());return root};
const loginPhoto13=photo13();$('.login-art').append(loginPhoto13);
let orderState13={start:'',end:'',q:'',operator_id:'',customer_id:'',charger_id:'',connector_id:'',status:'',payment:''},orderOffset13=0;
function orderParams13(){return {...orderState13,start:zoned13(orderState13.start),end:zoned13(orderState13.end)}}
async function orders13(){
 const root=node('div'),form=node('form','filter-grid13');
 const fields=[['من تاريخ وساعة · عمّان','start',orderState13.start,'datetime-local'],['إلى تاريخ وساعة · غير مشمولة','end',orderState13.end,'datetime-local'],['بحث بالاسم أو البطاقة أو السيارة أو الجلسة','q',orderState13.q],['رقم المشغل','operator_id',orderState13.operator_id,'number'],['رقم حساب الزبون','customer_id',orderState13.customer_id,'number'],['رقم الشاحن','charger_id',orderState13.charger_id],['الفرد','connector_id',orderState13.connector_id,'number'],['حالة الجلسة','status',orderState13.status,'text',[['','الكل'],['active','يشحن'],['completed','مكتملة'],['needs_review','تحتاج مراجعة']]],['حالة الدفع','payment',orderState13.payment,'text',[['','الكل'],...Object.entries(payments13)]]];
 fields.forEach(f=>form.append(field(...f)));const submit=node('button','primary','عرض الكشف');submit.type='submit';form.append(submit);form.onsubmit=e=>{e.preventDefault();orderState13=Object.fromEntries(new FormData(form));orderOffset13=0;load()};root.append(form);
 const r=await api('/api/orders13?'+params13({...orderParams13(),offset:orderOffset13})),s=r.summary;
 root.append(notice('الفترة حسب بداية الجلسة بتوقيت عمّان. خصم رصيد الموظف يسجّل مديونية؛ التسليم النقدي ظاهر بكشف الموظف.'));
 root.append(add(node('div','metrics'),metric('الجلسات',s.total,'','كل نتائج الفلتر'),metric('الطاقة',fmt(s.energy_kwh,3),'kWh','كل نتائج الفلتر'),metric('مبلغ معتمد',fmt(s.approved_jod,3),'JOD','ليس مجموع النقد المستلم'),metric('بدون مبلغ معتمد',s.unpriced_or_review,'جلسة','جارٍ أو بدون تسعير أو للمراجعة')));
 root.append(add(node('div','section-actions'),button('تصدير Excel',safe13(()=>file13('/api/orders13?'+params13({...orderParams13(),export:true}),'charging-orders.xlsx'))),button('طباعة الصفحة',()=>printReport13())));
 root.append(table([['الجلسة','id'],['الزبون',r=>r.customer_name||'—'],['السيارة','vehicle_plate'],['المشغل','operator_name'],['البطاقة / معرف التشغيل','id_tag'],['الشاحن','charger_name'],['الفرد','connector_id'],['البداية',r=>dt(r.started_at)],['النهاية',r=>dt(r.stopped_at)],['الدقائق',r=>fmt(r.duration_minutes,1)],['kWh',r=>fmt(r.energy_kwh,3)],['معتمد JOD',r=>fmt(r.approved_amount,3)],['جودة الفاتورة',r=>r.reviewed_amount!=null?'اعتماد إداري':labels[r.quality]||r.quality||'غير مسعّر'],['خصم المحفظة',r=>fmt(r.wallet_debit,3)],['الدفع',r=>payments13[r.payment_status]],['حالة الجلسة',r=>pill(r.status)],['سبب التوقف','stop_reason'],['التفاصيل',r=>button('فاتورة',()=>invoice(r.id))]],r.items));
 root.append(add(node('div','section-actions'),button('السابق',()=>{orderOffset13=Math.max(0,orderOffset13-50);load()}),node('span','',`${orderOffset13+1}–${orderOffset13+r.items.length} / ${s.total}`),button('التالي',()=>{if(orderOffset13+50<Number(s.total)){orderOffset13+=50;load()}})));return root;
}
renderers.orders=orders13;
let archiveState13={kind:'card',archived:'false',q:'',offset:0};
async function archives13(){const root=node('div'),f=node('form','filter-grid13');add(f,field('النوع','kind',archiveState13.kind,'text',[['card','البطاقات'],['operator','المشغلون'],['customer','حسابات الزبائن']]),field('القائمة','archived',archiveState13.archived,'text',[['false','السجلات الحالية'],['true','الأرشيف']]),field('بحث','q',archiveState13.q));const b=node('button','primary','عرض');b.type='submit';f.append(b);f.onsubmit=e=>{e.preventDefault();archiveState13={...Object.fromEntries(new FormData(f)),offset:0};load()};root.append(f);root.append(notice('الأرشفة تمنع التشغيل الجديد وتحفظ الرصيد والسجل المالي. استرجاع حساب غير معتمد لا يمنحه الموافقة تلقائيًا. الجلسة الجارية تستمر ويمكن للإدارة إيقافها.'));
 const rows=await api('/api/archive/'+archiveState13.kind+'?'+params13(archiveState13));root.append(table([['الرقم','id'],['الاسم','name'],['التفاصيل','detail'],['وقت الأرشفة',r=>dt(r.archived_at)],['الإجراء',r=>button(r.archived_at?'استرجاع':'أرشفة',safe13(async()=>{const archived=!r.archived_at;if(!confirm((archived?'أرشفة ':'استرجاع ')+r.name+'؟'))return;await api('/api/archive/'+archiveState13.kind+'/'+encodeURIComponent(r.id),'PUT',{archived});load()}))]],rows));root.append(add(node('div','section-actions'),button('السابق',()=>{archiveState13.offset=Math.max(0,archiveState13.offset-100);load()}),button('التالي',()=>{if(rows.length===100){archiveState13.offset+=100;load()}})));return root}
let statementState13={operator_id:'',start:local13().slice(0,10)+'T07:00',end:local13()};
async function statement13(){const root=node('div'),operators=await api('/api/handovers'),f=node('form','filter-grid13');add(f,field('الموظف','operator_id',statementState13.operator_id,'text',[['','اختر الموظف'],...operators.operators.map(o=>[o.id,o.name+' · '+o.shift_label])]),field('من · عمّان','start',statementState13.start,'datetime-local'),field('إلى · غير مشمولة','end',statementState13.end,'datetime-local'));const b=node('button','primary','استخراج الكشف');b.type='submit';f.append(b);f.onsubmit=e=>{e.preventDefault();statementState13=Object.fromEntries(new FormData(f));load()};root.append(f);if(!statementState13.operator_id)return root;
 const path='/api/statements/'+statementState13.operator_id+'?'+params13({start:zoned13(statementState13.start),end:zoned13(statementState13.end)}),r=await api(path);
 root.append(notice(r.note));root.append(add(node('div','metrics'),metric('مطلوب أول الفترة',fmt(r.opening_jod,3),'JOD','رصيد المديونية السابق'),metric('شحن السيارات',fmt(r.charging_jod,3),'JOD','المسجل على محفظة الموظف'),metric('شحن أرصدة الزبائن',fmt(r.topups_jod,3),'JOD','النقد المقبوض من الزبائن'),metric('مجموع الشحنات',fmt(r.charges_jod,3),'JOD','شحن سيارات + شحن أرصدة'),metric('سلّم فعليًا',fmt(r.handed_jod,3),'JOD','حسب وقت استلام النقد'),metric('مطلوب آخر الفترة',fmt(r.closing_jod,3),'JOD','أول الفترة + الشحنات − التسليم')));
 root.append(add(node('div','section-actions'),button('تصدير Excel',safe13(()=>file13(path+'&export=true','operator-statement.xlsx'))),button('طباعة',()=>printReport13()),button('تسجيل تسليم',()=>datedPayment13(r.operator.id,r.operator.name))));
 const p=panel('تفاصيل الخصومات','وقت القيد قد يختلف عن وقت بدء الشحن');p.append(table([['الجلسة','session_id'],['وقت القيد',r=>dt(r.created_at)],['بداية الشحن',r=>dt(r.started_at)],['النهاية',r=>dt(r.stopped_at)],['kWh',r=>fmt(r.energy_kwh,3)],['JOD',r=>fmt(r.amount_jod,3)]],r.charges));root.append(p);
 const top=panel('تفاصيل شحن أرصدة الزبائن','النقد الذي استلمه الموظف لشحن المحافظ خلال الفترة المحددة.');top.append(table([['الوقت',r=>dt(r.created_at)],['الزبون','customer_name'],['الهاتف','customer_phone'],['النقد المقبوض JOD',r=>fmt(r.amount_jod,3)],['الكاش باك JOD',r=>fmt(r.cashback_jod,3)],['المرجع','reference']],r.topups));root.append(top);
 const h=panel('إيصالات التسليم','وقت الاستلام محفوظ منفصلًا عن وقت إدخاله');h.append(table([['استلام النقد',r=>dt(r.effective_at)],['وقت التسجيل',r=>dt(r.created_at)],['JOD',r=>fmt(r.amount_jod,3)],['المرجع','reference'],['سجله','actor']],r.handovers));root.append(h);
 const w=panel('أرصدة المحافظ الآن','ليست المديونية ولا الرصيد التاريخي عند نهاية الفترة');w.append(table([['المحفظة','id'],['الرصيد الحالي JOD',r=>fmt(r.balance_jod,3)]],r.wallets_now));root.append(w);
 if(r.unsettled.length){const p=panel('جلسات لا يوجد لها خصم محفظة','لم تُضف إلى المديونية تلقائيًا؛ راجع الفواتير، ومنها الجلسات القديمة أو الجارية أو التي تحتاج مراجعة.');p.append(table([['الجلسة','id'],['الحالة','status'],['جودة الفاتورة','quality'],['فاتورة',r=>button('فتح',()=>invoice(r.id))]],r.unsettled));root.append(p)}return root;
}
function datedPayment13(id,name){const request_id=crypto.randomUUID();editForm('تسجيل تسليم · '+name,[['المبلغ المستلم JOD','amount_jod','','number'],['مرجع الإيصال','reference',''],['وقت استلام النقد فعليًا · عمّان','effective_at',local13(),'datetime-local']],d=>api('/api/handovers/'+id,'POST',{...d,effective_at:zoned13(d.effective_at),request_id}),'سجّل المبلغ المستلم فعليًا. يحفظ النظام وقت الإدخال أيضًا. لا يتغير رصيد البطاقة.');const amount=$('#modal [name=amount_jod]');amount.step='0.001';amount.min='0.001'}
let attemptsState13={q:'',start:'',end:'',offset:0};
async function attempts13(){const root=node('div'),f=node('form','filter-grid13');add(f,field('البطاقة أو الشاحن','q',attemptsState13.q),field('من · عمّان','start',attemptsState13.start,'datetime-local'),field('إلى · غير مشمولة','end',attemptsState13.end,'datetime-local'));const b=node('button','primary','بحث');b.type='submit';f.append(b);f.onsubmit=e=>{e.preventDefault();attemptsState13={...Object.fromEntries(new FormData(f)),offset:0};load()};root.append(f);root.append(notice('الرفض المسجل كما وصل للنظام. المحاولات القديمة التي لم تُحفظ لا يمكن استرجاعها من هذا السجل.'));
 const rows=await api('/api/access-attempts?'+params13({...attemptsState13,start:zoned13(attemptsState13.start),end:zoned13(attemptsState13.end)}));root.append(table([['الوقت',r=>dt(r.received_at)],['الشاحن','charger_id'],['الفرد','connector_id'],['البطاقة / المعرف','id_tag'],['نوع الطلب','action'],['السبب','reason']],rows));root.append(add(node('div','section-actions'),button('السابق',()=>{attemptsState13.offset=Math.max(0,attemptsState13.offset-100);load()}),button('التالي',()=>{if(rows.length===100){attemptsState13.offset+=100;load()}})));return root}
let queueHistory13=false;
async function queue13(){const [rows,outlets,people,cards]=await Promise.all([api('/api/queue?history='+queueHistory13),api('/api/connector-details'),api('/api/customers?status=approved&limit=100'),api('/api/cards')]),root=node('div'),valid=outlets.filter(x=>x.connector_id>0&&x.type),types=[...new Set(['GBT','CCS1','CCS2','NACS',...valid.map(x=>x.type)])];root.append(notice('الأسبقية حسب نوع الشاحن: VIP أولًا ثم الأقدم. استدعِ الدور حسب النوع فقط؛ لا تختَر فردًا بعينه. يمكن بدء الشحن على أي فرد مناسب متاح.'));
 root.append(add(node('div','section-actions'),button('إضافة زبون للدور',()=>{const request_id=crypto.randomUUID();editForm('إضافة زبون معتمد',[['الزبون','customer_id','','text',people.items.map(x=>[x.id,x.full_name])],['نوع المنفذ','connector_type',types[0],'text',types.map(x=>[x,connectorLabel17(x)])]],d=>api('/api/queue','POST',{...d,customer_id:Number(d.customer_id),request_id}))}),button('إضافة حضور ببطاقة',()=>{const request_id=crypto.randomUUID();editForm('إضافة شخص حاضر',[['اسم الشخص / السيارة','display_name',''],['بطاقة التشغيل','id_tag','','text',cards.filter(x=>x.active).map(x=>[x.id_tag,x.label+' · '+x.id_tag])],['نوع المنفذ','connector_type',types[0],'text',types.map(x=>[x,connectorLabel17(x)])]],d=>api('/api/queue','POST',{...d,request_id}),'دور واحد لكل بطاقة؛ استخدم بطاقة الشخص أو بطاقة الموظف التي ستبدأ جلسته.')}),...types.map(t=>button('الدور التالي · '+connectorLabel17(t),async()=>{await api('/api/queue/call-next','POST',{connector_type:t});load();},'primary')) ,button(queueHistory13?'عرض المنتظرين':'السجل السابق',()=>{queueHistory13=!queueHistory13;load()})));
 rows.sort((a,b)=>a.id-b.id);root.append(table([['الدور',r=>r.ticket_number??r.id],['الشخص','display_name'],['النوع',r=>connectorLabel17(r.connector_type)],['الحالة',r=>pill(queueLabels13[r.state],r.state==='called'?'good':'')],['حجز الساعة',r=>dt(r.created_at)],['الجلسة','session_id'],['إجراء',r=>['waiting','called','admitted','paused'].includes(r.state)?button('إلغاء',safe13(async()=>{if(confirm('إلغاء الدور #'+r.id+'؟')){await api('/api/queue/'+r.id+'/cancel','POST',{});load()}})):'—']],rows));return root}
for(const [key,info,renderer] of [['archives',['الأرشفة والاسترجاع','▣','السجلات المحفوظة','البطاقات والمشغلون وحسابات الزبائن.'],archives13],['statements',['كشف الموظف حسب الفترة','▥','الجرد والتسليم','اختر بداية ونهاية الكشف بتوقيت عمّان.'],statement13],['attempts',['محاولات التشغيل المرفوضة','◇','متابعة الدخول','محاولات التفويض والبدء المرفوضة.'],attempts13],['queue',['حجز الدور','◷','انتظار منظم','الأسبق بالحجز لكل نوع منفذ.'],queue13]]){pages[key]=info;renderers[key]=renderer;const a=link('',key,'nav-item');a.dataset.page=key;add(a,node('span','nav-icon',info[1]),node('span','',info[0]));a.addEventListener('click',()=>{$('#sidebar').classList.remove('open');$('#menu-button').setAttribute('aria-expanded','false')});$('#navigation').append(a)}
for(const key of ['cards','operators','customers']){const before=renderers[key];renderers[key]=async()=>{const r=await before();r.prepend(button('الأرشفة والاسترجاع',()=>{archiveState13.kind={cards:'card',operators:'operator',customers:'customer'}[key];location.hash='archives'}));return r}}
const handoversBefore13=renderers.handovers;renderers.handovers=async()=>{const r=await handoversBefore13();r.prepend(link('استخراج كشف حسب التاريخ والساعة وتسجيل تسليم سابق ←','statements','secondary'));return r};
const refreshBefore13=refreshCustomer09;
refreshCustomer09=async function(){await refreshBefore13();if(!customerUser)return;const root=$('#customer-portal09');if(!$('#customer-photo13')){const img=photo13();img.id='customer-photo13';$('.customer-main').prepend(img)}const q=await api('/customer/queue'),p=panel('دوري في المحطة','الحجز حسب نوع الشاحن؛ توجه لأي فرد متاح من النوع نفسه عند الاستدعاء.');if(!q.items.length){p.append(button('حجز دور',()=>{const request_id=crypto.randomUUID();editForm('حجز دور للشحن',[['نوع منفذ سيارتك','connector_type',q.types[0],'text',q.types.map(t=>[t,connectorLabel17(t)+(q.available_types?.includes(t)?'':' · لم يُسجّل منفذ بعد')])]],async d=>{await api('/customer/queue','POST',{...d,request_id});await refreshCustomer09()},'أول من يحجز يُستدعى أولًا لنفس نوع المنفذ. النوع غير المجهز يحتاج تسجيل منافذه من الإدارة. تابع دورك هنا. لا يبدأ الشحن بمجرد الحجز.')}))}else{for(const r of q.items){add(p,node('h3','',r.state==='called'?'حان دورك · توجه لأي شاحن متاح من نوع '+connectorLabel17(r.connector_type):r.state==='admitted'?'تم استدعاؤك · ابدأ على أي شاحن متاح من نوع '+connectorLabel17(r.connector_type):r.state==='paused'?'دورك معلّق #'+(r.ticket_number??r.id)+' · راجع الموظف لإعادته':r.state==='admitted'?'تم استدعاؤك · ابدأ على أي شاحن متاح من نوع '+connectorLabel17(r.connector_type):'دورك #'+(r.ticket_number??r.id)+' · أمامك '+r.ahead+' منتظر'),node('p','','نوع الشاحن: '+connectorLabel17(r.connector_type)),button('إلغاء دوري',safe13(async()=>{if(confirm('إلغاء دورك؟')){await api('/customer/queue/'+r.id+'/cancel','POST',{});await refreshCustomer09()}})))}}root.prepend(p)};

;

/* ---- update16.js ---- */
;
/* Daily counters are display totals; reset never changes money or charge history. */
const cardsBefore16=renderers.cards;
renderers.cards=async()=>{
 const root=await cardsBefore16(),r=await api('/api/card-counters');
 const p=panel('عداد استخدام الكروت','منذ آخر تصفير يدوي أو تاريخ تسجيل الكرت؛ لا يتغير عند منتصف الليل. المبلغ المعتمد ليس إثبات تحصيل نقدي. المبلغ المعتمد ليس إثبات تحصيل نقدي.');
 p.append(table([
  ['الكرت','label'],['المعرّف','id_tag'],['منذ',x=>dt(x.since)],
  ['شحنات مكتملة','sessions'],['الطاقة kWh',x=>fmt(x.energy_kwh,3)],
  ['المبلغ المعتمد JOD',x=>fmt(x.amount_jod,3)],
  ['متابعة',x=>`${x.active_count} جارية · ${x.review_count} للمراجعة · ${x.unpriced} غير مسعّرة`],
  ['العدّاد',x=>add(node('div','form-actions'),button('تصفير العدّاد يدويًا',safe13(async()=>{
    if(!confirm(`تصفير عدّاد الكرت «${x.label}»؟\nالطاقة: ${fmt(x.energy_kwh,3)} kWh\nالمبلغ المعتمد: ${fmt(x.amount_jod,3)} JOD\nتبقى الأرصدة والمديونية وسجل الشحنات محفوظة.`))return;
    const request_id=crypto.randomUUID();
    await api('/api/cards/'+encodeURIComponent(x.id_tag)+'/reset-daily','POST',{request_id});
    toast('تم تصفير العدّاد اليومي');await load();
  })),button('سجل التصفير',safe13(async()=>{
    const history=await api('/api/cards/'+encodeURIComponent(x.id_tag)+'/counter-history');
    const body=node('div');body.append(table([
     ['الوقت',a=>dt(a.reset_at)],['المسؤول','actor'],['شحنات قبل التصفير',a=>a.before_stats.sessions],
     ['الطاقة قبل التصفير',a=>fmt(a.before_stats.energy_kwh,3)],
     ['المبلغ قبل التصفير',a=>fmt(a.before_stats.amount_jod,3)]
    ],history));dialog('سجل تصفير الكرت · '+x.label,body);
  }))) ]
 ],r.items));root.prepend(p);return root;
};

;

/* ---- install15.js ---- */
;
(() => {
  'use strict';
  let deferredPrompt = null;
  const installed = () => window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
  const bar = document.createElement('section');
  bar.className = 'install15-bar';
  bar.setAttribute('aria-label', 'تثبيت تطبيق الترتوري');
  const text = document.createElement('span');
  text.textContent = 'الترتوري للشحن · تطبيق الزبون والإدارة';
  const button = document.createElement('button');
  button.type = 'button';
  button.textContent = 'تثبيت التطبيق';
  bar.append(text, button);
  bar.hidden = installed();
  document.body.prepend(bar);

  const dialog = document.createElement('dialog');
  dialog.className = 'install15-dialog';
  dialog.setAttribute('aria-labelledby', 'install15-title');
  const title = document.createElement('h2');
  title.id = 'install15-title';
  title.textContent = 'تثبيت تطبيق الترتوري';
  const explanation = document.createElement('p');
  explanation.textContent = 'التطبيق يستخدم نفس حسابك بالموقع. يلزم اتصال بالإنترنت لمتابعة الرصيد والتحكم بالشحن.';
  const steps = document.createElement('ol');
  const ios = /iPad|iPhone|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  const instructions = ios
    ? ['افتح manage.altartoryev.com في Safari.', 'اضغط مشاركة، ثم «إضافة إلى الشاشة الرئيسية».', 'إذا ظهر «فتح كتطبيق ويب»، فعّله، ثم اضغط إضافة.']
    : ['افتح manage.altartoryev.com في Chrome أو Edge.', 'افتح قائمة المتصفح واختر «تثبيت التطبيق» أو «إضافة إلى الشاشة الرئيسية».', 'أكد التثبيت وافتح أيقونة الترتوري.'];
  for (const instruction of instructions) {
    const item = document.createElement('li');
    item.textContent = instruction;
    steps.append(item);
  }
  const close = document.createElement('button');
  close.type = 'button';
  close.textContent = 'تمام';
  close.addEventListener('click', () => dialog.close());
  dialog.append(title, explanation, steps, close);
  document.body.append(dialog);

  window.addEventListener('beforeinstallprompt', event => {
    event.preventDefault();
    deferredPrompt = event;
    bar.hidden = installed();
  });
  window.addEventListener('appinstalled', () => { deferredPrompt = null; bar.hidden = true; });
  button.addEventListener('click', async () => {
    if (!deferredPrompt) { dialog.showModal(); return; }
    const prompt = deferredPrompt;
    deferredPrompt = null;
    button.disabled = true;
    try { await prompt.prompt(); await prompt.userChoice; }
    catch { dialog.showModal(); }
    finally { button.disabled = false; }
  });
  if ('serviceWorker' in navigator && window.isSecureContext) {
    navigator.serviceWorker.register('/sw.js', {scope: '/', updateViaCache: 'none'})
      .catch(() => { /* Site and manual installation remain available. */ });
  }
})();

;

/* ---- update19.js ---- */
;
/* All role and session boundaries are enforced by staff19.py, not these controls. */
const roleLabels19={owner:'صاحب المحطة',manager:'مدير',accountant:'محاسب',attendant:'مراقب ساحة',customer:'زبون',customer_vip:'زبون VIP'};
let staffPerson19=null,staffTab19='dashboard',staffBusy19=false,staffFilters19={q:'',start:'',end:'',offset:0};
const enterCustomerBefore19=enterCustomer;
enterCustomer=async function(){
 const person=await api('/customer/me');
 if(person.role==='manager'){staffPerson19=null;await enter();return;}
 if(['attendant','accountant'].includes(person.role)){
  customerUser=person;staffPerson19=person;user=null;ticket++;
  $('#login').hidden=true;$('#shell').hidden=true;$('#customer-shell').hidden=false;
  $('#customer-shell').classList.add('staff-shell19');
  $('.customer-main').replaceChildren();
  const hero=node('section','staff-hero19');add(hero,node('span','eyebrow',roleLabels19[person.role]),node('h1','',person.full_name),node('p','','مساحتك للعمل. كل التفاصيل التي تحتاجها، بوضوح.'));
  const nav=node('nav','staff-tabs19');
  const tabs=[['dashboard',person.role==='accountant'?'المطلوب من الموظفين':'شحناتي الآن'],['orders','سجل الشحنات'],['shifts','الشفتات والتسليمات']];if(person.role==='attendant')tabs.push(['wallets','شحن أرصدة الزبائن']);
  for(const [id,title] of tabs)nav.append(button(title,()=>{staffTab19=id;renderStaff19()},'tab19'));
  const content=node('div');content.id='staff-content19';add($('.customer-main'),hero,nav,content);
  await renderStaff19();return;
 }
 staffPerson19=null;$('#customer-shell').classList.remove('staff-shell19');
 // Restore the customer layout if this page previously displayed an employee.
 if(!$('#customer-details')){location.reload();return;}
 await enterCustomerBefore19();
};

async function renderStaff19(){
 if(!staffPerson19||staffBusy19||document.hidden||$('#modal').open)return;
 staffBusy19=true;
 try{
  let root;
  if(staffTab19==='orders')root=await staffOrders19();
  else if(staffTab19==='shifts')root=await shifts19(false);
  else if(staffTab19==='queue')root=await queuePage22();
  else if(staffTab19==='wallets')root=await staffWallets36();
  else root=await dashboard19(false);
  if($('#staff-content19'))$('#staff-content19').replaceChildren(root);
  $('.staff-tabs19')?.querySelectorAll('button').forEach((b,i)=>b.classList.toggle('selected',['dashboard','orders','shifts',staffPerson19?.role==='attendant'?'wallets':'queue'][i]===staffTab19));
 }catch(e){toast(e.message)}finally{staffBusy19=false;}
}

function debtTable19(rows){return table([
 ['الموظف','name'],['الشحن المسجل JOD',r=>fmt(r.charged_jod,3)],['شحن أرصدة زبائن JOD',r=>fmt(r.topped_up_jod,3)],['المسلّم JOD',r=>fmt(r.paid_jod,3)],['المتبقي JOD',r=>node('strong','debt19',fmt(r.due_jod,3))]
],rows);}

async function dashboard19(admin=false){
 const r=await api('/staff/dashboard'),root=node('div');
 if(r.role==='accountant'){
  const p=panel('المطلوب من الموظفين','قراءة فقط · الشحن المسجل مقابل النقد المستلم. الجلسات غير المسعّرة ليست صفرًا.');p.append(debtTable19(r.balances));root.append(p);return root;
 }
 const totals=add(node('div','metrics premium-metrics19'),metric('سيارات تتابعها',r.active.length,'سيارة','الجلسات الجارية'),metric('منافذ متاحة',r.outlets.filter(x=>x.online&&x.status==='Available'&&x.error_code==='NoError').length,'منفذ','بدون كشف شحنات الآخرين'),metric('المطلوب تسليمه',fmt(r.balances.reduce((sum,x)=>sum+Number(x.due_jod),0),3),'JOD','لا يشمل المبالغ الجارية غير النهائية'));
 root.append(totals);
 const grid=node('div','charge-grid19');
 for(const session of r.active){
  const bill=session.billing,card=node('article','charge-card19');card.dataset.liveSession19=String(session.id);
  const amountValue=node('strong','',bill.amount_jod==null?'—':fmt(bill.amount_jod,3));amountValue.dataset.liveAmount19='';
  const priceNote=node('p','',bill.amount_jod==null?'بانتظار التسعير والقراءات':bill.quality==='estimated'?'مبلغ جارٍ تقديري · غير نهائي':'مبلغ جارٍ · غير نهائي');priceNote.dataset.liveNote19='';
  const energyValue=node('span','',fmt(session.delivered_kwh,3)+' kWh');energyValue.dataset.liveEnergy19='';
  const reading=node('small',session.amount_stale?'reading-stale19':'reading-fresh19',(session.amount_stale?'قراءة قديمة — لا تعتمد المبلغ الحالي':'آخر قراءة')+' · '+dt(bill.through));reading.dataset.liveReading19='';
  add(card,add(node('div','charge-top19'),pill('active'),node('span','mono','#'+session.id)),node('h2','',session.charger_name),node('p','muted','الفرد '+session.connector_id),node('p','muted',session.responsible_operator_name?'الموظف: '+session.responsible_operator_name:''),
   add(node('div','charge-amount19'),amountValue,node('span','','JOD')),priceNote,
   add(node('div','charge-data19'),energyValue,node('span','',session.telemetry.soc_percent?fmt(session.telemetry.soc_percent.value,0)+'%':'نسبة البطارية غير متاحة')),reading,
   button('إيقاف شحنتي',safe13(async()=>{if(!confirm('إرسال طلب إيقاف الشحنة #'+session.id+'؟'))return;const reply=await api('/staff/orders/'+session.id+'/stop','POST',{request_id:crypto.randomUUID()});toast(reply.message);if(!admin)renderStaff19();else load();}),'danger19'));

  if(window.sessionHeat97)card.append(window.sessionHeat97(session));
  if(admin&&session.responsible_operator)card.append(button('تحويل المسؤولية',()=>transferDialog19(session)));
  grid.append(card);
 }
 if(!r.active.length)grid.append(empty('جاهز للسيارة القادمة','ستظهر شحناتك ومبالغها هنا بعد تأكيد بدء الشحن من الماكينة.'));
 root.append(grid);
 const outlets=panel('حالة المنافذ','المنفذ المشغول ظاهر كحالة فقط؛ تفاصيل شحنات الآخرين غير معروضة. تحديث كل 10 ثوانٍ.');
 outlets.append(table([['الشاحن','charger_name'],['الفرد','connector_id'],['الصنف',x=>connectorLabel17(x.type)],['الاتصال',x=>pill(x.online?'متصل':x.enabled===false?'غير مفعّل':'غير متصل',x.online?'good':'warn')],['الحالة',x=>pill(x.status)],['التشغيل',x=>r.role==='attendant'&&x.online&&!x.blocked&&!x.occupied&&x.error_code==='NoError'&&['Available','Preparing'].includes(x.status)?button('شبك سيارة',()=>startDialog19(x,r.cards),'primary'):'—']],r.outlets));root.append(outlets);
 if(r.balances.length){const due=panel('حساب الشفت','المطلوب مبني على الشحنات المسعّرة والمسجلة، وليس أرقام الشاشة الجارية.');due.append(debtTable19(r.balances));root.append(due);}
 root.append(node('p','muted','آخر تحديث: '+dt(r.server_time)));return root;
}

function startDialog19(outlet,cards){
 const request_id=crypto.randomUUID();editForm('تشغيل · '+outlet.charger_name+' · فرد '+outlet.connector_id,[['كرتي','id_tag','','text',cards.filter(x=>x.active).map(x=>[x.id_tag,x.label+' · '+x.id_tag])]],async d=>{
  const reply=await api('/staff/start','POST',{...d,charger_id:outlet.charger_id,connector_id:outlet.connector_id,request_id});toast(reply.message);renderStaff19();
 },'شبك السيارة أولًا. يبدأ التشغيل بعد تأكيد الشاحن، وليس بمجرد قبول الطلب.');
}

async function staffOrders19(){
 const root=node('div'),form=node('form','filter-grid13');
 add(form,field('اسم / كرت / شحنة / لوحة','q',staffFilters19.q),field('من · عمّان','start',staffFilters19.start,'datetime-local'),field('إلى · غير مشمولة','end',staffFilters19.end,'datetime-local'));
 const submit=node('button','primary','بحث');submit.type='submit';form.append(submit);
 form.onsubmit=e=>{e.preventDefault();staffFilters19={...Object.fromEntries(new FormData(form)),offset:0};renderStaff19();};
 root.append(form);
 const params=params13({...staffFilters19,start:zoned13(staffFilters19.start),end:zoned13(staffFilters19.end)}),r=await api('/staff/orders?'+params);
 root.append(table([['الشحنة','id'],['الموظف','operator_name'],['الكرت','id_tag'],['الشاحن','charger_name'],['الفرد','connector_id'],['البداية',x=>dt(x.started_at)],['الطاقة',x=>fmt(x.energy_kwh,3)],['المبلغ المعتمد',x=>fmt(x.approved_amount,3)],['الحالة',x=>pill(x.status)],['التفاصيل',x=>button('عرض',()=>details19(x.id))]],r.items));
 root.append(add(node('div','section-actions'),button('السابق',()=>{staffFilters19.offset=Math.max(0,staffFilters19.offset-50);renderStaff19();}),button('التالي',()=>{if(r.items.length===50){staffFilters19.offset+=50;renderStaff19();}})));
 return root;
}

async function details19(id){
 const r=await api('/staff/orders/'+id),body=node('div');
 add(body,node('h3','','شحنة #'+id),table([['الشاحن','charger_id'],['الفرد','connector_id'],['الموظف','operator_name'],['الكرت','id_tag'],['البداية',x=>dt(x.started_at)],['النهاية',x=>dt(x.stopped_at)],['الطاقة',x=>fmt(x.energy_kwh,3)],['JOD',x=>fmt(x.reviewed_amount??x.amount_jod,3)],['جودة الحساب','quality'],['سبب التوقف','stop_reason']],[r]));dialog('تفاصيل الشحنة',body);
}

async function shifts19(admin=true){
 const r=await api('/staff/shifts'),root=node('div'),p=panel('تسوية الشفت','الصباحي 07:00–19:00 · المسائي 19:00–07:00 · يوم المحطة 07:00–07:00. عند إغلاق المدير يُسجّل المتبقي الظاهر قبضًا تلقائيًا ويُصفّر عدّادات بطاقات الموظف.');p.append(debtTable19(r.balances));
 if(staffPerson19?.role==='attendant')p.append(button('إغلاق الشفت وتصفير عدّادي',safe13(async()=>{if(!confirm('تأكيد إغلاق الشفت الآن؟ سيُحفظ وقت الإغلاق ويُصفّر عدّاد بطاقاتك فقط.'))return;const request_id=crypto.randomUUID();const saved=await api('/staff/shifts/'+staffPerson19.operator_id+'/close','POST',{request_id,reference:'إغلاق الشفت'});toast('أُغلق الشفت وصُفّرت عدّادات '+(saved.counter_reset_count??0)+' بطاقة.');renderStaff19();}),'primary'));
 if(admin)for(const person of r.balances)p.append(add(node('div','section-actions'),node('strong','',person.name),node('span','',fmt(person.due_jod,3)+' JOD متبقٍ'),button('إغلاق الشفت',safe13(async()=>{if(!confirm('إغلاق شفت '+person.name+'؟ سيتم تسجيل '+fmt(person.due_jod,3)+' JOD كمبلغ مستلم تلقائيًا، ثم تصفير عدّادات بطاقاته.'))return;const request_id=crypto.randomUUID();const reference=('إغلاق الشفت · '+person.name).slice(0,150);const saved=await api('/staff/shifts/'+person.id+'/close','POST',{request_id,reference,auto_handover:true});toast('أُغلق الشفت وسُجّل قبض '+fmt(saved.auto_handover_jod??0,3)+' JOD وصُفّرت عدّادات '+(saved.counter_reset_count??0)+' بطاقة.');load();}),'primary')));
 root.append(p);
 const history=panel('الشفتات المغلقة','لقطات محفوظة بالأرقام وقت إغلاق الشفت.');history.append(table([['الموظف','name'],['من',x=>dt(x.started_at)],['إلى',x=>dt(x.ended_at)],['شحنات',x=>x.snapshot.sessions],['الطاقة',x=>fmt(x.snapshot.energy_kwh,3)],['المطلوب وقت الإغلاق',x=>fmt(x.snapshot.due_jod,3)],['قبض تلقائي',x=>fmt(x.snapshot.auto_handover_jod??0,3)],['المرجع','reference']],r.history));root.append(history);
 const receipts=panel('تسليم النقد','التصحيح يحفظ الإيصال الأصلي ويعيد احتساب المطلوب.');receipts.append(table([['الموظف','name'],['JOD',x=>fmt(x.amount_jod,3)],['وقت الاستلام',x=>dt(x.effective_at)],['المرجع','reference'],['تصحيح',x=>x.reversed_reason|| (admin?button('تصحيح بإلغاء الأثر',()=>{const request_id=crypto.randomUUID();editForm('تصحيح تسليم',[['سبب التصحيح','reason','','textarea']],d=>api('/staff/handovers/'+x.id+'/reverse','POST',{...d,request_id}),'يلغي أثر التسليم فقط ويحتفظ بالإيصال؛ أدخل التسليم الصحيح بعد التصحيح.');}):'قراءة فقط')]],r.handovers));root.append(receipts);return root;
}

async function transferDialog19(session){
 const accounts=await api('/staff/accounts');const request_id=crypto.randomUUID();
 editForm('تحويل متابعة الشحنة #'+session.id,[['مراقب الساحة المستلم','operator_id','','text',accounts.filter(x=>x.role==='attendant'&&x.enabled&&x.operator_id!==session.responsible_operator).map(x=>[x.operator_id,x.full_name])],['سبب التحويل','reason','']],d=>api('/staff/orders/'+session.id+'/transfer','POST',{...d,operator_id:Number(d.operator_id),expected_version:session.responsibility_version,request_id}),'ينتقل العرض والإيقاف؛ المديونية تبقى على موظف التشغيل الأصلي.');
}

async function accounts19(){
 const [accounts,operators,cards]=await Promise.all([api('/staff/accounts'),api('/api/operators'),api('/api/cards')]),root=node('div');
 root.append(notice('كل تسجيل جديد زبون تلقائيًا. اربط مراقب الساحة بمشغل موجود وبكرت ومحفظة موظف. تغيير الرتبة ينهي جلسات الدخول السابقة. حساب صاحب المحطة محفوظ ولا يُمنح من هذه الشاشة.'));
 const search=node('input');search.placeholder='بحث بالاسم أو الهاتف';search.type='search';search.setAttribute('aria-label','بحث بالحسابات');root.append(search);
 const target=node('div');root.append(target);
 const draw=q=>target.replaceChildren(table([
  ['الشخص','full_name'],['الهاتف','phone'],['الرتبة',x=>roleLabels19[x.role]],['مشغل الساحة','operator_name'],['الحالة',x=>pill(x.enabled?'مفعّل':'معطّل',x.enabled?'good':'bad')],
  ['إدارة',x=>add(node('div','form-actions'),user?.role==='owner'?button('إعادة تعيين كلمة المرور',()=>resetPassword27(x),'secondary reset-button27'):null,button('تغيير الرتبة',()=>editForm('صلاحيات · '+x.full_name,[['الرتبة','role',x.role,'text',Object.entries(roleLabels19).filter(([id])=>id!=='owner')],['المشغل (للساحة فقط)','operator_id',x.operator_id||'','text',[['','غير مربوط'],...operators.map(o=>[o.id,o.name])]]],d=>api('/staff/accounts/'+x.id+'/role','PUT',{role:d.role,operator_id:d.operator_id?Number(d.operator_id):null,expected_version:x.version}))),button(x.enabled?'تعطيل الحساب والكروت':'تفعيل الحساب',safe13(async()=>{if(!confirm('تغيير حالة '+x.full_name+'؟ إعادة التفعيل لا تفعّل الكروت تلقائيًا.'))return;await api('/staff/accounts/'+x.id+'/enabled','PUT',{enabled:!x.enabled,expected_version:x.version});load();}))) ]
 ],accounts.filter(x=>!q||x.full_name.includes(q)||x.phone.includes(q))));draw('');search.oninput=()=>draw(search.value);
 root.append(button('ربط كرت بمراقب ساحة',()=>editForm('ربط الكرت بصاحب الحساب',[['الكرت','id_tag','','text',cards.map(x=>[x.id_tag,x.label+' · '+x.id_tag])],['الموظف','operator_id','','text',accounts.filter(x=>x.role==='attendant'&&x.enabled).map(x=>[x.operator_id,x.full_name])]],d=>api('/staff/cards/bind','POST',{...d,operator_id:Number(d.operator_id)}),'لا ينتقل كرت تابع لموظف أو محفظة شخص آخر. بعد الربط فعّل محفظة الموظف من الأرصدة والمحافظ.'),'primary'));
 return root;
}

pages.accounts19=['الحسابات والصلاحيات','♙','فريق المحطة','رتب منفصلة، مسؤولية واضحة، وحسابات محفوظة.'];renderers.accounts19=accounts19;
pages.shifts19=['إقفال الشفتات','▥','تسوية الساحة','مطلوب الموظف والتسليمات وتصحيح الإيصالات.'];renderers.shifts19=()=>shifts19(true);
pages.operations19=['متابعة السيارات','ϟ','غرفة التشغيل','مبالغ مباشرة ومتابعة المسؤولية، كل 10 ثوانٍ.'];renderers.operations19=()=>dashboard19(true);
for(const key of ['operations19','accounts19','shifts19']){const a=link(pages[key][0],key,'nav-item');a.dataset.page=key;$('#navigation').prepend(a);}

// Single-flight API reads coalesce simultaneous refreshes, without caching private data.
const apiBefore19=api,reads19=new Map();
api=async function(path,method='GET',data){
 if(method!=='GET')return apiBefore19(path,method,data);
 if(reads19.has(path))return reads19.get(path);
 const request=apiBefore19(path,method,data);reads19.set(path,request);
 try{return await request;}finally{if(reads19.get(path)===request)reads19.delete(path);}
};
async function refreshAttendantLive19(){
 if(!staffPerson19||staffPerson19.role!=='attendant'||staffTab19!=='dashboard'||staffBusy19||document.hidden||$('#modal').open)return;
 const cards=[...document.querySelectorAll('#staff-content19 [data-live-session19]')];
 try{
  const data=await api('/staff/dashboard'),byId=new Map(data.active.map(x=>[String(x.id),x]));
  const current=data.active.map(x=>String(x.id)).join(',');
  const shown=cards.map(x=>x.dataset.liveSession19).join(',');
  if(current!==shown){const y=window.scrollY;await renderStaff19();requestAnimationFrame(()=>window.scrollTo(0,y));return;}
  for(const card of cards){
   const session=byId.get(card.dataset.liveSession19);if(!session)continue;
   if(window.refreshSessionHeat97)window.refreshSessionHeat97(card,session);
   const bill=session.billing||{},amount=card.querySelector('[data-live-amount19]'),note=card.querySelector('[data-live-note19]'),energy=card.querySelector('[data-live-energy19]'),reading=card.querySelector('[data-live-reading19]');
   if(amount)amount.textContent=bill.amount_jod==null?'—':fmt(bill.amount_jod,3);
   if(note)note.textContent=bill.amount_jod==null?'بانتظار التسعير والقراءات':bill.quality==='estimated'?'مبلغ جارٍ تقديري · غير نهائي':'مبلغ جارٍ · غير نهائي';
   if(energy)energy.textContent=fmt(session.delivered_kwh,3)+' kWh';
   if(reading){reading.className=session.amount_stale?'reading-stale19':'reading-fresh19';reading.textContent=(session.amount_stale?'قراءة قديمة — لا تعتمد المبلغ الحالي':'آخر قراءة')+' · '+dt(bill.through)}
  }
 }catch(e){/* Keep the last displayed reading; the next poll retries. */}
}
setInterval(()=>{
 if(document.hidden||$('#modal').open)return;
 if(user&&route==='operations19')load(true);
 if(staffPerson19?.role==='attendant'&&staffTab19==='dashboard')refreshAttendantLive19();
},10000);
let staffWalletSearch42='';
async function staffWallets36(){
 const r=await api('/staff/wallets'),root=node('div'),p=panel('أرصدة الزبائن','ابحث باسم الزبون أو رقم هاتفه لشحن رصيده.');
 p.append(notice(r.cashback.enabled?'الكاش باك مفعّل بنسبة '+fmt(r.cashback.percent,2)+'%.':'الكاش باك متوقف.'));
 const search=node('input');search.type='search';search.placeholder='ابحث باسم الزبون أو رقم الهاتف';search.setAttribute('aria-label','البحث عن زبون لشحن رصيده');search.autocomplete='off';search.inputMode='search';search.value=staffWalletSearch42;
 const results=node('div');
 const normalize=s=>String(s??'').toLocaleLowerCase('ar').replace(/[٠-٩]/g,d=>String('٠١٢٣٤٥٦٧٨٩'.indexOf(d))).replace(/[۰-۹]/g,d=>String('۰۱۲۳۴۵۶۷۸۹'.indexOf(d))).trim();
 const phone=s=>{const d=normalize(s).replace(/\D/g,'');return d.startsWith('9627')?'0'+d.slice(3):d};
 const draw=()=>{staffWalletSearch42=search.value;const q=normalize(search.value),digits=phone(q),matches=r.wallets.filter(x=>!q||normalize(x.full_name).includes(q)||(digits&&phone(x.phone).includes(digits)));results.replaceChildren();if(!matches.length){results.append(empty('ما لقينا زبون بهذا الاسم أو الرقم','جرّب كتابة الاسم أو رقم الهاتف بشكل مختلف.'));return}
  const actions=x=>{const box=node('div','form-actions');box.append(button('استلام وشحن',()=>{const request_id=crypto.randomUUID();editForm('شحن محفظة · '+x.full_name,[['المبلغ المقبوض JOD','amount_jod','','number'],['مرجع الإيصال','reference','']],async d=>{await api('/staff/wallets/'+x.wallet_id+'/topup','POST',{...d,request_id});toast('تم الشحن وتسجيل النقد على حسابك');renderStaff19()},r.cashback.enabled?'سيضاف '+fmt(r.cashback.percent,2)+'% للزبون ككاش باك.':'لن تضاف هدية؛ الكاش باك متوقف.');$('#modal [name=amount_jod]').step='0.001';$('#modal [name=amount_jod]').min='0.001';},'primary'));return box};
  results.append(table([['الزبون','full_name'],['الهاتف','phone'],['الرصيد JOD',x=>fmt(x.balance_jod,3)],['إجراء',actions]],matches));};
 search.oninput=draw;p.append(search,results);root.append(p);draw();return root;
}

// Staff pages refresh on explicit request; preserve search focus and scroll.

;

/* ---- update21.js ---- */
;
/* Identity stays charger_id + connector_id. Display labels never become command IDs. */
function key21(row){return row.charger_id+'|'+Number(row.connector_id);}
function name21(row){return row.connector_name||row.charger_name||row.display_name||row.charger_id||'—';}
function decorate21(value,labels){
 if(Array.isArray(value))return value.map(x=>decorate21(x,labels));
 if(!value||typeof value!=='object')return value;
 const out=Object.fromEntries(Object.entries(value).map(([k,v])=>[k,decorate21(v,labels)]));
 if(out.charger_id&&Number(out.connector_id)>0){
  const m=labels.get(key21(out));
  if(m){
   out.machine_name=m.machine_name;out.connector_name=m.connector_name||m.machine_name+' · فرد '+m.connector_id;
   out.charger_name=out.connector_name+(m.group_name&&!out.connector_name.includes(m.group_name)?' · '+m.group_name:'');
   if(Object.hasOwn(out,'display_name'))out.display_name=out.charger_name;
   out.group_name=m.group_name;out.sort_order=m.sort_order;
  }
 }
 return out;
}
function sorted21(rows){return [...rows].sort((a,b)=>(Number(a.sort_order)||2147483647)-(Number(b.sort_order)||2147483647)||String(a.charger_id).localeCompare(String(b.charger_id))||Number(a.connector_id)-Number(b.connector_id));}
function testCharger21(row){const id=row.charger_id||row.id;return row.is_test===true||id==='ALTARTORY_TEST_001'||String(id).startsWith('BILL_TEST_');}

// Integration
let fleet21=null,fleetTime21=0,fleetRequest21=null;
const apiBefore21=api;
async function getFleet21(){
 if(fleet21&&Date.now()-fleetTime21<10000)return fleet21;
 if(fleetRequest21)return fleetRequest21;
 fleetRequest21=apiBefore21('/outlet-labels').then(data=>{fleet21=data;fleetTime21=Date.now();return data;});
 try{return await fleetRequest21;}finally{fleetRequest21=null;}
}
api=async function(path,method='GET',data){
 const value=await apiBefore21(path,method,data);
 if(method!=='GET'){fleetTime21=0;return value;}
 if(path==='/outlet-labels'||path.startsWith('/auth/'))return value;
 const fleet=await getFleet21();const labels=new Map(fleet.outlets.map(x=>[key21(x),x]));
 let result=decorate21(value,labels);
 if(Array.isArray(result)&&['/api/connector-details','/api/connectors','/api/equipment','/api/chargers'].includes(path)){
  result=result.filter(x=>!testCharger21(x));
  if(path.includes('connector'))result=sorted21(result.filter(x=>Number(x.connector_id)>0));
 }
 if(path.startsWith('/api/faults'))result=result.filter(x=>!testCharger21(x));
 if(path==='/staff/dashboard'&&result.role!=='accountant')result.outlets=sorted21(decorate21(fleet.outlets,labels));
 return result;
};
const showLoginBefore21=showLogin;showLogin=function(){fleet21=null;fleetTime21=0;showLoginBefore21();};

function fleetPanel21(fleet){
 const p=panel('الأفراد حسب نوع الشحن','الأعداد للأفراد، وليس عدد الماكينات. الفاضي: متصل ومتاح بدون خطأ أو حجز أو طلب تشغيل.');
 const grid=node('div','metrics');
 for(const group of fleet.summary){
  const card=node('div','metric');
  add(card,node('h3','',group.label),node('strong','',group.available+' فاضي'),node('p','','الإجمالي '+group.total+' · يشحن '+group.charging),node('small','muted','غير متصل / غير مفعّل '+group.offline+' · حالات أخرى '+group.other));grid.append(card);
 }
 p.append(grid);return p;
}
const searchQueries21=new Map();
function filterPanel21(root){
 const input=node('input');input.type='search';input.placeholder='ابحث برقم الشاحن أو الاسم أو الموظف';input.setAttribute('aria-label',input.placeholder);
 const key=staffPerson19?staffPerson19.role+':'+staffTab19:route;
 input.value=searchQueries21.get(key)||'';
 const apply=()=>{const q=input.value.trim();searchQueries21.set(key,input.value);root.querySelectorAll('tbody tr,.charge-card19,.device').forEach(row=>{row.hidden=!!q&&!row.textContent.includes(q);});};
 input.oninput=apply;apply();
 root.prepend(input);return root;
}
const dashboardBefore21=dashboard19;
dashboard19=async function(admin=false){const root=await dashboardBefore21(admin);if((staffPerson19?.role||user?.role)!=='accountant')root.prepend(fleetPanel21(await getFleet21()));return filterPanel21(root);};
for(const page of ['overview','monitor','live','equipment','control']){
 const before=renderers[page];renderers[page]=async()=>{const root=await before();if(page!=='equipment')root.prepend(fleetPanel21(await getFleet21()));return filterPanel21(root);};
}
const refreshBefore21=refreshCustomer09;
refreshCustomer09=async function(){await refreshBefore21();};

editConnector=function(r,rows){
 editForm('اسم الفرد ومواصفاته',[
  ['الماكينة','charger_id',r.charger_id||rows[0]?.id,'text',rows.map(x=>[x.id,x.display_name])],
  ['رقم الموصل التقني (1 أو 2)','connector_id',r.connector_id||1,'number'],
  ['اسم الفرد الظاهر للشباب','display_name',r.connector_name||''],
  ['رقم ترتيب العرض','sort_order',r.sort_order||0,'number'],
  ['نوع الفرد','type',r.type||'Unknown','text',['CCS1','CCS2','GBT','NACS','Type2','Unknown'].map(x=>[x,connectorLabel17(x)])],
  ['الحد الأقصى الصحيح للفرد kW','rated_kw',r.rated_kw??0,'number']
 ],d=>api('/api/connector-details','PUT',{...d,connector_id:Number(d.connector_id),sort_order:Number(d.sort_order),rated_kw:Number(d.rated_kw)}),'الاسم لا يغير السيريال أو رقم الموصل. لا تخمّن القدرة للماكينات غير المربوطة؛ صفر يمنع استخدامها بمحفظة حتى التأكد من القدرة.');
 $('#modal [name=rated_kw]').step='0.001';
 if(r.connector_id){$('#modal [name=charger_id]').disabled=true;$('#modal [name=connector_id]').readOnly=true;
  const hidden=node('input');hidden.type='hidden';hidden.name='charger_id';hidden.value=r.charger_id;$('#modal form').append(hidden);}
};
const startBefore21=startDialog19;
startDialog19=function(outlet,cards){if(!confirm('تشغيل '+name21(outlet)+' · '+connectorLabel17(outlet.type)+'؟'))return;startBefore21(outlet,cards);};
const commandBefore21=commandDialog;
commandDialog=function(charger,action,target,cards){
 const fleet=fleet21?.outlets.find(x=>x.charger_id===charger.id&&Number(x.connector_id)===Number(target.connector_id));
 commandBefore21({...charger,display_name:fleet?name21(fleet):charger.display_name},action,target,cards);
};
const invoiceBefore21=invoice;
invoice=async function(id){await invoiceBefore21(id);const row=await api('/api/invoices/'+id);$('#modal-body').prepend(node('h3','',row.charger_name||row.charger_id));};
const customerInvoiceBefore21=customerInvoice09;
customerInvoice09=async function(id){await customerInvoiceBefore21(id);const row=await api('/customer/invoices/'+id);$('#modal-body').prepend(node('h3','',row.charger_name||row.charger_id));};

const tableBefore21=table;
table=function(columns,rows){
 const adjusted=columns.map(([title,key])=>key==='connector_id'?[title,row=>Number(row.connector_id)===0?'حالة الماكينة':row.connector_name||row.connector_id]:key==='charger_id'?['الشاحن',row=>row.charger_name||row.charger_id]:[title,key]);
 return tableBefore21(adjusted,rows);
};
renderers.alerts=async function(){
 const [faults,e,review]=await Promise.all([api('/api/faults?limit=100'),api('/api/equipment'),api('/api/sessions?status=needs_review&limit=100')]);
 const root=node('div'),offline=e.filter(x=>x.enabled&&!x.recent_contact),current=faults.filter(x=>x.fault_state==='current');
 root.append(add(node('div','metrics'),metric('بلا تواصل حديث',offline.length,'ماكينة','الشواحن الفعلية فقط'),metric('أعطال حالية مسجلة',current.length,'حدث','آخر حالة لكل موصل؛ لا تعني تعطل كل الأفراد'),metric('جلسات للمراجعة',review.length,'جلسة','لا تعتمد تلقائيًا')));
 const contact=panel('متابعة الاتصال','المحاكي وبيانات التجارب مستبعدة من هذه القائمة.');contact.append(table([['الماكينة','display_name'],['آخر رسالة',r=>dt(r.last_seen)],['المعرّف','id']],offline));root.append(contact);
 const r=panel('جلسات للمراجعة','الحسابات تحفظ حتى اكتمال المراجعة');r.append(table(sessionColumns,review));root.append(r);
 const f=panel('الأعطال ورسائل الجهاز','الحالي منفصل عن التاريخي. الرموز غير الموثقة لا تُفسّر بالتخمين. تفسير الدليل يحتاج مطابقة الموديل وإصدار البرنامج.');
 f.append(table([['الشاحن','charger_id'],['الفرد','connector_id'],['الكود','vendor_error_code'],['رسالة الجهاز',x=>x.info||'—'],['المعنى','description_ar'],['مصدر التفسير',x=>({confirmed_from_device:'رسالة الجهاز',manual_reference_only:'مرجع دليل؛ غير مؤكد للإصدار',unknown:'غير موثّق'})[x.mapping_quality]],['حالة الحدث',x=>({current:'حالي حسب آخر رسالة',resolved:'زال لاحقًا',historical:'تاريخي',unknown:'غير مؤكد لغياب اتصال حديث'})[x.fault_state]],['الوقت',x=>dt(x.received_at)]],faults));root.append(f);return root;
};

let archivedWallets21=false;
function walletArchiveAction21(row,restore=false){
 editForm(restore?'استعادة المحفظة':'أرشفة المحفظة',[['سبب الإجراء','reason','','textarea']],
  d=>api('/api/wallets/'+row.id+(restore?'/restore':'/archive'),'POST',d),
  restore?'ستعود المحفظة مع رصيدها وحركاتها، وتبقى معطلة حتى تفعيلها.':'سيبقى الرصيد والحركات والمطلوب محفوظًا. الأرشفة توقف الاستخدام ولا تصفر الحساب.');
}
const walletsBefore21=renderers.wallets;
renderers.wallets=async function(){
 const root=node('div'),actions=node('div','section-actions');
 actions.append(button(archivedWallets21?'عرض المحافظ الحالية':'أرشيف المحافظ',()=>{archivedWallets21=!archivedWallets21;load();}));root.append(actions);
 if(archivedWallets21){
  const rows=await api('/api/wallets/archive'),p=panel('أرشيف المحافظ','الرصيد والسجل المالي محفوظان.');
  p.append(table([['المالك',r=>r.customer_name||r.operator_name],['الرصيد JOD',r=>fmt(r.balance_jod,3)],['تاريخ الأرشفة',r=>dt(r.archived_at)],['إدارة',r=>add(node('div','form-actions'),button('الحركات',()=>walletLedger(r.id)),button('استعادة',()=>walletArchiveAction21(r,true)))]] ,rows));root.append(p);return root;
 }
 const [content,rows]=await Promise.all([walletsBefore21(),api('/api/wallets')]);root.append(content);
 const body=content.querySelector('tbody');
 if(body)Array.from(body.rows).forEach((tr,i)=>{if(rows[i])tr.lastElementChild.append(button('أرشفة',()=>walletArchiveAction21(rows[i]),'danger'));});
 return root;
};

let notifications21={pending_count:0,items:[]},notificationBusy21=false;
const notificationButton21=button('الإشعارات',()=>openNotifications21(),'secondary');
notificationButton21.hidden=true;notificationButton21.setAttribute('aria-live','polite');
$('.top-actions').prepend(notificationButton21);
async function refreshNotifications21(){
 const allowed=user&&['owner','manager'].includes(user.role);
 notificationButton21.hidden=!allowed;
 if(!allowed){notifications21={pending_count:0,items:[]};return;}
 if(notificationBusy21||document.hidden)return;
 notificationBusy21=true;
 try{
  notifications21=await api('/staff/notifications');
  notificationButton21.textContent='الإشعارات'+((notifications21.pending_count+(notifications21.loyalty_pending||0))?' · '+(notifications21.pending_count+(notifications21.loyalty_pending||0)):'');
  notificationButton21.title=notifications21.pending_count+' حساب بانتظار التفعيل';
 }catch{notificationButton21.title='تعذر تحديث الإشعارات؛ اضغط للمحاولة';}
 finally{notificationBusy21=false;}
}
async function openNotifications21(){
 await refreshNotifications21();
 const root=node('div');root.append(notice(notifications21.pending_count+' حساب بانتظار موافقة الإدارة.'));
 for(const r of notifications21.items)root.append(add(node('div','list-row'),add(node('div','grow'),node('h3','',r.full_name),node('p','',dt(r.created_at))),button('طلبات التفعيل',()=>{$('#modal').close();customerFilter='pending';customerOffset=0;location.hash='customers';load();})));
 if(!notifications21.items.length)root.append(node('p','','لا توجد طلبات تفعيل جديدة.'));
 if(user?.role==='owner'&&notifications21.loyalty_pending)root.append(button('طلبات استبدال النقاط · '+notifications21.loyalty_pending,()=>{$('#modal').close();location.hash='loyalty25';}));
 dialog('مركز الإشعارات',root);
}
const enterBeforeNotifications21=enter;
enter=async function(){await enterBeforeNotifications21();await refreshNotifications21();};
const logoutBeforeNotifications21=showLogin;
showLogin=function(){notifications21={pending_count:0,items:[]};notificationButton21.hidden=true;archivedWallets21=false;logoutBeforeNotifications21();};
setInterval(refreshNotifications21,20000);
refreshNotifications21();

;

/* ---- update22.js ---- */
;
/* Queue actions remain authorized and ordered by the server. */
let queueHistory24=false;
async function queuePage22(){
 const [data,fleet]=await Promise.all([api('/staff/queue22?history='+queueHistory24),getFleet21()]),root=node('div');
 root.append(notice('الدور حسب نوع الشاحن فقط؛ لا نحدد ماكينة أو فرد. عند الضغط على «الدور التالي» يختفي النداء السابق من الشاشة ويبقى محفوظًا بالسجل، ويُستدعى التالي. VIP أولًا ثم الأقدم. ابدأ الشحن على أي فرد متاح من النوع نفسه.'));
 const actions=node('div','section-actions');actions.append(button(queueHistory24?'الدور الحالي':'سجل الأدوار السابقة',()=>{queueHistory24=!queueHistory24;if(staffPerson19)renderStaff19();else load();}));
 actions.append(button('دور لشخص حاضر بدون بطاقة',()=>{const request_id=crypto.randomUUID();editForm('دور جديد لشخص حاضر',[['اسم الشخص أو رقمه','display_name',''],['نوع الشحن','connector_type','GBT','text',['GBT','CCS1','CCS2','NACS'].map(t=>[t,connectorLabel17(t)])]],async d=>{const r=await api('/staff/queue/guest','POST',{...d,request_id});toast('رقم الدور '+r.number+' · الطباعة من سطر الدور');},'بدون حساب أو بطاقة. عند الاستدعاء يبدأ الموظف الشحن بكرت موظف متاح، على أي شاحن مناسب من نفس النوع.');},'primary'));
 actions.append(button('إضافة زبون للدور',()=>editForm('حجز لزبون مسجل',[
  ['الزبون','customer_id','','text',data.people.map(p=>[p.id,p.full_name])],
  ['نوع الشحن','connector_type','GBT','text',['GBT','CCS1','CCS2','NACS'].map(t=>[t,connectorLabel17(t)])]
 ],async d=>{const r=await api('/staff/queue22','POST',{...d,customer_id:Number(d.customer_id),request_id:crypto.randomUUID()});toast('رقم الدور '+r.number);},'VIP حسب أولوية حساب الزبون. لا يرتبط الدور بماكينة معيّنة.')));
 if(data.cards.length)actions.append(button('إضافة حضور ببطاقتي',()=>editForm('حجز لشخص حاضر',[
  ['اسم الشخص / السيارة','display_name',''],['بطاقتي','id_tag','','text',data.cards.map(c=>[c.id_tag,c.label])],
  ['نوع الشحن','connector_type','GBT','text',['GBT','CCS1','CCS2','NACS'].map(t=>[t,connectorLabel17(t)])]
 ],async d=>{const r=await api('/staff/queue22','POST',{...d,request_id:crypto.randomUUID()});toast('رقم الدور '+r.number);},'دور واحد للبطاقة. VIP مرتبط بحساب الزبون؛ بطاقة الموظف دور عادي.')));
 if(user&&['owner','manager'].includes(user.role))actions.append(button('تصفير الدور',()=>{const request_id=crypto.randomUUID();editForm('تصفير الدور',[['سبب التصفير','reason','نهاية اليوم'],['أؤكد تصفير العداد بدون حذف السجل','confirmed',false,'checkbox']],d=>api('/staff/queue/reset','POST',{...d,request_id}),'تصفير تلقائي الساعة 4 الفجر بتوقيت عمّان مع حفظ الأدوار السابقة. الزر اليدوي يحتاج انتهاء الأدوار القائمة.');},'danger'));
 const screen=node('a','secondary','فتح شاشة الدور');screen.href='/queue-screen';screen.target='_blank';screen.rel='noopener';actions.append(screen);root.append(actions);
 if(!queueHistory24){
  const groups=node('div','metrics');
  for(const g of fleet.summary){
   const card=node('section','metric'),current=data.items.find(x=>x.type===g.type&&x.state==='called');
   add(card,node('h3','',g.label),node('strong','',g.available+' فاضي'),node('p','',g.charging+' يشحن · '+g.offline+' غير متصل / '+g.total+' إجمالي'));
   add(card,node('p','',current?'النداء الحالي: '+current.display_number:'لا يوجد نداء حالي'));
   const next=button('الدور التالي · '+g.label, safe13(async()=>{const r=await api('/staff/queue22/call','POST',{connector_type:g.type});toast(r.next?'تم نداء '+(current?.display_number||'الدور السابق')+' · الدور التالي '+(r.next):'انتهى نداء '+(current?.display_number||'')+'؛ لا يوجد منتظرون بعده');if(staffPerson19)renderStaff19();else load();}),'primary');
   next.disabled=g.available===0;next.title=g.available===0?'لا يوجد فرد متاح من هذا النوع':'يستدعي حسب الأولوية دون اختيار فرد';card.append(next);groups.append(card);
  }
  root.append(groups);
 }
 root.append(table([['رقم الدور','display_number'],['الاسم / الرقم','name'],['نوع الشحن',r=>connectorLabel17(r.type)],['الأولوية',r=>r.vip?'زبون VIP':'عادي'],['الحالة',r=>({called:'النداء الحالي',admitted:'تم نداءه · بانتظار بدء الشحن',paused:'معلّق',waiting:'ينتظر',started:'بدأ الشحن',expired:'انتهى',cancelled:'ملغى'})[r.state]],['يوم الدور','business_day'],['إجراء',r=>add(node('div','form-actions'),(()=>{const a=node('a','secondary','طباعة');a.href='/staff/queue-ticket/'+r.number;a.target='_blank';a.rel='noopener';return a;})(),(['waiting','called','admitted'].includes(r.state)?button('تعليق — لم يحضر',safe13(async()=>{if(!confirm('تعليق الدور وإتاحته للموظف لإعادته لاحقًا؟'))return;await api('/staff/queue22/'+r.number+'/pause','POST',{});if(staffPerson19)renderStaff19();else load();})):null),(r.state==='paused'?button('إعادة للدور',safe13(async()=>{await api('/staff/queue22/'+r.number+'/resume','POST',{});if(staffPerson19)renderStaff19();else load();})):null),(['waiting','called','admitted','paused'].includes(r.state)?button('إلغاء',safe13(async()=>{if(!confirm('إلغاء الدور '+r.display_number+'؟'))return;await api('/staff/queue22/'+r.number+'/cancel','POST',{});if(staffPerson19)renderStaff19();else load();})):null)) ]],data.items));
 return root;
}
renderers.queue=queuePage22;
const enterQueueBefore22=enterCustomer;
enterCustomer=async function(){
 await enterQueueBefore22();
 $('.customer-main').querySelectorAll('.vip-welcome23').forEach(el=>el.remove());
 $('.customer-main').classList.toggle('vip-page23',customerUser?.role==='customer_vip');
 if(staffPerson19?.role==='attendant')$('.staff-tabs19').append(button('الدور',()=>{staffTab19='queue';renderStaff19();},'tab19'));
 if(customerUser?.role==='customer_vip'){
  const hero=node('section','vip-welcome23');
  const content=node('div');add(content,node('span','vip-badge23','✦ زبون VIP'),node('h2','','أهلًا '+customerUser.full_name+'، نورت الترتوري'),node('p','','وجودك مهم إلنا. جهزنا إلك مساحة خاصة تتابع منها شحنك ودورك براحة.'),node('small','','إلك أولوية الاستدعاء عند توفر فرد مناسب، حسب أقدم حجز بين زبائن VIP.'));
  const access=node('div','vip-access23');const queueLink=node('a','secondary','تابع شاشة الدور ←');queueLink.href='/queue-screen';add(access,node('span','vip-mark23','✦'),queueLink);add(hero,content,access);$('.customer-main').prepend(hero);
 }
};

;

/* ---- update24.js ---- */
;
/* Notifications require an open page and the visitor's explicit browser consent. */
let callNotice24=null,notifyBusy24=false,noticeAccount24=null,noticeAudio24=null;
const loginBefore24=enterCustomer;
enterCustomer=async function(){
 await loginBefore24();
 if(!customerUser||!['customer','customer_vip'].includes(customerUser.role))return;
 if(noticeAccount24!==customerUser.id){callNotice24=null;noticeAccount24=customerUser.id;}
 $('#call-notice24')?.remove();const p=node('div','notice');p.id='call-notice24';
 const label=node('span','','فعّل تنبيه دورك لتصلك رسالة عند الاستدعاء. لازم تظل صفحة حسابك مفتوحة.');
 p.append(label,button('تفعيل تنبيه دوري',async()=>{
  try{
   noticeAudio24=new(window.AudioContext||window.webkitAudioContext)();await noticeAudio24.resume();
   if('Notification' in window&&Notification.permission==='default')await Notification.requestPermission();
   label.textContent='تنبيه دورك مفعّل أثناء بقاء صفحة حسابك مفتوحة. الإشعار خارج الصفحة يعتمد على سماح المتصفح.';
  }catch{label.textContent='تنبيه الصفحة متاح؛ الصوت أو إشعارات الجهاز غير مدعومة هنا.';}
 }));$('.customer-main').prepend(p);checkCall24();
};
async function checkCall24(){
 if(notifyBusy24||!customerUser||!['customer','customer_vip'].includes(customerUser.role))return;
 const account=customerUser.id;notifyBusy24=true;
 try{
  const r=await api('/customer/queue');if(customerUser?.id!==account)return;
  const call=r.items.find(x=>x.state==='called');
  if(!call){callNotice24=null;return;}
  if(callNotice24===call.id)return;callNotice24=call.id;
  const display=(customerUser.role==='customer_vip'?'V':'')+(call.ticket_number??call.id);
  const type=({GBT:'صيني GBT',CCS1:'كوري CCS1',CCS2:'أوروبي CCS2',NACS:'تسلا NACS/TESLA',Type2:'شحن AC Type2'})[call.connector_type]||call.connector_type;const message='حان دورك '+display+' · توجه إلى أي شاحن متاح من نوع '+type+'.';
  const box=$('#call-notice24');if(box)box.prepend(node('strong','',message));toast(message);
  if(noticeAudio24){const o=noticeAudio24.createOscillator();o.connect(noticeAudio24.destination);o.frequency.value=680;o.start();o.stop(noticeAudio24.currentTime+.3);}
  if('Notification' in window&&Notification.permission==='granted')try{new Notification('الترتوري · حان دورك',{body:message,tag:'altartory-queue-'+call.id,icon:'/brand-logo.png'});}catch{}
 }catch{}finally{notifyBusy24=false;}
}
setInterval(checkCall24,5000);

;

/* ---- update25.js ---- */
;
/* Points are non-cash rewards. All ownership and approvals are checked server-side. */
const pointStates25={pending:'بانتظار موافقة الإدارة',approved:'مقبول',rejected:'مرفوض'};
function pointFmt25(value){return fmt(value,Number.isInteger(Number(value))?0:3);}
const refreshBeforePoints25=refreshCustomer09;
refreshCustomer09=async function(){
 await refreshBeforePoints25();
 if(!customerUser||!['customer','customer_vip'].includes(customerUser.role))return;
 const r=await api('/customer/points'),root=$('#customer-portal09');if(!root)return;
 const p=panel('نقاطك ومكافآتك','اشحن من حسابك واستمتع بمكافآت الترتوري');
 p.append(notice('كل 1 دينار شحن يمنحك 10 نقاط. مثلًا شحنة بـ5.5 دينار تمنحك 55 نقطة، تُضاف تلقائيًا بعد انتهاء الشحنة واعتماد مبلغها النهائي. النقاط للشحنات المرتبطة بحسابك فقط، وتبدأ مع تفعيل البرنامج.'));
 p.append(add(node('div','metrics'),metric('رصيد النقاط',pointFmt25(r.balance),'نقطة','من شحناتك النهائية المعتمدة'),metric('نقاط محجوزة',pointFmt25(r.held),'نقطة','طلبات تنتظر موافقة الإدارة'),metric('متاح للاستبدال',pointFmt25(r.available),'نقطة','مشروبات وخصومات غسيل فقط')));
 p.append(notice('اختر مكافأة وأرسل طلب استبدال. النقاط المطلوبة تُحجز حتى موافقة صاحب المحطة؛ عند الرفض تعود متاحة. المكافآت لا تتحول إلى نقد أو رصيد شحن.'));
 const grid=node('div','cards-grid');
 for(const reward of r.rewards){
  const card=node('article','device'),cost=node('h3','',reward.cost+' نقطة');add(card,node('span','eyebrow',reward.kind==='drink'?'مشروبات':'غسيل السيارة'),node('h2','',reward.name),cost);
  const b=button('طلب الاستبدال',()=>{const request_id=crypto.randomUUID();editForm('طلب '+reward.name,[],async()=>{await api('/customer/points/requests','POST',{reward_id:reward.id,expected_cost:reward.cost,expected_version:reward.version,request_id});await refreshCustomer09();},'سيتم حجز '+reward.cost+' نقطة لحين موافقة صاحب المحطة. لن تُصرف المكافأة تلقائيًا.');},'primary');b.disabled=Number(r.available)<reward.cost;card.append(b);grid.append(card);
 }
 p.append(grid);
 const requests=panel('طلبات الاستبدال','تابع موافقة الإدارة من هنا');requests.append(table([['المكافأة','reward_name'],['النقاط','cost'],['الحالة',x=>pointStates25[x.state]],['وقت الطلب',x=>dt(x.created_at)],['وقت المراجعة',x=>dt(x.reviewed_at)],['ملاحظة الإدارة','reason']],r.requests));p.append(requests);
 const ledger=panel('سجل النقاط','كل شحنة تُحتسب مرة واحدة؛ تظهر أيضًا أي إضافة أو خصم يدوي وسببه');ledger.append(table([['الحركة',x=>x.kind==='earn'?'نقاط شحن':x.kind==='redeem'?'استبدال مكافأة':x.kind==='manual_add'?'إضافة نقاط يدوية':'خصم نقاط يدوي'],['النقاط',x=>(Number(x.points)>0?'+':'')+pointFmt25(x.points)],['السبب',x=>x.reason||'—'],['الشحنة',x=>x.session_id==null?'—':x.session_id],['الوقت',x=>dt(x.at)]],r.ledger));p.append(ledger);root.append(p);
};

pages.loyalty25=['النقاط والمكافآت','✦','برنامج الولاء','طلبات الاستبدال والتقرير اليومي · لصاحب المحطة فقط'];
const pointsNav25=link('✦ النقاط والمكافآت','loyalty25','nav-item');pointsNav25.dataset.page='loyalty25';pointsNav25.hidden=true;$('#navigation').prepend(pointsNav25);
const enterBeforePoints25=enter;enter=async function(){await enterBeforePoints25();pointsNav25.hidden=user?.role!=='owner';};
const logoutBeforePoints25=showLogin;showLogin=function(){pointsNav25.hidden=true;logoutBeforePoints25();};
let pointDay25='';
function reviewPoints25(row,approved){editForm(approved?'موافقة على المكافأة':'رفض طلب الاستبدال',[['ملاحظة للزبون','reason','','textarea']],d=>api('/owner/points/'+row.id+'/review','POST',{...d,approved}),approved?'سيُخصم '+row.cost+' نقطة مقابل '+row.reward_name+'، ويُسجل الطلب مقبولًا.':'ستعود النقاط المحجوزة للزبون بدون خصم.');}
renderers.loyalty25=async function(){
 if(user?.role!=='owner')throw Error('ليس لديك صلاحية لهذه الصفحة');
 const r=await api('/owner/points'+(pointDay25?'?day='+pointDay25:'')),root=node('div');
 root.append(add(node('div','metrics'),metric('طلبات معلقة',r.pending_count,'طلب','تنتظر موافقتك'),metric('استبدالات مقبولة اليوم',r.totals.approved,'طلب',r.day),metric('نقاط مستبدلة اليوم',pointFmt25(r.totals.points),'نقطة','حسب وقت موافقتك')));
 const requests=panel('طلبات تنتظر موافقتك','الموظفون والمحاسب والمدير لا يملكون الوصول لهذه البيانات');requests.append(table([['الزبون','full_name'],['المكافأة','reward_name'],['النقاط','cost'],['وقت الطلب',x=>dt(x.created_at)],['إجراء',x=>add(node('div','form-actions'),button('موافقة',()=>reviewPoints25(x,true),'primary'),button('رفض',()=>reviewPoints25(x,false),'danger'))]],r.pending));root.append(requests);
 const summary=panel('المكافآت المستبدلة اليوم','يشمل جميع الموافقات في اليوم المحدد');summary.append(table([['المكافأة','reward_name'],['عدد مرات الاستبدال','quantity'],['النقاط','points']],r.summary));root.append(summary);
 const report=panel('تقرير الاستبدال اليومي','أحدث 500 طلب أو مراجعة في اليوم المحدد. المجاميع تشمل جميع الموافقات بتوقيت عمّان.');
 const dateField=field('يوم التقرير','day',pointDay25||r.day,'date');dateField.querySelector('input').onchange=e=>{pointDay25=e.target.value;load();};report.append(dateField);
 report.append(table([['الزبون','full_name'],['المكافأة','reward_name'],['النقاط','cost'],['الحالة',x=>pointStates25[x.state]],['الطلب',x=>dt(x.created_at)],['المراجعة',x=>dt(x.reviewed_at)],['ملاحظتك','reason']],r.items));root.append(report);
 const rewards=panel('المكافآت وأسعار النقاط','تعديل السعر لا يغيّر طلبًا قديمًا؛ كل طلب يحتفظ بسعره وقت الحجز.');rewards.append(table([['المكافأة','name'],['النقاط','cost'],['الحالة',x=>x.enabled?'متاحة':'متوقفة'],['إدارة',x=>button('تعديل',()=>editForm('تعديل المكافأة',[['الاسم','name',x.name],['النقاط المطلوبة','cost',x.cost,'number'],['متاحة للزبائن','enabled',x.enabled,'checkbox']],d=>api('/owner/points/rewards/'+x.id,'PUT',{...d,cost:Number(d.cost),expected_version:x.version}),'مشروبات وخصومات غسيل فقط. لا رصيد شحن أو نقد.'))]],r.rewards));root.append(rewards);return root;
};

;

/* ---- update103.js ---- */
;
/* Owner-only customer points management. All adjustments are audited server-side. */
'use strict';
const pointsAdmin103={q:'',offset:0,limit:50};
pages.points_admin=['إدارة نقاط الزبائن','✦','برنامج النقاط','ابحث عن زبون، راجع رصيده وسجل حركاته، وأضف أو اخصم نقاطًا.'];
const pointsAdminNav103=link('✦ إدارة نقاط الزبائن','points_admin','nav-item');
pointsAdminNav103.dataset.page='points_admin';
pointsAdminNav103.hidden=true;
const customerNav103=$('#navigation').querySelector('[data-page="customers"]');
if(customerNav103)customerNav103.parentNode.insertBefore(pointsAdminNav103,customerNav103);else $('#navigation').prepend(pointsAdminNav103);
const enterBeforePointsAdmin103=enter;
enter=async function(){await enterBeforePointsAdmin103();pointsAdminNav103.hidden=user?.role!=='owner';};
const logoutBeforePointsAdmin103=showLogin;
showLogin=function(){pointsAdminNav103.hidden=true;logoutBeforePointsAdmin103();};
function pointAdminFmt103(v){return fmt(v,Number.isInteger(Number(v))?0:3)}
async function pointsAdminPage103(){
 if(user?.role!=='owner')throw Error('ليس لديك صلاحية لهذه الصفحة');
 const params=new URLSearchParams({q:pointsAdmin103.q,limit:String(pointsAdmin103.limit),offset:String(pointsAdmin103.offset)});
 const data=await api('/owner/points/customers?'+params),root=node('div');
 root.append(notice('الإضافة والخصم يعدّلان رصيد النقاط فقط ولا يغيّران رصيد المحفظة. اكتب سبب الحركة؛ كل تعديل يُحفظ باسم المسؤول في سجل التدقيق.'));
 root.append(add(node('div','metrics'),metric('حسابات الزبائن',data.count,'حساب','الحسابات المفعّلة فقط','♙'),metric('نتائج الصفحة',data.items.length,'زبون','يمكن البحث بالاسم أو الهاتف أو رقم الحساب','⌕')));
 const search=node('form','filters'),qfield=field('بحث عن زبون','q',pointsAdmin103.q);qfield.querySelector('input').placeholder='الاسم أو رقم الهاتف أو رقم الحساب';
 const error=node('p','error'),go=node('button','primary','بحث');go.type='submit';
 search.append(qfield,error,go);search.addEventListener('submit',async e=>{e.preventDefault();pointsAdmin103.q=qfield.querySelector('input').value.trim();pointsAdmin103.offset=0;load()});root.append(search);
 const p=panel('أرصدة نقاط الزبائن','افتح سجل الزبون لإضافة أو خصم النقاط');
 p.append(table([['الزبون',r=>add(node('div'),node('strong','',r.full_name),node('small','muted','حساب #'+r.id))],['رقم الهاتف',r=>node('span','mono',r.phone||'—')],['رصيد النقاط',r=>node('strong','points-balance103',pointAdminFmt103(r.balance))],['الإدارة',r=>button('السجل وإدارة النقاط',()=>openPointsCustomer103(r.id),'primary')]],data.items));root.append(p);
 const previous=button('السابق',()=>{pointsAdmin103.offset=Math.max(0,pointsAdmin103.offset-pointsAdmin103.limit);load()});
 const next=button('التالي',()=>{pointsAdmin103.offset+=pointsAdmin103.limit;load()});
 previous.disabled=pointsAdmin103.offset===0;next.disabled=pointsAdmin103.offset+data.items.length>=data.count;
 root.append(add(node('div','section-actions'),previous,node('span','muted',`عرض ${data.count?pointsAdmin103.offset+1:0}–${pointsAdmin103.offset+data.items.length} من ${data.count}`),next));
 return root;
}
async function openPointsCustomer103(id){
 try{
  const d=await api('/owner/points/customers/'+id),c=d.customer,body=node('div');
  body.append(node('p','',`${c.full_name} · ${c.phone||'بدون رقم هاتف'} · حساب #${c.id}`));
  body.append(add(node('div','metrics'),metric('الرصيد',pointAdminFmt103(c.balance),'نقطة','الرصيد الحالي'),metric('محجوز لمكافآت',pointAdminFmt103(d.held),'نقطة','طلبات تنتظر موافقة الإدارة'),metric('المتاح',pointAdminFmt103(d.available),'نقطة','بعد خصم النقاط المحجوزة','✦')));
  const actions=node('div','form-actions');
  actions.append(button('إضافة نقاط',()=>adjustPointsForm103(c,'add'),'primary'),button('خصم نقاط',()=>adjustPointsForm103(c,'deduct'),'danger'));body.append(actions);
  const rows=d.ledger.map(x=>({...x,kind_label:x.kind==='earn'?'نقاط شحن':x.kind==='redeem'?'استبدال مكافأة':x.kind==='manual_add'?'إضافة يدوية':'خصم يدوي',points_label:(Number(x.points)>0?'+':'')+pointAdminFmt103(x.points)}));
  const history=panel('آخر الحركات','حتى آخر 100 حركة، بما فيها النقاط المكتسبة والمستبدلة والتعديلات اليدوية');history.append(table([['الحركة','kind_label'],['النقاط',r=>node('span',Number(r.points)>0?'points-positive103':'points-negative103',r.points_label)],['السبب','reason'],['الجلسة',r=>r.session_id==null?'—':'#'+r.session_id],['المسؤول',r=>r.actor||'النظام'],['التاريخ',r=>dt(r.at)]],rows));body.append(history);
  dialog('إدارة نقاط '+c.full_name,body);
 }catch(e){toast(e.message)}
}
function adjustPointsForm103(customer,direction){
 const adding=direction==='add',id=crypto.randomUUID();
 editForm(adding?'إضافة نقاط للزبون':'خصم نقاط من الزبون',[
  ['الزبون','customer',customer.full_name+' · رصيد '+pointAdminFmt103(customer.balance)+' نقطة'],
  ['عدد النقاط','points','','number'],
  ['سبب الحركة','reason','','textarea']
 ],async data=>{
  const amount=Number(data.points);
  if(!Number.isFinite(amount)||amount<=0)throw Error('أدخل عدد نقاط أكبر من صفر');
  if(!data.reason||data.reason.trim().length<2)throw Error('اكتب سبب الحركة');
  if(!adding&&!confirm(`تأكيد خصم ${amount} نقطة من ${customer.full_name}؟`))throw Error('أُلغي الخصم');
  await api('/owner/points/customers/'+customer.id+'/adjust','POST',{adjustment_id:id,direction,points:amount,reason:data.reason.trim()});
 },adding?'سيزداد رصيد نقاط الزبون بالمقدار المدخل. هذا لا يضيف مالًا إلى محفظته.':'سيُنقص رصيد النقاط فقط. لا يمكن خصم نقاط محجوزة لطلب مكافأة أو تجاوز الرصيد المتاح.');
}
renderers.points_admin=pointsAdminPage103;

;

/* ---- auth27.js ---- */
;
/* Credentials never enter localStorage, sessionStorage or client-side logs. */
const passwordHint27='8 خانات على الأقل: حروف + أرقام + رمز مثل ! أو @';
function validPassword27(value){return value.length>=8&&value.length<=128&&/\p{L}/u.test(value)&&/\p{Nd}/u.test(value)&&/[^\p{L}\p{N}\s]/u.test(value);}
function validationMessage27(errors){
 const names={identifier:'رقم الهاتف أو اسم المستخدم',phone:'رقم الهاتف',full_name:'الاسم الكامل',plate_number:'رقم اللوحة',vehicle_type:'نوع السيارة',password:'كلمة المرور',password_confirmation:'تأكيد كلمة المرور',new_password:'كلمة المرور الجديدة',confirmation:'التأكيد',current_password:'كلمة المرور الحالية'};
 return errors.map(e=>{const key=e.loc?.at(-1),label=names[key]||'البيانات';if(e.type==='missing')return 'أدخل '+label;if(e.msg?.startsWith('Value error, '))return e.msg.slice(13);if(['password','new_password','confirmation','password_confirmation'].includes(key))return passwordHint27;if(e.type==='string_too_short')return label+' أقصر من المطلوب';if(e.type==='string_too_long')return label+' أطول من المسموح';return 'تحقق من '+label;}).join(' · ');
}
function passwordField27(input){
 if(input.dataset.eye27)return;input.dataset.eye27='1';
 const wrapper=node('div','password-wrap27'),parent=input.parentNode;parent.replaceChild(wrapper,input);wrapper.append(input);
 const eye=button('إظهار',()=>{const open=input.type==='password';input.type=open?'text':'password';eye.textContent=open?'إخفاء':'إظهار';eye.setAttribute('aria-pressed',String(open));},'password-eye27');eye.setAttribute('aria-label','إظهار أو إخفاء كلمة المرور');eye.setAttribute('aria-pressed','false');wrapper.append(eye);
}
document.querySelectorAll('#login input[type=password],#password-reset-form27 input[type=password]').forEach(passwordField27);
$('#password-reset-form27').addEventListener('submit',async e=>{
 e.preventDefault();const form=e.target,b=form.querySelector('button[type=submit]'),error=$('#password-reset-error27'),data=Object.fromEntries(new FormData(form));error.textContent='';
 if(!validPassword27(data.new_password)){error.textContent=passwordHint27;return}
 if(data.new_password!==data.confirmation){error.textContent='كلمتا المرور غير متطابقتين';return}
 b.disabled=true;try{await api('/auth/complete-password-reset','POST',data);form.reset();accessView('customer');history.replaceState(null,'','#customer-login');toast('تم تغيير كلمة المرور؛ سجّل الدخول بكلمتك الجديدة')}catch(e){error.textContent=e.message}finally{b.disabled=false}
});
$('#forgot27').addEventListener('click',()=>dialog('نسيت كلمة المرور؟',notice('راجع إدارة محطة الترتوري واذكر رقم هاتف حسابك. بعد التحقق من هويتك، يعطيك صاحب المحطة كلمة مؤقتة صالحة 24 ساعة؛ تدخل بها وتختار كلمة جديدة خاصة بك.')));
const registration27=$('#registration-form');
registration27.addEventListener('submit',e=>{if(!validPassword27(registration27.elements.password.value)){e.preventDefault();e.stopImmediatePropagation();$('#registration-error').textContent=passwordHint27;}},true);
passwordDialog=function(customer=false){
 const f=node('form'),error=node('p','error');
 for(const [label,name,autocomplete] of [['كلمة المرور الحالية','current_password','current-password'],['كلمة المرور الجديدة','new_password','new-password'],['تأكيد كلمة المرور الجديدة','confirmation','new-password']]){
  const l=field(label,name,'','password'),input=l.querySelector('input');input.required=true;input.maxLength=128;input.autocomplete=autocomplete;input.placeholder=name==='current_password'?'كلمة المرور التي تستخدمها الآن':passwordHint27;if(name!=='current_password')input.minLength=8;passwordField27(input);f.append(l);
 }
 f.append(notice(passwordHint27),error);const submit=node('button','primary','حفظ كلمة المرور');submit.type='submit';f.append(submit);
 f.onsubmit=async e=>{e.preventDefault();error.textContent='';const data=Object.fromEntries(new FormData(f));if(!validPassword27(data.new_password)){error.textContent=passwordHint27;return}if(data.new_password!==data.confirmation){error.textContent='كلمتا المرور غير متطابقتين';return}submit.disabled=true;try{await api(customer?'/customer/change-password':'/auth/change-password','POST',data);$('#modal').close();showLogin();accessView('customer');toast('تم الحفظ؛ سجّل الدخول بكلمة المرور الجديدة')}catch(e){error.textContent=e.message}finally{submit.disabled=false}};dialog('تغيير كلمة المرور',f);
};
async function resetPassword27(person){
 if(!confirm('إعادة تعيين كلمة مرور '+person.full_name+'؟ ستنتهي جلسات دخوله، ولن تتغير صلاحياته أو أرصدته. تحقق من هويته قبل تسليم الكلمة.'))return;
 const request_id=crypto.randomUUID();try{const result=await api('/owner/accounts/'+person.id+'/reset-password','POST',{request_id}),body=node('div');
 body.append(notice('اعرض هذه الكلمة للشخص بعد التحقق من هويته. صالحة 24 ساعة، ويجب تغييرها عند الدخول. تظهر لك مرة واحدة فقط.'));
 const label=field('كلمة المرور المؤقتة','temporary_password',result.temporary_password),input=label.querySelector('input');input.readOnly=true;input.autocomplete='off';body.append(label);
 body.append(button('نسخ كلمة المرور',async()=>{try{await navigator.clipboard.writeText(result.temporary_password);toast('تم النسخ')}catch{input.select();toast('حدّد الكلمة وانسخها يدويًا')}}));dialog('كلمة مؤقتة · '+result.full_name,body);
 }catch(e){toast(e.message)}
}

;

/* ---- offers37.js ---- */
;
/* Customer offer cards and owner-only offer editor. */
function offerCard37(offer){
 const box=node('article','panel offer-card37'),active=!!offer.enabled;
 add(box,add(node('div','panel-head'),add(node('div'),node('h2','',offer.title),node('p','muted','')),
   pill(active?(offer.kind==='drink'&&offer.available_now?'متاح الآن':'ساري'):'متوقف',active?'good':'warn')));
 box.append(node('p','',offer.description));
 if(offer.kind==='drink'){
  box.append(node('p','muted','الوقت: '+offer.start_time+' – '+offer.end_time+' · الحد الأدنى: '+fmt(offer.minimum_jod,3)+' JOD'));
  if(offer.choices?.length)box.append(node('p','muted','الخيارات: '+offer.choices.join('، ')));
  box.append(node('small','muted','تُستلم الهدية من المحطة بعد إبراز جلسة الشحن المستوفية للشروط.'));
 }else if(offer.kind==='welcome'){
  box.append(node('p','muted',offer.claimed
   ?(Number(offer.claimed_amount_jod)>0?'تمت إضافة هدية '+fmt(offer.claimed_amount_jod,3)+' JOD إلى محفظتك عند تفعيل الحساب.':'هدية الدينار مخصصة لاعتماد الحساب الجديد مرة واحدة، ولا تتكرر للحسابات المعتمدة سابقًا.')
   :'هدية لمرة واحدة بعد اعتماد الحساب، وتُضاف إلى المحفظة المدفوعة مسبقًا.'));
 }else if(offer.kind==='cashback'){
  box.append(node('p','muted','تُضاف الهدية إلى محفظتك عند شحن رصيد مسبق، حسب النسبة الحالية.'));
 }
 return box;
}

const refreshBeforeOffers37=refreshCustomer09;
refreshCustomer09=async function(){
 await refreshBeforeOffers37();
 if(!customerUser)return;
 const root=$('#customer-portal09');if(!root)return;
 root.querySelector('#customer-offers37')?.remove();
 try{
  const response=await api('/customer/offers'),section=node('section');section.id='customer-offers37';
  section.append(node('div','eyebrow','مزايا محطة الترتوري'),node('h2','','العروض الحالية'),node('p','muted','العروض وشروط الاستفادة منها'));
  const grid=node('div','offers-grid37');
  response.offers.forEach(offer=>{if(offer.enabled)grid.append(offerCard37(offer))});
  if(!grid.childElementCount)grid.append(empty('لا توجد عروض مفعّلة حاليًا'));
  section.append(grid);root.prepend(section);
 }catch(error){
  const section=node('section');section.id='customer-offers37';
  section.append(panel('العروض','تعذّر تحميل العروض الآن',notice(error.message,true)));root.prepend(section);
 }
};

async function promotionsPage37(){
 const data=await api('/api/promotions'),root=node('div');
 root.append(notice('تعديل هذه الصفحة يغيّر العروض الفعلية المعروضة للزبائن. هدية الحساب الجديد تؤخذ من هذه الإعدادات عند أول موافقة، ولا تُعاد للحسابات التي سبق اعتمادها.'));
 const drink=data.evening_drink;
 const drinkPanel=panel(drink.title,'مشروب مجاني حسب قيمة الشحن والوقت',button('تعديل العرض',()=>{
  editForm('تعديل عرض المشروب المجاني',[
   ['العرض مفعّل','enabled',drink.enabled,'checkbox'],['عنوان العرض','title',drink.title],
   ['تفاصيل العرض','description',drink.description,'textarea'],['من الساعة','start_time',drink.start_time,'time'],
   ['إلى الساعة','end_time',drink.end_time,'time'],['الحد الأدنى JOD','minimum_jod',Number(drink.minimum_jod),'number'],
   ['المشروبات المتاحة (كل خيار بسطر)','choices',(drink.choices||[]).join('\n'),'textarea']
  ],async d=>{await api('/api/promotions/evening-drink','PUT',{...d,minimum_jod:Number(d.minimum_jod),choices:d.choices.split(/\r?\n/).map(x=>x.trim()).filter(Boolean)});toast('تم تحديث عرض المشروب')},'الوقت بتوقيت عمّان. حدّث الوصف والشروط لتطابق ما تقدمه المحطة.');
  const form=$('#modal form');if(form){form.querySelector('[name=minimum_jod]').step='0.001';form.querySelector('[name=minimum_jod]').min='0.001';}
 },'primary'));
 drinkPanel.append(offerCard37({...drink,kind:'drink',available_now:false,
   start_time:drink.start_time,end_time:drink.end_time}));root.append(drinkPanel);
 const cashback=data.cashback;
 const cashPanel=panel('كاش باك الشحن المسبق','المحفظة تضيف هذه النسبة للزبون فقط',button('تعديل الكاش باك',()=>{
  editForm('إعداد عرض الكاش باك',[
   ['العرض مفعّل','enabled',cashback.enabled,'checkbox'],['النسبة %','percent',Number(cashback.percent),'number']
  ],d=>api('/api/promotions/cashback','PUT',{enabled:d.enabled,percent:Number(d.percent)}),
  'النسبة تطبق على مبالغ شحن محافظ الزبائن المدفوعة مسبقًا. الكاش باك لا يدخل في جرد الموظف.');
  const input=$('#modal [name=percent]');if(input){input.step='0.01';input.min='0';input.max='100';}
 },'primary'));
 cashPanel.append(offerCard37({code:'cashback',kind:'cashback',enabled:cashback.enabled,title:'كاش باك على الشحن المسبق',
   percent:cashback.percent,description:`احصل على ${cashback.percent}% كاش باك عند إضافة رصيد مسبق لمحفظتك. تضاف الهدية إلى رصيدك فقط.`}));root.append(cashPanel);
 const welcome=data.welcome_bonus;
 const welcomePanel=panel(welcome.title,'هدية تُضاف عند اعتماد حساب جديد',button('تعديل هدية الحساب الجديد',()=>{
  editForm('تعديل هدية الحساب الجديد',[
   ['العرض مفعّل','enabled',welcome.enabled,'checkbox'],['عنوان العرض','title',welcome.title],
   ['تفاصيل العرض','description',welcome.description,'textarea'],['قيمة الهدية JOD','reward_jod',Number(welcome.reward_jod),'number']
  ],async d=>{await api('/api/promotions/welcome-bonus','PUT',{...d,reward_jod:Number(d.reward_jod)});toast('تم تحديث هدية الحساب الجديد')},
  'التغيير يطبق على طلبات الاعتماد الجديدة فقط، ولا يغيّر الهدايا التي أضيفت سابقًا.');
  const input=$('#modal [name=reward_jod]');if(input){input.step='0.001';input.min='0';}
 },'primary'));
 welcomePanel.append(offerCard37({...welcome,kind:'welcome'}));root.append(welcomePanel);
 return root;
}

pages.promotions37=['العروض','✦','العروض والترويج','إدارة العروض التي تظهر للزبائن.'];
renderers.promotions37=promotionsPage37;
const promotionsLink37=link('','promotions37','nav-item');
promotionsLink37.dataset.page='promotions37';
add(promotionsLink37,node('span','nav-icon','✦'),node('span','','العروض'));
promotionsLink37.addEventListener('click',()=>{$('#sidebar').classList.remove('open');$('#menu-button').setAttribute('aria-expanded','false')});
$('#navigation').append(promotionsLink37);
const oldLoad37=load;
load=async function(quiet=false){route=location.hash.slice(1)||'overview';promotionsLink37.hidden=user?.role!=='owner';if(route==='promotions37'&&user?.role!=='owner'){location.hash='overview';return oldLoad37(quiet)}return oldLoad37(quiet)};

;

/* ---- update31.js ---- */
;
/* Fleet, appointment, branded invoice and remote operations UI */
const remote31Labels={availability:'تغيير إتاحة فرد',unlock_connector:'فتح قفل الكابل',reset:'إعادة تشغيل برمجية',set_configuration:'تغيير إعداد'};
function companyView31(){const root=node('div');const create=button('إضافة شركة',()=>editForm('تسجيل أسطول شركة',[['اسم الشركة','name','','text'],['رقم التسجيل','registration_number','','text'],['الرقم الضريبي','tax_number','','text'],['البريد للفواتير','billing_email','','text'],['الهاتف','phone','','text'],['حد تنبيه شهري JOD (اختياري)','monthly_limit_jod','','number']],d=>api('/api/fleets','POST',d),'تُستخدم التقارير لتجميع جلسات الشحن. لا يوجد تحصيل إلكتروني ضمن النظام.'));const p=panel('حسابات الشركات والأساطيل','إدارة الشركة ثم ربط حسابات الزبائن وسياراتهم.');p.append(create);root.append(p);api('/api/fleets').then(rows=>{p.append(table([['الشركة','name'],['الحالة',r=>r.active?'نشطة':'مؤرشفة'],['تعديل',r=>button('تعديل بيانات الشركة',()=>editForm('تعديل بيانات الشركة',[['اسم الشركة','name',r.name],['رقم التسجيل','registration_number',r.registration_number||''],['الرقم الضريبي','tax_number',r.tax_number||''],['البريد للفواتير','billing_email',r.billing_email||''],['الهاتف','phone',r.phone||''],['حد تنبيه شهري JOD (اختياري)','monthly_limit_jod',r.monthly_limit_jod??'','number']],d=>api('/api/fleets/'+r.id,'PUT',{...d,monthly_limit_jod:d.monthly_limit_jod===''?null:Number(d.monthly_limit_jod)}),'حد الاستخدام تنبيه فقط ولا يوقف الشحن.'))],['تفعيل / أرشفة',r=>button(r.active?'أرشفة':'استعادة',async()=>{const active=!r.active;if(!active&&!confirm('أرشفة الشركة؟ لن تقبل عضويات أو حجوزات جديدة.'))return;await api('/api/fleets/'+r.id+'/active','POST',{active});load()})],['الأعضاء','members'],['السيارات','vehicles'],['التقرير',r=>button('عرض التقرير',async()=>{const x=await api('/api/fleets/'+r.id+'/report');dialog('كشف أسطول · '+r.name,table([['مركز التكلفة','cost_center'],['السيارة','plate_number'],['الجلسات','sessions'],['الطاقة kWh',x=>fmt(x.energy_kwh,2)],['المبلغ JOD',x=>fmt(x.amount_jod,3)],['تقديري','estimated_sessions']],x))})],['الأعضاء',r=>button('ربط حساب',async()=>{await window.fleetMemberDialog59(r)})],['إضافة سيارة',r=>button('ربط سيارة',async()=>{await window.fleetVehicleDialog60(r)})],['عرض الأعضاء',r=>button('الأعضاء',async()=>{const xs=await api('/api/fleets/'+r.id+'/members');dialog('أعضاء '+r.name,table([['الاسم','full_name'],['الهاتف','phone'],['الدور',x=>x.member_role==='manager'?'مدير أسطول':'سائق'],['الحالة',x=>x.active?'نشط':'مؤرشف'],['تغيير الرتبة',x=>x.active?button('تغيير الرتبة',()=>editForm('تغيير رتبة عضو',[['الدور','member_role',x.member_role,'text',[['driver','سائق'],['manager','مدير أسطول']]]],async d=>{await api('/api/fleets/'+r.id+'/members/'+x.customer_id+'/role','PUT',{member_role:d.member_role});toast('تم تغيير رتبة العضو');load()})):'—'],['إجراء',x=>x.active?button('أرشفة',async()=>{if(confirm('أرشفة '+x.full_name+' من الأسطول؟')){await api('/api/fleets/'+r.id+'/members/'+x.customer_id+'/archive','POST',{});toast('تمت الأرشفة');load()}}):'—']],xs))})],['عرض السيارات',r=>button('سيارات الأسطول',async()=>{const xs=await api('/api/fleets/'+r.id+'/vehicles');dialog('سيارات '+r.name,table([['اللوحة','plate_number'],['السيارة','vehicle_type'],['المستخدم','full_name'],['مركز التكلفة','cost_center'],['الحالة',x=>x.active?'نشطة':'مؤرشفة'],['إجراء',x=>x.active?button('أرشفة',async()=>{if(confirm('أرشفة السيارة '+x.plate_number+'؟')){await api('/api/fleets/'+r.id+'/vehicles/'+x.vehicle_id+'/archive','POST',{});toast('تمت الأرشفة');load()}}):'—']],xs))})]],rows))}).catch(e=>toast(e.message));return root;}
async function bookingsAdmin31(){const rows=await api('/api/bookings?limit=300'),root=node('div'),p=panel('حجوزات الشحن','الحجز حسب نوع المنفذ والوقت؛ لا يحدد ماكينة أو فردًا بعينه.');p.append(table([['الزبون','customer_name'],['الشركة','company_name'],['الهاتف','phone'],['النوع',r=>connectorLabel17(r.connector_type)],['بداية الموعد',r=>dt(r.starts_at)],['النهاية',r=>dt(r.ends_at)],['الحالة','status'],['إجراء',r=>r.status==='confirmed'?add(node('div'),button('إكمال',async()=>{await api('/api/bookings/'+r.id+'/status','POST',{status:'completed'});load()}),button('لم يحضر',async()=>{await api('/api/bookings/'+r.id+'/status','POST',{status:'no_show'});load()}),button('إلغاء',async()=>{await api('/api/bookings/'+r.id+'/status','POST',{status:'cancelled'});load()})):'—']],rows));root.append(p);return root;}
pages.bookings=['حجوزات الشحن','◷','مواعيد الزبائن','الحجوزات حسب نوع الشاحن والوقت.'];renderers.bookings=bookingsAdmin31;
const bookingLink=link('','bookings','nav-item');bookingLink.dataset.page='bookings';add(bookingLink,node('span','nav-icon','◷'),node('span','',pages.bookings[0]));$('#navigation').append(bookingLink);
pages.fleets=['الأساطيل والشركات','▦','حسابات الشركات','تجميع المركبات والجلسات والتقارير.'];renderers.fleets=companyView31;
const fleetLink=link('','fleets','nav-item');fleetLink.dataset.page='fleets';add(fleetLink,node('span','nav-icon','▦'),node('span','',pages.fleets[0]));$('#navigation').append(fleetLink);
const oldInvoice31=window.invoice;if(typeof oldInvoice31==='function')window.invoice=function(id){window.open('/api/invoices/'+encodeURIComponent(id)+'/print','_blank','noopener')};
const oldCustomerInvoice31=window.customerInvoice09;if(typeof oldCustomerInvoice31==='function')window.customerInvoice09=function(id){window.open('/customer/invoices/'+encodeURIComponent(id)+'/print','_blank','noopener')};
if(typeof enterCustomer==='function'){const oldEnterCustomer31=enterCustomer;enterCustomer=async function(){await oldEnterCustomer31();await refreshBookings31()}}
async function refreshBookings31(){if(!customerUser)return;let root=$('#booking31');if(!root){root=node('div');root.id='booking31';$('#customer-portal09').append(root)}root.replaceChildren();const p=panel('مواعيد الشحن','اختر نوع المنفذ وموعدًا. الحجز لا يحدد ماكينة أو فردًا بعينه.');p.append(button('حجز موعد',async()=>{const portal=await api('/customer/portal'),fleet=await api('/customer/fleet');const kinds=[...new Set(portal.chargers.filter(x=>x.connector_id>0).map(x=>x.type))],vehicles=[...new Map([...(portal.vehicles||[]),...(fleet.vehicles||[])].map(x=>[x.id,x])).values()];if(!kinds.length){toast('لا توجد أنواع شواحن مجهزة للحجز');return}editForm('حجز موعد شحن',[['نوع المنفذ','connector_type',kinds[0],'text',kinds.map(x=>[x,connectorLabel17(x)])],['وقت الموعد','starts_at','','datetime-local'],['المدة بالدقائق','duration_minutes','60','text',[['30','30 دقيقة'],['60','60 دقيقة'],['90','90 دقيقة'],['120','120 دقيقة']]],['السيارة','vehicle_id','','text',vehicles.map(x=>[x.id,x.plate_number+' · '+x.vehicle_type])],['ملاحظة','note','','text']],async d=>{const local=new Date(d.starts_at);if(Number.isNaN(local.getTime()))throw new Error('اختر وقت الموعد');const result=await api('/customer/bookings','POST',{request_id:crypto.randomUUID(),connector_type:d.connector_type,starts_at:local.toISOString(),duration_minutes:Number(d.duration_minutes),vehicle_id:d.vehicle_id?Number(d.vehicle_id):null,note:d.note||''});toast('تم تأكيد الموعد '+dt(result.starts_at));await refreshBookings31()},'اختر موعدًا بعد نصف ساعة. لا يوجد دفع إلكتروني. قد يتغير التوفر الفعلي عند الوصول.')}));const rows=await api('/customer/bookings');p.append(table([['نوع الشاحن',r=>connectorLabel17(r.connector_type)],['الموعد',r=>dt(r.starts_at)],['الحالة','status'],['إلغاء',r=>r.status==='confirmed'?button('إلغاء',async()=>{await api('/customer/bookings/'+r.id+'/cancel','POST',{});await refreshBookings31()}):'—']],rows));root.append(p)}

const oldControl31=renderers.control;
renderers.control=async function(){const root=await oldControl31();const [state,connectors,sessions]=await Promise.all([api('/api/control'),api('/api/connector-details'),api('/api/sessions?status=active&limit=200')]);const p=panel('إجراءات الشاحن عن بُعد','الأوامر تُسجل ولا تُعاد تلقائيًا. تحقق من حالة الشاحن بعد كل أمر.');p.append(button('تغيير فترة قراءة العداد',async()=>{const chargers=state.connections.filter(x=>x.connected).map(x=>[x.id,x.id]);if(!chargers.length){toast('لا يوجد شاحن متصل');return}editForm('تغيير فترة قراءة العداد',[['الشاحن','charger','','text',chargers],['الثواني','value','10','text',[['10','10 ثوانٍ'],['30','30 ثانية'],['60','60 ثانية']]]],async d=>{if(!confirm('تغيير الإعداد بعد التأكد من عدم وجود جلسات نشطة؟'))return;await api('/api/control/'+encodeURIComponent(d.charger)+'/configuration/set','POST',{command_id:crypto.randomUUID(),key:'MeterValueSampleInterval',value:d.value,confirmed:true});toast('أُرسل الأمر؛ راجع نتيجته في سجل الأوامر')},'يُرسل فقط بعد قراءة الإعدادات وتأكد النظام أنه قابل للتعديل.')}));for(const con of state.connections.filter(x=>x.connected)){const box=node('section','device');box.append(node('h3','',con.id));for(const outlet of connectors.filter(x=>x.charger_id===con.id&&x.connector_id>0)){const busy=sessions.some(x=>x.charger_id===con.id&&x.connector_id===outlet.connector_id);const row=node('div','section-actions');row.append(node('span','',connectorLabel17(outlet.type)+' · فرد '+outlet.connector_id));const unlock=button('فتح القفل',async()=>{if(!confirm('تأكيد إرسال أمر فتح قفل الكابل؟'))return;try{await api('/api/control/'+encodeURIComponent(con.id)+'/unlock','POST',{command_id:crypto.randomUUID(),connector_id:outlet.connector_id});toast('أُرسل الأمر؛ تحقق من استجابة الشاحن')}catch(e){toast(e.message)}});unlock.disabled=busy;const unavailable=button('تعطيل الفرد للصيانة',async()=>{if(busy||!confirm('تعطيل الفرد الآن؟'))return;try{await api('/api/control/'+encodeURIComponent(con.id)+'/availability','POST',{command_id:crypto.randomUUID(),connector_id:outlet.connector_id,operative:false});toast('أُرسل الأمر؛ راجع حالة المنفذ بعد دقائق')}catch(e){toast(e.message)}});unavailable.disabled=busy;const restore=button('إعادة الفرد للخدمة',async()=>{try{await api('/api/control/'+encodeURIComponent(con.id)+'/availability','POST',{command_id:crypto.randomUUID(),connector_id:outlet.connector_id,operative:true});toast('أُرسل الأمر؛ راجع حالة المنفذ')}catch(e){toast(e.message)}});row.append(unlock,unavailable,restore);box.append(row)}const allBusy=sessions.some(x=>x.charger_id===con.id);const maintenance=button('إخراج الشاحن للصيانة',async()=>{if(allBusy||!confirm('إخراج الشاحن كاملًا من الخدمة؟'))return;try{await api('/api/control/'+encodeURIComponent(con.id)+'/availability','POST',{command_id:crypto.randomUUID(),connector_id:0,operative:false});toast('أُرسل الأمر')}catch(e){toast(e.message)}});maintenance.disabled=allBusy;const reset=button('إعادة تشغيل برمجية',async()=>{if(allBusy||!confirm('إعادة تشغيل الشاحن الآن؟ سيقطع الاتصال مؤقتًا.'))return;try{await api('/api/control/'+encodeURIComponent(con.id)+'/reset','POST',{command_id:crypto.randomUUID(),confirmed:true});toast('أُرسل الأمر')}catch(e){toast(e.message)}});reset.disabled=allBusy;box.append(maintenance,button('إعادة الشاحن للخدمة',async()=>{try{await api('/api/control/'+encodeURIComponent(con.id)+'/availability','POST',{command_id:crypto.randomUUID(),connector_id:0,operative:true});toast('أُرسل الأمر')}catch(e){toast(e.message)}}),reset);p.append(box)}root.prepend(p);return root};

const oldSettings31=renderers.settings;
if(oldSettings31)renderers.settings=async function(){const root=await oldSettings31();root.prepend(button('بيانات ترويسة الإيصال',async()=>{const s=await api('/api/station');editForm('بيانات المحطة على كشف الشحن',[['اسم المحطة','name',s.name],['العنوان','address',s.address],['الهاتف','phone',s.phone],['رقم التسجيل','registration_number',s.registration_number||''],['الرقم الضريبي','tax_number',s.tax_number||''],['عبارة أسفل الكشف','invoice_footer',s.invoice_footer||'']],async d=>{await api('/api/station','PUT',d);toast('تم حفظ ترويسة الكشف')},'الشعار الحالي للمحطة يظهر تلقائيًا. أضف أرقام التسجيل والضريبة الرسمية قبل استخدامها في مستند ضريبي.')}));return root};
const oldRefreshBooking31=refreshBookings31;
refreshBookings31=async function(){await oldRefreshBooking31();try{const r=await api('/customer/fleet');if(r.fleet){const root=$('#booking31'),p=panel('حساب الشركة والأسطول','عرض معلومات العضوية والملخص المتاح لحساب الشركة.');add(p,node('h3','',r.fleet.name+' · '+(r.fleet.member_role==='manager'?'مدير أسطول':'سائق')),table([['السيارات','plate_number'],['مركز التكلفة','cost_center'],['النوع','vehicle_type']],r.vehicles));if(r.fleet.member_role==='manager'){if(r.summary?.[0]){const used=Number(r.monthly_usage?.amount_jod||0),cap=Number(r.fleet.monthly_limit_jod||0);p.append(notice('هذا الشهر: '+r.summary[0].sessions+' جلسة · '+fmt(r.summary[0].energy_kwh,2)+' kWh · '+fmt(used,3)+' JOD'+(cap?' من حد تنبيه '+fmt(cap,3)+' JOD (تنبيه فقط، لا يوقف الشحن)':'')))}p.append(button('كشف استهلاك السيارات',async()=>{const xs=await api('/customer/fleet/report');dialog('كشف استهلاك الأسطول · '+r.fleet.name,table([['مركز التكلفة','cost_center'],['السيارة','plate_number'],['الجلسات','sessions'],['الطاقة kWh',x=>fmt(x.energy_kwh,2)],['المبلغ JOD',x=>fmt(x.amount_jod,3)],['جلسات تقديرية','estimated_sessions']],xs))}))}root.prepend(p)}}catch(e){toast(e.message)}};

;

/* ---- update32.js ---- */
;
/* Quarter-hour booking picker, charger selector, and reliable invoice opening. */
(function () {
  const previousEditForm32 = window.editForm;
  const dateString32 = (date) => {
    const y = date.getFullYear();
    const m = String(date.getMonth() + 1).padStart(2, '0');
    const d = String(date.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  };

  window.editForm = function (title, fields, save, message) {
    if (title !== 'حجز موعد شحن' || !Array.isArray(fields) || !fields.some((f) => f[1] === 'starts_at')) {
      return previousEditForm32(title, fields, save, message);
    }

    const firstSlot = new Date(Date.now() + 45 * 60 * 1000);
    firstSlot.setMinutes(Math.ceil(firstSlot.getMinutes() / 15) * 15, 0, 0);
    const times = Array.from({ length: 96 }, (_, i) => {
      const value = `${String(Math.floor(i / 4)).padStart(2, '0')}:${String((i % 4) * 15).padStart(2, '0')}`;
      return [value, value];
    });
    const modified = [];
    for (const f of fields) {
      if (f[1] !== 'starts_at') {
        modified.push(f);
        continue;
      }
      modified.push(['تاريخ الموعد', 'booking_date32', dateString32(firstSlot), 'date']);
      modified.push(['وقت الموعد · كل ربع ساعة', 'booking_time32', `${String(firstSlot.getHours()).padStart(2, '0')}:${String(firstSlot.getMinutes()).padStart(2, '0')}`, 'text', times]);
    }

    const guardedSave = (data) => {
      data.starts_at = `${data.booking_date32}T${data.booking_time32}`;
      delete data.booking_date32;
      delete data.booking_time32;
      return save(data);
    };
    previousEditForm32(title, modified, guardedSave, message ? `${message} وقت الموعد متاح كل 15 دقيقة.` : 'اختر وقت الموعد على رأس الساعة أو ربعها أو نصفها أو إلا ربعها.');
    const date = document.querySelector('#modal [name="booking_date32"]');
    if (date) date.min = dateString32(new Date());
  };

  const previousControl32 = renderers.control;
  renderers.control = async function () {
    const root = await previousControl32();
    const boxes = [...root.querySelectorAll('section.device')];
    const chargers = new Set(boxes.map((box) => box.querySelector('.mono')?.textContent.trim()).filter(Boolean));
    const boxId = (box) => {
      const mono = box.querySelector('.mono')?.textContent.trim();
      if (mono) return mono;
      const heading = box.querySelector('h3')?.textContent.trim();
      return chargers.has(heading) ? heading : '';
    };
    const byId = new Map();
    for (const box of boxes) {
      const id = boxId(box);
      if (!id || byId.has(id)) continue;
      const heading = box.querySelector('h3')?.textContent.trim();
      byId.set(id, heading && heading !== id ? heading : id);
    }
    if (!byId.size) return root;

    let selected = '';
    try { selected = localStorage.getItem('remote-charger-selection32') || ''; } catch (_) {}
    if (!byId.has(selected)) selected = byId.keys().next().value;
    const options = [...byId].map(([id, label]) => [id, `${label} · ${id}`]);
    const picker = panel('اختيار الشاحن', 'اختر الشاحن الذي تريد عرض أوامره ومنافذه.');
    const label = field('الشاحن', 'remote_charger32', selected, 'text', options);
    const select = label.querySelector('select');
    select.setAttribute('aria-label', 'اختر الشاحن للتحكم عن بُعد');
    picker.append(label);

    const applySelection = (id) => {
      for (const box of boxes) {
        box.style.display = boxId(box) === id ? '' : 'none';
      }
      try { localStorage.setItem('remote-charger-selection32', id); } catch (_) {}
    };
    select.addEventListener('change', () => applySelection(select.value));
    root.prepend(picker);
    applySelection(selected);
    return root;
  };

  function openInvoice32(url) {
    const tab = window.open(url, '_blank');
    if (tab) {
      try { tab.opener = null; } catch (_) {}
    } else {
      window.location.assign(url);
    }
  }
  window.invoice = (id) => openInvoice32('/api/invoices/' + encodeURIComponent(id) + '/print');
  window.customerInvoice09 = (id) => openInvoice32('/customer/invoices/' + encodeURIComponent(id) + '/print');
})();

;

/* ---- update33.js ---- */
;
/* Station-wide charger picker and dynamic OCPP configuration editor. */
(function () {
  const priorControl = renderers.control;

  renderers.control = async function () {
    const root = await priorControl();
    const [equipment, state, sessions] = await Promise.all([
      api('/api/equipment'),
      api('/api/control'),
      api('/api/sessions?status=active&limit=200')
    ]);
    const chargers = equipment.filter((row) => !String(row.id).startsWith('BILL_TEST_'));
    if (!chargers.length) return root;

    const ids = new Set(chargers.map((row) => String(row.id)));
    const cards = [...root.querySelectorAll('section.device')];
    const identify = (card) => {
      const mono = card.querySelector('.mono')?.textContent.trim();
      if (mono && ids.has(mono)) return mono;
      const heading = card.querySelector('h3')?.textContent.trim();
      return ids.has(heading) ? heading : '';
    };
    root.querySelectorAll('select[name="remote_charger32"]').forEach((select) => select.closest('.panel')?.remove());

    const connected = new Set((state.connections || [])
      .filter((row) => row.connected)
      .map((row) => String(row.id)));
    let selected = '';
    try { selected = localStorage.getItem('remote-charger-selection33') || ''; } catch (_) {}
    if (!ids.has(selected)) selected = String(chargers[0].id);

    const picker = panel('اختيار الشاحن', 'اختر الماكينة من القائمة؛ ستظهر أوامرها وإعداداتها فقط.');
    const label = node('label', '', 'الشاحن المطلوب');
    const select = node('select', 'control-charger-select');
    select.name = 'remote_charger33';
    select.setAttribute('aria-label', 'اختيار الشاحن للتحكم');
    for (const charger of chargers) {
      const id = String(charger.id);
      const option = node('option', '', `${charger.display_name || id} · ${connected.has(id) ? 'متصل' : 'غير متصل'} · ${id}`);
      option.value = id;
      select.append(option);
    }
    select.value = selected;
    label.append(select);
    picker.append(label);

    const settings = panel('إعدادات الشاحن', 'اقرأ الإعدادات التي يدعمها هذا الشاحن. ستظهر القيم القابلة للتعديل فقط كما أعلنها الجهاز عبر OCPP.');
    const status = node('p', 'muted', 'لم تُقرأ إعدادات هذا الشاحن بعد.');
    const actions = node('div', 'section-actions');
    const chargerUrl = (id, suffix) => '/api/control/' + encodeURIComponent(id) + suffix;

    const readButton = button('قراءة إعدادات الشاحن', async () => {
      try {
        await api(chargerUrl(selected, '/configuration'), 'POST', {
          command_id: crypto.randomUUID(), keys: null
        });
        status.textContent = 'أُرسل طلب القراءة. انتظر استجابة الشاحن ثم اختر «عرض آخر قراءة».';
        toast('أُرسل طلب قراءة الإعدادات');
      } catch (e) { toast(e.message); }
    });
    const showButton = button('عرض آخر قراءة', async () => {
      try {
        const current = await api('/api/control');
        const latest = (current.commands || [])
          .filter((row) => row.charger_id === selected && row.action === 'get_configuration' && row.result)
          .sort((a, b) => Date.parse(b.finished_at || b.created_at) - Date.parse(a.finished_at || a.created_at))[0];
        if (!latest) {
          status.textContent = 'لا توجد قراءة مكتملة لهذا الشاحن. اطلب قراءة الإعدادات وانتظر رد الجهاز.';
          toast('لا توجد قراءة مكتملة لهذا الشاحن بعد');
          return;
        }
        const rows = (latest.result.configuration_key || []).map((item) => ({
          ...item,
          editable: item.readonly === false && !item.redacted && item.value !== '[hidden]'
        }));
        status.textContent = `آخر قراءة من ${dt(latest.finished_at || latest.created_at)} · ${rows.length} إعداد`;
        if (!rows.length) {
          dialog('إعدادات ' + selected, node('p', '', 'لم يُرجع الشاحن إعدادات قابلة للعرض.'));
          return;
        }
        const settingsView = table([
          ['الإعداد', 'key'],
          ['القيمة الحالية', (row) => row.redacted ? 'محجوبة' : String(row.value ?? '—')],
          ['التعديل', (row) => {
            if (!row.editable) return row.redacted ? 'محمي' : 'قراءة فقط';
            const change = button('تعديل القيمة', async () => {
              try {
                const active = await api('/api/sessions?status=active&limit=200');
                if (active.some((session) => session.charger_id === selected)) {
                  toast('لا يمكن تعديل الإعدادات أثناء وجود جلسة شحن نشطة');
                  return;
                }
                editForm('تعديل إعداد الشاحن', [
                  ['الإعداد', 'setting_key', row.key, 'text'],
                  ['القيمة الجديدة', 'value', String(row.value ?? ''), 'text']
                ], async (data) => {
                  if (!data.value) throw new Error('أدخل قيمة جديدة');
                  if (!confirm(`تأكيد تغيير ${row.key} من ${row.value} إلى ${data.value} على ${selected}؟ قد يرفض الشاحن القيمة أو يطلب إعادة تشغيل.`)) throw new Error('تم إلغاء التغيير');
                  await api(chargerUrl(selected, '/configuration/set'), 'POST', {
                    command_id: crypto.randomUUID(), key: row.key, value: data.value, confirmed: true
                  });
                  toast('أُرسل التغيير؛ راجع سجل الأوامر ثم أعد قراءة الإعدادات للتحقق');
                }, 'لن يظهر زر التعديل إلا للإعدادات التي أعلن الشاحن أنها قابلة للتعديل. يلزم عدم وجود جلسة نشطة.');
                const keyInput = $('#modal [name="setting_key"]');
                if (keyInput) keyInput.readOnly = true;
              } catch (e) { toast(e.message); }
            });
            return change;
          }]
        ], rows);
        settingsView.classList.add('charger-settings-table');
        settingsView.dir = 'rtl';
        const settingsTable = settingsView.querySelector('table');
        if (settingsTable) settingsTable.dir = 'rtl';
        dialog('إعدادات ' + selected, settingsView);
      } catch (e) { toast(e.message); }
    });
    actions.append(readButton, showButton);
    settings.append(status, actions);

    const apply = (id) => {
      selected = id;
      for (const card of cards) card.style.display = identify(card) === id ? '' : 'none';
      status.textContent = `الشاحن المحدد: ${chargers.find((row) => String(row.id) === id)?.display_name || id}. اقرأ الإعدادات لعرض ما يدعمه الجهاز.`;
      try { localStorage.setItem('remote-charger-selection33', id); } catch (_) {}
    };
    select.addEventListener('change', () => apply(select.value));
    root.prepend(settings);
    root.prepend(picker);
    apply(selected);
    return root;
  };
})();

;

/* ---- update42.js ---- */
;
/* Customer portal layout polish; all API and account permissions remain server enforced. */
(function(){
 const prior=refreshCustomer09;
 function compact(){
  if(!customerUser||!['customer','customer_vip'].includes(customerUser.role))return;
  const root=$('#customer-portal09');if(!root)return;
  const main=$('.customer-main');
  const intro=main?.querySelector(':scope > p.muted');if(intro)intro.hidden=true;
  const optional=[];
  for(const panel of root.querySelectorAll('section.panel')){
   const title=panel.querySelector('h2')?.textContent.trim()||'';
   if(['سياراتي','تعرفة الشحن','النقاط والمكافآت','سجل النقاط'].includes(title))optional.push(panel);
   if(['شحنك الآن','جلساتي وفواتيري'].includes(title)){
    const body=panel.querySelector('tbody');if(body&&!body.children.length)panel.remove();
   }
  }
  const profile=main?.querySelector('.customer-profile');
  if(profile&&!profile.closest('details')){
   const wrap=document.createElement('details');wrap.className='customer-extra42 customer-profile-details42';
   const summary=document.createElement('summary');summary.textContent='بيانات الحساب والسيارة';
   profile.parentNode.insertBefore(wrap,profile);wrap.append(summary,profile);
  }
  const fresh=optional.filter(x=>x.isConnected);if(fresh.length&&!fresh.some(x=>x.closest('details.customer-extra42'))){
   const group=document.createElement('details');group.className='customer-extra42';
   const summary=document.createElement('summary');summary.textContent='معلومات وخدمات إضافية';group.append(summary);
   const first=fresh[0];first.parentNode.insertBefore(group,first);for(const item of fresh)group.append(item);
  }
 }
 refreshCustomer09=async function(){const y=window.scrollY;await prior();compact();requestAnimationFrame(()=>window.scrollTo({top:y,behavior:'instant'}));};
 const searchStyle=document.createElement('style');searchStyle.textContent='';
})();

;

/* ---- update43.js ---- */
;
/* Customer portal redesign. QR scanning uses the existing charger QR endpoint and confirmation rules. */
(()=>{
 'use strict';
 const $=s=>document.querySelector(s), UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
 let page='home',stream=null,scanFrame=0;
 const mk=(tag,cls='',text='')=>{const e=document.createElement(tag);if(cls)e.className=cls;if(text!==undefined)e.textContent=text;return e};
 const money=n=>{const v=Number(n);return Number.isFinite(v)?v.toFixed(3):'—'};
 const card=(cls='')=>mk('section','c43-card '+cls);
 const button=(label,fn,cls='')=>{const b=mk('button','c43-button '+cls,label);b.type='button';b.addEventListener('click',fn);return b};
 const put=(parent,...children)=>children.filter(Boolean).forEach(x=>parent.append(x));
 const dt43=value=>{if(!value)return '—';const d=new Date(value);return Number.isNaN(d.getTime())?'—':d.toLocaleString('ar-JO',{dateStyle:'medium',timeStyle:'short'})};
 const liveValue43=(x,digits=1)=>x==null?'—':Number(x).toFixed(digits);
 function elapsed43(seconds){const n=Math.max(0,Number(seconds)||0),h=Math.floor(n/3600),m=Math.floor(n%3600/60);return h?`${h} ساعة و ${m} دقيقة`:`${m} دقيقة`}
 async function showActiveSession43(sessionId){
  try{
   const r=await fetchPortal(),s=(r.active||[]).find(x=>String(x.id)===String(sessionId));
   if(!s){toast('انتهت جلسة الشحن أو لم تعد نشطة.');await render('home',r);return}
   const charger=(r.chargers||[]).find(x=>x.charger_id===s.charger_id&&Number(x.connector_id)===Number(s.connector_id));
   const body=mk('div','c43-confirm c43-live-details');
   const rows=[
    ['رقم الجلسة','#'+s.id],['الشاحن',charger?.display_name||s.charger_id],['الموصل',String(s.connector_id)],
    ['السيارة',s.vehicle_plate||'غير محددة'],['رقم الشاصي',s.vehicle_chassis||'—'],
    ['بدأ الشحن',dt43(s.started_at)],['مدة الشحن',elapsed43(s.elapsed_seconds)],
    ['الطاقة المسلّمة',liveValue43(s.delivered_kwh,3)+' kWh'],
    ['المبلغ الجاري',s.billing?.amount_jod==null?'بانتظار القراءة والتسعير':money(s.billing.amount_jod)+' د.أ'],
    ['آخر قراءة',dt43(s.billing?.through||s.telemetry?.energy_wh?.sampled_at)],
    ['قدرة الشحن',liveValue43(s.telemetry?.power_kw?.value,2)+' kW'],
    ['نسبة البطارية',liveValue43(s.telemetry?.soc_percent?.value,0)+'%'],
    ['التيار',liveValue43(s.telemetry?.current_a?.value,1)+' A'],['الجهد',liveValue43(s.telemetry?.voltage_v?.value,1)+' V']
   ];
   rows.forEach(([label,value])=>{const row=mk('div','c43-accountrow');put(row,mk('small','',label),mk('strong','',value));body.append(row)});
   if(window.sessionHeat97)body.append(window.sessionHeat97(s));
   body.append(mk('small','c43-hint','المبلغ والطاقة قراءات جارية وقد تتحدث أثناء الشحن.'));
   const stop=button('إيقاف الشحن',async()=>{if(!confirm('تأكيد إرسال طلب إيقاف الشحن؟'))return;stop.disabled=true;try{await api('/customer/sessions/'+s.id+'/stop','POST',{command_id:crypto.randomUUID()});toast('أُرسل طلب الإيقاف؛ انتظر تأكيد الشاحن.');dialogClose43();await render('home')}catch(e){toast(e.message);stop.disabled=false}},'c43-stop c43-primary');
   const refresh=button('تحديث المعلومات',async()=>{dialogClose43();await showActiveSession43(s.id)},'c43-textbtn');
   put(body,refresh,stop);dialog('متابعة الشحن · جلسة #'+s.id,body)
  }catch(e){toast(e.message||'تعذر تحميل معلومات جلسة الشحن')}
 }
 function stopStream(){if(scanFrame)cancelAnimationFrame(scanFrame);scanFrame=0;if(stream){stream.getTracks().forEach(t=>t.stop());stream=null}}
 function topbar(){const h=mk('header','c43-top');const brand=mk('div','c43-brand');const logo=mk('img');logo.src='/brand-logo.png';logo.alt='';const title=mk('div','');put(title,mk('strong','', 'الترتوري EV'),mk('small','','AL TARTORY · ELECTRIC MOBILITY'));put(brand,logo,title);put(h,brand,button('خروج',async()=>{try{await api('/auth/customer-logout','POST',{});customerUser=null;location.hash='customer-login';location.reload()}catch(e){toast(e.message)}},'c43-logout'));return h}
 function nav(){const n=mk('nav','c43-nav');[['account','♙','حسابي'],['offers','◇','العروض'],['history','▤','الشحنات'],['home','⌂','الرئيسية']].forEach(([key,icon,label])=>{const b=button('',()=>render(key),'c43-navitem'+(page===key?' active':''));put(b,mk('i','',icon),mk('span','',label));n.append(b)});return n}
 async function fetchPortal(){return api('/customer/portal')}
 async function render(target='home',data=null){page=target;const root=$('#customer-home43');if(!root||!customerUser)return;root.replaceChildren();root.append(topbar());let r=data;try{if(!r)r=await fetchPortal()}catch(e){root.append(mk('p','c43-error',e.message));root.append(nav());return}
  if(target==='home')home(root,r);else if(target==='history')history(root,r);else if(target==='offers')offers(root);else account(root,r);
  root.append(nav());
  const token=sessionStorage.getItem('ev-qr-outlet');if(target==='home'&&token){sessionStorage.removeItem('ev-qr-outlet');showOutlet(token).catch(e=>toast(e.message))}
 }
 function hero(root){const h=mk('section','c43-hero');h.style.backgroundImage="linear-gradient(180deg,rgba(4,10,15,.18),rgba(4,10,15,.18) 43%,#0a1015 100%),url('/station-photo.jpeg')";const weather=mk('div','c43-weather','عمّان　•　محطتك قريبة');const welcome=mk('div','c43-welcome');put(welcome,mk('small','','أهلًا '+(customerUser?.full_name||'')+' 👋'),mk('h1','','مساء الخير، '+((customerUser?.full_name||'').split(/\s+/)[0]||'')+'!'),mk('p','','رحلتك أنظف… وأجمل'));put(h,weather,welcome);root.append(h)}
 function home(root,r){hero(root);const active=card('c43-charge');const current=r.active?.[0];active.dataset.sessionId=current?String(current.id):'';const head=mk('div','c43-heading');put(head,mk('span','c43-bolt','ϟ'),mk('div','',));head.lastChild.append(mk('small','','الشحن'),mk('h2','',r.active.length?'سيارتك قيد الشحن':'لا توجد جلسة نشطة'));put(active,head);
  if(r.active.length){const s=r.active[0];active.append(mk('p','c43-copy','الموصل '+s.connector_id+' · '+(s.vehicle_plate||'السيارة')+(s.vehicle_chassis?' · شاصي '+s.vehicle_chassis:'')));const stats=mk('div','c43-stats'),energy=mk('div','c43-live-energy43',money(s.delivered_kwh)+' kWh'),amount=mk('div','c43-live-amount43',(s.billing?.amount_jod==null?'—':money(s.billing.amount_jod))+' د.أ');energy.dataset.liveEnergy43='';amount.dataset.liveAmount43='';put(stats,energy,amount);active.append(stats);if(window.sessionHeat97)active.append(window.sessionHeat97(s));active.append(button('متابعة الشحن',()=>showActiveSession43(s.id),'c43-stop c43-primary'))}
  else{active.append(mk('p','c43-copy','امسح رمز QR الموجود على الشاحن لبدء الشحن. راجع السيارة والموصل والتعرفة قبل تأكيد التشغيل.'));active.append(button('▦　امسح QR على الشاحن',startScan,'c43-primary'));active.append(mk('small','c43-hint','وجّه كاميرا الهاتف إلى الرمز المثبّت بجانب الموصل.'))}root.append(active);
  const wallet=r.wallets?.[0],w=card('c43-wallet'),details=button('',()=>customerTopups112(),'wallet-topups-trigger112');put(details,mk('small','','رصيد المحفظة · اضغط لعرض سجل الشحن'),mk('strong','c43-balance',money(wallet?.available_jod)+' د.أ'),mk('span','c43-hint',wallet?.held_jod>0?`محجوز مؤقتًا ${money(wallet.held_jod)} د.أ`:'رصيدك المتاح للشحن'));put(w,details,button('＋ شحن الرصيد',()=>toast('لشحن الرصيد، راجع موظف المحطة.')));root.append(w);
  const title=mk('div','c43-sectionhead');put(title,mk('h2','','العروض'),button('عرض الكل ←',()=>render('offers'),'c43-textbtn'));root.append(title);const grid=mk('div','c43-offers');[['％','كاش باك 10٪','على الشحن المسبق','cyan'],['☕','مشروب مجاني','عند الشحن بـ 4 د.أ أو أكثر · 5–11 مساءً','orange'],['🎁','1 دينار هدية','رصيد ترحيبي للحسابات الجديدة','gold']].forEach(([icon,name,desc,color])=>{const o=mk('article','c43-offer '+color);put(o,mk('span','c43-offericon',icon),mk('strong','',name),mk('p','',desc));grid.append(o)});root.append(grid);
  const last=card('c43-last');put(last,mk('strong','','آخر نشاط'),mk('span','c43-copy',r.history?.length?`آخر جلسة شحن رقم ${r.history[0].id}`:'تابع جلساتك وفواتيرك من سجل الشحن'),button('سجل الشحن ←',()=>render('history'),'c43-textbtn'));root.append(last)
 }
 function history(root,r){const h=mk('section','c43-listpage');put(h,mk('h1','','الشحنات والفواتير'),mk('p','c43-copy','جلسات الشحن المسجلة على حسابك'));if(!r.history?.length)h.append(mk('div','c43-card c43-empty','ما في جلسات شحن سابقة.'));(r.history||[]).slice(0,30).forEach(s=>{const c=card('c43-historyrow');put(c,mk('strong','',`جلسة #${s.id}`),mk('span','c43-copy',`${s.vehicle_plate||'السيارة'}${s.vehicle_chassis?' · شاصي '+s.vehicle_chassis:''} · الموصل ${s.connector_id}`),mk('small','c43-hint',`${s.energy_kwh==null?'—':money(s.energy_kwh)} kWh · ${s.amount_jod==null?'بانتظار الحساب':money(s.reviewed_amount??s.amount_jod)+' د.أ'}`),button('عرض الفاتورة',()=>customerInvoice09(s.id),'c43-textbtn'));if(window.sessionHeat97)c.append(window.sessionHeat97(s));h.append(c)});root.append(h)}
 function offers(root){const h=mk('section','c43-listpage');put(h,mk('h1','','عروض المحطة'),mk('p','c43-copy','العروض المتاحة حاليًا في الترتوري EV'));[['％','كاش باك 10٪','عند شحن المحفظة مسبقًا؛ تُضاف المكافأة إلى رصيد الزبون.','cyan'],['☕','مشروب مجاني','اشحن بقيمة 4 د.أ أو أكثر بين الساعة 5 مساءً و11 مساءً واختر مشروبًا غازيًا أو قهوة أو شايًا.','orange'],['🎁','رصيد ترحيبي 1 د.أ','هدية للحساب الجديد بعد تفعيله.','gold']].forEach(([i,t,d,c])=>{const x=card('c43-offerpage '+c);put(x,mk('span','c43-offericon',i),mk('h2','',t),mk('p','c43-copy',d));h.append(x)});root.append(h)}
 function account(root,r){
  const parts=x=>{const m=String(x.plate_number||'').match(/^(\d{1,3})[-–](\d{1,6})$/);return {code:x.plate_code||m?.[1]||'',digits:x.plate_digits||m?.[2]||x.plate_number||''}};
  const h=mk('section','c43-listpage');put(h,mk('h1','','حسابي'),mk('p','c43-copy','معلومات الحساب والسيارات المرتبطة به'));
  const c=card('c43-account');c.append(mk('h2','','معلومات الحساب'));[["الاسم",customerUser.full_name],["رقم الهاتف",customerUser.phone]].forEach(([k,v])=>{const row=mk('div','c43-accountrow');put(row,mk('small','',k),mk('strong','',v||'—'));c.append(row)});c.append(button('تغيير كلمة المرور',()=>passwordDialog(true)));
  const cars=card('c43-account');cars.append(mk('h2','','سياراتي'));
  if(!(r.vehicles||[]).length)cars.append(mk('p','c43-copy','ما في سيارات مرتبطة بحسابك حاليًا.'));
  (r.vehicles||[]).forEach(v=>{const p=parts(v),row=card('c43-historyrow');put(row,mk('strong','',`${p.code?`${p.code}-`:''}${p.digits||'—'}`),mk('span','c43-copy',v.vehicle_type||'نوع السيارة غير مسجل'));if(v.fleet_vehicle)row.append(mk('small','c43-hint','سيارة أسطول؛ تعديلها من إدارة الأسطول.'));else row.append(button('طلب تعديل بيانات السيارة',()=>{const body=mk('div',''),code=mk('input','c43-input'),digits=mk('input','c43-input'),type=mk('input','c43-input');code.placeholder='ترميز السيارة';code.inputMode='numeric';code.maxLength=3;code.pattern='[0-9٠-٩۰-۹]{1,3}';code.value=p.code;digits.placeholder='رقم السيارة';digits.inputMode='numeric';digits.maxLength=6;digits.pattern='[0-9٠-٩۰-۹]{1,6}';digits.value=p.digits;type.placeholder='نوع السيارة وموديلها';type.value=v.vehicle_type||'';put(body,code,digits,type,button('إرسال طلب التعديل',async()=>{try{const x=await api('/customer/vehicle-change-requests','POST',{vehicle_id:Number(v.id),plate_code:code.value,plate_digits:digits.value,vehicle_type:type.value});dialogClose43();toast('تم إرسال طلب تعديل السيارة للإدارة · رقم الطلب '+x.request_id)}catch(e){toast(e.message)}},'c43-primary'));dialog('طلب تعديل بيانات السيارة',body)}));cars.append(row)});
  cars.append(button('＋ إضافة سيارة',async()=>{const body=mk('div','');const code=mk('input','c43-input'),digits=mk('input','c43-input'),type=mk('input','c43-input');code.placeholder='ترميز السيارة (مثال: 11)';code.inputMode='numeric';code.maxLength=3;code.pattern='[0-9٠-٩۰-۹]{1,3}';digits.placeholder='رقم السيارة (مثال: 7764)';digits.inputMode='numeric';digits.maxLength=6;digits.pattern='[0-9٠-٩۰-۹]{1,6}';type.placeholder='نوع السيارة وموديلها';put(body,code,digits,type,button('حفظ',async()=>{try{await api('/customer/vehicles','POST',{plate_code:code.value,plate_digits:digits.value,vehicle_type:type.value});dialogClose43();await render('account')}catch(e){toast(e.message)}},'c43-primary'));dialog('إضافة سيارة',body)}));put(h,c,cars);root.append(h)
 }
 function dialogClose43(){const d=$('#modal');if(d?.open)d.close()}
 function parseToken(raw){const m=String(raw||'').match(/[?#&]charge=([0-9a-f-]{36})/i);if(m)return m[1];const u=String(raw||'').trim();return UUID.test(u)?u:null}
 async function startScan(){if(!navigator.mediaDevices?.getUserMedia){toast('المتصفح لا يتيح الكاميرا؛ امسح QR بكاميرا الهاتف لفتح الرابط.');return}if(typeof window.jsQR!=='function'){toast('قارئ QR غير جاهز؛ أعد تحميل الصفحة.');return}const box=mk('div','c43-scanbox'),video=mk('video','c43-video'),hint=mk('p','c43-copy','وجّه الكاميرا نحو QR الموجود على الشاحن');video.setAttribute('playsinline','');put(box,video,hint,button('إغلاق',()=>{stopStream();dialogClose43()}));dialog('امسح رمز QR',box);try{stream=await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'}},audio:false});video.srcObject=stream;await video.play();const canvas=document.createElement('canvas'),ctx=canvas.getContext('2d',{willReadFrequently:true});const scan=()=>{if(!stream)return;if(video.readyState>=2){canvas.width=video.videoWidth;canvas.height=video.videoHeight;ctx.drawImage(video,0,0);const im=ctx.getImageData(0,0,canvas.width,canvas.height),code=window.jsQR(im.data,im.width,im.height);if(code){const raw=String(code.data||'').trim();hint.textContent='تمت قراءة الرمز، جارٍ التحقق من الشاحن...';stopStream();dialogClose43();api('/customer/qr-scan','POST',{code:raw}).then(x=>showOutlet(x.token)).catch(e=>toast(e.message||'رمز الشاحن غير مسجل.'));return}}scanFrame=requestAnimationFrame(scan)};scan()}catch(e){stopStream();dialogClose43();toast('تعذر فتح الكاميرا. تأكد من السماح بالوصول إليها أو امسح الرمز بكاميرا الهاتف.') }}
 async function showOutlet(token){const [outlet,r]=await Promise.all([api('/customer/qr/'+token),fetchPortal()]);const body=mk('div','c43-confirm');put(body,mk('p','c43-copy','تأكد من المنفذ والسيارة قبل إرسال أمر التشغيل.'),mk('h3','',`${outlet.display_name} · الموصل ${outlet.connector_id}`),mk('p','c43-hint',`حالة المنفذ: ${outlet.status}`));const select=mk('select','c43-input');select.append(new Option('اختر سيارتك المسجلة',''));(r.vehicles||[]).forEach(v=>select.append(new Option(`${v.plate_code||''}${v.plate_code?'-':''}${v.plate_digits||v.plate_number} · ${v.vehicle_type}${v.fleet_vehicle?' · سيارة أسطول':''}`,String(v.id))));put(body,select,button('طلب بدء الشحن',async()=>{if(!select.value){toast('اختر سيارتك أولًا.');return}try{const reply=await api('/customer/qr/'+token+'/start','POST',{request_id:crypto.randomUUID(),vehicle_id:Number(select.value)});dialogClose43();toast('تم إرسال طلب التشغيل. انتظر تأكيد الشاحن وظهور الجلسة.');sessionStorage.removeItem('ev-qr-outlet');await render('home')}catch(e){toast(e.message)}},'c43-primary'));dialog('تأكيد تشغيل الشاحن',body)}
 const enterBefore43=enterCustomer;
 enterCustomer=async function(){await enterBefore43();const main=$('.customer-main');if(!main)return;let root=$('#customer-home43');if(!root){root=mk('div','');root.id='customer-home43';main.prepend(root)}await render('home')};
 let customerPollBusy43=false;
 async function refreshCustomerLive43(){
  const root=$('#customer-home43'),charge=root?.querySelector('.c43-charge');
  if(customerPollBusy43||document.hidden||page!=='home'||!customerUser||!charge||$('#modal')?.open)return;
  customerPollBusy43=true;
  try{
   const data=await fetchPortal(),current=data.active?.[0],shown=charge.dataset.sessionId||'',latest=current?String(current.id):'';
   if(latest!==shown){const y=window.scrollY;await render('home',data);requestAnimationFrame(()=>window.scrollTo(0,y));return;}
   if(!current)return;
   if(window.refreshSessionHeat97)window.refreshSessionHeat97(charge,current);
   const energy=charge.querySelector('[data-live-energy43]'),amount=charge.querySelector('[data-live-amount43]');
   if(energy)energy.textContent=money(current.delivered_kwh)+' kWh';
   if(amount)amount.textContent=(current.billing?.amount_jod==null?'—':money(current.billing.amount_jod))+' د.أ';
  }catch(e){/* Keep the last displayed reading; the next poll retries. */}
  finally{customerPollBusy43=false}
 }
 setInterval(refreshCustomerLive43,10000);
 $('#modal')?.addEventListener('close',stopStream);
 window.addEventListener('beforeunload',stopStream);
})();

;

/* ---- update44.js ---- */
;
/* Update 44: customer notices, account change requests, products and owner controls. */
(()=>{
 'use strict';
 const $=s=>document.querySelector(s), mk=(tag,cls='',text='')=>{const e=document.createElement(tag);if(cls)e.className=cls;if(text!==undefined)e.textContent=text;return e};
 const safe=(v)=>String(v??'');
 const cbtn=(text,fn,cls='c44-btn')=>{const b=mk('button',cls,text);b.type='button';b.addEventListener('click',fn);return b};
 const field=(label,name,value,type='text')=>{const l=mk('label','c44-field');l.append(mk('span','',label));let i;if(type==='textarea'){i=mk('textarea','c44-input');i.rows=3}else{i=mk('input','c44-input');i.type=type}i.name=name;if(type==='checkbox'){i.checked=value===true||value==='true'||value==='on';i.value='on'}else i.value=safe(value);l.append(i);return l};
 const err=e=>toast(e?.message||'تعذر تنفيذ الطلب');
 let customerFeaturePage=null,customerViewSig='',c44Observer=null;
 function closeModal(){const d=$('#modal');if(d?.open)d.close()}
 async function sendForm(title,fields,callback,description=''){
  const body=mk('form','c44-form');body.addEventListener('submit',async e=>{e.preventDefault();const b=body.querySelector('[type=submit]');b.disabled=true;try{const data=Object.fromEntries(new FormData(body));await callback(data);closeModal()}catch(x){err(x)}finally{b.disabled=false}});
  if(description)body.append(mk('p','muted',description));fields.forEach(f=>body.append(field(...f)));
  const submit=mk('button','primary','حفظ');submit.type='submit';body.append(submit);dialog(title,body);
 }
 function customerNav(root){const nav=root.querySelector('.c43-nav');if(!nav)return;
  for(const [key,label,icon] of [['products','المنتجات','▣'],['announcements','الإشعارات','♧']]){
   let b=nav.querySelector(`[data-c44="${key}"]`);if(!b){b=cbtn('',()=>showCustomerPage(key),'c43-navitem');b.dataset.c44=key;b.append(mk('i','',icon),mk('span','',label));nav.append(b)}
  }
  nav.classList.add('c44-nav');const feature=root.querySelector('.c44-page')?.dataset.c44Page;nav.querySelectorAll('.c44-navitem').forEach(x=>x.classList.toggle('active',feature?x.dataset.c44===feature:!!x.classList.contains('active')));
 }
 function customerTop(root){if(root.querySelector('.c44-topnotice'))return;const top=root.querySelector('.c43-top');if(top){const n=cbtn('♧',()=>showCustomerPage('announcements'),'c44-topnotice');n.setAttribute('aria-label','الإشعارات');top.append(n)}}
 function customerHomeSection(root){
  const nav=root.querySelector('.c43-nav');if(!nav||root.querySelector('.c44-home-links'))return;
  const box=mk('section','c44-home-links');box.append(mk('h2','','خدمات إضافية'));
  box.append(cbtn('▣　تصفح منتجات المحطة',()=>showCustomerPage('products')));
  box.append(cbtn('♧　إعلانات المحطة',()=>showCustomerPage('announcements')));
  const insertBefore=nav;root.insertBefore(box,insertBefore);
 }
 function pageShell(title,subtitle){const p=mk('section','c43-listpage c44-page');p.append(mk('h1','',title),mk('p','c43-copy',subtitle));return p}
 async function showCustomerPage(which){
  customerFeaturePage=which;const root=$('#customer-home43');if(!root)return;
  const top=root.querySelector('.c43-top'),nav=root.querySelector('.c43-nav');root.replaceChildren();if(top)root.append(top);
  const content=pageShell(which==='products'?'منتجات المحطة':'إعلانات المحطة',which==='products'?'تعرّف على المنتجات المتوفرة في محطة الترتوري.':'آخر الأخبار والعروض المرسلة من المحطة.');content.dataset.c44Page=which;root.append(content);if(nav)root.append(nav);customerNav(root);
  if(which==='products')await loadCustomerProducts(content);else await loadCustomerAnnouncements(content);
 }
 async function loadCustomerProducts(root){
  try{const rows=await api('/customer/products');if(!rows.length){root.append(mk('div','c44-empty','لا توجد منتجات معروضة حاليًا.'));return}
   const grid=mk('div','c44-catalog');for(const p of rows){const card=mk('article','c44-product');card.append(mk('span','c44-product-icon','✦'),mk('h2','',p.name));if(p.description)card.append(mk('p','c43-copy',p.description));card.append(mk('strong','c44-price',p.price_jod==null?'متوفر في المحطة':Number(p.price_jod).toFixed(3)+' د.أ'));grid.append(card)}root.append(grid)
  }catch(e){root.append(mk('p','c43-error',e.message))}
 }
 async function loadCustomerAnnouncements(root){
  const key=await api('/customer/push-key').catch(()=>({enabled:false}));
  const notice=mk('div','c44-notice',key.enabled?'فعّل إشعارات المتصفح ليصلك إعلان المحطة حتى عندما لا تكون الصفحة مفتوحة.':'إشعارات المتصفح غير مهيأة على الخادم حاليًا.');root.append(notice);
  if(key.enabled)root.append(cbtn(Notification.permission==='granted'?'تحديث اشتراك الإشعارات':'تفعيل إشعارات المحطة',()=>enablePush(key.public_key), 'c44-btn c44-primary'));
  try{const rows=await api('/customer/announcements');if(!rows.length){root.append(mk('div','c44-empty','ما في إعلانات جديدة حاليًا.'));return}
   for(const n of rows){const card=mk('article','c44-announcement');card.append(mk('small','',new Date(n.sent_at).toLocaleString('ar-JO')),mk('h2','',n.title),mk('p','c43-copy',n.body));if(!n.read)card.append(cbtn('تمت القراءة',async()=>{await api(`/customer/announcements/${n.id}/read`,'POST',{});card.classList.add('read');toast('تم تحديث حالة الإعلان')},'c44-btn'));root.append(card)}
  }catch(e){root.append(mk('p','c43-error',e.message))}
 }
 function b64urlBytes(s){const pad='='.repeat((4-s.length%4)%4);return Uint8Array.from(atob(s.replace(/-/g,'+').replace(/_/g,'/')+pad),c=>c.charCodeAt(0))}
 async function enablePush(publicKey){
  if(!('serviceWorker' in navigator)||!('PushManager' in window)||!('Notification' in window)){toast('هذا المتصفح لا يدعم إشعارات الموقع.');return}
  const permission=await Notification.requestPermission();if(permission!=='granted'){toast('لم يتم السماح بالإشعارات من إعدادات المتصفح.');return}
  try{const reg=await navigator.serviceWorker.register('/sw.js');let sub=await reg.pushManager.getSubscription();if(!sub)sub=await reg.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:b64urlBytes(publicKey)});await api('/customer/push-subscriptions','POST',sub.toJSON());toast('تم تفعيل إشعارات محطة الترتوري')}
  catch(e){err(e)}
 }
 async function profileRequest(){
  const me=customerUser||{},body=mk('form','c44-form');body.append(mk('p','muted','هذا الطلب خاص باسم الحساب ورقم الهاتف. لتعديل سيارة، استخدم زر التعديل بجانبها في قسم سياراتي.'));
  for(const [label,name] of [['الاسم الكامل','full_name'],['رقم الهاتف','phone']])body.append(field(label,name,me[name]||'',name==='phone'?'tel':'text'));
  body.addEventListener('submit',async e=>{e.preventDefault();const b=body.querySelector('[type=submit]');b.disabled=true;try{const data=Object.fromEntries(new FormData(body));const r=await api('/customer/profile-change-requests','POST',data);toast('وصل طلب تعديل معلومات الحساب للإدارة، رقم '+r.request_id);closeModal()}catch(x){err(x)}finally{b.disabled=false}});const send=mk('button','primary','إرسال طلب تعديل الحساب');send.type='submit';body.append(send);dialog('طلب تعديل معلومات الحساب',body)
 }
 async function myProfileRequests(){try{const rows=await api('/customer/profile-change-requests');const box=mk('div','c44-requests');if(!rows.length)box.append(mk('p','muted','لا توجد طلبات تعديل سابقة.'));for(const r of rows){const c=mk('article','c44-announcement');c.append(mk('strong','',`طلب #${r.id} · ${r.status==='pending'?'قيد المراجعة':r.status==='approved'?'تمت الموافقة':'مرفوض'}`));c.append(mk('pre','c44-pre',JSON.stringify(r.changes,null,2)));if(r.review_note)c.append(mk('p','c43-copy',r.review_note));box.append(c)}dialog('طلبات تعديل الحساب والسيارات',box)}catch(e){err(e)}}
 function enhanceCustomer(){const root=$('#customer-home43');if(!root||!customerUser)return;if(!c44Observer){c44Observer=new MutationObserver(()=>enhanceCustomer());c44Observer.observe(root,{childList:true,subtree:true})}customerNav(root);customerTop(root);
  const sig=root.querySelector('.c43-navitem.active span')?.textContent||root.querySelector('.c44-page')?.dataset.c44Page||'home';
  if(sig!==customerViewSig){customerViewSig=sig;customerFeaturePage=null}
  if(root.querySelector('.c44-page'))return;
  if(sig==='حسابي'&&!root.querySelector('.c44-profile-buttons')){
   const btns=mk('div','c44-profile-buttons');btns.append(cbtn('طلب تعديل معلومات الحساب',profileRequest));btns.append(cbtn('متابعة طلبات تعديل الحساب',myProfileRequests));const account=root.querySelector('.c43-listpage');if(account)account.append(btns)
  }
  const homeOffers=root.querySelector('.c43-offers');if(homeOffers&&!homeOffers.dataset.c44Dynamic){homeOffers.dataset.c44Dynamic='loading';api('/customer/offers').then(result=>{if(!homeOffers.isConnected)return;homeOffers.replaceChildren();for(const o of result.offers.filter(x=>x.enabled)){const color=o.kind==='drink'?'orange':o.kind==='cashback'?'cyan':'gold',icon=o.kind==='drink'?'☕':o.kind==='cashback'?'％':'🎁',card=mk('article','c43-offer '+color);card.append(mk('span','c43-offericon',icon),mk('strong','',o.title),mk('p','',o.description));homeOffers.append(card)}homeOffers.dataset.c44Dynamic='done'}).catch(()=>{homeOffers.dataset.c44Dynamic='failed'})}
  const offers=root.querySelector('.c43-listpage h1');if(offers?.textContent==='عروض المحطة'&&!offers.parentElement.dataset.c44Dynamic){offers.parentElement.dataset.c44Dynamic='loading';api('/customer/offers').then(result=>{if(!offers.isConnected)return;const parent=offers.parentElement;parent.querySelectorAll('.c43-offerpage').forEach(e=>e.remove());const grid=mk('div','c44-dynamic-offers');for(const o of result.offers.filter(x=>x.enabled)){const c=mk('article','c44-product');c.append(mk('span','c44-product-icon',o.kind==='drink'?'☕':o.kind==='cashback'?'٪':'🎁'),mk('h2','',o.title),mk('p','c43-copy',o.description));grid.append(c)}parent.append(grid);parent.dataset.c44Dynamic='done'}).catch(()=>{offers.parentElement.dataset.c44Dynamic='failed'})}
 }
 const oldEnter44=enterCustomer;enterCustomer=async function(){await oldEnter44();customerViewSig='';enhanceCustomer()};

 async function renderProducts44(){const rows=await api('/api/products'),root=node('div');root.append(notice('أضف المنتجات التي تريد عرضها للزبائن. الأسعار المعروضة تعريفية؛ لا يوجد بيع أو دفع إلكتروني من هذه الصفحة.'));root.append(button('＋ إضافة منتج',()=>sendForm('إضافة منتج',[['اسم المنتج','name','','text'],['الوصف','description','','textarea'],['السعر بالدينار (اتركه فارغًا إذا غير محدد)','price_jod','','number'],['متاح للعرض','available',true,'checkbox'],['ترتيب العرض','sort_order',0,'number']],async d=>{await api('/api/products','POST',{...d,price_jod:d.price_jod===''?null:Number(d.price_jod),available:Boolean(d.available),sort_order:Number(d.sort_order)});await load()}),'primary'));
  if(!rows.length){root.append(empty('ما أضفت منتجات بعد','استخدم زر إضافة منتج لإظهاره للزبائن.'));return root}
  root.append(table([['المنتج','name'],['الوصف','description'],['السعر',p=>p.price_jod==null?'—':Number(p.price_jod).toFixed(3)],['الحالة',p=>p.available?'متاح':'مخفي'],['إجراء',p=>button('تعديل',()=>sendForm('تعديل المنتج',[['اسم المنتج','name',p.name,'text'],['الوصف','description',p.description,'textarea'],['السعر بالدينار','price_jod',p.price_jod??'','number'],['متاح للعرض','available',p.available,'checkbox'],['ترتيب العرض','sort_order',p.sort_order,'number']],async d=>{await api('/api/products/'+p.id,'PUT',{...d,price_jod:d.price_jod===''?null:Number(d.price_jod),available:Boolean(d.available),sort_order:Number(d.sort_order)});await load()}))]],rows));return root
 }
 async function renderAnnouncements44(){const rows=await api('/api/announcements'),root=node('div');root.append(notice('ترسل الإعلانات كإشعار للزبائن الذين فعّلوا إشعارات الموقع، وتبقى محفوظة داخل حساباتهم.'));root.append(button('＋ إرسال إعلان للزبائن',()=>sendForm('إرسال إعلان',[['عنوان الإعلان','title','','text'],['نص الإعلان','body','','textarea']],async d=>{const result=await api('/api/announcements','POST',d);toast(`تم إرسال الإعلان إلى ${result.sent} اشتراك من أصل ${result.subscribers}`);await load()},'تأكد من النص قبل الإرسال؛ سيظهر مباشرة للزبائن المشتركين.'),'primary'));
  if(!rows.length)root.append(empty('لا توجد إعلانات مرسلة'));else root.append(table([['العنوان','title'],['النص','body'],['وقت الإرسال',r=>new Date(r.sent_at).toLocaleString('ar-JO')],['محاولات الإرسال','push_attempted'],['تم الإرسال','push_sent'],['إعادة الإرسال',r=>button('إعادة إرسال الإشعار',async()=>{if(!confirm('إعادة إرسال إشعار «'+r.title+'» للمشتركين؟'))return;const x=await api('/api/announcements/'+r.id+'/resend','POST',{});toast('وصل إلى '+x.sent+' اشتراك');await load()})],['حذف',r=>button('حذف الإعلان',async()=>{if(!confirm('حذف الإعلان «'+r.title+'» من حسابات الزبائن؟'))return;await api('/api/announcements/'+r.id,'DELETE');toast('تم حذف الإعلان');await load()})]],rows));return root
 }
 async function renderProfileRequests44(){const rows=await api('/api/profile-change-requests?status=pending'),root=node('div');root.append(notice('تعديل بيانات الزبون لا يتم إلا بعد موافقتك.'));if(!rows.length){root.append(empty('لا توجد طلبات تعديل معلّقة'));return root}
  for(const r of rows){const changes=r.changes||{},isVehicle=!!changes.vehicle_id,card=panel(`${r.full_name} · ${r.phone}`,`${isVehicle?'طلب تعديل سيارة':'طلب تعديل الحساب'} · #${r.id} · ${new Date(r.requested_at).toLocaleString('ar-JO')}`);if(isVehicle)card.append(node('p','muted',`السيارة الحالية: ${r.current_vehicle_code?`${r.current_vehicle_code}-${r.current_vehicle_digits}`:r.current_vehicle_plate||'—'} · المطلوب: ${changes.plate_code}-${changes.plate_digits} · ${changes.vehicle_type}`));const pre=node('pre','c44-pre',JSON.stringify(changes,null,2));card.append(pre,button('موافقة على التعديلات',async()=>{if(!confirm('تأكيد الموافقة على تعديل بيانات '+r.full_name+'؟'))return;try{await api(`/api/profile-change-requests/${r.id}/review`,'POST',{status:'approved',note:''});toast('تمت الموافقة');await load()}catch(e){err(e)}},'primary'),button('رفض الطلب',async()=>{const note=prompt('سبب الرفض (اختياري):')||'';try{await api(`/api/profile-change-requests/${r.id}/review`,'POST',{status:'rejected',note});toast('تم رفض الطلب');await load()}catch(e){err(e)}}));root.append(card)}return root
 }
 pages.products44=['المنتجات','▣','منتجات المحطة','إدارة المنتجات التي تظهر في واجهة الزبون.'];renderers.products44=renderProducts44;
 pages.announcements44=['إعلانات الزبائن','♧','الإشعارات','إرسال إعلان ومتابعة وصوله للزبائن المشتركين.'];renderers.announcements44=renderAnnouncements44;
 pages.profileRequests44=['طلبات تعديل الحساب','♙','مراجعة الحسابات','طلبات تغيير بيانات الزبائن بانتظار موافقتك.'];renderers.profileRequests44=renderProfileRequests44;
 for(const [key,label,icon] of [['products44','المنتجات','▣'],['announcements44','إعلانات الزبائن','♧'],['profileRequests44','طلبات تعديل الحساب','♙']]){
  const a=document.createElement('a');a.href='#'+key;a.className='nav-item c44-admin-link';a.dataset.page=key;a.append(mk('span','nav-icon',icon),mk('span','',label));a.addEventListener('click',()=>{$('#sidebar').classList.remove('open');$('#menu-button').setAttribute('aria-expanded','false')});$('#navigation').append(a)
 }
 const oldLoad44=load;load=async function(quiet=false){const isOwner=user?.role==='owner';document.querySelectorAll('.c44-admin-link').forEach(a=>a.hidden=!isOwner);if(['products44','announcements44','profileRequests44'].includes(location.hash.slice(1))&&!isOwner){location.hash='overview';return oldLoad44(quiet)}return oldLoad44(quiet)};
})();

;

/* ---- update45.js ---- */
;
/* Update 45: persistent auth boot, grouped management navigation, shared staff discovery tabs. */
(()=>{
 'use strict';
 const $=s=>document.querySelector(s), mk=(tag,cls='',text='')=>{const e=document.createElement(tag);if(cls)e.className=cls;if(text!==undefined)e.textContent=text;return e};
 const PUBLIC_TABS=['offers45','products45','announcements45'];
 const names={offers45:'العروض',products45:'المنتجات',announcements45:'الإعلانات'};

 // Avoid flashing the login form during the cookie/session check on reload.
 const bootBefore45=registrationPageBoot;
 registrationPageBoot=async function(){
  try{return await bootBefore45()}
  finally{document.documentElement.classList.remove('auth-pending45')}
 };

 // Keep the account page/tab that was open when the customer refreshed.
 document.addEventListener('click',e=>{
  const b=e.target.closest('#customer-home43 .c43-navitem'); if(!b)return;
  const key=b.dataset.c44||({'الرئيسية':'home','حسابي':'account','العروض':'offers','الشحنات':'history'}[b.querySelector('span')?.textContent.trim()]);
  if(key)sessionStorage.setItem('ev-customer-tab45',key);
 },true);
 const previousEnter45=enterCustomer;
 enterCustomer=async function(){
  await previousEnter45();
  if(staffPerson19){mountStaffNav45();return}
  const key=sessionStorage.getItem('ev-customer-tab45');
  if(key&&key!=='home'){
   const root=$('#customer-home43'),button=root?.querySelector(`.c43-navitem[data-c44="${CSS.escape(key)}"]`)||[...(root?.querySelectorAll('.c43-navitem')||[])].find(x=>x.querySelector('span')?.textContent.trim()===({account:'حسابي',offers:'العروض',history:'الشحنات'}[key]));
   if(button)button.click();
  }
 };

 // Group existing owner links without replacing their handlers or role checks.
 function groupOwnerNav(){
  const nav=$('#navigation'); if(!nav||nav.dataset.grouped45)return;
  const groups=[
   ['نظرة عامة',['overview']],
   ['التشغيل والشواحن',['control','live','monitor','equipment','maintenance','alerts','operations19']],
   ['الزبائن والموظفون',['customers','accounts19','operators','cards','shifts19']],
   ['المالية والتقارير',['orders','tariffs','finance','audit']],
   ['العروض والتواصل',['products44','announcements44']],
   ['إدارة الحسابات والإعدادات',['profileRequests44','settings']]
  ];
  const links=new Map([...nav.querySelectorAll('a[data-page]')].map(a=>[a.dataset.page,a]));
  nav.replaceChildren();
  for(const [title,keys] of groups){
   const members=keys.map(k=>links.get(k)).filter(Boolean); if(!members.length)continue;
   const section=mk('section','nav-group45');section.append(mk('div','nav-group-title45',title));
   members.forEach(a=>section.append(a));nav.append(section);
  }
  // Keep future/unknown links accessible as an additional section.
  const used=new Set(groups.flatMap(x=>x[1]));const remaining=[...links].filter(([k])=>!used.has(k)).map(([,a])=>a);
  if(remaining.length){const section=mk('section','nav-group45');section.append(mk('div','nav-group-title45','أقسام أخرى'));remaining.forEach(a=>section.append(a));nav.append(section)}
  nav.dataset.grouped45='1';
 }

 function mountManagerBottom45(){
  if(window.matchMedia('(min-width: 651px)').matches||$('#manager-bottom45'))return;
  const bar=mk('nav','manager-bottom45');bar.setAttribute('aria-label','تنقل الإدارة');
  for(const [label,key,icon] of [['الرئيسية','overview','⌂'],['التشغيل','operations19','ϟ'],['المالية','finance','▥']]){
   const a=mk('a','manager-bottom-item45');a.href='#'+key;a.append(mk('i','',icon),mk('span','',label));bar.append(a);
  }
  const more=mk('button','manager-bottom-item45','');more.type='button';more.append(mk('i','','☰'),mk('span','','الأقسام'));
  more.addEventListener('click',()=>{const side=$('#sidebar'),open=side.classList.toggle('open');$('#menu-button').setAttribute('aria-expanded',String(open));if(open)side.scrollTop=0});bar.append(more);$('#shell').append(bar);
 }
 function refreshManager45(){groupOwnerNav();mountManagerBottom45()}
 const priorLoad45=load;
 load=async function(quiet=false){refreshManager45();return priorLoad45(quiet)};
 window.addEventListener('resize',()=>{if($('#manager-bottom45'))$('#manager-bottom45').remove();mountManagerBottom45()});
 refreshManager45();

 // Staff share the public offers, products and announcements tabs. These views are read-only.
 function renderRows45(title,subtitle,rows,type){
  const root=mk('section','staff-public45');root.append(mk('h2','',title),mk('p','staff-public-sub45',subtitle));
  if(!rows?.length){root.append(mk('div','staff-public-empty45','لا يوجد محتوى معروض حاليًا.'));return root}
  for(const row of rows){
   const card=mk('article','staff-public-card45');
   if(type==='offer'){
    card.append(mk('span','staff-public-icon45',row.kind==='drink'?'☕':row.kind==='cashback'?'％':'🎁'),mk('h3','',row.title||'عرض المحطة'),mk('p','',row.description||''));
    const timing=row.start_time&&row.end_time?`الوقت ${row.start_time}–${row.end_time}${row.minimum_jod?` · الحد الأدنى ${Number(row.minimum_jod).toFixed(2)} د.أ`:''}`:'';
    if(timing)card.append(mk('small','',timing));
   }else if(type==='product'){
    card.append(mk('span','staff-public-icon45','▣'),mk('h3','',row.name));if(row.description)card.append(mk('p','',row.description));
    if(row.price_jod!=null)card.append(mk('strong','staff-public-price45',Number(row.price_jod).toFixed(3)+' د.أ'));
   }else{
    card.append(mk('small','',row.sent_at?new Date(row.sent_at).toLocaleString('ar-JO'):''),mk('h3','',row.title),mk('p','',row.body));
   }
   root.append(card);
  }
  return root;
 }
 async function staffPublicPage45(tab){
  let data=await api(tab==='offers45'?'/customer/offers':tab==='products45'?'/customer/products':'/customer/announcements');
  if(tab==='offers45')data=(data.offers||[]).filter(x=>x.enabled);
  return renderRows45(names[tab],tab==='offers45'?'العروض الحالية في محطة الترتوري.':'المحتوى الظاهر للزبائن في التطبيق.',data,tab==='offers45'?'offer':tab==='products45'?'product':'announcement');
 }
 async function yardRegistrationPage70(){
  const root=mk('section','staff-public45');root.append(mk('h2','','تفعيل حسابات الزبائن'),mk('p','staff-public-sub45','تحقق من هوية الزبون ورقم الهاتف والسيارة قبل التفعيل.'));
  const result=await api('/staff/customer-registration-requests'),rows=result.items||[];
  if(!rows.length){root.append(mk('div','staff-public-empty45','لا توجد طلبات تسجيل بانتظار التفعيل.'));return root}
  for(const row of rows){
   const card=mk('article','staff-public-card45');card.append(mk('h3','',row.full_name),mk('p','',`الهاتف: ${row.phone}`),mk('p','',`السيارة: ${row.plate_code||'—'}-${row.plate_digits||row.plate_number} · ${row.vehicle_type}`),mk('small','',row.created_at?new Date(row.created_at).toLocaleString('ar-JO'):''));
   const activate=mk('button','primary','تفعيل الحساب بعد التحقق');activate.type='button';
   activate.addEventListener('click',async()=>{if(!confirm(`هل تحققت ميدانيًا من هوية ${row.full_name} ورقم الهاتف ${row.phone}؟`))return;activate.disabled=true;try{const result=await api(`/staff/customer-registration-requests/${row.id}/activate`,'POST',{expected_status:'pending',verified_manually:true,admin_note:'تم التحقق ميدانيًا من موظف الساحة'});toast(result.welcome_bonus_added?`تم تفعيل الحساب وإضافة مكافأة ترحيبية ${result.welcome_bonus_jod} JOD`:'تم تفعيل الحساب');await renderStaff19()}catch(error){toast(error.message);activate.disabled=false}});
   card.append(activate);root.append(card);
  }
  return root;
 }
 function staffTabButton45(tab,label,icon){
  const b=mk('button','staff-tab45'+(staffTab19===tab?' active':''));b.type='button';b.dataset.tab=tab;b.append(mk('i','',icon),mk('span','',label));
  b.addEventListener('click',()=>{staffTab19=tab;sessionStorage.setItem('ev-staff-tab45',tab);renderStaff19()});return b;
 }
 function mountStaffNav45(){
  if(!staffPerson19)return;
  const main=$('.customer-main');if(!main)return;
  let bar=$('#staff-bottom45');if(!bar){bar=mk('nav','staff-bottom45');bar.id='staff-bottom45';bar.setAttribute('aria-label','تنقل الموظف');main.append(bar)}
  bar.replaceChildren();
  const entries=[['dashboard',staffPerson19.role==='accountant'?'المطلوب':'مساحتي','⌂'],['orders','الشحنات','▤'],['shifts','الشفتات','▥']];
  if(staffPerson19.role==='attendant')entries.push(['wallets','الأرصدة','＋']);
  if(staffPerson19.role==='attendant')entries.push(['registrations70','تفعيل الحسابات','♙']);
  if(staffPerson19.role==='attendant')entries.push(['fleetInvoices79','موافقات فواتير الأساطيل','▤']);
  entries.push(['offers45','العروض','◇'],['products45','المنتجات','▣']);
  const visible=entries.slice(0,5);visible.forEach(x=>bar.append(staffTabButton45(...x)));
  const more=mk('button','staff-tab45 staff-more-toggle45','');more.type='button';more.append(mk('i','','•••'),mk('span','','المزيد'));
  const menu=mk('div','staff-more-menu45');menu.hidden=true;
  const additional=[...entries.slice(5),['announcements45','الإعلانات','♧']];
  for(const [tab,label,icon] of additional)menu.append(staffTabButton45(tab,label,icon));
  menu.append(mk('div','staff-more-divider45'));
  const password=mk('button','staff-tab45','');password.type='button';password.append(mk('i','','♙'),mk('span','','تغيير كلمة المرور'));password.addEventListener('click',()=>passwordDialog(true));menu.append(password);
  more.addEventListener('click',()=>{menu.hidden=!menu.hidden;more.classList.toggle('active',!menu.hidden)});
  bar.append(more,menu);
 }
 const priorRenderStaff45=renderStaff19;
 renderStaff19=async function(){
  if(!staffPerson19){return priorRenderStaff45()}
  const selected=sessionStorage.getItem('ev-staff-tab45');
  if(staffTab19==='dashboard'&&selected&&['dashboard','orders','shifts','wallets','registrations70','fleetInvoices79',...PUBLIC_TABS].includes(selected))staffTab19=selected;
  if(staffTab19==='registrations70'){
   if(staffPerson19.role!=='attendant'){staffTab19='dashboard';sessionStorage.removeItem('ev-staff-tab45');await priorRenderStaff45();mountStaffNav45();return}
   if(staffBusy19||document.hidden||$('#modal').open)return;
   staffBusy19=true;
   try{const root=await yardRegistrationPage70();$('#staff-content19')?.replaceChildren(root)}catch(e){$('#staff-content19')?.replaceChildren(mk('p','staff-public-error45',e.message))}finally{staffBusy19=false;mountStaffNav45()}
   return;
  }
  if(PUBLIC_TABS.includes(staffTab19)){
   if(staffBusy19||document.hidden||$('#modal').open)return;
   staffBusy19=true;
   try{const root=await staffPublicPage45(staffTab19);$('#staff-content19')?.replaceChildren(root)}catch(e){$('#staff-content19')?.replaceChildren(mk('p','staff-public-error45',e.message))}finally{staffBusy19=false;mountStaffNav45()}
   return;
  }
  await priorRenderStaff45();mountStaffNav45();
 };
 // The original entry builder runs before this wrapper; restore the active staff tab and mount nav.
 const afterStaffEnter45=enterCustomer;
 enterCustomer=async function(){
  await afterStaffEnter45();
  if(staffPerson19){const saved=sessionStorage.getItem('ev-staff-tab45');if(saved&&['dashboard','orders','shifts','wallets','registrations70','fleetInvoices79',...PUBLIC_TABS].includes(saved)){staffTab19=saved;await renderStaff19()}mountStaffNav45()}
 };
 // Existing legacy tabs stay available to staff through the expanded bottom menu.
 document.addEventListener('click',e=>{if(e.target.closest('#staff-bottom45 .staff-tab45[data-tab]')){const b=e.target.closest('[data-tab]');sessionStorage.setItem('ev-staff-tab45',b.dataset.tab);$('#staff-bottom45 .staff-more-menu45').hidden=true}},true);
 const oldStaffNavCSS=document.createElement('style');oldStaffNavCSS.textContent='';
})();

;

/* ---- update58.js ---- */
;
/* Unified finance navigation and safer day counters. */
(()=>{
 'use strict';
 const $=s=>document.querySelector(s);
 // Keep the old endpoint and renderer, but remove the standalone navigation entry.
 delete pages.monitor;
 $('#navigation [data-page="monitor"]')?.remove();
 for(const key of ['finance','handovers','shifts19'])$('#navigation [data-page="'+key+'"]')?.remove();
 if(!pages.settlement58){pages.settlement58=['الشفتات والتقارير','▥','تسوية المحطة','التقارير المالية وإغلاق الشفت وتسليم النقد في مكان واحد.'];}
 let tab='finance';
 renderers.settlement58=async()=>{
  const root=node('div'),bar=node('div','section-actions settlement-tabs58');
  const choices=[['finance','التقارير المالية'],['shifts19','الشفتات وتسليم النقد']];
  for(const [key,label] of choices){const b=button(label,async()=>{tab=key;load();},tab===key?'primary':'secondary');bar.append(b)}
  root.append(bar);
  const view=await renderers[tab]();root.append(view);return root;
 };
 const settlement=link(pages.settlement58[0],'settlement58','nav-item');settlement.dataset.page='settlement58';add(settlement,node('span','nav-icon',pages.settlement58[1]),node('span','',pages.settlement58[0]));
 const nav=$('#navigation');if(nav){let label=nav.querySelector('.nav-group-title45');if(label){const group=node('section','nav-group45');group.append(node('div','nav-group-title45','الأعمال والتسوية'),settlement);nav.append(group)}else nav.append(settlement)}
 const previousLoad=load;
 load=async function(quiet=false){
  const key=location.hash.slice(1);
  if(key==='monitor'){location.hash='#overview';return}
  if(['finance','handovers','shifts19'].includes(key)){location.hash='#settlement58';return}
  return previousLoad(quiet);
 };
})();

;

/* ---- update59.js ---- */
;
/* Fleet-wide in-page search and searchable member picker. */
(function () {
  const normalize = value => String(value ?? '')
    .toLocaleLowerCase('ar')
    .replace(/[٠-٩]/g, digit => String('٠١٢٣٤٥٦٧٨٩'.indexOf(digit)))
    .replace(/[۰-۹]/g, digit => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(digit)))
    .replace(/[أإآ]/g, 'ا')
    .replace(/ى/g, 'ي')
    .trim();

  window.fleetMemberDialog59 = async function (company) {
    editForm(
      'إضافة عضو للأسطول',
      [
        ['الزبون', 'customer_id', '', 'text', []],
        ['الدور', 'member_role', 'driver', 'text', [['driver', 'سائق'], ['manager', 'مدير أسطول']]]
      ],
      data => api('/api/fleets/' + company.id + '/members', 'POST', {
        customer_id: Number(data.customer_id),
        member_role: data.member_role
      }),
      ''
    );

    const select = $('#modal select[name="customer_id"]');
    const label = select?.closest('label');
    if (!select || !label) return;

    select.required = true;
    const search = node('input');
    search.type = 'search';
    search.className = 'fleet-member-search59';
    search.placeholder = 'ابحث بالاسم أو الهاتف أو لوحة السيارة';
    search.setAttribute('aria-label', search.placeholder);
    search.autocomplete = 'off';
    label.insertBefore(search, select);

    const helper = node('small', 'muted', 'اكتب جزءًا من الاسم أو الرقم أو اللوحة.');
    label.insertBefore(helper, select);

    let request = 0;
    let timer;
    async function loadCustomers(query = '') {
      const seq = ++request;
      select.replaceChildren();
      const placeholder = node('option', '', query ? 'جارٍ البحث...' : 'جارٍ تحميل الزبائن...');
      placeholder.value = '';
      placeholder.selected = true;
      select.append(placeholder);
      try {
        const params = new URLSearchParams({ status: 'approved', limit: '100' });
        if (query.trim()) params.set('q', query.trim());
        const response = await api('/api/customers?' + params);
        if (seq !== request) return;
        const people = Array.isArray(response) ? response : (response.items || []);
        helper.textContent = 'اكتب جزءًا من الاسم أو الرقم أو اللوحة.';
        select.replaceChildren();
        const empty = node('option', '', people.length ? 'اختر الزبون' : 'ما لقينا زبائن مطابقين');
        empty.value = '';
        empty.selected = true;
        select.append(empty);
        for (const person of people) {
          const phone = person.phone ? ' · ' + person.phone : '';
          const plate = person.plate_number || person.vehicle_plate;
          const car = plate ? ' · ' + plate : '';
          const option = node('option', '', person.full_name + phone + car + ' · #' + person.id);
          option.value = person.id;
          select.append(option);
        }
      } catch (error) {
        if (seq !== request) return;
        select.replaceChildren();
        const failed = node('option', '', 'تعذر تحميل الزبائن');
        failed.value = '';
        failed.selected = true;
        select.append(failed);
        helper.textContent = error.message || 'تعذر تحميل الزبائن';
      }
    }

    search.addEventListener('input', () => {
      clearTimeout(timer);
      timer = setTimeout(() => loadCustomers(search.value), 250);
    });
    loadCustomers();
    search.focus();
  };

  const baseFleetRenderer = renderers.fleets;
  if (typeof baseFleetRenderer !== 'function') return;

  renderers.fleets = async function () {
    const root = await baseFleetRenderer();
    const searchPanel = panel('بحث بجميع الأساطيل', 'ابحث عن شركة أو شخص أو سيارة من مكان واحد.');
    searchPanel.classList.add('fleet-search59');

    const controls = node('div', 'fleet-search59-controls');
    const scopeField = field('ابحث في', 'fleet_search_scope', 'all', 'text', [
      ['all', 'كل البيانات'],
      ['person', 'الأشخاص والزبائن'],
      ['vehicle', 'السيارات'],
      ['company', 'الشركات والأساطيل']
    ]);
    const queryField = field('كلمة البحث', 'fleet_search_query', '', 'search');
    const scope = scopeField.querySelector('select');
    const query = queryField.querySelector('input');
    query.placeholder = 'اسم، هاتف، لوحة سيارة، شركة، رقم تسجيل...';
    query.autocomplete = 'off';
    controls.append(scopeField, queryField);
    const hint = node('small', 'muted', 'النتائج تشمل الأساطيل النشطة والمؤرشفة.');
    const results = node('div', 'fleet-search59-results');
    searchPanel.append(controls, hint, results);
    root.prepend(searchPanel);

    let indexPromise = null;
    let sequence = 0;
    let timer;
    async function searchIndex() {
      if (!indexPromise) {
        indexPromise = (async () => {
          const companies = await api('/api/fleets');
          const details = await Promise.all(companies.map(async company => {
            const [members, vehicles] = await Promise.all([
              api('/api/fleets/' + company.id + '/members'),
              api('/api/fleets/' + company.id + '/vehicles')
            ]);
            return { company, members, vehicles };
          }));
          const rows = [];
          for (const { company, members, vehicles } of details) {
            rows.push({
              kind: 'company', kind_label: 'شركة', title: company.name,
              details: [company.phone, company.registration_number, company.tax_number, company.billing_email].filter(Boolean).join(' · ') || '—',
              fleet: company.name, status: company.active ? 'نشطة' : 'مؤرشفة',
              search_text: [company.name, company.phone, company.registration_number, company.tax_number, company.billing_email].join(' ')
            });
            for (const member of members) {
              rows.push({
                kind: 'person', kind_label: 'شخص', title: member.full_name,
                details: [member.phone, member.member_role === 'manager' ? 'مدير أسطول' : 'سائق'].filter(Boolean).join(' · '),
                fleet: company.name, status: member.active ? 'نشط' : 'مؤرشف',
                search_text: [member.full_name, member.phone, member.member_role, company.name].join(' ')
              });
            }
            for (const vehicle of vehicles) {
              rows.push({
                kind: 'vehicle', kind_label: 'سيارة', title: vehicle.plate_number || '—',
                details: [vehicle.vehicle_type, vehicle.full_name, vehicle.cost_center].filter(Boolean).join(' · '),
                fleet: company.name, status: vehicle.active ? 'نشطة' : 'مؤرشفة',
                search_text: [vehicle.plate_number, vehicle.vehicle_type, vehicle.full_name, vehicle.cost_center, company.name].join(' ')
              });
            }
          }
          return rows;
        })().catch(error => {
          indexPromise = null;
          throw error;
        });
      }
      return indexPromise;
    }

    async function runSearch() {
      const seq = ++sequence;
      const value = query.value.trim();
      if (!value) {
        results.replaceChildren();
        hint.textContent = 'النتائج تشمل الأساطيل النشطة والمؤرشفة.';
        return;
      }
      results.replaceChildren(notice('جارٍ البحث في الأساطيل...'));
      try {
        const rows = await searchIndex();
        if (seq !== sequence) return;
        const term = normalize(value);
        const kind = scope.value;
        const matches = rows.filter(row => (kind === 'all' || row.kind === kind) && normalize(row.search_text).includes(term));
        results.replaceChildren();
        if (!matches.length) {
          hint.textContent = 'ما في نتائج مطابقة.';
          results.append(notice('ما لقينا نتائج مطابقة.'));
          return;
        }
        hint.textContent = 'عدد النتائج: ' + matches.length + (matches.length > 100 ? ' · يُعرض أول 100' : '');
        results.append(table([
          ['النوع', 'kind_label'], ['الاسم / اللوحة', 'title'], ['التفاصيل', 'details'],
          ['الأسطول', 'fleet'], ['الحالة', 'status']
        ], matches.slice(0, 100)));
      } catch (error) {
        if (seq !== sequence) return;
        results.replaceChildren(notice('تعذر تنفيذ البحث: ' + (error.message || 'خطأ غير معروف')));
      }
    }

    function scheduleSearch() {
      clearTimeout(timer);
      timer = setTimeout(runSearch, 250);
    }
    query.addEventListener('input', scheduleSearch);
    scope.addEventListener('change', scheduleSearch);
    return root;
  };
})();

;

/* ---- update60.js ---- */
;
/* Searchable vehicle selection when linking a vehicle to a fleet. */
(function () {
  window.fleetVehicleDialog60 = function (company) {
    editForm(
      'ربط سيارة بالشركة',
      [
        ['السيارة', 'vehicle_id', '', 'text', []],
        ['مركز التكلفة', 'cost_center', '', 'text']
      ],
      data => api('/api/fleets/' + company.id + '/vehicles', 'POST', {
        vehicle_id: Number(data.vehicle_id),
        cost_center: data.cost_center || ''
      }),
      ''
    );

    const select = $('#modal select[name="vehicle_id"]');
    const label = select?.closest('label');
    if (!select || !label) return;
    select.required = true;

    const search = node('input');
    search.type = 'search';
    search.className = 'fleet-member-search59';
    search.placeholder = 'ابحث برقم اللوحة أو اسم الزبون أو نوع السيارة';
    search.setAttribute('aria-label', search.placeholder);
    search.autocomplete = 'off';
    label.insertBefore(search, select);
    const helper = node('small', 'muted', 'اكتب جزءًا من اللوحة أو اسم الزبون أو نوع السيارة.');
    label.insertBefore(helper, select);

    let request = 0;
    let timer;
    async function loadVehicles(query = '') {
      const seq = ++request;
      select.replaceChildren();
      const loading = node('option', '', query.trim() ? 'جارٍ البحث...' : 'جارٍ تحميل السيارات...');
      loading.value = '';
      loading.selected = true;
      select.append(loading);
      try {
        const params = new URLSearchParams();
        if (query.trim()) params.set('q', query.trim());
        const rows = await api('/api/fleet-vehicle-options' + (params.toString() ? '?' + params.toString() : ''));
        if (seq !== request) return;
        select.replaceChildren();
        const empty = node('option', '', rows.length ? 'اختر السيارة' : 'ما لقينا سيارات مطابقة');
        empty.value = '';
        empty.selected = true;
        select.append(empty);
        for (const vehicle of rows) {
          const title = [vehicle.plate_number, vehicle.full_name, vehicle.vehicle_type].filter(Boolean).join(' · ');
          const option = node('option', '', title + ' · #' + vehicle.id);
          option.value = vehicle.id;
          select.append(option);
        }
        helper.textContent = rows.length === 500
          ? 'اكتب بحثًا أدق إذا لم تظهر السيارة؛ القائمة تعرض حتى 500 نتيجة.'
          : 'اكتب جزءًا من اللوحة أو اسم الزبون أو نوع السيارة.';
      } catch (error) {
        if (seq !== request) return;
        select.replaceChildren();
        const failed = node('option', '', 'تعذر تحميل السيارات');
        failed.value = '';
        failed.selected = true;
        select.append(failed);
        helper.textContent = error.message || 'تعذر تحميل السيارات';
      }
    }

    search.addEventListener('input', () => {
      clearTimeout(timer);
      timer = setTimeout(() => loadVehicles(search.value), 250);
    });
    loadVehicles();
    search.focus();
  };
})();

;

/* ---- update62.js ---- */
;
/* Visible fleet panel for the redesigned customer portal. */
(function () {
  function isHomePage62(root) {
    return !!root && root.isConnected && !root.querySelector('.c44-page') &&
      root.querySelector('.c43-navitem.active span')?.textContent.trim() === 'الرئيسية';
  }

  async function mountFleet62() {
    const root = document.querySelector('#customer-home43');
    if (!root || typeof customerUser === 'undefined' || !customerUser ||
        (typeof staffPerson19 !== 'undefined' && staffPerson19)) return;
    // Feature pages retain the old Home nav button, so check the actual page too.
    if (!isHomePage62(root)) return;
    if (root.querySelector('.fleet-portal62') || root.dataset.fleetLoading62 === '1') return;
    root.dataset.fleetLoading62 = '1';
    const box = panel('أسطول الشركة', 'معلومات العضوية والمركبات التابعة للأسطول.');
    box.classList.add('fleet-portal62');
    box.append(notice('جارٍ تحميل بيانات الأسطول...'));
    const place = () => {
      if (!isHomePage62(root) || root.querySelector('.fleet-portal62')) return;
      const top = root.querySelector('.c43-top');
      if (top) top.after(box); else root.prepend(box);
    };
    place();
    try {
      const result = await api('/customer/fleet');
      if (!isHomePage62(root)) return;
      if (!box.isConnected) place();
      if (!box.isConnected) return;
      box.replaceChildren();
      if (!result.fleet) {
        box.append(notice('هذا الحساب غير مربوط بعضوية أسطول نشطة. اطلب من الإدارة ربط الحساب وتفعيل العضوية. صلاحيات المدير تظهر عند اختيار رتبة «مدير أسطول».'));
        return;
      }
      const manager = result.fleet.member_role === 'manager';
      box.append(node('h3', '', result.fleet.name + ' · ' + (manager ? 'مدير أسطول' : 'سائق')));
      box.append(table([
        ['السيارة', 'plate_number'], ['السائق / الزبون', 'driver_name'],
        ['النوع', 'vehicle_type'], ['مركز التكلفة', 'cost_center']
      ], result.vehicles || []));
      box.append(node('small', 'muted', 'الاسم هو صاحب حساب الزبون المرتبط بالسيارة.'));
      if (manager) {
        const usage = result.monthly_usage || {};
        box.append(notice('هذا الشهر: ' + Number(usage.sessions || 0) + ' جلسة · ' +
          Number(usage.energy_kwh || 0).toFixed(2) + ' kWh · ' +
          Number(usage.amount_jod || 0).toFixed(3) + ' JOD'));
        box.append(button('كشف استهلاك السيارات', async () => {
          try {
            const rows = await api('/customer/fleet/report');
            dialog('كشف استهلاك الأسطول · ' + result.fleet.name, table([
              ['مركز التكلفة', 'cost_center'], ['السيارة', 'plate_number'], ['السائق', 'driver_name'],
              ['الجلسات', 'sessions'], ['الطاقة kWh', row => fmt(row.energy_kwh, 2)],
              ['المبلغ JOD', row => fmt(row.amount_jod, 3)],
              ['جلسات تقديرية', 'estimated_sessions']
            ], rows));
          } catch (error) { toast(error.message || 'تعذر تحميل كشف الأسطول'); }
        }, 'primary'));
      }
    } catch (error) {
      if (root.isConnected) {
        if (!box.isConnected) place();
        if (box.isConnected) box.replaceChildren(notice('تعذر تحميل بيانات الأسطول: ' + (error.message || 'تحقق من اتصال الحساب.')));
      }
    } finally {
      delete root.dataset.fleetLoading62;
      // A previous request may finish just after the user returns to Home.
      // If that request was discarded during navigation, start a fresh one.
      if (isHomePage62(root) && !root.querySelector('.fleet-portal62')) {
        queueMicrotask(mountFleet62);
      }
    }
  }

  if (typeof enterCustomer === 'function') {
    const previousEnter62 = enterCustomer;
    enterCustomer = async function () {
      await previousEnter62();
      // Customer pages are created after login, so attach the observer now.
      observe62();
      await mountFleet62();
    };
  }
  const observer62 = new MutationObserver(() => {
    // render('home') appends its nav only after the portal request resolves.
    // Observing that final mutation remounts the fleet panel after every return.
    queueMicrotask(mountFleet62);
  });
  function observe62() {
    const root = document.querySelector('#customer-home43');
    if (!root || root.dataset.fleetObserver62 === '1') return;
    root.dataset.fleetObserver62 = '1';
    observer62.observe(root, { childList: true });
    mountFleet62();
  }
  observe62();
  window.addEventListener('load', observe62);
})();

;

/* ---- update65.js ---- */
;
/* Keep invoice navigation in the current browser tab so mobile back works. */
window.invoice = function (id) { window.location.assign('/api/invoices/' + encodeURIComponent(id) + '/print'); };
window.customerInvoice09 = function (id) { window.location.assign('/customer/invoices/' + encodeURIComponent(id) + '/print'); };

;

/* ---- update68.js ---- */
;
/* Update 68: fleet invoice checks, vehicle drivers, feedback and admin actions. */
(()=>{
 'use strict';
 const mk=(tag,cls='',text='')=>{const e=document.createElement(tag);if(cls)e.className=cls;if(text!==undefined)e.textContent=text;return e};
 if(typeof pages!=='undefined'&&typeof renderers!=='undefined'){
  pages.fleetInvoiceQueue68=['موافقات فواتير الأساطيل','▤','تحقق من السيارة قبل إتاحة الفاتورة','طلبات الفواتير التي تنتظر مطابقة لوحة السيارة في الساحة.'];
  renderers.fleetInvoiceQueue68=async()=>{
   const root=node('div'),rows=await api('/api/fleet-invoice-requests?status=pending');
   root.append(notice('افتح تفاصيل الفاتورة، طابق لوحة السيارة ميدانيًا، ثم وافق أو ارفض الطلب. الموافقة تتيح طباعة الكشف للسائق ولا تنقل أي مبلغ للشركة.'));
   if(!rows.length){root.append(empty('لا توجد طلبات فواتير معلّقة'));return root}
   const decision=r=>{const box=node('div');box.append(button('موافقة بعد المطابقة',async()=>{if(!confirm('هل تحققت من رقم لوحة '+r.vehicle_plate+' على السيارة؟'))return;await api('/api/fleet-invoice-requests/'+r.id+'/review','POST',{status:'approved',verified_vehicle:true,note:''});toast('تمت الموافقة على الفاتورة');load()}),button('رفض الطلب',async()=>{const note=prompt('سبب الرفض (اختياري)')||'';await api('/api/fleet-invoice-requests/'+r.id+'/review','POST',{status:'rejected',verified_vehicle:false,note});load()}));return box};
   const cols=[['السائق','driver_name'],['الشركة','company_name'],['اللوحة','vehicle_plate'],['المركبة','vehicle_type'],['وقت الشحن',r=>dt(r.started_at)],['الطاقة',r=>fmt(r.energy_kwh,2)+' kWh'],['المبلغ',r=>r.amount_jod==null?'بانتظار الحساب':fmt(r.amount_jod,3)+' JOD'],['الفاتورة',r=>button('عرض الفاتورة',()=>window.open('/api/invoices/'+r.session_id+'/print','_blank','noopener'))],['القرار',decision]];
   root.append(table(cols,rows));return root
  };
  pages.customerFeedback68=['شكاوى واقتراحات الزبائن','✉','رسائل الزبائن','متابعة الشكاوى والاقتراحات والرد عليها.'];
  renderers.customerFeedback68=async()=>{
   const root=node('div'),rows=await api('/api/customer-feedback');root.append(notice('تظهر للزبون حالة المتابعة والملاحظة التي تكتبها هنا.'));
   if(!rows.length){root.append(empty('لا توجد رسائل من الزبائن'));return root}
   const action=r=>button(r.status==='resolved'?'إعادة فتح للمتابعة':'متابعة / إغلاق',async()=>{const status=r.status==='resolved'?'in_progress':'resolved',note=prompt('ملاحظة تظهر للزبون',r.staff_note||'');if(note===null)return;await api('/api/customer-feedback/'+r.id+'/update','POST',{status,staff_note:note});load()});
   root.append(table([['الزبون','full_name'],['الهاتف','phone'],['النوع',r=>({complaint:'شكوى',suggestion:'اقتراح',other:'أخرى'}[r.kind])],['الرسالة','message'],['الحالة',r=>({new:'جديدة',in_progress:'قيد المتابعة',resolved:'تم الحل'}[r.status])],['ملاحظة الموظف','staff_note'],['تحديث',action]],rows));return root
  };
  pages.customerActivation68=['تفعيل حسابات الزبائن','♙','طلبات التسجيل الجديدة','موافقة مدير الساحة على الحساب بعد التحقق من هوية الزبون.'];
  renderers.customerActivation68=async()=>{
   const root=node('div'),result=await api('/api/customers?status=pending'),rows=result.items||[];root.append(notice('يمكن لمدير الساحة تفعيل الحساب بعد التحقق من الشخص ورقم هاتفه. هذه الشاشة لا تعرض أو تعدّل أرصدة المحافظ.'));
   if(!rows.length){root.append(empty('لا توجد حسابات بانتظار التفعيل'));return root}
   const approve=r=>button('تفعيل بعد التحقق',async()=>{if(!confirm('هل تحققت من الشخص ورقم الهاتف؟'))return;await api('/api/customers/'+r.id+'/review','PUT',{status:'approved',expected_status:'pending',verified_manually:true,admin_note:'تم التحقق ميدانيًا'});toast('تم تفعيل الحساب');load()});
   root.append(table([['الاسم','full_name'],['الهاتف','phone'],['ترميز اللوحة','plate_code'],['رقم السيارة','plate_digits'],['نوع السيارة','vehicle_type'],['تاريخ التسجيل',r=>dt(r.created_at)],['تفعيل',approve]],rows));return root
  };
  for(const [key,label,icon] of [['fleetInvoiceQueue68','موافقات فواتير الأساطيل','▤'],['customerFeedback68','شكاوى واقتراحات الزبائن','✉']]){
   if(document.querySelector('#navigation [data-page="'+key+'"]'))continue;const a=link('',key,'nav-item');a.dataset.page=key;add(a,node('span','nav-icon',icon),node('span','',label));$('#navigation').append(a)
  }
  // Combine customer registration, activation and profile-change queues under one navigation item.
  const customerListRenderer68=renderers.customers;
  const customerActivationRenderer68=renderers.customerActivation68;
  const profileChangeRenderer68=renderers.profileRequests44;
  let accountRequestTab68='registration';
  pages.customers=['طلبات حسابات الزبائن','♙','طلبات الزبائن','التسجيل والتفعيل وطلبات تعديل الحساب في مكان واحد.'];
  renderers.customers=async()=>{
   const root=node('div','account-requests68'),isOwner=user?.role==='owner';
   const tabs=[['registration','طلبات التسجيل والتفعيل']];
   if(isOwner)tabs.push(['profile','طلبات تعديل الحساب']);
   if(!tabs.some(([key])=>key===accountRequestTab68))accountRequestTab68=tabs[0][0];
   const bar=node('div','account-request-tabs68');bar.setAttribute('role','tablist');bar.setAttribute('aria-label','طلبات حسابات الزبائن');
   for(const [key,label] of tabs){const b=button(label,async()=>{accountRequestTab68=key;await load()});b.type='button';b.setAttribute('role','tab');b.setAttribute('aria-selected',String(accountRequestTab68===key));b.classList.toggle('active',accountRequestTab68===key);bar.append(b)}
   root.append(bar);
   const content=accountRequestTab68==='profile'&&isOwner
    ?await profileChangeRenderer68()
    :isOwner?await customerListRenderer68():await customerActivationRenderer68();
   root.append(content);return root
  };
  // These queues now live inside the customer accounts page; remove their separate menu entries.
  document.querySelector('#navigation [data-page="customerActivation68"]')?.remove();
  document.querySelector('#navigation [data-page="profileRequests44"]')?.remove();
  const accountLink=document.querySelector('#navigation [data-page="customers"]');
  if(accountLink){const label=accountLink.querySelectorAll('span')[1];if(label)label.textContent='طلبات حسابات الزبائن'}
  const oldLoad68=load;
  load=async function(quiet=false){
   if(['customerActivation68','profileRequests44'].includes(location.hash.slice(1))){location.hash='customers';return oldLoad68(quiet)}
   return oldLoad68(quiet)
  };
  const refreshInvoiceCount68=async()=>{const a=document.querySelector('#navigation [data-page="fleetInvoiceQueue68"]');if(!a||!user)return;try{const rows=await api('/api/fleet-invoice-requests?status=pending');let badge=a.querySelector('.c68-count');if(rows.length){if(!badge){badge=mk('small','c68-count');a.append(badge)}badge.textContent=String(rows.length)}else badge?.remove()}catch(_){}};
  refreshInvoiceCount68();setInterval(refreshInvoiceCount68,30000);
  // One fleet vehicle management screen; driver always references a registered customer account.
  renderers.fleets=async()=>{
   const root=node('div'),rows=await api('/api/fleets'),intro=panel('حسابات الشركات والأساطيل','الشركة تتابع السيارات والجلسات والفواتير فقط. تكلفة الشحن تبقى على محفظة الزبون الذي بدأ الجلسة.');
   intro.append(button('إضافة شركة',()=>editForm('تسجيل أسطول شركة',[['اسم الشركة','name','','text'],['رقم التسجيل','registration_number','','text'],['الرقم الضريبي','tax_number','','text'],['البريد للفواتير','billing_email','','text'],['الهاتف','phone','','text']],async d=>{await api('/api/fleets','POST',d);load()}),'primary'));root.append(intro);
   const memberAction=r=>button('الأعضاء / إضافة عضو',async()=>{const xs=await api('/api/fleets/'+r.id+'/members'),body=node('div');
    const role=x=>x.active?button('تغيير الرتبة',()=>editForm('تغيير رتبة عضو',[['الرتبة','member_role',x.member_role,'text',[['driver','سائق'],['manager','مدير أسطول']]]],async d=>{await api('/api/fleets/'+r.id+'/members/'+x.customer_id+'/role','PUT',{member_role:d.member_role});load()})):'—';
    const archive=x=>x.active?button('أرشفة',async()=>{if(confirm('أرشفة '+x.full_name+' من الأسطول؟')){await api('/api/fleets/'+r.id+'/members/'+x.customer_id+'/archive','POST',{});load()}}):'—';
    body.append(table([['الاسم','full_name'],['الهاتف','phone'],['الرتبة',x=>x.member_role==='manager'?'مدير أسطول':'سائق'],['الحالة',x=>x.active?'نشط':'مؤرشف'],['تغيير الرتبة',role],['إجراء',archive]],xs));body.append(button('إضافة عضو',()=>window.fleetMemberDialog59(r)));dialog('أعضاء '+r.name,body)
   });
   const vehicleAction=r=>button('إدارة السيارات والسائقين',async()=>{const xs=await api('/api/fleets/'+r.id+'/vehicles'),members=await api('/api/fleets/'+r.id+'/members'),drivers=members.filter(x=>x.active&&x.member_role==='driver'),body=node('div');
    const action=x=>{if(!x.active)return '—';const box=node('div');box.append(button('تغيير السائق',()=>editForm('تعيين سائق السيارة',[['السائق','customer_id',x.driver_id||'','text',drivers.map(d=>[d.customer_id,d.full_name+' · '+d.phone])]],async d=>{await api('/api/fleets/'+r.id+'/vehicles/'+x.vehicle_id+'/driver','PUT',{customer_id:Number(d.customer_id)});toast('تم تحديث السائق');load()})),button('إخراج من الأسطول',async()=>{if(confirm('إخراج السيارة من الأسطول مع حفظ تاريخها؟')){await api('/api/fleets/'+r.id+'/vehicles/'+x.vehicle_id+'/archive','POST',{});load()}}));return box};
    body.append(table([['اللوحة','plate_number'],['المركبة','vehicle_type'],['مالك التسجيل','registered_customer'],['السائق الحالي','full_name'],['مركز التكلفة','cost_center'],['إجراء',action]],xs));body.append(button('إضافة سيارة مسجلة من قاعدة البيانات',()=>window.fleetVehicleDialog60(r),'primary'));dialog('سيارات '+r.name,body)
   });
   const report=r=>button('عرض التقرير',async()=>{const x=await api('/api/fleets/'+r.id+'/report');dialog('كشف أسطول · '+r.name,table([['مركز التكلفة','cost_center'],['السيارة','plate_number'],['السائق','driver_name'],['الجلسات','sessions'],['الطاقة kWh',x=>fmt(x.energy_kwh,2)],['المبلغ JOD',x=>fmt(x.amount_jod,3)],['تقديري','estimated_sessions']],x))});
   const active=r=>button(r.active?'أرشفة':'استعادة',async()=>{await api('/api/fleets/'+r.id+'/active','POST',{active:!r.active});load()});
   root.append(table([['الشركة','name'],['الحالة',r=>r.active?'نشطة':'مؤرشفة'],['الأعضاء',memberAction],['السيارات','vehicles'],['إدارة السيارات والسائقين',vehicleAction],['التقرير',report],['تفعيل / أرشفة',active]],rows));return root
  };
 }
 // Customer feedback tab plus request-only invoice access for fleet sessions.
 const customerRoot=()=>document.querySelector('#customer-home43');
 function feedbackPage(root){const body=mk('section','c43-listpage');body.append(mk('h1','','شكوى أو اقتراح'),mk('p','c43-copy','أرسل ملاحظتك لإدارة المحطة، وتابع حالتها من هنا.'));
  const form=mk('form','c68-feedback');const kind=mk('select','c43-input');[['complaint','شكوى'],['suggestion','اقتراح'],['other','أخرى']].forEach(([v,t])=>kind.append(new Option(t,v)));const msg=mk('textarea','c43-input');msg.rows=5;msg.placeholder='اكتب رسالتك (5 إلى 3000 حرف)';const send=mk('button','c43-button c43-primary','إرسال');send.type='submit';form.append(kind,msg,send);body.append(form);form.addEventListener('submit',async e=>{e.preventDefault();send.disabled=true;try{await api('/customer/feedback','POST',{request_id:crypto.randomUUID(),kind:kind.value,message:msg.value});msg.value='';toast('وصلت رسالتك للإدارة');await showFeedback(root)}catch(x){toast(x.message)}finally{send.disabled=false}});root.append(body)}
 async function showFeedback(root){root.replaceChildren(root.querySelector('.c43-top')||mk('header','c43-top'),mk('section','c43-listpage'),root.querySelector('.c43-nav')||mk('nav','c43-nav'));const body=root.querySelector('.c43-listpage');body.append(mk('h1','','شكوى أو اقتراح'),mk('p','c43-copy','أرسل ملاحظتك لإدارة المحطة، وتابع حالتها من هنا.'));const form=mk('form','c68-feedback'),kind=mk('select','c43-input'),msg=mk('textarea','c43-input'),send=mk('button','c43-button c43-primary','إرسال');[['complaint','شكوى'],['suggestion','اقتراح'],['other','أخرى']].forEach(([v,t])=>kind.append(new Option(t,v)));msg.rows=5;msg.placeholder='اكتب رسالتك (5 إلى 3000 حرف)';send.type='submit';form.append(kind,msg,send);form.onsubmit=async e=>{e.preventDefault();try{await api('/customer/feedback','POST',{request_id:crypto.randomUUID(),kind:kind.value,message:msg.value});toast('وصلت رسالتك للإدارة');msg.value='';await showFeedback(root)}catch(x){toast(x.message)}};body.append(form);const items=await api('/customer/feedback');body.append(mk('h2','','رسائلي السابقة'));for(const x of items){const c=mk('article','c43-card');c.append(mk('strong','',({complaint:'شكوى',suggestion:'اقتراح',other:'أخرى'}[x.kind])+' · '+({new:'جديدة',in_progress:'قيد المتابعة',resolved:'تم الحل'}[x.status])),mk('p','c43-copy',x.message));if(x.staff_note)c.append(mk('p','c43-hint','رد الإدارة: '+x.staff_note));body.append(c)}}
 async function refreshFleetInvoiceActions(root){
  if(!root||!customerUser||!root.querySelector('.c43-listpage h1')?.textContent.includes('الشحنات'))return;const now=Date.now();if(now-Number(root.dataset.c68LastInvoiceRefresh||0)<15000)return;root.dataset.c68LastInvoiceRefresh=String(now);
  const p=await api('/customer/portal'),requests=await api('/customer/fleet-invoice-requests'),fleetSessions=(p.history||[]).filter(x=>x.fleet_company_id);
  for(const session of fleetSessions){
   const card=[...root.querySelectorAll('.c43-historyrow')].find(x=>x.textContent.includes('جلسة #'+session.id));if(!card)continue;
   const state=requests.find(x=>Number(x.session_id)===Number(session.id)),status=state?.status||session.invoice_status||'not_requested',isDriver=Number(session.fleet_driver_id)===Number(customerUser.id);
   const approved=session.start_method!=='qr'||status==='approved',label=approved?'عرض الفاتورة':status==='rejected'?'تعذر اعتماد الفاتورة، راجع الموظف المختص':isDriver?'الفاتورة قيد المعالجة، يرجى مراجعة الموظف المختص للتدقيق':'بانتظار تدقيق موظف الساحة';
   let b=card.querySelector('.c68-invoice');if(!b){b=button(label,()=>{},'c43-textbtn c68-invoice');b.classList.add('c68-invoice');card.append(b)}
   b.textContent=label;b.disabled=!approved;b.onclick=()=>{if(!approved){toast(isDriver?'الفاتورة قيد المعالجة، يرجى مراجعة الموظف المختص للتدقيق':'الفاتورة بانتظار تدقيق موظف الساحة');return}const path=isDriver?'/customer/invoices/':'/customer/fleet/invoices/';window.open(path+session.id+'/print','_blank','noopener')};
   const originalInvoice=[...card.querySelectorAll('button,a')].find(x=>x!==b&&x.textContent.trim()==='عرض الفاتورة');originalInvoice?.remove();
  }
 }
 function decorateCustomer(){const root=customerRoot();if(!root||!customerUser)return;const nav=root.querySelector('.c43-nav');if(nav&&!nav.querySelector('.c68-feedback-link')){const b=document.createElement('button');b.type='button';b.className='c43-button c43-navitem c68-feedback-link';b.append(mk('i','','✉'),mk('span','','الشكاوى'));b.onclick=()=>showFeedback(root).catch(e=>toast(e.message));nav.prepend(b)}
  const fleetBox=root.querySelector('.fleet-portal62');if(fleetBox&&!fleetBox.dataset.c68SessionCheck){fleetBox.dataset.c68SessionCheck='1';api('/customer/fleet').then(f=>{if(f.fleet?.member_role!=='manager'||!fleetBox.isConnected)return;const b=button('جلسات وفواتير الأسطول',async()=>{const rows=await api('/customer/fleet/sessions');const view=rows.map(x=>({...x,invoice_label:x.start_method!=='qr'?'جاهزة':x.invoice_status==='approved'?'موافق عليها':x.invoice_status==='pending'?'بانتظار تدقيق موظف الساحة':'بانتظار تدقيق موظف الساحة'}));dialog('جلسات وفواتير '+f.fleet.name,table([['السائق','driver_name'],['السيارة','vehicle_plate'],['وقت الشحن',x=>dt(x.started_at)],['الطاقة',x=>fmt(x.energy_kwh,2)+' kWh'],['المبلغ',x=>x.amount_jod==null?'—':fmt(x.amount_jod,3)+' JOD'],['حالة الفاتورة','invoice_label'],['عرض',x=>{const needsApproval=x.start_method==='qr'&&x.invoice_status!=='approved';const b=button(needsApproval?'بانتظار تحقق الساحة':'عرض الفاتورة',()=>{if(needsApproval){toast('فاتورة QR بانتظار تحقق موظف الساحة');return}window.open('/customer/fleet/invoices/'+x.id+'/print','_blank','noopener')});b.disabled=needsApproval;return b}]],view))},'primary');b.classList.add('c68-fleet-sessions');fleetBox.append(b)}).catch(()=>{})}
  if(root.querySelector('.c43-listpage h1')?.textContent.includes('الشحنات'))refreshFleetInvoiceActions(root).catch(()=>{})
 }
 const mo=new MutationObserver(()=>decorateCustomer());mo.observe(document.documentElement,{childList:true,subtree:true});setInterval(decorateCustomer,1500);
})();

;

/* ---- update73.js ---- */
;
/* Admin report: customer prepaid-wallet top-ups with collector and recorder attribution. */
const walletTopupFilters73={q:'',start_date:'',end_date:'',collector_operator_id:''};
let walletTopupOffset73=0;
const walletTopupPageSize73=100;
const walletTopupRoles73=['owner','manager','accountant'];

pages.walletTopups73=['سجل شحن أرصدة الزبائن','▤','حركة الأرصدة','من شحن رصيد كل زبون، ومَن استلم النقد، مع البحث والتصدير.'];
renderers.walletTopups73=async function(){
  if(!walletTopupRoles73.includes(user?.role))throw new Error('هذه الصفحة متاحة للإدارة والمحاسبة فقط.');
  const params=new URLSearchParams({limit:String(walletTopupPageSize73),offset:String(walletTopupOffset73)});
  Object.entries(walletTopupFilters73).forEach(([k,v])=>{if(v)params.set(k,v)});
  const report=await api('/api/wallet-topups?'+params.toString());
  const root=node('div');
  root.append(notice('المبلغ المقبوض هو النقد المسجل على الموظف، والكاش باك يظهر منفصلًا. «مسجل العملية» يوضح الحساب الذي أدخل العملية؛ والعمليات القديمة التي لا تحتوي موظفًا مستلمًا تظهر «غير مسجل».'));
  root.append(add(node('div','metrics'),
    metric('عمليات الشحن',report.total_count,'عملية','حسب الفلاتر الحالية','▤'),
    metric('النقد المقبوض',fmt(report.cash_received_jod,3),'JOD','لا يشمل الكاش باك','د.ا'),
    metric('الكاش باك',fmt(report.cashback_jod,3),'JOD','إضافة منفصلة إلى المحافظ','＋')));
  const form=node('form','filters');
  const search=field('بحث بالزبون أو الهاتف أو الموظف أو المرجع','q',walletTopupFilters73.q,'search');
  search.querySelector('input').placeholder='اكتب اسمًا أو رقم هاتف أو مرجعًا';
  const collectorOptions=[['','كل الموظفين'],...report.collectors.map(x=>[String(x.id),x.name+(x.shift_label?' · '+x.shift_label:'')])];
  add(form,field('من تاريخ · عمّان','start_date',walletTopupFilters73.start_date,'date'),
    field('إلى تاريخ · عمّان','end_date',walletTopupFilters73.end_date,'date'),
    field('الموظف مستلم النقد','collector_operator_id',walletTopupFilters73.collector_operator_id,'text',collectorOptions),search);
  const submit=node('button','primary','تطبيق البحث');submit.type='submit';
  const clear=button('مسح الفلاتر',()=>{Object.assign(walletTopupFilters73,{q:'',start_date:'',end_date:'',collector_operator_id:''});walletTopupOffset73=0;load()});
  const exportButton=button('تصدير CSV',()=>exportWalletTopups73(report.total_count),'secondary');
  add(form,add(node('div','section-actions'),submit,clear,exportButton));
  form.addEventListener('submit',e=>{e.preventDefault();for(const key of Object.keys(walletTopupFilters73))walletTopupFilters73[key]=String(new FormData(form).get(key)||'').trim();walletTopupOffset73=0;load()});
  root.append(form);
  const p=panel('عمليات شحن المحافظ','يعرض المبلغ النقدي الذي أُضيف فعليًا، وليس حركات الشحن أو الخصم.');
  p.append(table([
    ['التاريخ والوقت',x=>dt(x.created_at)],['الزبون','customer_name'],['الهاتف','customer_phone'],
    ['المبلغ المقبوض JOD',x=>fmt(x.cash_received_jod,3)],['الكاش باك JOD',x=>fmt(x.cashback_jod,3)],
    ['الموظف مستلم النقد',x=>x.collector_name||'غير مسجل'],['مسجل العملية','recorded_by'],['المرجع','reference']
  ],report.items));
  root.append(p);
  const previous=button('السابق',()=>{walletTopupOffset73=Math.max(0,walletTopupOffset73-walletTopupPageSize73);load()});
  const next=button('التالي',()=>{walletTopupOffset73+=walletTopupPageSize73;load()});
  previous.disabled=walletTopupOffset73===0;next.disabled=walletTopupOffset73+report.items.length>=report.total_count;
  root.append(add(node('div','section-actions'),previous,node('span','muted',report.total_count?`عرض ${walletTopupOffset73+1}–${walletTopupOffset73+report.items.length} من ${report.total_count}`:'لا توجد عمليات مطابقة'),next));
  return root;
};

async function exportWalletTopups73(expectedCount){
  try{
    const all=[];
    for(let offset=0;offset<expectedCount;offset+=500){
      const params=new URLSearchParams({limit:'500',offset:String(offset)});
      Object.entries(walletTopupFilters73).forEach(([k,v])=>{if(v)params.set(k,v)});
      const chunk=await api('/api/wallet-topups?'+params.toString());all.push(...chunk.items);
    }
    const cols=[['التاريخ والوقت',r=>dt(r.created_at)],['الزبون',r=>r.customer_name],['الهاتف',r=>r.customer_phone],['النقد المقبوض JOD',r=>r.cash_received_jod],['الكاش باك JOD',r=>r.cashback_jod],['الموظف مستلم النقد',r=>r.collector_name||'غير مسجل'],['مسجل العملية',r=>r.recorded_by],['المرجع',r=>r.reference]];
    const csvCell=value=>{let s=String(value??'');if(/^[=+@\-]/.test(s))s="'"+s;return '"'+s.replace(/"/g,'""')+'"'};
    const csv='\ufeff'+[cols.map(c=>csvCell(c[0])).join(','),...all.map(row=>cols.map(c=>csvCell(c[1](row))).join(','))].join('\r\n');
    const url=URL.createObjectURL(new Blob([csv],{type:'text/csv;charset=utf-8'}));
    const a=node('a');a.href=url;a.download='wallet-topups-'+new Date().toISOString().slice(0,10)+'.csv';document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),1000);
    toast('تم تصدير '+all.length+' عملية');
  }catch(e){toast(e.message||'تعذر تصدير التقرير')}
}

function addWalletTopupsNav73(){
  const nav=$('#navigation');if(!nav||nav.querySelector('[data-page="walletTopups73"]'))return;
  const a=link('', 'walletTopups73','nav-item');a.dataset.page='walletTopups73';
  add(a,node('span','nav-icon','▤'),node('span','',pages.walletTopups73[0]));
  const wallets=nav.querySelector('[data-page="wallets"]');wallets?wallets.after(a):nav.append(a);
}
addWalletTopupsNav73();


;

/* ---- update74.js ---- */
;
/* VIN registry for MAC sessions; plate is entered once, customer data comes from the linked wallet. */
pages.macVehicles74=['سيارات MAC وأرقام الشاصي','▣','سجل المركبات','أدخل رقم اللوحة واربط محفظة الزبون؛ بياناته تظهر تلقائيًا من الحساب.'];
renderers.macVehicles74=async function(){
 const [rows,wallets]=await Promise.all([api('/api/mac-vehicles'),api('/api/wallets')]),root=node('div');
 const walletOptions=[['','غير مربوط بمحفظة'],...wallets.filter(w=>w.kind==='customer_prepaid'&&!w.archived_at).map(w=>[String(w.id),(w.customer_name||'زبون')+' · '+(w.customer_phone||'')+' · محفظة '+w.id])];
 root.append(notice('يُلتقط رقم الشاصي تلقائيًا من جلسات MAC أو من سجل المعرّفات. أدخل رقم اللوحة واربط محفظة الزبون. الاسم والهاتف يُجلبان تلقائيًا من بيانات المحفظة.'));
 const form=node('form','filters'),search=field('بحث بالشاصي أو اللوحة أو الزبون أو الهاتف','q','','search');search.querySelector('input').placeholder='اكتب رقم الشاصي أو السيارة أو اسم الزبون';form.append(search);form.onsubmit=e=>{e.preventDefault();const q=search.querySelector('input').value.trim().toLowerCase();for(const tr of root.querySelectorAll('tbody tr'))tr.hidden=q&&!tr.textContent.toLowerCase().includes(q)};root.append(form);
 const save=r=>button('تعديل السيارة وربط المحفظة',()=>editForm('بيانات سيارة MAC',[['رقم السيارة / اللوحة','plate_number',r.plate_number||''],['محفظة الزبون','wallet_id',String(r.wallet_id||''),'text',walletOptions]],async d=>{await api('/api/mac-vehicles/'+encodeURIComponent(r.vin),'PUT',{plate_number:d.plate_number,wallet_id:d.wallet_id||null});toast('تم حفظ رقم اللوحة وربط المحفظة');load()},'اختر محفظة الزبون المرتبطة برقم الشاصي. الاسم والهاتف والجلسات والفواتير ستظهر من بيانات الحساب.'));
 const p=panel('سيارات MAC','عدد أرقام الشاصي: '+rows.length);p.append(table([['رقم الشاصي','vin'],['رقم السيارة','plate_number'],['اسم الزبون',r=>r.customer_name||'غير مربوط بحساب زبون'],['رقم الهاتف',r=>r.customer_phone||'—'],['الجلسات','sessions'],['آخر جلسة',r=>r.last_session?dt(r.last_session):'—'],['الإجراء',save]],rows));root.append(p);return root;
};
function addMacVehiclesNav74(){const nav=$('#navigation');if(!nav||nav.querySelector('[data-page="macVehicles74"]'))return;const a=link('','macVehicles74','nav-item');a.dataset.page='macVehicles74';add(a,node('span','nav-icon','▣'),node('span','','سيارات MAC وأرقام الشاصي'));const wallets=nav.querySelector('[data-page="wallets"]');wallets?wallets.after(a):nav.append(a)}
if(typeof sessionColumns!=='undefined')sessionColumns.splice(2,0,['رقم السيارة',r=>r.vehicle_plate||'—'],['رقم الشاصي',r=>r.vehicle_chassis||'—'],['الزبون',r=>r.customer_name||'—']);
addMacVehiclesNav74();

;

/* ---- update76.js ---- */
;
/* Update 76: one searchable inventory for customer vehicles and MAC chassis. */
pages.vehicleRegistry76=['سجل السيارات','▣','قاعدة بيانات السيارات','كل سيارات الحسابات والأساطيل وأرقام الشاصي في مكان واحد.'];
renderers.vehicleRegistry76=async function(){
 const root=node('div'),bar=node('div','filters'),q=field('ابحث برقم السيارة أو الشاصي أو الحساب أو الهاتف','q','','search'),include=node('label','filter-check');
 const archived=node('input');archived.type='checkbox';include.append(archived,node('span','','إظهار المؤرشف'));bar.append(q,include,button('بحث',()=>refresh(),'primary'),button('إضافة سيارة بالشصي',()=>addVin()));root.append(bar);
 const info=node('div');root.append(info);
 async function rows(){const params=new URLSearchParams();if(q.querySelector('input').value.trim())params.set('q',q.querySelector('input').value.trim());if(archived.checked)params.set('include_archived','true');return api('/api/vehicle-registry'+(params.size?'?'+params.toString():''))}
 const accountOptions=async()=>{const xs=await api('/api/vehicle-registry/customers');return xs.map(c=>[String(c.id),`${c.full_name} · ${c.phone}${c.wallet_id?' · محفظة '+c.wallet_id:''}`])};
 const plateFields=r=>[['ترميز السيارة','plate_code',r.plate_code||''],['رقم السيارة','plate_digits',r.plate_digits||r.plate_number||''],['النوع والموديل','vehicle_type',r.vehicle_type||'غير محدد'],['الحساب المالك','customer_id',String(r.customer_id||''),'text',null]];
 const edit=async r=>{const accounts=await accountOptions();const fields=plateFields(r);fields[3][4]=accounts;if(r.record_type==='mac')return editForm('تعديل بيانات السيارة',[...fields],async d=>{await api('/api/vehicle-registry/mac/'+encodeURIComponent(r.chassis_number),'PUT',{plate_code:d.plate_code,plate_digits:d.plate_digits,vehicle_type:d.vehicle_type,customer_id:Number(d.customer_id)});toast('تم تحديث الترميز ورقم السيارة والنوع والحساب');load()},'الاسم والهاتف والمحفظة تُجلب تلقائيًا من الحساب. لتصحيح الشصي أو MAC استخدم زر تعديل الشاصي / MAC. سيارة الأسطول يجب إخراجها من الأسطول قبل نقل ملكيتها.');return editForm('تعديل جميع بيانات السيارة أو نقلها',[...fields],async d=>{await api('/api/vehicle-registry/vehicles/'+r.vehicle_id,'PUT',{plate_code:d.plate_code,plate_digits:d.plate_digits,vehicle_type:d.vehicle_type,customer_id:Number(d.customer_id)});toast('تم تحديث بيانات السيارة والحساب المرتبط');load()},r.fleet_id?'يمكنك تعديل بيانات اللوحة والنوع. لإعادة ربط الحساب، أخرج السيارة من الأسطول أولًا.':'الاسم ورقم الهاتف والمحفظة تظهر تلقائيًا من الحساب المرتبط.');};
 const editIdentifier=async r=>{
  if(!r.vehicle_id){toast('اربط المعرّف بحساب وسيارة من تعديل كل المعلومات أولًا');return;}
  editForm('تعديل رقم الشصي',[['رقم الشصي الجديد','chassis_number',r.chassis_number||'','text'],['أؤكد مطابقة المعرّف للسيارة','confirmed',false,'checkbox']],async d=>{
   if(!d.confirmed)throw new Error('أكد مطابقة المعرّف للسيارة');if(!/^[A-HJ-NPR-Z0-9]{17}$/.test(d.chassis_number.trim().toUpperCase()))throw new Error('رقم الشصي يجب أن يكون 17 خانة؛ لإضافة MAC استخدم زر MAC المستقل');
   await api('/api/vehicle-registry/vehicles/'+r.vehicle_id+'/identifier','PUT',{chassis_number:d.chassis_number,expected_identifier:r.chassis_number||'',confirmed:true});
   toast('تم حفظ المعرّف مع بقاء السيارة والحساب وسجل الشحن');load();
  },'الشصي 17 خانة. يبقى MAC مستقلًا ولا يتغير عند تعديل الشصي. تبقى الفواتير محفوظة وتُعطّل بطاقة الشصي القديم عند استبداله.');
 };
 const editMac=async r=>{
  editForm('MAC Address وبطاقة صاحب السيارة',[['عنوان MAC','mac_address',r.mac_address||'','text'],['أؤكد ربط البطاقة بحساب صاحب السيارة','confirmed',false,'checkbox']],async d=>{
   if(!d.confirmed)throw new Error('أكد ربط البطاقة');
   const reply=await api('/api/vehicle-registry/vehicles/'+r.vehicle_id+'/mac','PUT',{mac_address:d.mac_address,expected_mac:r.mac_address||'',confirmed:true});
   toast(reply.active?'تم حفظ MAC وربط بطاقته بمحفظة صاحب السيارة':'تم الربط؛ البطاقة الموجودة معطلة وتحتاج مراجعة من إدارة البطاقات');load();
  },'مثال: 90.12.A1.70.05.9F. تُنشأ بطاقة بهذا العنوان وتُربط بمحفظة صاحب السيارة بدون تغيير الشصي. استخدم الصيغة التي يرسلها الشاحن.');
 };
 const archive=async r=>{const path=r.record_type==='mac'?'/api/vehicle-registry/mac/'+encodeURIComponent(r.chassis_number)+'/archive':'/api/vehicle-registry/vehicles/'+r.vehicle_id+'/archive';if(!confirm('أرشفة السيارة؟ تبقى الفواتير وسجل الشحن محفوظين.'))return;await api(path,'POST',{});toast('تمت أرشفة السيارة مع حفظ سجلها');load()};
 const restore=async r=>{const path=r.record_type==='mac'?'/api/vehicle-registry/mac/'+encodeURIComponent(r.chassis_number)+'/restore':'/api/vehicle-registry/vehicles/'+r.vehicle_id+'/restore';await api(path,'POST',{});toast('تمت استعادة السيارة');load()};
 async function refresh(){try{const xs=await rows();info.replaceChildren();const p=panel('السيارات المسجلة',`${xs.length} سيارة / رقم شاصي`);p.append(table([['ترميز السيارة',r=>r.plate_code||'—'],['رقم السيارة',r=>r.plate_digits||r.plate_number||'—'],['رقم الشصي',r=>r.chassis_number||'—'],['MAC Address',r=>r.mac_address||'—'],['النوع والموديل',r=>r.vehicle_type||'—'],['صاحب الحساب',r=>r.customer_name||'غير مربوط'],['الهاتف',r=>r.customer_phone||'—'],['حالة الحساب',r=>r.account_status||'—'],['الأسطول',r=>r.fleet_name||'—'],['السائق',r=>r.driver_name||'—'],['جلسات الشحن','sessions'],['آخر شحن',r=>r.last_session?dt(r.last_session):'—'],['الإجراء',r=>{const box=node('div','row-actions');if(r.archived)box.append(button('استعادة',()=>restore(r)));else{box.append(button('تعديل كل المعلومات',()=>edit(r)));if(r.vehicle_id){box.append(button(r.chassis_number?'تعديل رقم الشصي':'إضافة رقم الشصي',()=>editIdentifier(r)));box.append(button(r.mac_address?'تعديل MAC':'إضافة MAC',()=>editMac(r)));}box.append(button(r.record_type==='mac'&&!r.vehicle_id?'أرشفة رقم الشاصي':'أرشفة السيارة',()=>archive(r)))}return box}]],xs));info.append(p)}catch(e){toast(e.message)}}
 async function addVin(){const accounts=await accountOptions();editForm('إضافة سيارة MAC إلى السجل',[['رقم الشصي (17 خانة)','chassis_number','','text'],['ترميز السيارة','plate_code',''],['رقم السيارة','plate_digits',''],['النوع والموديل','vehicle_type',''],['حساب صاحب السيارة','customer_id','','text',accounts]],async d=>{await api('/api/vehicle-registry/mac','POST',{chassis_number:d.chassis_number,plate_code:d.plate_code,plate_digits:d.plate_digits,vehicle_type:d.vehicle_type,customer_id:Number(d.customer_id)});toast('تم تسجيل السيارة وربط المعرّف بالحساب');load()},'أدخل الشصي وترميز اللوحة ورقمها؛ بيانات المالك تُجلب من الحساب. لإضافة MAC استخدم زر إضافة MAC بعد حفظ السيارة.');}
 let timer; q.querySelector('input').addEventListener('input',()=>{clearTimeout(timer);timer=setTimeout(refresh,250)});archived.addEventListener('change',refresh);await refresh();return root;
};
function addVehicleRegistry76Nav(){const nav=$('#navigation');if(!nav||nav.querySelector('[data-page="vehicleRegistry76"]'))return;nav.querySelector('[data-page="macVehicles74"]')?.remove();const a=link('','vehicleRegistry76','nav-item');a.dataset.page='vehicleRegistry76';add(a,node('span','nav-icon','▣'),node('span','','سجل السيارات'));const fleet=nav.querySelector('[data-page="fleets"]'),wallet=nav.querySelector('[data-page="wallets"]');if(fleet||wallet)(fleet||wallet).after(a);else nav.append(a)}
addVehicleRegistry76Nav();

;

/* ---- update79.js ---- */
;
/* Update 79: yard staff review QR fleet invoice requests. */
(()=>{
 'use strict';
 const $=s=>document.querySelector(s),mk=(tag,cls='',text='')=>{const e=document.createElement(tag);if(cls)e.className=cls;if(text!==undefined)e.textContent=text;return e};
 const fmt=(x,n=3)=>x==null?'—':Number(x).toFixed(n);
 async function yardInvoiceQueue79(){
  const root=mk('section','staff-public45 staff-invoice-queue79');
  root.append(mk('h2','','موافقات فواتير الأساطيل'),mk('p','staff-public-sub45','تظهر هنا طلبات شحن QR لسيارات الشركات فقط. افتح الفاتورة وطابق لوحة السيارة قبل الموافقة. شحن رقم الشاصي أو البطاقة لا يحتاج موافقة.'));
  const rows=await api('/api/fleet-invoice-requests?status=pending');
  const refresh=mk('button','staff-invoice-refresh79','تحديث القائمة');refresh.type='button';refresh.addEventListener('click',()=>renderStaff19());root.append(refresh);
  if(!rows.length){root.append(mk('div','staff-public-empty45','لا توجد طلبات فواتير QR بانتظار المراجعة.'));return root}
  for(const r of rows){
   const card=mk('article','staff-public-card45 staff-invoice-card79');
   card.append(mk('h3','',r.vehicle_plate||'سيارة بدون لوحة'),mk('p','',`السائق: ${r.driver_name||'—'} · ${r.phone||'—'}`),mk('p','',`الشركة: ${r.company_name||'—'}`),mk('p','',`نوع السيارة: ${r.vehicle_type||'—'}`),mk('p','',`الجلسة: AT-${r.session_id} · ${fmt(r.energy_kwh,2)} kWh · ${fmt(r.amount_jod)} د.أ`),mk('small','',r.started_at?new Date(r.started_at).toLocaleString('ar-JO'):''));
   const actions=mk('div','staff-invoice-actions79');
   const view=mk('a','staff-invoice-view79','عرض الفاتورة');view.href='/staff/fleet-invoice-requests/'+r.id+'/print';view.target='_blank';view.rel='noopener';actions.append(view);
   const approve=mk('button','primary','موافقة بعد المطابقة');approve.type='button';approve.addEventListener('click',async()=>{if(!confirm(`هل طابقت لوحة ${r.vehicle_plate||'السيارة'} على المركبة؟`))return;approve.disabled=true;try{await api(`/api/fleet-invoice-requests/${r.id}/review`,'POST',{status:'approved',verified_vehicle:true,note:'تم التحقق ميدانيًا من موظف الساحة'});toast('تمت الموافقة على الفاتورة');await renderStaff19()}catch(e){toast(e.message);approve.disabled=false}});
   const reject=mk('button','','رفض الطلب');reject.type='button';reject.addEventListener('click',async()=>{const note=prompt('سبب رفض طلب الفاتورة (اختياري)');if(note===null)return;reject.disabled=true;try{await api(`/api/fleet-invoice-requests/${r.id}/review`,'POST',{status:'rejected',verified_vehicle:false,note});toast('تم رفض الطلب');await renderStaff19()}catch(e){toast(e.message);reject.disabled=false}});
   actions.append(approve,reject);card.append(actions);root.append(card);
  }
  return root;
 }
 const previousRender79=renderStaff19;
 renderStaff19=async function(){
  if(staffPerson19?.role==='attendant'&&staffTab19==='fleetInvoices79'){
   if(staffBusy19||document.hidden||$('#modal')?.open)return;
   staffBusy19=true;
   try{$('#staff-content19')?.replaceChildren(await yardInvoiceQueue79())}catch(e){$('#staff-content19')?.replaceChildren(mk('p','staff-public-error45',e.message))}finally{staffBusy19=false}
   return;
  }
  return previousRender79();
 };
 const style=mk('style');style.textContent='.staff-invoice-queue79{padding-bottom:24px}.staff-invoice-card79{margin:12px 0}.staff-invoice-actions79{display:flex;flex-wrap:wrap;gap:8px;margin-top:12px}.staff-invoice-view79{display:inline-flex;align-items:center;padding:9px 14px;border-radius:10px;background:#e8eef7;color:#15324f;text-decoration:none;font-weight:700}.staff-invoice-refresh79{margin:4px 0 12px;padding:8px 12px;border:1px solid #ccd5df;border-radius:9px;background:#fff}';document.head.append(style);
})();

;

/* ---- update93.js ---- */
;
/* Output-power monitor: read only, with explicit completeness and freshness. */
pages.loadMonitor93=['مراقبة حمل الشحن','ϟ','التشغيل','مجموع قدرة الخرج للسيارات وتفاصيل كل فرد؛ ليس قياس دخل المحوّل.'];
let loadMonitorBusy93=false;
renderers.loadMonitor93=async function(){
 loadMonitorBusy93=true;
 try{
 const r=await api('/api/load-monitor'),root=node('div');
 root.append(notice('القراءات هي قدرة خرج DC للسيارات. سحب الشبكة أعلى بسبب فاقد الشواحن وأحمالها. الصفحة للمراقبة فقط؛ لا تمنع أو توقف الشحن ولا تحدد أمان المحوّل.'));
 root.append(add(node('div','metrics'),
 metric(r.complete?'مجموع قدرة خرج الشحن':'مجموع الخرج المعروف · غير مكتمل',fmt(r.known_output_kw,1),'kW','يحتسب القراءات الحديثة الصالحة فقط','ϟ'),
 metric('الجلسات الجارية',r.active_count,'جلسة','كل فرد مرتبط بجلسة فعالة','▦'),
 metric('قراءات حديثة',r.fresh_count,'من '+r.active_count,'آخر '+r.fresh_seconds+' ثانية','◷'),
 metric('ماكينات غير متصلة',r.offline_chargers.length,'ماكينة','لا يُفترض أن سحبها صفر','!')));
 root.append(notice('بيانات مرجعية: المحوّل 1000 kVA؛ حجز الإنارة والاحتياط 100 أمبير إجمالي على فاز واحد. لا تُضاف هذه القيمة إلى مجموع kW ولا تُستخدم كحد تشغيل.'));
 root.append(node('p','muted','آخر تحديث: '+dt(r.generated_at)+' · تحديث تلقائي كل 10 ثوانٍ'));
 const states={fresh:'حديثة',missing:'لا توجد قراءة خرج',stale:'قديمة · مستبعدة',invalid:'غير صالحة · مستبعدة',future:'وقت مستقبلي · مستبعدة',offline:'الماكينة غير متصلة · مستبعدة',duplicate:'جلسات متداخلة لنفس الفرد · مستبعدة'};
 const machines=new Map();
 for(const x of r.items){let m=machines.get(x.charger_id);if(!m){m={name:x.machine_name,total:0,missing:0};machines.set(x.charger_id,m)}if(x.status==='fresh')m.total+=Number(x.power_kw);else m.missing++}
 const summary=panel('قدرة كل ماكينة','مجموع الأفراد ذات القراءات الحديثة فقط');
 summary.append(table([['الماكينة','name'],['خرج معروف kW',x=>fmt(x.total,1)],['اكتمال القراءات',x=>x.missing?'غير مكتمل':'حديثة لكل الجلسات الجارية']],Array.from(machines.values())));root.append(summary);
 const p=panel('تفاصيل الأفراد والجلسات','القراءة الأقدم من 90 ثانية مستبعدة من المجموع؛ الصفر يظهر فقط إذا أرسلته الماكينة كقراءة صالحة.');
 p.append(table([['الماكينة','machine_name'],['الرقم التسلسلي','charger_id'],['الفرد','connector_name'],['الجلسة','session_id'],['آخر خرج مسجّل kW',x=>fmt(x.power_kw,1)],['وقت القراءة',x=>x.sampled_at?dt(x.sampled_at):'—'],['عمر القراءة بالثواني',x=>x.age_seconds==null?'—':fmt(x.age_seconds,0)],['الحالة',x=>states[x.status]||x.status]],r.items));root.append(p);
 if(!r.items.length)root.append(notice('لا توجد جلسات جارية مسجلة. هذا لا يثبت أن سحب المحطة أو الماكينات المتوقفة صفر.'));
 if(r.offline_chargers.length){const p=panel('ماكينات تحتاج تحققًا من الاتصال','المجموع المعروض لا يثبت عدم وجود أحمال على هذه الماكينات');p.append(table([['الماكينة','machine_name'],['الرقم','charger_id'],['آخر اتصال',x=>x.last_seen?dt(x.last_seen):'غير مسجل']],r.offline_chargers));root.append(p)}
 root.append(button('تحديث الآن',()=>load()));return root;
 }finally{loadMonitorBusy93=false}
};
function addLoadMonitorNav93(){const nav=$('#navigation');if(!nav||nav.querySelector('[data-page="loadMonitor93"]'))return;const a=link('','loadMonitor93','nav-item');a.dataset.page='loadMonitor93';add(a,node('span','nav-icon','ϟ'),node('span','','مراقبة حمل الشحن'));const live=nav.querySelector('[data-page="live"]');live?live.after(a):nav.append(a)}
addLoadMonitorNav93();
setInterval(()=>{if(user&&location.hash==='#loadMonitor93'&&!document.hidden&&!loadMonitorBusy93)load(true)},10000);

;

/* ---- update95.js ---- */
;
/* One stable control card per machine. All commands use existing server validation. */
(function () {
  const order = ['BYDC202408201112','BYDC202411281506','BYDC202408201113','BYDC202408201121','BYDC202408201119','BYDC202411281495','BYDC202312050299','BYDC202411281500'];
  const labels = ['أسود داخلي','أبيض داخلي','أسود 1 و2','أسود 3 و4','أسود 5 و6','أبيض 9 و10','أبيض 11 و12','أبيض 13 و14'];
  const actionLabels = {start:'بدء شحن',stop:'إيقاف جلسة',get_configuration:'قراءة الإعدادات',set_configuration:'تعديل إعداد',reset:'إعادة تشغيل',availability:'الإتاحة والصيانة',unlock_connector:'فتح قفل'};
  let current = null;
  const fold = title => {const d=node('details','control95-fold');d.append(node('summary','',title));return d;};
  const url = (id,suffix) => '/api/control/'+encodeURIComponent(id)+suffix;
  async function snapshot() {
    const [equipment,state,connectors,cards,sessions] = await Promise.all([api('/api/equipment'),api('/api/control'),api('/api/connector-details'),api('/api/cards'),api('/api/sessions?status=active&limit=200')]);
    return {equipment,state,connectors,cards,sessions};
  }
  function settings(id,name,state,holder) {
    holder.replaceChildren();
    const latest=(state.commands||[]).find(x=>x.charger_id===id&&x.action==='get_configuration'&&x.status==='accepted'&&x.result);
    holder.append(node('p','muted',latest?'آخر قراءة: '+dt(latest.finished_at||latest.created_at):'لا توجد قراءة ضمن آخر 50 أمرًا للمحطة.'));
    const actions=node('div','section-actions');
    actions.append(button('قراءة إعدادات الماكينة',async()=>{try{await api(url(id,'/configuration'),'POST',{command_id:crypto.randomUUID(),keys:null});toast('أُرسل طلب القراءة؛ انتظر استجابة الماكينة')}catch(e){toast(e.message)}}));
    holder.append(actions);
    if(!latest)return;
    holder.append(table([['الإعداد','key'],['القيمة',x=>x.redacted?'محجوبة':String(x.value??'—')],['التعديل',x=>{
      if(x.readonly!==false||x.redacted||x.value==='[hidden]')return 'قراءة فقط';
      return button('تعديل',()=>editForm('تعديل '+x.key+' · '+name,[['القيمة الجديدة','value',String(x.value??''),'text']],async data=>{
        if(!confirm('تأكيد تعديل '+x.key+' على '+name+'؟'))throw new Error('تم الإلغاء');
        await api(url(id,'/configuration/set'),'POST',{command_id:crypto.randomUUID(),key:x.key,value:data.value,confirmed:true});
        toast('أُرسل التعديل؛ راجع النتيجة وأعد القراءة للتحقق');
      },'يمنع الخادم التعديل أثناء وجود جلسة نشطة.'));
    }]],latest.result.configuration_key||[]));
  }
  function paint(view,data) {
    const {equipment,state,connectors,cards,sessions}=data;
    const machines=equipment.filter(x=>!String(x.id).startsWith('BILL_TEST_')&&x.id!=='ALTARTORY_TEST_001');
    machines.sort((a,b)=>{const ai=order.indexOf(a.id),bi=order.indexOf(b.id);return (ai<0?999:ai)-(bi<0?999:bi)||String(a.id).localeCompare(String(b.id));});
    view.data=data;
    view.status.textContent='آخر تحديث ناجح: '+dt(new Date().toISOString())+' · '+machines.length+' ماكينة · تحديث كل 10 ثوانٍ';
    const ids=new Set(machines.map(x=>x.id));
    for(const [id,c] of view.cards)if(!ids.has(id)){c.box.remove();view.cards.delete(id);}
    for(const machine of machines) {
      const id=machine.id,index=order.indexOf(id),name=index>=0?labels[index]:(machine.display_name||id);
      let card=view.cards.get(id);
      if(!card){
        const box=node('section','panel control95-machine'),head=node('div','panel-head'),title=node('h2'),status=node('span');head.append(title,status);box.append(head,node('p','mono',id));
        const outlets=node('div','control95-outlets'),config=fold('إعدادات الماكينة'),configBody=node('div'),advanced=fold('أوامر متقدمة · الصيانة والقفل وإعادة التشغيل'),advBody=node('div'),history=fold('سجل أوامر الماكينة'),historyBody=node('div');
        config.append(configBody);advanced.append(advBody);history.append(historyBody);box.append(outlets,config,advanced,history);view.list.append(box);
        card={box,title,status,outlets,configBody,advBody,historyBody};view.cards.set(id,card);
      }
      card.title.textContent=name;
      const connection=state.connections.find(x=>x.id===id),connected=!!connection?.connected;
      card.status.textContent=connected?'متصل الآن':machine.enabled?'غير متصل':'غير مفعّل';card.status.className='pill '+(connected?'good':'warn');
      card.outlets.replaceChildren();card.advBody.replaceChildren();
      const busy=sessions.some(x=>x.charger_id===id);
      const sendButton=(label,suffix,payload,disabled,message)=>{
        const b=button(label,async()=>{if(message&&!confirm(message+' · '+name+'؟'))return;b.disabled=true;try{await api(url(id,suffix),'POST',{command_id:crypto.randomUUID(),...payload});toast('أُرسل الطلب؛ راجع سجل أوامر الماكينة')}catch(e){toast(e.message)}finally{b.disabled=disabled||!connected}});b.disabled=disabled||!connected;return b;
      };
      const ports=connectors.filter(x=>x.charger_id===id&&x.connector_id>0).sort((a,b)=>a.connector_id-b.connector_id);
      if(!ports.length)card.outlets.append(node('p','muted','لم تصل بيانات الأفراد بعد.'));
      for(const port of ports){
        const active=sessions.filter(x=>x.charger_id===id&&x.connector_id===port.connector_id),row=node('div','control95-outlet');
        row.append(node('h3','',name21(port)+' · فرد '+port.connector_id+' · '+connectorLabel17(port.type)),node('p','',port.status||'الحالة غير معروفة'));
        if(active.length===1){const s=active[0];row.append(node('p','muted','جلسة #'+s.id+' · بدأت '+dt(s.started_at)+(s.vehicle_plate?' · '+s.vehicle_plate:'')));const b=button('إيقاف الشحن',()=>commandDialog(machine,'stop',s,cards),'danger');b.disabled=!connected;row.append(b);if(window.sessionHeat97)row.append(window.sessionHeat97(s));}
        else if(active.length>1)row.append(notice('توجد جلسات متعارضة لهذا الفرد؛ راجع الجلسات قبل التحكم.'));
        else {const b=button('بدء الشحن',()=>commandDialog(machine,'start',port,cards),'primary');b.disabled=!connected||!['Available','Preparing'].includes(port.status);row.append(b);}
        card.outlets.append(row);
        const adv=node('div','section-actions');adv.append(node('span','',name21(port)),sendButton('فتح القفل','/unlock',{connector_id:port.connector_id},active.length>0,'فتح قفل الكابل'),sendButton('صيانة الفرد','/availability',{connector_id:port.connector_id,operative:false},active.length>0,'إخراج الفرد للصيانة'),sendButton('إعادة الفرد للخدمة','/availability',{connector_id:port.connector_id,operative:true},false,'إعادة الفرد للخدمة'));card.advBody.append(adv);
      }
      card.advBody.append(sendButton('صيانة الماكينة كاملة','/availability',{connector_id:0,operative:false},busy,'إخراج الماكينة للصيانة'),sendButton('إعادة الماكينة للخدمة','/availability',{connector_id:0,operative:true},false,'إعادة الماكينة للخدمة'),sendButton('إعادة تشغيل برمجية','/reset',{confirmed:true},busy,'إعادة التشغيل وقطع الاتصال مؤقتًا'));
      settings(id,name,state,card.configBody);
      card.historyBody.replaceChildren(node('p','muted','أوامر هذه الماكينة ضمن آخر 50 أمرًا للمحطة؛ قبول الأمر لا يؤكد تنفيذه فعليًا.'),table([['الأمر',x=>actionLabels[x.action]||x.action],['الفرد / الجلسة',x=>x.payload?.connector_id??(x.payload?.transaction_id?'#'+x.payload.transaction_id:'—')],['النتيجة',x=>commandLabels[x.status]||x.status],['الوقت',x=>dt(x.created_at)],['التفاصيل',x=>x.detail||'—']],state.commands.filter(x=>x.charger_id===id)));
    }
  }
  renderers.control=async function(){
    const data=await snapshot(),root=node('div','control95'),status=node('p','muted'),list=node('div');
    root.append(notice('كل ماكينة وتحكم أفرادها في بطاقة واحدة. أوامر البدء والإيقاف تحتاج تأكيدًا؛ راقب حالة الجلسة بعد إرسالها.'),status,list);
    const view={root,status,list,cards:new Map(),busy:false,batchBusy:false};
    const batchStatus=node('div','muted');batchStatus.setAttribute('role','status');
    const readAll=button('قراءة كل الإعدادات',async()=>{
      if(view.batchBusy)return;
      view.batchBusy=true;readAll.disabled=true;batchStatus.replaceChildren(node('p','','جارٍ التحقق من الماكينات المتصلة…'));
      try{
        const fresh=await snapshot();
        if(!view.root.isConnected||route!=='control')return;
        const eligible=fresh.equipment.filter(m=>m.enabled&&m.id!=='ALTARTORY_TEST_001'&&!String(m.id).startsWith('BILL_TEST_')&&fresh.state.connections.some(c=>c.id===m.id&&c.connected));
        batchStatus.replaceChildren(node('p','','طلبات قراءة فقط؛ قبول الطلب من السيرفر لا يعني وصول رد الماكينة.'));
        if(!eligible.length)batchStatus.append(node('p','','لا توجد ماكينات متصلة لإرسال طلب القراءة.'));
        for(const m of eligible){
          if(!view.root.isConnected||route!=='control'){batchStatus.append(node('p','','توقف إرسال الطلبات المتبقية بعد مغادرة الصفحة.'));break;}
          const i=order.indexOf(m.id),label=i>=0?labels[i]:(m.display_name||m.id);
          try{await api(url(m.id,'/configuration'),'POST',{command_id:crypto.randomUUID(),keys:null});batchStatus.append(node('p','',label+' · سُجّل طلب القراءة؛ راجع رد الماكينة في إعداداتها وسجلها.'));}
          catch(e){batchStatus.append(node('p','error',label+' · لم يُسجّل الطلب: '+e.message));}
        }
      }catch(e){batchStatus.replaceChildren(node('p','error','تعذر جلب حالة الماكينات: '+e.message));}
      finally{view.batchBusy=false;readAll.disabled=false;}
    },'primary');
    const batchPanel=node('section','panel');batchPanel.append(readAll,node('p','muted','يطلب كل الإعدادات التي تعلنها الماكينات المتصلة. القيم الحساسة محجوبة؛ القراءة لا تحفظ نسخة قابلة للاستعادة تلقائيًا.'),batchStatus);root.prepend(batchPanel);
    paint(view,data);current=view;return root;
  };
  setInterval(async()=>{
    const view=current;if(!view||!view.root.isConnected||!user||route!=='control'||document.hidden||$('#modal').open||view.busy)return;
    view.busy=true;try{const data=await snapshot();if(view===current&&view.root.isConnected&&route==='control'&&!$('#modal').open)paint(view,data)}catch(e){view.status.textContent='تعذر التحديث؛ البيانات المعروضة قديمة. '+e.message;view.root.querySelectorAll('button').forEach(b=>b.disabled=true)}finally{view.busy=false}
  },10000);
})();

;

/* ---- update96.js ---- */
;
/* Approximate station load management. Automatic control is explicitly opt-in. */
(function(){
  pages.loadControl96=['إدارة الأحمال','ϟ','التحكم بالأحمال','إعدادات المحول والتقدير والتدخل التلقائي.'];
  const nav=link('','loadControl96','nav-item');nav.dataset.page='loadControl96';nav.append(node('span','nav-icon','ϟ'),node('span','','إدارة الأحمال'));$('#navigation').append(nav);
  const modes={off:'التحكم مطفأ',monitor:'مراقبة',danger:'وضع التدخل · ينتظر الرجوع اليدوي',restoring:'جارٍ إزالة تحديد القدرة'};
  let view=null;
  function show(data,root){
    const cfg=data.config,e=data.estimate,run=data.runtime;root.replaceChildren();
    const checked=run.checked_at?Date.parse(run.checked_at):0;const fresh=Date.now()-checked>=0&&Date.now()-checked<20000;
    root.append(notice('حساب تقريبي من خرج DC، وليس قياس دخل المحول أو بديلًا للقاطع. انقطاع الاتصال قد يؤخر التدخل. ملفات تحديد القدرة مؤقتة لمدة 3 دقائق ويجددها المراقب أثناء وضع التدخل.'),node('h2','',modes[run.mode]||'المراقب لم يبدأ'),node('p','',fresh?'المراقب محدث':'المراقب غير محدث؛ راجع خدمة OCPP'),node('p','',e.complete?'القراءات مكتملة':'قراءات ناقصة؛ لا إيقاف تلقائي بناءً عليها'));
    const metrics=node('div','metrics');metrics.append(metric('خرج الشحن',fmt(e.output_kw,1),'kW','مجموع DC'),metric('أعلى فاز تقديري',fmt(Math.max(...Object.values(e.phase_amps)),0),'A',fmt(e.load_pct,1)+'% من تيار المحول'),metric('تيار المحول الاسمي',fmt(e.rated_amps,0),'A','حسب kVA وجهد الخط'));root.append(metrics);
    root.append(table([['الفاز','phase'],['أمبير تقديري',x=>fmt(x.amps,1)]],Object.entries(e.phase_amps).map(([phase,amps])=>({phase,amps}))));
    if(run.attention)root.append(notice(run.attention,true));
    const actions=node('div','section-actions');
    actions.append(button(cfg.enabled?'إطفاء التحكم التلقائي':'تشغيل التحكم التلقائي',async()=>{
      if(!confirm(cfg.enabled?'إطفاء التدخل وإزالة ملفات القدرة الخاصة بالنظام؟ السيارات المتوقفة لن تعاود الشحن تلقائيًا.':'تفعيل الخيارات المحفوظة؟ تأكد من إعداد المحول وقدرات الماكينات.'))return;
      try{await api('/api/load-control/config','PUT',{...cfg,revision:data.revision,enabled:!cfg.enabled});load()}catch(err){toast(err.message)}
    },cfg.enabled?'danger':'primary'));
    actions.append(button('رجوع للطبيعي وإزالة التحديد',async()=>{if(!confirm('إزالة ملفات تحديد القدرة الخاصة بنظامنا؟ إذا استمر الحمل المرتفع سيعود التدخل بعد مهلة التأكيد.'))return;try{await api('/api/load-control/restore','POST',{});load()}catch(err){toast(err.message)}}));
    actions.append(button('إعدادات المحول والتدخل',()=>{
      editForm('إدارة الأحمال · إعدادات هذا الموقع',[
        ['قدرة المحول kVA','transformer_kva',cfg.transformer_kva,'number'],['جهد الخط بين الفازات V','line_voltage',cfg.line_voltage,'number'],['احتياط أحمال المحطة A','aux_amps',cfg.aux_amps,'number'],['فاز الحمل الاحتياطي','aux_phase',cfg.aux_phase,'text',[['L1','L1 فقط'],['L2','L2 فقط'],['L3','L3 فقط'],['ALL','نفس الأمبير على كل فاز']]],['كفاءة الشواحن 0.5 إلى 1','efficiency',cfg.efficiency,'number'],['معامل القدرة 0.5 إلى 1','power_factor',cfg.power_factor,'number'],['تنبيه عند نسبة %','warning_pct',cfg.warning_pct,'number'],['تدخل عند نسبة %','danger_pct',cfg.danger_pct,'number'],['مدة تأكيد الحمل بالثواني','confirm_seconds',cfg.confirm_seconds,'number'],['انتظار قبل إيقاف آخر جلسة بالثواني','stop_delay_seconds',cfg.stop_delay_seconds,'number'],['حد قدرة الماكينة كاملة kW','cap_kw',cfg.cap_kw,'number'],['منع بدء جلسات جديدة عند الخطر أو نقص البيانات','block_starts',cfg.block_starts,'checkbox'],['تخفيض الماكينات المجربة والمعتمدة','reduce_power',cfg.reduce_power,'checkbox'],['إيقاف آخر جلسة بدأت إذا استمر الخطر','stop_latest',cfg.stop_latest,'checkbox']
      ],async d=>{
        for(const key of ['transformer_kva','line_voltage','aux_amps','efficiency','power_factor','warning_pct','danger_pct','confirm_seconds','stop_delay_seconds','cap_kw'])d[key]=Number(d[key]);
        await api('/api/load-control/config','PUT',{...cfg,...d,revision:data.revision});toast('حُفظت الإعدادات؛ أي تحديد سابق يمر بالاستعادة أولًا');
      },'الافتراضي: 100 أمبير إجمالي احتياط على فاز واحد، يشمل الإنارة. تغيير حد القدرة يلغي اعتماد التجارب السابقة.');
      $('#modal').querySelectorAll('input[type="number"]').forEach(x=>x.step='any');
    }));root.append(actions);
    const machines=panel('قدرات الماكينات والتحكم','احفظ القدرة الإجمالية لكل ماكينة أولًا. إعداد تحديد القدرة والتجربة والاعتماد خطوات مستقلة، ويمكن تركها لاحقًا.');
    const all=data.equipment.filter(m=>m.enabled&&m.id!=='ALTARTORY_TEST_001'&&!String(m.id).startsWith('BILL_TEST_'));
    machines.append(table([['الماكينة',m=>m.display_name||m.id],['الحالة',m=>{const d=data.devices.find(x=>x.charger_id===m.id);return d?(d.approved?'معتمدة للتخفيض':'غير معتمدة')+' · '+d.rated_kw+' kW':'أدخل القدرة أولًا'}],['إعداد وتجربة',m=>{
      const d=data.devices.find(x=>x.charger_id===m.id);const row=node('div','section-actions');
      row.append(button('حفظ القدرة',()=>editForm('قدرة '+(m.display_name||m.id),[['القدرة الإجمالية للماكينة kW','rated_kw',d?.rated_kw||'','number']],async x=>{await api('/api/load-control/devices/'+encodeURIComponent(m.id)+'/rating','PUT',{rated_kw:Number(x.rated_kw)});},'قدرة الماكينة كاملة للفردين معًا. يحفظ الرقم لحساب الأحمال فقط. تغيير القدرة يلغي اعتماد التخفيض السابق؛ لا حاجة لتأكيد مستوى SmartCharging.')));
      const setup=button('إعداد تحديد القدرة والاعتماد',()=>editForm('إعداد التحكم · '+(m.display_name||m.id),[['مستوى ملف القدرة المحجوز','stack_level',d?.stack_level??0,'number'],['أؤكد أن المستوى مخصص لهذا النظام ولا يوجد ملف قدرة آخر عليه','exclusive_control',false,'checkbox'],['اعتماد للتخفيض التلقائي بعد التجربة','approved',d?.approved||false,'checkbox'],['تحققت فعليًا من تطبيق الحد على كامل الماكينة','physically_verified',false,'checkbox']],async x=>{await api('/api/load-control/devices/'+encodeURIComponent(m.id),'PUT',{...x,rated_kw:Number(d.rated_kw),stack_level:Number(x.stack_level)});},'هذه خطوة مستقلة عن حفظ القدرة. إذا لم تكن متأكدًا من وجود مستوى متاح، اتركها الآن. يلزم اختبار فعلي قبل الاعتماد التلقائي.'));setup.disabled=cfg.enabled||!d;row.append(setup);
      const test=button('تجربة '+cfg.cap_kw+' kW · 3 دقائق',async()=>{if(!confirm('إرسال حد '+cfg.cap_kw+' kW للماكينة كاملة '+(m.display_name||m.id)+' لمدة 3 دقائق؟ قبول الأمر وحده لا يثبت تطبيق الحد.'))return;try{await api('/api/load-control/devices/'+encodeURIComponent(m.id)+'/test','POST',{confirmed:true});load()}catch(err){toast(err.message)}});test.disabled=cfg.enabled||!d||!d.profile_reserved;row.append(test);return row;
    }],['آخر أمر أحمال',m=>{const d=data.devices.find(x=>x.charger_id===m.id);return d?[d.command_action,commandLabels[d.command_status]||d.command_status,d.command_detail,d.last_error,d.restore_needed?'تحديد محتمل أو استعادة غير مؤكدة':'لا تحديد مسجل',d.valid_to?'صلاحية الحد: '+dt(d.valid_to):''].filter(Boolean).join(' · '):'—'}]],all));root.append(machines);
    root.append(notice('منع البدء يحجز القدرة الإجمالية للماكينات ذات الجلسات والطلبات لمدة دقيقتين؛ قد يمنع جلسة رغم أن الخرج الحالي منخفض. الرجوع لا يعيد تشغيل السيارات المتوقفة، ولا يزيل ملفات أنظمة أخرى. قد تنتهي صلاحية الحد إذا توقف المراقب.'));
  }
  async function fetchData(){const [d,e]=await Promise.all([api('/api/load-control'),api('/api/equipment')]);d.equipment=e;return d;}
  renderers.loadControl96=async()=>{const root=node('div');show(await fetchData(),root);view=root;return root;};
  setInterval(async()=>{const root=view;if(!root?.isConnected||route!=='loadControl96'||!user||document.hidden||$('#modal').open)return;try{const d=await fetchData();if(root===view&&root.isConnected&&route==='loadControl96'&&!$('#modal').open)show(d,root)}catch(e){toast('تعذر تحديث إدارة الأحمال: '+e.message)}},10000);
})();

;

/* ---- update97.js ---- */
;
/* One temperature component across authorized session views. No private cache or new telemetry polling. */
(function(){
  const tracked=new Map();
  function draw(root,data,elapsed=0){
    root.replaceChildren();
    if(!data||data.unavailable||!Array.isArray(data.readings)||!data.readings.length){root.append(node('small','muted','الحرارة غير متوفرة'));return;}
    if(data.historical)root.append(node('small','muted','آخر حرارة مسجلة أثناء الجلسة'));
    for(const r of data.readings){
      const row=node('div','heat97-row');let value='غير متوفرة';
      const valid=r.value_c!==null&&r.value_c!==undefined&&Number.isFinite(Number(r.value_c));
      if(r.state==='invalid')value='قراءة غير صالحة';
      else if(valid)value=Number(r.value_c).toFixed(1)+' °C';
      const stale=valid&&!data.historical&&(r.stale||Number(r.age_seconds||0)+elapsed>90);
      row.classList.toggle('heat97-stale',!!stale);row.append(node('span','',r.label||'حرارة'),node('strong','',value+(stale?' · قديمة':'')));
      if(r.sampled_at){const at=new Date(r.sampled_at);row.append(node('small','muted',Number.isNaN(at.getTime())?'وقت القراءة غير معروف':at.toLocaleString('ar-JO',{timeZone:'Asia/Amman',hour12:false})+' · عمّان'));}
      root.append(row);
    }
  }
  window.sessionHeat97=function(session){if(typeof customerUser==='undefined'||!customerUser||!session||session.status!=='active')return document.createDocumentFragment();const root=node('div','heat97');root.dataset.sessionHeat97=String(session.id||session.session_id||'');const data=session.temperature97;draw(root,data);tracked.set(root,{data,at:performance.now()});return root;};
  window.refreshSessionHeat97=function(parent,session){
    let root=parent.querySelector('.heat97');
    if(!root){parent.append(window.sessionHeat97(session));return;}
    const data=session.temperature97;draw(root,data);tracked.set(root,{data,at:performance.now()});
  };
  setInterval(()=>{for(const [root,item] of tracked){if(!root.isConnected){tracked.delete(root);continue;}draw(root,item.data,(performance.now()-item.at)/1000);}},5000);
})();

;

/* ---- update108.js ---- */
;
/* Reorganize newer links without replacing their authorization or click handlers. */
(()=>{
 'use strict';
 const nav=document.querySelector('#navigation'); if(!nav)return;
 const groups=[
  ['نظرة عامة',['overview']],
  ['التشغيل والشواحن',['control','live','loadMonitor93','loadControl96','equipment','vehicleRegistry76','macVehicles74','operations19','maintenance','alerts']],
  ['الجلسات والتقارير',['orders','settlement58','tariffs','statements','attempts','queue','audit']],
  ['الزبائن والأساطيل',['customers','customerActivation68','points_admin','loyalty25','fleets','fleetInvoiceQueue68','bookings']],
  ['الموظفون والأرصدة',['operators','accounts19','cards','wallets','walletTopups73','handovers','shifts19']],
  ['خدمات المحطة والتواصل',['promotions37','products44','announcements44','customerFeedback68','profileRequests44']],
  ['إعدادات المحطة',['settings','archives']]
 ];
 const links=new Map([...nav.querySelectorAll('a[data-page]')].map(a=>[a.dataset.page,a]));
 const used=new Set(); nav.replaceChildren();
 for(const [title,keys] of groups){
  const items=keys.map(k=>links.get(k)).filter(a=>a&&!used.has(a)); if(!items.length)continue;
  const section=document.createElement('section');section.className='nav-group45';
  const heading=document.createElement('div');heading.className='nav-group-title45';heading.textContent=title;section.append(heading);
  for(const a of items){section.append(a);used.add(a)} nav.append(section);
 }
 const other=[...links.values()].filter(a=>!used.has(a));
 if(other.length){const section=document.createElement('section');section.className='nav-group45';const heading=document.createElement('div');heading.className='nav-group-title45';heading.textContent='أقسام أخرى';section.append(heading,...other);nav.append(section)}
 nav.dataset.ui108='1';
})();

;

// Customer prepaid credits: all-time totals and paginated history, read only.
async function customerTopups112(offset=0){
 const body=node('div','wallet-history112');
 dialog('سجل شحن الرصيد',body);body.append(notice('جارٍ تحميل سجل رصيدك…'));
 try{
  const r=await api('/customer/wallet-topups?limit=25&offset='+offset);
  if(!body.isConnected)return;
  body.replaceChildren();
  body.append(add(node('div','metrics'),
   metric('مجموع الرصيد المشحون',fmt(r.summary.topped_up_jod,3),'د.أ','جميع الشحنات المسجلة منذ فتح الحساب'),
   metric('الكاش باك',fmt(r.summary.cashback_jod,3),'د.أ','منفصل عن المبالغ المشحونة'),
   metric('هدايا الترحيب',fmt(r.summary.welcome_bonus_jod,3),'د.أ','رصيد هدية'),
   metric('المتاح حاليًا',fmt(r.available_jod,3),'د.أ','بعد خصم الحجوزات الجارية')));
  body.append(notice('هذا سجل الإضافات إلى رصيدك. استهلاك شحن السيارة والخصومات لا تدخل في مجموع الرصيد المشحون.'));
  const labels112={topup:'شحن رصيد',cashback:'كاش باك',welcome_bonus:'هدية ترحيبية'};
  body.append(r.items.length?table([['نوع الإضافة',x=>labels112[x.kind]],['المبلغ د.أ',x=>'＋ '+fmt(x.amount_jod,3)],['التاريخ والوقت',x=>dt(x.created_at)]],r.items):empty('لا توجد إضافات رصيد مسجلة','ستظهر شحنات رصيدك هنا عند إضافتها.'));
  const nav=node('div','form-actions');
  const prev=button('السابق',()=>customerTopups112(Math.max(0,offset-25)));prev.disabled=offset===0;
  const next=button('التالي',()=>customerTopups112(offset+25));next.disabled=offset+r.items.length>=Number(r.summary.count);
  nav.append(prev,node('span','',r.summary.count?`${offset+1}–${offset+r.items.length} من ${r.summary.count}`:'0 حركة'),next);body.append(nav);
 }catch(e){if(body.isConnected)body.replaceChildren(notice(e.message||'تعذر تحميل السجل',true),button('إعادة المحاولة',()=>customerTopups112(offset)));}
}
