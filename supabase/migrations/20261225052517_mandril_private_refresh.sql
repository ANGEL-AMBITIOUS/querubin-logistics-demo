-- Invalidation only. Clients still reload the invoker views using the current user.
create or replace function public.mis_canales() returns text[]
language sql stable security invoker set search_path = '' as $$
  select case when p.rol = 'nomina' then array['nomina']
              when p.emp_id is null then array[]::text[]
              when p.rol = 'rh' then array['emp:' || p.emp_id, 'rh']
              when p.rol = 'supervisor' then array['emp:' || p.emp_id, 'area:' || p.area]
              else array['emp:' || p.emp_id] end
    from privado.contexto() p;
$$;

create function privado.avisar_mandril() returns trigger
language plpgsql security invoker set search_path = '' as $$
declare
  temas text[] := array['rh'];
  canal text;
  recibo boolean := tg_table_name='tbl_nomina_quincenal';
begin
  if to_regclass('realtime.messages') is null then return null; end if;
  if tg_op <> 'INSERT' then
    temas := temas || array['emp:' || old.emp_id, case when recibo then 'nomina' else 'area:' || old.area end];
  end if;
  if tg_op <> 'DELETE' then
    temas := temas || array['emp:' || new.emp_id, case when recibo then 'nomina' else 'area:' || new.area end];
  end if;
  for canal in select distinct t from unnest(temas) as x(t) where t is not null loop
    perform realtime.send('{}'::jsonb, 'cambio', canal, true);
  end loop;
  return null;
end;
$$;
comment on function privado.avisar_mandril() is 'Notificación privada sin contenido: recibos a titular, RH y Nómina; constancias a titular, RH y su área.';
revoke all on function privado.avisar_mandril() from public, anon, authenticated, service_role;
create trigger mandril_nomina_insert after insert on public.tbl_nomina_quincenal for each row execute function privado.avisar_mandril();
create trigger mandril_nomina_update after update on public.tbl_nomina_quincenal for each row when (old.* is distinct from new.*) execute function privado.avisar_mandril();
create trigger mandril_nomina_delete after delete on public.tbl_nomina_quincenal for each row execute function privado.avisar_mandril();
create trigger mandril_dc3_insert after insert on public.tbl_certificados for each row execute function privado.avisar_mandril();
create trigger mandril_dc3_update after update on public.tbl_certificados for each row when (old.* is distinct from new.*) execute function privado.avisar_mandril();
create trigger mandril_dc3_delete after delete on public.tbl_certificados for each row execute function privado.avisar_mandril();
