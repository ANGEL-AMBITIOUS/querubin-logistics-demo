-- Dobles locales de Auth. Todos los movimientos de prueba se deshacen.
begin;
set local plpgsql.check_asserts = on;
insert into public.tbl_empleados(emp_id,alias,rfc,area,rol,ingreso,sd,anios,derecho,laborados,factor,sbc)
select 'E0'||i,'Prueba '||i,'XXXX00000000'||i,area,rol,ingreso,sd,anios,derecho,laborados,1.05,420
from (values (1,'Sector A','empleado',date '2026-10-18',333.33,0,0,75),
             (2,'Sector A','supervisor',date '2025-12-18',400,1,12,365),
             (3,'Sector B','rh',date '2025-12-18',500,1,12,365))
     t(i,area,rol,ingreso,sd,anios,derecho,laborados);
insert into privado.rh_altas(clave,puesto,sd_alta)
select emp_id,'Puesto '||emp_id,sd from public.tbl_empleados;
insert into auth.users(id,raw_app_meta_data)
select gen_random_uuid(),jsonb_build_object('role',rol) from public.tbl_empleados
union all select gen_random_uuid(),'{"role":"nomina"}'::jsonb;
insert into auth.sessions(id,user_id) select gen_random_uuid(),id from auth.users;
insert into privado.identidades(usuario_id,emp_id)
select u.id,e.emp_id from auth.users u join public.tbl_empleados e on e.rol=u.raw_app_meta_data->>'role';
insert into privado.operadores_nomina(usuario_id)
select id from auth.users where raw_app_meta_data->>'role'='nomina';
insert into privado.rh_pagos(folio,clave,fecha,bruto,isr,imss,vivienda,otros,neto,control)
values ('Prueba-1','E01','2026-11-15',1000,100,5,null,0,895,'Válido'),
       ('Prueba-2','E02','2026-12-15',1500,120,5,0,0,1375,'Válido');
insert into privado.rh_salarios(folio,clave,fecha,sd,sbc,motivo,documento,acuse,recibido,resultado,constancia,control)
values ('A','E01','2026-10-18',333.33,420,'Alta','D','F','2026-10-19','Operado','C','Operado');
insert into privado.rh_vacaciones(folio,clave,inicio,fin,dias,ciclo,control)
values ('V','E02','2026-12-18','2026-12-18',1,'2026-12-18','Válido');
create function pg_temp.sesion(perfil text) returns void language sql as $$
    select set_config('request.jwt.claims',jsonb_build_object(
        'sub',u.id,'session_id',s.id,'role','authenticated','is_anonymous',false,
        'app_metadata',u.raw_app_meta_data)::text,true)
    from auth.users u join auth.sessions s on s.user_id=u.id
    where u.raw_app_meta_data->>'role'=perfil
$$;
do $$
declare
    actor text;
    datos jsonb;
    fecha date;
    franjas jsonb;
begin
    assert not has_function_privilege('authenticated','privado.completar_libro(text)','execute');
    assert not has_function_privilege('anon','public.operacion_excel(date,text,text,date)','execute');
    begin
        perform public.operacion_excel();
        raise exception 'El SQL Editor sin sesión obtuvo una ficha';
    exception when insufficient_privilege then null;
    end;
    foreach actor in array array['empleado','supervisor','nomina'] loop
        perform pg_temp.sesion(actor);
        set local role authenticated;
        begin
            perform public.operacion_excel(p_clave=>'E03');
            raise exception 'Consulta cruzada de expediente';
        exception when insufficient_privilege then null;
        end;
        if actor='nomina' then
            begin
                perform public.operacion_excel();
                raise exception 'Nómina accedió a la operación de RH';
            exception when insufficient_privilege then null;
            end;
        else
            datos:=public.operacion_excel();
            assert not exists(select from public.libro_hojas) and not (datos ? 'hojas') and not (datos ? 'controles');
            assert datos#>'{ficha,sd_idse}'='null' and datos#>>'{meses,0,origen}'='Acceso restringido';
            assert (select count(*)=1 from privado.rh_altas), 'Fuga de alta de tercero';
            assert datos->'jornada'='[]' and datos->'franjas'='[]' and datos->'auditoria'='null';
            assert datos->'salarios'='[]' and datos->'patronal'='[]' and datos->'creditos'='[]';
            assert datos#>>'{ficha,clave}'=(select emp_id from public.mi_perfil);
            assert jsonb_array_length(datos->'pagos')=1;
            if actor='empleado' then
                assert datos#>>'{meses,1,control}'='Parcial' and datos#>'{meses,1,vivienda}'='null';
                assert datos#>>'{meses,3,control}'='Sin alta';
                assert datos#>>'{ficha,estado_sueldo}'='Sin relación';
            else
                assert datos#>>'{meses,0,control}'='Cuadra' and datos#>'{meses,0,vivienda}'='0';
                assert datos#>>'{ciclos,0,tomados}'='1' and datos#>>'{ficha,saldo}'='11';
            end if;
        end if;
        reset role;
    end loop;
    perform pg_temp.sesion('rh');
    set local role authenticated;
    datos:=public.operacion_excel(p_clave=>'E01',p_fecha_sueldo=>'2026-10-18');
    assert jsonb_array_length(datos->'hojas')=18 and (select count(*)=18 from public.libro_hojas);
    assert jsonb_array_length(datos->'jornada')=3 and jsonb_array_length(datos->'franjas')=5;
    assert jsonb_array_length(datos->'meses')=12 and jsonb_array_length(datos->'ciclos')=3;
    assert datos#>'{ficha,aguinaldo_corte}'='849.31' and datos#>'{ficha,aguinaldo_proyectado}'='1027.39';
    assert datos#>'{ficha,sd_idse}'='333.33' and datos#>'{ficha,sueldo}'='333.33';
    assert datos#>>'{auditoria,estado_global}'='BLOQUEO', 'Nunca aprobar una muestra incompleta';
    assert jsonb_array_length(datos->'parametros')=41;
    assert (datos->>'hasta')::date-(datos->>'desde')::date=20;
    begin
        perform public.operacion_excel((datos->>'hasta')::date+1);
        raise exception 'No respetó ventana';
    exception when check_violation then null;
    end;
    select d::date into strict fecha from generate_series((datos->>'desde')::date,(datos->>'hasta')::date,interval '1 day') d
    where extract(isodow from d) < 6 and not exists(select from public.dias_festivos f where f.fecha=d::date)
    order by d limit 1;
    datos:=public.operacion_excel(fecha,'E03','Permiso');
    select value into strict franjas from jsonb_array_elements(datos->'franjas') where value->>'area'='Sector B';
    assert franjas->>'variacion'='-1' and franjas->>'resultado'='Reasignar';
    assert public.operacion_excel(fecha,'E03','Turno final')#>>'{jornada,2,ensayo}'='12:00–20:00';
    datos:=public.operacion_excel(fecha,'E03');
    assert datos#>>'{jornada,2,aplicacion}'='—', 'Incidencia no debía persistir';
    reset role;
    delete from auth.sessions where user_id=auth.uid();
    set local role authenticated;
    begin
        perform public.operacion_excel();
        raise exception 'Sesión revocada conservó acceso';
    exception when insufficient_privilege then null;
    end;
end $$;
rollback;
