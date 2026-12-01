-- Additional server-side linkage checks; preserves existing legacy rows.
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
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(new.data->'fleet','[]'::jsonb)) x WHERE x->>'id'=r->>'vehicle') OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(new.data->'leads','[]'::jsonb)) x WHERE x->>'id'=r->>'lead') THEN RAISE EXCEPTION 'Quotation requires customer enquiry and vehicle'; END IF;
 END LOOP;
 FOR b IN SELECT value FROM jsonb_array_elements(coalesce(new.data->'bookings','[]'::jsonb)) LOOP
 SELECT x INTO p FROM jsonb_array_elements(coalesce(old_data->'bookings','[]'::jsonb)) x WHERE x->>'id'=b->>'id';
 IF p IS NOT NULL AND EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(old_data->'invoices','[]'::jsonb)) x WHERE x->>'booking'=b->>'id' AND x->>'status'='Issued') AND (p->>'vehicle' IS DISTINCT FROM b->>'vehicle' OR (p->>'amount')::numeric IS DISTINCT FROM (b->>'amount')::numeric) THEN RAISE EXCEPTION 'Invoiced booking vehicle or value is locked'; END IF;
 IF coalesce(b->>'quote','')<>'' THEN
 SELECT x INTO q FROM jsonb_array_elements(coalesce(new.data->'quotes','[]'::jsonb)) x WHERE x->>'id'=b->>'quote';
 IF q IS NULL OR q->>'status' NOT IN ('Accepted','Converted') OR q->>'vehicle' IS DISTINCT FROM b->>'vehicle' OR (q->>'amount')::numeric IS DISTINCT FROM (b->>'amount')::numeric OR q->>'start' IS DISTINCT FROM b->>'start' OR q->>'end' IS DISTINCT FROM b->>'end' THEN RAISE EXCEPTION 'Booking does not match accepted quotation'; END IF;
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
 IF b IS NULL OR b->>'vehicle' IS DISTINCT FROM r->>'vehicle' THEN RAISE EXCEPTION 'Expense vehicle must match booking'; END IF;
 END IF;
 IF r->>'category'='Payroll' THEN
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(new.data->'staff','[]'::jsonb)) x WHERE x->>'id'=r->>'employee') OR coalesce(r->>'payPeriod','') !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' OR r->>'grossPay' IS NULL OR r->>'deductions' IS NULL OR (r->>'grossPay')::numeric<=0 OR (r->>'deductions')::numeric<0 OR (r->>'amount')::numeric IS DISTINCT FROM (r->>'grossPay')::numeric-(r->>'deductions')::numeric OR coalesce(r->>'vehicle','')<>'' OR coalesce(r->>'booking','')<>'' THEN RAISE EXCEPTION 'Invalid payroll payment'; END IF;
 IF (SELECT count(*) FROM jsonb_array_elements(coalesce(new.data->'expenses','[]'::jsonb)) x WHERE x->>'category'='Payroll' AND x->>'employee'=r->>'employee' AND x->>'payPeriod'=r->>'payPeriod')>1 THEN RAISE EXCEPTION 'Duplicate employee payroll period'; END IF;
 END IF;
 END LOOP;
 RETURN new;
END $$;
REVOKE ALL ON FUNCTION public.lx_commercial_guard() FROM public,authenticated;
CREATE TRIGGER lx_commercial_guard BEFORE INSERT OR UPDATE ON public.luxoriax_workspace FOR EACH ROW EXECUTE FUNCTION public.lx_commercial_guard();