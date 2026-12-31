-- Groups are derived from membership. A label may not bring a retired area back.
do $$
begin
    if current_setting('listen_addresses')<>'' or to_regrole('migrador') is null then
        raise exception 'Isolated QA only';
    end if;
    if exists (
        with orden as (
            select area, 'Grupo '||lpad(row_number() over(order by min(emp_id))::text,2,'0') as esperado
            from public.tbl_empleados group by area
        ), active as (
            select area from public.tbl_empleados union all select area from public.tbl_nomina_quincenal
            union all select area from public.tbl_solicitudes_vac union all select area from public.areas_cobertura
        ) select from active left join orden using(area) where area is distinct from esperado
    ) then raise exception 'Group labels not reconciled to membership'; end if;
    if exists(select from pg_class where relnamespace='public'::regnamespace and relkind='r' and not (relrowsecurity and relforcerowsecurity))
       or exists(select from pg_trigger where tgrelid in ('public.tbl_solicitudes_vac'::regclass,'public.tbl_nomina_quincenal'::regclass) and tgenabled='D')
    then raise exception 'Missing row security or trigger'; end if;
end $$;
