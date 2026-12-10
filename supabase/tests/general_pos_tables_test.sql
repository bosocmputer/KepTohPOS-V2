-- รันด้วย: supabase test db
begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(17);

create schema tests;
create function tests.q(p_role text, p_uid uuid, p_anon boolean, p_sql text) returns text
language plpgsql
as $$
declare
  r text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', p_role, 'is_anonymous', p_anon)::text, true);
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
create function tests.device_a(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000d', true, p_sql) $$;
create function tests.device_b(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000e', true, p_sql) $$;
create function tests.device_c(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000f', true, p_sql) $$;

insert into auth.users (id, email, is_anonymous) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', false),
  ('00000000-0000-0000-0000-00000000000d', null, true),
  ('00000000-0000-0000-0000-00000000000e', null, true),
  ('00000000-0000-0000-0000-00000000000f', null, true);

create temp table ctx (key text primary key, val text);
create function tests.val(p_key text) returns text language sql as $$ select val from ctx where key = p_key $$;
create function tests.set_val(p_key text, p_val text) returns void language sql as
  $$ insert into ctx values (p_key, p_val) on conflict (key) do update set val = excluded.val $$;

-- 1. ร้าน general_pos เปิด general_pos_use_tables = true
select tests.set_val('shop_gp_tbl', tests.owner_a(
  $$select create_organization_with_shop('กิจการตามสั่งโต๊ะ', 'ร้านตามสั่งโต๊ะ', null, false, '00000', 'general_pos', false)$$
));
select tests.owner_a(format($$select update_shop_business_type(%L, 'general_pos', true)$$, tests.val('shop_gp_tbl')));
select tests.set_val('seed_gp', tests.owner_a(format(
  $$select seed_business_template(%L::uuid, 'general_pos', false, true, false, true, false)::text$$,
  tests.val('shop_gp_tbl')
)));

select is((tests.val('seed_gp')::jsonb ->> 'tables')::int, 8, 'general_pos_use_tables=true สร้างโต๊ะ T01-T08 ได้ 8 โต๊ะ');
select is((tests.val('seed_gp')::jsonb ->> 'addons')::int, 8, 'general_pos_use_tables=true สร้างเมนู 8 รายการ');

-- Pair device & staff for shop_gp_tbl
select tests.device_a(format($$select shop_id from claim_device(%L)$$,
  tests.owner_a(format($$select pairing_code from create_device_pairing(%L, 'POS-GP')$$, tests.val('shop_gp_tbl')))));
insert into staff (id, shop_id, name, role, can_view_costs) values
  ('10000000-0000-0000-0000-000000000011', tests.val('shop_gp_tbl')::uuid, 'ผู้จัดการ', 'manager', true);
select tests.owner_a($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000011', '2222')$$);
select tests.set_val('tok_gp', tests.device_a($$select verify_staff_pin('10000000-0000-0000-0000-000000000011', '2222') ->> 'session_token'$$));
select tests.device_a(format($$select 1 from open_shift(%L, '61000000-0000-0000-0000-000000000001', 100000, '2026-12-10T02:00:00Z')$$, tests.val('tok_gp')));

select tests.set_val('t1_gp', (select id::text from dining_tables where shop_id = tests.val('shop_gp_tbl')::uuid and name = 'T01'));
select tests.set_val('ad_kaprao', (select id::text from addons where shop_id = tests.val('shop_gp_tbl')::uuid and name = 'ข้าวกะเพราหมูสับ'));
select tests.set_val('ad_water', (select id::text from addons where shop_id = tests.val('shop_gp_tbl')::uuid and name = 'น้ำเปล่า'));
select tests.set_val('cash_gp', (select id::text from payment_methods where shop_id = tests.val('shop_gp_tbl')::uuid and type = 'cash' limit 1));

-- 2..3: ห้ามส่งหัว > 0 เมื่อ p_package_id is null และห้ามเปิด session ด้วย null package ถ้ายังไม่มีรอบ
select is(
  tests.device_a(format(
    $$select send_round(%L, '91000000-0000-0000-0000-000000000099', '71000000-0000-0000-0000-000000000001', %L, null, 'after', 2, 0, 0, '{}'::jsonb, '2026-12-10T03:00:00Z')::text$$,
    tests.val('tok_gp'), tests.val('t1_gp')
  )),
  'ERR:22023',
  'send_round ปฏิเสธเมื่อ package_id เป็น null แต่ส่งหัว > 0'
);

-- ส่งรอบอาหาร (none + tracked) โดยไม่ระบุ package_id
select tests.device_a(format(
  $$select 1 from send_round(%L, '91000000-0000-0000-0000-000000000001', '71000000-0000-0000-0000-000000000001', %L, null, 'after', 0, 0, 0, %L::jsonb, '2026-12-10T03:00:00Z')$$,
  tests.val('tok_gp'), tests.val('t1_gp'), jsonb_build_object(tests.val('ad_kaprao'), 2, tests.val('ad_water'), 3)::text
));

select is(
  (select package_id::text from table_sessions where id = '71000000-0000-0000-0000-000000000001'),
  null,
  'table_sessions บันทึก package_id เป็น NULL ได้'
);
select is(
  (select stock from addons where id = tests.val('ad_kaprao')::uuid),
  30,
  'stock_mode = none ไม่ตัดสต็อก'
);
select is(
  (select stock from addons where id = tests.val('ad_water')::uuid),
  45,
  'stock_mode = tracked ตัดสต็อก 48 - 3 = 45'
);

-- 4..5: ปรับลดรายการที่ส่งแล้วคืนสต็อก tracked
select is(
  tests.device_a(format(
    $$select adjust_sent(%L, '92000000-0000-0000-0000-000000000001', '71000000-0000-0000-0000-000000000001', 'addon', %L, 1, 'ลดน้ำ', '2026-12-10T03:05:00Z')::text$$,
    tests.val('tok_gp'), tests.val('ad_water')
  )),
  'true',
  'adjust_sent ลดรายการบนโต๊ะ general_pos ได้'
);
select is(
  (select stock from addons where id = tests.val('ad_water')::uuid),
  46,
  'adjust_sent คืนสต็อก tracked 45 + 1 = 46'
);

-- 6..11: เช็กบิลโต๊ะ (กะเพรา 2*6000 + น้ำ 2*1500 = 15000) และปิดโต๊ะ
select tests.set_val('bill_gp_id', '81000000-0000-0000-0000-000000000001');
select tests.set_val('bill_gp', tests.device_a(format(
  $$select settle_bill(%L, %L, '71000000-0000-0000-0000-000000000001', %L, null, 'after', 0, 0, 0, '{}'::jsonb, %L, 20000, 15000, '2026-12-10T03:30:00Z')::text$$,
  tests.val('tok_gp'), tests.val('bill_gp_id'), tests.val('t1_gp'), tests.val('cash_gp')
)));

select is((tests.val('bill_gp')::jsonb ->> 'total')::bigint, 15000::bigint, 'settle_bill คำนวณยอด 15000 ถูกต้องเมื่อไม่มีแพ็กเกจ');
select is((select package_id::text from bills where id = tests.val('bill_gp_id')::uuid), null, 'bills.package_id เป็น NULL');
select is((select count(*)::int from bill_lines where bill_id = tests.val('bill_gp_id')::uuid and type = 'buffet'), 0, 'ไม่มีบรรทัด buffet ใน bill_lines');
select is((select count(*)::int from bill_lines where bill_id = tests.val('bill_gp_id')::uuid and type = 'addon'), 2, 'มีบรรทัด addon 2 รายการครบถ้วน');

select tests.device_a(format(
  $$select 1 from close_table(%L, '71000000-0000-0000-0000-000000000001', '2026-12-10T03:35:00Z')$$,
  tests.val('tok_gp')
));
select is(
  (select closed_at is not null from table_sessions where id = '71000000-0000-0000-0000-000000000001'),
  true,
  'close_table ปิดรอบโต๊ะหลังเช็กบิลสำเร็จ'
);

-- 12: โหมด before + package_id is null ก็คิดเงินและปิดได้เมื่อ total > 0 (ส่งตรงที่ settle_bill)
select tests.set_val('bill_gp_before_id', '81000000-0000-0000-0000-000000000002');
select tests.set_val('t2_gp', (select id::text from dining_tables where shop_id = tests.val('shop_gp_tbl')::uuid and name = 'T02'));
select tests.set_val('bill_gp_before', tests.device_a(format(
  $$select settle_bill(%L, %L, '71000000-0000-0000-0000-000000000002', %L, null, 'before', 0, 0, 0, %L::jsonb, %L, 6000, 6000, '2026-12-10T04:00:00Z')::text$$,
  tests.val('tok_gp'), tests.val('bill_gp_before_id'), tests.val('t2_gp'),
  jsonb_build_object(tests.val('ad_kaprao'), 1)::text, tests.val('cash_gp')
)));
select is((tests.val('bill_gp_before')::jsonb ->> 'total')::bigint, 6000::bigint, 'settle_bill โหมดจ่ายก่อนกินกับ null package สำเร็จ');

-- 13..14: ร้าน general_pos ที่ general_pos_use_tables = false ห้ามเปิด session ด้วย null package
select tests.set_val('shop_gp_off', tests.owner_a(
  $$select create_organization_with_shop('กิจการไม่มีโต๊ะ', 'ร้านไม่มีโต๊ะ', null, false, '00000', 'general_pos', true)$$
));
insert into dining_tables (id, shop_id, name, seats, zone) values
  ('51000000-0000-0000-0000-000000000001', tests.val('shop_gp_off')::uuid, 'X1', 4, 'โซนหลัก');
select tests.device_b(format($$select shop_id from claim_device(%L)$$,
  tests.owner_a(format($$select pairing_code from create_device_pairing(%L, 'POS-OFF')$$, tests.val('shop_gp_off')))));
insert into staff (id, shop_id, name, role, can_view_costs) values
  ('10000000-0000-0000-0000-000000000012', tests.val('shop_gp_off')::uuid, 'เจ้าของ', 'owner', true);
select tests.owner_a($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000012', '3333')$$);
select tests.set_val('tok_off', tests.device_b($$select verify_staff_pin('10000000-0000-0000-0000-000000000012', '3333') ->> 'session_token'$$));
select tests.set_val('ad_off', (select id::text from addons where shop_id = tests.val('shop_gp_off')::uuid limit 1));

select is(
  tests.device_b(format(
    $$select send_round(%L, '93000000-0000-0000-0000-000000000001', '73000000-0000-0000-0000-000000000001', '51000000-0000-0000-0000-000000000001', null, 'after', 0, 0, 0, %L::jsonb, '2026-12-10T04:00:00Z')::text$$,
    tests.val('tok_off'), jsonb_build_object(tests.val('ad_off'), 1)::text
  )),
  'ERR:22023',
  'general_pos ที่ปิด use_tables ปฏิเสธ package_id เป็น null'
);

-- 15..16: ร้านบุฟเฟต์ยังบังคับให้ระบุ package_id เสมอ
select tests.set_val('shop_buf', tests.owner_a(
  $$select create_organization_with_shop('กิจการบุฟเฟต์', 'ร้านบุฟเฟต์', null, false, '00000', 'buffet_classic', true)$$
));
select tests.device_c(format($$select shop_id from claim_device(%L)$$,
  tests.owner_a(format($$select pairing_code from create_device_pairing(%L, 'POS-BUF')$$, tests.val('shop_buf')))));
insert into staff (id, shop_id, name, role, can_view_costs) values
  ('10000000-0000-0000-0000-000000000013', tests.val('shop_buf')::uuid, 'เจ้าของ', 'owner', true);
select tests.owner_a($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000013', '4444')$$);
select tests.set_val('tok_buf', tests.device_c($$select verify_staff_pin('10000000-0000-0000-0000-000000000013', '4444') ->> 'session_token'$$));
select tests.device_c(format($$select 1 from open_shift(%L, '62000000-0000-0000-0000-000000000001', 100000, '2026-12-10T02:00:00Z')$$, tests.val('tok_buf')));
select tests.set_val('t_buf', (select id::text from dining_tables where shop_id = tests.val('shop_buf')::uuid limit 1));
select tests.set_val('ad_buf', (select id::text from addons where shop_id = tests.val('shop_buf')::uuid limit 1));
select tests.set_val('cash_buf', (select id::text from payment_methods where shop_id = tests.val('shop_buf')::uuid and type = 'cash' limit 1));

select is(
  tests.device_c(format(
    $$select send_round(%L, '94000000-0000-0000-0000-000000000001', '74000000-0000-0000-0000-000000000001', %L, null, 'after', 0, 0, 0, %L::jsonb, '2026-12-10T04:00:00Z')::text$$,
    tests.val('tok_buf'), tests.val('t_buf'), jsonb_build_object(tests.val('ad_buf'), 1)::text
  )),
  'ERR:22023',
  'buffet_classic ยังปฏิเสธ send_round เมื่อ package_id เป็น null'
);

select is(
  tests.device_c(format(
    $$select settle_bill(%L, '84000000-0000-0000-0000-000000000001', '74000000-0000-0000-0000-000000000002', %L, null, 'before', 0, 0, 0, %L::jsonb, %L, 2000, 2000, '2026-12-10T04:00:00Z')::text$$,
    tests.val('tok_buf'), tests.val('t_buf'), jsonb_build_object(tests.val('ad_buf'), 1)::text, tests.val('cash_buf')
  )),
  'ERR:22023',
  'buffet_classic ยังปฏิเสธ settle_bill เมื่อ package_id เป็น null'
);

select * from finish();
rollback;
