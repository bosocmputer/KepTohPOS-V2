-- รันด้วย: supabase test db
begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(32);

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
create function tests.guest(p_sql text) returns text language sql as
  $$ select tests.q('anon', null, false, p_sql) $$;

insert into auth.users (id, email, is_anonymous) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', false),
  ('00000000-0000-0000-0000-00000000000b', 'b@example.test', false),
  ('00000000-0000-0000-0000-00000000000d', null, true);

create temp table ctx (key text primary key, val text);
create function tests.val(p_key text) returns text language sql as $$ select val from ctx where key = p_key $$;
create function tests.set_val(p_key text, p_val text) returns void language sql as
  $$ insert into ctx values (p_key, p_val) on conflict (key) do update set val = excluded.val $$;

-- 1. Template image seeding for all 4 business types
select tests.set_val('shop_qr', tests.owner_a(
  $$select create_organization_with_shop('กิจการบุฟเฟต์ QR', 'ร้านชาบู QR', null, false, '00000', 'buffet_qr', true)$$
));
select tests.set_val('shop_drink', tests.owner_a(
  $$select create_organization_with_shop('กิจการน้ำ', 'ร้านชานม', null, false, '00000', 'drink_stall', true)$$
));
select tests.set_val('shop_gen', tests.owner_a(
  $$select create_organization_with_shop('กิจการตามสั่ง', 'ร้านอาหารตามสั่ง', null, false, '00000', 'general_pos', true)$$
));
select tests.set_val('shop_b', tests.owner_b(
  $$select create_organization_with_shop('กิจการร้าน B', 'ร้าน B', null, false, '00000', 'buffet_classic', true)$$
));

-- 1: buffet_qr addons seeded with template image_url
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_qr')::uuid and image_url like '/images/templates/%.webp'),
  3,
  'buffet_qr addons มี image_url ครบ 3 รายการ'
);
-- 2: buffet_qr qr_menu_items seeded with template image_url
select is(
  (select count(*)::int from qr_menu_items where shop_id = tests.val('shop_qr')::uuid and image_url like '/images/templates/%.webp'),
  12,
  'buffet_qr qr_menu_items มี image_url ครบ 12 รายการ'
);
-- 3: drink_stall addons seeded with template image_url (8 drinks + น้ำดื่มขวด)
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_drink')::uuid and image_url like '/images/templates/%.webp'),
  9,
  'drink_stall addons มี image_url 9 รายการ'
);
-- 4: general_pos addons seeded with template image_url
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_gen')::uuid and image_url like '/images/templates/%.webp'),
  8,
  'general_pos addons มี image_url ครบ 8 รายการ'
);
-- 5: spot check exact mapping
select is(
  (select image_url from addons where shop_id = tests.val('shop_drink')::uuid and name = 'ชาไทย'),
  '/images/templates/thai-tea.webp',
  'ชาไทย ผูกกับ /images/templates/thai-tea.webp'
);
-- 6: spot check exact mapping for qr_menu_items
select is(
  (select image_url from qr_menu_items where shop_id = tests.val('shop_qr')::uuid and name = 'น้ำจิ้มสุกี้/ซีฟู้ด'),
  '/images/templates/suki-seafood-sauce.webp',
  'น้ำจิ้มสุกี้/ซีฟู้ด ผูกกับ /images/templates/suki-seafood-sauce.webp'
);

