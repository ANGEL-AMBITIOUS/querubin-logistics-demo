-- Solo el PostgreSQL aislado de qa-sql/verificar.sh. La prueba no toca el libro ni una sesión real.
begin;
set local plpgsql.check_asserts=on;
do $$
declare
    lote_qa text;
    datos jsonb;
    invalido jsonb;
    previo jsonb;
    resultado jsonb;
begin
    if current_setting('listen_addresses')<>'' or to_regrole('migrador') is null then
        raise exception 'Se requiere PostgreSQL aislado';
    end if;
    select lote into strict lote_qa from public.meta_carga;
    select jsonb_object_agg(origen,filas) into datos from (
        select _origen origen,jsonb_agg(dato order by _fila) filas from staging.registros group by _origen) x;
    select jsonb_agg(to_jsonb(v) order by sol_id) into previo from public.tbl_solicitudes_vac v;
    -- El comprobante y la revisión anterior siguen intactos. Volver a ingresar el linaje perdido.
    delete from staging.registros where _lote=lote_qa;
    foreach invalido in array array[jsonb_set(datos,'{nomina,0,neto}','"0.01"'),
            datos-'solicitudes',datos||'{"extra":[]}'::jsonb] loop
        begin
            perform privado.cargar(lote_qa,invalido);
            raise exception 'Se aceptó una proyección distinta de la autorizada';
        exception when check_violation then null;
        end;
    end loop;
    begin
        perform privado.cargar(repeat('0',64),datos);
        raise exception 'Se aceptó otro lote';
    exception when check_violation then null;
    end;
    assert not exists(select from staging.registros), 'Un rechazo dejó registros parciales';
    resultado:=privado.cargar(lote_qa,datos);
    assert resultado @> '{"ok":true,"estado":"cargado"}', 'No se recibió el lote';
    assert (select count(*)=43 and bool_and(_lote=lote_qa and dato=datos->_origen->(_fila::int-2))
        from staging.registros), 'Linaje de las tres tablas incorrecto';
    resultado:=privado.cargar(lote_qa,datos);
    assert resultado @> '{"ok":true,"estado":"repetido"}', 'La carga repetida no fue idempotente';
    begin
        delete from staging.registros where _origen='nomina' and _fila=2;
        perform privado.cargar(lote_qa,datos);
        raise exception 'La carga reparó un lote parcial sin conciliación';
    exception when check_violation then null;
    end;
    begin
        update public.tbl_empleados set alias='Cambio posterior' where emp_id='E01';
        perform privado.cargar(lote_qa,datos);
        raise exception 'La carga pasó por alto un padrón diferente';
    exception when check_violation then null;
    end;
    assert (select count(*)=43 from staging.registros) and (select count(*)=16 from public.tbl_auditoria)
       and previo=(select jsonb_agg(to_jsonb(v) order by sol_id) from public.tbl_solicitudes_vac v),
       'La recarga alteró decisiones posteriores de vacaciones';
end $$;
rollback;
