/* Phase 5: staged operations upgrade, loaded after premium UI and before app boot. */
(() => {
 const addField=(k,field)=>{if(!defs[k].fields.some(x=>x[0]===field[0]))defs[k].fields.push(field)};
 const addCol=(k,col)=>{if(!defs[k].cols.includes(col))defs[k].cols.push(col)};
 const g=groups.find(x=>x[0]==='Bookings & dispatch');
 g[2]=[['bookings','calendar','Bookings & dispatch']];
 defs.bookings.title='Bookings & dispatch';
 defs.bookings.fields.push(['pickup','Pickup location'],['destination','Destination'],['passengers','Passenger count','number']);
 defs.bookings.cols.push('pickup','destination');
 defs.payments.fields.push(['transactionId','Transaction ID / bank reference'],['notes','Payment notes','textarea']);
 defs.payments.cols.push('transactionId');
 defs.expenses.fields.push(['method','Paid from',['Cash','Bank transfer','Mobile money','Card']],['transactionId','Expense payment / voucher reference']);
 defs.expenses.cols.push('method','transactionId');
 defs.fleet.fields.find(x=>x[0]==='status')[2].push('Pending verification');
 defs.fleet.fields.find(x=>x[0]==='rate')[1]='Internal hire rate (UGX)';
 defs.tasks.fields.push(['assignee','Assigned staff member','@staff']);
 defs.tasks.cols.push('assignee');
 defs.drivers.fields.push(['email','Verified account email','email']);defs.drivers.cols.push('email');
 groups.find(x=>x[0]==='Finance & business documents')[2].splice(1,0,['ledger','wallet','Accounting ledger']);
 groups.find(x=>x[0]==='Enterprise operations')[2].push(['notifications','bell','Notifications']);
 const prevTitle=title; title=k=>({ledger:'Accounting ledger',notifications:'Notifications',schedule:'Bookings & dispatch'}[k]||prevTitle(k));
 const prevGo=go; go=k=>{if(mode==='demo')addCatalogueModels();return prevGo(k==='schedule'?'bookings':k)};
 const prevCell=cell; cell=(k,r,c)=>c==='assignee'?e(r.assignee?display('staff',r.assignee):'Department only'):prevCell(k,r,c);
 const prevValidate=validate;
 validate=(k,r)=>{
   if(['payments','expenses','invoices','bookings','quotes'].includes(k)&&!LXAccounting.validAmount(r.amount))return 'Amount must be a positive whole UGX value.';
   if(k==='payments'){
      if(editing?.existing?.id)return 'Posted payment is locked. Contact finance for a controlled correction.';
      const err=LXAccounting.referenceError(db,r);if(err)return err;
      r.transactionId=String(r.transactionId||'').trim();
      if(r.date>date(0))return 'Payment date cannot be in the future.';
   }
   if(k==='expenses'){
      if(editing?.existing?.id)return 'Posted expense is locked. A correction workflow is required.';
      if(r.date>date(0))return 'Expense payment date cannot be in the future.';
      if(!String(r.transactionId||'').trim())return 'Enter an expense voucher or transaction reference.';
      if(db.expenses.some(x=>LXAccounting.normalizeReference(x.transactionId)===LXAccounting.normalizeReference(r.transactionId)))return 'Expense reference already recorded.';
   }
   if(k==='invoices'&&r.status!=='Draft')r.issueDate=r.issueDate||date(0);
   if(k==='drivers'&&mode==='cloud'&&(!r.email||!/^\S+@\S+\.\S+$/.test(r.email)))return 'Enter the chauffeur account email.';
   if(k==='bookings'){
      const v=lookup('fleet',r.vehicle), d=lookup('drivers',r.driver), c=officialFleet.find(x=>x.slug===v?.catalogueSlug||x.name===v?.name);
      if(!v||!d)return 'Select a registered vehicle and chauffeur.';
      if(mode==='cloud'&&active(r)&&!d.email)return 'Add the chauffeur account email before assigning the booking.';
      if(!Number.isSafeInteger(r.passengers)||r.passengers<1)return 'Enter a positive passenger count.';
      if(c&&!LXMulti.extras(r).length&&r.passengers>c.passengers)return 'Passenger count exceeds advertised capacity ('+c.passengers+').';
      if(!r.pickup?.trim()||!r.destination?.trim())return 'Enter pickup and destination.';
      const old=editing?.existing;
      if(old?.status==='Completed'&&r.status!=='Completed')return 'Completed bookings cannot be reopened without finance review.';
      if(r.status==='Cancelled'&&db.invoices.some(i=>i.booking===r.id&&i.status!=='Draft'))return 'Issued invoice exists: finance must process a credit note before cancellation.';
      if(r.status==='Completed'){if(r.end>date(0))return 'Cannot complete a future service.';r.completedDate=r.completedDate||date(0)}
   }
   if(k==='tasks'&&mode==='cloud'&&r.assignee&&!lookup('staff',r.assignee)?.email)return 'Add the staff account email before assigning the task.';
   if(k==='tasks'&&r.assignee&&lookup('staff',r.assignee)?.status!=='Active')return 'Select an active staff member.';
   if(k==='tasks'&&mode==='cloud'&&!r.assignee)return 'Select an active staff member for this assignment.';
   return prevValidate(k,r);
 };
 const prevOpen=openForm;
 openForm=(k,existing={},prefill={},after=null)=>{
   if(k==='bookings'&&existing.status==='Completed'){alert('Completed booking is locked for accounting integrity.');return}
   if(['payments','expenses'].includes(k)&&existing.id){alert('Posted financial records are read-only.');return}
   const result=prevOpen(k,existing,prefill,after);
   if(!$('modal').open)return result;
   if(k==='payments'){const ref=$('form').elements.namedItem('transactionId');if(ref)ref.required=false;}
   if(k==='drivers'&&mode==='demo')$('form').elements.namedItem('email').required=false;
   if(k==='tasks'){const a=$('form').elements.namedItem('assignee');if(a)a.required=mode==='cloud';}
   return result;
 };
 const prevActions=actions;
 actions=(k,r)=>{let a=prevActions(k,r);if(['payments','expenses'].includes(k)||(k==='bookings'&&r.status==='Completed'))a=a.replace(btn('Edit','edit',r.id),'');return a};
 function matchVehicle(v){return officialFleet.find(c=>c.slug===v.catalogueSlug||c.name.toLowerCase()===String(v.name||'').toLowerCase())}
 function addCatalogueModels(){
   for(const c of officialFleet){
      const existing=db.fleet.find(v=>matchVehicle(v)?.slug===c.slug);
      if(existing){existing.catalogueSlug=c.slug;continue}
      db.fleet.push({id:id('V'),name:c.name,plate:'',status:'Pending verification',rate:c.startingPrice,service:'',catalogueSlug:c.slug});
   }
 }
 function catalogueImport(){
   if(blocked&&mode==='cloud')return alert('Refresh before editing.');
   if(mode==='cloud'&&!confirm('Import catalogue models as pending verification? No registrations or live availability will be assumed.'))return;
   addCatalogueModels();
   save('Official fleet catalogue imported; new vehicles pending verification');
 }
 cardsFleet=rows=>rows.length?'<div class="fleetgrid">'+rows.map(r=>{
    const c=matchVehicle(r);
    return '<article class="vehicle"><div class="vehicleart official-vehicle">'+(c?'<img loading="lazy" decoding="async" src="'+e(c.localImage)+'" data-official-image="'+e(c.imageSource)+'" alt="'+e(c.name)+'">':'<span>Photo not supplied</span>')+'</div><div class="vehiclebody">'+badge(r.status)+'<h2>'+e(r.name)+'</h2><p>'+e(r.plate||'Registration not verified')+'</p>'+(c?'<p>'+e(c.category)+' · '+c.passengers+' passengers</p><p>'+e(c.features.join(' · '))+'</p><p>'+e(c.description)+'</p><p class="money-val"><b>'+money(c.startingPrice)+'</b> · published town service from</p>':'')+'<p>Next service: '+e(r.service||'Not recorded')+'</p><div class="actions">'+actions('fleet',r)+'</div></div></article>'
 }).join('')+'</div>':'<p>No registered vehicles.</p>';
 document.addEventListener('error',ev=>{const img=ev.target;if(img instanceof HTMLImageElement&&img.dataset.officialImage){const source=img.dataset.officialImage;delete img.dataset.officialImage;img.src=source;img.addEventListener('error',()=>{img.replaceWith(document.createTextNode('Official photo unavailable'))},{once:true})}},true);
 // Initial demo only; never write catalogue entries into the cloud implicitly.
 if(mode==='demo'){addCatalogueModels();try{localStorage.setItem('luxoriax-os-v1',JSON.stringify(db))}catch{}}
 const priorAlerts=alerts;alerts=()=>priorAlerts().filter(a=>!db.fleet.some(v=>!v.service&&a==='Service due soon: '+v.name));
 const noticeRows=()=>{
   const out=[];
   for(const b of db.bookings.filter(x=>active(x)))out.push({key:'booking:'+b.id+':'+b.driver+':'+b.start+':'+b.end+':'+b.status,title:'Chauffeur assignment · '+b.id,body:LXMulti.drivers(b).map(x=>display('drivers',x)).join(', ')+' · '+LXMulti.vehicles(b).map(x=>display('fleet',x)).join(', ')+' · '+b.start+' to '+b.end,page:'bookings'});
   for(const t of db.tasks.filter(x=>x.status!=='Completed'))out.push({key:'task:'+t.id+':'+t.assignee+':'+t.due+':'+t.status,title:'Task assignment · '+t.name,body:(t.assignee?display('staff',t.assignee):t.owner)+' · due '+t.due,page:'tasks'});
   for(const a of alerts())out.push({key:'alert:'+a,title:a,body:'Requires attention',page:'overview'});
   return out;
 };
 const readKey=()=> 'lx-notices-'+mode+'-'+(mode==='cloud'?user?.id||user?.email:'local');
 const readSet=()=>{try{return new Set(JSON.parse(localStorage.getItem(readKey())||'[]'))}catch{return new Set()}};
 function noticePage(){const rows=noticeRows(),read=readSet();return intro('Notifications','Assignment and deadline alerts in the management workspace. Read state is local to this browser.','<button class="btn" data-read-all>Mark all read</button>')+'<section class="panel">'+(rows.map(x=>'<div class="event notice-row"><div><b>'+e(x.title)+'</b> '+(!read.has(x.key)?'<span class="pill good">Unread</span>':'')+'<small>'+e(x.body)+'</small></div><div class="actions"><button class="small" data-read-notice="'+e(x.key)+'">Mark read</button><button class="small" data-go="'+x.page+'">Open</button></div></div>').join('')||'<p>No active notifications.</p>')+'</section>'}
 function ledgerPage(){const j=LXAccounting.journal(db),t=j.totals;return intro('Accounting ledger','Balanced operational journal from issued invoices, completed services, receipts and paid expenses. Not a statutory ledger.','<button class="btn" data-ledger-export>Export journal CSV</button>')+'<div class="cards">'+card('Receivables',money(t['Accounts receivable']||0),'Unpaid billed amounts')+card('Earned revenue',money(-(t['Service revenue']||0)),'Completed services')+card('Deferred revenue',money(-(t['Deferred service revenue']||0)),'Billed but not completed')+card('Operating contribution',money(-(t['Service revenue']||0)-(t['Operating expense']||0)),'Earned revenue less paid operating expenses')+'</div><section class="panel"><h2>Trial balance</h2><div class="tablewrap"><table><thead><tr><th>Account</th><th>Debit balance</th><th>Credit balance</th></tr></thead><tbody>'+Object.entries(t).map(([a,n])=>'<tr><td>'+e(a)+'</td><td class="money-val">'+money(Math.max(n,0))+'</td><td class="money-val">'+money(Math.max(-n,0))+'</td></tr>').join('')+'</tbody></table></div><p>Journal totals: '+(j.debit===j.credit?'Balanced':'Out of balance')+'</p></section><section class="panel"><h2>Reconciliation exceptions · '+j.issues.length+'</h2>'+j.issues.map(x=>'<p>'+e(x)+'</p>').join('')+'</section><section class="panel"><h2>Journal lines</h2><div class="tablewrap"><table><thead><tr><th>Date</th><th>Document number</th><th>Description</th><th>Account</th><th>Debit</th><th>Credit</th></tr></thead><tbody>'+j.entries.map(x=>'<tr><td>'+e(x.date||'Unverified')+'</td><td>'+e(x.reference)+'</td><td>'+e(x.description)+'</td><td>'+e(x.account)+'</td><td class="money-val">'+money(x.debit)+'</td><td class="money-val">'+money(x.credit)+'</td></tr>').join('')+'</tbody></table></div></section>'}
 const prevRender=render;render=()=>{
   if(page==='ledger'||page==='notifications'){$('view').innerHTML=page==='ledger'?ledgerPage():noticePage();$('crumb').textContent='Workspace / '+title(page);navDraw();}
   else{prevRender();if(page==='finance')$('view').insertAdjacentHTML('afterbegin','<section class="panel"><div class="toolbar"><b>Accounting journal and reconciliation</b><button class="btn" data-go="ledger">Open ledger</button></div></section>');if(page==='fleet')$('view').insertAdjacentHTML('afterbegin','<section class="panel"><div class="toolbar"><div><b>Official catalogue · '+officialFleet.length+' models</b><p class="hint">Catalogue rates are not live quotes. Verify registration and availability before dispatch.</p></div><button class="btn" data-import-fleet>Import official models</button></div></section>')}
   const bell=document.querySelector('[data-lx="alerts"]');if(bell){const n=noticeRows().filter(x=>!readSet().has(x.key)).length;bell.innerHTML=icon('bell')+(n?'<span class="notice-count">'+n+'</span>':'');bell.setAttribute('aria-label',n+' unread notifications')}
 };
 document.addEventListener('click',ev=>{const b=ev.target.closest('button');if(!b)return;
   if(b.dataset.lx==='alerts'){ev.stopImmediatePropagation();go('notifications');return}
   if(b.hasAttribute('data-import-fleet')){catalogueImport();return}
   if(b.hasAttribute('data-read-all')||b.dataset.readNotice){const set=readSet();if(b.hasAttribute('data-read-all'))noticeRows().forEach(x=>set.add(x.key));else set.add(b.dataset.readNotice);try{localStorage.setItem(readKey(),JSON.stringify([...set]))}catch{}render()}
   if(b.hasAttribute('data-ledger-export')){const q=x=>'"'+String(x??'').replace(/^[=+@-]/,"'$&").replaceAll('"','""')+'"', j=LXAccounting.journal(db),rows=[['Date','Reference','Description','Account','Debit','Credit'],...j.entries.map(x=>[x.date,x.reference,x.description,x.account,x.debit,x.credit])],u=URL.createObjectURL(new Blob([rows.map(r=>r.map(q).join(',')).join('\r\n')],{type:'text/csv'})),a=document.createElement('a');a.href=u;a.download='luxoriax-journal.csv';a.click();setTimeout(()=>URL.revokeObjectURL(u),1000)}
 },true);
 const prevLive=livePreview;livePreview=()=>{prevLive();if(draftKind==='payments'){let r=draftRecord(),p=$('liveDocument')?.querySelector('.draft-details');if(p)p.insertAdjacentHTML('beforeend','<div><small>PAYMENT METHOD</small><b>'+e(r.method||'Not selected')+'</b></div><div><small>TRANSACTION ID</small><b>'+e(r.transactionId||'Not entered')+'</b></div>')}};
})();
