-- โครงสร้างสต็อกสินค้า 3 โหมด (none / tracked / recipe) + สูตรวัตถุดิบ (addon_recipes / BOM)
-- + ระบบบัญชีกัน Double-Counting ใน sell_counter_bill / settle_bill / get_daily_sales_totals
-- + Seed วัตถุดิบและสูตรตัวอย่างสำหรับร้านเครื่องดื่ม (drink_stall) และ stock_mode ใน general_pos

-- 1.1 Schema & Column-Level Grants
alter table public.addons
  add column if not exists stock_mode text not null default 'tracked'
  check (stock_mode in ('none', 'tracked', 'recipe'));

grant select (stock_mode) on public.addons to authenticated;

alter table public.bill_lines
  add column if not exists cost_source text not null default 'addon'
  check (cost_source in ('addon', 'recipe', 'buffet'));

grant select (cost_source) on public.bill_lines to authenticated;

-- ตารางสูตรวัตถุดิบต่อเมนูและตัวเลือกเสริม (modifier_option_id = '' คือสูตรหลัก)
create table public.addon_recipes (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops (id) on delete cascade,
  addon_id uuid not null,
  modifier_option_id text not null default '',
  ingredient_id uuid not null,
  qty numeric(12, 4) not null check (qty > 0),
  unique (shop_id, addon_id, modifier_option_id, ingredient_id),
  foreign key (shop_id, addon_id) references public.addons (shop_id, id) on delete cascade,
  foreign key (shop_id, ingredient_id) references public.ingredients (shop_id, id) on delete restrict
);

create index addon_recipes_addon_idx on public.addon_recipes (shop_id, addon_id);
create index addon_recipes_ingredient_idx on public.addon_recipes (shop_id, ingredient_id);

alter table public.addon_recipes enable row level security;

grant select, insert, update, delete on public.addon_recipes to authenticated;

create policy shop_read on public.addon_recipes
  for select to authenticated
  using ((select private.can_read_shop(shop_id)));

create policy shop_insert on public.addon_recipes
  for insert to authenticated
  with check ((select private.can_manage_shop(shop_id)));

create policy shop_update on public.addon_recipes
  for update to authenticated
  using ((select private.can_manage_shop(shop_id)))
  with check ((select private.can_manage_shop(shop_id)));

create policy shop_delete on public.addon_recipes
  for delete to authenticated
  using ((select private.can_manage_shop(shop_id)));

-- 1.2 RPCs & Server-Side Accounting/Stock Integrity

-- ตัด/คืนสต็อกเฉพาะสินค้าที่ตั้ง stock_mode = 'tracked' (p_sign = -1 คือคืนสต็อก)
create or replace function private.take_stock(
  p_shop_id uuid,
  p_addons jsonb,
  p_sign integer
) returns void
language sql
security definer
set search_path = ''
as $$
  update public.addons a
  set stock = greatest(0, a.stock - p_sign * e.value::integer)
  from jsonb_each_text(p_addons) e
  where a.shop_id = p_shop_id
    and a.id = e.key::uuid
    and a.stock_mode = 'tracked';
$$;

revoke all on function private.take_stock(uuid, jsonb, integer) from public, anon, authenticated;

-- คำนวณต้นทุนสูตร (สตางค์) รวมสูตรหลัก ('') และ modifier_option_id ที่เลือก; คืน null ถ้ายังไม่มีสูตร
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
      else round(sum(r.qty * i.last_cost))::bigint
    end
  from public.addon_recipes r
  join public.ingredients i
    on i.shop_id = r.shop_id
   and i.id = r.ingredient_id
  where r.shop_id = p_shop_id
    and r.addon_id = p_addon_id
    and (
      r.modifier_option_id = ''
      or r.modifier_option_id = any(coalesce(p_option_ids, array[]::text[]))
    );
$$;

revoke all on function private.calc_addon_recipe_cost(uuid, uuid, text[]) from public, anon, authenticated;

-- บันทึก/แทนที่สูตรวัตถุดิบของเมนูแบบ atomic (เฉพาะ owner/manager)
create or replace function public.save_addon_recipe(
  p_token text,
  p_addon_id uuid,
  p_items jsonb
) returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me record;
  v_addon_id uuid;
  v_item jsonb;
  v_ing_id uuid;
  v_qty numeric(12, 4);
  v_mod_opt text;
  v_seen_pairs text[] := array[]::text[];
  v_pair text;
  v_count integer := 0;
