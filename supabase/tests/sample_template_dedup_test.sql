-- รันด้วย: supabase test db
begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(11);

create schema tests;
create function tests.q(p_role text, p_uid uuid, p_anon boolean, p_sql text) returns text
language plpgsql
as $$
declare
  r text;
begin
  if p_uid is null then
    perform set_config('request.jwt.claims', json_build_object('role', p_role)::text, true);
  else
    perform set_config('request.jwt.claims',
      json_build_object('sub', p_uid, 'role', p_role, 'is_anonymous', p_anon)::text, true);
  end if;
  execute format('set local role %I', p_role);
  execute p_sql into r;
  reset role;
  return r;
exception when others then
  reset role;
  return 'ERR:' || sqlstate;
end;
$$;
create function tests.owner_a(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000a', false, p_sql) $$;

insert into auth.users (id, email, is_anonymous) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', false);

create temp table ctx (key text primary key, val text);
create function tests.val(p_key text) returns text language sql as $$ select val from ctx where key = p_key $$;
create function tests.set_val(p_key text, p_val text) returns void language sql as
  $$ insert into ctx values (p_key, p_val) on conflict (key) do update set val = excluded.val $$;

select tests.set_val('shop_qr', tests.owner_a(
  $$select create_organization_with_shop('กิจการบุฟเฟต์ QR ทดสอบ', 'ร้านชาบู QR', null, false, '00000', 'buffet_qr', true)$$
));

-- 1: smoked bacon price_extra = 5900
select is(
  (select price_extra from qr_menu_items where shop_id = tests.val('shop_qr')::uuid and name = 'เบคอนรมควัน'),
  5900::bigint,
  'buffet_qr เบคอนรมควัน มี price_extra = 5900'
);

-- 2: ribeye beef slice price_extra = 7900
select is(
  (select price_extra from qr_menu_items where shop_id = tests.val('shop_qr')::uuid and name = 'เนื้อริบอายสไลด์'),
  7900::bigint,
  'buffet_qr เนื้อริบอายสไลด์ มี price_extra = 7900'
);

-- 3: pork belly slice price_extra = 0
select is(
  (select price_extra from qr_menu_items where shop_id = tests.val('shop_qr')::uuid and name = 'สามชั้นสไลด์'),
  0::bigint,
  'buffet_qr สามชั้นสไลด์ มี price_extra = 0'
);

-- 4: remaining 10 items have price_extra = 0
select is(
  (select count(*)::int from qr_menu_items where shop_id = tests.val('shop_qr')::uuid and price_extra = 0),
  10,
  'buffet_qr รายการอื่นอีก 10 รายการมี price_extra = 0'
);

-- Repeat seeding buffet_qr on same shop
select tests.set_val('reseed_qr', tests.owner_a(
  format($$select seed_business_template(%L::uuid, 'buffet_qr')::text$$, tests.val('shop_qr'))
));

-- 5: tables = 0
select is(
  (tests.val('reseed_qr')::jsonb->>'tables')::int,
  0,
  'seed_business_template ซ้ำไม่เพิ่มโต๊ะซ้ำ'
);

-- 6: packages = 0
select is(
  (tests.val('reseed_qr')::jsonb->>'packages')::int,
  0,
  'seed_business_template ซ้ำไม่เพิ่มแพ็กเกจซ้ำ'
);

-- 7: addons = 0
select is(
  (tests.val('reseed_qr')::jsonb->>'addons')::int,
  0,
  'seed_business_template ซ้ำไม่เพิ่มสินค้าเสริมซ้ำ'
);

-- 8: qr_menu_items = 0
select is(
  (tests.val('reseed_qr')::jsonb->>'qr_menu_items')::int,
  0,
  'seed_business_template ซ้ำไม่เพิ่มเมนู QR ซ้ำ'
);

-- Switch/seed general_pos on same buffet_qr shop
select tests.set_val('seed_gen', tests.owner_a(
  format($$select seed_business_template(%L::uuid, 'general_pos')::text$$, tests.val('shop_qr'))
));

-- 9: 'น้ำเปล่า' not duplicated
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_qr')::uuid and lower(trim(name)) = 'น้ำเปล่า'),
  1,
  'ข้ามโหมดไป general_pos ไม่สร้าง น้ำเปล่า ซ้ำ'
);

-- 10: newly added addons from general_pos = 7
select is(
  (tests.val('seed_gen')::jsonb->>'addons')::int,
  7,
  'general_pos เพิ่มสินค้าเสริมใหม่ได้ 7 รายการ (ข้าม น้ำเปล่า ที่ซ้ำ)'
);

-- 11: total addons = 10
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_qr')::uuid),
  10,
  'จำนวน addons รวมเป็น 10 รายการ (3 + 7)'
);

select * from finish();
rollback;
