-- Phase 7: additional vehicles, atomic booking conflict checks and per-car chauffeur assignments.
BEGIN;
CREATE OR REPLACE FUNCTION public.lx_vehicle_ids(b jsonb) RETURNS text[] LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$ SELECT array_remove(ARRAY[b->>'vehicle']||ARRAY(SELECT x->>'vehicle' FROM jsonb_array_elements(coalesce(b->'extraVehicles','[]'::jsonb)) x),NULL) $$;

CREATE OR REPLACE FUNCTION public.lx_driver_ids(b jsonb) RETURNS text[] LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$ SELECT array_remove(ARRAY[b->>'driver']||ARRAY(SELECT x->>'driver' FROM jsonb_array_elements(coalesce(b->'extraVehicles','[]'::jsonb)) x),NULL) $$;

CREATE OR REPLACE FUNCTION public.lx_vehicle_values(b jsonb) RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$ SELECT coalesce(jsonb_object_agg(v,a),'{}'::jsonb) FROM (SELECT b->>'vehicle' AS v, (b->>'amount')::numeric-coalesce((SELECT sum((x->>'amount')::numeric) FROM jsonb_array_elements(coalesce(b->'extraVehicles','[]'::jsonb)) x),0) AS a UNION ALL SELECT x->>'vehicle',(x->>'amount')::numeric FROM jsonb_array_elements(coalesce(b->'extraVehicles','[]'::jsonb)) x) q WHERE v IS NOT NULL $$;

CREATE OR REPLACE FUNCTION public.lx_check_vehicle_group(w jsonb,b jsonb,is_booking boolean) RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE v text; d text; vs text[]; ds text[]; a jsonb; total numeric; additional numeric:=0;
BEGIN
 IF jsonb_typeof(coalesce(b->'extraVehicles','[]'::jsonb))<>'array' THEN RAISE EXCEPTION 'Invalid additional vehicles'; END IF;
 vs:=public.lx_vehicle_ids(b); ds:=public.lx_driver_ids(b);
 IF cardinality(vs)<>1+jsonb_array_length(coalesce(b->'extraVehicles','[]'::jsonb)) OR cardinality(vs)<>(SELECT count(DISTINCT x) FROM unnest(vs) x) THEN RAISE EXCEPTION 'Select distinct vehicles'; END IF;
 FOREACH v IN ARRAY vs LOOP
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(w->'fleet','[]'::jsonb)) x WHERE x->>'id'=v) THEN RAISE EXCEPTION 'Unknown vehicle'; END IF;
 IF is_booking AND b->>'status' NOT IN ('Completed','Cancelled') AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(w->'fleet','[]'::jsonb)) x WHERE x->>'id'=v AND x->>'status'='Available') THEN RAISE EXCEPTION 'Vehicle unavailable'; END IF;
 END LOOP;
 total:=(b->>'amount')::numeric;
 FOR a IN SELECT value FROM jsonb_array_elements(coalesce(b->'extraVehicles','[]'::jsonb)) LOOP
 IF a->>'amount' IS NULL OR (a->>'amount')::numeric<=0 OR (a->>'amount')::numeric<>trunc((a->>'amount')::numeric) THEN RAISE EXCEPTION 'Invalid allocated vehicle value'; END IF; additional:=additional+(a->>'amount')::numeric;
 END LOOP;
 IF total IS NULL OR total<=additional OR total<>trunc(total) THEN RAISE EXCEPTION 'Primary vehicle value must be positive'; END IF;
 IF is_booking THEN
 IF cardinality(ds)<>cardinality(vs) OR cardinality(ds)<>(SELECT count(DISTINCT x) FROM unnest(ds) x) THEN RAISE EXCEPTION 'Assign distinct chauffeurs'; END IF;
 FOREACH d IN ARRAY ds LOOP
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(w->'drivers','[]'::jsonb)) x WHERE x->>'id'=d AND (b->>'status' IN ('Completed','Cancelled') OR x->>'status'='Available')) THEN RAISE EXCEPTION 'Chauffeur unavailable'; END IF;
 END LOOP;
 END IF;
END $$;

