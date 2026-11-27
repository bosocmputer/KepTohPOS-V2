-- รันด้วย: supabase test db
begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(8);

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
create function tests.device_a(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000d', true, p_sql) $$;

insert into auth.users (id, email, is_anonymous) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', false),
  ('00000000-0000-0000-0000-00000000000d', null, true);

create temp table ctx (key text primary key, val text);
create function tests.val(p_key text) returns text language sql as $$ select val from ctx where key = p_key $$;
create function tests.set_val(p_key text, p_val text) returns void language sql as
  $$ insert into ctx values (p_key, p_val) on conflict (key) do update set val = excluded.val $$;

select tests.set_val('shop', tests.owner_a(
  $$select create_organization_with_shop('กิจการโน้ต', 'ร้านโน้ต A', null, false, '00000', 'drink_stall', true)$$
));
select tests.device_a(format($$select shop_id from claim_device(%L)$$,
  tests.owner_a(format($$select pairing_code from create_device_pairing(%L, 'เครื่อง A')$$, tests.val('shop')))));

insert into staff (id, shop_id, name, role) values
  ('10000000-0000-0000-0000-000000000001', tests.val('shop')::uuid, 'แคชเชียร์ A', 'cashier');
select tests.owner_a($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000001', '1111')$$);
select tests.set_val('token', tests.device_a($$select verify_staff_pin('10000000-0000-0000-0000-000000000001', '1111') ->> 'session_token'$$));

select tests.device_a(format($$select 1 from open_shift(%L, '60000000-0000-0000-0000-000000000001', 100000, '2026-11-27T02:00:00Z')$$, tests.val('token')));
select tests.set_val('thai_tea', (select id::text from addons where shop_id = tests.val('shop')::uuid and name = 'ชาไทย'));
select tests.set_val('cash_a', (select id::text from payment_methods where shop_id = tests.val('shop')::uuid and type = 'cash' limit 1));

-- 1-2: sell_counter_bill saves trimmed Thai note and returns it in bill_json
select tests.set_val('b1_json', tests.device_a(format(
  $$select sell_counter_bill(%L, '80000000-0000-0000-0000-000000000001', %L::jsonb, %L, 5000, 4500, '2026-11-27T03:00:00Z')::text$$,
  tests.val('token'),
  jsonb_build_array(jsonb_build_object(
    'addon_id', tests.val('thai_tea'),
    'qty', 1,
    'note', '  แยกน้ำแข็ง ไม่ใส่ผัก  ',
    'modifiers', jsonb_build_array(
      jsonb_build_object('group_id', 'sweetness', 'option_id', 's50'),
      jsonb_build_object('group_id', 'serve_type', 'option_id', 'iced')
    )
  ))::text,
  tests.val('cash_a')
)));

select is(
  (select note from bill_lines where bill_id = '80000000-0000-0000-0000-000000000001'),
  'แยกน้ำแข็ง ไม่ใส่ผัก',
  'บันทึก bill_lines.note พร้อมตัดช่องว่างหัวท้ายสำเร็จ'
);
select is(
  (tests.val('b1_json')::jsonb -> 'lines' -> 0 ->> 'note'),
  'แยกน้ำแข็ง ไม่ใส่ผัก',
  'bill_json คืนค่า note ถูกต้อง'
);

-- 3: note > 120 chars gets truncated cleanly to 120 chars
select tests.device_a(format(
  $$select sell_counter_bill(%L, '80000000-0000-0000-0000-000000000002', %L::jsonb, %L, 5000, 4500, '2026-11-27T03:05:00Z')::text$$,
  tests.val('token'),
  jsonb_build_array(jsonb_build_object(
    'addon_id', tests.val('thai_tea'),
    'qty', 1,
    'note', repeat('ก', 135),
    'modifiers', jsonb_build_array(
      jsonb_build_object('group_id', 'sweetness', 'option_id', 's100'),
      jsonb_build_object('group_id', 'serve_type', 'option_id', 'iced')
    )
  ))::text,
  tests.val('cash_a')
));
select is(
  (select char_length(note) from bill_lines where bill_id = '80000000-0000-0000-0000-000000000002'),
  120,
  'note ที่ยาวเกิน 120 ตัวอักษรถูกตัดเหลือ 120 ตัวอักษร'
);

-- 4-5: omitting note stores '' (backward compatible), and same addon with two different notes saves 2 lines
select tests.set_val('b3_json', tests.device_a(format(
  $$select sell_counter_bill(%L, '80000000-0000-0000-0000-000000000003', %L::jsonb, %L, 10000, 9000, '2026-11-27T03:10:00Z')::text$$,
  tests.val('token'),
  jsonb_build_array(
    jsonb_build_object(
      'addon_id', tests.val('thai_tea'),
      'qty', 1,
      'modifiers', jsonb_build_array(
        jsonb_build_object('group_id', 'sweetness', 'option_id', 's100'),
        jsonb_build_object('group_id', 'serve_type', 'option_id', 'iced')
      )
    ),
    jsonb_build_object(
      'addon_id', tests.val('thai_tea'),
      'qty', 1,
      'note', 'แยกน้ำแข็ง',
      'modifiers', jsonb_build_array(
        jsonb_build_object('group_id', 'sweetness', 'option_id', 's100'),
        jsonb_build_object('group_id', 'serve_type', 'option_id', 'iced')
      )
    )
  )::text,
  tests.val('cash_a')
)));
select is(
  (select count(*)::int from bill_lines where bill_id = '80000000-0000-0000-0000-000000000003'),
  2,
  'เมนูเดียวกันต่างโน้ตบันทึกแยก 2 บรรทัดได้'
);
select is(
  (select note from bill_lines where bill_id = '80000000-0000-0000-0000-000000000003' and line_no = 1),
  '',
  'ไม่ส่ง note จะเก็บค่าว่าง "" (backward compatible)'
);
select is(
  (tests.val('b3_json')::jsonb -> 'lines' -> 1 ->> 'note'),
  'แยกน้ำแข็ง',
  'บรรทัดที่ 2 คืนโน้ต แยกน้ำแข็ง ถูกต้อง'
);

-- 7-8: column-level select grants: authenticated can read bill_lines.note, still blocked on bill_lines.cost
select is(
  tests.device_a($$select note from bill_lines where bill_id = '80000000-0000-0000-0000-000000000001' limit 1$$),
  'แยกน้ำแข็ง ไม่ใส่ผัก',
  'authenticated อ่าน bill_lines.note ได้'
);
select is(
  tests.device_a('select cost from bill_lines limit 1'),
  'ERR:42501',
  'authenticated ยังอ่าน bill_lines.cost ไม่ได้ (42501)'
);

select * from finish();
rollback;
