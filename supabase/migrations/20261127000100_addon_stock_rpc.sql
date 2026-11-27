-- RPC ปรับสต็อกสินค้าพร้อมขาย (addons) สำหรับหน้า /#/stock
-- เฉพาะ owner/manager เท่านั้น (cashier ถูกบล็อกด้วย 42501) และบันทึก audit_log ทุกครั้ง

create or replace function public.adjust_addon_stock(
  p_token text,
  p_addon_id uuid,
  p_mode text,
  p_qty integer,
  p_note text default '',
  p_at timestamptz default now()
) returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me record;
  v_old_stock integer;
  v_new_stock integer;
  v_delta integer;
  v_note text := coalesce(trim(p_note), '');
  v_at timestamptz := coalesce(p_at, now());
begin
  v_me := private.require_staff_session(p_token);

  if v_me.staff_role not in ('owner', 'manager') then
    raise exception 'manager or owner is required' using errcode = '42501';
  end if;

  if p_addon_id is null or p_mode is null or p_mode not in ('add', 'set') or p_qty is null then
    raise exception 'invalid stock adjustment parameters' using errcode = '22023';
  end if;

  if p_mode = 'add' and p_qty <= 0 then
    raise exception 'add quantity must be greater than 0' using errcode = '22023';
  end if;

  if p_mode = 'set' and p_qty < 0 then
    raise exception 'set quantity must be non-negative' using errcode = '22023';
  end if;

  -- อ่านเฉพาะคอลัมน์ stock (ห้ามอ่านหรือคืน addons.cost)
  select a.stock
  into v_old_stock
  from public.addons a
  where a.id = p_addon_id and a.shop_id = v_me.shop_id
  for update;

  if not found then
    raise exception 'addon not found' using errcode = '22023';
  end if;

  if p_mode = 'add' then
    v_new_stock := v_old_stock + p_qty;
  else
    v_new_stock := p_qty;
  end if;
  v_delta := v_new_stock - v_old_stock;

  update public.addons a
  set stock = v_new_stock
  where a.id = p_addon_id and a.shop_id = v_me.shop_id;

  insert into public.audit_log (shop_id, action, entity, entity_id, detail, actor_user_id, at)
  values (
    v_me.shop_id,
    'adjust_addon_stock',
    'addon',
    p_addon_id,
    jsonb_build_object(
      'old_stock', v_old_stock,
      'new_stock', v_new_stock,
      'delta', v_delta,
      'mode', p_mode,
      'note', v_note,
      'staff_id', v_me.staff_id,
      'staff_name', v_me.staff_name,
      'device_id', v_me.device_id
    ),
    auth.uid(),
    v_at
  );

  return v_new_stock;
end;
$$;

revoke all on function public.adjust_addon_stock(text, uuid, text, integer, text, timestamptz) from public, anon;
grant execute on function public.adjust_addon_stock(text, uuid, text, integer, text, timestamptz) to authenticated;
