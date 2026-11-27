-- เพิ่มคอลัมน์ note ต่อรายการใน bill_lines (สูงสุด 120 ตัวอักษร) พร้อมรองรับใน sell_counter_bill

alter table public.bill_lines
  add column if not exists note text not null default ''
  check (char_length(note) <= 120);

grant select (note) on public.bill_lines to authenticated;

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
  v_seen_pairs text[];
  v_pair text;
  v_sel_count integer;
  v_unit_price bigint;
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

  -- คำนวณราคาและตรวจสอบตัวเลือกเสริมฝั่งเซิร์ฟเวอร์ทั้งหมด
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

    v_unit_price := v_addon.price + v_mod_delta_sum;
    v_subtotal := v_subtotal + (v_unit_price * v_qty);

    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'line_no', v_line_no,
      'item_id', v_addon.id::text,
      'name', v_addon.name,
      'qty', v_qty,
      'price', v_unit_price,
      'cost', v_addon.cost,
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

  -- รวมจำนวนต่อ addon_id ก่อนตัดสต็อก (รองรับเมนูเดียวกันหลายบรรทัดต่าง modifier / note)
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

  insert into public.bill_lines (shop_id, bill_id, line_no, type, item_id, name, qty, price, cost, modifiers, note)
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
    e -> 'modifiers',
    coalesce(e ->> 'note', '')
  from jsonb_array_elements(v_lines) e;

  return private.bill_json(p_bill_id);
end;
$$;

revoke all on function public.sell_counter_bill(text, uuid, jsonb, uuid, bigint, bigint, timestamptz, bigint, uuid, bigint, text, boolean) from public, anon;
grant execute on function public.sell_counter_bill(text, uuid, jsonb, uuid, bigint, bigint, timestamptz, bigint, uuid, bigint, text, boolean) to authenticated;
