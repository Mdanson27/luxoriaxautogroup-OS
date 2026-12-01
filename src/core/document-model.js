/* The HTML preview and PDF share this exact customer-facing document model. */
function documentModel(k,r){
 const inv=k==='payments'?lookup('invoices',r.invoice):k==='invoices'?r:null;
 const b=k==='bookings'?r:k==='invoices'||k==='payments'?lookup('bookings',inv?.booking):k==='expenses'&&r.booking?lookup('bookings',r.booking):null;
 const q=k==='quotes'?r:b?.quote?lookup('quotes',b.quote):null;
 const trip=k==='quotes'?r:b, lead=q?lookup('leads',q.lead):null, customer=lead?.customerId?lookup('customers',lead.customerId):b?.customerId?lookup('customers',b.customerId):null;
 const title={quotes:'QUOTATION',bookings:'BOOKING CONFIRMATION',invoices:'INVOICE',payments:'PAYMENT RECEIPT',expenses:'EXPENSE VOUCHER'}[k];
 const fields=[], put=(label,value)=>{if(value!==undefined&&value!==null&&String(value).trim()!=='')fields.push([label,String(value)])};
 const snapshot=r.documentDetails;
 if(snapshot&&r.id!=='DRAFT'){fields.push(...snapshot.fields.filter(x=>x[0]!=='Status'));put('Status',r.status||'Recorded')}else{
 put('Customer',customer?.name||lead?.name||b?.customer);put('Customer contact',customer?.contact||lead?.contact);put('Service',trip?.service);put('Service start',trip?.start);put('Service end',trip?.end);put('Pickup location',trip?.pickup);put('Destination',trip?.destination);put('Passengers',trip?.passengers);put('Quotation reference',k!=='quotes'?q?.id:'');put('Booking reference',k!=='bookings'?b?.id:'');
 if(trip){const all=[{vehicle:trip.vehicle,driver:trip.driver,amount:LXMulti.allocation(trip,trip.vehicle)},...LXMulti.extras(trip)];for(const [i,a] of all.entries()){if(!a.vehicle)continue;const v=lookup('fleet',a.vehicle);put('Vehicle '+(i+1),(v?.name||a.vehicle)+(v?.plate?' · '+v.plate:''));if(k!=='quotes'&&a.driver)put('Chauffeur '+(i+1),display('drivers',a.driver));if(all.length>1&&k!=='payments'&&k!=='expenses')put('Allocated value '+(i+1),money(a.amount));}}
 if(k==='quotes')put('Customer enquiry',r.lead);if(k==='invoices'){put('Issue date',r.issueDate);put('Due date',r.due)}
 if(k==='payments'){put('Invoice reference',r.invoice);put('Payment date',r.date);put('Payment method',r.method);put('Transaction reference',r.transactionId||'Not provided');put('Payment notes',r.notes)}
 if(k==='expenses'){put('Expense category',r.category);put('Expense date',r.date);put('Vehicle charged',r.vehicle?display('fleet',r.vehicle):'');put('Supplier / payee',r.supplier);put('Supplier document reference',r.supplierRef);put('Paid from',r.method);put('Transaction reference',r.transactionId);put('Campaign',r.campaign?display('campaigns',r.campaign):'');put('Employee',r.employee?display('staff',r.employee):'');put('Payroll period',r.payPeriod);if(r.category==='Payroll'){put('Gross pay',money(r.grossPay));put('Deductions',money(r.deductions))}put('Notes',r.notes)}
 put('Status',r.status||'Recorded');
 }
 const amount=Number(r.amount||0), items=k==='payments'||k==='expenses'?[{description:k==='payments'?'Payment received against '+(r.invoice||'invoice'):r.category||'Expense',quantity:1,rate:amount}]:r.items?.length?r.items:trip?.items?.length?trip.items:[{description:trip?.service||'Mobility service',quantity:1,rate:amount}];
 const paid=k==='invoices'?sum(db.payments.filter(p=>p.invoice===r.id),'amount'):0, totals=k==='invoices'?[['Invoice total',amount],['Payments received',paid],['Balance due',Math.max(0,amount-paid)]]:k==='payments'?[['Payment received',amount],['Invoice total',Number(inv?.amount||0)],['Current outstanding balance',Math.max(0,inv?balance(inv)-(r.id==='DRAFT'?amount:0):0)]]:[['Total',amount]];
 return {title,reference:r.id==='DRAFT'?'DRAFT':r.id,fields,items,totals,notice:mode==='demo'?'Fictional demo · not for payment':r.id==='DRAFT'||r.status==='Draft'?'Draft · not issued':'Business record · not a statutory tax invoice'};
}
