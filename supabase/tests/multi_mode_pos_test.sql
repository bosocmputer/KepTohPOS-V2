-- รันด้วย: supabase test db
begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(56);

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
  return 'ERR:' || sqlstate;
end;
$$;
create function tests.owner_a(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000a', false, p_sql) $$;
create function tests.owner_b(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000b', false, p_sql) $$;
create function tests.owner_c(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000c', false, p_sql) $$;
create function tests.device_a(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000d', true, p_sql) $$;
create function tests.device_b(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000e', true, p_sql) $$;

insert into auth.users (id, email, is_anonymous) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', false),
  ('00000000-0000-0000-0000-00000000000b', 'b@example.test', false),
  ('00000000-0000-0000-0000-00000000000c', 'c@example.test', false),
  ('00000000-0000-0000-0000-00000000000d', null, true),
  ('00000000-0000-0000-0000-00000000000e', null, true);

create temp table ctx (key text primary key, val text);
create function tests.val(p_key text) returns text language sql as $$ select val from ctx where key = p_key $$;
create function tests.set_val(p_key text, p_val text) returns void language sql as
  $$ insert into ctx values (p_key, p_val) on conflict (key) do update set val = excluded.val $$;

-- 1. create_organization_with_shop: drink_stall / buffet_classic (p_seed_template = true) / default false
select tests.set_val('shop_drink', tests.owner_a(
  $$select create_organization_with_shop('กิจการน้ำ', 'ร้านน้ำ A', null, false, '00000', 'drink_stall', true)$$
));
select tests.set_val('shop_buffet', tests.owner_b(
  $$select create_organization_with_shop('กิจการบุฟเฟต์', 'ร้านบุฟเฟต์ B', null, false, '00000', 'buffet_classic', true)$$
));
select tests.set_val('shop_empty', tests.owner_c(
  $$select create_organization_with_shop('กิจการว่าง', 'ร้านว่าง C', null, false, '00000', 'general_pos')$$
));

select is(
  (select business_type from shops where id = tests.val('shop_drink')::uuid),
  'drink_stall',
  'สร้างร้านโหมด drink_stall สำเร็จ'
);
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_drink')::uuid and not is_sample),
  10,
  'drink_stall สร้างเครื่องดื่มและสินค้าพร้อมขาย 10 รายการ (is_sample = false)'
);
select is(
  (select jsonb_array_length(modifier_groups) from addons where shop_id = tests.val('shop_drink')::uuid and name = 'ชาไทย'),
  3,
  'ชาไทยมี modifier_groups 3 กลุ่ม (ความหวาน/ประเภท/ท็อปปิ้ง)'
);
select is(
  (select count(*)::int from categories where shop_id = tests.val('shop_drink')::uuid and kind = 'addon' and name in ('ชา', 'กาแฟ', 'นม/โกโก้', 'โซดา')),
  4,
  'drink_stall สร้างหมวดหมู่เครื่องดื่มครบ 4 หมวด'
);

select is(
  (select count(*)::int from dining_tables where shop_id = tests.val('shop_buffet')::uuid and not is_sample),
  8,
  'buffet_classic สร้างโต๊ะพร้อมใช้งาน T01-T08 ครบ 8 โต๊ะ (is_sample = false)'
);
select is(
  (select count(*)::int from packages where shop_id = tests.val('shop_buffet')::uuid and not is_sample),
  2,
  'buffet_classic สร้างแพ็กเกจพร้อมขาย 2 รายการ (is_sample = false)'
);
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_buffet')::uuid and not is_sample),
  3,
  'buffet_classic สร้างเมนูเสริมพร้อมขาย 3 รายการ (is_sample = false)'
);

select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_empty')::uuid),
  0,
  'ไม่ส่ง p_seed_template (default false) ไม่สร้าง addon ตัวอย่าง'
);
select is(
  (select count(*)::int from packages where shop_id = tests.val('shop_empty')::uuid),
  0,
  'ไม่ส่ง p_seed_template (default false) ไม่สร้าง package ตัวอย่าง'
);
select is(
  (select count(*)::int from dining_tables where shop_id = tests.val('shop_empty')::uuid),
  0,
  'ไม่ส่ง p_seed_template (default false) ไม่สร้างโต๊ะตัวอย่าง'
);
select is(
  tests.owner_c(format($$select seed_business_template(%L, 'general_pos') ->> 'addons'$$, tests.val('shop_empty'))),
  '8',
  'seed_business_template เพิ่มเมนูตัวอย่าง general_pos 8 รายการได้'
);
select is(
  tests.owner_a(format($$select seed_business_template(%L, 'general_pos')$$, tests.val('shop_empty'))),
  'ERR:42501',
  'เจ้าของร้านอื่นเรียก seed_business_template ข้ามร้านไม่ได้'
);

-- ตรวจ column-level grant ของ shops: แก้ setup_guide_dismissed ได้ แต่แก้ business_type ตรงไม่ได้
select is(
  tests.owner_a(format($$with u as (update shops set setup_guide_dismissed = true where id = %L returning 1) select count(*) from u$$, tests.val('shop_drink'))),
  '1',
  'เจ้าของแก้ setup_guide_dismissed ตรงได้'
);
select is(
  tests.owner_a(format($$update shops set business_type = 'general_pos' where id = %L returning 1$$, tests.val('shop_drink'))),
  'ERR:42501',
  'ห้าม UPDATE shops.business_type โดยตรง (ต้องผ่าน RPC)'
);
select is(
  tests.owner_a(format($$update shops set general_pos_use_tables = true where id = %L returning 1$$, tests.val('shop_drink'))),
  'ERR:42501',
  'ห้าม UPDATE shops.general_pos_use_tables โดยตรง'
);

-- จับคู่เครื่อง & พนักงานสำหรับ shop_drink (device_a) และ shop_buffet (device_b)
select tests.device_a(format($$select shop_id from claim_device(%L)$$,
  tests.owner_a(format($$select pairing_code from create_device_pairing(%L, 'เครื่อง A')$$, tests.val('shop_drink')))));
select tests.device_b(format($$select shop_id from claim_device(%L)$$,
  tests.owner_b(format($$select pairing_code from create_device_pairing(%L, 'เครื่อง B')$$, tests.val('shop_buffet')))));

insert into staff (id, shop_id, name, role) values
  ('10000000-0000-0000-0000-000000000001', tests.val('shop_drink')::uuid, 'แคชเชียร์น้ำ', 'cashier'),
  ('10000000-0000-0000-0000-000000000002', tests.val('shop_drink')::uuid, 'ผู้จัดการน้ำ', 'manager'),
  ('10000000-0000-0000-0000-000000000003', tests.val('shop_buffet')::uuid, 'แคชเชียร์บุฟเฟต์', 'cashier');
select tests.owner_a($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000001', '1111')$$);
select tests.owner_a($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000002', '2222')$$);
select tests.owner_b($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000003', '3333')$$);

select tests.set_val('cashier_a', tests.device_a($$select verify_staff_pin('10000000-0000-0000-0000-000000000001', '1111') ->> 'session_token'$$));
select tests.set_val('cashier_b', tests.device_b($$select verify_staff_pin('10000000-0000-0000-0000-000000000003', '3333') ->> 'session_token'$$));

select tests.set_val('thai_tea', (select id::text from addons where shop_id = tests.val('shop_drink')::uuid and name = 'ชาไทย'));
select tests.set_val('green_tea', (select id::text from addons where shop_id = tests.val('shop_drink')::uuid and name = 'ชาเขียว'));
update addons set stock_mode = 'tracked' where id = tests.val('thai_tea')::uuid;
select tests.set_val('cash_a', (select id::text from payment_methods where shop_id = tests.val('shop_drink')::uuid and type = 'cash' limit 1));

-- ตรวจ column-level select grant ของ addons.modifier_groups บนเครื่อง POS (cost ยังอ่านไม่ได้)
select is(
  tests.device_a(format($$select jsonb_array_length(modifier_groups) from addons where id = %L$$, tests.val('thai_tea'))),
  '3',
  'เครื่อง POS อ่าน addons.modifier_groups ได้'
);
select is(
  tests.device_a('select cost from addons limit 1'),
  'ERR:42501',
  'เครื่อง POS ยังอ่าน addons.cost ไม่ได้'
);

-- 2. sell_counter_bill: ปฏิเสธเมื่อยังไม่เปิดกะ
select is(
  tests.device_a(format(
    $$select sell_counter_bill(%L, '80000000-0000-0000-0000-000000000001', %L::jsonb, %L, 10000, 5500, '2026-11-26T04:00:00Z')$$,
    tests.val('cashier_a'),
    jsonb_build_array(jsonb_build_object(
      'addon_id', tests.val('thai_tea'),
      'qty', 1,
      'modifiers', jsonb_build_array(
        jsonb_build_object('group_id', 'sweetness', 'option_id', 's50'),
        jsonb_build_object('group_id', 'serve_type', 'option_id', 'blended'),
        jsonb_build_object('group_id', 'toppings', 'option_id', 'boba')
      )
    ))::text,
    tests.val('cash_a')
  )),
  'ERR:22023',
  'sell_counter_bill ปฏิเสธเมื่อไม่มีกะเปิด'
);

-- เปิดกะที่ shop_drink
select tests.device_a(format($$select 1 from open_shift(%L, '60000000-0000-0000-0000-000000000001', 100000, '2026-11-26T02:00:00Z')$$, tests.val('cashier_a')));

-- ปฏิเสธเมื่อขาด required modifier (ไม่มี serve_type)
select is(
  tests.device_a(format(
    $$select sell_counter_bill(%L, '80000000-0000-0000-0000-000000000002', %L::jsonb, %L, 10000, 4500, '2026-11-26T04:00:00Z')$$,
    tests.val('cashier_a'),
    jsonb_build_array(jsonb_build_object(
      'addon_id', tests.val('thai_tea'),
      'qty', 1,
      'modifiers', jsonb_build_array(
        jsonb_build_object('group_id', 'sweetness', 'option_id', 's50')
      )
    ))::text,
    tests.val('cash_a')
  )),
  'ERR:22023',
  'sell_counter_bill ปฏิเสธเมื่อขาด required modifier'
);

-- ปฏิเสธเมื่อส่งหลายตัวเลือกในกลุ่ม multi=false
select is(
  tests.device_a(format(
    $$select sell_counter_bill(%L, '80000000-0000-0000-0000-000000000003', %L::jsonb, %L, 10000, 4500, '2026-11-26T04:00:00Z')$$,
    tests.val('cashier_a'),
    jsonb_build_array(jsonb_build_object(
      'addon_id', tests.val('thai_tea'),
      'qty', 1,
      'modifiers', jsonb_build_array(
        jsonb_build_object('group_id', 'sweetness', 'option_id', 's50'),
        jsonb_build_object('group_id', 'sweetness', 'option_id', 's100'),
        jsonb_build_object('group_id', 'serve_type', 'option_id', 'iced')
      )
    ))::text,
    tests.val('cash_a')
  )),
  'ERR:22023',
  'sell_counter_bill ปฏิเสธเมื่อเลือกเกิน 1 ในกลุ่ม multi=false'
);

-- ตั้ง VAT excluded 7% + rounding down บน shop_drink เพื่อตรวจ VAT + rounding + discount
update organizations set vat_registered = true where id = (select org_id from shops where id = tests.val('shop_drink')::uuid);
update shops set vat_mode = 'excluded', vat_rate = 7, rounding = 'down' where id = tests.val('shop_drink')::uuid;

-- รายการบิลที่ 1:
-- บรรทัด 1: ชาไทย (4500) + ปั่น (+500) + ไข่มุก (+500) + เพิ่มช็อต (+1000) = 6500 x 2 = 13000
-- บรรทัด 2: ชาไทย (4500) + เย็น (+0) = 4500 x 1 = 4500
-- subtotal = 17500, discount = 1000 -> net = 16500
-- VAT 7% excluded: 16500 * 7 / 100 = 1155 -> 17655 -> round down to 17600 (rounding = -55, vat recalc = round(17600*7/107) = 1151)

-- ปฏิเสธเมื่อ discount > subtotal
select is(
  tests.device_a(format(
    $$select sell_counter_bill(%L, '80000000-0000-0000-0000-000000000004', %L::jsonb, %L, 20000, 0, '2026-11-26T04:00:00Z', 18000)$$,
    tests.val('cashier_a'),
    jsonb_build_array(
      jsonb_build_object(
        'addon_id', tests.val('thai_tea'),
        'qty', 2,
        'modifiers', jsonb_build_array(
          jsonb_build_object('group_id', 'sweetness', 'option_id', 's50'),
          jsonb_build_object('group_id', 'serve_type', 'option_id', 'blended'),
          jsonb_build_object('group_id', 'toppings', 'option_id', 'boba'),
          jsonb_build_object('group_id', 'toppings', 'option_id', 'extra_shot')
        )
      ),
      jsonb_build_object(
        'addon_id', tests.val('thai_tea'),
        'qty', 1,
        'modifiers', jsonb_build_array(
          jsonb_build_object('group_id', 'sweetness', 'option_id', 's100'),
          jsonb_build_object('group_id', 'serve_type', 'option_id', 'iced')
        )
      )
    )::text,
    tests.val('cash_a')
  )),
  'ERR:22023',
  'sell_counter_bill ปฏิเสธเมื่อส่วนลดมากกว่ายอดรวม'
);

-- ปฏิเสธเมื่อ received < total (17500 < 17600)
select is(
  tests.device_a(format(
    $$select sell_counter_bill(%L, '80000000-0000-0000-0000-000000000005', %L::jsonb, %L, 17500, 17600, '2026-11-26T04:00:00Z', 1000)$$,
    tests.val('cashier_a'),
    jsonb_build_array(
      jsonb_build_object(
        'addon_id', tests.val('thai_tea'),
        'qty', 2,
        'modifiers', jsonb_build_array(
          jsonb_build_object('group_id', 'sweetness', 'option_id', 's50'),
          jsonb_build_object('group_id', 'serve_type', 'option_id', 'blended'),
          jsonb_build_object('group_id', 'toppings', 'option_id', 'boba'),
          jsonb_build_object('group_id', 'toppings', 'option_id', 'extra_shot')
        )
      ),
      jsonb_build_object(
        'addon_id', tests.val('thai_tea'),
        'qty', 1,
        'modifiers', jsonb_build_array(
          jsonb_build_object('group_id', 'sweetness', 'option_id', 's100'),
          jsonb_build_object('group_id', 'serve_type', 'option_id', 'iced')
        )
      )
    )::text,
    tests.val('cash_a')
  )),
  'ERR:22023',
  'sell_counter_bill ปฏิเสธเมื่อเงินรับน้อยกว่ายอดสุทธิ'
);

-- ปฏิเสธเมื่อ expected_total ไม่ตรงกับที่เซิร์ฟเวอร์คำนวณ
select is(
  tests.device_a(format(
    $$select sell_counter_bill(%L, '80000000-0000-0000-0000-000000000006', %L::jsonb, %L, 20000, 17500, '2026-11-26T04:00:00Z', 1000)$$,
    tests.val('cashier_a'),
    jsonb_build_array(
      jsonb_build_object(
        'addon_id', tests.val('thai_tea'),
        'qty', 2,
        'modifiers', jsonb_build_array(
          jsonb_build_object('group_id', 'sweetness', 'option_id', 's50'),
          jsonb_build_object('group_id', 'serve_type', 'option_id', 'blended'),
          jsonb_build_object('group_id', 'toppings', 'option_id', 'boba'),
          jsonb_build_object('group_id', 'toppings', 'option_id', 'extra_shot')
        )
      ),
      jsonb_build_object(
        'addon_id', tests.val('thai_tea'),
        'qty', 1,
        'modifiers', jsonb_build_array(
          jsonb_build_object('group_id', 'sweetness', 'option_id', 's100'),
          jsonb_build_object('group_id', 'serve_type', 'option_id', 'iced')
        )
      )
    )::text,
    tests.val('cash_a')
  )),
  'ERR:P0001',
  'sell_counter_bill ปฏิเสธเมื่อ expected_total ไม่ตรง'
);

-- ขายบิลที่ 1 สำเร็จ
select tests.set_val('bill1', tests.device_a(format(
  $$select sell_counter_bill(%L, '80000000-0000-0000-0000-000000000010', %L::jsonb, %L, 20000, 17600, '2026-11-26T04:00:00Z', 1000)::text$$,
  tests.val('cashier_a'),
  jsonb_build_array(
    jsonb_build_object(
      'addon_id', tests.val('thai_tea'),
      'qty', 2,
      'modifiers', jsonb_build_array(
        jsonb_build_object('group_id', 'sweetness', 'option_id', 's50'),
        jsonb_build_object('group_id', 'serve_type', 'option_id', 'blended'),
        jsonb_build_object('group_id', 'toppings', 'option_id', 'boba'),
        jsonb_build_object('group_id', 'toppings', 'option_id', 'extra_shot')
      )
    ),
    jsonb_build_object(
      'addon_id', tests.val('thai_tea'),
      'qty', 1,
      'modifiers', jsonb_build_array(
        jsonb_build_object('group_id', 'sweetness', 'option_id', 's100'),
        jsonb_build_object('group_id', 'serve_type', 'option_id', 'iced')
      )
    )
  )::text,
  tests.val('cash_a')
)));

select is((tests.val('bill1')::jsonb ->> 'subtotal')::bigint, 17500::bigint, 'บิล 1: subtotal รวมราคา modifier ถูกต้อง');
select is((tests.val('bill1')::jsonb ->> 'discount')::bigint, 1000::bigint, 'บิล 1: discount 10 บาท (1000 สตางค์)');
select is((tests.val('bill1')::jsonb ->> 'vat')::bigint, 1151::bigint, 'บิล 1: VAT คำนวณหลังหักส่วนลดและปัดลง');
select is((tests.val('bill1')::jsonb ->> 'rounding')::bigint, -55::bigint, 'บิล 1: rounding -55 สตางค์');
select is((tests.val('bill1')::jsonb ->> 'total')::bigint, 17600::bigint, 'บิล 1: total = 17600');
select is((tests.val('bill1')::jsonb ->> 'change_amount')::bigint, 2400::bigint, 'บิล 1: เงินทอน = 2400');
select is((tests.val('bill1')::jsonb ->> 'queue_no')::int, 1, 'บิล 1: drink_stall ได้เลขคิวรายวัน = 1');
select is((tests.val('bill1')::jsonb ->> 'table_name'), 'หน้าร้าน', 'บิล 1: table_name = หน้าร้าน');
select is(
  jsonb_array_length((tests.val('bill1')::jsonb -> 'lines' -> 0 -> 'modifiers')),
  4,
  'บิล 1: snapshot modifiers ใน bill_lines ครบ 4 รายการ'
);
select is(
  (select stock from addons where id = tests.val('thai_tea')::uuid),
  47,
  'บิล 1: ตัดสต็อกรวมจาก 2 บรรทัดของชาไทย (50 - 2 - 1 = 47)'
);

-- ตรวจ column-level select grant ของ bill_lines.modifiers บนเครื่อง POS
select is(
  tests.device_a($$select jsonb_array_length(modifiers) from bill_lines where bill_id = '80000000-0000-0000-0000-000000000010' and line_no = 1$$),
  '4',
  'เครื่อง POS อ่าน bill_lines.modifiers ได้'
);

-- Idempotency: ส่ง bill_id ซ้ำต้องได้บิลเดิมและไม่ตัดสต็อกซ้ำ
select tests.set_val('bill1_dup', tests.device_a(format(
  $$select sell_counter_bill(%L, '80000000-0000-0000-0000-000000000010', %L::jsonb, %L, 20000, 17600, '2026-11-26T04:00:00Z', 1000)::text$$,
  tests.val('cashier_a'),
  jsonb_build_array(jsonb_build_object(
    'addon_id', tests.val('thai_tea'),
    'qty', 1,
    'modifiers', jsonb_build_array(
      jsonb_build_object('group_id', 'sweetness', 'option_id', 's50'),
      jsonb_build_object('group_id', 'serve_type', 'option_id', 'iced')
    )
  ))::text,
  tests.val('cash_a')
)));
select is((tests.val('bill1_dup')::jsonb ->> 'no'), (tests.val('bill1')::jsonb ->> 'no'), 'ส่ง bill_id ซ้ำได้เลขบิลเดิม');
select is((select stock from addons where id = tests.val('thai_tea')::uuid), 47, 'ส่ง bill_id ซ้ำไม่ตัดสต็อกซ้ำ');

-- ขายบิลที่ 2 ในวันเดียวกัน -> queue_no = 2
-- ชาเขียว 4500 + เย็น 0 = 4500; VAT 7% excluded -> 4815 -> rounding down -> 4800
select tests.set_val('bill2', tests.device_a(format(
  $$select sell_counter_bill(%L, '80000000-0000-0000-0000-000000000011', %L::jsonb, %L, 5000, 4800, '2026-11-26T04:05:00Z')::text$$,
  tests.val('cashier_a'),
  jsonb_build_array(jsonb_build_object(
    'addon_id', tests.val('green_tea'),
    'qty', 1,
    'modifiers', jsonb_build_array(
      jsonb_build_object('group_id', 'sweetness', 'option_id', 's75'),
      jsonb_build_object('group_id', 'serve_type', 'option_id', 'iced')
    )
  ))::text,
  tests.val('cash_a')
)));
select is((tests.val('bill2')::jsonb ->> 'queue_no')::int, 2, 'บิล 2 วันเดียวกันได้เลขคิว = 2');

-- void_bill บนบิลหน้าร้านที่มี addon_id ซ้ำ 2 บรรทัด: แคชเชียร์ยกเลิกไม่ได้, ผู้จัดการยกเลิกได้และคืนสต็อกครบ 3 ชิ้น
select is(
  tests.device_a(format($$select void_bill(%L, '80000000-0000-0000-0000-000000000010', 'ลูกค้าเปลี่ยนใจ', '2026-11-26T04:10:00Z')$$, tests.val('cashier_a'))),
  'ERR:42501',
  'แคชเชียร์ยกเลิกบิลหน้าร้านไม่ได้'
);
-- สลับเซสชันบนเครื่อง A เป็นผู้จัดการ (1 เครื่องมี 1 active staff session)
select tests.set_val('manager_a', tests.device_a($$select verify_staff_pin('10000000-0000-0000-0000-000000000002', '2222') ->> 'session_token'$$));
select is(
  tests.device_a(format($$select void_bill(%L, '80000000-0000-0000-0000-000000000010', 'ลูกค้าเปลี่ยนใจ', '2026-11-26T04:10:00Z')$$, tests.val('manager_a'))),
  'true',
  'ผู้จัดการยกเลิกบิลหน้าร้านได้'
);
select is(
  (select stock from addons where id = tests.val('thai_tea')::uuid),
  50,
  'void_bill คืนสต็อกรวมจาก 2 บรรทัดของชาไทยครบ (47 + 3 = 50)'
);

-- 3. update_shop_business_type
-- บล็อกเมื่อกะยังเปิดอยู่ที่ shop_drink
select is(
  tests.owner_a(format($$select update_shop_business_type(%L, 'general_pos', true)$$, tests.val('shop_drink'))),
  'ERR:22023',
  'update_shop_business_type บล็อกเมื่อยังมีกะเปิดอยู่'
);

-- ปิดกะที่ shop_drink แล้วเปลี่ยนโหมดสำเร็จ
select tests.device_a(format($$select 1 from close_shift(%L, '60000000-0000-0000-0000-000000000001', 104800, '2026-11-26T10:00:00Z')$$, tests.val('manager_a')));
select is(
  tests.owner_a(format($$select update_shop_business_type(%L, 'general_pos', true)::text$$, tests.val('shop_drink'))),
  '{"business_type": "general_pos", "general_pos_use_tables": true}',
  'update_shop_business_type เปลี่ยนโหมดได้เมื่อปิดกะและไม่มีโต๊ะเปิด'
);
select is(
  (select business_type || ':' || general_pos_use_tables::text from shops where id = tests.val('shop_drink')::uuid),
  'general_pos:true',
  'shops อัปเดต business_type และ general_pos_use_tables จริง'
);

-- บล็อกคนนอก/เครื่อง POS
select is(
  tests.owner_b(format($$select update_shop_business_type(%L, 'drink_stall', false)$$, tests.val('shop_drink'))),
  'ERR:42501',
  'เจ้าของร้านอื่นเปลี่ยน business_type ข้ามร้านไม่ได้'
);
select is(
  tests.device_a(format($$select update_shop_business_type(%L, 'drink_stall', false)$$, tests.val('shop_drink'))),
  'ERR:42501',
  'เครื่อง POS เปลี่ยน business_type ไม่ได้'
);

-- จำลองร้านเก่าที่ยังมีข้อมูลตัวอย่าง (is_sample = true) ก่อนตรวจ guard + clear_sample_data
update dining_tables set is_sample = true where shop_id = tests.val('shop_buffet')::uuid;
update packages set is_sample = true where shop_id = tests.val('shop_buffet')::uuid;
update addons set is_sample = true where shop_id = tests.val('shop_buffet')::uuid;
update addons set is_sample = true where shop_id = tests.val('shop_drink')::uuid;

-- บล็อกเมื่อมีโต๊ะเปิดอยู่ที่ shop_buffet (แม้ยังไม่มีกะเปิด)
select tests.set_val('sample_table_b', (select id::text from dining_tables where shop_id = tests.val('shop_buffet')::uuid and is_sample order by name limit 1));
select tests.set_val('sample_pkg_b', (select id::text from packages where shop_id = tests.val('shop_buffet')::uuid and is_sample order by name limit 1));
select tests.device_b(format(
  $$select 1 from send_round(%L, '90000000-0000-0000-0000-000000000001', '70000000-0000-0000-0000-000000000001', %L, %L, 'after', 2, 0, 0, '{}'::jsonb, '2026-11-26T05:00:00Z')$$,
  tests.val('cashier_b'), tests.val('sample_table_b'), tests.val('sample_pkg_b')
));

select is(
  tests.owner_b(format($$select update_shop_business_type(%L, 'general_pos', false)$$, tests.val('shop_buffet'))),
  'ERR:22023',
  'update_shop_business_type บล็อกเมื่อยังมีโต๊ะเปิดอยู่'
);

-- 4. clear_sample_data
-- บล็อกเมื่อโต๊ะตัวอย่างถูกเปิดใช้งานอยู่
select is(
  tests.owner_b(format($$select clear_sample_data(%L)$$, tests.val('shop_buffet'))),
  'ERR:22023',
  'clear_sample_data บล็อกเมื่อโต๊ะ/แพ็กเกจตัวอย่างกำลังเปิดอยู่'
);
select is(
  tests.owner_a(format($$select clear_sample_data(%L)$$, tests.val('shop_buffet'))),
  'ERR:42501',
  'เจ้าของร้านอื่นลบข้อมูลตัวอย่างข้ามร้านไม่ได้'
);

-- เพิ่มข้อมูลจริง (is_sample = false) ที่ shop_buffet เพื่อยืนยันว่าจะไม่ถูกลบ
insert into addons (shop_id, name, category, price, cost, stock, is_sample)
values (tests.val('shop_buffet')::uuid, 'เมนูจริงของร้าน', 'เครื่องดื่ม', 5000, 2000, 10, false);

-- ปิดโต๊ะที่ shop_buffet (ยกเลิกโต๊ะ) -> โต๊ะ T01 มีประวัติ table_sessions อ้างอยู่จึงต้องปลด is_sample แทนลบ, ส่วนอีก 7 โต๊ะถูกลบ
select tests.device_b(format($$select 1 from cancel_table(%L, '70000000-0000-0000-0000-000000000001', '2026-11-26T05:10:00Z')$$, tests.val('cashier_b')));

select tests.set_val('clear_b', tests.owner_b(format($$select clear_sample_data(%L)::text$$, tests.val('shop_buffet'))));
select is((tests.val('clear_b')::jsonb ->> 'addons')::int, 3, 'clear_sample_data ลบ addon ตัวอย่าง 3 รายการ');
select is((tests.val('clear_b')::jsonb ->> 'packages')::int, 2, 'clear_sample_data ลบแพ็กเกจตัวอย่าง 2 รายการ');
select is((tests.val('clear_b')::jsonb ->> 'tables')::int, 7, 'clear_sample_data ลบโต๊ะตัวอย่างที่ไม่มีประวัติ 7 โต๊ะ');
select is(
  (select is_sample from dining_tables where id = tests.val('sample_table_b')::uuid),
  false,
  'โต๊ะตัวอย่างที่เคยมีประวัติ table_sessions ถูกปลดธง is_sample แทนการลบ (ไม่ชน FK)'
);
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_buffet')::uuid and name = 'เมนูจริงของร้าน'),
  1,
  'clear_sample_data ไม่ลบเมนูจริง (is_sample = false)'
);

-- ลบข้อมูลตัวอย่างของ shop_drink หลังมีบิลขายแล้ว: bills และ bill_lines ต้องอยู่ครบไม่แตะต้อง
select tests.set_val('clear_a', tests.owner_a(format($$select clear_sample_data(%L)::text$$, tests.val('shop_drink'))));
select is((tests.val('clear_a')::jsonb ->> 'addons')::int, 10, 'clear_sample_data ลบเครื่องดื่มและสินค้าตัวอย่าง 10 รายการ');
select is(
  (select count(*)::int from bills where shop_id = tests.val('shop_drink')::uuid),
  2,
  'clear_sample_data ไม่แตะต้อง bills เดิม'
);
select is(
  (select count(*)::int from bill_lines where shop_id = tests.val('shop_drink')::uuid),
  3,
  'clear_sample_data ไม่แตะต้อง bill_lines เดิม'
);

select * from finish();
rollback;
