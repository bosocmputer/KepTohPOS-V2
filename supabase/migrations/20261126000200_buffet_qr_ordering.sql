-- Phase B Slice 1: Buffet QR Self-Ordering (tables, RLS, realtime triggers, seeding, guest/staff RPCs)

-- 1. Tables, Indexes, Grants & RLS

create table public.qr_menu_items (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  category text not null default 'ทั่วไป',
  name text not null,
  description text not null default '',
  price_extra bigint not null default 0 check (price_extra >= 0),
  package_ids uuid[] not null default '{}',
  max_per_round integer not null default 5 check (max_per_round between 1 and 50),
  available boolean not null default true,
  is_sample boolean not null default false,
  sort_order integer not null default 0,
  unique (shop_id, id)
);
create index qr_menu_items_shop_sort_idx on public.qr_menu_items (shop_id, sort_order, name);

alter table public.qr_menu_items enable row level security;
revoke all on public.qr_menu_items from public, anon, authenticated;
grant select, insert, update, delete on public.qr_menu_items to authenticated;

create policy qr_menu_items_read on public.qr_menu_items
  for select to authenticated
  using ((select private.can_read_shop(shop_id)));
create policy qr_menu_items_ins on public.qr_menu_items
  for insert to authenticated
  with check ((select private.can_manage_shop(shop_id)));
create policy qr_menu_items_upd on public.qr_menu_items
  for update to authenticated
  using ((select private.can_manage_shop(shop_id)))
  with check ((select private.can_manage_shop(shop_id)));
create policy qr_menu_items_del on public.qr_menu_items
  for delete to authenticated
  using ((select private.can_manage_shop(shop_id)));

create table public.table_qr_tokens (
  token text primary key,
  shop_id uuid not null references public.shops(id) on delete cascade,
  session_id uuid not null,
  created_at timestamptz not null default now(),
  revoked_at timestamptz,
  last_order_cutoff_min integer not null default 15 check (last_order_cutoff_min >= 0),
  foreign key (shop_id, session_id) references public.table_sessions(shop_id, id) on delete cascade
);
create unique index table_qr_tokens_active_session_uidx
  on public.table_qr_tokens (session_id) where revoked_at is null;
create index table_qr_tokens_shop_session_idx
  on public.table_qr_tokens (shop_id, session_id);

alter table public.table_qr_tokens enable row level security;
revoke all on public.table_qr_tokens from public, anon, authenticated;
grant select on public.table_qr_tokens to authenticated;

create policy table_qr_tokens_read on public.table_qr_tokens
  for select to authenticated
  using ((select private.can_read_shop(shop_id)));

create table public.qr_cart_items (
  session_id uuid not null,
  menu_item_id uuid not null,
  shop_id uuid not null,
  qty integer not null check (qty > 0),
  updated_by text not null default '',
  updated_at timestamptz not null default now(),
  primary key (session_id, menu_item_id),
  foreign key (shop_id, session_id) references public.table_sessions(shop_id, id) on delete cascade,
  foreign key (shop_id, menu_item_id) references public.qr_menu_items(shop_id, id) on delete cascade
);
create index qr_cart_items_shop_session_idx
  on public.qr_cart_items (shop_id, session_id);

alter table public.qr_cart_items enable row level security;
revoke all on public.qr_cart_items from public, anon, authenticated;
grant select on public.qr_cart_items to authenticated;

create policy qr_cart_items_read on public.qr_cart_items
  for select to authenticated
  using ((select private.can_read_shop(shop_id)));

create table public.qr_orders (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null,
  session_id uuid not null,
  order_no integer not null check (order_no > 0),
  status text not null default 'pending' check (status in ('pending', 'preparing', 'served', 'cancelled')),
  submitted_by text not null default '',
  note text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (shop_id, id),
  unique (session_id, order_no),
  foreign key (shop_id, session_id) references public.table_sessions(shop_id, id) on delete restrict
);
create index qr_orders_shop_status_idx
  on public.qr_orders (shop_id, status, created_at desc);
