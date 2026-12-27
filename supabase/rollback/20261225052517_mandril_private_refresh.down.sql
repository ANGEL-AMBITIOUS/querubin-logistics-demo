drop trigger mandril_nomina_insert on public.tbl_nomina_quincenal;
drop trigger mandril_nomina_update on public.tbl_nomina_quincenal;
drop trigger mandril_nomina_delete on public.tbl_nomina_quincenal;
drop trigger mandril_dc3_insert on public.tbl_certificados;
drop trigger mandril_dc3_update on public.tbl_certificados;
drop trigger mandril_dc3_delete on public.tbl_certificados;
drop function privado.avisar_mandril();
create or replace function public.mis_canales() returns text[]
language sql stable security invoker set search_path = '' as $$
    select case when p.emp_id is null then array[]::text[]
                when p.rol = 'rh' then array['emp:' || p.emp_id, 'rh']
                when p.rol = 'supervisor' then array['emp:' || p.emp_id, 'area:' || p.area]
                else array['emp:' || p.emp_id] end
    from privado.contexto() p;
$$;
