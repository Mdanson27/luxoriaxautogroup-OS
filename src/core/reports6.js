/* Management reports. All amounts in UGX. No invented balances or tax liabilities. */
const LXReports=(()=>{
 const list=(d,k)=>Array.isArray(d[k])?d[k]:[], n=x=>Number(x||0), sum=(a,k='amount')=>a.reduce((s,r)=>s+n(r[k]),0), by=(a,key)=>a.reduce((m,r)=>{const k=key(r)||'Unallocated';(m[k]||=[]).push(r);return m},Object.create(null));
 const specs=[
 ['income','Operating income statement','Finance'],['trial','Trial balance (recorded activity)','Finance'],['position','Recorded financial position — incomplete','Finance'],['cash','Cash movements','Finance'],['journal','General journal','Finance'],['receivables','Receivables ageing','Finance'],['invoices','Invoice register','Finance'],['receipts','Receipt register','Finance'],['expenses','Expense register','Finance'],['expenseCategory','Expenses by category','Finance'],['cashAccount','Cash movements by account','Finance'],['deferred','Deferred service revenue','Finance'],['reconcile','Reconciliation exceptions','Finance'],
 ['vehicleSales','Vehicle booking sales','Fleet'],['vehicleRevenue','Vehicle earned revenue','Fleet'],['vehicleCosts','Vehicle operating expenses','Fleet'],['vehicleMargin','Vehicle contribution','Fleet'],['tripMargin','Booking contribution','Fleet'],['fuel','Fuel expense register','Fleet'],['maintenance','Maintenance expenses','Fleet'],['utilization','Booked vehicle days','Fleet'],['bookingRegister','Booking register','Fleet'],['chauffeur','Chauffeur assignments','Fleet'],
 ['payroll','Payroll payment register','People'],['employeeCost','Net payroll paid by employee','People'],['payrollDeductions','Recorded payroll deductions','People'],
 ['customers','Customer booking value','Commercial'],['pipeline','Enquiry pipeline','Commercial'],['campaign','Campaign budget and recorded spend','Commercial'],['channel','Acquisition channel performance','Commercial']
 ].map(([id,title,category])=>({id,title,category}));
 function report(d,j,key,from,to){
 const inRange=x=>!!x&&(!from||x>=from)&&(!to||x<=to), through=x=>!!x&&(!to||x<=to), allB=list(d,'bookings'), allI=list(d,'invoices').filter(i=>i.status==='Issued'), allP=list(d,'payments'), allE=list(d,'expenses'), fleet=list(d,'fleet'), staff=list(d,'staff'), leads=list(d,'leads'), campaigns=list(d,'campaigns'), find=(a,id)=>a.find(x=>x.id===id), name=(a,id)=>find(a,id)?.name||id||'Unallocated', bFor=i=>find(allB,i?.booking), pBooking=p=>bFor(find(allI,p.invoice)), booked=allB.filter(b=>b.status!=='Cancelled'&&inRange(b.start)), inv=allI.filter(i=>inRange(i.issueDate)), pay=allP.filter(p=>inRange(p.date)), exp=allE.filter(x=>inRange(x.date)), earned=allI.filter(i=>{const b=bFor(i);return b?.status==='Completed'&&inRange([i.issueDate,b.completedDate].filter(Boolean).sort().pop())}), payroll=exp.filter(x=>x.category==='Payroll'), lines=j.entries.filter(x=>inRange(x.date)), cumulative=j.entries.filter(x=>through(x.date)), balanceRows=(a)=>Object.entries(by(a,x=>x.account)).map(([k,v])=>[k,sum(v,'debit'),sum(v,'credit'),sum(v,'debit')-sum(v,'credit')]), expenseTable=a=>a.map(x=>[x.id,x.date,x.category,name(fleet,x.vehicle),x.booking||'',x.amount,x.transactionId||'']), periodEnd=to||new Date().toISOString().slice(0,10);
 const output=(columns,rows,note='')=>({columns,rows,note});
 const grouped=(a,k,measure='amount')=>Object.entries(by(a,k)).map(([x,v])=>[x,v.length,sum(v,measure)]);
 const vehicleRows=fn=>fleet.map(v=>[v.name,...fn(v)]);
 const receivable=allI.filter(i=>through(i.issueDate)).map(i=>{let paid=sum(allP.filter(p=>p.invoice===i.id&&through(p.date))),due=n(i.amount)-paid,days=i.due?Math.max(0,Math.floor((Date.parse(periodEnd)-Date.parse(i.due))/86400000)):null;return [i.id,bFor(i)?.customer||'',i.due||'',due,days===null?'Unknown':days===0?'Current':days<=30?'1–30':days<=60?'31–60':days<=90?'61–90':'90+']}).filter(r=>r[3]>0);
 const costsFor=v=>exp.filter(x=>x.vehicle===v.id), revFor=v=>earned.filter(i=>bFor(i)?.vehicle===v.id);
 switch(key){
 case 'income':return output(['Item','UGX'],[['Earned service revenue',sum(earned)],['Non-payroll paid expenses',sum(exp.filter(x=>x.category!=='Payroll'))],['Net payroll paid',sum(payroll)],['Operating contribution',sum(earned)-sum(exp)]],'Cash-paid expenses only; not a full accrual or statutory profit and loss.');
 case 'trial':return output(['Account','Debit movements','Credit movements','Net debit'],balanceRows(cumulative),'Cumulative dated journal activity through end date; no opening balances.');
 case 'position':return output(['Account','Debit movements','Credit movements','Net debit'],balanceRows(cumulative).filter(r=>!['Service revenue','Operating expense'].includes(r[0])),'Partial position only. Opening capital, assets, liabilities and tax balances not configured.');
 case 'cash':return output(['Item','UGX'],[['Collections',sum(pay)],['Paid expenses',sum(exp)],['Net operating cash movement',sum(pay)-sum(exp)]],'Excludes financing, investment and opening balances.');
 case 'journal':return output(['Date','Document reference','Description','Account','Debit','Credit'],lines.map(x=>[x.date,x.reference,x.description,x.account,x.debit,x.credit]));
 case 'receivables':return output(['Invoice','Customer','Due','Outstanding UGX','Age bucket'],receivable,'As of end date; invoices without issue dates excluded.');
 case 'invoices':return output(['Invoice','Booking','Issue date','Due date','UGX'],inv.map(x=>[x.id,x.booking,x.issueDate,x.due,x.amount]));
 case 'receipts':return output(['Receipt','Invoice','Date','Method','Transaction ID','UGX'],pay.map(x=>[x.id,x.invoice,x.date,x.method,x.transactionId||'',x.amount]));
 case 'expenses':return output(['Voucher','Date','Category','Vehicle','Booking','UGX','Reference'],expenseTable(exp));
 case 'expenseCategory':return output(['Category','Count','UGX'],grouped(exp,x=>x.category));
 case 'cashAccount':return output(['Method','Receipts UGX','Expenses UGX','Net UGX'],[...new Set([...pay,...exp].map(x=>x.method||'Unclassified'))].map(m=>{let p=sum(pay.filter(x=>(x.method||'Unclassified')===m)),q=sum(exp.filter(x=>(x.method||'Unclassified')===m));return [m,p,q,p-q]}));
 case 'deferred':return output(['Invoice','Booking','UGX'],allI.filter(i=>through(i.issueDate)&&!(bFor(i)?.status==='Completed'&&through(bFor(i)?.completedDate))).map(i=>[i.id,i.booking,i.amount]),'As of end date.');
 case 'reconcile':return output(['Exception'],j.issues.map(x=>[x]),'All-time exceptions, including missing historical dates and references.');
 case 'vehicleSales':return output(['Vehicle','Bookings','Booking value UGX'],vehicleRows(v=>{let a=booked.filter(b=>b.vehicle===v.id);return [a.length,sum(a)]}));
 case 'vehicleRevenue':return output(['Vehicle','Earned revenue UGX'],vehicleRows(v=>[sum(revFor(v))]));
 case 'vehicleCosts':return output(['Vehicle','Paid expenses UGX'],vehicleRows(v=>[sum(costsFor(v))]));
 case 'vehicleMargin':return output(['Vehicle','Earned revenue','Paid costs','Contribution'],vehicleRows(v=>[sum(revFor(v)),sum(costsFor(v)),sum(revFor(v))-sum(costsFor(v))]),'Excludes unallocated overhead.');
 case 'tripMargin':return output(['Booking','Vehicle','Earned revenue','Linked paid costs','Contribution'],allB.filter(b=>booked.includes(b)||earned.some(i=>i.booking===b.id)||exp.some(x=>x.booking===b.id)).map(b=>{let r=sum(earned.filter(i=>i.booking===b.id)),c=sum(exp.filter(x=>x.booking===b.id));return [b.id,name(fleet,b.vehicle),r,c,r-c]}),'Only explicitly linked paid costs.');
 case 'fuel':return output(['Voucher','Date','Category','Vehicle','Booking','UGX','Reference'],expenseTable(exp.filter(x=>x.category==='Fuel')));
 case 'maintenance':return output(['Voucher','Date','Category','Vehicle','Booking','UGX','Reference'],expenseTable(exp.filter(x=>x.category==='Maintenance')));
 case 'utilization':return output(['Vehicle','Booked days'],vehicleRows(v=>{let days=new Set();for(const b of allB.filter(x=>x.vehicle===v.id&&x.status!=='Cancelled')){let a=Date.parse(from&&from>b.start?from:b.start),z=Date.parse(to&&to<b.end?to:b.end);for(let t=a;t<=z&&t<a+3660*86400000;t+=86400000)days.add(t)}return [days.size]}),'Unique calendar days reserved, not measured mileage or actual vehicle use.');
 case 'bookingRegister':return output(['Booking','Customer','Vehicle','Chauffeur','Start','End','Status','UGX'],booked.map(b=>[b.id,b.customer,name(fleet,b.vehicle),name(list(d,'drivers'),b.driver),b.start,b.end,b.status,b.amount]));
 case 'chauffeur':return output(['Chauffeur','Bookings','Booking value UGX'],grouped(booked,b=>name(list(d,'drivers'),b.driver)));
 case 'payroll':return output(['Voucher','Employee','Period','Gross','Deductions','Net paid','Date'],payroll.map(x=>[x.id,name(staff,x.employee),x.payPeriod||'',x.grossPay??'',x.deductions??'',x.amount,x.date]),'Manual net-payment register; statutory payroll and remittance not calculated.');
 case 'employeeCost':return output(['Employee','Payments','Net paid UGX'],grouped(payroll,x=>name(staff,x.employee)));
 case 'payrollDeductions':return output(['Employee','Period','Recorded deductions UGX'],payroll.map(x=>[name(staff,x.employee),x.payPeriod,n(x.deductions)]),'Recorded deductions only; not tax liabilities or proof of remittance.');
 case 'customers':return output(['Customer','Bookings','Booking value UGX'],grouped(booked,b=>b.customerId?name(list(d,'customers'),b.customerId):b.customer||'Unallocated').map(r=>r));
 case 'pipeline':return output(['Stage','Current enquiries'],Object.entries(by(leads,x=>x.status)).map(([k,a])=>[k,a.length]),'Current snapshot, not a dated historical funnel.');
 case 'campaign':return output(['Campaign','Channel','Budget','Period paid spend','Linked enquiries'],campaigns.map(c=>[c.name,c.channel,c.budget,sum(exp.filter(x=>x.campaign===c.id)),leads.filter(l=>l.campaign===c.id).length]),'Budget and lead counts are current; spend is date-filtered.');
 case 'channel':return output(['Source','Enquiries','Won','Conversion %'],Object.entries(by(leads,x=>x.source)).map(([k,a])=>[k,a.length,a.filter(x=>x.status==='Won').length,Math.round(100*a.filter(x=>x.status==='Won').length/a.length)]),'Current snapshot.');
 default:return output([],[]);
 }
 }
 return {specs,report};
})();if(typeof module!=='undefined')module.exports=LXReports;