-- 2. Column-level grants on addons (image_url & barcode readable, cost still blocked)
-- 7
select ok(
  tests.owner_a(format($$select image_url from addons where shop_id = %L and name = 'ชาไทย'$$, tests.val('shop_drink'))) = '/images/templates/thai-tea.webp',
  'authenticated อ่าน addons.image_url ได้'
);
-- 8: update barcode & read back
select is(
  tests.owner_a(format($$update addons set barcode = '8851234567890' where shop_id = %L and name = 'ชาไทย' returning barcode$$, tests.val('shop_drink'))),
  '8851234567890',
  'owner อัปเดตและอ่าน addons.barcode ได้'
);
-- 9: cost still hidden
select is(
  tests.owner_a(format($$select cost from addons where shop_id = %L limit 1$$, tests.val('shop_drink'))),
  'ERR:42501',
  'authenticated ยังคงห้าม SELECT addons.cost โดยตรง'
);
-- 10: anon still blocked
select is(
  tests.guest('select image_url from addons limit 1'),
  'ERR:42501',
  'anon ยังคงห้าม SELECT addons'
);
-- 11: partial index on addons(shop_id, barcode) exists
select ok(
  exists (
    select 1 from pg_indexes
    where schemaname = 'public' and tablename = 'addons' and indexname = 'addons_shop_barcode_idx'
  ),
  'มี partial index addons_shop_barcode_idx'
);

-- 3. get_qr_session_state returns image_url & settle_bill includes price_extra > 0
select tests.device_a(format($$select shop_id from claim_device(%L)$$,
  tests.owner_a(format($$select pairing_code from create_device_pairing(%L, 'เครื่อง QR')$$, tests.val('shop_qr')))));

insert into staff (id, shop_id, name, role) values
  ('10000000-0000-0000-0000-000000000001', tests.val('shop_qr')::uuid, 'แคชเชียร์ QR', 'cashier');
