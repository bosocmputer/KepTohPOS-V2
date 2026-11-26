-- Menu images, barcode support, Storage bucket menu-images, and QR price_extra billing fix.

-- 1. Columns, partial indexes, and column-level grants
alter table public.addons
  add column image_url text not null default '',
  add column barcode text not null default '';

create index addons_shop_barcode_idx
  on public.addons (shop_id, barcode)
  where barcode <> '';

-- เปิด select เฉพาะคอลัมน์ใหม่ (ยังคงซ่อน cost สำหรับ authenticated เหมือนเดิม)
grant select (image_url, barcode) on public.addons to authenticated;

alter table public.qr_menu_items
  add column image_url text not null default '';

alter table public.qr_orders
  add column settled_bill_id uuid null,
  add constraint qr_orders_settled_bill_fkey
    foreign key (shop_id, settled_bill_id)
    references public.bills (shop_id, id) on delete restrict;

create index qr_orders_unsettled_session_idx
  on public.qr_orders (shop_id, session_id)
  where settled_bill_id is null and status <> 'cancelled';

-- 2. อัปเดต get_qr_session_state ให้คืน image_url ในทุก menu_items
create or replace function public.get_qr_session_state(
  p_token text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tok public.table_qr_tokens%rowtype;
  v_session public.table_sessions%rowtype;
  v_pkg public.packages%rowtype;
  v_shop_name text;
  v_table_name text;
  v_eat_until timestamptz;
  v_last_order_at timestamptz;
  v_last_order_closed boolean := false;
  v_menu_items jsonb;
  v_cart_items jsonb;
  v_orders jsonb;
  v_open_requests jsonb;
begin
  if p_token is null or trim(p_token) = '' then
    return jsonb_build_object('valid', false, 'reason', 'not_found');
  end if;

  select * into v_tok
  from public.table_qr_tokens
  where token = p_token;
  if not found then
    return jsonb_build_object('valid', false, 'reason', 'not_found');
  end if;

  select * into v_session
  from public.table_sessions
  where shop_id = v_tok.shop_id and id = v_tok.session_id;
  if not found then
    return jsonb_build_object('valid', false, 'reason', 'not_found');
  end if;

  if v_session.closed_at is not null then
    return jsonb_build_object('valid', false, 'reason', 'closed');
  end if;

  if v_tok.revoked_at is not null then
    return jsonb_build_object('valid', false, 'reason', 'expired');
  end if;

  select * into v_pkg
  from public.packages
  where shop_id = v_tok.shop_id and id = v_session.package_id;

  select s.name into v_shop_name
  from public.shops s
  where s.id = v_tok.shop_id;

  select dt.name into v_table_name
  from public.dining_tables dt
  where dt.shop_id = v_tok.shop_id and dt.id = v_session.table_id;

  if coalesce(v_pkg.time_limit_min, 0) > 0 then
    v_eat_until := v_session.opened_at + make_interval(mins => v_pkg.time_limit_min);
    v_last_order_at := v_eat_until - make_interval(mins => v_tok.last_order_cutoff_min);
    v_last_order_closed := (now() >= v_last_order_at);
  else
    v_eat_until := null;
    v_last_order_at := null;
    v_last_order_closed := false;
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', m.id,
      'category', m.category,
      'name', m.name,
      'description', m.description,
      'price_extra', m.price_extra,
      'max_per_round', m.max_per_round,
      'available', m.available,
      'sort_order', m.sort_order,
      'image_url', m.image_url
    ) order by m.sort_order, m.name
  ), '[]'::jsonb)
  into v_menu_items
  from public.qr_menu_items m
  where m.shop_id = v_tok.shop_id
    and m.available = true
    and (cardinality(m.package_ids) = 0 or v_session.package_id = any(m.package_ids));

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'menu_item_id', c.menu_item_id,
      'name', m.name,
      'category', m.category,
      'price_extra', m.price_extra,
      'image_url', m.image_url,
      'qty', c.qty,
      'updated_by', c.updated_by,
      'updated_at', c.updated_at
    ) order by m.sort_order, m.name
  ), '[]'::jsonb)
  into v_cart_items
  from public.qr_cart_items c
  join public.qr_menu_items m on m.shop_id = c.shop_id and m.id = c.menu_item_id
  where c.session_id = v_tok.session_id;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', o.id,
      'order_no', o.order_no,
      'status', o.status,
      'submitted_by', o.submitted_by,
      'note', o.note,
      'created_at', o.created_at,
      'updated_at', o.updated_at,
      'items', coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'id', oi.id,
            'menu_item_id', oi.menu_item_id,
            'item_name', oi.item_name,
            'category', oi.category,
            'qty', oi.qty,
            'price_extra', oi.price_extra
          ) order by oi.id
        )
        from public.qr_order_items oi
        where oi.shop_id = o.shop_id and oi.order_id = o.id
      ), '[]'::jsonb)
    ) order by o.order_no asc
  ), '[]'::jsonb)
  into v_orders
  from public.qr_orders o
  where o.shop_id = v_tok.shop_id and o.session_id = v_tok.session_id;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', r.id,
      'kind', r.kind,
      'status', r.status,
      'created_at', r.created_at
    ) order by r.created_at asc
  ), '[]'::jsonb)
  into v_open_requests
  from public.qr_service_requests r
  where r.shop_id = v_tok.shop_id
    and r.session_id = v_tok.session_id
    and r.status = 'open';

  return jsonb_build_object(
    'valid', true,
    'reason', null,
    'server_now', now(),
    'shop_id', v_tok.shop_id,
    'shop_name', coalesce(v_shop_name, ''),
    'session_id', v_tok.session_id,
    'table_name', coalesce(v_table_name, ''),
    'package_id', v_session.package_id,
    'package_name', coalesce(v_pkg.name, ''),
    'opened_at', v_session.opened_at,
    'time_limit_min', coalesce(v_pkg.time_limit_min, 0),
    'eat_until', v_eat_until,
    'last_order_cutoff_min', v_tok.last_order_cutoff_min,
    'last_order_at', v_last_order_at,
    'last_order_closed', v_last_order_closed,
    'menu_items', v_menu_items,
    'cart_items', v_cart_items,
    'orders', v_orders,
    'open_service_requests', v_open_requests
  );