begin
  v_me := private.require_staff_session(p_token);

  if v_me.staff_role not in ('owner', 'manager') then
    raise exception 'manager or owner is required' using errcode = '42501';
  end if;

  if p_addon_id is null then
    raise exception 'addon_id is required' using errcode = '22023';
  end if;

  select a.id
  into v_addon_id
  from public.addons a
  where a.shop_id = v_me.shop_id
    and a.id = p_addon_id
  for update;

  if v_addon_id is null then
    raise exception 'addon not found' using errcode = '22023';
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' then
    raise exception 'items must be a JSON array' using errcode = '22023';
  end if;

  -- ตรวจสอบรายการทั้งหมดก่อนลบ/แทรก
  for v_item in select value from jsonb_array_elements(p_items) loop
    if jsonb_typeof(v_item) <> 'object' then
      raise exception 'invalid recipe item' using errcode = '22023';
    end if;

    begin
      v_ing_id := (v_item ->> 'ingredient_id')::uuid;
      v_qty := (v_item ->> 'qty')::numeric(12, 4);
    exception when others then
      raise exception 'invalid ingredient_id or qty' using errcode = '22023';
    end;

    if v_ing_id is null or v_qty is null or v_qty <= 0 then
      raise exception 'ingredient_id and positive qty are required' using errcode = '22023';
    end if;

    if not exists (
      select 1
      from public.ingredients i
      where i.shop_id = v_me.shop_id
        and i.id = v_ing_id
    ) then
      raise exception 'ingredient not found in shop' using errcode = '22023';
    end if;

    v_mod_opt := trim(coalesce(v_item ->> 'modifier_option_id', ''));
    v_pair := v_mod_opt || ':' || v_ing_id::text;
    if v_pair = any(v_seen_pairs) then
      raise exception 'duplicate recipe ingredient for option' using errcode = '22023';
    end if;
    v_seen_pairs := array_append(v_seen_pairs, v_pair);
  end loop;

  delete from public.addon_recipes r
  where r.shop_id = v_me.shop_id
    and r.addon_id = p_addon_id;

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_ing_id := (v_item ->> 'ingredient_id')::uuid;
    v_qty := (v_item ->> 'qty')::numeric(12, 4);
    v_mod_opt := trim(coalesce(v_item ->> 'modifier_option_id', ''));

    insert into public.addon_recipes (
      shop_id, addon_id, modifier_option_id, ingredient_id, qty
    ) values (
      v_me.shop_id, p_addon_id, v_mod_opt, v_ing_id, v_qty
    );
    v_count := v_count + 1;
  end loop;

  insert into public.audit_log (
    shop_id, action, entity, entity_id, detail, actor_user_id
  ) values (
    v_me.shop_id,
    'save_addon_recipe',
    'addon',
    p_addon_id,
    jsonb_build_object(
      'count', v_count,
      'staff_id', v_me.staff_id,
      'staff_name', v_me.staff_name,
      'device_id', v_me.device_id
    ),
    auth.uid()
  );

  return v_count;
end;
$$;

revoke all on function public.save_addon_recipe(text, uuid, jsonb) from public, anon;
grant execute on function public.save_addon_recipe(text, uuid, jsonb) to authenticated;

