-- รันด้วย: supabase test db
begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(19);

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
create function tests.device_a(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000d', true, p_sql) $$;
create function tests.device_b(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000e', true, p_sql) $$;

insert into auth.users (id, email, is_anonymous) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', false),
  ('00000000-0000-0000-0000-00000000000b', 'b@example.test', false),
  ('00000000-0000-0000-0000-00000000000d', null, true),
  ('00000000-0000-0000-0000-00000000000e', null, true);

create temp table ctx (key text primary key, val text);
create function tests.val(p_key text) returns text language sql as $$ select val from ctx where key = p_key $$;
create function tests.set_val(p_key text, p_val text) returns void language sql as
  $$ insert into ctx values (p_key, p_val) on conflict (key) do update set val = excluded.val $$;

select tests.set_val('shop', tests.owner_a($$select create_organization_with_shop('กิจการ A', 'ร้าน A', null, false, '00000', 'drink_stall', false)$$));
select tests.set_val('shop_b', tests.owner_b($$select create_organization_with_shop('กิจการ B', 'ร้าน B', null, false, '00000', 'drink_stall', false)$$));
select tests.device_a(format($$select shop_id from claim_device(%L)$$,
  tests.owner_a(format($$select pairing_code from create_device_pairing(%L, 'เครื่อง A')$$, tests.val('shop')))));
select tests.device_b(format($$select shop_id from claim_device(%L)$$,
  tests.owner_b(format($$select pairing_code from create_device_pairing(%L, 'เครื่อง B')$$, tests.val('shop_b')))));

insert into staff (id, shop_id, name, role) values
  ('10000000-0000-0000-0000-000000000001', tests.val('shop')::uuid, 'แคชเชียร์ A', 'cashier'),
  ('10000000-0000-0000-0000-000000000002', tests.val('shop')::uuid, 'ผู้จัดการ A', 'manager'),
  ('10000000-0000-0000-0000-000000000003', tests.val('shop')::uuid, 'เจ้าของ A', 'owner'),
  ('10000000-0000-0000-0000-000000000004', tests.val('shop_b')::uuid, 'ผู้จัดการ B', 'manager');

select x.* from (
  select tests.owner_a($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000001', '1111')$$),
         tests.owner_a($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000002', '2222')$$),
         tests.owner_a($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000003', '3333')$$),
         tests.owner_b($$select 1 from set_staff_pin('10000000-0000-0000-0000-000000000004', '4444')$$)
) x;

insert into addons (id, shop_id, name, category, price, cost, stock) values
  ('70000000-0000-0000-0000-000000000001', tests.val('shop')::uuid, 'ชาไทยเย็น', 'ชา', 4500, 1500, 10),
  ('70000000-0000-0000-0000-000000000002', tests.val('shop_b')::uuid, 'น้ำเปล่า B', 'เครื่องดื่ม', 1500, 500, 5);

create function tests.sign_in_a(p_staff text, p_pin text) returns void language sql as $$
  select tests.set_val('token', tests.device_a(format($f$select verify_staff_pin(%L, %L) ->> 'session_token'$f$, p_staff, p_pin)));
$$;
select tests.set_val('token_b', tests.device_b($$select verify_staff_pin('10000000-0000-0000-0000-000000000004', '4444') ->> 'session_token'$$));

-- 1-5: manager add +24 -> stock = 34 and audit_log recorded without cost
select tests.sign_in_a('10000000-0000-0000-0000-000000000002', '2222');
select is(
  tests.device_a(format($$select adjust_addon_stock(%L, '70000000-0000-0000-0000-000000000001', 'add', 24, ' รับเข้าเช้า ', '2026-11-27T03:00:00Z')$$, tests.val('token'))),
  '34',
  'ผู้จัดการรับเข้าสต็อก +24 สำเร็จ'
);
select is(
  (select stock from addons where id = '70000000-0000-0000-0000-000000000001'),
  34,
  'คอลัมน์ stock อัปเดตเป็น 34'
);
select is(
  (select count(*)::int from audit_log where shop_id = tests.val('shop')::uuid and action = 'adjust_addon_stock' and entity = 'addon' and entity_id = '70000000-0000-0000-0000-000000000001'),
  1,
  'บันทึก audit_log สำหรับการรับเข้า'
);
select is(
  (select jsonb_build_object(
      'old_stock', detail -> 'old_stock',
      'new_stock', detail -> 'new_stock',
      'delta', detail -> 'delta',
      'mode', detail -> 'mode',
      'note', detail -> 'note'
    )::text
   from audit_log
   where shop_id = tests.val('shop')::uuid and action = 'adjust_addon_stock'
   order by id desc limit 1),
  '{"mode": "add", "note": "รับเข้าเช้า", "delta": 24, "new_stock": 34, "old_stock": 10}',
  'audit_log เก็บ old_stock, new_stock, delta, mode และตัดช่องว่าง note ถูกต้อง'
);
select is(
  (select detail ? 'cost' from audit_log where shop_id = tests.val('shop')::uuid and action = 'adjust_addon_stock' order by id desc limit 1),
  false,
  'audit_log ไม่เก็บข้อมูล cost'
);

-- 6-8: owner set = 12 -> delta -22
select tests.sign_in_a('10000000-0000-0000-0000-000000000003', '3333');
select is(
  tests.device_a(format($$select adjust_addon_stock(%L, '70000000-0000-0000-0000-000000000001', 'set', 12, 'ตรวจนับจริง')$$, tests.val('token'))),
  '12',
  'เจ้าของปรับยอดเป็น 12 สำเร็จ'
);
select is(
  (select stock from addons where id = '70000000-0000-0000-0000-000000000001'),
  12,
  'คอลัมน์ stock อัปเดตเป็น 12'
);
select is(
  (select jsonb_build_object(
      'old_stock', detail -> 'old_stock',
      'new_stock', detail -> 'new_stock',
      'delta', detail -> 'delta',
      'mode', detail -> 'mode',
      'note', detail -> 'note'
    )::text
   from audit_log
   where shop_id = tests.val('shop')::uuid and action = 'adjust_addon_stock'
   order by id desc limit 1),
  '{"mode": "set", "note": "ตรวจนับจริง", "delta": -22, "new_stock": 12, "old_stock": 34}',
  'audit_log ของโหมด set บันทึก delta ติดลบถูกต้อง'
);

-- 9-10: manager set = 0 (allowed in set mode)
select tests.sign_in_a('10000000-0000-0000-0000-000000000002', '2222');
select is(
  tests.device_a(format($$select adjust_addon_stock(%L, '70000000-0000-0000-0000-000000000001', 'set', 0, 'หมดสต็อก')$$, tests.val('token'))),
  '0',
  'โหมด set ตั้งค่าเป็น 0 ได้'
);
select is(
  (select stock from addons where id = '70000000-0000-0000-0000-000000000001'),
  0,
  'คอลัมน์ stock เป็น 0'
);

-- 11: cashier blocked (42501)
select tests.sign_in_a('10000000-0000-0000-0000-000000000001', '1111');
select is(
  tests.device_a(format($$select adjust_addon_stock(%L, '70000000-0000-0000-0000-000000000001', 'add', 10)$$, tests.val('token'))),
  'ERR:42501',
  'แคชเชียร์ถูกบล็อกด้วย 42501'
);

-- 12: cross-shop blocked (22023)
select is(
  tests.device_b(format($$select adjust_addon_stock(%L, '70000000-0000-0000-0000-000000000001', 'add', 10)$$, tests.val('token_b'))),
  'ERR:22023',
  'ผู้จัดการร้านอื่นปรับสต็อกข้ามร้านไม่ได้'
);

-- 13-14: invalid token & owner without device auth blocked (42501)
select tests.sign_in_a('10000000-0000-0000-0000-000000000002', '2222');
select is(
  tests.device_a($$select adjust_addon_stock('wrong-token', '70000000-0000-0000-0000-000000000001', 'add', 10)$$),
  'ERR:42501',
  'token ผิดถูกบล็อกด้วย 42501'
);
select is(
  tests.owner_a(format($$select adjust_addon_stock(%L, '70000000-0000-0000-0000-000000000001', 'add', 10)$$, tests.val('token'))),
  'ERR:42501',
  'บัญชีเจ้าของใช้ token ของเครื่องไม่ได้'
);

-- 15-18: validation guards (22023)
select is(
  tests.device_a(format($$select adjust_addon_stock(%L, '70000000-0000-0000-0000-000000000001', 'sub', 5)$$, tests.val('token'))),
  'ERR:22023',
  'โหมดที่ไม่ใช่ add/set ถูกปฏิเสธ'
);
select is(
  tests.device_a(format($$select adjust_addon_stock(%L, '70000000-0000-0000-0000-000000000001', 'add', 0)$$, tests.val('token'))),
  'ERR:22023',
  'โหมด add ห้ามใส่จำนวน 0'
);
select is(
  tests.device_a(format($$select adjust_addon_stock(%L, '70000000-0000-0000-0000-000000000001', 'add', -5)$$, tests.val('token'))),
  'ERR:22023',
  'โหมด add ห้ามใส่จำนวนติดลบ'
);
select is(
  tests.device_a(format($$select adjust_addon_stock(%L, '70000000-0000-0000-0000-000000000001', 'set', -1)$$, tests.val('token'))),
  'ERR:22023',
  'โหมด set ห้ามใส่จำนวนติดลบ'
);

-- 19: stock & cost untouched after failed calls
select is(
  (select stock::text || '|' || cost::text from addons where id = '70000000-0000-0000-0000-000000000001'),
  '0|1500',
  'สต็อกและต้นทุนไม่เปลี่ยนแปลงหลังคำสั่งที่ถูกปฏิเสธ'
);

select * from finish();
rollback;
