-- Exclusivo del contenedor aislado de qa-sql/verificar.sh.
begin;
set local plpgsql.check_asserts = on;

create function pg_temp.filas_ensayo() returns bigint[] language sql as $$
    select array[
        (select count(*) from public.tbl_empleados),
        (select count(*) from privado.rh_pagos),
        (select count(*) from privado.rh_vacaciones),
        (select count(*) from privado.rh_salarios),
        (select count(*) from privado.rh_creditos),
        (select count(*) from privado.rh_patronal)
    ]
$$;
do $$
begin
    if current_setting('listen_addresses') <> '' or to_regrole('migrador') is null
       or pg_temp.filas_ensayo() <> array[0,0,0,0,0,0]::bigint[] then
        raise exception 'El ensayo requiere la base vacía y sin red de QA';
    end if;
end $$;

savepoint antes_de_cierres;
-- Mismo perfil de supervisor E02 y mismo pago que en operacion.sql.
insert into public.tbl_empleados(emp_id,alias,rfc,area,rol,ingreso,sd,anios,derecho,laborados,factor,sbc)
values ('E02','Prueba 2','XXXX000000002','Sector A','supervisor','2025-12-18',400,1,12,365,1.05,420);

-- Cada intento cambia solo el campo de la regla y el folio. Un fallo de clave,
-- permiso o referencia no cuenta como prueba de la restricción CHECK.
do $$
begin
    insert into privado.rh_pagos(folio,clave,fecha,bruto,isr,imss,vivienda,otros,neto,control)
    values ('P','E02','2026-12-15',1500,120,5,0,0,1375,'Válido');
    begin
        insert into privado.rh_pagos(folio,clave,fecha,bruto,isr,imss,vivienda,otros,neto,control)
        values ('P2','E02','2026-12-15',1500,120,5,0,0,1374.99,'Válido');
        raise exception 'Se admitió un pago con un centavo menos';
    exception when check_violation then null;
    end;

    insert into privado.rh_vacaciones(folio,clave,inicio,fin,dias,ciclo,control)
    values ('V','E02','2026-12-18','2026-12-18',1,'2026-12-18','Válido');
    begin
        insert into privado.rh_vacaciones(folio,clave,inicio,fin,dias,ciclo,control)
        values ('V2','E02','2026-12-18','2026-12-18',2,'2026-12-18','Válido');
        raise exception 'Se admitieron dos días de disfrute en un solo día';
    exception when check_violation then null;
    end;

    -- El caso inválido va primero para no chocar con UNIQUE(clave,fecha).
    begin
        insert into privado.rh_salarios(folio,clave,fecha,sd,sbc,motivo,documento,acuse,recibido,resultado,constancia,control)
        values ('S2','E02','2026-12-18',400,420,'Cambio','D','A','2026-12-17','Operado','C','Operado');
        raise exception 'Se admitió un acuse anterior al movimiento';
    exception when check_violation then null;
    end;
    insert into privado.rh_salarios(folio,clave,fecha,sd,sbc,motivo,documento,acuse,recibido,resultado,constancia,control)
    values ('S','E02','2026-12-18',400,420,'Cambio','D','A','2026-12-18','Operado','C','Operado');

    insert into privado.rh_creditos(folio,clave,instituto,desde,hasta,tipo,factor,aviso,esperado,retenido,diferencia,control)
    values ('C','E02','Fonacot','2026-12-01','2026-12-15','Cuota',150,'Aviso',150,150,0,'Cuadra');
    begin
        insert into privado.rh_creditos(folio,clave,instituto,desde,hasta,tipo,factor,aviso,esperado,retenido,diferencia,control)
        values ('C2','E02','Fonacot','2026-12-01','2026-12-15','Cuota',150,'Aviso',150,149.99,0,'Cuadra');
        raise exception 'Se admitió una cuota sin conciliar';
    exception when check_violation then null;
    end;

    insert into privado.rh_patronal(folio,concepto,entidad,desde,hasta,referencia,base,tasa,fuente,calculado,enterado,control)
    values ('B','ISN','Ejemplo','2026-12-01','2026-12-15','Ref',9000,0.025,'Simulación',225,225,'Cuadra');
    begin
        insert into privado.rh_patronal(folio,concepto,entidad,desde,hasta,referencia,base,tasa,fuente,calculado,enterado,control)
        values ('B2','ISN','Ejemplo','2026-12-01','2026-12-15','Ref',9000,0.025,'Simulación',225,224.99,'Cuadra');
        raise exception 'Se admitió un entero de 224.99 en vez de 225.00';
    exception when check_violation then null;
    end;
    assert pg_temp.filas_ensayo() = array[1,1,1,1,1,1]::bigint[], 'Falta un comprobante válido o se duplicó';
end $$;

rollback to savepoint antes_de_cierres;
do $$
begin
    assert pg_temp.filas_ensayo() = array[0,0,0,0,0,0]::bigint[], 'Quedaron datos después del ensayo';
end $$;
rollback;
