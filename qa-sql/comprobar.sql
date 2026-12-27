begin;
set local plpgsql.check_asserts = on;

do $$
declare
    tablas regclass[];
    vistas regclass[];
    objeto regclass;
    columna text;
begin
    select array_agg(c.oid::regclass) into tablas
    from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname in ('public','privado','staging') and c.relkind in ('r','p');
    assert cardinality(tablas)=26, 'Inventario de tablas incompleto';
    foreach objeto in array tablas loop
        assert (select relrowsecurity and relforcerowsecurity from pg_class where oid=objeto)
           and exists(select from pg_constraint where conrelid=objeto and contype='p')
           and exists(select from pg_policy where polrelid=objeto),
           format('Falta clave primaria, política o FORCE RLS en %s', objeto);
        assert not has_any_column_privilege('anon',objeto,'SELECT,INSERT,UPDATE')
           and not has_any_column_privilege('authenticated',objeto,'INSERT,UPDATE')
           and not has_table_privilege('authenticated',objeto,'DELETE,TRUNCATE'),
           format('Acceso directo excesivo en %s', objeto);
    end loop;

    select array_agg(oid::regclass) into vistas from pg_class
    where relnamespace='public'::regnamespace and relkind in ('v','m');
    assert cardinality(vistas)=10, 'Inventario de vistas incompleto';
    foreach objeto in array vistas loop
        assert (select reloptions @> array['security_invoker=true'] from pg_class where oid=objeto)
           and not has_any_column_privilege('anon',objeto,'SELECT')
           and has_table_privilege('authenticated',objeto,'SELECT'),
           format('Privilegios incorrectos en vista %s', objeto);
    end loop;
    foreach columna in array array['rfc','sd','factor','sbc'] loop
        assert not has_column_privilege('authenticated','public.tbl_empleados',columna,'SELECT'),
               format('Columna expuesta en directorio — %s', columna);
    end loop;
    assert not has_column_privilege('authenticated','public.tbl_nomina_quincenal','sd','SELECT'),
           'Salario diario expuesto en nómina';
    assert not exists (select from pg_proc where pronamespace='public'::regnamespace and prosecdef),
           'Función privilegiada en esquema público';
    assert (select count(*)=1 from storage.buckets where not public), 'Falta el bucket privado';
end $$;

-- Dos compañeros y una persona en otra área. Identidades nuevas en cada ejecución.
insert into public.tbl_empleados(emp_id,alias,rfc,area,rol,ingreso,sd,anios,derecho,laborados,factor,sbc)
select 'E0'||i, 'Prueba '||i, 'XXXX00000000'||i, area, rol, date '2025-12-18',400,1,12,365,1.05,420
from (values (1,'Sector A','empleado'), (2,'Sector A','supervisor'), (3,'Sector B','rh')) p(i,area,rol);
insert into auth.users(id,raw_app_meta_data)
select gen_random_uuid(), jsonb_build_object('role', rol) from public.tbl_empleados;
insert into auth.sessions(id,user_id) select gen_random_uuid(), id from auth.users;
insert into privado.identidades(usuario_id,emp_id)
select u.id,e.emp_id from auth.users u join public.tbl_empleados e on e.rol=u.raw_app_meta_data->>'role';
insert into privado.rh_vacaciones(folio,clave,inicio,fin,dias,ciclo,control)
select folio, emp_id, inicio, inicio+1, 2, ciclo, 'Válido' from public.tbl_empleados
cross join (values ('actual',date '2026-12-10',date '2026-01-01'),
                   ('anterior',date '2026-01-07',date '2025-12-18')) v(folio,inicio,ciclo)
where rol='empleado';

-- Simula los atributos que inyecta la API en PostgreSQL, sin firmar ni guardar JWT.
create function pg_temp.sesion(perfil text) returns void language sql as $$
    select set_config('request.jwt.claims',jsonb_build_object(
        'sub',u.id,'session_id',s.id,'role','authenticated','is_anonymous',false,
        'app_metadata',u.raw_app_meta_data)::text,true)
    from auth.users u join auth.sessions s on s.user_id=u.id
    where u.raw_app_meta_data->>'role'=perfil
$$;

do $$
declare folio text;
begin
    perform pg_temp.sesion('empleado');
    set local role authenticated;
    assert (select count(*)=1 and min(saldo)=10 from public.saldos), 'Cierre o aislamiento incorrecto';
    folio := public.solicitar_vacaciones('2026-12-21','2026-12-22');
    assert (select saldo=10 from public.saldos), 'Una pendiente consumió saldo';
    begin
        perform public.resolver_solicitud_vacaciones(folio,true,'Propia');
        raise exception 'Se pudo aprobar la solicitud propia';
    exception when insufficient_privilege then null;
    end;
    reset role;

    perform pg_temp.sesion('supervisor');
    set local role authenticated;
    assert (select count(*)=2 from public.saldos), 'Área visible incorrecta';
    assert (select count(*)=1 and bool_and(emp_id=(select emp_id from public.mi_perfil))
            from public.bases_nomina), 'Bases de otros titulares visibles';
    begin
        perform emp_id from public.tbl_empleados where sbc>0;
        raise exception 'Se permitió filtrar por SBC';
    exception when insufficient_privilege then null;
    end;
    perform public.resolver_solicitud_vacaciones(folio,true,'Cobertura verificada');
    begin
        perform public.resolver_solicitud_vacaciones(folio,true,'Repetida');
        raise exception 'Se permitió resolver dos veces';
    exception when check_violation then null;
    end;
    reset role;

    perform pg_temp.sesion('empleado');
    set local role authenticated;
    assert (select saldo=8 and aprobados=2 from public.saldos), 'Saldo distinto de 8 tras aprobar';
    reset role;
    delete from auth.sessions where user_id=auth.uid();
    set local role authenticated;
    assert not exists(select from public.saldos), 'Sesión revocada conserva acceso';
    reset role;
    assert (select count(*)=2 from public.tbl_auditoria), 'Bitácora incorrecta';
    assert (select count(*)=6 and bool_and(privado and datos='{}'::jsonb) from realtime.avisos),
           'Avisos ausentes o con datos';
end $$;
rollback;
