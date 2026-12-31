-- Acceso por identidad con los datos sintéticos de qa-sql/datos.sql. Todo se revierte.
-- Simula los atributos que la API inyecta en PostgreSQL; la prueba con JWT firmado es qa-sql/identity/verify.py.
begin;
set local plpgsql.check_asserts = on;

insert into storage.objects(bucket_id,name)
select 'mision-querubin-logistics', 'lote/'||n from unnest(array[
    'otro.csv','empleados.csv','nomina.csv','solicitudes.csv','respaldo.xlsx','desconocido.csv']) as n;

create function pg_temp.sesion(persona text) returns void language sql as $$
    select set_config('request.jwt.claims',jsonb_build_object(
        'sub',u.id,'session_id',s.id,'role','authenticated','is_anonymous',false,
        'app_metadata',u.raw_app_meta_data)::text,true)
    from auth.users u join auth.sessions s on s.user_id=u.id
    where u.email=lower(persona)||'@example.test'
$$;
create function pg_temp.sin_acceso(consulta text) returns boolean language plpgsql as $$
begin
    execute consulta;
    return false;
exception when insufficient_privilege then
    return true;
end $$;

do $$
declare folio text;
begin
    -- Empleado E07: solo lo propio.
    perform pg_temp.sesion('E07');
    set local role authenticated;
    assert not exists(select from storage.objects), 'Empleado: archivos de RH visibles';
    assert (select count(*)=1 and min(emp_id)='E07' from public.saldos), 'Empleado: saldos ajenos';
    assert (select count(*)=2 and bool_and(emp_id='E07') from public.recibos), 'Empleado: recibos ajenos';
    assert (select bool_and(emp_id='E07') from public.solicitudes), 'Empleado: permisos ajenos';
    assert not exists(select from public.cola_rh) and not exists(select from public.resumen_rh)
       and not exists(select from public.v_auditoria_control), 'Empleado: indicadores de RH visibles';
    assert pg_temp.sin_acceso('select 1 from public.tbl_empleados where sbc>0'), 'Empleado: filtro por SBC';
    folio := public.solicitar_vacaciones('2027-01-14','2027-01-15');
    assert (select estado='Pendiente' from public.solicitudes where sol_id=folio), 'Empleado: alta de permiso';
    begin
        perform public.resolver_solicitud_vacaciones(folio,true,'Propia');
        raise exception 'Se pudo autoaprobar';
    exception when insufficient_privilege then null;
    end;
    reset role;

    -- Supervisor histórico: identidad intacta, solo lo suyo.
    perform pg_temp.sesion('E08');
    set local role authenticated;
    assert not exists(select from storage.objects), 'Supervisor: archivos de RH visibles';
    assert (select count(*)=1 and min(emp_id)='E08' from public.saldos), 'Supervisor: saldos ajenos';
    assert (select rol='supervisor' from public.mi_perfil), 'Supervisor: cambió el rol histórico';
    assert (select count(*)=1 and min(emp_id)='E08' and min(retenido)='21.36' from public.creditos_nomina), 'Supervisor: crédito propio o ajeno incorrecto';
    assert (select count(*)=2 and bool_and(emp_id='E08') from public.recibos), 'Supervisor: recibos ajenos';
    assert not exists(select from public.solicitudes where emp_id<>'E08'), 'Supervisor: permisos ajenos';
    assert not exists(select from public.cola_rh) and not exists(select from public.resumen_rh), 'Supervisor: tablero de RH';
    begin
        perform public.resolver_solicitud_vacaciones(folio,true,'Ajena');
        raise exception 'Supervisor pudo aprobar';
    exception when insufficient_privilege then null;
    end;
    reset role;

    -- RH E10: global; la cola solo trae vacaciones.
    perform pg_temp.sesion('E10');
    set local role authenticated;
    assert (select count(*)=10 from public.saldos), 'RH: saldos incompletos';
    assert (select array_agg(name order by name)=array['lote/empleados.csv','lote/nomina.csv','lote/solicitudes.csv'] from storage.objects), 'RH: descarga archivos fuera del producto';
    assert (select count(*)=20 from public.recibos), 'RH: recibos incompletos';
    assert (select count(*)=2 from public.creditos_nomina), 'RH: créditos incompletos';
    assert not exists (select from public.creditos_nomina c join privado.rh_pagos p on p.clave=c.emp_id and p.fecha between c.desde and c.hasta where c.retenido::numeric is distinct from p.vivienda), 'RH: vivienda no conciliada al centavo';
    perform public.resolver_solicitud_vacaciones(folio,true,'Cobertura verificada');
    assert (select estado='Aprobada' from public.solicitudes where sol_id=folio), 'RH: no pudo aprobar';
    assert (select count(*) between 1 and 8 and bool_and(tipo='Vacaciones') from public.cola_rh), 'RH: cola con otros temas';
    assert (select empleados=10 and pendientes=(select count(*) from public.solicitudes where estado='Pendiente')
            from public.resumen_rh), 'RH: resumen incorrecto';
    assert (select count(*)=1 from public.v_auditoria_control), 'RH: compuerta ausente';
    reset role;

    -- Sesión revocada y anónimo: sin acceso.
    delete from auth.sessions where user_id=auth.uid();
    set local role authenticated;
    assert not exists(select from public.saldos) and not exists(select from public.recibos), 'Sesión revocada con acceso';
    reset role;
    perform set_config('request.jwt.claims','',true);
    set local role anon;
    assert not exists(select from storage.objects), 'Anónimo: archivos de RH visibles';
    assert pg_temp.sin_acceso('select 1 from public.saldos') and pg_temp.sin_acceso('select 1 from public.recibos')
       and pg_temp.sin_acceso('select 1 from public.creditos_nomina')
       and pg_temp.sin_acceso('select 1 from public.solicitudes') and pg_temp.sin_acceso('select 1 from public.tbl_nomina_quincenal')
       and pg_temp.sin_acceso('select public.solicitar_vacaciones(''2027-01-14'',''2027-01-15'')'), 'Anónimo con acceso';
    reset role;
end $$;
rollback;
