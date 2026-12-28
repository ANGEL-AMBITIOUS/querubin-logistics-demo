-- T7: tres perfiles sintéticos, un usuario sin vínculo y los catálogos del ejercicio.
begin;
set local plpgsql.check_asserts = on;

insert into public.tbl_empleados(emp_id,alias,rfc,area,rol,ingreso,sd,anios,derecho,laborados,factor,sbc)
select 'E0'||i, 'Prueba '||i, 'XXXX00000000'||i, 'Sector A', rol, date '2025-12-18',400,1,12,365,1.05,420
from (values (1,'empleado'),(2,'supervisor'),(3,'rh')) p(i,rol);
insert into auth.users(id,raw_app_meta_data)
select gen_random_uuid(),jsonb_build_object('role',rol) from public.tbl_empleados;
insert into privado.identidades(usuario_id,emp_id)
select u.id,e.emp_id from auth.users u join public.tbl_empleados e on e.rol=u.raw_app_meta_data->>'role';
insert into auth.users(id,raw_app_meta_data) values (gen_random_uuid(),'{"role":"empleado"}');
insert into auth.sessions(id,user_id) select gen_random_uuid(),id from auth.users;

-- La API se simula sólo en el límite de entrada a PostgreSQL. Las llamadas son de authenticated.
create function pg_temp.sesion(persona text, anonima boolean default false) returns void language sql as $$
    select set_config('request.jwt.claims',jsonb_build_object(
        'sub',u.id,'session_id',s.id,'role','authenticated','is_anonymous',anonima,
        'app_metadata',u.raw_app_meta_data)::text,true)
    from auth.users u join auth.sessions s on s.user_id=u.id
    left join privado.identidades i on i.usuario_id=u.id
    where i.emp_id is not distinct from persona
$$;

create function pg_temp.rechazo(inicio date, fin date, etiqueta text, folio text default null)
returns void language plpgsql as $$
declare
    detalle text;
    mensaje text := case etiqueta when 'QL_VAC_RANGE' then 'Revisar fechas'
                                  when 'QL_VAC_NO_WORKDAYS' then 'Sin días hábiles' end;
begin
    if folio is null then
        perform public.solicitar_vacaciones(inicio,fin);
    else
        perform public.resolver_solicitud_vacaciones(folio,true,'Revalidar calendario');
    end if;
    raise exception 'Se aceptó una operación inválida: %',etiqueta;
exception when check_violation then
    get stacked diagnostics detalle = pg_exception_detail;
    assert sqlerrm=mensaje and detalle=etiqueta,
        format('Se esperaba 23514 %s / %s; llegó %s / %s',mensaje,etiqueta,sqlerrm,detalle);
end $$;

-- Direct Excel operator and owner must agree. SET ROLE alone must not grant that scope.
savepoint closed_days;
insert into privado.rh_vacaciones(folio,clave,inicio,fin,dias,ciclo,control)
values ('TEST-CLOSED','E01','2026-12-21','2026-12-22',2,'2026-12-18','Válido');
do $$
declare own_balance integer; exported integer;
begin
  select saldo into strict exported from public.saldos where emp_id='E01';
  perform pg_temp.sesion('E01');
  set local role authenticated;
  select saldo into strict own_balance from public.saldos where emp_id='E01';
  assert privado.dias_cerrados('E01')=2 and own_balance=10, 'Owner did not count the two closed days';
  assert own_balance=exported, format('Excel operator %s differs from employee %s',exported,own_balance);
  reset role;
  perform pg_temp.sesion(null);
  set local role authenticated;
  assert privado.dias_cerrados('E01')=0, 'Unlinked user saw a closing';
end $$;
rollback to closed_days;

-- A supervisor still requests as a worker. Only separate RH can approve in this fixture.
savepoint supervisor_demo;
do $$
declare f text; tag text := 'QL-DEMO-' || gen_random_uuid()::text;
begin
  perform pg_temp.sesion('E02');
  set local role authenticated;
  f := public.solicitar_vacaciones('2027-01-25','2027-01-26');
  begin
    perform public.resolver_solicitud_vacaciones(f,true,tag);
    raise exception 'Own approval accepted';
  exception when insufficient_privilege then null; end;
  reset role;
  perform pg_temp.sesion('E03');
  set local role authenticated;
  perform public.resolver_solicitud_vacaciones(f,true,tag);
  reset role;
  perform set_config('request.jwt.claims','',true);
  assert privado.compensar_demo(f,tag);
  assert not privado.compensar_demo(f,tag);
  assert (select count(*)=3 from public.tbl_auditoria where sol_id=f);