-- อัปเดต sell_counter_bill ให้คำนวณต้นทุนสูตรรวม modifier และบันทึก cost_source
create or replace function public.sell_counter_bill(
  p_token text,
  p_bill_id uuid,
  p_items jsonb,
  p_method_id uuid,
  p_received bigint,
  p_expected_total bigint,
  p_at timestamptz,
  p_discount bigint default 0,
  p_bank_account_id uuid default null,
  p_seq bigint default null,
  p_rounding text default null,
  p_assign_queue boolean default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me record;
  v_bill_shop uuid;
  v_shop public.shops;
  v_method public.payment_methods;
  v_shift_id uuid;
  v_device_code text;
  v_machine_code text;
  v_is_tax boolean;
  v_seq bigint;
  v_no text;
  v_business_date date;
  v_assign_queue boolean;
  v_queue_no integer;

  v_item jsonb;
  v_line_no integer := 0;
  v_addon_id uuid;
  v_addon public.addons;
  v_qty integer;
  v_item_note text;
  v_item_mods jsonb;
  v_sel jsonb;
  v_sel_group_id text;
  v_sel_option_id text;
  v_grp jsonb;
  v_opt jsonb;
  v_price_delta bigint;
  v_mod_delta_sum bigint;
  v_mod_snapshot jsonb;
  v_selected_option_ids text[];
  v_seen_pairs text[];
  v_pair text;
  v_sel_count integer;
  v_unit_price bigint;
  v_recipe_cost bigint;
  v_line_cost bigint;
  v_cost_source text;
  v_lines jsonb := '[]'::jsonb;
  v_stock_map jsonb;

  v_subtotal bigint := 0;
  v_discount bigint := coalesce(p_discount, 0);
  v_amounts record;
  v_received bigint;
  v_change bigint := 0;
  v_bank_id uuid;
  v_bank_info text;
begin
  v_me := private.require_staff_session(p_token);

  select d.code, d.rd_machine_code
  into v_device_code, v_machine_code
  from public.devices d
  where d.id = v_me.device_id
  for update;

  select b.shop_id into v_bill_shop from public.bills b where b.id = p_bill_id;
  if v_bill_shop = v_me.shop_id then
    return private.bill_json(p_bill_id);
  elsif v_bill_shop is not null then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  if p_rounding is not null and p_rounding not in ('down', 'none') then
    raise exception 'invalid rounding mode' using errcode = '22023';
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'order is empty' using errcode = '22023';
  end if;

  select sh.id into v_shift_id
  from public.shifts sh
  where sh.shop_id = v_me.shop_id and sh.closed_at is null;
  if v_shift_id is null then
    raise exception 'no open shift' using errcode = '22023';
  end if;

  select * into v_shop from public.shops s where s.id = v_me.shop_id;
  v_assign_queue := coalesce(p_assign_queue, v_shop.business_type = 'drink_stall');
  if v_assign_queue then
    perform 1 from public.shops s where s.id = v_me.shop_id for update;
  end if;

  -- คำนวณราคา ตัวเลือกเสริม และต้นทุนสูตรฝั่งเซิร์ฟเวอร์ทั้งหมด
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_line_no := v_line_no + 1;

    if jsonb_typeof(v_item) <> 'object' then
      raise exception 'invalid item' using errcode = '22023';
    end if;

    begin
      v_addon_id := (v_item ->> 'addon_id')::uuid;
      v_qty := (v_item ->> 'qty')::integer;
    exception when others then
      raise exception 'invalid item payload' using errcode = '22023';
    end;

    if v_addon_id is null or v_qty is null or v_qty <= 0 then
      raise exception 'invalid item qty' using errcode = '22023';
    end if;

    select * into v_addon
    from public.addons a
    where a.shop_id = v_me.shop_id and a.id = v_addon_id;
    if v_addon.id is null then
      raise exception 'unknown addon' using errcode = '22023';
    end if;

    v_item_note := left(trim(coalesce(v_item ->> 'note', '')), 120);
    v_item_mods := coalesce(v_item -> 'modifiers', '[]'::jsonb);
    if jsonb_typeof(v_item_mods) <> 'array' then
      raise exception 'invalid modifiers' using errcode = '22023';
    end if;

    v_mod_delta_sum := 0;
    v_mod_snapshot := '[]'::jsonb;
    v_selected_option_ids := array[]::text[];
    v_seen_pairs := array[]::text[];

    for v_sel in select value from jsonb_array_elements(v_item_mods) loop
      if jsonb_typeof(v_sel) <> 'object' then
        raise exception 'invalid modifier selection' using errcode = '22023';
      end if;

      v_sel_group_id := v_sel ->> 'group_id';
      v_sel_option_id := v_sel ->> 'option_id';
      if v_sel_group_id is null or v_sel_option_id is null then
        raise exception 'invalid modifier selection' using errcode = '22023';
      end if;

      v_pair := v_sel_group_id || ':' || v_sel_option_id;
      if v_pair = any(v_seen_pairs) then
        raise exception 'duplicate modifier selection' using errcode = '22023';
      end if;
      v_seen_pairs := array_append(v_seen_pairs, v_pair);

      select g into v_grp
      from jsonb_array_elements(v_addon.modifier_groups) g
      where g ->> 'id' = v_sel_group_id
      limit 1;
      if v_grp is null then
        raise exception 'unknown modifier group' using errcode = '22023';
      end if;

      select o into v_opt
      from jsonb_array_elements(coalesce(v_grp -> 'options', '[]'::jsonb)) o
      where o ->> 'id' = v_sel_option_id
      limit 1;
      if v_opt is null then
        raise exception 'unknown modifier option' using errcode = '22023';
      end if;

      begin
        v_price_delta := coalesce((v_opt ->> 'price_delta')::bigint, 0);
      exception when others then
        raise exception 'invalid modifier price_delta' using errcode = '22023';
      end;
      if v_price_delta < 0 then
        raise exception 'negative modifier price_delta' using errcode = '22023';
      end if;

      v_mod_delta_sum := v_mod_delta_sum + v_price_delta;
      v_selected_option_ids := array_append(v_selected_option_ids, v_opt ->> 'id');
      v_mod_snapshot := v_mod_snapshot || jsonb_build_array(jsonb_build_object(
        'group_id', v_grp ->> 'id',
        'group_name', coalesce(v_grp ->> 'name', ''),
        'option_id', v_opt ->> 'id',
        'option_name', coalesce(v_opt ->> 'name', ''),
        'price_delta', v_price_delta
      ));
    end loop;

    -- ตรวจกฎ required และ multi ของทุกกลุ่มใน addon.modifier_groups
    for v_grp in select value from jsonb_array_elements(v_addon.modifier_groups) loop
      select count(*)::integer into v_sel_count
      from jsonb_array_elements(v_item_mods) s
      where s ->> 'group_id' = v_grp ->> 'id';

      if coalesce((v_grp ->> 'required')::boolean, false) and v_sel_count = 0 then
        raise exception 'missing required modifier: %', coalesce(v_grp ->> 'id', '') using errcode = '22023';
      end if;
      if not coalesce((v_grp ->> 'multi')::boolean, false) and v_sel_count > 1 then
        raise exception 'modifier group does not allow multiple selections: %', coalesce(v_grp ->> 'id', '') using errcode = '22023';
      end if;
    end loop;

    if v_addon.stock_mode = 'recipe' then
      v_recipe_cost := private.calc_addon_recipe_cost(v_me.shop_id, v_addon.id, v_selected_option_ids);
      if v_recipe_cost is not null then
        v_line_cost := v_recipe_cost;
        v_cost_source := 'recipe';
      else
        v_line_cost := v_addon.cost;
        v_cost_source := 'addon';
      end if;
    else
      v_line_cost := v_addon.cost;
      v_cost_source := 'addon';
    end if;

    v_unit_price := v_addon.price + v_mod_delta_sum;
    v_subtotal := v_subtotal + (v_unit_price * v_qty);

    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'line_no', v_line_no,
      'item_id', v_addon.id::text,
      'name', v_addon.name,
      'qty', v_qty,
      'price', v_unit_price,
      'cost', v_line_cost,
      'cost_source', v_cost_source,
      'modifiers', v_mod_snapshot,
      'note', v_item_note
    ));
  end loop;

  if v_discount < 0 or v_discount > v_subtotal then
    raise exception 'invalid discount' using errcode = '22023';
  end if;

  v_amounts := private.calc_bill_amounts(
    v_subtotal - v_discount,
    v_shop.service_pct,
    v_shop.vat_mode,
    v_shop.vat_rate,
    coalesce(p_rounding, v_shop.rounding)
  );
  if v_amounts.total <> p_expected_total then
    raise exception 'total mismatch: expected %, server calculated %', p_expected_total, v_amounts.total
      using errcode = 'P0001';
  end if;

  select * into v_method
  from public.payment_methods m
  where m.id = p_method_id and m.shop_id = v_me.shop_id;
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

  v_business_date := ((p_at at time zone 'Asia/Bangkok') - make_interval(mins => v_shop.day_cutoff_minutes))::date;
  if v_assign_queue then
    select coalesce(max(b.queue_no), 0) + 1
    into v_queue_no
    from public.bills b
    where b.shop_id = v_me.shop_id
      and b.business_date = v_business_date
      and b.queue_no is not null;
  end if;

  -- รวมจำนวนต่อ addon_id ก่อนตัดสต็อก (private.take_stock ตัดเฉพาะ stock_mode = 'tracked')
  select coalesce(jsonb_object_agg(x.item_id, x.qty), '{}'::jsonb)
  into v_stock_map
  from (
    select e ->> 'item_id' as item_id, sum((e ->> 'qty')::integer) as qty
    from jsonb_array_elements(v_lines) e
    group by e ->> 'item_id'
  ) x;
  perform private.take_stock(v_me.shop_id, v_stock_map, 1);

  insert into public.bills (
    id, shop_id, device_id, shift_id, session_id, no, business_date, at,
    table_id, table_name, staff_id, staff_name, package_id,
    subtotal, discount, service, vat, rounding, total, heads_a, heads_c, heads_f,
    method_id, method_name, method_type, received, change_amount,
    vat_mode, vat_rate, bank_account_id, bank_account_info, eat_until, time_limit_min,
    rd_machine_code, is_tax_invoice, queue_no
  ) values (
    p_bill_id, v_me.shop_id, v_me.device_id, v_shift_id, null, v_no,
    v_business_date, p_at,
    null, 'หน้าร้าน', v_me.staff_id, v_me.staff_name, null,
    v_subtotal, v_discount, v_amounts.service, v_amounts.vat, v_amounts.rounding, v_amounts.total, 0, 0, 0,
    v_method.id, v_method.name, v_method.type, v_received, v_change,
    v_shop.vat_mode, v_shop.vat_rate, v_bank_id, v_bank_info, null, 0,
    v_machine_code, coalesce(v_is_tax, false), v_queue_no
  );

  insert into public.bill_lines (
    shop_id, bill_id, line_no, type, item_id, name, qty, price, cost, cost_source, modifiers, note
  )
  select
    v_me.shop_id,
    p_bill_id,
    (e ->> 'line_no')::integer,
    'addon',
    e ->> 'item_id',
    e ->> 'name',
    (e ->> 'qty')::integer,
    (e ->> 'price')::bigint,
    (e ->> 'cost')::bigint,
    coalesce(e ->> 'cost_source', 'addon'),
    e -> 'modifiers',
    coalesce(e ->> 'note', '')
  from jsonb_array_elements(v_lines) e;

  return private.bill_json(p_bill_id);
