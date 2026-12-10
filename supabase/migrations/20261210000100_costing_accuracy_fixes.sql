-- แก้ไขความแม่นยำการคำนวณต้นทุน-กำไร:
-- 1) private.calc_addon_recipe_cost ดึงราคาต่อหน่วยล่าสุดจากประวัติการซื้อ (purchase_lines) ก่อน fallback ไป ingredients.last_cost
-- 2) public.get_addon_sales คูณสัดส่วน (total - vat - service) / subtotal เพื่อหักส่วนลดบิลและ VAT ออกให้ตรงกับ Dashboard/Ledger
-- 3) public.settle_bill จัดรายการ QR แบบจ่ายเพิ่ม (price_extra > 0) เป็น type = 'buffet', cost_source = 'buffet' เพื่อไม่ทำให้ Food cost บุฟเฟต์เพี้ยน

create index if not exists purchase_lines_shop_ing_idx
  on public.purchase_lines (shop_id, ingredient_id);

create or replace function private.calc_addon_recipe_cost(
  p_shop_id uuid,
  p_addon_id uuid,
  p_option_ids text[] default null
) returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select
    case
      when count(*) = 0 then null::bigint
      else round(sum(r.qty * coalesce(lp.unit_cost, i.last_cost::numeric)))::bigint
    end
  from public.addon_recipes r
  join public.ingredients i
    on i.shop_id = r.shop_id
   and i.id = r.ingredient_id
  left join lateral (
    select pl.total::numeric / pl.qty as unit_cost
    from public.purchase_lines pl
    join public.purchases p
      on p.id = pl.purchase_id
     and p.shop_id = pl.shop_id
    where pl.shop_id = r.shop_id
      and pl.ingredient_id = r.ingredient_id
      and pl.qty > 0
    order by p.business_date desc, p.at desc, pl.id desc
    limit 1
  ) lp on true
  where r.shop_id = p_shop_id
    and r.addon_id = p_addon_id
    and (
      r.modifier_option_id = ''
      or r.modifier_option_id = any(coalesce(p_option_ids, array[]::text[]))
    );
$$;

revoke all on function private.calc_addon_recipe_cost(uuid, uuid, text[]) from public, anon, authenticated;

