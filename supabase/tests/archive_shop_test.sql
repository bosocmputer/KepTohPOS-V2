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
create function tests.manager_a(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000c', false, p_sql) $$;
create function tests.device_user(p_sql text) returns text language sql as
  $$ select tests.q('authenticated', '00000000-0000-0000-0000-00000000000d', true, p_sql) $$;

insert into auth.users (id, email, is_anonymous) values
  ('00000000-0000-0000-0000-00000000000a', 'owner_a@example.test', false),
  ('00000000-0000-0000-0000-00000000000b', 'owner_b@example.test', false),
  ('00000000-0000-0000-0000-00000000000c', 'manager_a@example.test', false),
  ('00000000-0000-0000-0000-00000000000d', null, true);

create temp table ctx (key text primary key, val text);
create function tests.val(p_key text) returns text language sql as $$ select val from ctx where key = p_key $$;
create function tests.set_val(p_key text, p_val text) returns void language sql as
  $$ insert into ctx values (p_key, p_val) on conflict (key) do update set val = excluded.val $$;

-- Setup shops for owner_a
select tests.set_val('shop_arch', tests.owner_a(
  $$select create_organization_with_shop('กิจการ A1', 'ร้านที่จะลบ', null, false, '00000', 'buffet_classic', true)$$
));
select tests.set_val('shop_guard', tests.owner_a(
  $$select create_organization_with_shop('กิจการ A2', 'ร้านเปิดกะ/โต๊ะ', null, false, '00000', 'buffet_classic', true)$$
));

-- Add manager membership on shop_arch's org
insert into public.memberships (user_id, org_id, shop_id, role)
select '00000000-0000-0000-0000-00000000000c'::uuid, s.org_id, s.id, 'manager'
from public.shops s where s.id = tests.val('shop_arch')::uuid;

-- Create paired device + pending pairing device on shop_arch
select tests.set_val('arch_dev_code', tests.owner_a(
  format($$select pairing_code from create_device_pairing(%L::uuid, 'เครื่อง 1')$$, tests.val('shop_arch'))
));
select tests.set_val('arch_dev_id', tests.device_user(
  format($$select device_id::text from claim_device(%L)$$, tests.val('arch_dev_code'))
));
select tests.owner_a(
  format($$select pairing_code from create_device_pairing(%L::uuid, 'เครื่องรอจับคู่')$$, tests.val('shop_arch'))
);

-- Insert historical closed shift and closed table_session on shop_arch
insert into public.shifts (id, shop_id, device_id, staff_id, opened_at, float_amount, closed_at, counted, closed_by)
values (
  '10000000-0000-0000-0000-000000000001',
  tests.val('shop_arch')::uuid,
  tests.val('arch_dev_id')::uuid,
  '10000000-0000-0000-0000-000000000099',
  now() - interval '2 hours',
  100000,
  now() - interval '1 hour',
  100000,
  'เจ้าของ'
);
insert into public.table_sessions (id, shop_id, table_id, package_id, opened_at, closed_at)
values (
  '20000000-0000-0000-0000-000000000001',
  tests.val('shop_arch')::uuid,
  (select id from public.dining_tables where shop_id = tests.val('shop_arch')::uuid limit 1),
  (select id from public.packages where shop_id = tests.val('shop_arch')::uuid limit 1),
  now() - interval '2 hours',
  now() - interval '1 hour'
);

-- 1..5: Authorization failures before archiving shop_arch
select is(
  tests.owner_b(format($$select archive_shop(%L::uuid)::text$$, tests.val('shop_arch'))),
  'ERR:42501',
  'เจ้าของกิจการอื่นเรียก archive_shop ข้ามร้านไม่ได้'
);
select is(
  tests.manager_a(format($$select archive_shop(%L::uuid)::text$$, tests.val('shop_arch'))),
  'ERR:42501',
  'ผู้จัดการ (manager) เรียก archive_shop ไม่ได้'
);
select is(
  tests.device_user(format($$select archive_shop(%L::uuid)::text$$, tests.val('shop_arch'))),
  'ERR:42501',
  'anonymous device เรียก archive_shop ไม่ได้'
);
select is(
  tests.q('anon', null, false, format($$select archive_shop(%L::uuid)::text$$, tests.val('shop_arch'))),
  'ERR:42501',
  'anon role เรียก archive_shop ไม่ได้'
);
select is(
  tests.owner_a($$select archive_shop('99999999-9999-9999-9999-999999999999'::uuid)::text$$),
  'ERR:42501',
  'shop_id ที่ไม่มีอยู่จริงถูกปฏิเสธด้วย 42501'
);

-- 6: Direct column update of archived_at is blocked by column grants
select is(
  tests.owner_a(format($$update public.shops set archived_at = now() where id = %L::uuid returning id::text$$, tests.val('shop_arch'))),
  'ERR:42501',
  'ไม่อนุญาตให้แก้ไข archived_at โดยตรงนอก RPC'
);

-- 7..12: Owner archives shop_arch successfully
select tests.owner_a(format($$select archive_shop(%L::uuid)$$, tests.val('shop_arch')));
select tests.set_val('first_archived_at', (select archived_at::text from public.shops where id = tests.val('shop_arch')::uuid));

select ok(
  tests.val('first_archived_at') is not null,
  'เจ้าของร้าน archive_shop สำเร็จและตั้ง archived_at'
);
select is(
  (select count(*)::int from public.devices where shop_id = tests.val('shop_arch')::uuid and (revoked_at is null or auth_user_id is not null)),
  0,
  'archive_shop revoke เครื่องทั้งหมดและล้าง auth_user_id เป็น null'
);
select is(
  (select count(*)::int from private.device_pairings dp join public.devices d on d.id = dp.device_id where d.shop_id = tests.val('shop_arch')::uuid),
  0,
  'archive_shop ลบ device_pairings ที่ค้างอยู่ของร้านนั้น'
);
select is(
  tests.owner_a($$select count(*)::text from public.shops where archived_at is null$$)::int,
  1,
  'ร้านที่ถูก archive ไม่ติดในการ query archived_at is null ของเจ้าของ'
);
select is(
  (select count(*)::int from public.shifts where shop_id = tests.val('shop_arch')::uuid),
  1,
  'ประวัติกะเดิมยังคงถูกเก็บไว้หลัง archive'
);

-- Idempotency: second call preserves archived_at
select tests.owner_a(format($$select archive_shop(%L::uuid)$$, tests.val('shop_arch')));
select is(
  (select archived_at::text from public.shops where id = tests.val('shop_arch')::uuid),
  tests.val('first_archived_at'),
  'เรียก archive_shop ซ้ำเป็น idempotent และคงค่า archived_at เดิม'
);

-- 13..17: Blocking on open shift and open table_session on shop_guard
select tests.set_val('guard_dev_code', tests.owner_a(
  format($$select pairing_code from create_device_pairing(%L::uuid, 'เครื่องเฝ้าระวัง')$$, tests.val('shop_guard'))
));
select tests.set_val('guard_dev_id', tests.device_user(
  format($$select device_id::text from claim_device(%L)$$, tests.val('guard_dev_code'))
));

insert into public.shifts (id, shop_id, device_id, staff_id, opened_at, float_amount)
values (
  '10000000-0000-0000-0000-000000000002',
  tests.val('shop_guard')::uuid,
  tests.val('guard_dev_id')::uuid,
  '10000000-0000-0000-0000-000000000099',
  now(),
  100000
);

select is(
  tests.owner_a(format($$select archive_shop(%L::uuid)::text$$, tests.val('shop_guard'))),
  'ERR:P0001',
  'บล็อก archive_shop เมื่อยังมีกะเปิดอยู่'
);
select ok(
  (select archived_at is null from public.shops where id = tests.val('shop_guard')::uuid)
  and (select revoked_at is null and auth_user_id is not null from public.devices where id = tests.val('guard_dev_id')::uuid),
  'เมื่อบล็อกเพราะกะเปิดอยู่ ร้านและเครื่องต้องไม่ถูกแก้ไข'
);

-- Close shift, then open a table_session
update public.shifts set closed_at = now(), counted = 100000 where id = '10000000-0000-0000-0000-000000000002';
insert into public.table_sessions (id, shop_id, table_id, package_id, opened_at)
values (
  '20000000-0000-0000-0000-000000000002',
  tests.val('shop_guard')::uuid,
  (select id from public.dining_tables where shop_id = tests.val('shop_guard')::uuid limit 1),
  (select id from public.packages where shop_id = tests.val('shop_guard')::uuid limit 1),
  now()
);

select is(
  tests.owner_a(format($$select archive_shop(%L::uuid)::text$$, tests.val('shop_guard'))),
  'ERR:P0001',
  'บล็อก archive_shop เมื่อยังมีโต๊ะเปิดอยู่'
);
select ok(
  (select archived_at is null from public.shops where id = tests.val('shop_guard')::uuid)
  and (select revoked_at is null and auth_user_id is not null from public.devices where id = tests.val('guard_dev_id')::uuid),
  'เมื่อบล็อกเพราะโต๊ะเปิดอยู่ ร้านและเครื่องต้องไม่ถูกแก้ไข'
);

-- Close table_session -> archive_shop now succeeds
update public.table_sessions set closed_at = now() where id = '20000000-0000-0000-0000-000000000002';
select tests.owner_a(format($$select archive_shop(%L::uuid)$$, tests.val('shop_guard')));
select ok(
  (select archived_at is not null from public.shops where id = tests.val('shop_guard')::uuid),
  'เมื่อปิดกะและปิดโต๊ะหมดแล้วสามารถ archive_shop ได้สำเร็จ'
);

select * from finish();
rollback;