create or replace function public.lx_workspace_guard() returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare a jsonb; r jsonb; b jsonb; i jsonb; p jsonb; prev jsonb; d jsonb; k text; ref text; acct text; recipient text; payload jsonb; ident text; amount bigint; old_data jsonb; today date := (now() at time zone 'Africa/Kampala')::date;
begin
 old_data:=case when TG_OP='UPDATE' then old.data else '{}'::jsonb end;
 if TG_OP='UPDATE' and new.revision<>old.revision+1 then raise exception 'Revision mismatch'; end if;
 foreach k in array array['bookings','invoices','payments','expenses','fleet','drivers','tasks','staff'] loop
  if jsonb_typeof(coalesce(new.data->k,'[]'::jsonb))<>'array' then raise exception 'Invalid record array: %',k; end if;
  if exists(select 1 from jsonb_array_elements(coalesce(new.data->k,'[]'::jsonb)) x group by x->>'id' having count(*)>1 or x->>'id' is null or x->>'id'='') then raise exception 'Duplicate or missing record ID: %',k; end if;
 end loop;
 foreach k in array array['invoices','payments','expenses','bookings'] loop
  for prev in select value from jsonb_array_elements(coalesce(old_data->k,'[]'::jsonb)) loop
   if k in ('payments','expenses') or (k='invoices' and prev->>'status'<>'Draft') or (k='bookings' and prev->>'status'='Completed') then
    if not exists(select 1 from jsonb_array_elements(coalesce(new.data->k,'[]'::jsonb)) x where x=prev) then raise exception 'Posted or completed record is immutable: %',prev->>'id'; end if;
   end if;
  end loop;
 end loop;
 for b in select value from jsonb_array_elements(coalesce(new.data->'bookings','[]'::jsonb)) loop
  if b->>'status' not in ('Pending','Confirmed','In progress','Completed','Cancelled') or b->>'status' is null or (b->>'start')::date>(b->>'end')::date or b->>'start' is null or b->>'end' is null then raise exception 'Invalid booking status or dates'; end if;
  perform public.lx_check_vehicle_group(new.data,b,true);
  if b->>'status' not in ('Completed','Cancelled') then
   if not exists(select 1 from jsonb_array_elements(coalesce(new.data->'fleet','[]'::jsonb)) v where v->>'id'=b->>'vehicle' and v->>'status'='Available') or not exists(select 1 from jsonb_array_elements(coalesce(new.data->'drivers','[]'::jsonb)) v where v->>'id'=b->>'driver' and v->>'status'='Available') then raise exception 'Vehicle or chauffeur unavailable'; end if;
   if exists(select 1 from jsonb_array_elements(coalesce(new.data->'bookings','[]'::jsonb)) x where x->>'id'<>b->>'id' and x->>'status' not in ('Completed','Cancelled') and (public.lx_vehicle_ids(x)&&public.lx_vehicle_ids(b) or public.lx_driver_ids(x)&&public.lx_driver_ids(b)) and (x->>'start')::date <= (b->>'end')::date and (x->>'end')::date >= (b->>'start')::date) then raise exception 'Vehicle or chauffeur conflict'; end if;
  end if;
 end loop;
 for i in select value from jsonb_array_elements(coalesce(new.data->'invoices','[]'::jsonb)) loop
  if i->>'status' not in ('Draft','Issued') or i->>'status' is null or i->>'amount' is null or (i->>'amount')::numeric<>trunc((i->>'amount')::numeric) or (i->>'amount')::numeric<=0 then raise exception 'Invalid invoice'; end if;
  select x into b from jsonb_array_elements(coalesce(new.data->'bookings','[]'::jsonb)) x where x->>'id'=i->>'booking';
  if b is null then raise exception 'Invoice requires booking'; end if;
  if (select count(*) from jsonb_array_elements(coalesce(new.data->'invoices','[]'::jsonb)) x where x->>'booking'=i->>'booking')>1 then raise exception 'Duplicate booking invoice'; end if;
  if i->>'status'='Issued' then
   if b->>'status'='Cancelled' then raise exception 'Cancellation requires credit-note review'; end if;
   perform public.lx_post('invoice:'||(i->>'id'),(i->>'issueDate')::date,'Invoice issued','Accounts receivable','Deferred service revenue',(i->>'amount')::bigint);
   if b->>'status'='Completed' then perform public.lx_post('earned:'||(i->>'id'),greatest((b->>'completedDate')::date,(i->>'issueDate')::date),'Service completed','Deferred service revenue','Service revenue',(i->>'amount')::bigint); end if;
  end if;
 end loop;
 for k in select unnest(array['payments','expenses']) loop
  for p in select value from jsonb_array_elements(coalesce(new.data->k,'[]'::jsonb)) loop
   if p->>'amount' is null or (p->>'amount')::numeric<=0 or (p->>'amount')::numeric<>trunc((p->>'amount')::numeric) then raise exception 'Invalid whole-UGX transaction'; end if;
   amount:=(p->>'amount')::bigint;
   acct:=case p->>'method' when 'Cash' then 'Cash' when 'Bank transfer' then 'Bank' when 'Mobile money' then 'Mobile money' when 'Card' then 'Card clearing' end;
   if acct is null then raise exception 'Invalid payment account'; end if;
   ref:=upper(regexp_replace(trim(coalesce(p->>'transactionId','')),'[[:space:]]+','','g'));
   if (k='expenses' or acct<>'Cash') and ref='' then raise exception 'Transaction reference required'; end if;
   if length(ref)>100 then raise exception 'Transaction reference too long'; end if;
   if ref<>'' then
    if exists(select 1 from public.lx_transaction_refs t where t.reference=ref and t.source_id<>k||':'||(p->>'id')) then raise exception 'Duplicate transaction reference'; end if;
    insert into public.lx_transaction_refs(reference,source_id) values(ref,k||':'||(p->>'id')) on conflict(reference) do nothing;
   end if;
   if k='payments' then
    select x into i from jsonb_array_elements(coalesce(new.data->'invoices','[]'::jsonb)) x where x->>'id'=p->>'invoice' and x->>'status'='Issued';
    if i is null then raise exception 'Payment requires issued invoice'; end if;
    if (select sum((x->>'amount')::numeric) from jsonb_array_elements(coalesce(new.data->'payments','[]'::jsonb)) x where x->>'invoice'=i->>'id')>(i->>'amount')::numeric then raise exception 'Payment exceeds invoice balance'; end if;
    perform public.lx_post('payment:'||(p->>'id'),(p->>'date')::date,'Customer receipt',acct,'Accounts receivable',amount);
   else
    perform public.lx_post('expense:'||(p->>'id'),(p->>'date')::date,'Paid operating expense','Operating expense',acct,amount);
   end if;
  end loop;
 end loop;
 for k in select unnest(array['bookings','tasks']) loop
  for r in select value from jsonb_array_elements(coalesce(new.data->k,'[]'::jsonb)) loop
   ident:=k||':'||(r->>'id');recipient:=null;
   if k='bookings' then
    if r->>'status' not in ('Completed','Cancelled') then
     for a in select value from jsonb_array_elements(jsonb_build_array(jsonb_build_object('vehicle',r->>'vehicle','driver',r->>'driver'))||coalesce(r->'extraVehicles','[]'::jsonb)) loop
      ident:='bookings:'||(r->>'id')||':'||(a->>'vehicle');
      select lower(trim(x->>'email')) into recipient from jsonb_array_elements(coalesce(new.data->'drivers','[]'::jsonb)) x where x->>'id'=a->>'driver' and x->>'status'='Available';
      select x into d from jsonb_array_elements(coalesce(new.data->'fleet','[]'::jsonb)) x where x->>'id'=a->>'vehicle';
      if coalesce(recipient,'')='' then raise exception 'Chauffeur needs a verified-account email for assignments'; end if;
      payload:=jsonb_build_object('reference',r->>'id','service',r->>'service','start',r->>'start','end',r->>'end','pickup',r->>'pickup','destination',r->>'destination','vehicle',d->>'name','status',r->>'status');
      insert into public.lx_assignments(assignment_id,kind,recipient_email,details,active) values(ident,'booking',recipient,payload,true)
      on conflict(assignment_id) do update set recipient_email=excluded.recipient_email,details=excluded.details,active=true,assigned_at=now(),read_at=null where lx_assignments.recipient_email<>excluded.recipient_email or lx_assignments.details<>excluded.details or not lx_assignments.active;
     end loop;
    end if;
    continue;
   elsif k='tasks' and r->>'status'<>'Completed' then
    select lower(trim(x->>'email')) into recipient from jsonb_array_elements(coalesce(new.data->'staff','[]'::jsonb)) x where x->>'id'=r->>'assignee' and x->>'status'='Active';
    payload:=jsonb_build_object('reference',r->>'id','name',r->>'name','due',r->>'due','status',r->>'status');
    if coalesce(recipient,'')='' then raise exception 'Task needs an active staff account email'; end if;
   end if;
   if coalesce(recipient,'')<>'' then
    insert into public.lx_assignments(assignment_id,kind,recipient_email,details,active) values(ident,case when k='bookings' then 'booking' else 'task' end,recipient,payload,true)
    on conflict(assignment_id) do update set recipient_email=excluded.recipient_email,details=excluded.details,active=true,assigned_at=now(),read_at=null where lx_assignments.recipient_email<>excluded.recipient_email or lx_assignments.details<>excluded.details or not lx_assignments.active;
   else update public.lx_assignments set active=false where assignment_id=ident and active; end if;
  end loop;
  if k='bookings' then
 update public.lx_assignments z set active=false where z.kind='booking' and z.active and not exists(select 1 from jsonb_array_elements(coalesce(new.data->'bookings','[]'::jsonb)) x cross join lateral unnest(public.lx_vehicle_ids(x)) v where x->>'status' not in ('Completed','Cancelled') and z.assignment_id='bookings:'||(x->>'id')||':'||v);
 else update public.lx_assignments z set active=false where z.kind='task' and z.active and not exists(select 1 from jsonb_array_elements(coalesce(new.data->'tasks','[]'::jsonb)) x where z.assignment_id='tasks:'||(x->>'id')); end if;
 end loop;
 insert into public.lx_audit(revision,actor,summary) values(new.revision,public.lx_verified_email(),jsonb_build_object('bookings',jsonb_array_length(coalesce(new.data->'bookings','[]'::jsonb)),'payments',jsonb_array_length(coalesce(new.data->'payments','[]'::jsonb)),'invoices',jsonb_array_length(coalesce(new.data->'invoices','[]'::jsonb))));
 return new;
