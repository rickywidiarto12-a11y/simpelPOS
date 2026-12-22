-- Optional staging-only test. Run after schema.sql in an EMPTY project.
-- Test writes are rolled back. Do not run on customer production.
begin;
do $$
declare st jsonb; p uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); m uuid:=gen_random_uuid(); op uuid:=gen_random_uuid(); exp uuid:=gen_random_uuid(); cl uuid:=gen_random_uuid(); d text:=to_char(now() at time zone 'Asia/Jakarta','YYYY-MM-DD'); rev bigint; rejected boolean;
begin
 st:=dagangflow_state();
 if (st->>'revision')::int<>0 or jsonb_array_length(st->'products')<>0 then raise exception 'Gunakan database staging kosong'; end if;
 st:=jsonb_set(st,'{products}',jsonb_build_array(jsonb_build_object('id',p,'name','Durian test','category','Durian','unit','buah','price',40000,'cost',20000,'min',1,'active',true,'track',true,'notes','')));
 st:=jsonb_set(st,'{movements}',jsonb_build_array(jsonb_build_object('id',op,'productId',p,'date',d,'type','opening','delta',10,'note','test','ref',null)));
 st:=dagangflow_save(0,st);
 if (select available from dagangflow_current_stock where id=p)<>10 then raise exception 'Opening gagal'; end if;
 st:=jsonb_set(st,'{sales}',jsonb_build_array(jsonb_build_object('id',s,'number','TEST-1','date',d,'time','10:00','status','active','cash',60000,'qris',40000,'note','','items',jsonb_build_array(jsonb_build_object('productId',p,'name','Durian test','unit','buah','qty',3,'total',100000)))));
 st:=jsonb_set(st,'{movements}',(st->'movements')||jsonb_build_array(jsonb_build_object('id',m,'productId',p,'date',d,'type','sale','delta',-3,'note','test','ref',s)));
 st:=dagangflow_save(1,st);
 if (select available from dagangflow_current_stock where id=p)<>7 then raise exception 'Sale stock gagal'; end if;
 if (select revenue from dagangflow_sales_daily where sale_date=d)<>100000 then raise exception 'Sale revenue gagal'; end if;
 if (select sum(amount) from sale_payments where sale_id=s)<>100000 then raise exception 'Split payment gagal'; end if;
 rejected:=false;
 begin perform dagangflow_save(1,st); exception when serialization_failure then rejected:=true; end;
 if not rejected then raise exception 'Conflict failed'; end if;
 -- Edit to 4 units, total unchanged: replace sale movement, not duplicate.
 st:=jsonb_set(st,'{sales,0,items,0,qty}','4');
 st:=jsonb_set(st,'{movements}',(select jsonb_agg(case when x->>'id'=m::text then jsonb_set(x,'{delta}','-4') else x end) from jsonb_array_elements(st->'movements') x));
 st:=dagangflow_save(2,st);
 if (select available from dagangflow_current_stock where id=p)<>6 then raise exception 'Sale edit gagal'; end if;
 -- Attempt oversell and make sure whole transaction is rejected.
 rejected:=false;
 begin
  perform dagangflow_save(3,jsonb_set(jsonb_set(st,'{sales,0,items,0,qty}','11'),'{movements}',(select jsonb_agg(case when x->>'id'=m::text then jsonb_set(x,'{delta}','-11') else x end) from jsonb_array_elements(st->'movements') x)));
 exception when raise_exception then rejected:=true; end;
 if not rejected or (select available from dagangflow_current_stock where id=p)<>6 then raise exception 'Negative stock guard gagal'; end if;
 -- Cancel: keeps sale record but releases stock.
 st:=jsonb_set(st,'{sales,0,status}','"cancelled"');
 st:=jsonb_set(st,'{movements}',(select jsonb_agg(x) from jsonb_array_elements(st->'movements') x where x->>'id'<>m::text));
 st:=dagangflow_save(3,st);
 if (select available from dagangflow_current_stock where id=p)<>10 or (select status from sales where id=s)<>'cancelled' then raise exception 'Cancel gagal'; end if;
 st:=jsonb_set(st,'{expenses}',jsonb_build_array(jsonb_build_object('id',exp,'date',d,'category','Transportasi','amount',20000,'method','Cash','note','test')));
 st:=dagangflow_save(4,st);
 st:=jsonb_set(st,'{closings}',jsonb_build_array(jsonb_build_object('id',cl,'date',d,'status','closed','opening',50000,'expected',30000,'actual',29000,'difference',-1000,'note','','snapshot',jsonb_build_object('rev',0,'cash',0,'qris',0,'count',0,'quantity',0,'expense',20000,'purchase',0))));
 st:=dagangflow_save(5,st);
 rejected:=false;
 begin perform dagangflow_save(6,jsonb_set(st,'{expenses,0,amount}','25000'));exception when raise_exception then rejected:=true; end;
 if not rejected then raise exception 'Closed period guard gagal'; end if;
 st:=jsonb_set(st,'{closings,0,status}','"reopened"');
 st:=dagangflow_save(6,st);
 st:=jsonb_set(st,'{expenses,0,amount}','25000');
 st:=dagangflow_save(7,st);
 if (select amount from expenses where id=exp)<>25000 then raise exception 'Reopen gagal'; end if;
 raise notice 'PASS: opening, sale, split payment, revision conflict, edit, oversell, cancel, expense, closing, reopen';
end $$;
rollback;