end;
$$;

revoke all on function public.sell_counter_bill(text, uuid, jsonb, uuid, bigint, bigint, timestamptz, bigint, uuid, bigint, text, boolean) from public, anon;
grant execute on function public.sell_counter_bill(text, uuid, jsonb, uuid, bigint, bigint, timestamptz, bigint, uuid, bigint, text, boolean) to authenticated;

-- อัปเดต settle_bill ให้รองรับ cost_source และ recipe cost เมื่อ addon เป็น stock_mode = 'recipe'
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
      'addon',
      coalesce(oi.menu_item_id::text, min(oi.id::text)),
      oi.item_name,
      sum(oi.qty)::integer,
      oi.price_extra,
      null::bigint,
      'addon'::text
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

-- อัปเดต get_daily_sales_totals ให้แยก addon_cost และ recipe_cost ชัดเจน
drop function public.get_daily_sales_totals(uuid, date, date, text);

create function public.get_daily_sales_totals(
  p_shop_id uuid,
  p_from date,
  p_to date,
  p_token text default null
) returns table (
  business_date date,
  bills int,
  a int,
  c int,
  f int,
  gross numeric,
  net numeric,
  buffet_net numeric,
  addon_net numeric,
  addon_cost numeric,
  recipe_cost numeric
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
  with day_bills as (
    select b.business_date as bd,
           count(*)::int as n,
           sum(b.heads_a)::int as ha,
           sum(b.heads_c)::int as hc,
           sum(b.heads_f)::int as hf,
           sum(b.total)::numeric as g,
           sum(b.total - b.vat)::numeric as nt
    from public.bills b
    where b.shop_id = p_shop_id
      and b.business_date between p_from and p_to
      and not b.voided
    group by b.business_date
  ),
  day_lines as (
    select b.business_date as bd,
           sum(case when l.type = 'addon' then 0 else l.qty * l.price * k.k2 end) as bn,
           sum(case when l.type = 'addon' then l.qty * l.price * k.k2 else 0 end) as an,
           sum(case when l.type = 'addon' and l.cost_source <> 'recipe' then l.qty * coalesce(l.cost, 0) else 0 end) as ac,
           sum(case when l.type = 'addon' and l.cost_source = 'recipe' then l.qty * coalesce(l.cost, 0) else 0 end) as rc
    from public.bills b
    cross join lateral (
      select case when b.subtotal = 0 then 0::numeric
                  else (b.total - b.vat)::numeric / b.subtotal end as k2
    ) k
    join public.bill_lines l on l.shop_id = b.shop_id and l.bill_id = b.id
    where b.shop_id = p_shop_id
      and b.business_date between p_from and p_to
      and not b.voided
    group by b.business_date
  )
  select d.bd, d.n, d.ha, d.hc, d.hf, d.g, d.nt,
         coalesce(x.bn, 0), coalesce(x.an, 0),
         case when v_costs then coalesce(x.ac, 0) else null end,
         case when v_costs then coalesce(x.rc, 0) else null end
  from day_bills d
  left join day_lines x on x.bd = d.bd
  order by d.bd;
end;
$$;

revoke all on function public.get_daily_sales_totals(uuid, date, date, text) from public, anon;
grant execute on function public.get_daily_sales_totals(uuid, date, date, text) to authenticated;

-- อัปเดต private.seed_business_template_internal:
-- - drink_stall: default_option_id (s100/iced), 8 วัตถุดิบ + initial_stock, 8 เมนูชง (recipe) + addon_recipes (รวม extra_shot/boba), 2 สินค้าพร้อมขาย (tracked)
-- - general_pos: อาหารทำสด stock_mode = 'none', เครื่องดื่ม/ขนม stock_mode = 'tracked'
create or replace function private.seed_business_template_internal(
  p_shop_id uuid,
  p_business_type text,
  p_as_sample boolean default false,
  p_include_tables boolean default true,
  p_include_packages boolean default true,
  p_include_addons boolean default true,
  p_include_qr_menu boolean default true
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_as_sample boolean := coalesce(p_as_sample, false);
  v_include_tables boolean := coalesce(p_include_tables, true);
  v_include_packages boolean := coalesce(p_include_packages, true);
  v_include_addons boolean := coalesce(p_include_addons, true);
  v_include_qr_menu boolean := coalesce(p_include_qr_menu, true);
  v_addons integer := 0;
  v_packages integer := 0;
  v_tables integer := 0;
  v_qr_menu_items integer := 0;
  v_skipped integer := 0;
  v_ing record;
  v_ing_id uuid;
  v_drink_modifiers jsonb := '[
    {
      "id": "sweetness",
      "name": "ระดับความหวาน",
      "required": true,
      "multi": false,
      "default_option_id": "s100",
      "options": [
        {"id": "s0", "name": "ไม่หวาน (0%)", "price_delta": 0},
        {"id": "s25", "name": "หวานน้อยมาก (25%)", "price_delta": 0},
        {"id": "s50", "name": "หวานน้อย (50%)", "price_delta": 0},
        {"id": "s75", "name": "หวานกลาง (75%)", "price_delta": 0},
        {"id": "s100", "name": "หวานปกติ (100%)", "price_delta": 0}
      ]
    },
    {
      "id": "serve_type",
      "name": "ประเภท",
      "required": true,
      "multi": false,
      "default_option_id": "iced",
      "options": [
        {"id": "hot", "name": "ร้อน", "price_delta": 0},
        {"id": "iced", "name": "เย็น", "price_delta": 0},
        {"id": "blended", "name": "ปั่น", "price_delta": 500}
      ]
    },
    {
      "id": "toppings",
      "name": "ท็อปปิ้ง",
      "required": false,
      "multi": true,
      "options": [
        {"id": "boba", "name": "ไข่มุก", "price_delta": 500},
        {"id": "jelly", "name": "เจลลี่", "price_delta": 500},
        {"id": "extra_shot", "name": "เพิ่มช็อต", "price_delta": 1000}
      ]
    }
  ]'::jsonb;
begin
  if p_business_type is null or p_business_type not in ('buffet_classic', 'buffet_qr', 'drink_stall', 'general_pos') then
    raise exception 'invalid business type' using errcode = '22023';
  end if;

  if p_business_type in ('buffet_classic', 'buffet_qr') then
    if v_include_tables then
      insert into public.dining_tables (shop_id, name, seats, zone, is_sample)
      select p_shop_id, 'T' || lpad(n::text, 2, '0'), 4, 'โซนหลัก', v_as_sample
      from generate_series(1, 8) n
      where not exists (
        select 1 from public.dining_tables existing
        where existing.shop_id = p_shop_id
          and lower(trim(existing.name)) = lower(trim('T' || lpad(n::text, 2, '0')))
      );
      get diagnostics v_tables = row_count;
      v_skipped := v_skipped + (8 - v_tables);
    end if;

    if v_include_packages then
      insert into public.packages (shop_id, name, adult_price, child_price, time_limit_min, is_sample)
      select p_shop_id, v.name, v.adult_price, v.child_price, v.time_limit_min, v_as_sample
      from (
        values
          ('บุฟเฟต์ 199฿', 19900, 9900, 90),
          ('บุฟเฟต์พรีเมียม 299฿', 29900, 14900, 120)
      ) as v(name, adult_price, child_price, time_limit_min)
      where not exists (
        select 1 from public.packages existing
        where existing.shop_id = p_shop_id
          and lower(trim(existing.name)) = lower(trim(v.name))
      );
      get diagnostics v_packages = row_count;
      v_skipped := v_skipped + (2 - v_packages);
    end if;

    if v_include_addons then
      insert into public.addons (shop_id, name, category, price, cost, stock, stock_mode, is_sample, image_url)
      select
        p_shop_id,
        v.name,
        v.category,
        v.price,
        case when v_as_sample then v.cost else 0 end,
        v.stock,
        'tracked',
        v_as_sample,
        v.image_url
      from (
        values
          ('น้ำแข็ง', 'เครื่องดื่ม', 2000, 500, 50, '/images/templates/ice-bucket.webp'),
          ('น้ำเปล่า', 'เครื่องดื่ม', 1500, 500, 48, '/images/templates/drinking-water.webp'),
          ('น้ำอัดลม', 'เครื่องดื่ม', 2500, 1200, 48, '/images/templates/soft-drink.webp')
      ) as v(name, category, price, cost, stock, image_url)
      where not exists (
        select 1 from public.addons existing
        where existing.shop_id = p_shop_id
          and lower(trim(existing.name)) = lower(trim(v.name))
      );
      get diagnostics v_addons = row_count;
      v_skipped := v_skipped + (3 - v_addons);
    end if;

    if p_business_type = 'buffet_qr' and v_include_qr_menu then
      insert into public.qr_menu_items (
        shop_id, category, name, description, price_extra, package_ids, max_per_round, available, is_sample, sort_order, image_url
      )
      select
        p_shop_id, v.category, v.name, '', v.price_extra, '{}', 5, true, v_as_sample, v.sort_order, v.image_url
      from (
        values
          ('เนื้อหมู', 'สามชั้นสไลด์', 0, 1, '/images/templates/pork-belly-slice.webp'),
          ('เนื้อหมู', 'สันคอหมูสไลด์', 0, 2, '/images/templates/pork-neck-slice.webp'),
          ('เนื้อหมู', 'เบคอนรมควัน', 5900, 3, '/images/templates/smoked-bacon.webp'),
          ('เนื้อวัว', 'เนื้อริบอายสไลด์', 7900, 4, '/images/templates/ribeye-beef-slice.webp'),
          ('ซีฟู้ด', 'กุ้งสด', 0, 5, '/images/templates/fresh-shrimp.webp'),
          ('ซีฟู้ด', 'ปลาหมึกสด', 0, 6, '/images/templates/fresh-squid.webp'),
          ('ลูกชิ้น', 'ลูกชิ้นรวมมิตร', 0, 7, '/images/templates/mixed-meatballs.webp'),
          ('ลูกชิ้น', 'เต้าหู้ชีส', 0, 8, '/images/templates/cheese-tofu.webp'),
          ('ผักและเส้น', 'ผักรวม', 0, 9, '/images/templates/mixed-veggies.webp'),
          ('ผักและเส้น', 'วุ้นเส้น', 0, 10, '/images/templates/glass-noodles.webp'),
          ('ผักและเส้น', 'เห็ดเข็มทอง', 0, 11, '/images/templates/enoki-mushroom.webp'),
          ('น้ำจิ้ม', 'น้ำจิ้มสุกี้/ซีฟู้ด', 0, 12, '/images/templates/suki-seafood-sauce.webp')
      ) as v(category, name, price_extra, sort_order, image_url)
      where not exists (
        select 1 from public.qr_menu_items existing
        where existing.shop_id = p_shop_id
          and lower(trim(existing.name)) = lower(trim(v.name))
      );
      get diagnostics v_qr_menu_items = row_count;
      v_skipped := v_skipped + (12 - v_qr_menu_items);
    end if;

  elsif p_business_type = 'drink_stall' then
    if v_include_addons then
      insert into public.categories (shop_id, kind, name, sort_order)
      values
        (p_shop_id, 'addon', 'ชา', 1),
        (p_shop_id, 'addon', 'กาแฟ', 2),
        (p_shop_id, 'addon', 'นม/โกโก้', 3),
        (p_shop_id, 'addon', 'โซดา', 4),
        (p_shop_id, 'addon', 'สินค้าพร้อมขาย', 5),
        (p_shop_id, 'ingredient', 'วัตถุดิบร้านน้ำ', 10)
      on conflict (shop_id, kind, name) do nothing;

      -- Seed วัตถุดิบร้านน้ำ (เฉพาะชื่อที่ยังไม่มีในร้าน) + initial_stock
      for v_ing in
        select * from (
          values
            ('เมล็ดกาแฟคั่ว', 'กก.', 45000::bigint, 1.000::numeric(12,3), 'dry', 2.000::numeric(12,3)),
            ('ผงชาไทย', 'กก.', 22000::bigint, 1.000::numeric(12,3), 'dry', 2.000::numeric(12,3)),
            ('ผงชาเขียว', 'กก.', 28000::bigint, 1.000::numeric(12,3), 'dry', 1.500::numeric(12,3)),
            ('ผงโกโก้', 'กก.', 32000::bigint, 1.000::numeric(12,3), 'dry', 1.500::numeric(12,3)),
            ('นมสด', 'ลิตร', 5500::bigint, 5.000::numeric(12,3), 'fridge', 10.000::numeric(12,3)),
            ('นมข้นหวาน', 'ลิตร', 6500::bigint, 3.000::numeric(12,3), 'fridge', 5.000::numeric(12,3)),
            ('แก้ว 16oz+ฝา+หลอด', 'ชุด', 350::bigint, 100.000::numeric(12,3), 'dry', 200.000::numeric(12,3)),
            ('ไข่มุก', 'กก.', 9000::bigint, 1.000::numeric(12,3), 'dry', 2.000::numeric(12,3))
        ) as t(name, unit, last_cost, par, location, init_qty)
      loop
        select i.id
        into v_ing_id
        from public.ingredients i
        where i.shop_id = p_shop_id
          and lower(trim(i.name)) = lower(trim(v_ing.name))
        limit 1;

        if v_ing_id is null then
          insert into public.ingredients (
            shop_id, name, unit, last_cost, par, category, use_per_head, location, count_freq
          ) values (
            p_shop_id, v_ing.name, v_ing.unit, v_ing.last_cost, v_ing.par, 'วัตถุดิบร้านน้ำ', 0, v_ing.location, 'daily'
          )
          returning id into v_ing_id;

          insert into public.initial_stock (shop_id, ingredient_id, qty, cost)
          values (p_shop_id, v_ing_id, v_ing.init_qty, v_ing.last_cost)
          on conflict (shop_id, ingredient_id) do nothing;
        end if;
      end loop;

      -- 8 เมนูชง (recipe) + 2 สินค้าพร้อมขาย (tracked)
      insert into public.addons (
        shop_id, name, category, price, cost, stock, stock_mode, is_sample, modifier_groups, image_url
      )
      select
        p_shop_id,
        v.name,
        v.category,
        v.price,
        case when v_as_sample then v.cost else 0 end,
        v.stock,
        v.stock_mode,
        v_as_sample,
        v.mods,
        v.image_url
      from (
        values
          ('ชาไทย', 'ชา', 4500, 1500, 50, 'recipe', v_drink_modifiers, '/images/templates/thai-tea.webp'),
          ('ชาเขียว', 'ชา', 4500, 1500, 50, 'recipe', v_drink_modifiers, '/images/templates/green-tea.webp'),
          ('อเมริกาโน่', 'กาแฟ', 5000, 1600, 50, 'recipe', v_drink_modifiers, '/images/templates/americano.webp'),
          ('โกโก้', 'นม/โกโก้', 4500, 1600, 50, 'recipe', v_drink_modifiers, '/images/templates/cocoa.webp'),
          ('นมสด', 'นม/โกโก้', 4000, 1400, 50, 'recipe', v_drink_modifiers, '/images/templates/fresh-milk.webp'),
          ('นมชมพู', 'นม/โกโก้', 4000, 1300, 50, 'recipe', v_drink_modifiers, '/images/templates/pink-milk.webp'),
          ('ชามะนาว', 'ชา', 4500, 1400, 50, 'recipe', v_drink_modifiers, '/images/templates/lemon-tea.webp'),
          ('น้ำแดงโซดา', 'โซดา', 4000, 1200, 50, 'recipe', v_drink_modifiers, '/images/templates/red-soda.webp'),
          ('น้ำดื่มขวด', 'สินค้าพร้อมขาย', 1500, 600, 24, 'tracked', '[]'::jsonb, '/images/templates/drinking-water.webp'),
          ('ครัวซองต์เนยสด', 'สินค้าพร้อมขาย', 6500, 2800, 12, 'tracked', '[]'::jsonb, '')
      ) as v(name, category, price, cost, stock, stock_mode, mods, image_url)
      where not exists (
        select 1 from public.addons existing
        where existing.shop_id = p_shop_id
          and lower(trim(existing.name)) = lower(trim(v.name))
      );
      get diagnostics v_addons = row_count;
      v_skipped := v_skipped + (10 - v_addons);

      -- ผูกสูตรหลัก ('') และสูตรตัวเลือกเสริม (extra_shot, boba) ให้เมนูชง
      insert into public.addon_recipes (shop_id, addon_id, modifier_option_id, ingredient_id, qty)
      select p_shop_id, a.id, r.mod_opt, i.id, r.qty
      from (
        values
          ('ชาไทย', '', 'ผงชาไทย', 0.0250::numeric(12,4)),
          ('ชาไทย', '', 'นมสด', 0.0600::numeric(12,4)),
          ('ชาไทย', '', 'นมข้นหวาน', 0.0400::numeric(12,4)),
          ('ชาไทย', '', 'แก้ว 16oz+ฝา+หลอด', 1.0000::numeric(12,4)),
          ('ชาเขียว', '', 'ผงชาเขียว', 0.0200::numeric(12,4)),
          ('ชาเขียว', '', 'นมสด', 0.0600::numeric(12,4)),
          ('ชาเขียว', '', 'นมข้นหวาน', 0.0400::numeric(12,4)),
          ('ชาเขียว', '', 'แก้ว 16oz+ฝา+หลอด', 1.0000::numeric(12,4)),
          ('อเมริกาโน่', '', 'เมล็ดกาแฟคั่ว', 0.0180::numeric(12,4)),
          ('อเมริกาโน่', '', 'แก้ว 16oz+ฝา+หลอด', 1.0000::numeric(12,4)),
          ('โกโก้', '', 'ผงโกโก้', 0.0250::numeric(12,4)),
          ('โกโก้', '', 'นมสด', 0.0600::numeric(12,4)),
          ('โกโก้', '', 'นมข้นหวาน', 0.0400::numeric(12,4)),
          ('โกโก้', '', 'แก้ว 16oz+ฝา+หลอด', 1.0000::numeric(12,4)),
          ('นมสด', '', 'นมสด', 0.1500::numeric(12,4)),
          ('นมสด', '', 'นมข้นหวาน', 0.0300::numeric(12,4)),
          ('นมสด', '', 'แก้ว 16oz+ฝา+หลอด', 1.0000::numeric(12,4)),
          ('นมชมพู', '', 'นมสด', 0.1200::numeric(12,4)),
          ('นมชมพู', '', 'นมข้นหวาน', 0.0400::numeric(12,4)),
          ('นมชมพู', '', 'แก้ว 16oz+ฝา+หลอด', 1.0000::numeric(12,4)),
          ('ชามะนาว', '', 'ผงชาไทย', 0.0200::numeric(12,4)),
          ('ชามะนาว', '', 'แก้ว 16oz+ฝา+หลอด', 1.0000::numeric(12,4)),
          ('น้ำแดงโซดา', '', 'แก้ว 16oz+ฝา+หลอด', 1.0000::numeric(12,4)),
          -- ตัวเลือกเสริมสำหรับเมนูชงทั้ง 8 รายการ
          ('ชาไทย', 'extra_shot', 'เมล็ดกาแฟคั่ว', 0.0180::numeric(12,4)),
          ('ชาไทย', 'boba', 'ไข่มุก', 0.0300::numeric(12,4)),
          ('ชาเขียว', 'extra_shot', 'เมล็ดกาแฟคั่ว', 0.0180::numeric(12,4)),
          ('ชาเขียว', 'boba', 'ไข่มุก', 0.0300::numeric(12,4)),
          ('อเมริกาโน่', 'extra_shot', 'เมล็ดกาแฟคั่ว', 0.0180::numeric(12,4)),
          ('อเมริกาโน่', 'boba', 'ไข่มุก', 0.0300::numeric(12,4)),
          ('โกโก้', 'extra_shot', 'เมล็ดกาแฟคั่ว', 0.0180::numeric(12,4)),
          ('โกโก้', 'boba', 'ไข่มุก', 0.0300::numeric(12,4)),
          ('นมสด', 'extra_shot', 'เมล็ดกาแฟคั่ว', 0.0180::numeric(12,4)),
          ('นมสด', 'boba', 'ไข่มุก', 0.0300::numeric(12,4)),
          ('นมชมพู', 'extra_shot', 'เมล็ดกาแฟคั่ว', 0.0180::numeric(12,4)),
          ('นมชมพู', 'boba', 'ไข่มุก', 0.0300::numeric(12,4)),
          ('ชามะนาว', 'extra_shot', 'เมล็ดกาแฟคั่ว', 0.0180::numeric(12,4)),
          ('ชามะนาว', 'boba', 'ไข่มุก', 0.0300::numeric(12,4)),
          ('น้ำแดงโซดา', 'extra_shot', 'เมล็ดกาแฟคั่ว', 0.0180::numeric(12,4)),
          ('น้ำแดงโซดา', 'boba', 'ไข่มุก', 0.0300::numeric(12,4))
      ) as r(addon_name, mod_opt, ing_name, qty)
      join public.addons a
        on a.shop_id = p_shop_id
       and lower(trim(a.name)) = lower(trim(r.addon_name))
      join public.ingredients i
        on i.shop_id = p_shop_id
       and lower(trim(i.name)) = lower(trim(r.ing_name))
      on conflict (shop_id, addon_id, modifier_option_id, ingredient_id) do nothing;
    end if;

  elsif p_business_type = 'general_pos' then
    if v_include_addons then
      insert into public.categories (shop_id, kind, name, sort_order)
      values
        (p_shop_id, 'addon', 'อาหารจานเดียว', 1),
        (p_shop_id, 'addon', 'เครื่องดื่ม', 2),
        (p_shop_id, 'addon', 'ขนม', 3)
      on conflict (shop_id, kind, name) do nothing;

      insert into public.addons (shop_id, name, category, price, cost, stock, stock_mode, is_sample, image_url)
      select
        p_shop_id,
        v.name,
        v.category,
        v.price,
        case when v_as_sample then v.cost else 0 end,
        v.stock,
        v.stock_mode,
        v_as_sample,
        v.image_url
      from (
        values
          ('ข้าวกะเพราหมูสับ', 'อาหารจานเดียว', 6000, 2500, 30, 'none', '/images/templates/kaprao-pork.webp'),
          ('ข้าวผัดหมู', 'อาหารจานเดียว', 6000, 2400, 30, 'none', '/images/templates/fried-rice-pork.webp'),
          ('ข้าวไข่เจียวหมูสับ', 'อาหารจานเดียว', 5000, 1800, 30, 'none', '/images/templates/omelette-rice.webp'),
          ('น้ำเปล่า', 'เครื่องดื่ม', 1500, 500, 48, 'tracked', '/images/templates/drinking-water.webp'),
          ('ชาเย็น', 'เครื่องดื่ม', 3500, 1200, 30, 'tracked', '/images/templates/thai-tea.webp'),
          ('กาแฟเย็น', 'เครื่องดื่ม', 4500, 1500, 30, 'tracked', '/images/templates/iced-coffee.webp'),
          ('ขนมปังปิ้งเนยนม', 'ขนม', 3500, 1200, 25, 'tracked', '/images/templates/butter-milk-toast.webp'),
          ('บราวนี่', 'ขนม', 4500, 1800, 20, 'tracked', '/images/templates/brownie.webp')
      ) as v(name, category, price, cost, stock, stock_mode, image_url)
      where not exists (
        select 1 from public.addons existing
        where existing.shop_id = p_shop_id
          and lower(trim(existing.name)) = lower(trim(v.name))
      );
      get diagnostics v_addons = row_count;
      v_skipped := v_skipped + (8 - v_addons);
    end if;
  end if;

  return jsonb_build_object(
    'addons', v_addons,
    'packages', v_packages,
    'tables', v_tables,
    'qr_menu_items', v_qr_menu_items,
    'skipped', v_skipped
  );
end;
$$;

revoke all on function private.seed_business_template_internal(uuid, text, boolean, boolean, boolean, boolean, boolean) from public, anon, authenticated;