create index qr_orders_shop_session_no_idx
  on public.qr_orders (shop_id, session_id, order_no);

alter table public.qr_orders enable row level security;
revoke all on public.qr_orders from public, anon, authenticated;
grant select on public.qr_orders to authenticated;

create policy qr_orders_read on public.qr_orders
  for select to authenticated
  using ((select private.can_read_shop(shop_id)));

create table public.qr_order_items (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null,
  order_id uuid not null,
  menu_item_id uuid,
  item_name text not null,
  category text not null default '',
  qty integer not null check (qty > 0),
  price_extra bigint not null default 0 check (price_extra >= 0),
  foreign key (shop_id, order_id) references public.qr_orders(shop_id, id) on delete cascade
);
create index qr_order_items_shop_order_idx
  on public.qr_order_items (shop_id, order_id);

alter table public.qr_order_items enable row level security;
revoke all on public.qr_order_items from public, anon, authenticated;
grant select on public.qr_order_items to authenticated;

create policy qr_order_items_read on public.qr_order_items
  for select to authenticated
  using ((select private.can_read_shop(shop_id)));

create table public.qr_service_requests (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null,
  session_id uuid not null,
  kind text not null check (kind in ('soup', 'grill', 'staff', 'bill')),
  status text not null default 'open' check (status in ('open', 'done')),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  foreign key (shop_id, session_id) references public.table_sessions(shop_id, id) on delete restrict
);
create index qr_service_requests_shop_status_idx
  on public.qr_service_requests (shop_id, status, created_at desc);
create index qr_service_requests_dedupe_idx
  on public.qr_service_requests (session_id, kind, status, created_at desc);

alter table public.qr_service_requests enable row level security;
revoke all on public.qr_service_requests from public, anon, authenticated;
grant select on public.qr_service_requests to authenticated;

create policy qr_service_requests_read on public.qr_service_requests
  for select to authenticated
  using ((select private.can_read_shop(shop_id)));

-- 2. Realtime Signal Triggers

create trigger signal_ins after insert on public.qr_orders
  referencing new table as changed_rows
  for each statement execute function private.signal_shop_changed();
create trigger signal_upd after update on public.qr_orders
  referencing new table as changed_rows
  for each statement execute function private.signal_shop_changed();

create trigger signal_ins after insert on public.qr_service_requests
  referencing new table as changed_rows
  for each statement execute function private.signal_shop_changed();
create trigger signal_upd after update on public.qr_service_requests
  referencing new table as changed_rows
  for each statement execute function private.signal_shop_changed();

-- 3. Update Template Seeding & Sample Clear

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

    insert into public.addons (shop_id, name, category, price, cost, stock, is_sample)
    values
      (p_shop_id, 'น้ำแข็ง', 'เครื่องดื่ม', 2000, 500, 50, true),
      (p_shop_id, 'น้ำเปล่า', 'เครื่องดื่ม', 1500, 500, 48, true),
      (p_shop_id, 'น้ำอัดลม', 'เครื่องดื่ม', 2500, 1200, 48, true);
    get diagnostics v_addons = row_count;

    if p_business_type = 'buffet_qr' then
      insert into public.qr_menu_items (
        shop_id, category, name, description, price_extra, package_ids, max_per_round, available, is_sample, sort_order
      ) values
        (p_shop_id, 'เนื้อหมู', 'สามชั้นสไลด์', '', 0, '{}', 5, true, true, 1),
        (p_shop_id, 'เนื้อหมู', 'สันคอหมูสไลด์', '', 0, '{}', 5, true, true, 2),
        (p_shop_id, 'เนื้อหมู', 'เบคอนรมควัน', '', 0, '{}', 5, true, true, 3),
        (p_shop_id, 'เนื้อวัว', 'เนื้อริบอายสไลด์', '', 0, '{}', 5, true, true, 4),
        (p_shop_id, 'ซีฟู้ด', 'กุ้งสด', '', 0, '{}', 5, true, true, 5),
        (p_shop_id, 'ซีฟู้ด', 'ปลาหมึกสด', '', 0, '{}', 5, true, true, 6),
        (p_shop_id, 'ลูกชิ้น', 'ลูกชิ้นรวมมิตร', '', 0, '{}', 5, true, true, 7),
        (p_shop_id, 'ลูกชิ้น', 'เต้าหู้ชีส', '', 0, '{}', 5, true, true, 8),
        (p_shop_id, 'ผักและเส้น', 'ผักรวม', '', 0, '{}', 5, true, true, 9),
        (p_shop_id, 'ผักและเส้น', 'วุ้นเส้น', '', 0, '{}', 5, true, true, 10),
        (p_shop_id, 'ผักและเส้น', 'เห็ดเข็มทอง', '', 0, '{}', 5, true, true, 11),
        (p_shop_id, 'น้ำจิ้ม', 'น้ำจิ้มสุกี้/ซีฟู้ด', '', 0, '{}', 5, true, true, 12);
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
    'tables', v_tables,
    'qr_menu_items', v_qr_menu_items
  );
