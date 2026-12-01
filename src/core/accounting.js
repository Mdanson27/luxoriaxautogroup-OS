/* Whole-UGX operational subledger. Not a statutory general ledger. */
const LXAccounting = (() => {
  const validAmount = x => Number.isSafeInteger(Number(x)) && Number(x)>0;
  const normalizeReference = x => String(x||'').trim().toUpperCase().replace(/\s+/g,'');
  const accountFor = method => ({'Bank transfer':'Bank','Mobile money':'Mobile money','Cash':'Cash','Card':'Card clearing'})[method] || 'Unclassified historical funds';
  function journal(d) {
    const entries=[], issues=[];
    const post=(reference,when,description,debit,credit,amount)=>{
      if(!validAmount(amount)){issues.push('Invalid amount: '+reference);return}
      entries.push({reference,date:when||'',description,account:debit,debit:Number(amount),credit:0},{reference,date:when||'',description,account:credit,debit:0,credit:Number(amount)});
    };
    const invoices=(d.invoices||[]).filter(i=>i.status!=='Draft');
    for(const i of invoices){
      const b=(d.bookings||[]).find(b=>b.id===i.booking);
      if(!b)issues.push('Missing booking: '+i.id);
      post(i.id,i.issueDate||'', 'Invoice issued','Accounts receivable','Deferred service revenue',i.amount);
      if(!i.issueDate)issues.push('Historical invoice has no issue date: '+i.id);
      if(b?.status==='Completed'){
        post(i.id,[i.issueDate,b.completedDate].filter(Boolean).sort().pop()||'', 'Service completed','Deferred service revenue','Service revenue',i.amount);
        if(!b.completedDate)issues.push('Historical completion date missing: '+b.id);
      }
      if(b?.status==='Cancelled')issues.push('Cancelled invoiced service requires credit-note review: '+i.id);
    }
    const refs=new Set();
    for(const p of d.payments||[]){
      if(!invoices.some(i=>i.id===p.invoice)){issues.push('Orphan payment: '+p.id);continue}
      const ref=normalizeReference(p.transactionId);
      if(p.method!=='Cash'&&!ref)issues.push('Historical payment reference missing: '+p.id);
      if(ref){if(refs.has(ref))issues.push('Duplicate payment reference: '+p.id);refs.add(ref)}
      post(p.id,p.date,'Receipt for '+p.invoice+(p.transactionId?' · '+p.transactionId:''),accountFor(p.method),'Accounts receivable',p.amount);
    }
    for(const x of d.expenses||[]){
      post(x.id,x.date,'Paid expense: '+x.category,'Operating expense',accountFor(x.method),x.amount);
      if(!x.method)issues.push('Historical expense payment account missing: '+x.id);
    }
    for(const i of invoices){if((d.payments||[]).filter(p=>p.invoice===i.id).reduce((s,p)=>s+Number(p.amount),0)>i.amount)issues.push('Overpaid invoice: '+i.id)}
    const totals={};for(const x of entries)totals[x.account]=(totals[x.account]||0)+x.debit-x.credit;
    return {entries,totals,issues,debit:entries.reduce((s,x)=>s+x.debit,0),credit:entries.reduce((s,x)=>s+x.credit,0)};
  }
  function referenceError(d,p){
    const ref=normalizeReference(p.transactionId);
    if(!['Cash','Bank transfer','Mobile money','Card'].includes(p.method))return 'Select a valid payment method.';
    if(p.method!=='Cash'&&!ref)return 'Enter the payment provider transaction/reference ID.';
    if(ref.length>100)return 'Transaction ID must be at most 100 characters.';
    if(ref&&(d.payments||[]).some(x=>x.id!==p.id&&normalizeReference(x.transactionId)===ref))return 'Transaction reference already recorded.';
    return '';
  }
  return {journal,referenceError,validAmount,normalizeReference};
})();
if(typeof module!=='undefined')module.exports=LXAccounting;
