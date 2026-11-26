-- Soft-delete (archive) a shop safely by organization owner only
alter table public.shops
  add column if not exists archived_at timestamptz default null;

create index if not exists shops_active_org_idx
  on public.shops (org_id)
  where archived_at is null;

create or replace function public.archive_shop(p_shop_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org_id uuid;
  v_archived_at timestamptz;
begin
  if auth.uid() is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'an owner account is required' using errcode = '42501';
  end if;

  select s.org_id, s.archived_at
  into v_org_id, v_archived_at
  from public.shops s
  where s.id = p_shop_id
  for update;

  if v_org_id is null or not private.is_org_owner(v_org_id) then
    raise exception 'only organization owner can archive a shop' using errcode = '42501';
  end if;

  if v_archived_at is not null then
    return;
  end if;

  if exists (
    select 1 from public.shifts sh
    where sh.shop_id = p_shop_id and sh.closed_at is null
  ) then
    raise exception 'ไม่สามารถลบร้านได้ขณะมีกะเปิดอยู่ กรุณาปิดกะทั้งหมดก่อน'
      using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.table_sessions ts
    where ts.shop_id = p_shop_id and ts.closed_at is null
  ) then
    raise exception 'ไม่สามารถลบร้านได้ขณะมีโต๊ะเปิดอยู่ กรุณาเช็กบิลหรือยกเลิกโต๊ะทั้งหมดก่อน'
      using errcode = 'P0001';
  end if;

  update public.shops
  set archived_at = now()
  where id = p_shop_id;

  delete from private.device_pairings dp
  using public.devices d
  where dp.device_id = d.id and d.shop_id = p_shop_id;

  update public.devices
  set revoked_at = coalesce(revoked_at, now()),
      auth_user_id = null
  where shop_id = p_shop_id;
end;
$$;

revoke all on function public.archive_shop(uuid) from public, anon;
grant execute on function public.archive_shop(uuid) to authenticated;