end $$;
rollback to supervisor_demo;

-- A once valid signature does not keep a timed-out call alive.
savepoint expired_claim;
do $$
begin
    perform pg_temp.sesion('E01');
    perform set_config('request.jwt.claims',(auth.jwt() || jsonb_build_object('exp',extract(epoch from clock_timestamp())-1))::text,true);
    set local role authenticated;
    begin
        perform public.solicitar_vacaciones('2027-01-25','2027-01-26');
        raise exception 'Se aceptó una petición con plazo vencido';
    exception when insufficient_privilege then null;
    end;
    reset role;
    assert not exists(select from public.tbl_solicitudes_vac) and not exists(select from public.tbl_auditoria);
end $$;
rollback to savepoint expired_claim;
release savepoint expired_claim;

-- One tagged demonstration can be compensated only by the operator. No DELETE or public RPC.
savepoint demo_recovery;
do $$
declare
  f text;
  initial integer;
  tag text := 'QL-DEMO-' || gen_random_uuid()::text;
begin
  perform pg_temp.sesion('E01');
  set local role authenticated;
  select saldo into strict initial from public.saldos;
  f := public.solicitar_vacaciones('2027-01-25','2027-01-26');
  assert (select saldo=initial from public.saldos);
  reset role;
  perform pg_temp.sesion('E02');
  set local role authenticated;
  perform public.resolver_solicitud_vacaciones(f,true,tag);
  assert (select saldo=initial-2 from public.saldos where emp_id='E01');
  begin
    perform privado.compensar_demo(f,tag);
    raise exception 'Client compensation allowed';
  exception when insufficient_privilege then null; end;
  reset role;
  perform set_config('request.jwt.claims','',true);
  begin
    perform privado.compensar_demo(f,'QL-DEMO-'||gen_random_uuid()::text);
    raise exception 'Wrong receipt accepted';
  exception when check_violation then null; end;
  assert privado.compensar_demo(f,tag);
  assert not privado.compensar_demo(f,tag);
  assert (select count(*)=3 from public.tbl_auditoria where sol_id=f);
  assert (select estado='Rechazada' and validacion_cierre='Demo compensada' from public.tbl_solicitudes_vac where sol_id=f);
  perform pg_temp.sesion('E01');
  set local role authenticated;
  assert (select saldo=initial from public.saldos);
  assert not exists(select from public.solicitudes where sol_id=f);
  reset role;
  perform pg_temp.sesion('E03');
  set local role authenticated;
  assert not exists(select from public.solicitudes where sol_id=f);
  assert (select count(*)=3 from public.tbl_auditoria where sol_id=f);
  reset role;
end $$;
rollback to savepoint demo_recovery;
release savepoint demo_recovery;

-- A calendar revision between submission and approval must not silently change a request.
savepoint dated_request;
do $$
declare
    pending_id text;
    initial_balance integer;
    tag text;
