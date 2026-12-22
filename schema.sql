-- DagangFlow v1. Run ONCE in a fresh Supabase project (SQL Editor).
-- Single-outlet: normalized entity tables, atomic revision-checked writes.
begin;
create extension if not exists pgcrypto;
create table business_settings (
 id uuid primary key default gen_random_uuid(), singleton boolean not null unique default true check(singleton),
 data jsonb not null default '{"name":"Usaha Saya","logo":"","address":"","phone":"","units":["buah","kg","pcs","box"],"categories":["Durian","Lainnya"],"expenseCategories":["Transportasi","Gaji","Sewa","Listrik","Konsumsi","Plastik dan kemasan","Biaya operasional","Lainnya"],"minStock":5,"compact":false}',
 revision bigint not null default 0 check(revision>=0),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
insert into business_settings default values;
create table product_categories(id uuid primary key default gen_random_uuid(), name text not null unique check(length(name) between 1 and 100), created_at timestamptz default now() not null, updated_at timestamptz default now() not null);
create table expense_categories(id uuid primary key default gen_random_uuid(), name text not null unique check(length(name) between 1 and 100), created_at timestamptz default now() not null, updated_at timestamptz default now() not null);
create table products(
 id uuid primary key, data jsonb not null check(jsonb_typeof(data)='object'),
 name text generated always as (data->>'name') stored not null check(length(name) between 1 and 100),
 category text generated always as (data->>'category') stored not null references product_categories(name) deferrable initially deferred,
 unit text generated always as (data->>'unit') stored not null,
 price numeric generated always as ((data->>'price')::numeric) stored not null check(price>=0),
 cost numeric generated always as ((data->>'cost')::numeric) stored not null check(cost>=0),
 min_stock numeric generated always as ((data->>'min')::numeric) stored not null check(min_stock>=0),
 active boolean generated always as ((data->>'active')::boolean) stored not null,
 track boolean generated always as ((data->>'track')::boolean) stored not null,
 created_at timestamptz default now() not null, updated_at timestamptz default now() not null
);
create unique index products_name_ci on products(lower(name));
create table sales(
 id uuid primary key, data jsonb not null,
 number text generated always as (data->>'number') stored not null unique,
 sale_date text generated always as (data->>'date') stored not null check(sale_date ~ '^\d{4}-\d{2}-\d{2}$'),
 sale_time text generated always as (data->>'time') stored not null,
 status text generated always as (data->>'status') stored not null check(status in ('active','cancelled')),
 cash numeric generated always as ((data->>'cash')::numeric) stored not null check(cash>=0 and cash=trunc(cash)),
 qris numeric generated always as ((data->>'qris')::numeric) stored not null check(qris>=0 and qris=trunc(qris)),
 created_at timestamptz default now() not null, updated_at timestamptz default now() not null
);
create table sale_items(
 id uuid primary key default gen_random_uuid(), sale_id uuid not null references sales(id) on delete restrict deferrable initially deferred, line_no integer not null check(line_no>0),
 product_id uuid not null references products(id) deferrable initially deferred, product_name text not null, unit text not null,
 quantity numeric not null check(quantity>0 and quantity=round(quantity,3)), total numeric not null check(total>0 and total=trunc(total)),
 unit_price numeric generated always as (total/quantity) stored,
 unique(sale_id,line_no), created_at timestamptz default now() not null, updated_at timestamptz default now() not null
);
create table sale_payments(
 id uuid primary key default gen_random_uuid(), sale_id uuid not null references sales(id) deferrable initially deferred,
 method text not null check(method in ('Cash','QRIS')), amount numeric not null check(amount>0 and amount=trunc(amount)),
 unique(sale_id,method), created_at timestamptz default now() not null, updated_at timestamptz default now() not null
);
create table stock_purchases(
 id uuid primary key, data jsonb not null,
 purchase_date text generated always as (data->>'date') stored not null check(purchase_date ~ '^\d{4}-\d{2}-\d{2}$'),
 product_id uuid generated always as ((data->>'productId')::uuid) stored not null references products(id) deferrable initially deferred,
 quantity numeric generated always as ((data->>'qty')::numeric) stored not null check(quantity>0 and quantity=round(quantity,3)),
 unit_cost numeric generated always as ((data->>'cost')::numeric) stored not null check(unit_cost>=0),
 total numeric generated always as ((data->>'total')::numeric) stored not null check(total>=0 and total=trunc(total)),
 paid boolean generated always as ((data->>'paid')::boolean) stored not null,
 method text generated always as (data->>'method') stored not null check(method in ('Cash','QRIS','Belum dibayar')),
 check((paid and method in ('Cash','QRIS')) or (not paid and method='Belum dibayar')),
 check(total=round(quantity*unit_cost)),
 created_at timestamptz default now() not null, updated_at timestamptz default now() not null
);
create table stock_purchase_items(
 id uuid primary key default gen_random_uuid(), purchase_id uuid not null unique references stock_purchases(id) deferrable initially deferred,
 product_id uuid not null references products(id) deferrable initially deferred, quantity numeric not null check(quantity>0), unit_cost numeric not null check(unit_cost>=0), total numeric not null check(total>=0),
 created_at timestamptz default now() not null, updated_at timestamptz default now() not null
);
create table stock_movements(
 id uuid primary key, data jsonb not null,
 product_id uuid generated always as ((data->>'productId')::uuid) stored not null references products(id) deferrable initially deferred,
 movement_date text generated always as (data->>'date') stored not null check(movement_date ~ '^\d{4}-\d{2}-\d{2}$'),
 kind text generated always as (data->>'type') stored not null check(kind in ('opening','purchase','sale','adjustment')),
 delta numeric generated always as ((data->>'delta')::numeric) stored not null check(delta<>0 and delta=round(delta,3)),
 reference_id uuid generated always as ((data->>'ref')::uuid) stored,
 check((kind='sale' and delta<0 and reference_id is not null) or (kind='purchase' and delta>0 and reference_id is not null) or (kind='opening' and delta>0) or kind='adjustment'),
 created_at timestamptz default now() not null, updated_at timestamptz default now() not null
);
create table expenses(
 id uuid primary key, data jsonb not null,
 expense_date text generated always as (data->>'date') stored not null check(expense_date ~ '^\d{4}-\d{2}-\d{2}$'),
 category text generated always as (data->>'category') stored not null references expense_categories(name) deferrable initially deferred,
 amount numeric generated always as ((data->>'amount')::numeric) stored not null check(amount>0 and amount=trunc(amount)),
 method text generated always as (data->>'method') stored not null check(method in ('Cash','QRIS')),
 created_at timestamptz default now() not null, updated_at timestamptz default now() not null
);
create table daily_closings(
 id uuid primary key, data jsonb not null,
 closing_date text generated always as (data->>'date') stored not null check(closing_date ~ '^\d{4}-\d{2}-\d{2}$'),
 status text generated always as (data->>'status') stored not null check(status in ('closed','reopened')),
 opening numeric generated always as ((data->>'opening')::numeric) stored not null check(opening>=0),
 expected numeric generated always as ((data->>'expected')::numeric) stored not null,
 actual numeric generated always as ((data->>'actual')::numeric) stored not null check(actual>=0),
 difference numeric generated always as ((data->>'difference')::numeric) stored not null check(difference=actual-expected),
 created_at timestamptz default now() not null, updated_at timestamptz default now() not null
);
create unique index daily_one_closed on daily_closings(closing_date) where status='closed';
create table dagangflow_audit(id uuid primary key default gen_random_uuid(), revision bigint not null unique, previous_state jsonb not null, created_at timestamptz not null default now());
create index sales_date_idx on sales(sale_date);
create index sale_items_product_idx on sale_items(product_id);
create index stock_movements_product_date on stock_movements(product_id,movement_date);
create index stock_movements_reference on stock_movements(reference_id);
create index stock_purchases_date on stock_purchases(purchase_date);
create index stock_purchases_product on stock_purchases(product_id);
create index purchase_item_product on stock_purchase_items(product_id);
create index expenses_date on expenses(expense_date);
create index closing_date_idx on daily_closings(closing_date);
create view dagangflow_current_stock with (security_invoker=true) as
 select p.id,p.name,p.unit,p.min_stock,p.track,coalesce(sum(m.delta),0) available from products p left join stock_movements m on m.product_id=p.id group by p.id,p.name,p.unit,p.min_stock,p.track;
create view dagangflow_sales_daily with (security_invoker=true) as
 select sale_date,count(*) transactions,sum(cash+qris) revenue,sum(cash) cash,sum(qris) qris from sales where status='active' group by sale_date;
-- No public/anonymous CRUD. The service_role caller is a private Worker only.
do $$ declare t text; begin
 foreach t in array array['business_settings','product_categories','expense_categories','products','sales','sale_items','sale_payments','stock_purchases','stock_purchase_items','stock_movements','expenses','daily_closings','dagangflow_audit'] loop
 execute format('alter table public.%I enable row level security',t);
 execute format('revoke all on public.%I from public,anon,authenticated',t);
 execute format('grant select,insert,update,delete on public.%I to service_role',t);
 end loop;
end $$;
revoke all on dagangflow_current_stock,dagangflow_sales_daily from public,anon,authenticated;
grant select on dagangflow_current_stock,dagangflow_sales_daily to service_role;
-- Read the ledger tables, not a separately mutable stock balance.
create function dagangflow_state() returns jsonb language sql stable security invoker set search_path=public,pg_temp as $$
select jsonb_build_object(
 'settings',b.data,'revision',b.revision,
 'products',coalesce((select jsonb_agg(data order by created_at,id) from products),'[]'::jsonb),
 'sales',coalesce((select jsonb_agg(data order by sale_date,sale_time,id) from sales),'[]'::jsonb),
 'movements',coalesce((select jsonb_agg(data order by movement_date,created_at,id) from stock_movements),'[]'::jsonb),
 'purchases',coalesce((select jsonb_agg(data order by purchase_date,id) from stock_purchases),'[]'::jsonb),
 'expenses',coalesce((select jsonb_agg(data order by expense_date,id) from expenses),'[]'::jsonb),
 'closings',coalesce((select jsonb_agg(data order by closing_date,id) from daily_closings),'[]'::jsonb)
) from business_settings b where singleton
$$;
-- Internal upsert helper. Identifiers are whitelisted. Deferred FKs protect refs.
create function dagangflow_sync_rows(t text, records jsonb) returns void language plpgsql security invoker set search_path=public,pg_temp as $$
begin
 if t not in ('products','sales','stock_movements','stock_purchases','expenses','daily_closings') or jsonb_typeof(records)<>'array' then raise exception 'Tabel/data tidak valid'; end if;
 execute format('insert into public.%I(id,data) select (x->>''id'')::uuid,x from jsonb_array_elements($1) x on conflict(id) do update set data=excluded.data,updated_at=now() where %I.data is distinct from excluded.data',t,t) using records;
 execute format('delete from public.%I a where not exists (select 1 from jsonb_array_elements($1) x where (x->>''id'')::uuid=a.id)',t) using records;
end $$;
create function dagangflow_save(p_revision bigint,p_state jsonb) returns jsonb language plpgsql security invoker set search_path=public,pg_temp as $$
declare old jsonb; rev bigint; locked_date text; k text; c record; a numeric; q numeric; n bigint; p numeric; ex numeric; buy numeric; expected numeric; cur_date text;
begin
 -- All operations serialize for this single business, preventing concurrent oversell.
 set constraints all deferred;
 select revision into rev from business_settings where singleton for update;
 if rev is distinct from p_revision then raise exception 'REVISION_CONFLICT' using errcode='40001'; end if;
 old:=dagangflow_state();
 if jsonb_typeof(p_state->'settings')<>'object' then raise exception 'Pengaturan tidak valid'; end if;
 foreach k in array array['products','sales','movements','purchases','expenses','closings'] loop
  if jsonb_typeof(p_state->k) is distinct from 'array' then raise exception 'Data % tidak valid',k; end if;
  if exists(select 1 from jsonb_array_elements(p_state->k) x group by x->>'id' having count(*)>1) then raise exception 'ID duplikat'; end if;
 end loop;
 -- Reopened dates must be saved first; changes on/before a still-closed date are forbidden.
 select max(closing_date) into locked_date from daily_closings d where status='closed';
 if locked_date is not null then
  foreach k in array array['sales','movements','purchases','expenses'] loop
   if (select coalesce(jsonb_agg(x order by x->>'id'),'[]'::jsonb) from jsonb_array_elements(old->k) x where x->>'date'<=locked_date)
   is distinct from (select coalesce(jsonb_agg(x order by x->>'id'),'[]'::jsonb) from jsonb_array_elements(p_state->k) x where x->>'date'<=locked_date) then
    raise exception 'Periode sampai % sudah ditutup',locked_date;
   end if;
  end loop;
 end if;
 if exists(select 1 from sales s where not exists(select 1 from jsonb_array_elements(p_state->'sales') x where x->>'id'=s.id::text)) then raise exception 'Penjualan tidak boleh dihapus permanen'; end if;
 if exists(select 1 from sales s join lateral (select x from jsonb_array_elements(p_state->'sales') x where x->>'id'=s.id::text) a on true where s.status='cancelled' and a.x is distinct from s.data) then raise exception 'Transaksi batal tidak dapat diubah'; end if;
 if exists(select 1 from daily_closings d where not exists(select 1 from jsonb_array_elements(p_state->'closings') x where x->>'id'=d.id::text)) then raise exception 'Riwayat closing tidak boleh dihapus'; end if;
 if exists(select 1 from daily_closings d join lateral (select x from jsonb_array_elements(p_state->'closings') x where x->>'id'=d.id::text) a on true where a.x - 'status' is distinct from d.data - 'status' or (d.status='reopened' and a.x->>'status'<>'reopened')) then raise exception 'Snapshot closing tidak dapat diubah'; end if;
 if exists(select 1 from products p where (exists(select 1 from stock_movements m where m.product_id=p.id) or exists(select 1 from sale_items i where i.product_id=p.id)) and not exists(select 1 from jsonb_array_elements(p_state->'products') x where x->>'id'=p.id::text and x->>'unit'=p.unit and (x->>'track')::boolean=p.track)) then raise exception 'Produk bersejarah tidak boleh dihapus atau mengubah satuan/pelacakan'; end if;
 -- Backup prior revision for audit and recovery; no client access.
 insert into dagangflow_audit(revision,previous_state) values(rev,old);
 insert into product_categories(name) select value from jsonb_array_elements_text(p_state->'settings'->'categories') on conflict(name) do nothing;
 insert into expense_categories(name) select value from jsonb_array_elements_text(p_state->'settings'->'expenseCategories') on conflict(name) do nothing;
 perform dagangflow_sync_rows('products',p_state->'products');
 perform dagangflow_sync_rows('sales',p_state->'sales');
 perform dagangflow_sync_rows('stock_purchases',p_state->'purchases');
 perform dagangflow_sync_rows('stock_movements',p_state->'movements');
 perform dagangflow_sync_rows('expenses',p_state->'expenses');
 perform dagangflow_sync_rows('daily_closings',p_state->'closings');
 -- Sale lines and payments normalized from each transaction.
 insert into sale_items(sale_id,line_no,product_id,product_name,unit,quantity,total)
 select s.id,i.ordinality::int,(i.value->>'productId')::uuid,i.value->>'name',i.value->>'unit',(i.value->>'qty')::numeric,(i.value->>'total')::numeric from sales s cross join lateral jsonb_array_elements(s.data->'items') with ordinality as i(value,ordinality)
 on conflict(sale_id,line_no) do update set product_id=excluded.product_id, product_name=excluded.product_name,unit=excluded.unit,quantity=excluded.quantity,total=excluded.total,updated_at=now()
 where (sale_items.product_id,sale_items.product_name,sale_items.unit,sale_items.quantity,sale_items.total) is distinct from (excluded.product_id,excluded.product_name,excluded.unit,excluded.quantity,excluded.total);
 delete from sale_items i where not exists(select 1 from sales s where s.id=i.sale_id and i.line_no<=jsonb_array_length(s.data->'items'));
 insert into sale_payments(sale_id,method,amount)
 select id,'Cash',cash from sales where cash>0 union all select id,'QRIS',qris from sales where qris>0
 on conflict(sale_id,method) do update set amount=excluded.amount,updated_at=now() where sale_payments.amount is distinct from excluded.amount;
 delete from sale_payments p where not exists(select 1 from sales s where s.id=p.sale_id and ((p.method='Cash' and s.cash>0) or (p.method='QRIS' and s.qris>0)));
 insert into stock_purchase_items(purchase_id,product_id,quantity,unit_cost,total) select id,product_id,quantity,unit_cost,total from stock_purchases
 on conflict(purchase_id) do update set product_id=excluded.product_id,quantity=excluded.quantity,unit_cost=excluded.unit_cost,total=excluded.total,updated_at=now()
 where (stock_purchase_items.product_id,stock_purchase_items.quantity,stock_purchase_items.unit_cost,stock_purchase_items.total) is distinct from (excluded.product_id,excluded.quantity,excluded.unit_cost,excluded.total);
 delete from stock_purchase_items i where not exists(select 1 from stock_purchases p where p.id=i.purchase_id);
 delete from product_categories c where not exists(select 1 from jsonb_array_elements_text(p_state->'settings'->'categories') x where x=c.name);
 delete from expense_categories c where not exists(select 1 from jsonb_array_elements_text(p_state->'settings'->'expenseCategories') x where x=c.name);
 -- Validate every date, all payments, and exact per-sale per-product movement totals.
 cur_date:=to_char(now() at time zone 'Asia/Jakarta','YYYY-MM-DD');
 foreach k in array array['sales','movements','purchases','expenses','closings'] loop
  if exists(select 1 from jsonb_array_elements(p_state->k) x where (x->>'date')::date>cur_date::date or (x->>'date')::date::text<>x->>'date') then raise exception 'Tanggal tidak valid'; end if;
 end loop;
 if exists(select 1 from sales s where (select coalesce(sum(total),0) from sale_items i where i.sale_id=s.id)<>s.cash+s.qris or not exists(select 1 from sale_items i where i.sale_id=s.id)) then raise exception 'Pembayaran tidak sesuai nominal transaksi'; end if;
 if exists(
 with needed as (select i.sale_id ref,i.product_id,s.sale_date d,-sum(i.quantity) delta from sale_items i join sales s on s.id=i.sale_id join products p on p.id=i.product_id where s.status='active' and p.track group by i.sale_id,i.product_id,s.sale_date),
 actual as (select reference_id ref,product_id,movement_date d,sum(delta) delta from stock_movements where kind='sale' group by reference_id,product_id,movement_date)
 select 1 from needed full join actual using(ref,product_id,d) where needed.delta is distinct from actual.delta
 ) then raise exception 'Mutasi penjualan tidak konsisten'; end if;
 if exists(
 with actual as(select reference_id ref,product_id,movement_date d,sum(delta) delta from stock_movements where kind='purchase' group by reference_id,product_id,movement_date)
 select 1 from stock_purchases p full join actual a on a.ref=p.id and a.product_id=p.product_id and a.d=p.purchase_date where p.quantity is distinct from a.delta
 ) then raise exception 'Mutasi pembelian tidak konsisten'; end if;
 if exists(select 1 from stock_movements where kind='opening' group by product_id having count(*)>1) then raise exception 'Stok awal hanya boleh sekali per produk'; end if;
 if exists(
 select 1 from (select m.product_id,m.movement_date,sum(sum(m.delta)) over(partition by m.product_id order by m.movement_date rows unbounded preceding) balance from stock_movements m join products p on p.id=m.product_id where p.track group by m.product_id,m.movement_date) l where balance<0
 ) then raise exception 'Stok tidak mencukupi'; end if;
 -- Recalculate snapshot totals for newly closed books.
 for c in select d.* from daily_closings d where d.status='closed' and not exists(select 1 from jsonb_array_elements(old->'closings') x where x->>'id'=d.id::text) loop
  select coalesce(sum(cash),0),coalesce(sum(qris),0),count(*) into a,q,n from sales where sale_date=c.closing_date and status='active';
  select coalesce(sum(i.quantity),0) into p from sale_items i join sales s on s.id=i.sale_id where s.sale_date=c.closing_date and s.status='active';
  select coalesce(sum(amount),0) into ex from expenses where expense_date=c.closing_date;
  select coalesce(sum(total),0) into buy from stock_purchases where purchase_date=c.closing_date and paid;
  select c.opening+a-coalesce((select sum(amount) from expenses where expense_date=c.closing_date and method='Cash'),0)-coalesce((select sum(total) from stock_purchases where purchase_date=c.closing_date and paid and method='Cash'),0) into expected;
  if c.expected<>expected or (c.data->'snapshot'->>'rev')::numeric is distinct from a+q or (c.data->'snapshot'->>'cash')::numeric is distinct from a or (c.data->'snapshot'->>'qris')::numeric is distinct from q or (c.data->'snapshot'->>'count')::numeric is distinct from n::numeric or (c.data->'snapshot'->>'quantity')::numeric is distinct from p or (c.data->'snapshot'->>'expense')::numeric is distinct from ex or (c.data->'snapshot'->>'purchase')::numeric is distinct from buy then raise exception 'Snapshot closing tidak sesuai data'; end if;
 end loop;
 update business_settings set data=p_state->'settings',revision=rev+1,updated_at=now() where singleton;
 set constraints all immediate;
 return dagangflow_state();
end $$;
revoke all on function dagangflow_state(),dagangflow_sync_rows(text,jsonb),dagangflow_save(bigint,jsonb) from public,anon,authenticated;
grant execute on function dagangflow_state(),dagangflow_sync_rows(text,jsonb),dagangflow_save(bigint,jsonb) to service_role;
commit;
