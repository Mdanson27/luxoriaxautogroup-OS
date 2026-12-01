/* Additional vehicles share a single booking and invoice. Legacy single-car records remain valid. */
const LXMulti=(()=>{
 const extras=b=>Array.isArray(b?.extraVehicles)?b.extraVehicles:[];
 const vehicles=b=>[b?.vehicle,...extras(b).map(x=>x.vehicle)].filter(Boolean);
 const drivers=b=>[b?.driver,...extras(b).map(x=>x.driver)].filter(Boolean);
 const allocation=(b,v)=>b?.vehicle===v?Number(b.amount||0)-extras(b).reduce((s,x)=>s+Number(x.amount||0),0):Number(extras(b).find(x=>x.vehicle===v)?.amount||0);
 const same=(a,b)=>JSON.stringify(vehicles(a).sort())===JSON.stringify(vehicles(b).sort())&&vehicles(a).every(v=>allocation(a,v)===allocation(b,v));
 const overlap=(a,b)=>a.start<=b.end&&a.end>=b.start&&['Pending','Confirmed','In progress'].includes(a.status)&&['Pending','Confirmed','In progress'].includes(b.status)&& (vehicles(a).some(v=>vehicles(b).includes(v))||drivers(a).some(d=>drivers(b).includes(d)));
 function validate(d,b,booking,capacity){
  const ex=extras(b),vs=vehicles(b),ds=drivers(b),total=Number(b.amount);
  if(!b.vehicle||vs.length!==ex.length+1||new Set(vs).size!==vs.length||vs.some(v=>!d.fleet.some(x=>x.id===v)))return 'Select distinct registered vehicles.';
  if(ex.some(x=>!Number.isSafeInteger(x.amount)||x.amount<=0)||!Number.isSafeInteger(total)||allocation(b,b.vehicle)<=0)return 'Additional vehicle allocations must be positive and leave a positive primary vehicle value.';
  const caps=vs.map(capacity);if(!Number.isSafeInteger(b.passengers)||b.passengers<1||(caps.every(Number.isFinite)&&b.passengers>caps.reduce((s,v)=>s+v,0)))return 'Passenger count exceeds combined advertised vehicle capacity or is invalid.';
  if(booking){if(ds.length!==vs.length||new Set(ds).size!==ds.length||ds.some(x=>!d.drivers.some(y=>y.id===x)))return 'Assign a different chauffeur to every vehicle.';
   if(['Pending','Confirmed','In progress'].includes(b.status)){
    if(vs.some(v=>d.fleet.find(x=>x.id===v)?.status!=='Available')||ds.some(v=>d.drivers.find(x=>x.id===v)?.status!=='Available'))return 'Every vehicle and chauffeur must be available.';
    if(d.bookings.some(x=>x.id!==b.id&&overlap(b,x)))return 'A vehicle or chauffeur is already booked for these dates.';
   }}
  return '';
 }
 return {extras,vehicles,drivers,allocation,same,overlap,validate};
})();if(typeof module!=='undefined')module.exports=LXMulti;