begin
    perform pg_temp.sesion('E01');
    set local role authenticated;
    select saldo into strict initial_balance from public.saldos;
    pending_id := public.solicitar_vacaciones('2027-01-25','2027-01-26');
    assert (select validacion='Viable' from public.solicitudes where sol_id=pending_id), 'Solicitud válida no disponible';
    assert (select dias=2 and estado='Pendiente' from public.tbl_solicitudes_vac where sol_id=pending_id);
    reset role;
    insert into public.dias_festivos values ('2027-01-26','Prueba de revalidación');
    assert privado.habiles('2027-01-25','2027-01-26')=1;
    perform pg_temp.sesion('E02');
    set local role authenticated;
    assert (select validacion='Cambió el calendario' and dias=2 from public.solicitudes where sol_id=pending_id),
        'Se muestra como viable un folio obsoleto';
    begin
        perform public.resolver_solicitud_vacaciones(pending_id,true,'Cambio de calendario');
        raise exception 'Se autorizó una solicitud de dos días con un único día hábil';
    exception when check_violation then
        get stacked diagnostics tag = pg_exception_detail;
        assert tag is not distinct from 'QL_VAC_DAYS_CHANGED', 'Falta motivo de calendario modificado';
    end;
    reset role;
    perform pg_temp.sesion('E03');
    set local role authenticated;
    assert (select aprobadas=1 from public.v_auditoria_control), 'No se detectó calendario pendiente';
    reset role;
    assert (select count(*)=1 from public.tbl_auditoria where sol_id=pending_id), 'Se auditó una decisión inexistente';
    perform pg_temp.sesion('E01');
    set local role authenticated;
    assert (select saldo=initial_balance from public.saldos), 'Cambió el saldo sin confirmación';
    assert (select validacion='Cambió el calendario' from public.solicitudes where sol_id=pending_id), 'El titular ve una validación obsoleta';
    assert (select dias=2 and estado='Pendiente' from public.tbl_solicitudes_vac where sol_id=pending_id);
    reset role;
    perform pg_temp.sesion('E02');
    set local role authenticated;
    perform public.resolver_solicitud_vacaciones(pending_id,false,'Solicitar nuevamente con el nuevo calendario');
    reset role;
    assert (select estado='Rechazada' and dias=2 from public.tbl_solicitudes_vac where sol_id=pending_id);
    assert (select validacion_cierre='Cambió el calendario' from public.tbl_solicitudes_vac where sol_id=pending_id), 'Rechazo con diagnóstico obsoleto';
    perform pg_temp.sesion('E03');
    set local role authenticated;
    assert (select aprobadas=0 from public.v_auditoria_control), 'Un rechazo documentado bloquea el corte';
    reset role;
end $$;
rollback to savepoint dated_request;
release savepoint dated_request;

-- The service cannot offer dates outside the certified workbook and physical constraints.
savepoint expanded_window;
update public.parametros_ley set fecha='2026-12-18' where clave='DesdeVac';
update public.parametros_ley set fecha='2027-02-02' where clave='HastaVac';
do $$
declare cal jsonb;
begin
    perform pg_temp.sesion('E01');
    set local role authenticated;
    cal := public.calendario_vacaciones();
    assert cal->>'desde'='2026-12-21' and cal->>'hasta'='2027-01-29', 'La API ofrece fechas que la tabla no acepta';
    perform pg_temp.rechazo('2026-12-18','2026-12-18','QL_VAC_RANGE');
    perform pg_temp.rechazo('2027-02-01','2027-02-01','QL_VAC_RANGE');
    reset role;
end $$;
rollback to savepoint expanded_window;
release savepoint expanded_window;

do $$
declare
    folio text;
    otro text;
begin
    perform pg_temp.sesion('E01');
    set local role authenticated;
    assert (select emp_id='E01' from public.mi_perfil), 'Falta el perfil de prueba';
    assert public.calendario_vacaciones() =
        '{"desde":"2026-12-21","hasta":"2027-01-29","festivos":["2026-12-25","2027-01-01"]}'::jsonb;
    perform pg_temp.rechazo('2026-12-25','2026-12-25','QL_VAC_NO_WORKDAYS');
    perform pg_temp.rechazo('2026-12-26','2026-12-27','QL_VAC_NO_WORKDAYS');
    perform pg_temp.rechazo('2026-12-20','2026-12-21','QL_VAC_RANGE');
    perform pg_temp.rechazo('2027-01-29','2027-01-30','QL_VAC_RANGE');
    perform pg_temp.rechazo('2027-01-05','2027-01-04','QL_VAC_RANGE');
    perform pg_temp.rechazo(null,'2027-01-04','QL_VAC_RANGE');
    perform pg_temp.rechazo('2027-01-04',null,'QL_VAC_RANGE');
    assert not exists(select from public.tbl_solicitudes_vac), 'Se registró una solicitud inválida';
    folio := public.solicitar_vacaciones('2026-12-21','2026-12-27');
    assert (select dias=4 from public.tbl_solicitudes_vac where sol_id=folio), 'Se descontó Navidad o el fin de semana';
    otro := public.solicitar_vacaciones('2027-01-29','2027-01-29');
    reset role;

    -- Acortar la ventana y añadir un festivo después de capturar ambos folios.
    update public.parametros_ley set fecha='2026-12-22' where clave='DesdeVac';
    insert into public.dias_festivos values ('2027-01-29','Prueba'),('2026-12-22','Prueba'),('2026-12-20','Fuera');
    assert privado.validacion('E01','2027-01-29','2027-01-29',otro) = 'Revisar fechas',
           'Se alteró el contrato de validación histórica de Excel';
    perform pg_temp.sesion('E02');
    set local role authenticated;
    assert public.calendario_vacaciones() =
        '{"desde":"2026-12-22","hasta":"2027-01-29","festivos":["2026-12-22","2026-12-25","2027-01-01","2027-01-29"]}'::jsonb;
    perform pg_temp.rechazo(null,null,'QL_VAC_RANGE',folio);
    perform pg_temp.rechazo(null,null,'QL_VAC_NO_WORKDAYS',otro);
    assert (select count(*)=2 and bool_and(estado='Pendiente') from public.tbl_solicitudes_vac);
    -- La revisión impide aprobar, no impide rechazar con motivo.
    perform public.resolver_solicitud_vacaciones(folio,false,'Fuera del período actual');
    reset role;

    delete from public.dias_festivos where fecha='2027-01-29';
    update public.parametros_ley set fecha='2027-01-29' where clave='DesdeVac';
    set local role authenticated;
    assert public.calendario_vacaciones() = '{"desde":"2027-01-29","hasta":"2027-01-29","festivos":[]}'::jsonb;
    perform public.resolver_solicitud_vacaciones(otro,true,'Hábil de nuevo');
    assert (select estado='Aprobada' and dias=1 from public.tbl_solicitudes_vac where sol_id=otro);
    reset role;
