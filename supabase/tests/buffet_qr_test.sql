-- รันด้วย: supabase test db
begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(67);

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
create function tests.device_a(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000d', true, p_sql) $$;
create function tests.device_b(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000e', true, p_sql) $$;
create function tests.guest(p_sql text) returns text language sql as
  $$ select tests.q('anon', null, false, p_sql) $$;

insert into auth.users (id, email, is_anonymous) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', false),
  ('00000000-0000-0000-0000-00000000000b', 'b@example.test', false),
  ('00000000-0000-0000-0000-00000000000d', null, true),
  ('00000000-0000-0000-0000-00000000000e', null, true);

create temp table ctx (key text primary key, val text);
create function tests.val(p_key text) returns text language sql as $$ select val from ctx where key = p_key $$;
create function tests.set_val(p_key text, p_val text) returns void language sql as
  $$ insert into ctx values (p_key, p_val) on conflict (key) do update set val = excluded.val $$;

-- 1. Template seeding สำหรับ buffet_qr (สร้าง 12 qr_menu_items ตัวอย่าง)
select tests.set_val('shop_a', tests.owner_a(
  $$select create_organization_with_shop('กิจการบุฟเฟต์ QR', 'ร้านชาบู QR A', null, false, '00000', 'buffet_qr', true)$$
));
select tests.set_val('shop_b', tests.owner_b(
  $$select create_organization_with_shop('กิจการร้าน B', 'ร้านบุฟเฟต์ B', null, false, '00000', 'buffet_classic', true)$$
));

-- 1
select is(
  (select business_type from shops where id = tests.val('shop_a')::uuid),
  'buffet_qr',
  'สร้างร้านโหมด buffet_qr สำเร็จ'
);
-- 2
select is(
  (select count(*)::int from qr_menu_items where shop_id = tests.val('shop_a')::uuid and not is_sample),
  12,
  'buffet_qr สร้าง qr_menu_items พร้อมขายครบ 12 รายการ (is_sample = false)'
);
-- 3
select is(
  (select count(*)::int from qr_menu_items where shop_id = tests.val('shop_b')::uuid),
  0,
  'buffet_classic ไม่สร้าง qr_menu_items ตัวอย่าง'
);

-- จับคู่เครื่อง & พนักงาน
select tests.device_a(format($$select shop_id from claim_device(%L)$$,
  tests.owner_a(format($$select pairing_code from create_device_pairing(%L, 'เครื่อง A')$$, tests.val('shop_a')))));
select tests.device_b(format($$select shop_id from claim_device(%L)$$,
  tests.owner_b(format($$select pairing_code from create_device_pairing(%L, 'เครื่อง B')$$, tests.val('shop_b')))));

insert into staff (id, shop_id, name, role) values
  ('10000000-0000-0000-0000-000000000001', tests.val('shop_a')::uuid, 'แคชเชียร์ A', 'cashier');
select tests.owner_a($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000001', '1111')$$);
select tests.set_val('cashier_a', tests.device_a($$select verify_staff_pin('10000000-0000-0000-0000-000000000001', '1111') ->> 'session_token'$$));

select tests.set_val('table_a', (select id::text from dining_tables where shop_id = tests.val('shop_a')::uuid order by name limit 1));
select tests.set_val('pkg_std', (select id::text from packages where shop_id = tests.val('shop_a')::uuid and name = 'บุฟเฟต์ 199฿'));
select tests.set_val('pkg_prem', (select id::text from packages where shop_id = tests.val('shop_a')::uuid and name = 'บุฟเฟต์พรีเมียม 299฿'));
select tests.set_val('item1', (select id::text from qr_menu_items where shop_id = tests.val('shop_a')::uuid and sort_order = 1));
select tests.set_val('item2', (select id::text from qr_menu_items where shop_id = tests.val('shop_a')::uuid and sort_order = 2));

-- เปิดโต๊ะ T01 ด้วยแพ็กเกจ 199฿ (90 นาที)
select tests.device_a(format(
  $$select 1 from send_round(%L, '90000000-0000-0000-0000-000000000001', '70000000-0000-0000-0000-000000000001', %L, %L, 'after', 2, 0, 0, '{}'::jsonb, %L)$$,
  tests.val('cashier_a'), tests.val('table_a'), tests.val('pkg_std'), now()::text
));

-- 2. anon ห้ามเข้าถึงทั้ง 6 ตารางใหม่โดยตรง (SELECT & WRITE)
-- 4..9: SELECT
select is(tests.guest('select count(*) from qr_menu_items'), 'ERR:42501', 'anon ห้าม SELECT qr_menu_items ตรง');
select is(tests.guest('select count(*) from table_qr_tokens'), 'ERR:42501', 'anon ห้าม SELECT table_qr_tokens ตรง');
select is(tests.guest('select count(*) from qr_cart_items'), 'ERR:42501', 'anon ห้าม SELECT qr_cart_items ตรง');
select is(tests.guest('select count(*) from qr_orders'), 'ERR:42501', 'anon ห้าม SELECT qr_orders ตรง');
select is(tests.guest('select count(*) from qr_order_items'), 'ERR:42501', 'anon ห้าม SELECT qr_order_items ตรง');
select is(tests.guest('select count(*) from qr_service_requests'), 'ERR:42501', 'anon ห้าม SELECT qr_service_requests ตรง');

-- 10..15: INSERT/DELETE
select is(tests.guest(format($$insert into qr_menu_items (shop_id, name) values (%L, 'x') returning 1$$, tests.val('shop_a'))), 'ERR:42501', 'anon ห้าม INSERT qr_menu_items ตรง');
select is(tests.guest(format($$insert into table_qr_tokens (token, shop_id, session_id) values ('t', %L, '70000000-0000-0000-0000-000000000001') returning 1$$, tests.val('shop_a'))), 'ERR:42501', 'anon ห้าม INSERT table_qr_tokens ตรง');
select is(tests.guest(format($$insert into qr_cart_items (session_id, menu_item_id, shop_id, qty) values ('70000000-0000-0000-0000-000000000001', %L, %L, 1) returning 1$$, tests.val('item1'), tests.val('shop_a'))), 'ERR:42501', 'anon ห้าม INSERT qr_cart_items ตรง');
select is(tests.guest(format($$insert into qr_orders (shop_id, session_id, order_no) values (%L, '70000000-0000-0000-0000-000000000001', 99) returning 1$$, tests.val('shop_a'))), 'ERR:42501', 'anon ห้าม INSERT qr_orders ตรง');
select is(tests.guest($$delete from qr_order_items returning 1$$), 'ERR:42501', 'anon ห้าม DELETE qr_order_items ตรง');
select is(tests.guest(format($$insert into qr_service_requests (shop_id, session_id, kind) values (%L, '70000000-0000-0000-0000-000000000001', 'soup') returning 1$$, tests.val('shop_a'))), 'ERR:42501', 'anon ห้าม INSERT qr_service_requests ตรง');

-- 3. Cross-shop isolation & anon blocked from Staff RPCs
-- 16..20
select is(
  tests.guest(format($$select issue_table_qr_token(%L, '70000000-0000-0000-0000-000000000001')$$, tests.val('shop_a'))),
  'ERR:42501',
  'anon ห้ามเรียก issue_table_qr_token'
);
select is(
  tests.guest(format($$select update_qr_order_status(%L, gen_random_uuid(), 'preparing')$$, tests.val('shop_a'))),
  'ERR:42501',
  'anon ห้ามเรียก update_qr_order_status'
);
select is(
  tests.guest(format($$select resolve_qr_service_request(%L, gen_random_uuid())$$, tests.val('shop_a'))),
  'ERR:42501',
  'anon ห้ามเรียก resolve_qr_service_request'
);
select is(
  tests.owner_b(format($$select issue_table_qr_token(%L, '70000000-0000-0000-0000-000000000001')$$, tests.val('shop_a'))),
  'ERR:42501',
  'เจ้าของร้าน B ห้ามออก QR token ให้ร้าน A'
);
select is(
  tests.device_b(format($$select issue_table_qr_token(%L, '70000000-0000-0000-0000-000000000001')$$, tests.val('shop_a'))),
  'ERR:42501',
  'เครื่อง POS ร้าน B ห้ามออก QR token ให้ร้าน A'
);

-- 4. issue_table_qr_token lifecycle
select tests.set_val('tok1', tests.device_a(format(
  $$select issue_table_qr_token(%L, '70000000-0000-0000-0000-000000000001', false)$$, tests.val('shop_a')
)));
-- 21
select is(length(tests.val('tok1')), 48, 'issue_table_qr_token สร้าง token 48 ตัวอักษรฐานสิบหก');
-- 22
select is(
  tests.device_a(format($$select issue_table_qr_token(%L, '70000000-0000-0000-0000-000000000001', false)$$, tests.val('shop_a'))),
  tests.val('tok1'),
  'เรียกซ้ำด้วย p_regenerate = false ได้ token เดิม'
);

select tests.set_val('tok2', tests.device_a(format(
  $$select issue_table_qr_token(%L, '70000000-0000-0000-0000-000000000001', true)$$, tests.val('shop_a')
)));
-- 23
select isnt(tests.val('tok2'), tests.val('tok1'), 'p_regenerate = true ออก token ใหม่');
-- 24
select is(
  tests.guest(format($$select get_qr_session_state(%L)::text$$, tests.val('tok1')))::jsonb ->> 'reason',
  'expired',
  'token เก่าที่ถูก regenerate คืน valid=false, reason=expired'
);
-- 25
select is(
  (tests.guest(format($$select get_qr_session_state(%L)::text$$, tests.val('tok1')))::jsonb ->> 'valid')::boolean,
  false,
  'token เก่าที่ถูก regenerate มี valid=false'
);

-- 5. get_qr_session_state & Package gating
-- 26
select is(
  tests.guest($$select get_qr_session_state('bogus-token')::text$$)::jsonb ->> 'reason',
  'not_found',
  'token ที่ไม่มีในระบบคืน reason=not_found'
);
-- 27
select is(
  tests.guest($$select get_qr_session_state('   ')::text$$)::jsonb ->> 'reason',
  'not_found',
  'token ว่างคืน reason=not_found'
);

select tests.set_val('state1', tests.guest(format($$select get_qr_session_state(%L)::text$$, tests.val('tok2'))));
-- 28
select is((tests.val('state1')::jsonb ->> 'valid')::boolean, true, 'get_qr_session_state คืน valid=true เมื่อโต๊ะเปิด');
-- 29
select is(tests.val('state1')::jsonb ->> 'table_name', 'T01', 'get_qr_session_state คืนชื่อโต๊ะ T01');
-- 30
select is(tests.val('state1')::jsonb ->> 'package_name', 'บุฟเฟต์ 199฿', 'get_qr_session_state คืนชื่อแพ็กเกจ');
-- 31
select is((tests.val('state1')::jsonb ->> 'last_order_closed')::boolean, false, 'ยังไม่ถึงเวลาปิดรับออเดอร์สุดท้าย');
-- 32
select is(jsonb_array_length(tests.val('state1')::jsonb -> 'menu_items'), 12, 'แสดงเมนูเริ่มต้นครบ 12 รายการ');

-- เพิ่มเมนูเฉพาะพรีเมียม, เมนูหมด (available=false) และเมนูบวกเพิ่มราคา (is_sample=false)
insert into qr_menu_items (id, shop_id, category, name, price_extra, package_ids, max_per_round, available, is_sample, sort_order) values
  ('20000000-0000-0000-0000-000000000001', tests.val('shop_a')::uuid, 'พรีเมียม', 'เนื้อวากิว A4', 0, array[tests.val('pkg_prem')::uuid], 2, true, false, 20),
  ('20000000-0000-0000-0000-000000000002', tests.val('shop_a')::uuid, 'ซีฟู้ด', 'หอยเชลล์ (หมด)', 0, '{}', 3, false, false, 21),
  ('20000000-0000-0000-0000-000000000003', tests.val('shop_a')::uuid, 'พิเศษ', 'ชีสยืดถ้วยพิเศษ', 2500, '{}', 3, true, false, 22);

-- 33: แพ็กเกจ 199฿ ต้องเห็น 13 รายการ (12 ตัวอย่าง + ชีสยืด; ซ่อนวากิวพรีเมียมและหอยเชลล์หมด)
select is(
  jsonb_array_length(tests.guest(format($$select get_qr_session_state(%L)::text$$, tests.val('tok2')))::jsonb -> 'menu_items'),
  13,
  'แพ็กเกจ Standard ซ่อนเมนูเฉพาะ Premium และเมนู available=false'
);
-- 34
select is(
  tests.guest(format($$select update_qr_cart_item(%L, '20000000-0000-0000-0000-000000000001', 1, 'กอล์ฟ')$$, tests.val('tok2'))),
  'ERR:22023',
  'update_qr_cart_item ปฏิเสธเมนูเฉพาะแพ็กเกจ Premium บนโต๊ะ Standard'
);
-- 35
select is(
  tests.guest(format($$select update_qr_cart_item(%L, '20000000-0000-0000-0000-000000000002', 1, 'กอล์ฟ')$$, tests.val('tok2'))),
  'ERR:22023',
  'update_qr_cart_item ปฏิเสธเมนูที่ available=false'
);

-- 6. Guardrails, Shared Cart & Submission
-- 36: เกิน max_per_round (max=5)
select is(
  tests.guest(format($$select update_qr_cart_item(%L, %L, 6, 'กอล์ฟ')$$, tests.val('tok2'), tests.val('item1'))),
  'ERR:22023',
  'update_qr_cart_item ปฏิเสธเมื่อจำนวนเกิน max_per_round'
);

-- ลูกค้าหลายคนสั่งร่วมตะกร้า
select tests.guest(format($$select update_qr_cart_item(%L, %L, 2, 'กอล์ฟ')$$, tests.val('tok2'), tests.val('item1')));
select tests.set_val('cart_after_mint', tests.guest(format($$select update_qr_cart_item(%L, %L, 2, 'มิ้นท์')::text$$, tests.val('tok2'), tests.val('item1'))));
select tests.guest(format($$select update_qr_cart_item(%L, %L, 1, 'มิ้นท์')$$, tests.val('tok2'), tests.val('item2')));

-- 37
select is(
  (tests.val('cart_after_mint')::jsonb -> 'cart_items' -> 0 ->> 'qty')::int,
  4,
  'ตะกร้าร่วมบวกจำนวนจากลูกค้า 2 คนเป็น 4'
);
-- 38
select is(
  tests.val('cart_after_mint')::jsonb -> 'cart_items' -> 0 ->> 'updated_by',
  'มิ้นท์',
  'ตะกร้าร่วมบันทึกชื่อผู้แก้ไขล่าสุด'
);
-- 39: ลบ item2 ด้วย delta -1 จน qty <= 0 -> แถวถูกลบออก
select tests.guest(format($$select update_qr_cart_item(%L, %L, -1, 'มิ้นท์')$$, tests.val('tok2'), tests.val('item2')));
select is(
  (select count(*)::int from qr_cart_items where session_id = '70000000-0000-0000-0000-000000000001'),
  1,
  'ลดจำนวนจน <= 0 ลบรายการออกจาก qr_cart_items'
);

-- ส่งออเดอร์รอบที่ 1
select tests.set_val('order1', tests.guest(format(
  $$select submit_qr_cart(%L, 'กอล์ฟ', 'ไม่ใส่ผักชี')::text$$, tests.val('tok2')
)));
-- 40
select is((tests.val('order1')::jsonb ->> 'order_no')::int, 1, 'submit_qr_cart สร้างรอบที่ 1 (order_no = 1)');
-- 41
select is(tests.val('order1')::jsonb ->> 'submitted_by', 'กอล์ฟ', 'บันทึกผู้ส่งออเดอร์');
-- 42
select is(tests.val('order1')::jsonb ->> 'note', 'ไม่ใส่ผักชี', 'บันทึกหมายเหตุออเดอร์');
-- 43
select is(tests.val('order1')::jsonb -> 'items' -> 0 ->> 'item_name', 'สามชั้นสไลด์', 'สแนปช็อตชื่อรายการใน qr_order_items');
-- 44
select is(
  (select count(*)::int from qr_cart_items where session_id = '70000000-0000-0000-0000-000000000001'),
  0,
  'submit_qr_cart ล้างตะกร้าหลังส่งสำเร็จ'
);
-- 45
select is(
  tests.guest(format($$select submit_qr_cart(%L, 'กอล์ฟ', '')$$, tests.val('tok2'))),
  'ERR:22023',
  'submit_qr_cart ปฏิเสธเมื่อตะกร้าว่าง'
);

-- ส่งออเดอร์รอบที่ 2 (มีราคาบวกเพิ่ม 2500 สตางค์)
select tests.guest(format($$select update_qr_cart_item(%L, '20000000-0000-0000-0000-000000000003', 2, 'มิ้นท์')$$, tests.val('tok2')));
select tests.set_val('order2', tests.guest(format($$select submit_qr_cart(%L, 'มิ้นท์', '')::text$$, tests.val('tok2'))));
-- 46
select is((tests.val('order2')::jsonb ->> 'order_no')::int, 2, 'submit_qr_cart รอบสองได้ order_no = 2');
-- 47
select is((tests.val('order2')::jsonb -> 'items' -> 0 ->> 'price_extra')::bigint, 2500::bigint, 'สแนปช็อต price_extra ถูกต้อง');
-- 48
select is(
  jsonb_array_length(tests.guest(format($$select get_qr_session_state(%L)::text$$, tests.val('tok2')))::jsonb -> 'orders'),
  2,
  'get_qr_session_state คืนประวัติออเดอร์ครบ 2 รอบ'
);

-- 7. request_qr_service (deduplication 60s) & last_order_closed
select tests.set_val('req1', tests.guest(format($$select request_qr_service(%L, 'soup')::text$$, tests.val('tok2'))));
select tests.set_val('req1_dup', tests.guest(format($$select request_qr_service(%L, 'soup')::text$$, tests.val('tok2'))));
select tests.set_val('req2', tests.guest(format($$select request_qr_service(%L, 'staff')::text$$, tests.val('tok2'))));

-- 49
select is((tests.val('req1')::jsonb ->> 'deduplicated')::boolean, false, 'เรียกบริการครั้งแรก deduplicated=false');
-- 50
select is((tests.val('req1_dup')::jsonb ->> 'deduplicated')::boolean, true, 'เรียกซ้ำภายใน 60 วินาที deduplicated=true');
-- 51
select is(tests.val('req1_dup')::jsonb ->> 'id', tests.val('req1')::jsonb ->> 'id', 'เรียกซ้ำได้ id เดิม');
-- 52
select is(
  (select count(*)::int from qr_service_requests where session_id = '70000000-0000-0000-0000-000000000001' and kind = 'soup'),
  1,
  'ไม่สร้างแถวซ้ำใน qr_service_requests ภายใน 60 วินาที'
);
-- 53
select is((tests.val('req2')::jsonb ->> 'deduplicated')::boolean, false, 'เรียกบริการประเภทอื่นสร้างแถวใหม่ได้');

-- ย้อนเวลา opened_at ให้เลย cutoff (90 - 15 = 75 นาที -> ย้อนไป 80 นาที)
update table_sessions
set opened_at = now() - interval '80 minutes'
where id = '70000000-0000-0000-0000-000000000001';

-- 54
select is(
  (tests.guest(format($$select get_qr_session_state(%L)::text$$, tests.val('tok2')))::jsonb ->> 'last_order_closed')::boolean,
  true,
  'หลังเลยเวลา cutoff คืน last_order_closed=true'
);
-- 55
select is(
  tests.guest(format($$select update_qr_cart_item(%L, %L, 1, 'กอล์ฟ')$$, tests.val('tok2'), tests.val('item1'))),
  'ERR:22023',
  'ห้ามเพิ่มตะกร้าหลัง last_order_closed'
);
-- 56: เรียกบริการ (bill) ยังใช้งานได้แม้เลยเวลา last_order_closed
select is(
  (tests.guest(format($$select request_qr_service(%L, 'bill')::text$$, tests.val('tok2')))::jsonb ->> 'deduplicated')::boolean,
  false,
  'request_qr_service (bill) ยังเรียกได้แม้เลยเวลา last_order_closed'
);

-- 8. Staff workflow, Cross-shop isolation on order/request, Realtime triggers, Closed session & clear_sample_data
-- 57..58: Cross-shop update/resolve blocked
select is(
  tests.owner_b(format($$select update_qr_order_status(%L, %L, 'preparing')$$, tests.val('shop_a'), tests.val('order1')::jsonb ->> 'id')),
  'ERR:42501',
  'เจ้าของร้าน B ห้ามแก้สถานะออเดอร์ร้าน A'
);
select is(
  tests.device_b(format($$select resolve_qr_service_request(%L, %L)$$, tests.val('shop_a'), tests.val('req1')::jsonb ->> 'id')),
  'ERR:42501',
  'เครื่อง POS ร้าน B ห้ามปิดคำขอบริการร้าน A'
);

-- 59..60: Staff workflow
select tests.device_a(format($$select update_qr_order_status(%L, %L, 'preparing')$$, tests.val('shop_a'), tests.val('order1')::jsonb ->> 'id'));
select tests.device_a(format($$select update_qr_order_status(%L, %L, 'served')$$, tests.val('shop_a'), tests.val('order1')::jsonb ->> 'id'));
select is(
  (select status from qr_orders where id = (tests.val('order1')::jsonb ->> 'id')::uuid),
  'served',
  'update_qr_order_status อัปเดตสถานะเป็น served ได้'
);

select tests.device_a(format($$select resolve_qr_service_request(%L, %L)$$, tests.val('shop_a'), tests.val('req1')::jsonb ->> 'id'));
select is(
  (select status || ':' || (resolved_at is not null)::text from qr_service_requests where id = (tests.val('req1')::jsonb ->> 'id')::uuid),
  'done:true',
  'resolve_qr_service_request อัปเดตเป็น done พร้อม resolved_at'
);

-- 61: Realtime signal triggers exist on qr_orders and qr_service_requests
select is(
  (select count(*)::int from pg_trigger t
   join pg_class c on c.oid = t.tgrelid
   join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public'
     and c.relname in ('qr_orders', 'qr_service_requests')
     and t.tgname in ('signal_ins', 'signal_upd')
     and not t.tgisinternal),
  4,
  'มี realtime signal trigger (signal_ins/signal_upd) ครบทั้ง qr_orders และ qr_service_requests'
);

-- ปิดโต๊ะ (cancel_table) -> session closed
select tests.device_a(format($$select 1 from cancel_table(%L, '70000000-0000-0000-0000-000000000001', %L)$$, tests.val('cashier_a'), now()::text));

-- 62..65: Closed session guard
select is(
  tests.guest(format($$select get_qr_session_state(%L)::text$$, tests.val('tok2')))::jsonb ->> 'reason',
  'closed',
  'เมื่อปิดโต๊ะ get_qr_session_state คืน reason=closed ทันที'
);
select is(
  tests.guest(format($$select update_qr_cart_item(%L, %L, 1, 'กอล์ฟ')$$, tests.val('tok2'), tests.val('item1'))),
  'ERR:42501',
  'update_qr_cart_item ปฏิเสธเมื่อโต๊ะปิดแล้ว'
);
select is(
  tests.guest(format($$select request_qr_service(%L, 'staff')$$, tests.val('tok2'))),
  'ERR:42501',
  'request_qr_service ปฏิเสธเมื่อโต๊ะปิดแล้ว'
);
select is(
  tests.device_a(format($$select issue_table_qr_token(%L, '70000000-0000-0000-0000-000000000001')$$, tests.val('shop_a'))),
  'ERR:22023',
  'issue_table_qr_token ปฏิเสธเมื่อโต๊ะปิดแล้ว'
);

-- จำลองร้านเก่าที่ยังมี 12 qr_menu_items ตัวอย่าง (is_sample = true) ก่อนทดสอบ clear_sample_data
update qr_menu_items
set is_sample = true
where shop_id = tests.val('shop_a')::uuid
  and id not in (
    '20000000-0000-0000-0000-000000000001',
    '20000000-0000-0000-0000-000000000002',
    '20000000-0000-0000-0000-000000000003'
  );

-- 66..67: clear_sample_data ลบ 12 qr_menu_items ตัวอย่างโดยไม่กระทบประวัติ qr_order_items
select tests.set_val('clear_a', tests.owner_a(format($$select clear_sample_data(%L)::text$$, tests.val('shop_a'))));
select is(
  (tests.val('clear_a')::jsonb ->> 'qr_menu_items')::int,
  12,
  'clear_sample_data ลบ qr_menu_items ตัวอย่างครบ 12 รายการ'
);
select is(
  (select count(*)::int from qr_order_items where shop_id = tests.val('shop_a')::uuid),
  2,
  'clear_sample_data ไม่กระทบประวัติ qr_order_items เดิม'
);

select * from finish();
rollback;
