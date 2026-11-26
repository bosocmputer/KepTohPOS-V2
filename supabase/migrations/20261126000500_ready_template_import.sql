-- Ready-to-sell template import:
-- 1. Upgrade private.seed_business_template_internal & public.seed_business_template
--    with p_as_sample (default false) and selective section flags.
-- 2. When p_as_sample = false, insert with is_sample = false and addons.cost = 0
--    so P&L net-profit reports are not skewed by hypothetical costs.
-- 3. Keep template images, modifier_groups, price_extra, and lower(trim(name)) dedup.
-- 4. Update create_organization_with_shop to seed with p_as_sample => false.

drop function if exists private.seed_business_template_internal(uuid, text);
drop function if exists public.seed_business_template(uuid, text);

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
      insert into public.addons (shop_id, name, category, price, cost, stock, is_sample, image_url)
      select
        p_shop_id,
        v.name,
        v.category,
        v.price,
        case when v_as_sample then v.cost else 0 end,
        v.stock,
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
        (p_shop_id, 'addon', 'โซดา', 4)
      on conflict (shop_id, kind, name) do nothing;

      insert into public.addons (shop_id, name, category, price, cost, stock, is_sample, modifier_groups, image_url)
      select
        p_shop_id,
        v.name,
        v.category,
        v.price,
        case when v_as_sample then v.cost else 0 end,
        v.stock,
        v_as_sample,
        v_drink_modifiers,
        v.image_url
      from (
        values
          ('ชาไทย', 'ชา', 4500, 1500, 50, '/images/templates/thai-tea.webp'),
          ('ชาเขียว', 'ชา', 4500, 1500, 50, '/images/templates/green-tea.webp'),
          ('อเมริกาโน่', 'กาแฟ', 5000, 1600, 50, '/images/templates/americano.webp'),
          ('โกโก้', 'นม/โกโก้', 4500, 1600, 50, '/images/templates/cocoa.webp'),
          ('นมสด', 'นม/โกโก้', 4000, 1400, 50, '/images/templates/fresh-milk.webp'),
          ('นมชมพู', 'นม/โกโก้', 4000, 1300, 50, '/images/templates/pink-milk.webp'),
          ('ชามะนาว', 'ชา', 4500, 1400, 50, '/images/templates/lemon-tea.webp'),
          ('น้ำแดงโซดา', 'โซดา', 4000, 1200, 50, '/images/templates/red-soda.webp')
      ) as v(name, category, price, cost, stock, image_url)
      where not exists (
        select 1 from public.addons existing
        where existing.shop_id = p_shop_id
          and lower(trim(existing.name)) = lower(trim(v.name))
      );
      get diagnostics v_addons = row_count;
      v_skipped := v_skipped + (8 - v_addons);
    end if;

  elsif p_business_type = 'general_pos' then
    if v_include_addons then
      insert into public.categories (shop_id, kind, name, sort_order)
      values
        (p_shop_id, 'addon', 'อาหารจานเดียว', 1),
        (p_shop_id, 'addon', 'เครื่องดื่ม', 2),
        (p_shop_id, 'addon', 'ขนม', 3)
      on conflict (shop_id, kind, name) do nothing;

      insert into public.addons (shop_id, name, category, price, cost, stock, is_sample, image_url)
      select
        p_shop_id,
        v.name,
        v.category,
        v.price,
        case when v_as_sample then v.cost else 0 end,
        v.stock,
        v_as_sample,
        v.image_url
      from (
        values
          ('ข้าวกะเพราหมูสับ', 'อาหารจานเดียว', 6000, 2500, 30, '/images/templates/kaprao-pork.webp'),
          ('ข้าวผัดหมู', 'อาหารจานเดียว', 6000, 2400, 30, '/images/templates/fried-rice-pork.webp'),
          ('ข้าวไข่เจียวหมูสับ', 'อาหารจานเดียว', 5000, 1800, 30, '/images/templates/omelette-rice.webp'),
          ('น้ำเปล่า', 'เครื่องดื่ม', 1500, 500, 48, '/images/templates/drinking-water.webp'),
          ('ชาเย็น', 'เครื่องดื่ม', 3500, 1200, 30, '/images/templates/thai-tea.webp'),
          ('กาแฟเย็น', 'เครื่องดื่ม', 4500, 1500, 30, '/images/templates/iced-coffee.webp'),
          ('ขนมปังปิ้งเนยนม', 'ขนม', 3500, 1200, 25, '/images/templates/butter-milk-toast.webp'),
          ('บราวนี่', 'ขนม', 4500, 1800, 20, '/images/templates/brownie.webp')
      ) as v(name, category, price, cost, stock, image_url)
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

create or replace function public.seed_business_template(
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
begin
  if not private.can_manage_shop(p_shop_id) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if p_business_type is null or p_business_type not in ('buffet_classic', 'buffet_qr', 'drink_stall', 'general_pos') then
    raise exception 'invalid business type' using errcode = '22023';
  end if;

  return private.seed_business_template_internal(
    p_shop_id,
    p_business_type,
    p_as_sample,
    p_include_tables,
    p_include_packages,
    p_include_addons,
    p_include_qr_menu
  );
end;
$$;

revoke all on function public.seed_business_template(uuid, text, boolean, boolean, boolean, boolean, boolean) from public, anon;
grant execute on function public.seed_business_template(uuid, text, boolean, boolean, boolean, boolean, boolean) to authenticated;

create or replace function public.create_organization_with_shop(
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
    perform private.seed_business_template_internal(
      v_shop_id,
      p_business_type,
      p_as_sample => false
    );
  end if;

  return v_shop_id;
end;
$$;

revoke all on function public.create_organization_with_shop(text, text, text, boolean, text, text, boolean) from public, anon;
grant execute on function public.create_organization_with_shop(text, text, text, boolean, text, text, boolean) to authenticated;