end $$;

create function pg_temp.sin_acceso() returns void language plpgsql as $$
begin
    perform public.calendario_vacaciones();
    raise exception 'Se expuso el calendario sin perfil vigente';
exception when insufficient_privilege then null;
end $$;

do $$
declare fn regprocedure := 'public.calendario_vacaciones()'::regprocedure;
begin
    assert (select not prosecdef and provolatile='s' and prorettype='jsonb'::regtype
            and proconfig @> array['search_path=""'] from pg_proc where oid=fn);
    assert has_function_privilege('authenticated',fn,'EXECUTE')
        and not has_function_privilege('anon',fn,'EXECUTE')
        and not has_function_privilege('service_role',fn,'EXECUTE');
    assert (select not prosecdef and provolatile='v' and proconfig @> array['search_path=""']
            from pg_proc where oid='privado.exigir_sesion_vacaciones(privado.sujeto)'::regprocedure);
    assert not exists (select from (values ('anon'),('authenticated'),('service_role')) as roles(nombre)
        where has_function_privilege(nombre,'privado.exigir_sesion_vacaciones(privado.sujeto)','EXECUTE'));
    assert not has_function_privilege('authenticated','privado.exigir_dias_vacaciones(date,date)','EXECUTE')
        and not has_function_privilege('anon','privado.ventana_vacaciones()','EXECUTE');
    perform pg_temp.sesion(null);
    set local role authenticated;
    assert not exists(select from public.parametros_ley) and not exists(select from public.dias_festivos),
           'Los catálogos permiten consultar directamente sin perfil';
    perform pg_temp.sin_acceso();
    reset role;
    perform pg_temp.sesion('E01',true);
    set local role authenticated;
    perform pg_temp.sin_acceso();
    reset role;
    perform pg_temp.sesion('E01');
    set local role anon;
    perform pg_temp.sin_acceso();
    reset role;
end $$;

-- Un parámetro ausente, invertido o no finito no debe producir una agenda utilizable.
do $$
declare
    limite date;
    detalle text;
begin
    perform pg_temp.sesion('E01');
    foreach limite in array array[date '2027-01-28',date 'infinity',null] loop
        if limite is null then
            delete from public.parametros_ley where clave='HastaVac';
        else
            update public.parametros_ley set fecha=limite where clave='HastaVac';
        end if;
        set local role authenticated;
        begin
            perform public.calendario_vacaciones();
            raise exception 'Se devolvió un período inválido';
        exception when check_violation then
            get stacked diagnostics detalle = pg_exception_detail;
            assert sqlerrm='Revisar fechas' and detalle='QL_VAC_RANGE';
        end;
        perform pg_temp.rechazo('2027-01-29','2027-01-29','QL_VAC_RANGE');
        reset role;
    end loop;
end $$;

rollback;
