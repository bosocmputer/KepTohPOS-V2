-- Multi-Mode POS: โหมดธุรกิจ (buffet_classic, buffet_qr, drink_stall, general_pos)
-- เทมเพลตข้อมูลตัวอย่าง, ตัวเลือกเสริม (modifier_groups), ขายหน้าร้าน (sell_counter_bill), เลขคิวรายวัน และส่วนลดท้ายบิล
-- เงินทุกคอลัมน์เป็นสตางค์ (bigint)

-- 1. Schema additions (lock-safe defaults)

alter table public.shops
  add column business_type text not null default 'buffet_classic'
    check (business_type in ('buffet_classic', 'buffet_qr', 'drink_stall', 'general_pos')),
  add column general_pos_use_tables boolean not null default false,
  add column setup_guide_dismissed boolean not null default false;

-- อนุญาตแก้เฉพาะ setup_guide_dismissed โดยตรง; business_type และ general_pos_use_tables ต้องผ่าน update_shop_business_type เท่านั้น
grant update (setup_guide_dismissed) on public.shops to authenticated;

alter table public.addons
  add column is_sample boolean not null default false,
  add column modifier_groups jsonb not null default '[]'::jsonb
    check (jsonb_typeof(modifier_groups) = 'array');

-- addons ใช้ column-level select grant (ซ่อนคอลัมน์ cost) จึงเปิดสิทธิ์ select ให้คอลัมน์ใหม่เพิ่ม
grant select (is_sample, modifier_groups) on public.addons to authenticated;

alter table public.packages
  add column is_sample boolean not null default false;

alter table public.dining_tables
  add column is_sample boolean not null default false;

alter table public.bills
  add column queue_no integer check (queue_no is null or queue_no > 0),
  add column discount bigint not null default 0 check (discount >= 0);

create index bills_shop_date_queue_idx
  on public.bills (shop_id, business_date, queue_no)
  where queue_no is not null;

alter table public.bill_lines
  add column modifiers jsonb not null default '[]'::jsonb
    check (jsonb_typeof(modifiers) = 'array');

-- bill_lines ใช้ column-level select grant (ซ่อนคอลัมน์ cost) จึงเปิดสิทธิ์ select ให้ modifiers
grant select (modifiers) on public.bill_lines to authenticated;

-- 2. Template seeding (internal helper + public RPC)

