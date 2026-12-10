-- รันด้วย: supabase test db
begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(28);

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
create function tests.owner_b(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000b', false, p_sql) $$;
create function tests.device_a(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000d', true, p_sql) $$;

insert into auth.users (id, email, is_anonymous) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', false),
  ('00000000-0000-0000-0000-00000000000b', 'b@example.test', false),
  ('00000000-0000-0000-0000-00000000000d', null, true);

create temp table ctx (key text primary key, val text);
create function tests.val(p_key text) returns text language sql as $$ select val from ctx where key = p_key $$;
create function tests.set_val(p_key text, p_val text) returns void language sql as
  $$ insert into ctx values (p_key, p_val) on conflict (key) do update set val = excluded.val $$;

-- Setup shops & devices
select tests.set_val('shop_drink', tests.owner_a(
  $$select create_organization_with_shop('กิจการน้ำ BOM', 'ร้านน้ำ BOM', null, false, '00000', 'drink_stall', true)$$
));
select tests.set_val('shop_gen', tests.owner_a(
  $$select create_organization_with_shop('กิจการตามสั่ง BOM', 'ร้านตามสั่ง BOM', null, false, '00000', 'general_pos', true)$$
));
select tests.set_val('shop_b', tests.owner_b(
  $$select create_organization_with_shop('กิจการ B', 'ร้าน B', null, false, '00000', 'drink_stall', true)$$
));
select tests.device_a(format($$select shop_id from claim_device(%L)$$,
  tests.owner_a(format($$select pairing_code from create_device_pairing(%L, 'POS-A')$$, tests.val('shop_drink')))));

insert into staff (id, shop_id, name, role, can_view_costs) values
  ('10000000-0000-0000-0000-000000000001', tests.val('shop_drink')::uuid, 'แคชเชียร์', 'cashier', false),
  ('10000000-0000-0000-0000-000000000002', tests.val('shop_drink')::uuid, 'ผู้จัดการ', 'manager', true),
  ('10000000-0000-0000-0000-000000000003', tests.val('shop_drink')::uuid, 'เจ้าของ', 'owner', true);
select tests.owner_a($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000001', '1111')$$);
select tests.owner_a($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000002', '2222')$$);
select tests.owner_a($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000003', '3333')$$);

-- หมายเหตุ: 1 device มี staff_session เดียว จึงล็อกอินทีละคนก่อนใช้งาน
select tests.set_val('tok', tests.device_a($$select verify_staff_pin('10000000-0000-0000-0000-000000000001', '1111') ->> 'session_token'$$));
select tests.device_a(format($$select 1 from open_shift(%L, '60000000-0000-0000-0000-000000000001', 100000, '2026-11-27T02:00:00Z')$$, tests.val('tok')));

select tests.set_val('cash_a', (select id::text from payment_methods where shop_id = tests.val('shop_drink')::uuid and type = 'cash' limit 1));
select tests.set_val('thai_tea', (select id::text from addons where shop_id = tests.val('shop_drink')::uuid and name = 'ชาไทย'));
select tests.set_val('water_btl', (select id::text from addons where shop_id = tests.val('shop_drink')::uuid and name = 'น้ำดื่มขวด'));
select tests.set_val('ing_coffee', (select id::text from ingredients where shop_id = tests.val('shop_drink')::uuid and name = 'เมล็ดกาแฟคั่ว'));
select tests.set_val('ing_thai_tea', (select id::text from ingredients where shop_id = tests.val('shop_drink')::uuid and name = 'ผงชาไทย'));
select tests.set_val('ing_b_coffee', (select id::text from ingredients where shop_id = tests.val('shop_b')::uuid and name = 'เมล็ดกาแฟคั่ว'));
select tests.set_val('addon_b', (select id::text from addons where shop_id = tests.val('shop_b')::uuid and name = 'ชาไทย'));

insert into addons (id, shop_id, name, category, price, cost, stock, stock_mode) values
  ('70000000-0000-0000-0000-000000000001', tests.val('shop_drink')::uuid, 'เมนูสูตรว่าง', 'ชา', 3500, 1111, 20, 'recipe'),
  ('70000000-0000-0000-0000-000000000002', tests.val('shop_drink')::uuid, 'เมนูไม่นับสต็อก', 'ชา', 4000, 1200, 15, 'none');

-- 1..4: Column-level grants (stock_mode & cost_source readable; cost still blocked)
select is(
  tests.device_a(format($$select stock_mode from addons where id = %L$$, tests.val('thai_tea'))),
  'recipe',
  'authenticated อ่าน addons.stock_mode ได้'
);
select is(
  tests.device_a('select cost from addons limit 1'),
  'ERR:42501',
  'authenticated ยังอ่าน addons.cost ไม่ได้ (42501)'
);

-- ขายบิลแรกด้วย cashier (ชาไทย base 1490 + extra_shot 810 = 2300 satang)
select tests.set_val('b_recipe_id', '80000000-0000-0000-0000-000000000001');
select tests.device_a(format(
  $$select sell_counter_bill(%L, %L, %L::jsonb, %L, 6000, 5500, '2026-11-27T03:00:00Z')::text$$,
  tests.val('tok'),
  tests.val('b_recipe_id'),
  jsonb_build_array(jsonb_build_object(
    'addon_id', tests.val('thai_tea'),
    'qty', 1,
    'modifiers', jsonb_build_array(
      jsonb_build_object('group_id', 'sweetness', 'option_id', 's100'),
      jsonb_build_object('group_id', 'serve_type', 'option_id', 'iced'),
      jsonb_build_object('group_id', 'toppings', 'option_id', 'extra_shot')
    )
  ))::text,
  tests.val('cash_a')
));

select is(
  tests.device_a(format($$select cost_source from bill_lines where bill_id = %L$$, tests.val('b_recipe_id'))),
  'recipe',
  'authenticated อ่าน bill_lines.cost_source ได้'
);
select is(
  tests.device_a('select cost from bill_lines limit 1'),
  'ERR:42501',
  'authenticated ยังอ่าน bill_lines.cost ไม่ได้ (42501)'
);

-- 5: save_addon_recipe blocked for cashier
select is(
  tests.device_a(format(
    $$select save_addon_recipe(%L, %L, %L::jsonb)$$,
    tests.val('tok'),
    tests.val('thai_tea'),
    jsonb_build_array(jsonb_build_object('ingredient_id', tests.val('ing_thai_tea'), 'qty', 0.03))::text
  )),
  'ERR:42501',
  'cashier เรียก save_addon_recipe ไม่ได้ (42501)'
);

-- 6..7: manager calls save_addon_recipe + audit_log
select tests.set_val('tok', tests.device_a($$select verify_staff_pin('10000000-0000-0000-0000-000000000002', '2222') ->> 'session_token'$$));
select is(
  tests.device_a(format(
    $$select save_addon_recipe(%L, '70000000-0000-0000-0000-000000000002', %L::jsonb)::text$$,
    tests.val('tok'),
    jsonb_build_array(jsonb_build_object('ingredient_id', tests.val('ing_thai_tea'), 'qty', 0.02))::text
  )),
  '1',
  'manager เรียก save_addon_recipe สำเร็จและคืนจำนวนรายการที่บันทึก'
);
select is(
  (select count(*)::int from audit_log where shop_id = tests.val('shop_drink')::uuid and action = 'save_addon_recipe' and entity_id = '70000000-0000-0000-0000-000000000002'),
  1,
  'save_addon_recipe บันทึก audit_log สำเร็จ'
);

-- 8..11: owner validation, cross-shop guard, atomic replace/clear
select tests.set_val('tok', tests.device_a($$select verify_staff_pin('10000000-0000-0000-0000-000000000003', '3333') ->> 'session_token'$$));
select is(
  tests.device_a(format(
    $$select save_addon_recipe(%L, %L, '[]'::jsonb)$$,
    tests.val('tok'),
    tests.val('addon_b')
  )),
  'ERR:22023',
  'save_addon_recipe บล็อก addon ข้ามร้าน (22023)'
);
select is(
  tests.device_a(format(
    $$select save_addon_recipe(%L, '70000000-0000-0000-0000-000000000002', %L::jsonb)$$,
    tests.val('tok'),
    jsonb_build_array(jsonb_build_object('ingredient_id', tests.val('ing_b_coffee'), 'qty', 0.02))::text
  )),
  'ERR:22023',
  'save_addon_recipe บล็อก ingredient ข้ามร้าน (22023)'
);
select is(
  tests.device_a(format(
    $$select save_addon_recipe(%L, '70000000-0000-0000-0000-000000000002', %L::jsonb)$$,
    tests.val('tok'),
    jsonb_build_array(jsonb_build_object('ingredient_id', tests.val('ing_thai_tea'), 'qty', 0))::text
  )),
  'ERR:22023',
  'save_addon_recipe บล็อก qty <= 0 (22023)'
);
select is(
  tests.device_a(format(
    $$select save_addon_recipe(%L, '70000000-0000-0000-0000-000000000002', '[]'::jsonb)::text$$,
    tests.val('tok')
  )),
  '0',
  'owner เรียก save_addon_recipe ด้วย [] ล้างสูตรแบบ atomic สำเร็จ'
);

-- 12..14: sell_counter_bill on stock_mode = 'recipe' + extra_shot
select is(
  (select cost from bill_lines where bill_id = tests.val('b_recipe_id')::uuid),
  2300::bigint,
  'sell_counter_bill โหมด recipe + extra_shot คำนวณต้นทุนสูตร (1490 + 810 = 2300)'
);
select is(
  (select cost_source from bill_lines where bill_id = tests.val('b_recipe_id')::uuid),
  'recipe',
  'sell_counter_bill โหมด recipe ตั้ง cost_source = recipe'
);
select is(
  (select stock from addons where id = tests.val('thai_tea')::uuid),
  50,
  'sell_counter_bill โหมด recipe ไม่ลด addons.stock'
);

-- 15: sell_counter_bill on stock_mode = 'recipe' with NO recipe rows -> fallback to addons.cost & 'addon'
select tests.set_val('b_fallback_id', '80000000-0000-0000-0000-000000000002');
select tests.device_a(format(
  $$select sell_counter_bill(%L, %L, %L::jsonb, %L, 4000, 3500, '2026-11-27T03:10:00Z')::text$$,
  tests.val('tok'),
  tests.val('b_fallback_id'),
  jsonb_build_array(jsonb_build_object('addon_id', '70000000-0000-0000-0000-000000000001', 'qty', 1))::text,
  tests.val('cash_a')
));
select is(
  (select cost || ':' || cost_source from bill_lines where bill_id = tests.val('b_fallback_id')::uuid),
  '1111:addon',
  'recipe ที่ยังไม่ผูกสูตร fallback ไป addons.cost และ cost_source = addon'
);

-- 16..18: stock_mode = 'none' & 'tracked' + void_bill
select tests.set_val('b_mix_id', '80000000-0000-0000-0000-000000000003');
select tests.device_a(format(
  $$select sell_counter_bill(%L, %L, %L::jsonb, %L, 12000, 11000, '2026-11-27T03:20:00Z')::text$$,
  tests.val('tok'),
  tests.val('b_mix_id'),
  jsonb_build_array(
    jsonb_build_object('addon_id', '70000000-0000-0000-0000-000000000002', 'qty', 2),
    jsonb_build_object('addon_id', tests.val('water_btl'), 'qty', 2)
  )::text,
  tests.val('cash_a')
));
select is(
  (select stock from addons where id = '70000000-0000-0000-0000-000000000002'),
  15,
  'sell_counter_bill โหมด none ไม่ลด addons.stock'
);
select is(
  (select stock from addons where id = tests.val('water_btl')::uuid),
  22,
  'sell_counter_bill โหมด tracked ลด addons.stock จาก 24 เหลือ 22'
);

select tests.device_a(format($$select void_bill(%L, %L, 'ทดสอบคืนสต็อก', '2026-11-27T03:25:00Z')$$, tests.val('tok'), tests.val('b_mix_id')));
select tests.device_a(format($$select void_bill(%L, %L, 'ทดสอบสูตรไม่คืน', '2026-11-27T03:26:00Z')$$, tests.val('tok'), tests.val('b_recipe_id')));
select is(
  (select (select stock from addons where id = tests.val('water_btl')::uuid) || ':' ||
          (select stock from addons where id = '70000000-0000-0000-0000-000000000002') || ':' ||
          (select stock from addons where id = tests.val('thai_tea')::uuid)),
  '24:15:50',
  'void_bill คืนสต็อกเฉพาะ tracked (22->24) และไม่แตะ none/recipe'
);

-- 19: FK restrict on deleting ingredient referenced by addon_recipes
select is(
  tests.owner_a(format($$delete from ingredients where id = %L$$, tests.val('ing_coffee'))),
  'ERR:23503',
  'ลบวัตถุดิบที่ยังผูกใน addon_recipes ถูกบล็อกด้วย FK restrict (23503)'
);

-- 20..22: get_daily_sales_totals separates addon_cost vs recipe_cost (and null for cashier)
update addons set cost = 600 where id = tests.val('water_btl')::uuid;
select tests.set_val('b_totals_id', '80000000-0000-0000-0000-000000000004');
select tests.device_a(format(
  $$select sell_counter_bill(%L, %L, %L::jsonb, %L, 10000, 7500, '2026-11-27T04:00:00Z')::text$$,
  tests.val('tok'),
  tests.val('b_totals_id'),
  jsonb_build_array(
    jsonb_build_object(
      'addon_id', tests.val('thai_tea'),
      'qty', 1,
      'modifiers', jsonb_build_array(
        jsonb_build_object('group_id', 'sweetness', 'option_id', 's100'),
        jsonb_build_object('group_id', 'serve_type', 'option_id', 'iced')
      )
    ),
    jsonb_build_object('addon_id', tests.val('water_btl'), 'qty', 2)
  )::text,
  tests.val('cash_a')
));
-- รวมในวันที่ 2026-11-27 (non-voided): b_fallback_id (1111 addon) + b_totals_id (ชาไทย 1490 recipe + น้ำดื่ม 2*600=1200 addon)
select is(
  tests.owner_a(format(
    $$select addon_cost::text || ':' || recipe_cost::text from get_daily_sales_totals(%L, '2026-11-27', '2026-11-27')$$,
    tests.val('shop_drink')
  )),
  '2311:1490',
  'get_daily_sales_totals แยก addon_cost และ recipe_cost ถูกต้องสำหรับ owner'
);

select tests.set_val('tok', tests.device_a($$select verify_staff_pin('10000000-0000-0000-0000-000000000002', '2222') ->> 'session_token'$$));
select is(
  tests.device_a(format(
    $$select addon_cost::text || ':' || recipe_cost::text from get_daily_sales_totals(%L, '2026-11-27', '2026-11-27', %L)$$,
    tests.val('shop_drink'),
    tests.val('tok')
  )),
  '2311:1490',
  'get_daily_sales_totals คืน addon_cost และ recipe_cost ให้ผู้จัดการที่มีสิทธิ์'
);

select tests.set_val('tok', tests.device_a($$select verify_staff_pin('10000000-0000-0000-0000-000000000001', '1111') ->> 'session_token'$$));
select is(
  tests.device_a(format(
    $$select coalesce(addon_cost::text, 'NULL') || ':' || coalesce(recipe_cost::text, 'NULL') from get_daily_sales_totals(%L, '2026-11-27', '2026-11-27', %L)$$,
    tests.val('shop_drink'),
    tests.val('tok')
  )),
  'NULL:NULL',
  'get_daily_sales_totals ซ่อน addon_cost และ recipe_cost เป็น NULL สำหรับ cashier'
);

-- 23..27: seed_business_template checks (drink_stall & general_pos)
select is(
  (select count(*)::int from ingredients where shop_id = tests.val('shop_drink')::uuid)
  || ':' ||
  (select count(*)::int from initial_stock where shop_id = tests.val('shop_drink')::uuid),
  '8:8',
  'drink_stall seed วัตถุดิบ 8 รายการพร้อม initial_stock 8 รายการ'
);
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_drink')::uuid and stock_mode = 'recipe' and is_sample = false and id <> '70000000-0000-0000-0000-000000000001')
  || ':' ||
  (select count(*)::int from addons where shop_id = tests.val('shop_drink')::uuid and stock_mode = 'tracked' and name in ('น้ำดื่มขวด', 'ครัวซองต์เนยสด')),
  '8:2',
  'drink_stall seed เมนูชง recipe 8 รายการ + สินค้า tracked 2 รายการ'
);
select is(
  (select (modifier_groups -> 0 ->> 'default_option_id') || ':' || (modifier_groups -> 1 ->> 'default_option_id')
   from addons where id = tests.val('thai_tea')::uuid),
  's100:iced',
  'drink_stall ตั้ง default_option_id เป็น s100 และ iced'
);
select is(
  (select count(*)::int from addon_recipes where shop_id = tests.val('shop_drink')::uuid and modifier_option_id in ('extra_shot', 'boba')),
  16,
  'drink_stall seed สูตรตัวเลือกเสริม extra_shot และ boba ครบ 8 เมนู (16 แถว)'
);
select is(
  (select count(*)::int from addons where shop_id = tests.val('shop_gen')::uuid and stock_mode = 'none')
  || ':' ||
  (select count(*)::int from addons where shop_id = tests.val('shop_gen')::uuid and stock_mode = 'tracked'),
  '3:5',
  'general_pos seed อาหารทำสด 3 รายการเป็น none และเครื่องดื่ม/ขนม 5 รายการเป็น tracked'
);

-- 28: record_purchase updates BOM calc_addon_recipe_cost for sell_counter_bill
select tests.device_a(format(
  $$select record_purchase(%L, '90000000-0000-0000-0000-000000000001', '2026-11-28', null, '', %L::jsonb, '2026-11-28T01:00:00Z', false)$$,
  tests.val('tok'),
  jsonb_build_array(jsonb_build_object('ingredient_id', tests.val('ing_thai_tea'), 'qty', 2, 'total', 80000))::text
));
-- เดิม ผงชาไทย 22000 -> ใหม่ 40000 สตางค์/กก. => ส่วนต่าง 0.025 * 18000 = +450 สตางค์ (1490 -> 1940)
select tests.device_a(format(
  $$select sell_counter_bill(%L, '80000000-0000-0000-0000-000000000005', %L::jsonb, %L, 5000, 4500, '2026-11-28T02:00:00Z')::text$$,
  tests.val('tok'),
  jsonb_build_array(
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
));
select is(
  (select cost from bill_lines where bill_id = '80000000-0000-0000-0000-000000000005'),
  1940::bigint,
  'BOM cost บน sell_counter_bill อัปเดตตามราคาซื้อเข้าล่าสุดอัตโนมัติ'
);

select * from finish();
rollback;