select tests.owner_a($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000001', '1111')$$);
select tests.set_val('cashier_qr', tests.device_a($$select verify_staff_pin('10000000-0000-0000-0000-000000000001', '1111') ->> 'session_token'$$));

select tests.set_val('table_qr', (select id::text from dining_tables where shop_id = tests.val('shop_qr')::uuid order by name limit 1));
select tests.set_val('pkg_std', (select id::text from packages where shop_id = tests.val('shop_qr')::uuid and name = 'บุฟเฟต์ 199฿'));
select tests.set_val('cash_method', (select id::text from payment_methods where shop_id = tests.val('shop_qr')::uuid and type = 'cash' limit 1));

-- เปิดกะก่อนขาย
select tests.device_a(format(
  $$select open_shift(%L, '30000000-0000-0000-0000-000000000001', 100000, %L)$$,
  tests.val('cashier_qr'), now()::text
));

-- เพิ่มเมนูพิเศษ price_extra = 8900 (89 บาท) และเมนูฟรี price_extra = 0
select tests.set_val('item_extra', tests.owner_a(format(
  $$insert into qr_menu_items (shop_id, category, name, price_extra, image_url, sort_order)
    values (%L, 'พิเศษ', 'เนื้อวากิว A5', 8900, '/images/templates/ribeye-beef-slice.webp', 99) returning id$$,
  tests.val('shop_qr')
)));
select tests.set_val('item_free', (select id::text from qr_menu_items where shop_id = tests.val('shop_qr')::uuid and name = 'สามชั้นสไลด์'));

-- เปิดโต๊ะ T01 แบบ after (ผู้ใหญ่ 2 คน = 39800 สตางค์)
select tests.device_a(format(
  $$select 1 from send_round(%L, '90000000-0000-0000-0000-000000000001', '70000000-0000-0000-0000-000000000001', %L, %L, 'after', 2, 0, 0, '{}'::jsonb, %L)$$,
  tests.val('cashier_qr'), tests.val('table_qr'), tests.val('pkg_std'), now()::text
));
select tests.set_val('qr_tok', tests.device_a(format(
  $$select issue_table_qr_token(%L, '70000000-0000-0000-0000-000000000001', false)$$,
  tests.val('shop_qr')
)));

-- 12: get_qr_session_state คืน image_url ใน menu_items
select is(
  tests.guest(format(
    $$select item ->> 'image_url'
      from jsonb_array_elements(get_qr_session_state(%L) -> 'menu_items') item
      where item ->> 'name' = 'สามชั้นสไลด์'$$,
    tests.val('qr_tok')
  )),
  '/images/templates/pork-belly-slice.webp',
  'get_qr_session_state คืน image_url ของเมนู QR ถูกต้อง'
);

-- ลูกค้าสั่งผ่าน QR รอบ 1: เนื้อวากิว A5 (8900) x 2 + สามชั้นสไลด์ (0) x 1
select tests.guest(format($$select 1 from update_qr_cart_item(%L, %L, 2, 'โต๊ะ 1')$$, tests.val('qr_tok'), tests.val('item_extra')));
select tests.guest(format($$select 1 from update_qr_cart_item(%L, %L, 1, 'โต๊ะ 1')$$, tests.val('qr_tok'), tests.val('item_free')));
select tests.set_val('qr_order_1', tests.guest(format($$select submit_qr_cart(%L, 'โต๊ะ 1', '') ->> 'id'$$, tests.val('qr_tok'))));

-- ลูกค้าสั่งผ่าน QR รอบ 2: เนื้อวากิว A5 (8900) x 1 แล้วพนักงานยกเลิกออเดอร์นี้ (ต้องไม่ถูกคิดเงิน)
select tests.guest(format($$select 1 from update_qr_cart_item(%L, %L, 1, 'โต๊ะ 1')$$, tests.val('qr_tok'), tests.val('item_extra')));
select tests.set_val('qr_order_cancelled', tests.guest(format($$select submit_qr_cart(%L, 'โต๊ะ 1', '') ->> 'id'$$, tests.val('qr_tok'))));
select tests.device_a(format($$select 1 from update_qr_order_status(%L, %L, 'cancelled')$$, tests.val('shop_qr'), tests.val('qr_order_cancelled')));

-- 13: settle_bill ต้องปฏิเสธหาก expected_total ไม่รวม price_extra (ส่งเฉพาะ 39800 ต้องได้ P0001)
select is(
  tests.device_a(format(
    $$select settle_bill(%L, 'b0000000-0000-0000-0000-000000000001', '70000000-0000-0000-0000-000000000001', %L, %L, 'after', 0, 0, 0, '{}'::jsonb, %L, 40000, 39800, %L) ->> 'id'$$,
    tests.val('cashier_qr'), tests.val('table_qr'), tests.val('pkg_std'), tests.val('cash_method'), now()::text
  )),
  'ERR:P0001',
  'settle_bill ปฏิเสธเมื่อ expected_total ไม่รวมยอด price_extra ของ QR'
);

-- 14: settle_bill รวมผู้ใหญ่ 2 (39800) + วากิว A5 x2 (17800) = 57600 (ไม่รวมรอบที่ cancelled และไม่รวมรายการฟรี)
select tests.set_val('bill_1_json', tests.device_a(format(
  $$select settle_bill(%L, 'b0000000-0000-0000-0000-000000000001', '70000000-0000-0000-0000-000000000001', %L, %L, 'after', 0, 0, 0, '{}'::jsonb, %L, 60000, 57600, %L)::text$$,
  tests.val('cashier_qr'), tests.val('table_qr'), tests.val('pkg_std'), tests.val('cash_method'), now()::text
)));

select is(
  (tests.val('bill_1_json')::jsonb ->> 'total')::bigint,
  57600::bigint,
  'settle_bill คำนวณยอดรวมบุฟเฟต์ + QR price_extra ถูกต้อง (576.00 บาท)'
);
-- 15: bill_lines มี snapshot ของ เนื้อวากิว A5 qty=2 price=8900 และจัดเป็น buffet
select is(
  (select count(*)::int from bill_lines
   where bill_id = 'b0000000-0000-0000-0000-000000000001'
     and type = 'buffet' and cost_source = 'buffet'
     and name = 'เนื้อวากิว A5' and qty = 2 and price = 8900),
  1,
  'bill_lines บันทึก snapshot ชื่อ จำนวน และราคา price_extra เป็น buffet ถูกต้อง'
);
-- 16: รายการ price_extra = 0 ไม่ถูกสร้างเป็น bill_line
select is(
  (select count(*)::int from bill_lines
   where bill_id = 'b0000000-0000-0000-0000-000000000001'
     and name = 'สามชั้นสไลด์'),
  0,
  'bill_lines ไม่สร้างรายการสำหรับเมนู QR ที่ price_extra = 0'
);
-- 17: qr_order ที่คิดเงินแล้วถูกผูก settled_bill_id กันคิดเงินซ้ำ
select is(
  (select settled_bill_id::text from qr_orders where id = tests.val('qr_order_1')::uuid),
  'b0000000-0000-0000-0000-000000000001',
  'qr_orders.settled_bill_id ถูกบันทึกหลัง settle_bill'
);
-- 18: qr_order ที่ถูกยกเลิกยังคง settled_bill_id เป็น null
select is(
  (select settled_bill_id from qr_orders where id = tests.val('qr_order_cancelled')::uuid),
  null::uuid,
  'qr_orders ที่ cancelled ไม่ถูกผูก settled_bill_id'
);
-- 19: เรียก settle_bill อีกรอบด้วย bill_id ใหม่ต้องไม่คิดเงิน QR ซ้ำ (ได้ order is empty = 22023)
select is(
  tests.device_a(format(
    $$select settle_bill(%L, 'b0000000-0000-0000-0000-000000000002', '70000000-0000-0000-0000-000000000001', %L, %L, 'after', 0, 0, 0, '{}'::jsonb, %L, 20000, 17800, %L) ->> 'id'$$,
    tests.val('cashier_qr'), tests.val('table_qr'), tests.val('pkg_std'), tests.val('cash_method'), now()::text
  )),
  'ERR:22023',
  'กันคิดเงินซ้ำ: settle_bill รอบถัดไปไม่ดึง qr_orders ที่ settled แล้วมาคิดอีก'
);
-- 20: สั่งเพิ่มเฉพาะ QR price_extra รอบใหม่บนโต๊ะเดิมแล้วคิดเงินเฉพาะยอด QR ได้ (8900)
select tests.guest(format($$select 1 from update_qr_cart_item(%L, %L, 1, 'โต๊ะ 1')$$, tests.val('qr_tok'), tests.val('item_extra')));
select tests.guest(format($$select 1 from submit_qr_cart(%L, 'โต๊ะ 1', '')$$, tests.val('qr_tok')));
select is(
  tests.device_a(format(
    $$select (settle_bill(%L, 'b0000000-0000-0000-0000-000000000003', '70000000-0000-0000-0000-000000000001', %L, %L, 'after', 0, 0, 0, '{}'::jsonb, %L, 10000, 8900, %L) ->> 'total')$$,
    tests.val('cashier_qr'), tests.val('table_qr'), tests.val('pkg_std'), tests.val('cash_method'), now()::text
  )),
  '8900',
  'settle_bill คิดเงินเฉพาะรายการ QR price_extra รอบใหม่ได้ถูกต้อง'
);
-- 21: void_bill บนบิลที่มี QR price_extra ต้องไม่ error (item_id เป็น UUID ไม่ใช่ null)
select is(
  tests.device_a(format(
    $$select void_bill(%L, 'b0000000-0000-0000-0000-000000000003', 'ทดสอบยกเลิกบิล QR', %L)::text$$,
    tests.val('cashier_qr'), now()::text
  )),
  'true',
  'void_bill บิลที่มีรายการ QR price_extra ทำงานได้โดยไม่ error'
);

-- 4. Storage bucket menu-images & RLS policies
-- 22: bucket exists with public=true, 1MB limit, allowed mime types
select is(
  (select public from storage.buckets where id = 'menu-images'),
  true,
  'bucket menu-images ถูกสร้างแบบ public read'
);
-- 23
select is(
  (select file_size_limit from storage.buckets where id = 'menu-images'),
  1048576::bigint,
  'bucket menu-images จำกัดขนาดไฟล์ 1048576 bytes'
);
-- 24
select is(
  (select allowed_mime_types from storage.buckets where id = 'menu-images'),
  array['image/webp', 'image/jpeg', 'image/png'],
  'bucket menu-images อนุญาตเฉพาะ image/webp, image/jpeg, image/png'
);

-- 25: owner_a สามารถอัปโหลดไฟล์เข้า folder ร้านตัวเองได้
select is(
  tests.owner_a(format(
    $$insert into storage.objects (bucket_id, name) values ('menu-images', %L) returning name$$,
    tests.val('shop_qr') || '/dish-1.webp'
  )),
  tests.val('shop_qr') || '/dish-1.webp',
  'owner_a INSERT รูปเข้า folder ร้านตัวเองใน menu-images ได้'
);
-- 26: owner_b ห้ามอัปโหลดเข้า folder ของร้าน A (ป้องกันข้ามร้าน)
select is(
  tests.owner_b(format(
    $$insert into storage.objects (bucket_id, name) values ('menu-images', %L) returning name$$,
    tests.val('shop_qr') || '/hack.webp'
  )),
  'ERR:42501',
  'owner_b ห้าม INSERT รูปเข้า folder ของร้าน A'
);
-- 27: owner_a ห้ามอัปโหลด path ที่ไม่ใช่ UUID ร้าน
select is(
  tests.owner_a($$insert into storage.objects (bucket_id, name) values ('menu-images', 'invalid-folder/x.webp') returning name$$),
  'ERR:42501',
  'ปฏิเสธ path ที่ folder แรกไม่ใช่ UUID ของร้าน'
);
-- 28: anon อ่านไฟล์ใน bucket menu-images ได้สาธารณะ
select is(
  tests.guest(format(
    $$select name from storage.objects where bucket_id = 'menu-images' and name = %L$$,
    tests.val('shop_qr') || '/dish-1.webp'
  )),
  tests.val('shop_qr') || '/dish-1.webp',
  'public/anon อ่านไฟล์ใน bucket menu-images ได้'
);
-- 29: owner_b ห้าม UPDATE รูปใน folder ของร้าน A (0 rows updated)
select is(
  tests.owner_b(format(
    $$with u as (update storage.objects set metadata = '{}'::jsonb where bucket_id = 'menu-images' and name = %L returning 1) select count(*)::text from u$$,
    tests.val('shop_qr') || '/dish-1.webp'
  )),
  '0',
  'owner_b ห้าม UPDATE รูปของร้าน A'
);
-- 30: owner_a ห้ามย้ายรูปจากร้านตัวเองไป folder ร้าน B
select is(
  tests.owner_a(format(
    $$update storage.objects set name = %L where bucket_id = 'menu-images' and name = %L returning name$$,
    tests.val('shop_b') || '/moved.webp',
    tests.val('shop_qr') || '/dish-1.webp'
  )),
  'ERR:42501',
  'owner_a ห้าม UPDATE ย้ายรูปข้ามไป folder ของร้าน B'
);
-- เปิด allow_delete_query เหมือนที่ Storage API ทำ เพื่อตรวจ RLS DELETE policy
set local storage.allow_delete_query = 'true';
-- 31: owner_b ห้ามลบไฟล์ใน folder ของร้าน A (0 rows deleted)
select is(
  tests.owner_b(format(
    $$with d as (delete from storage.objects where bucket_id = 'menu-images' and name = %L returning 1) select count(*)::text from d$$,
    tests.val('shop_qr') || '/dish-1.webp'
  )),
  '0',
  'owner_b ห้าม DELETE รูปของร้าน A'
);
-- 32: owner_a ลบไฟล์ใน folder ร้านตัวเองได้
select is(
  tests.owner_a(format(
    $$with d as (delete from storage.objects where bucket_id = 'menu-images' and name = %L returning 1) select count(*)::text from d$$,
    tests.val('shop_qr') || '/dish-1.webp'
  )),
  '1',
  'owner_a DELETE รูปใน folder ร้านตัวเองได้'
);

select * from finish();
rollback;