end $$;

CREATE OR REPLACE FUNCTION public.lx_commercial_guard() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE r jsonb; b jsonb; q jsonb; p jsonb; old_data jsonb; k text;
BEGIN
 old_data:=CASE WHEN TG_OP='UPDATE' THEN old.data ELSE '{}'::jsonb END;
 FOREACH k IN ARRAY ARRAY['quotes','staff'] LOOP
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(new.data->k,'[]'::jsonb)) x GROUP BY x->>'id' HAVING count(*)>1 OR x->>'id' IS NULL OR x->>'id'='') THEN RAISE EXCEPTION 'Invalid or duplicate record ID: %',k; END IF;
 END LOOP;
 FOR p IN SELECT value FROM jsonb_array_elements(coalesce(old_data->'quotes','[]'::jsonb)) LOOP
 IF p->>'status'='Converted' AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(new.data->'quotes','[]'::jsonb)) x WHERE x=p) THEN RAISE EXCEPTION 'Converted quote is immutable'; END IF;
 END LOOP;
 FOR r IN SELECT value FROM jsonb_array_elements(coalesce(new.data->'quotes','[]'::jsonb)) LOOP
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(old_data->'quotes','[]'::jsonb)) x WHERE x=r) THEN CONTINUE; END IF;
 PERFORM public.lx_check_vehicle_group(new.data,r,false);
 IF r->>'start' IS NULL OR r->>'end' IS NULL OR (r->>'end')::date<(r->>'start')::date THEN RAISE EXCEPTION 'Invalid quotation service dates'; END IF;
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(new.data->'fleet','[]'::jsonb)) x WHERE x->>'id'=r->>'vehicle') OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(new.data->'leads','[]'::jsonb)) x WHERE x->>'id'=r->>'lead') THEN RAISE EXCEPTION 'Quotation requires customer enquiry and vehicle'; END IF;
 END LOOP;
 FOR b IN SELECT value FROM jsonb_array_elements(coalesce(new.data->'bookings','[]'::jsonb)) LOOP
 SELECT x INTO p FROM jsonb_array_elements(coalesce(old_data->'bookings','[]'::jsonb)) x WHERE x->>'id'=b->>'id';
 IF p IS NOT NULL AND EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(old_data->'invoices','[]'::jsonb)) x WHERE x->>'booking'=b->>'id' AND x->>'status'='Issued') AND (public.lx_vehicle_values(p) IS DISTINCT FROM public.lx_vehicle_values(b) OR (p->>'amount')::numeric IS DISTINCT FROM (b->>'amount')::numeric) THEN RAISE EXCEPTION 'Invoiced booking vehicle or value is locked'; END IF;
 IF coalesce(b->>'quote','')<>'' THEN
 SELECT x INTO q FROM jsonb_array_elements(coalesce(new.data->'quotes','[]'::jsonb)) x WHERE x->>'id'=b->>'quote';
 IF q IS NULL OR q->>'status' NOT IN ('Accepted','Converted') OR q->>'vehicle' IS DISTINCT FROM b->>'vehicle' OR public.lx_vehicle_values(q) IS DISTINCT FROM public.lx_vehicle_values(b) OR (q->>'amount')::numeric IS DISTINCT FROM (b->>'amount')::numeric OR q->>'start' IS DISTINCT FROM b->>'start' OR q->>'end' IS DISTINCT FROM b->>'end' THEN RAISE EXCEPTION 'Booking does not match accepted quotation'; END IF;
 IF (SELECT count(*) FROM jsonb_array_elements(coalesce(new.data->'bookings','[]'::jsonb)) x WHERE x->>'quote'=b->>'quote')>1 THEN RAISE EXCEPTION 'Quotation already booked'; END IF;
 END IF;
 END LOOP;
 FOR r IN SELECT value FROM jsonb_array_elements(coalesce(new.data->'invoices','[]'::jsonb)) LOOP
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(old_data->'invoices','[]'::jsonb)) x WHERE x=r) THEN CONTINUE; END IF;
 SELECT x INTO b FROM jsonb_array_elements(coalesce(new.data->'bookings','[]'::jsonb)) x WHERE x->>'id'=r->>'booking';
 IF b IS NULL OR (b->>'amount')::numeric IS DISTINCT FROM (r->>'amount')::numeric THEN RAISE EXCEPTION 'Invoice must equal booking value'; END IF;
 END LOOP;
 FOR r IN SELECT value FROM jsonb_array_elements(coalesce(new.data->'expenses','[]'::jsonb)) LOOP
 IF coalesce(r->>'booking','')<>'' THEN
 SELECT x INTO b FROM jsonb_array_elements(coalesce(new.data->'bookings','[]'::jsonb)) x WHERE x->>'id'=r->>'booking';
 IF b IS NULL OR NOT coalesce((r->>'vehicle')=ANY(public.lx_vehicle_ids(b)),false) THEN RAISE EXCEPTION 'Expense vehicle must match booking'; END IF;
 END IF;
 IF r->>'category'='Payroll' THEN
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(new.data->'staff','[]'::jsonb)) x WHERE x->>'id'=r->>'employee') OR coalesce(r->>'payPeriod','') !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' OR r->>'grossPay' IS NULL OR r->>'deductions' IS NULL OR (r->>'grossPay')::numeric<=0 OR (r->>'deductions')::numeric<0 OR (r->>'amount')::numeric IS DISTINCT FROM (r->>'grossPay')::numeric-(r->>'deductions')::numeric OR coalesce(r->>'vehicle','')<>'' OR coalesce(r->>'booking','')<>'' THEN RAISE EXCEPTION 'Invalid payroll payment'; END IF;
 IF (SELECT count(*) FROM jsonb_array_elements(coalesce(new.data->'expenses','[]'::jsonb)) x WHERE x->>'category'='Payroll' AND x->>'employee'=r->>'employee' AND x->>'payPeriod'=r->>'payPeriod')>1 THEN RAISE EXCEPTION 'Duplicate employee payroll period'; END IF;
 END IF;
 END LOOP;
 RETURN new;
END $$;
COMMIT;
