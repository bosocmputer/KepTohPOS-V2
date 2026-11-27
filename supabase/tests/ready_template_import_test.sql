-- รันด้วย: supabase test db
begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(20);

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
create function tests.owner_b(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000b', false, p_sql) $$;

insert into auth.users (id, email, is_anonymous) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', false),
  ('00000000-0000-0000-0000-00000000000b', 'b@example.test', false);

create temp table ctx (key text primary key, val text);
create function tests.val(p_key text) returns text language sql as $$ select val from ctx where key = p_key $$;
create function tests.set_val(p_key text, p_val text) returns void language sql as
  $$ insert into ctx values (p_key, p_val) on conflict (key) do update set val = excluded.val $$;

-- (a) create_organization_with_shop with p_seed_template = true -> is_sample = false and addons.cost = 0
select tests.set_val('shop_drink', tests.owner_a(
  $$select create_organization_with_shop('กิจการน้ำพร้อมขาย', 'ร้านน้ำ A', null, false, '00000', 'drink_stall', true)$$
));
select tests.set_val('shop_qr', tests.owner_a(
  $$select create_organization_with_shop('กิจการชาบูพร้อมขาย', 'ร้านชาบู QR', null, false, '00000', 'buffet_qr', true)$$
));

-- 1..3: drink_stall ready template
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_drink')::uuid and not is_sample and cost = 0),
  10,
  'drink_stall สร้าง 10 เมนู/สินค้าด้วย is_sample = false และ cost = 0'
);
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_drink')::uuid and image_url like '/images/templates/%.webp' and jsonb_array_length(modifier_groups) = 3),
  8,
  'drink_stall คงรูป template และ modifier_groups ครบ 3 กลุ่มทั้ง 8 เมนู'
);
select is(
  (select count(*)::int from dining_tables where shop_id = tests.val('shop_qr')::uuid and not is_sample),
  8,
  'buffet_qr สร้างโต๊ะ 8 โต๊ะด้วย is_sample = false'
);
-- 4..6: buffet_qr packages, addons, qr_menu_items
select is(
  (select count(*)::int from packages where shop_id = tests.val('shop_qr')::uuid and not is_sample),
  2,
  'buffet_qr สร้างแพ็กเกจ 2 รายการด้วย is_sample = false'
);
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_qr')::uuid and not is_sample and cost = 0),
  3,
  'buffet_qr สร้างสินค้าเสริม 3 รายการด้วย is_sample = false และ cost = 0'
);
select is(
  (select count(*)::int from qr_menu_items where shop_id = tests.val('shop_qr')::uuid and not is_sample),
  12,
  'buffet_qr สร้างเมนู QR 12 รายการด้วย is_sample = false'
);
-- 7: price_extra preserved
select is(
  (select price_extra from qr_menu_items where shop_id = tests.val('shop_qr')::uuid and name = 'เนื้อริบอายสไลด์'),
  7900::bigint,
  'buffet_qr คง price_extra = 7900 สำหรับเนื้อริบอายสไลด์'
);

-- (b) Selective import on an empty shop
select tests.set_val('shop_sel', tests.owner_a(
  $$select create_organization_with_shop('กิจการเลือกนำเข้า', 'ร้านเลือกนำเข้า', null, false, '00000', 'buffet_qr', false)$$
));

select tests.set_val('sel_no_tables', tests.owner_a(
  format(
    $$select seed_business_template(%L::uuid, 'buffet_qr', false, false, true, true, true)::text$$,
    tests.val('shop_sel')
  )
));

-- 8..11: p_include_tables = false skips tables while importing packages, addons, qr_menu_items
select is((tests.val('sel_no_tables')::jsonb->>'tables')::int, 0, 'selective import (p_include_tables => false) คืน tables = 0');
select is((tests.val('sel_no_tables')::jsonb->>'packages')::int, 2, 'selective import คืน packages = 2');
select is((tests.val('sel_no_tables')::jsonb->>'addons')::int, 3, 'selective import คืน addons = 3');
select is((tests.val('sel_no_tables')::jsonb->>'qr_menu_items')::int, 12, 'selective import คืน qr_menu_items = 12');
-- 12: DB really has 0 tables and addons.cost = 0
select is(
  (select count(*)::int from dining_tables where shop_id = tests.val('shop_sel')::uuid),
  0,
  'selective import (p_include_tables => false) ไม่สร้างโต๊ะใน dining_tables'
);
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_sel')::uuid and not is_sample and cost = 0),
  3,
  'selective import ตั้ง is_sample = false และ addons.cost = 0'
);

-- Import only tables next
select tests.set_val('sel_only_tables', tests.owner_a(
  format(
    $$select seed_business_template(%L::uuid, 'buffet_qr', false, true, false, false, false)::text$$,
    tests.val('shop_sel')
  )
));
-- 14..15
select is((tests.val('sel_only_tables')::jsonb->>'tables')::int, 8, 'selective import เฉพาะโต๊ะ คืน tables = 8');
select is(
  (select count(*)::int from dining_tables where shop_id = tests.val('shop_sel')::uuid and not is_sample),
  8,
  'โต๊ะ T01-T08 ถูกสร้างด้วย is_sample = false'
);

-- (c) Re-importing same template does not duplicate items and reports skipped = 25
select tests.set_val('reseed', tests.owner_a(
  format($$select seed_business_template(%L::uuid, 'buffet_qr')::text$$, tests.val('shop_sel'))
));
-- 16..18
select is(
  (tests.val('reseed')::jsonb->>'tables')::int + (tests.val('reseed')::jsonb->>'packages')::int
    + (tests.val('reseed')::jsonb->>'addons')::int + (tests.val('reseed')::jsonb->>'qr_menu_items')::int,
  0,
  'กด import ซ้ำไม่เพิ่มรายการใหม่แม้แต่รายการเดียว'
);
select is((tests.val('reseed')::jsonb->>'skipped')::int, 25, 'กด import ซ้ำรายงาน skipped = 25 รายการ');
select is(
  (select count(*)::int from qr_menu_items where shop_id = tests.val('shop_sel')::uuid),
  12,
  'จำนวน qr_menu_items ยังคงเป็น 12 เท่าเดิม'
);

-- (d) Legacy p_as_sample => true + (e) Cross-owner guard
select tests.set_val('shop_legacy', tests.owner_a(
  $$select create_organization_with_shop('กิจการตัวอย่าง', 'ร้านตัวอย่างเก่า', null, false, '00000', 'drink_stall', false)$$
));
select tests.owner_a(
  format($$select seed_business_template(%L::uuid, 'drink_stall', true)::text$$, tests.val('shop_legacy'))
);
-- 19
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_legacy')::uuid and is_sample and cost > 0),
  10,
  'p_as_sample => true ยังรองรับการสร้างข้อมูลตัวอย่างแบบเดิม (is_sample = true, cost > 0)'
);
-- 20
select is(
  tests.owner_b(format($$select seed_business_template(%L::uuid, 'drink_stall')$$, tests.val('shop_sel'))),
  'ERR:42501',
  'เจ้าของร้านอื่นเรียก seed_business_template ข้ามร้านไม่ได้'
);

select * from finish();
rollback;
