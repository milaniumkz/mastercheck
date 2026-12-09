import {roles,access,fixture,criteria,change,money,pct,payable,refundable,workerShare,platformFee} from './model.mjs';
const $=s=>document.querySelector(s);
const esc=value=>String(value??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const tabNames={orders:['▤','Заказы'],moderation:['✓','Модерация'],quality:['◇','Отдел качества'],support:['◈','Поддержка'],finance:['₸','Финансы'],settings:['⚙','Настройки']};
let role='admin',tab='orders',state=fixture(),action=null,source=null;
const title=(tag,h,p)=>'<p class="kicker">'+esc(tag)+'</p><h1>'+esc(h)+'</h1><p class="sub">'+esc(p)+'</p>';
const badge=(t,w=false)=>'<span class="pill'+(w?' warn':'')+'">'+esc(t)+'</span>';
const btn=(t,a,id='',alt=false,disabled=false)=>'<button type="button" class="action'+(alt?' alt':'')+'" data-operation="'+esc(a)+'" data-id="'+esc(id)+'"'+(disabled?' disabled':'')+'>'+esc(t)+'</button>';
const txt=(t,v)=>'<span>'+esc(t)+': <span class="fact-value">'+esc(v)+'</span></span>';
const card=(id,h,status,content)=>'<article class="card"><span class="caption">'+esc(id)+'</span><div class="rowhead"><h2>'+esc(h)+'</h2>'+status+'</div>'+content+'</article>';
const list=items=>'<ul class="list">'+items.map(t=>'<li>'+esc(t)+'</li>').join('')+'</ul>';
const orderState=o=>o.refund==='returned'?'Возврат завершён':o.refund==='review'?'Проверка возврата':o.issue?'Претензия':o.payout==='settled'?'Выплата сверена':o.accepted?'Принято клиентом':'Ожидает приёмки';
const orders=()=>title('Операционный обзор','Заказы в работе','Приёмка клиентом, контроль качества и статус расчётов видны отдельно.')+
 '<div class="grid section">'+[['Всего заказов',state.orders.length],['Претензии в работе',state.cases.filter(x=>x.state!=='resolved').length],['К выплате',state.orders.filter(payable).length]].map(([x,n])=>'<div class="card hero"><span class="caption">'+esc(x)+'</span><div class="metric">'+n+'</div></div>').join('')+'</div>'+
 '<div class="rows section">'+state.orders.map(o=>card(o.id,o.title,badge(orderState(o),o.issue),'<p class="sub">'+esc(o.worker)+'</p><div class="facts">'+txt('Оплачено через Kaspi',money(o.total))+txt('Комиссия заказа',pct(o.rate))+'</div>')).join('')+'</div>';
const moderation=()=>title('Проверка исполнителей','Анкеты мастеров','Проверьте личность, заявленные работы и портфолио. В учебном кабинете нет копий документов.')+
 '<div class="rows section">'+state.apps.map(a=>card(a.id,a.name,badge({review:'На проверке',approved:'Одобрена',revision:'Нужно уточнение'}[a.state],a.state==='revision'),
  '<p class="sub">'+esc(a.category)+'</p>'+list(['Личность: '+(a.proof?'подтверждена в примере':'не подтверждена'),'Работы: '+(a.works.join(', ')||'не указаны'),'Портфолио: '+(a.portfolio||'не добавлено')])+
  (a.feedback?'<p class="sub">'+esc(a.feedback)+'</p>':'')+(a.state==='review'?'<div class="actions">'+btn('Одобрить','approve',a.id,false,!a.proof||!a.works.length||!a.portfolio)+btn('Запросить уточнение','revision',a.id,true)+'</div>':''))).join('')+'</div>';
const quality=()=>title('Павлодар · Выездная проверка','Отдел качества','Выезд оплачивается отдельно. Отчёт не заменяет приёмку и не запускает выплату.')+
 '<div class="rows section">'+state.inspections.map(q=>card(q.id+' / '+q.order,'Проверка результата',badge({scheduled:'Назначен выезд',passed:'Отчёт сохранён',defect:'Акт несоответствия'}[q.state],q.state==='defect'),'<div class="facts">'+txt('Когда',q.time)+txt('Место',q.where)+'</div>'+
 (q.state==='scheduled'&&role==='inspector'?'<div class="actions">'+btn('Заполнить отчёт','report',q.id)+'</div>':q.note?'<p class="section">'+esc(q.note)+'</p>'+list(q.checks):''))).join('')+'</div>';
const support=()=>title('Проверка обстоятельств','Претензии','Передача на проверку возврата не означает, что деньги уже возвращены.')+
 '<div class="rows section">'+state.cases.map(c=>card(c.id+' / '+c.order,'Претензия по заказу',badge({open:'Открыта','refund-review':'Финансовая проверка',resolved:'Возврат сверён'}[c.state],c.state!=='resolved'),'<p>'+esc(c.description)+'</p>'+
 (role==='support'&&c.state==='open'?'<div class="actions">'+btn('На проверку возврата','refund-review',c.id)+'</div>':''))).join('')+'</div>';
const finance=()=>title('Сверка банковских операций','Финансы','Только учебные суммы и ссылки. Выплаты выполняются вручную после приёмки. Возврат привязан к исходной оплате.')+
 '<div class="rows section">'+state.orders.map(o=>{const p=payable(o),r=refundable(o);return card(o.id,o.title,badge(orderState(o),o.issue),
  '<div class="facts">'+txt('Оплата',money(o.total))+txt('Комиссия заказа',money(platformFee(o)))+txt('Доля мастера',money(workerShare(o)))+'</div>'+
  (o.reference?'<p class="section sub">Номер операции: '+esc(o.reference)+'</p>':'')+
  (p||r?'<div class="actions">'+btn(p?'Сверить ручную выплату':'Сверить возврат',p?'payout-settle':'refund-settle',o.id)+'</div>':''));}).join('')+'</div>';
const settings=()=>title('Правила площадки','Настройки','Изменения применяются к новым заказам. Ставка в согласованных сметах не меняется.')+
 '<div class="grid section">'+card('Комиссия','Ставка по новым заказам',badge(pct(state.rate)),'<p class="sub">Текущая ставка на новые сделки.</p><div class="actions">'+btn('Изменить ставку','commission')+'</div>')+
 card('Канал входа','WhatsApp Business',badge(state.wa,true),'<p class="sub">В рабочей версии нужен официальный процесс подключения Meta. QR или код показывает поставщик, если способ доступен.</p><div class="actions">'+btn('Показать этапы подключения','wa-status','',true)+'</div>')+'</div>'+
 '<div class="card section"><h2>Журнал этой сессии</h2>'+(state.audit.length?list(state.audit.map(a=>[a.text,a.id,roles[a.role]].join(' · '))):'<p class="sub">Пока записей нет.</p>')+'</div>';
const views={orders,moderation,quality,support,finance,settings};
function render(focus=false){
 if(!access[tab].includes(role))tab='orders';
 $('#nav').innerHTML=Object.entries(tabNames).filter(([k])=>access[k].includes(role)).map(([k,[icon,label]])=>'<button type="button" data-tab="'+k+'"'+(k===tab?' aria-current="page"':'')+'><span aria-hidden="true" class="nav-icon">'+icon+'</span>'+label+'</button>').join('');
 $('#workspace').innerHTML=views[tab]();if(focus)$('#workspace').focus();
}
function toast(t){const el=$('#status');el.hidden=false;el.textContent=t;clearTimeout(toast.t);toast.t=setTimeout(()=>{el.hidden=true},4100);}
const names={approve:'Одобрить анкету?',revision:'Запросить уточнение',report:'Отчёт по осмотру','refund-review':'Передать на проверку возврата?','payout-settle':'Сверить выплату?','refund-settle':'Сверить возврат?',commission:'Изменить ставку','wa-status':'Подключение WhatsApp Business'};
const comment=(label,min)=>'<label class="field">'+label+'<textarea name="note" minlength="'+min+'" maxlength="600" required></textarea></label>';
function openDialog(button){
 action={type:button.dataset.operation,id:button.dataset.id};source=button;
 const d=$('#dialog'),t=action.type;let fields='';
 if(t==='revision'||t==='refund-review')fields=comment(t==='revision'?'Что нужно исправить?':'Основание для проверки (на учебном примере)',t==='revision'?5:12);
 if(t==='report')fields='<label class="field">Результат <select name="result" required><option value="">Выберите</option><option value="passed">Соответствует</option><option value="defect">Есть несоответствие</option></select></label>'+criteria.map(x=>'<label class="check"><input name="checks" type="checkbox" value="'+esc(x)+'">'+esc(x)+'</label>').join('')+comment('Что проверили и какие доказательства собрали?',12);
 if(t==='payout-settle'||t==='refund-settle')fields='<p class="sub">Операция не отправляется в банк. Запишите только демонстрационный номер.</p><label class="field">Номер из демо-выписки<input name="reference" placeholder="DEMO-48207" maxlength="37" required></label><label class="check"><input name="confirm" type="checkbox" required>Я сверил эту операцию в учебном примере</label>';
 if(t==='commission')fields='<label class="field">Комиссия, %<input type="number" name="percent" min="0" max="100" step="0.01" value="'+(state.rate/100)+'" required></label><p class="sub">В уже согласованных сметах ничего не изменится.</p>';
 if(t==='wa-status')fields=list(['Открыть официальный процесс подключения.','Дождаться проверки номера у поставщика.','Если предлагается QR или код, подтвердить в WhatsApp Business.','Проверить доставку тестового сообщения в закрытом контуре.'])+'<p class="sub">В этой версии QR, коды и настоящие сообщения не создаются.</p>';
 d.innerHTML='<form id="action-form"><h2 id="dialog-title">'+esc(names[t])+'</h2>'+fields+'<p class="err" role="alert" id="form-error" hidden></p><div class="actions"><button class="action" type="submit">'+(t==='wa-status'?'Отметить демо-этап':'Подтвердить')+'</button><button class="action alt" type="button" id="cancel-dialog">Отмена</button></div></form>';
 d.showModal();
}
$('#role').innerHTML=Object.entries(roles).map(([k,l])=>'<option value="'+k+'">'+esc(l)+'</option>').join('');
$('#role').addEventListener('change',e=>{if(Object.hasOwn(roles,e.target.value)){role=e.target.value;render();}});
document.addEventListener('click',e=>{const b=e.target.closest('button');if(!b)return;if(b.dataset.tab&&access[b.dataset.tab]?.includes(role)){tab=b.dataset.tab;render(true);return;}if(b.dataset.operation)openDialog(b);if(b.id==='cancel-dialog')$('#dialog').close();});
$('#dialog').addEventListener('close',()=>{if(source?.isConnected)source.focus();});
document.addEventListener('submit',e=>{
 if(e.target.id!=='action-form'||!action)return;e.preventDefault();
 const fd=new FormData(e.target),data=Object.fromEntries(fd.entries());data.id=action.id;data.checks=fd.getAll('checks');data.confirm=fd.has('confirm');
 if(data.percent!==undefined)data.rate=Math.round(Number(data.percent)*100);
 try{state=change(state,role,action.type,data);$('#dialog').close();render(true);toast(state.audit[0].text);}
 catch(x){const err=$('#form-error');err.hidden=false;err.textContent=x.message;}
});
render();
