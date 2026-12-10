-- รองรับโหมดผังโต๊ะสำหรับร้านอาหารทั่วไป (general_pos ที่เปิด general_pos_use_tables = true)
-- โดยไม่ผูกแพ็กเกจบุฟเฟต์ (table_sessions.package_id สามารถเป็น NULL ได้)

-- 1. อนุญาตให้ table_sessions.package_id เป็น NULL (composite FK แบบ MATCH SIMPLE ยังตรวจค่าที่ไม่ใช่ NULL)
alter table public.table_sessions
  alter column package_id drop not null;

-- 2. private.open_or_get_session:
--    - ถ้า p_package_id IS NULL ยอมรับเฉพาะร้าน general_pos ที่เปิด general_pos_use_tables = true
--    - ถ้า p_package_id IS NOT NULL ต้องพบแพ็กเกจในร้านเหมือนเดิม
create or replace function private.open_or_get_session(
  p_shop_id uuid,
  p_session_id uuid,
  p_table_id uuid,
  p_package_id uuid,
  p_timing text,
  p_notes text,
  p_at timestamptz
) returns public.table_sessions
language plpgsql
set search_path = ''
as $$
declare
  v_session public.table_sessions;
  v_try integer;
begin
  for v_try in 1..2 loop
    -- id ที่เป็น alias ชี้ไปยังรอบที่รวมไว้แล้ว
    select * into v_session from public.table_sessions ts
    where ts.shop_id = p_shop_id
      and ts.id = coalesce(
        (select a.session_id from public.table_session_aliases a where a.alias_id = p_session_id and a.shop_id = p_shop_id),
        p_session_id)
    for update;

    if v_session.id is not null then
      if v_session.closed_at is not null then
        raise exception 'table session is closed' using errcode = '22023';
      end if;
      return v_session;
    end if;

    if p_package_id is null then
      if not exists (
        select 1 from public.shops s
        where s.id = p_shop_id
          and s.business_type = 'general_pos'
          and s.general_pos_use_tables
      ) then
        raise exception 'unknown package' using errcode = '22023';
      end if;
    elsif not exists (
      select 1 from public.packages p where p.id = p_package_id and p.shop_id = p_shop_id
    ) then
      raise exception 'unknown package' using errcode = '22023';
    end if;

    -- โต๊ะนี้มีรอบเปิดอยู่แล้ว: รวมเข้ารอบนั้น เก็บแพ็กเกจ/เวลาเดิมไว้
    select * into v_session from public.table_sessions ts
    where ts.shop_id = p_shop_id and ts.table_id = p_table_id and ts.closed_at is null
    for update;

    if v_session.id is not null then
      insert into public.table_session_aliases (alias_id, session_id, shop_id)
      values (p_session_id, v_session.id, p_shop_id)
      on conflict (alias_id) do nothing;
      return v_session;
    end if;

    begin
      insert into public.table_sessions (id, shop_id, table_id, package_id, opened_at, timing, notes)
      values (p_session_id, p_shop_id, p_table_id, p_package_id, p_at, p_timing, coalesce(p_notes, ''))
      returning * into v_session;
      return v_session;
    exception when unique_violation then
      -- อีกเครื่องเปิดโต๊ะพร้อมกัน: วนค้นหาใหม่อีกครั้งเดียว
      if v_try = 2 then
        raise;
      end if;
    end;
  end loop;
end;
$$;

revoke all on function private.open_or_get_session(uuid, uuid, uuid, uuid, text, text, timestamptz) from public, anon, authenticated;

-- 3. public.send_round: ห้ามส่งจำนวนหัว (> 0) เมื่อรอบโต๊ะไม่มีแพ็กเกจ (package_id is null)
create or replace function public.send_round(
  p_token text,
  p_round_id uuid,
  p_session_id uuid,
  p_table_id uuid,
  p_package_id uuid,
  p_timing text,
  p_heads_a integer,
  p_heads_c integer,
  p_heads_f integer,
  p_addons jsonb,
  p_at timestamptz,
  p_notes text default ''
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me record;
  v_session public.table_sessions;
begin
  v_me := private.require_staff_session(p_token);

  if exists (select 1 from public.table_rounds r where r.id = p_round_id and r.shop_id = v_me.shop_id) then
    return;
  end if;
  if least(p_heads_a, p_heads_c, p_heads_f) < 0 then
    raise exception 'invalid head count' using errcode = '22023';
  end if;
  perform private.validate_addons(v_me.shop_id, p_addons);

  v_session := private.open_or_get_session(
    v_me.shop_id, p_session_id, p_table_id, p_package_id, p_timing, p_notes, p_at
  );
  if v_session.package_id is null and (p_heads_a + p_heads_c + p_heads_f) > 0 then
    raise exception 'invalid head count' using errcode = '22023';
  end if;

  insert into public.table_rounds (id, shop_id, session_id, at, staff_id, heads_a, heads_c, heads_f, addons)
  values (p_round_id, v_me.shop_id, v_session.id, p_at, v_me.staff_id, p_heads_a, p_heads_c, p_heads_f, p_addons);
  perform private.take_stock(v_me.shop_id, p_addons, 1);
end;
$$;

-- 4. public.settle_bill: รองรับ session ที่ package_id เป็น NULL (คงความถูกต้องของ calc_addon_recipe_cost และ qr_orders ทั้งหมด)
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
  v_pkg := null;
  if v_session.package_id is not null then
    select * into v_pkg from public.packages p where p.id = v_session.package_id and p.shop_id = v_me.shop_id;
  end if;

  if v_session.timing = 'after' then
    if p_heads_a + p_heads_c + p_heads_f > 0 or p_addons <> '{}' then
      if v_session.package_id is null and (p_heads_a + p_heads_c + p_heads_f) > 0 then
        raise exception 'invalid head count' using errcode = '22023';
      end if;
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
    if v_session.package_id is null and (v_a + v_c + v_f) > 0 then
      raise exception 'invalid head count' using errcode = '22023';
    end if;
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

  if v_session.package_id is null and (v_a + v_c + v_f) > 0 then
    raise exception 'invalid head count' using errcode = '22023';
  end if;

  select coalesce(v_a * v_pkg.adult_price, 0)
         + coalesce(v_c * v_pkg.child_price, 0)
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

  if v_shop.use_timer and coalesce(v_pkg.time_limit_min, 0) > 0 then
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
    where v_session.package_id is not null and v_a > 0
    union all
    select 2, 'buffet', null, v_pkg.name || ' · เด็ก', v_c, v_pkg.child_price, null, 'buffet'
    where v_session.package_id is not null and v_c > 0
    union all
    select 3, 'buffet', null, 'เด็กเล็ก (ทานฟรี)', v_f, 0, null, 'buffet'
    where v_session.package_id is not null and v_f > 0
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

-- 5. private.seed_business_template_internal: เพิ่มการสร้างโต๊ะ T01-T08 สำหรับ general_pos ที่เปิด general_pos_use_tables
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
    if v_include_tables and exists (
      select 1 from public.shops s
      where s.id = p_shop_id and s.general_pos_use_tables
    ) then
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
