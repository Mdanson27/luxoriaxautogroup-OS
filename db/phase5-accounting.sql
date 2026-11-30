-- Apply atomically to a verified Luxoriax environment. Test on an isolated branch first.
BEGIN;
create table if not exists public.lx_journal (
 reference text primary key, posted_on date not null, description text not null, debit_account text not null, credit_account text not null, amount bigint not null check(amount>0), actor text, created_at timestamptz not null default now(), check(debit_account<>credit_account));

create table if not exists public.lx_closed_periods (period_start date primary key, period_end date not null, closed_at timestamptz not null default now(), check(period_end>=period_start));

create table if not exists public.lx_transaction_refs (reference text primary key, source_id text not null unique, created_at timestamptz not null default now());

create table if not exists public.lx_audit (revision bigint primary key, actor text, changed_at timestamptz not null default now(), summary jsonb not null);

create table if not exists public.lx_assignments (assignment_id text primary key, kind text not null check(kind in ('booking','task')), recipient_email text not null, details jsonb not null, active boolean not null default true, assigned_at timestamptz not null default now(), read_at timestamptz);

create or replace function public.lx_verified_email() returns text language sql stable security definer set search_path=pg_catalog as $$ select lower(u.email) from neon_auth."user" u where u.id::text=auth.user_id() and u."emailVerified" is true and coalesce(u.banned,false)=false $$;

alter table public.lx_journal enable row level security;

alter table public.lx_closed_periods enable row level security;

alter table public.lx_transaction_refs enable row level security;

alter table public.lx_audit enable row level security;

alter table public.lx_assignments enable row level security;

create policy lx_journal_admin_read on public.lx_journal for select to authenticated using(public.luxoriax_is_admin());

create policy lx_period_admin_read on public.lx_closed_periods for select to authenticated using(public.luxoriax_is_admin());

create policy lx_audit_admin_read on public.lx_audit for select to authenticated using(public.luxoriax_is_admin());

create policy lx_assignment_read on public.lx_assignments for select to authenticated using(public.luxoriax_is_admin() or (active and recipient_email=public.lx_verified_email()));

create policy lx_assignment_ack on public.lx_assignments for update to authenticated using(active and recipient_email=public.lx_verified_email()) with check(active and recipient_email=public.lx_verified_email());

grant select on public.lx_journal,public.lx_closed_periods,public.lx_audit,public.lx_assignments to authenticated;

grant update(read_at) on public.lx_assignments to authenticated;

create or replace function public.lx_post(p_ref text,p_date date,p_description text,p_debit text,p_credit text,p_amount bigint) returns void language plpgsql security definer set search_path=pg_catalog as $$ begin
 if p_date is null or p_date>(now() at time zone 'Africa/Kampala')::date then raise exception 'Invalid accounting posting date'; end if;
 if exists(select 1 from public.lx_journal where reference=p_ref) then return; end if;
 if exists(select 1 from public.lx_closed_periods where p_date between period_start and period_end) then raise exception 'Accounting period is closed'; end if;
 insert into public.lx_journal(reference,posted_on,description,debit_account,credit_account,amount,actor) values(p_ref,p_date,p_description,p_debit,p_credit,p_amount,public.lx_verified_email());
 end $$;

revoke all on function public.lx_post(text,date,text,text,text,bigint) from public,authenticated;

create or replace function public.lx_workspace_guard() returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare r jsonb; b jsonb; i jsonb; p jsonb; prev jsonb; d jsonb; k text; ref text; acct text; recipient text; payload jsonb; ident text; amount bigint; old_data jsonb; today date := (now() at time zone 'Africa/Kampala')::date;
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
  if not exists(select 1 from jsonb_array_elements(coalesce(new.data->'fleet','[]'::jsonb)) v where v->>'id'=b->>'vehicle') or not exists(select 1 from jsonb_array_elements(coalesce(new.data->'drivers','[]'::jsonb)) v where v->>'id'=b->>'driver') then raise exception 'Booking requires a vehicle and chauffeur'; end if;
  if b->>'status' not in ('Completed','Cancelled') then
   if not exists(select 1 from jsonb_array_elements(coalesce(new.data->'fleet','[]'::jsonb)) v where v->>'id'=b->>'vehicle' and v->>'status'='Available') or not exists(select 1 from jsonb_array_elements(coalesce(new.data->'drivers','[]'::jsonb)) v where v->>'id'=b->>'driver' and v->>'status'='Available') then raise exception 'Vehicle or chauffeur unavailable'; end if;
   if exists(select 1 from jsonb_array_elements(coalesce(new.data->'bookings','[]'::jsonb)) x where x->>'id'<>b->>'id' and x->>'status' not in ('Completed','Cancelled') and (x->>'vehicle'=b->>'vehicle' or x->>'driver'=b->>'driver') and (x->>'start')::date <= (b->>'end')::date and (x->>'end')::date >= (b->>'start')::date) then raise exception 'Vehicle or chauffeur conflict'; end if;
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
   if k='bookings' and r->>'status' not in ('Completed','Cancelled') then
    select lower(trim(x->>'email')) into recipient from jsonb_array_elements(coalesce(new.data->'drivers','[]'::jsonb)) x where x->>'id'=r->>'driver' and x->>'status'='Available';
    select x into d from jsonb_array_elements(coalesce(new.data->'fleet','[]'::jsonb)) x where x->>'id'=r->>'vehicle';
    payload:=jsonb_build_object('reference',r->>'id','service',r->>'service','start',r->>'start','end',r->>'end','pickup',r->>'pickup','destination',r->>'destination','vehicle',d->>'name','status',r->>'status');
    if coalesce(recipient,'')='' then raise exception 'Chauffeur needs a verified-account email for assignments'; end if;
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
  update public.lx_assignments a set active=false where a.kind=case when k='bookings' then 'booking' else 'task' end and a.active and not exists(select 1 from jsonb_array_elements(coalesce(new.data->k,'[]'::jsonb)) x where a.assignment_id=k||':'||(x->>'id'));
 end loop;
 insert into public.lx_audit(revision,actor,summary) values(new.revision,public.lx_verified_email(),jsonb_build_object('bookings',jsonb_array_length(coalesce(new.data->'bookings','[]'::jsonb)),'payments',jsonb_array_length(coalesce(new.data->'payments','[]'::jsonb)),'invoices',jsonb_array_length(coalesce(new.data->'invoices','[]'::jsonb))));
 return new;
end $$;

revoke all on function public.lx_workspace_guard() from public,authenticated;

create trigger lx_workspace_guard before insert or update on public.luxoriax_workspace for each row execute function public.lx_workspace_guard();
COMMIT;