create or replace function public.get_addon_sales(
  p_shop_id uuid,
  p_from date,
  p_to date,
  p_token text default null
) returns table (
  business_date date,
  name text,
  qty bigint,
  rev numeric,
  cost numeric
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_session record;
  v_costs boolean := private.can_manage_shop(p_shop_id);
begin
  if p_token is null then
    if not private.can_read_shop(p_shop_id) then
      raise exception 'not allowed' using errcode = '42501';
    end if;
  else
    v_session := private.require_staff_session(p_token);
    if v_session.shop_id <> p_shop_id then
      raise exception 'not allowed' using errcode = '42501';
    end if;
    if not v_costs then
      v_costs := v_session.staff_role = 'owner'
        or (v_session.staff_role = 'manager' and exists (
          select 1 from public.staff s
          where s.id = v_session.staff_id and s.can_view_costs
        ));
    end if;
  end if;

  if p_from is null or p_to is null or p_from > p_to or p_to - p_from > 400 then
    raise exception 'invalid date range' using errcode = '22023';
  end if;

  return query
  select b.business_date, l.name,
         sum(l.qty)::bigint,
         sum(l.qty::numeric * l.price * k.item_net_factor),
         case when v_costs then sum(l.qty::numeric * coalesce(l.cost, 0)) else null end
  from public.bills b
  cross join lateral (
    select case when b.subtotal = 0 then 1::numeric
                else (b.total - b.vat - b.service)::numeric / b.subtotal end as item_net_factor
  ) k
  join public.bill_lines l on l.shop_id = b.shop_id and l.bill_id = b.id
  where b.shop_id = p_shop_id
    and b.business_date between p_from and p_to
    and not b.voided
    and l.type = 'addon'
  group by b.business_date, l.name
  order by 1, 4 desc, 2;
end;
$$;

revoke all on function public.get_addon_sales(uuid, date, date, text) from public, anon;
grant execute on function public.get_addon_sales(uuid, date, date, text) to authenticated;

create or replace function public.settle_bill(
  p_token text,
  p_bill_id uuid,
  p_session_id uuid,
  p_table_id uuid,
  p_package_id uuid,
  p_timing text,
  p_heads_a integer,
  p_heads_c integer,
  p_heads_f integer,
  p_addons jsonb,
  p_method_id uuid,
  p_received bigint,
  p_expected_total bigint,
  p_at timestamptz,
  p_bank_account_id uuid default null,
  p_notes text default '',
  p_seq bigint default null,
  p_rounding text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me record;
  v_bill_shop uuid;
  v_shop public.shops;
  v_session public.table_sessions;
  v_pkg public.packages;
  v_method public.payment_methods;
  v_table_name text;
  v_a integer := p_heads_a;
  v_c integer := p_heads_c;
  v_f integer := p_heads_f;
  v_addons jsonb := p_addons;
  v_totals record;
  v_qr_extra_subtotal bigint := 0;
  v_subtotal bigint;
  v_amounts record;
  v_received bigint;
  v_change bigint := 0;
  v_bank_id uuid;
  v_bank_info text;
  v_eat_until timestamptz;
  v_limit integer := 0;
  v_seq bigint;
  v_no text;
  v_device_code text;
  v_machine_code text;
  v_is_tax boolean;
  v_shift_id uuid;
begin
  v_me := private.require_staff_session(p_token);

  select d.code, d.rd_machine_code into v_device_code, v_machine_code from public.devices d where d.id = v_me.device_id for update;

  select b.shop_id into v_bill_shop from public.bills b where b.id = p_bill_id;
  if v_bill_shop = v_me.shop_id then
    return private.bill_json(p_bill_id);
  elsif v_bill_shop is not null then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  if least(p_heads_a, p_heads_c, p_heads_f) < 0 then
    raise exception 'invalid head count' using errcode = '22023';
  end if;
  if p_rounding is not null and p_rounding not in ('down', 'none') then
    raise exception 'invalid rounding mode' using errcode = '22023';
  end if;
  perform private.validate_addons(v_me.shop_id, p_addons);

  select sh.id into v_shift_id from public.shifts sh where sh.shop_id = v_me.shop_id and sh.closed_at is null;
  if v_shift_id is null then
    raise exception 'no open shift' using errcode = '22023';
  end if;

  select * into v_shop from public.shops s where s.id = v_me.shop_id;
  v_session := private.open_or_get_session(
    v_me.shop_id, p_session_id, p_table_id, p_package_id, p_timing, p_notes, p_at
  );
  select * into v_pkg from public.packages p where p.id = v_session.package_id and p.shop_id = v_me.shop_id;

  if v_session.timing = 'after' then
    if p_heads_a + p_heads_c + p_heads_f > 0 or p_addons <> '{}' then
      insert into public.table_rounds (id, shop_id, session_id, at, staff_id, heads_a, heads_c, heads_f, addons)
      values (gen_random_uuid(), v_me.shop_id, v_session.id, p_at, v_me.staff_id, p_heads_a, p_heads_c, p_heads_f, p_addons);
      perform private.take_stock(v_me.shop_id, p_addons, 1);
    end if;
    v_totals := private.session_unsettled_totals(v_session.id);
    v_a := v_totals.a;
    v_c := v_totals.c;
    v_f := v_totals.f;
    v_addons := v_totals.addons;
  else
    perform private.take_stock(v_me.shop_id, p_addons, 1);
  end if;

  select coalesce(sum(oi.price_extra * oi.qty), 0)
  into v_qr_extra_subtotal
  from public.qr_orders o
  join public.qr_order_items oi
    on oi.shop_id = o.shop_id and oi.order_id = o.id
  where o.shop_id = v_me.shop_id
    and o.session_id = v_session.id
    and o.status <> 'cancelled'
    and o.settled_bill_id is null
    and oi.price_extra > 0;

  if v_a + v_c + v_f = 0 and v_addons = '{}' and v_qr_extra_subtotal = 0 then
    raise exception 'order is empty' using errcode = '22023';
  end if;

  select v_a * v_pkg.adult_price + v_c * v_pkg.child_price
         + coalesce(sum(a.price * e.value::integer), 0)
         + v_qr_extra_subtotal
  into v_subtotal
  from jsonb_each_text(v_addons) e
  join public.addons a on a.shop_id = v_me.shop_id and a.id = e.key::uuid;

  v_amounts := private.calc_bill_amounts(
    v_subtotal, v_shop.service_pct, v_shop.vat_mode, v_shop.vat_rate, coalesce(p_rounding, v_shop.rounding)
  );
  if v_amounts.total <> p_expected_total then
    raise exception 'total mismatch: expected %, server calculated %', p_expected_total, v_amounts.total
      using errcode = 'P0001';
  end if;

  select * into v_method from public.payment_methods m where m.id = p_method_id and m.shop_id = v_me.shop_id;
  if v_method.id is null then
    raise exception 'unknown payment method' using errcode = '22023';
  end if;

  v_received := v_amounts.total;
  if v_method.type = 'cash' then
    v_received := p_received;
    v_change := p_received - v_amounts.total;
    if v_change < 0 then
      raise exception 'received amount is less than total' using errcode = '22023';
    end if;
  elsif v_method.type = 'transfer' then
    select b.id, b.bank_name || ' · ' || b.account_no into v_bank_id, v_bank_info
    from public.bank_accounts b
    where b.shop_id = v_me.shop_id and b.active and (p_bank_account_id is null or b.id = p_bank_account_id)
    order by b.bank_name, b.account_no
    limit 1;
  end if;

  if v_shop.use_timer and v_pkg.time_limit_min > 0 then
    v_limit := v_pkg.time_limit_min;
    v_eat_until := v_session.opened_at + make_interval(mins => v_limit);
  end if;

  if p_seq is null then
    update public.devices d set receipt_seq = d.receipt_seq + 1
    where d.id = v_me.device_id returning d.receipt_seq into v_seq;
  else
    update public.devices d set receipt_seq = p_seq
    where d.id = v_me.device_id and d.receipt_seq < p_seq
    returning d.receipt_seq into v_seq;
    if v_seq is null then
      raise exception 'receipt number already used' using errcode = '23505';
    end if;
  end if;
  v_no := v_shop.branch_code || '-' || v_device_code || '-' || lpad(v_seq::text, 6, '0');

  select o.vat_registered and v_shop.vat_mode <> 'none' and v_machine_code is not null
  into v_is_tax from public.organizations o where o.id = v_shop.org_id;

  select t.name into v_table_name from public.dining_tables t where t.id = v_session.table_id;

  insert into public.bills (
    id, shop_id, device_id, shift_id, session_id, no, business_date, at,
    table_id, table_name, staff_id, staff_name, package_id,
    subtotal, service, vat, rounding, total, heads_a, heads_c, heads_f,
    method_id, method_name, method_type, received, change_amount,
    vat_mode, vat_rate, bank_account_id, bank_account_info, eat_until, time_limit_min,
    rd_machine_code, is_tax_invoice
  ) values (
    p_bill_id, v_me.shop_id, v_me.device_id, v_shift_id, v_session.id, v_no,
    ((p_at at time zone 'Asia/Bangkok') - make_interval(mins => v_shop.day_cutoff_minutes))::date, p_at,
    v_session.table_id, coalesce(v_table_name, '-'), v_me.staff_id, v_me.staff_name, v_session.package_id,
    v_subtotal, v_amounts.service, v_amounts.vat, v_amounts.rounding, v_amounts.total, v_a, v_c, v_f,
    v_method.id, v_method.name, v_method.type, v_received, v_change,
    v_shop.vat_mode, v_shop.vat_rate, v_bank_id, v_bank_info, v_eat_until, v_limit,
    v_machine_code, coalesce(v_is_tax, false)
  );

  insert into public.bill_lines (shop_id, bill_id, line_no, type, item_id, name, qty, price, cost, cost_source)
  select
    v_me.shop_id,
    p_bill_id,
    row_number() over (order by l.sort_key, l.name, l.price),
    l.type,
    l.item_id,
    l.name,
    l.qty,
    l.price,
    l.cost,
    l.cost_source
  from (
    select 1 as sort_key, 'buffet' as type, null::text as item_id, v_pkg.name || ' · ผู้ใหญ่' as name, v_a as qty, v_pkg.adult_price as price, null::bigint as cost, 'buffet'::text as cost_source
    where v_a > 0
    union all
    select 2, 'buffet', null, v_pkg.name || ' · เด็ก', v_c, v_pkg.child_price, null, 'buffet'
    where v_c > 0
    union all
    select 3, 'buffet', null, 'เด็กเล็ก (ทานฟรี)', v_f, 0, null, 'buffet'
    where v_f > 0
    union all
    select
      4,
      'addon',
      a.id::text,
      a.name,
      e.value::integer,
      a.price,
      case when a.stock_mode = 'recipe' and rc.val is not null then rc.val else a.cost end,
      case when a.stock_mode = 'recipe' and rc.val is not null then 'recipe' else 'addon' end
    from jsonb_each_text(v_addons) e
    join public.addons a on a.shop_id = v_me.shop_id and a.id = e.key::uuid
    left join lateral (
      select private.calc_addon_recipe_cost(v_me.shop_id, a.id, null) as val
      where a.stock_mode = 'recipe'
    ) rc on true
    union all
    select
      5,
      'buffet',
      coalesce(oi.menu_item_id::text, min(oi.id::text)),
      oi.item_name,
      sum(oi.qty)::integer,
      oi.price_extra,
      null::bigint,
      'buffet'::text
    from public.qr_orders o
    join public.qr_order_items oi
      on oi.shop_id = o.shop_id and oi.order_id = o.id
    where o.shop_id = v_me.shop_id
      and o.session_id = v_session.id
      and o.status <> 'cancelled'
      and o.settled_bill_id is null
      and oi.price_extra > 0
    group by oi.menu_item_id, oi.item_name, oi.price_extra
  ) l;

  if v_session.timing = 'after' then
    insert into public.settled_table_events (event_id, shop_id, bill_id)
    select r.id, v_me.shop_id, p_bill_id from public.table_rounds r
    where r.session_id = v_session.id
      and not exists (select 1 from public.settled_table_events s where s.event_id = r.id)
    union all
    select j.id, v_me.shop_id, p_bill_id from public.table_adjustments j
    where j.session_id = v_session.id
      and not exists (select 1 from public.settled_table_events s where s.event_id = j.id);
  end if;

  if v_qr_extra_subtotal > 0 then
    update public.qr_orders o
    set settled_bill_id = p_bill_id
    where o.shop_id = v_me.shop_id
      and o.session_id = v_session.id
      and o.status <> 'cancelled'
      and o.settled_bill_id is null
      and exists (
        select 1
        from public.qr_order_items oi
        where oi.shop_id = o.shop_id
          and oi.order_id = o.id
          and oi.price_extra > 0
      );
  end if;

  return private.bill_json(p_bill_id);
end;
$$;

revoke all on function public.settle_bill(text, uuid, uuid, uuid, uuid, text, integer, integer, integer, jsonb, uuid, bigint, bigint, timestamptz, uuid, text, bigint, text) from public, anon;
grant execute on function public.settle_bill(text, uuid, uuid, uuid, uuid, text, integer, integer, integer, jsonb, uuid, bigint, bigint, timestamptz, uuid, text, bigint, text) to authenticated;