end;
$$;

revoke all on function private.seed_business_template_internal(uuid, text) from public, anon, authenticated;

create or replace function public.clear_sample_data(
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
  v_del_qr_menu_items integer := 0;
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

  delete from public.qr_menu_items q
  where q.shop_id = p_shop_id and q.is_sample = true;
  get diagnostics v_del_qr_menu_items = row_count;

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
    'tables', v_del_tables,
    'qr_menu_items', v_del_qr_menu_items
  );
end;
$$;

revoke all on function public.clear_sample_data(uuid) from public, anon;
grant execute on function public.clear_sample_data(uuid) to authenticated;

-- 4. Public Guest RPCs (anon + authenticated)

create function public.get_qr_session_state(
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
      'sort_order', m.sort_order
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

create function public.update_qr_cart_item(
  p_token text,
  p_menu_item_id uuid,
  p_delta integer,
  p_guest_name text default ''
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tok public.table_qr_tokens%rowtype;
  v_session public.table_sessions%rowtype;
  v_pkg public.packages%rowtype;
  v_item public.qr_menu_items%rowtype;
  v_cur_qty integer;
  v_new_qty integer;
  v_eat_until timestamptz;
  v_last_order_at timestamptz;
  v_cart_json jsonb;
begin
  if p_token is null or trim(p_token) = '' then
    raise exception 'invalid qr token' using errcode = '42501';
  end if;

  select * into v_tok
  from public.table_qr_tokens
  where token = p_token;
  if not found then
    raise exception 'invalid qr token' using errcode = '42501';
  end if;

  select * into v_session
  from public.table_sessions
  where shop_id = v_tok.shop_id and id = v_tok.session_id
  for update;
  if not found or v_session.closed_at is not null then
    raise exception 'session is closed' using errcode = '42501';
  end if;

  select * into v_tok
  from public.table_qr_tokens
  where token = p_token;
  if v_tok.revoked_at is not null then
    raise exception 'qr token expired' using errcode = '42501';
  end if;

  select * into v_pkg
  from public.packages
  where shop_id = v_tok.shop_id and id = v_session.package_id;

  if coalesce(v_pkg.time_limit_min, 0) > 0 then
    v_eat_until := v_session.opened_at + make_interval(mins => v_pkg.time_limit_min);
    v_last_order_at := v_eat_until - make_interval(mins => v_tok.last_order_cutoff_min);
    if now() >= v_last_order_at then
      raise exception 'last order closed' using errcode = '22023';
    end if;
  end if;

  if p_menu_item_id is null or p_delta is null then
    raise exception 'invalid cart parameters' using errcode = '22023';
  end if;

  select * into v_item
  from public.qr_menu_items
  where id = p_menu_item_id and shop_id = v_tok.shop_id;
  if not found then
    raise exception 'unknown menu item' using errcode = '22023';
  end if;

  select c.qty into v_cur_qty
  from public.qr_cart_items c
  where c.session_id = v_tok.session_id and c.menu_item_id = p_menu_item_id;

  v_new_qty := coalesce(v_cur_qty, 0) + p_delta;

  if p_delta > 0 then
    if not v_item.available then
      raise exception 'item unavailable' using errcode = '22023';
    end if;
    if cardinality(v_item.package_ids) > 0 and not (v_session.package_id = any(v_item.package_ids)) then
      raise exception 'item not allowed for package' using errcode = '22023';
    end if;
    if v_new_qty > v_item.max_per_round then
      raise exception 'exceeds max per round' using errcode = '22023';
    end if;
  end if;

  if v_new_qty <= 0 then
    delete from public.qr_cart_items
    where session_id = v_tok.session_id and menu_item_id = p_menu_item_id;
  else
    insert into public.qr_cart_items (
      session_id, menu_item_id, shop_id, qty, updated_by, updated_at
    ) values (
      v_tok.session_id,
      p_menu_item_id,
      v_tok.shop_id,
      v_new_qty,
      left(trim(coalesce(p_guest_name, '')), 40),
      now()
    )
    on conflict (session_id, menu_item_id) do update
      set qty = excluded.qty,
          updated_by = excluded.updated_by,
          updated_at = excluded.updated_at;
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'menu_item_id', c.menu_item_id,
      'name', m.name,
      'category', m.category,
      'price_extra', m.price_extra,
      'qty', c.qty,
      'updated_by', c.updated_by,
      'updated_at', c.updated_at
    ) order by m.sort_order, m.name
  ), '[]'::jsonb)
  into v_cart_json
  from public.qr_cart_items c
  join public.qr_menu_items m on m.shop_id = c.shop_id and m.id = c.menu_item_id
  where c.session_id = v_tok.session_id;

  return jsonb_build_object('cart_items', v_cart_json);