end;
$$;

revoke all on function public.get_qr_session_state(text) from public;
grant execute on function public.get_qr_session_state(text) to anon, authenticated;

-- 3. ผูกรูป Template ทั้ง 29 ไฟล์ใน private.seed_business_template_internal
create or replace function private.seed_business_template_internal(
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
  v_qr_menu_items integer := 0;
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

    insert into public.addons (shop_id, name, category, price, cost, stock, is_sample, image_url)
    values
      (p_shop_id, 'น้ำแข็ง', 'เครื่องดื่ม', 2000, 500, 50, true, '/images/templates/ice-bucket.webp'),
      (p_shop_id, 'น้ำเปล่า', 'เครื่องดื่ม', 1500, 500, 48, true, '/images/templates/drinking-water.webp'),
      (p_shop_id, 'น้ำอัดลม', 'เครื่องดื่ม', 2500, 1200, 48, true, '/images/templates/soft-drink.webp');
    get diagnostics v_addons = row_count;

    if p_business_type = 'buffet_qr' then
      insert into public.qr_menu_items (
        shop_id, category, name, description, price_extra, package_ids, max_per_round, available, is_sample, sort_order, image_url
      ) values
        (p_shop_id, 'เนื้อหมู', 'สามชั้นสไลด์', '', 0, '{}', 5, true, true, 1, '/images/templates/pork-belly-slice.webp'),
        (p_shop_id, 'เนื้อหมู', 'สันคอหมูสไลด์', '', 0, '{}', 5, true, true, 2, '/images/templates/pork-neck-slice.webp'),
        (p_shop_id, 'เนื้อหมู', 'เบคอนรมควัน', '', 0, '{}', 5, true, true, 3, '/images/templates/smoked-bacon.webp'),
        (p_shop_id, 'เนื้อวัว', 'เนื้อริบอายสไลด์', '', 0, '{}', 5, true, true, 4, '/images/templates/ribeye-beef-slice.webp'),
        (p_shop_id, 'ซีฟู้ด', 'กุ้งสด', '', 0, '{}', 5, true, true, 5, '/images/templates/fresh-shrimp.webp'),
        (p_shop_id, 'ซีฟู้ด', 'ปลาหมึกสด', '', 0, '{}', 5, true, true, 6, '/images/templates/fresh-squid.webp'),
        (p_shop_id, 'ลูกชิ้น', 'ลูกชิ้นรวมมิตร', '', 0, '{}', 5, true, true, 7, '/images/templates/mixed-meatballs.webp'),
        (p_shop_id, 'ลูกชิ้น', 'เต้าหู้ชีส', '', 0, '{}', 5, true, true, 8, '/images/templates/cheese-tofu.webp'),
        (p_shop_id, 'ผักและเส้น', 'ผักรวม', '', 0, '{}', 5, true, true, 9, '/images/templates/mixed-veggies.webp'),
        (p_shop_id, 'ผักและเส้น', 'วุ้นเส้น', '', 0, '{}', 5, true, true, 10, '/images/templates/glass-noodles.webp'),
        (p_shop_id, 'ผักและเส้น', 'เห็ดเข็มทอง', '', 0, '{}', 5, true, true, 11, '/images/templates/enoki-mushroom.webp'),
        (p_shop_id, 'น้ำจิ้ม', 'น้ำจิ้มสุกี้/ซีฟู้ด', '', 0, '{}', 5, true, true, 12, '/images/templates/suki-seafood-sauce.webp');
      get diagnostics v_qr_menu_items = row_count;
    end if;

  elsif p_business_type = 'drink_stall' then
    insert into public.categories (shop_id, kind, name, sort_order)
    values
      (p_shop_id, 'addon', 'ชา', 1),
      (p_shop_id, 'addon', 'กาแฟ', 2),
      (p_shop_id, 'addon', 'นม/โกโก้', 3),
      (p_shop_id, 'addon', 'โซดา', 4)
    on conflict (shop_id, kind, name) do nothing;

    insert into public.addons (shop_id, name, category, price, cost, stock, is_sample, modifier_groups, image_url)
    values
      (p_shop_id, 'ชาไทย', 'ชา', 4500, 1500, 50, true, v_drink_modifiers, '/images/templates/thai-tea.webp'),
      (p_shop_id, 'ชาเขียว', 'ชา', 4500, 1500, 50, true, v_drink_modifiers, '/images/templates/green-tea.webp'),
      (p_shop_id, 'อเมริกาโน่', 'กาแฟ', 5000, 1600, 50, true, v_drink_modifiers, '/images/templates/americano.webp'),
      (p_shop_id, 'โกโก้', 'นม/โกโก้', 4500, 1600, 50, true, v_drink_modifiers, '/images/templates/cocoa.webp'),
      (p_shop_id, 'นมสด', 'นม/โกโก้', 4000, 1400, 50, true, v_drink_modifiers, '/images/templates/fresh-milk.webp'),
      (p_shop_id, 'นมชมพู', 'นม/โกโก้', 4000, 1300, 50, true, v_drink_modifiers, '/images/templates/pink-milk.webp'),
      (p_shop_id, 'ชามะนาว', 'ชา', 4500, 1400, 50, true, v_drink_modifiers, '/images/templates/lemon-tea.webp'),
      (p_shop_id, 'น้ำแดงโซดา', 'โซดา', 4000, 1200, 50, true, v_drink_modifiers, '/images/templates/red-soda.webp');
    get diagnostics v_addons = row_count;

  elsif p_business_type = 'general_pos' then
    insert into public.categories (shop_id, kind, name, sort_order)
    values
      (p_shop_id, 'addon', 'อาหารจานเดียว', 1),
      (p_shop_id, 'addon', 'เครื่องดื่ม', 2),
      (p_shop_id, 'addon', 'ขนม', 3)
    on conflict (shop_id, kind, name) do nothing;

    insert into public.addons (shop_id, name, category, price, cost, stock, is_sample, image_url)
    values
      (p_shop_id, 'ข้าวกะเพราหมูสับ', 'อาหารจานเดียว', 6000, 2500, 30, true, '/images/templates/kaprao-pork.webp'),
      (p_shop_id, 'ข้าวผัดหมู', 'อาหารจานเดียว', 6000, 2400, 30, true, '/images/templates/fried-rice-pork.webp'),
      (p_shop_id, 'ข้าวไข่เจียวหมูสับ', 'อาหารจานเดียว', 5000, 1800, 30, true, '/images/templates/omelette-rice.webp'),
      (p_shop_id, 'น้ำเปล่า', 'เครื่องดื่ม', 1500, 500, 48, true, '/images/templates/drinking-water.webp'),
      (p_shop_id, 'ชาเย็น', 'เครื่องดื่ม', 3500, 1200, 30, true, '/images/templates/thai-tea.webp'),
      (p_shop_id, 'กาแฟเย็น', 'เครื่องดื่ม', 4500, 1500, 30, true, '/images/templates/iced-coffee.webp'),
      (p_shop_id, 'ขนมปังปิ้งเนยนม', 'ขนม', 3500, 1200, 25, true, '/images/templates/butter-milk-toast.webp'),
      (p_shop_id, 'บราวนี่', 'ขนม', 4500, 1800, 20, true, '/images/templates/brownie.webp');
    get diagnostics v_addons = row_count;
  end if;

  return jsonb_build_object(
    'addons', v_addons,
    'packages', v_packages,
    'tables', v_tables,
    'qr_menu_items', v_qr_menu_items
  );
end;
$$;

revoke all on function private.seed_business_template_internal(uuid, text) from public, anon, authenticated;

-- Backfill แถว is_sample = true เดิมที่ยังไม่มี image_url
update public.addons
set image_url = case name
  when 'ชาไทย' then '/images/templates/thai-tea.webp'
  when 'ชาเขียว' then '/images/templates/green-tea.webp'
  when 'อเมริกาโน่' then '/images/templates/americano.webp'
  when 'โกโก้' then '/images/templates/cocoa.webp'
  when 'นมสด' then '/images/templates/fresh-milk.webp'
  when 'นมชมพู' then '/images/templates/pink-milk.webp'
  when 'ชามะนาว' then '/images/templates/lemon-tea.webp'
  when 'น้ำแดงโซดา' then '/images/templates/red-soda.webp'
  when 'ข้าวกะเพราหมูสับ' then '/images/templates/kaprao-pork.webp'
  when 'ข้าวผัดหมู' then '/images/templates/fried-rice-pork.webp'
  when 'ข้าวไข่เจียวหมูสับ' then '/images/templates/omelette-rice.webp'
  when 'น้ำเปล่า' then '/images/templates/drinking-water.webp'
  when 'ชาเย็น' then '/images/templates/thai-tea.webp'
  when 'กาแฟเย็น' then '/images/templates/iced-coffee.webp'
  when 'ขนมปังปิ้งเนยนม' then '/images/templates/butter-milk-toast.webp'
  when 'บราวนี่' then '/images/templates/brownie.webp'
  when 'น้ำแข็ง' then '/images/templates/ice-bucket.webp'
  when 'น้ำอัดลม' then '/images/templates/soft-drink.webp'
  else image_url
end
where is_sample = true
  and image_url = ''
  and name in (
    'ชาไทย', 'ชาเขียว', 'อเมริกาโน่', 'โกโก้', 'นมสด', 'นมชมพู', 'ชามะนาว', 'น้ำแดงโซดา',
    'ข้าวกะเพราหมูสับ', 'ข้าวผัดหมู', 'ข้าวไข่เจียวหมูสับ', 'น้ำเปล่า', 'ชาเย็น', 'กาแฟเย็น',
    'ขนมปังปิ้งเนยนม', 'บราวนี่', 'น้ำแข็ง', 'น้ำอัดลม'
  );

update public.qr_menu_items
set image_url = case name
  when 'สามชั้นสไลด์' then '/images/templates/pork-belly-slice.webp'
  when 'สันคอหมูสไลด์' then '/images/templates/pork-neck-slice.webp'
  when 'เบคอนรมควัน' then '/images/templates/smoked-bacon.webp'
  when 'เนื้อริบอายสไลด์' then '/images/templates/ribeye-beef-slice.webp'
  when 'กุ้งสด' then '/images/templates/fresh-shrimp.webp'
  when 'ปลาหมึกสด' then '/images/templates/fresh-squid.webp'
  when 'ลูกชิ้นรวมมิตร' then '/images/templates/mixed-meatballs.webp'
  when 'เต้าหู้ชีส' then '/images/templates/cheese-tofu.webp'
  when 'ผักรวม' then '/images/templates/mixed-veggies.webp'
  when 'วุ้นเส้น' then '/images/templates/glass-noodles.webp'
  when 'เห็ดเข็มทอง' then '/images/templates/enoki-mushroom.webp'
  when 'น้ำจิ้มสุกี้/ซีฟู้ด' then '/images/templates/suki-seafood-sauce.webp'
  else image_url
end
where is_sample = true
  and image_url = ''
  and name in (
    'สามชั้นสไลด์', 'สันคอหมูสไลด์', 'เบคอนรมควัน', 'เนื้อริบอายสไลด์',
    'กุ้งสด', 'ปลาหมึกสด', 'ลูกชิ้นรวมมิตร', 'เต้าหู้ชีส',
    'ผักรวม', 'วุ้นเส้น', 'เห็ดเข็มทอง', 'น้ำจิ้มสุกี้/ซีฟู้ด'
  );

-- 4. Supabase Storage Bucket: menu-images (public read, 1MB, webp/jpeg/png, shop-scoped write)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'menu-images',
  'menu-images',
  true,
  1048576,
  array['image/webp', 'image/jpeg', 'image/png']
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create policy menu_images_public_read
  on storage.objects
  for select
  to public
  using (bucket_id = 'menu-images');

create policy menu_images_shop_insert
  on storage.objects
  for insert
  to authenticated
  with check (
    case
      when bucket_id = 'menu-images'
        and (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      then (select private.can_manage_shop(((storage.foldername(name))[1])::uuid))
      else false
    end
  );

create policy menu_images_shop_update
  on storage.objects
  for update
  to authenticated
  using (
    case
      when bucket_id = 'menu-images'
        and (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      then (select private.can_manage_shop(((storage.foldername(name))[1])::uuid))
      else false
    end
  )
  with check (
    case
      when bucket_id = 'menu-images'
        and (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      then (select private.can_manage_shop(((storage.foldername(name))[1])::uuid))
      else false
    end
  );

create policy menu_images_shop_delete
  on storage.objects
  for delete
  to authenticated
  using (
    case
      when bucket_id = 'menu-images'
        and (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      then (select private.can_manage_shop(((storage.foldername(name))[1])::uuid))
      else false
    end
  );

-- 5. ปิดช่องโหว่ Audit ข้อ 2: รวมรายการ qr_order_items ที่ price_extra > 0 เข้า settle_bill อัตโนมัติ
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

  -- เหมือน canConfirmPayment: ต้องมีกะเปิดอยู่ ยอดจึงจะเข้าสรุปกะ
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

  -- รวมรายการสั่งผ่าน QR ที่คิดราคาเพิ่ม (price_extra > 0) และยังไม่ถูกคิดเงิน/ไม่ถูกยกเลิก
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

  -- เครื่องออกเลขเองได้ (ขายตอนออฟไลน์): ต้องมากกว่าเลขล่าสุดของเครื่อง ห้ามซ้ำหรือย้อนหลัง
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

  -- ใบกำกับภาษีอย่างย่อ: จด VAT + ร้านใช้ VAT + เครื่องมีรหัส สรรพากร (ประกาศ 46 ข้อ 3, 5) ล็อกค่าตอนออกบิล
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

  insert into public.bill_lines (shop_id, bill_id, line_no, type, item_id, name, qty, price, cost)
  select v_me.shop_id, p_bill_id, row_number() over (order by l.sort_key, l.name, l.price), l.type, l.item_id, l.name, l.qty, l.price, l.cost
  from (
    select 1 as sort_key, 'buffet' as type, null::text as item_id, v_pkg.name || ' · ผู้ใหญ่' as name, v_a as qty, v_pkg.adult_price as price, null::bigint as cost
    where v_a > 0
    union all
    select 2, 'buffet', null, v_pkg.name || ' · เด็ก', v_c, v_pkg.child_price, null
    where v_c > 0
    union all
    select 3, 'buffet', null, 'เด็กเล็ก (ทานฟรี)', v_f, 0, null
    where v_f > 0
    union all
    select 4, 'addon', a.id::text, a.name, e.value::integer, a.price, a.cost
    from jsonb_each_text(v_addons) e
    join public.addons a on a.shop_id = v_me.shop_id and a.id = e.key::uuid
    union all
    select
      5,
      'addon',
      coalesce(oi.menu_item_id::text, min(oi.id::text)),
      oi.item_name,
      sum(oi.qty)::integer,
      oi.price_extra,
      null::bigint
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

  -- ป้องกันคิดเงินซ้ำสำหรับ qr_orders ที่มี price_extra > 0 (ทั้ง timing before และ after)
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