create function private.seed_business_template_internal(
  p_shop_id uuid,
  p_business_type text
) returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_addons integer := 0;
  v_packages integer := 0;
  v_tables integer := 0;
  v_drink_modifiers jsonb := '[
    {
      "id": "sweetness",
      "name": "ระดับความหวาน",
      "required": true,
      "multi": false,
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
    insert into public.dining_tables (shop_id, name, seats, zone, is_sample)
    select p_shop_id, 'T' || lpad(n::text, 2, '0'), 4, 'โซนหลัก', true
    from generate_series(1, 8) n;
    get diagnostics v_tables = row_count;

    insert into public.packages (shop_id, name, adult_price, child_price, time_limit_min, is_sample)
    values
      (p_shop_id, 'บุฟเฟต์ 199฿', 19900, 9900, 90, true),
      (p_shop_id, 'บุฟเฟต์พรีเมียม 299฿', 29900, 14900, 120, true);
    get diagnostics v_packages = row_count;

    insert into public.addons (shop_id, name, category, price, cost, stock, is_sample)
    values
      (p_shop_id, 'น้ำแข็ง', 'เครื่องดื่ม', 2000, 500, 50, true),
      (p_shop_id, 'น้ำเปล่า', 'เครื่องดื่ม', 1500, 500, 48, true),
      (p_shop_id, 'น้ำอัดลม', 'เครื่องดื่ม', 2500, 1200, 48, true);
    get diagnostics v_addons = row_count;

  elsif p_business_type = 'drink_stall' then
    insert into public.categories (shop_id, kind, name, sort_order)
    values
      (p_shop_id, 'addon', 'ชา', 1),
      (p_shop_id, 'addon', 'กาแฟ', 2),
      (p_shop_id, 'addon', 'นม/โกโก้', 3),
      (p_shop_id, 'addon', 'โซดา', 4)
    on conflict (shop_id, kind, name) do nothing;

    insert into public.addons (shop_id, name, category, price, cost, stock, is_sample, modifier_groups)
    values
      (p_shop_id, 'ชาไทย', 'ชา', 4500, 1500, 50, true, v_drink_modifiers),
      (p_shop_id, 'ชาเขียว', 'ชา', 4500, 1500, 50, true, v_drink_modifiers),
      (p_shop_id, 'อเมริกาโน่', 'กาแฟ', 5000, 1600, 50, true, v_drink_modifiers),
      (p_shop_id, 'โกโก้', 'นม/โกโก้', 4500, 1600, 50, true, v_drink_modifiers),
      (p_shop_id, 'นมสด', 'นม/โกโก้', 4000, 1400, 50, true, v_drink_modifiers),
      (p_shop_id, 'นมชมพู', 'นม/โกโก้', 4000, 1300, 50, true, v_drink_modifiers),
      (p_shop_id, 'ชามะนาว', 'ชา', 4500, 1400, 50, true, v_drink_modifiers),
      (p_shop_id, 'น้ำแดงโซดา', 'โซดา', 4000, 1200, 50, true, v_drink_modifiers);
    get diagnostics v_addons = row_count;

  elsif p_business_type = 'general_pos' then
    insert into public.categories (shop_id, kind, name, sort_order)
    values
      (p_shop_id, 'addon', 'อาหารจานเดียว', 1),
      (p_shop_id, 'addon', 'เครื่องดื่ม', 2),
      (p_shop_id, 'addon', 'ขนม', 3)
    on conflict (shop_id, kind, name) do nothing;

    insert into public.addons (shop_id, name, category, price, cost, stock, is_sample)
    values
      (p_shop_id, 'ข้าวกะเพราหมูสับ', 'อาหารจานเดียว', 6000, 2500, 30, true),
      (p_shop_id, 'ข้าวผัดหมู', 'อาหารจานเดียว', 6000, 2400, 30, true),
      (p_shop_id, 'ข้าวไข่เจียวหมูสับ', 'อาหารจานเดียว', 5000, 1800, 30, true),
      (p_shop_id, 'น้ำเปล่า', 'เครื่องดื่ม', 1500, 500, 48, true),
      (p_shop_id, 'ชาเย็น', 'เครื่องดื่ม', 3500, 1200, 30, true),
      (p_shop_id, 'กาแฟเย็น', 'เครื่องดื่ม', 4500, 1500, 30, true),
      (p_shop_id, 'ขนมปังปิ้งเนยนม', 'ขนม', 3500, 1200, 25, true),
      (p_shop_id, 'บราวนี่', 'ขนม', 4500, 1800, 20, true);
    get diagnostics v_addons = row_count;
  end if;

  return jsonb_build_object(
    'addons', v_addons,
    'packages', v_packages,
    'tables', v_tables
  );
end;
$$;

revoke all on function private.seed_business_template_internal(uuid, text) from public, anon, authenticated;

create function public.seed_business_template(
  p_shop_id uuid,
  p_business_type text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.can_manage_shop(p_shop_id) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if p_business_type is null or p_business_type not in ('buffet_classic', 'buffet_qr', 'drink_stall', 'general_pos') then
    raise exception 'invalid business type' using errcode = '22023';
  end if;

  return private.seed_business_template_internal(p_shop_id, p_business_type);
end;
$$;

revoke all on function public.seed_business_template(uuid, text) from public, anon;
grant execute on function public.seed_business_template(uuid, text) to authenticated;

-- 3. Update create_organization_with_shop

drop function public.create_organization_with_shop(text, text, text, boolean, text);

create function public.create_organization_with_shop(
  p_org_name text,
  p_shop_name text,
  p_tax_id text default null,
  p_vat_registered boolean default false,
  p_branch_code text default '00000',
  p_business_type text default 'buffet_classic',
  p_seed_template boolean default false
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_org_id uuid;
  v_shop_id uuid;
begin
  if v_uid is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'a full user account is required' using errcode = '42501';
  end if;
  if p_business_type is null or p_business_type not in ('buffet_classic', 'buffet_qr', 'drink_stall', 'general_pos') then
    raise exception 'invalid business type' using errcode = '22023';
  end if;

  insert into public.organizations (name, tax_id, vat_registered)
  values (p_org_name, p_tax_id, p_vat_registered)
  returning id into v_org_id;

  insert into public.shops (org_id, name, branch_code, business_type)
  values (v_org_id, p_shop_name, p_branch_code, p_business_type)
  returning id into v_shop_id;

  insert into public.memberships (user_id, org_id, role)
  values (v_uid, v_org_id, 'owner');

  insert into public.categories (shop_id, kind, name, sort_order)
  select v_shop_id, replace(t.kind, '_category', ''), t.name, t.sort_order
  from public.ref_shop_templates t
  where t.kind in ('ingredient_category', 'addon_category');

  insert into public.expense_types (shop_id, name)
  select v_shop_id, t.name from public.ref_shop_templates t
  where t.kind = 'expense_type' order by t.sort_order;

  insert into public.fixed_costs (shop_id, name, amount, active)
  select v_shop_id, t.name, 0, t.active from public.ref_shop_templates t
  where t.kind = 'fixed_cost' order by t.sort_order;

  insert into public.void_reasons (shop_id, name, sort_order)
  select v_shop_id, t.name, t.sort_order from public.ref_shop_templates t
  where t.kind = 'void_reason';

  insert into public.payment_methods (shop_id, name, type, active)
  select v_shop_id, t.name, t.payment_type, t.active from public.ref_shop_templates t
  where t.kind = 'payment_method' order by t.sort_order;

  if coalesce(p_seed_template, false) then
    perform private.seed_business_template_internal(v_shop_id, p_business_type);
  end if;

  return v_shop_id;
end;
$$;

revoke all on function public.create_organization_with_shop(text, text, text, boolean, text, text, boolean) from public, anon;
grant execute on function public.create_organization_with_shop(text, text, text, boolean, text, text, boolean) to authenticated;

-- 4. clear_sample_data

create function public.clear_sample_data(
  p_shop_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_del_addons integer := 0;
  v_del_packages integer := 0;
  v_del_tables integer := 0;
begin
  if not private.can_manage_shop(p_shop_id) then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  -- ห้ามลบข้อมูลตัวอย่างหากมีโต๊ะเปิดอยู่และใช้โต๊ะหรือแพ็กเกจตัวอย่าง (ทั้งตรงและผ่าน alias)
  if exists (
    select 1
    from public.table_sessions ts
    left join public.dining_tables t on t.shop_id = ts.shop_id and t.id = ts.table_id
    left join public.packages p on p.shop_id = ts.shop_id and p.id = ts.package_id
    where ts.shop_id = p_shop_id
      and ts.closed_at is null
      and (coalesce(t.is_sample, false) or coalesce(p.is_sample, false))
  ) or exists (
    select 1
    from public.table_session_aliases a
    join public.table_sessions ts on ts.shop_id = a.shop_id and ts.id = a.session_id
    left join public.dining_tables t on t.shop_id = ts.shop_id and t.id = ts.table_id
    left join public.packages p on p.shop_id = ts.shop_id and p.id = ts.package_id
    where a.shop_id = p_shop_id
      and ts.closed_at is null
      and (coalesce(t.is_sample, false) or coalesce(p.is_sample, false))
  ) then
    raise exception 'cannot clear sample data while sample table or package is in use' using errcode = '22023';
  end if;

  delete from public.addons a
  where a.shop_id = p_shop_id and a.is_sample = true;
  get diagnostics v_del_addons = row_count;

  delete from public.packages p
  where p.shop_id = p_shop_id and p.is_sample = true;
  get diagnostics v_del_packages = row_count;

  -- โต๊ะที่เคยถูกอ้างใน table_sessions (ปิดแล้ว) มี FK restrict จึงปลดธง is_sample แทนการลบ
  delete from public.dining_tables t
  where t.shop_id = p_shop_id
    and t.is_sample = true
    and not exists (
      select 1 from public.table_sessions ts
      where ts.shop_id = p_shop_id and ts.table_id = t.id
    );
  get diagnostics v_del_tables = row_count;

  update public.dining_tables t
  set is_sample = false
  where t.shop_id = p_shop_id and t.is_sample = true;

  return jsonb_build_object(
    'addons', v_del_addons,
    'packages', v_del_packages,
    'tables', v_del_tables
  );
end;
$$;

revoke all on function public.clear_sample_data(uuid) from public, anon;
grant execute on function public.clear_sample_data(uuid) to authenticated;

-- 5. update_shop_business_type

create function public.update_shop_business_type(
  p_shop_id uuid,
  p_business_type text,
  p_general_pos_use_tables boolean default false
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_use_tables boolean := coalesce(p_general_pos_use_tables, false);
begin
  if not private.can_manage_shop(p_shop_id) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if p_business_type is null or p_business_type not in ('buffet_classic', 'buffet_qr', 'drink_stall', 'general_pos') then
    raise exception 'invalid business type' using errcode = '22023';
  end if;

  perform 1 from public.shops s where s.id = p_shop_id for update;
  if not found then
    raise exception 'unknown shop' using errcode = '22023';
  end if;

  if exists (
    select 1 from public.shifts sh
    where sh.shop_id = p_shop_id and sh.closed_at is null
  ) then
    raise exception 'cannot change business type while shift is open' using errcode = '22023';
  end if;

  if exists (
    select 1 from public.table_sessions ts
    where ts.shop_id = p_shop_id and ts.closed_at is null
  ) then
    raise exception 'cannot change business type while table session is open' using errcode = '22023';
  end if;

  update public.shops s
  set business_type = p_business_type,
      general_pos_use_tables = v_use_tables
  where s.id = p_shop_id;

  return jsonb_build_object(
    'business_type', p_business_type,
    'general_pos_use_tables', v_use_tables
  );
end;
$$;

revoke all on function public.update_shop_business_type(uuid, text, boolean) from public, anon;
grant execute on function public.update_shop_business_type(uuid, text, boolean) to authenticated;

-- 6. sell_counter_bill

create function public.sell_counter_bill(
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
      'modifiers', v_mod_snapshot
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

  -- รวมจำนวนต่อ addon_id ก่อนตัดสต็อก (รองรับเมนูเดียวกันหลายบรรทัดต่าง modifier)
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

  insert into public.bill_lines (shop_id, bill_id, line_no, type, item_id, name, qty, price, cost, modifiers)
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
    e -> 'modifiers'
  from jsonb_array_elements(v_lines) e;

  return private.bill_json(p_bill_id);
end;
$$;

revoke all on function public.sell_counter_bill(text, uuid, jsonb, uuid, bigint, bigint, timestamptz, bigint, uuid, bigint, text, boolean) from public, anon;
grant execute on function public.sell_counter_bill(text, uuid, jsonb, uuid, bigint, bigint, timestamptz, bigint, uuid, bigint, text, boolean) to authenticated;