end;
$$;

revoke all on function public.update_qr_cart_item(text, uuid, integer, text) from public;
grant execute on function public.update_qr_cart_item(text, uuid, integer, text) to anon, authenticated;

create function public.submit_qr_cart(
  p_token text,
  p_guest_name text default '',
  p_note text default ''
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tok public.table_qr_tokens%rowtype;
  v_session public.table_sessions%rowtype;
  v_pkg public.packages%rowtype;
  v_eat_until timestamptz;
  v_last_order_at timestamptz;
  v_cart_row record;
  v_cart_count integer := 0;
  v_order_no integer;
  v_order public.qr_orders%rowtype;
  v_items_json jsonb;
begin
  if p_token is null or trim(p_token) = '' then
    raise exception 'invalid qr token' using errcode = '42501';
  end if;

  select * into v_tok
  from public.table_qr_tokens
  where token = p_token;
  if not found then
    raise exception 'invalid qr token' using errcode = '42501';
  end if;

  select * into v_session
  from public.table_sessions
  where shop_id = v_tok.shop_id and id = v_tok.session_id
  for update;
  if not found or v_session.closed_at is not null then
    raise exception 'session is closed' using errcode = '42501';
  end if;

  select * into v_tok
  from public.table_qr_tokens
  where token = p_token;
  if v_tok.revoked_at is not null then
    raise exception 'qr token expired' using errcode = '42501';
  end if;

  select * into v_pkg
  from public.packages
  where shop_id = v_tok.shop_id and id = v_session.package_id;

  if coalesce(v_pkg.time_limit_min, 0) > 0 then
    v_eat_until := v_session.opened_at + make_interval(mins => v_pkg.time_limit_min);
    v_last_order_at := v_eat_until - make_interval(mins => v_tok.last_order_cutoff_min);
    if now() >= v_last_order_at then
      raise exception 'last order closed' using errcode = '22023';
    end if;
  end if;

  for v_cart_row in
    select c.qty, m.available, m.package_ids, m.max_per_round
    from public.qr_cart_items c
    join public.qr_menu_items m on m.shop_id = c.shop_id and m.id = c.menu_item_id
    where c.session_id = v_tok.session_id
  loop
    v_cart_count := v_cart_count + 1;
    if not v_cart_row.available then
      raise exception 'item unavailable' using errcode = '22023';
    end if;
    if cardinality(v_cart_row.package_ids) > 0 and not (v_session.package_id = any(v_cart_row.package_ids)) then
      raise exception 'item not allowed for package' using errcode = '22023';
    end if;
    if v_cart_row.qty > v_cart_row.max_per_round then
      raise exception 'exceeds max per round' using errcode = '22023';
    end if;
  end loop;

  if v_cart_count = 0 then
    raise exception 'cart is empty' using errcode = '22023';
  end if;

  select coalesce(max(o.order_no), 0) + 1 into v_order_no
  from public.qr_orders o
  where o.session_id = v_tok.session_id;

  insert into public.qr_orders (
    shop_id, session_id, order_no, status, submitted_by, note
  ) values (
    v_tok.shop_id,
    v_tok.session_id,
    v_order_no,
    'pending',
    left(trim(coalesce(p_guest_name, '')), 40),
    left(trim(coalesce(p_note, '')), 200)
  )
  returning * into v_order;

  insert into public.qr_order_items (
    shop_id, order_id, menu_item_id, item_name, category, qty, price_extra
  )
  select
    v_tok.shop_id,
    v_order.id,
    m.id,
    m.name,
    m.category,
    c.qty,
    m.price_extra
  from public.qr_cart_items c
  join public.qr_menu_items m on m.shop_id = c.shop_id and m.id = c.menu_item_id
  where c.session_id = v_tok.session_id
  order by m.sort_order, m.name;

  delete from public.qr_cart_items
  where session_id = v_tok.session_id;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', oi.id,
      'menu_item_id', oi.menu_item_id,
      'item_name', oi.item_name,
      'category', oi.category,
      'qty', oi.qty,
      'price_extra', oi.price_extra
    ) order by oi.id
  ), '[]'::jsonb)
  into v_items_json
  from public.qr_order_items oi
  where oi.shop_id = v_order.shop_id and oi.order_id = v_order.id;

  return jsonb_build_object(
    'id', v_order.id,
    'order_no', v_order.order_no,
    'status', v_order.status,
    'submitted_by', v_order.submitted_by,
    'note', v_order.note,
    'created_at', v_order.created_at,
    'updated_at', v_order.updated_at,
    'items', v_items_json
  );
