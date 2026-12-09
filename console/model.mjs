export const roles={admin:'Администратор',moderator:'Модератор',inspector:'Отдел качества',support:'Поддержка',finance:'Финансы'};
export const access={orders:Object.keys(roles),moderation:['admin','moderator'],quality:['admin','inspector'],support:['admin','support'],finance:['finance'],settings:['admin']};
export const criteria=['Результат соответствует смете','Замечания проверены','Доказательства описаны'];
export function fixture(){return {rate:1200,wa:'Не подключён',audit:[],apps:[
 {id:'A-27',name:'Демо · Мастер А',category:'Сборка мебели',proof:true,works:['Сборка шкафа','Монтаж полок'],portfolio:'Сборка шкафа по схеме',state:'review'},
 {id:'A-28',name:'Демо · Мастер Б',category:'Уборка после ремонта',proof:false,works:['Уборка строительной пыли'],portfolio:'',state:'review'},
],orders:[
 {id:'MC-1042',title:'Сборка шкафа',worker:'Демо · Мастер А',total:40000,rate:1200,paid:true,accepted:false,issue:false,refund:'none',payout:'none',reference:''},
 {id:'MC-1038',title:'Сборка стеллажа',worker:'Демо · Мастер А',total:28000,rate:1200,paid:true,accepted:true,issue:false,refund:'none',payout:'requested',reference:''},
 {id:'MC-1034',title:'Уборка после ремонта',worker:'Демо · Мастер В',total:36000,rate:1000,paid:true,accepted:false,issue:true,refund:'none',payout:'none',reference:''},
],inspections:[
 {id:'Q-1042',order:'MC-1042',time:'Сегодня · 15:00',where:'Павлодар · демо-объект А',state:'scheduled',checks:[],note:''},
],cases:[{id:'S-12',order:'MC-1034',description:'Услуга не выполнена в полном объёме. Отказ от исправления зафиксирован в демо.',state:'open'}]};}
export const money=n=>new Intl.NumberFormat('ru-KZ',{maximumFractionDigits:0}).format(n)+' ₸';
export const pct=n=>(n/100).toLocaleString('ru-KZ')+'%';
export const payable=o=>o.paid&&o.accepted&&!o.issue&&o.refund==='none'&&o.payout==='requested';
export const refundable=o=>o.paid&&!o.accepted&&o.issue&&o.refund==='review'&&o.payout==='none';
const calc = o => Math.round(o.total*100*o.rate/10000);
export const platformFee=o=>calc(o)/100;
export const workerShare=o=>(o.total*100-calc(o))/100;
const bad=m=>{throw new Error(m)};
const need=(role,allowed)=>{if(!allowed.includes(role))bad('Действие недоступно этой роли.')};
const read=(arr,id)=>{const x=arr.find(e=>e.id===id);if(!x)bad('Запись не найдена.');return x};
const note=(v,l=12)=>{const x=String(v??'').trim();if(x.length<l||x.length>600)bad('Проверьте длину описания.');return x};
export function change(state,role,type,data={}){
 const s=structuredClone(state),id=data.id;let text;
 switch(type){
 case 'approve':case 'revision': {
  need(role,['moderator','admin']);const a=read(s.apps,id);
  if(a.state!=='review')bad('Решение по анкете уже принято.');
  if(type==='approve'){
   if(!a.proof||!a.works.length||!a.portfolio)bad('Сначала нужна подтверждённая личность, список работ и портфолио.');
   a.state='approved';text='Анкета одобрена';
  } else {a.feedback=note(data.note,5);a.state='revision';text='Запрошено уточнение';}break;
 }
 case 'report':{
  need(role,['inspector']);const q=read(s.inspections,id),o=read(s.orders,q.order);
  if(q.state!=='scheduled')bad('Отчёт уже отправлен.');if(o.accepted||!o.paid||o.refund!=='none')bad('По заказу нельзя оформить новый отчёт.');
  q.note=note(data.note);q.checks=[...new Set(data.checks??[])].filter(x=>criteria.includes(x));
  if(!q.checks.length)bad('Отметьте минимум один пункт проверки.');
  if(!['defect','passed'].includes(data.result))bad('Выберите результат осмотра.');
  if(data.result==='passed'&&q.checks.length!==criteria.length)bad('Для отметки «Соответствует» проверьте весь чек-лист.');
  q.state=data.result;if(q.state==='defect'){
   o.issue=true;s.cases.push({id:'S-'+(s.cases.length+30),order:o.id,description:q.note,state:'open'});text='Составлен акт несоответствия';
  } else text='Отчёт сохранён; требуется приёмка клиентом';break;
 }
 case 'refund-review':{
  need(role,['support']);const c=read(s.cases,id),o=read(s.orders,c.order);
  if(c.state!=='open'||o.refund!=='none'||o.accepted||!o.issue||!o.paid||o.payout!=='none')bad('Нельзя передать заказ на возврат.');
  c.note=note(data.note);c.state='refund-review';o.refund='review';text='Претензия передана на проверку возврата';break;
 }
 case 'payout-settle':case 'refund-settle':{
  need(role,['finance']);const o=read(s.orders,id),p=type==='payout-settle';
  if(p?!payable(o):!refundable(o))bad('Операция уже завершена или не соответствует условиям.');
  if(data.confirm!==true)bad('Подтвердите сверку с демо-выпиской.');
  const ref=String(data.reference??'').trim().toUpperCase();
  if(!/^DEMO-[A-Z0-9-]{5,32}$/.test(ref))bad('Используйте только учебную ссылку операции: DEMO-XXXXX.');
  if(s.orders.some(x=>x.reference===ref))bad('Этот демо-номер уже использован.');
  o.reference=ref;
  if(p){o.payout='settled';text='Сверена ручная выплата';}
  else{
   o.refund='returned';for(const c of s.cases)if(c.order===o.id)c.state='resolved';
   text='Сверен возврат по исходной операции';
  }break;
 }
 case 'commission':{
  need(role,['admin']);const v=Number(data.rate);
  if(data.rate===''||data.rate==null||!Number.isInteger(v)||v<0||v>10000)bad('Введите ставку от 0 до 100%.');
  s.rate=v;text='Ставка обновлена только для будущих заказов';break;
 }
 case 'wa-status':{
  need(role,['admin']);if(s.wa==='Демо: ожидание проверки')bad('Пример проверки уже запущен.');
  s.wa='Демо: ожидание проверки';text='Открыт учебный сценарий подключения';break;
 }
 default: bad('Неизвестное действие.');
 }
 s.audit.unshift({text,id:id??'—',role});return s;
}
