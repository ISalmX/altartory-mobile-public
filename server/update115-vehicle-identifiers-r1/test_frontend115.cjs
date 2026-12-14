const fs=require('fs'),vm=require('vm'),assert=require('assert');
const row={record_type:'vehicle',vehicle_id:7,chassis_number:'WDBFA67E1RF086651',customer_id:53,plate_code:'11',plate_digits:'7764',vehicle_type:'Test'};
const requests=[],buttons=[];let columns,form;
function node(){return {children:[],value:'',checked:false,append(...items){this.children.push(...items)},replaceChildren(){},querySelector(){return {value:'',addEventListener(){}}},addEventListener(){}}}
const context={pages:{},renderers:{},node,$:()=>null,field:node,button:(title,run)=>{const b={title,run};buttons.push(b);return b},panel:node,table:(c)=>{columns=c;return node()},toast:()=>{},load:()=>{},dt:x=>x,confirm:()=>true,setTimeout,clearTimeout,URLSearchParams,editForm:(title,fields,save,help)=>{form={title,fields,save,help}},api:async(path,method='GET',data)=>{requests.push({path,method,data});return path.endsWith('/customers')?[{id:53,full_name:'Test',phone:'test'}]:[row]}};
vm.runInNewContext(fs.readFileSync(__dirname+'/files/static/update76.js','utf8'),context);
(async()=>{
 await context.renderers.vehicleRegistry76();columns.find(c=>c[0]==='الإجراء')[1](row);
 await buttons.find(b=>b.title==='تعديل رقم الشصي').run();
 assert(form.fields[0][1]==='chassis_number');assert(form.fields.some(f=>f[1]==='confirmed'));
 await assert.rejects(form.save({chassis_number:'90.12.A1.70.05.9F',confirmed:false}));
 assert(!requests.some(r=>r.method==='PUT'));
 await form.save({chassis_number:'WDBFA67E1RF086652',confirmed:true});
 const write=requests.find(r=>r.method==='PUT');assert.equal(write.path,'/api/vehicle-registry/vehicles/7/identifier');assert.equal(write.data.chassis_number,'WDBFA67E1RF086652');assert.equal(write.data.expected_identifier,row.chassis_number);
 await buttons.find(b=>b.title==='إضافة MAC').run();assert(form.fields[0][1]==='mac_address');await form.save({mac_address:'90.12.A1.70.05.9F',confirmed:true});assert(requests.some(r=>r.path==='/api/vehicle-registry/vehicles/7/mac'&&r.data.mac_address==='90.12.A1.70.05.9F'));
 console.log('PASS: real website renderer exposes identifier edit, requires confirmation and sends expected old VIN and a separate exact MAC');
})().catch(e=>{console.error(e);process.exit(1)});
