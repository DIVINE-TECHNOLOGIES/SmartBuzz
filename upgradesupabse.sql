begin;
alter table public.products add column if not exists expiry_date date;
alter table public.business_profiles add column if not exists payment_qr_url text;
alter table public.invoices add column if not exists notes text,
 add column if not exists affects_stock boolean not null default true,
 add column if not exists printed_note text,
 add column if not exists customer_snapshot jsonb;
alter table public.invoices alter column invoice_type set default 'challan';

alter table public.stock_movements add column if not exists affects_stock boolean not null default true;

create or replace function public.correct_receipt(entry_id uuid, changes jsonb)
returns void language plpgsql security definer set search_path=public as $$
declare
 owner_id uuid := public.effective_owner_id();
 receipt public.stock_movements%rowtype;
 delta integer;
begin
 if auth.uid() is null then raise exception 'Sign in first'; end if;
 perform pg_advisory_xact_lock(hashtextextended(owner_id::text,0));
 select * into receipt from public.stock_movements where id=entry_id and user_id=owner_id
   and movement_type='receive' and affects_stock for update;
 if not found then raise exception 'Receipt unavailable or predates the stock reset'; end if;
 delta := coalesce((changes->>'quantity')::integer,0)-receipt.quantity;
 update public.products set stock_qty=stock_qty+delta
   where id=receipt.product_id and user_id=owner_id and stock_qty+delta>=0;
 if not found then raise exception 'Stock already issued. Check the quantity.'; end if;
 if receipt.variant_id is not null then
   update public.product_variants set stock_qty=stock_qty+delta
     where id=receipt.variant_id and user_id=owner_id and stock_qty+delta>=0;
   if not found then raise exception 'Variant stock already issued'; end if;
 end if;
 if changes is null then
   delete from public.stock_movements where id=entry_id;
 else
   update public.stock_movements set quantity=(changes->>'quantity')::integer,
    source=changes->>'source', notes=changes->>'notes', received_date=(changes->>'received_date')::date
    where id=entry_id;
 end if;
end;