end;
$$;

revoke all on function public.submit_qr_cart(text, text, text) from public;
grant execute on function public.submit_qr_cart(text, text, text) to anon, authenticated;

create function public.request_qr_service(
  p_token text,
  p_kind text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_tok public.table_qr_tokens%rowtype;
  v_session public.table_sessions%rowtype;
  v_req record;
begin
  if p_kind is null or p_kind not in ('soup', 'grill', 'staff', 'bill') then
    raise exception 'invalid service kind' using errcode = '22023';
  end if;

  if p_token is null or trim(p_token) = '' then
    raise exception 'invalid qr token' using errcode = '42501';
  end if;

  select * into v_tok
  from public.table_qr_tokens
  where token = p_token;
  if not found then
    raise exception 'invalid qr token' using errcode = '42501';
  end if;

  select * into v_session
  from public.table_sessions
  where shop_id = v_tok.shop_id and id = v_tok.session_id
  for update;
  if not found or v_session.closed_at is not null then
    raise exception 'session is closed' using errcode = '42501';
  end if;

  select * into v_tok
  from public.table_qr_tokens
  where token = p_token;
  if v_tok.revoked_at is not null then
    raise exception 'qr token expired' using errcode = '42501';
  end if;

  select r.id, r.kind, r.status, r.created_at
  into v_req
  from public.qr_service_requests r
  where r.session_id = v_tok.session_id
    and r.kind = p_kind
    and r.status = 'open'
    and r.created_at >= now() - interval '60 seconds'
  order by r.created_at desc
  limit 1;

  if found then
    return jsonb_build_object(
      'id', v_req.id,
      'kind', v_req.kind,
      'status', v_req.status,
      'created_at', v_req.created_at,
      'deduplicated', true
    );
  end if;

  insert into public.qr_service_requests (shop_id, session_id, kind)
  values (v_tok.shop_id, v_tok.session_id, p_kind)
  returning id, kind, status, created_at into v_req;

  return jsonb_build_object(
    'id', v_req.id,
    'kind', v_req.kind,
    'status', v_req.status,
    'created_at', v_req.created_at,
    'deduplicated', false
  );
end;
$$;

revoke all on function public.request_qr_service(text, text) from public;
grant execute on function public.request_qr_service(text, text) to anon, authenticated;

-- 5. Staff / POS RPCs (authenticated only)

create function public.issue_table_qr_token(
  p_shop_id uuid,
  p_session_id uuid,
  p_regenerate boolean default false
) returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_session public.table_sessions%rowtype;
  v_existing text;
  v_token text;
begin
  if not private.can_read_shop(p_shop_id) then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  select * into v_session
  from public.table_sessions
  where id = p_session_id and shop_id = p_shop_id
  for update;
  if not found or v_session.closed_at is not null then
    raise exception 'session is not open' using errcode = '22023';
  end if;

  if not coalesce(p_regenerate, false) then
    select t.token into v_existing
    from public.table_qr_tokens t
    where t.shop_id = p_shop_id
      and t.session_id = p_session_id
      and t.revoked_at is null;
    if found then
      return v_existing;
    end if;
  else
    update public.table_qr_tokens
    set revoked_at = now()
    where shop_id = p_shop_id
      and session_id = p_session_id
      and revoked_at is null;
  end if;

  v_token := encode(extensions.gen_random_bytes(24), 'hex');

  insert into public.table_qr_tokens (token, shop_id, session_id)
  values (v_token, p_shop_id, p_session_id);

  return v_token;
end;
$$;

revoke all on function public.issue_table_qr_token(uuid, uuid, boolean) from public, anon;
grant execute on function public.issue_table_qr_token(uuid, uuid, boolean) to authenticated;

create function public.update_qr_order_status(
  p_shop_id uuid,
  p_order_id uuid,
  p_status text
) returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.can_read_shop(p_shop_id) then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  if p_status is null or p_status not in ('pending', 'preparing', 'served', 'cancelled') then
    raise exception 'invalid order status' using errcode = '22023';
  end if;

  update public.qr_orders
  set status = p_status,
      updated_at = now()
  where id = p_order_id and shop_id = p_shop_id;

  if not found then
    raise exception 'order not found' using errcode = '22023';
  end if;
end;
$$;

revoke all on function public.update_qr_order_status(uuid, uuid, text) from public, anon;
grant execute on function public.update_qr_order_status(uuid, uuid, text) to authenticated;

create function public.resolve_qr_service_request(
  p_shop_id uuid,
  p_request_id uuid
) returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.can_read_shop(p_shop_id) then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  update public.qr_service_requests
  set status = 'done',
      resolved_at = now()
  where id = p_request_id
    and shop_id = p_shop_id
    and status = 'open';

  if not found then
    if not exists (
      select 1 from public.qr_service_requests
      where id = p_request_id and shop_id = p_shop_id
    ) then
      raise exception 'service request not found' using errcode = '22023';
    end if;
  end if;
end;
$$;

revoke all on function public.resolve_qr_service_request(uuid, uuid) from public, anon;
grant execute on function public.resolve_qr_service_request(uuid, uuid) to authenticated;
