set local lock_timeout='5s';
set local statement_timeout='30s';
-- Instantánea de las cuatro tablas base. No sustituye un lote ya instalado.
-- Las huellas identifican los bytes del libro y su proyección JSONB autorizada.
-- Actualizar mediante una migración revisada, nunca frente a una carga arbitraria.
create function privado.cargar_maestro(lote text, datos jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    origen text := 'lote';
    fila bigint := 0;
    previo jsonb;
    registro record;
    solicitud public.tbl_solicitudes_vac;
    causa text;
begin
    -- Solo se inicializa una vez. Reproducir el mismo lote conserva decisiones posteriores.
    perform pg_advisory_xact_lock(46173,1);
    select jsonb_object_agg(entidad,filas) into previo from (
        select _origen as entidad,jsonb_agg(dato order by _fila) as filas
        from staging.registros where _lote=lote group by _origen
    ) g;
    if previo is not null then
        if not exists (select from public.meta_carga where workbook_sha256=$1 and public.meta_carga.lote=workbook_sha256) then
            raise check_violation using message='Falta recibo de la carga';
        end if;
        if previo is distinct from datos then
            raise check_violation using message = 'Contenido distinto para el mismo lote';
        end if;
        return jsonb_build_object('ok',true,'estado','repetido','lote',lote);
    end if;
    if exists (select from staging.registros) or exists (select from public.meta_carga) then
        raise check_violation using message = 'Se requiere conciliación para sustituir el lote';
    end if;
    if lote is null or lote !~ '^[0-9a-f]{64}$' then
        raise check_violation using message = 'Se requiere SHA-256';
    end if;
    begin
        if lote <> 'fcc6088415e6eb5668e90eba8d30251a09181586561f25d4316bc5aeec29e129' then
            raise check_violation using message = 'Huella distinta del libro certificado';
        end if;
        if datos is null or jsonb_typeof(datos)<>'object'
           or not (datos ?& array['empleados','nomina','solicitudes','certificados'])
           or (select count(*) from jsonb_object_keys(datos)) <> 4
           or jsonb_array_length(datos->'empleados') <> 10
           or jsonb_array_length(datos->'nomina') <> 20
           or jsonb_array_length(datos->'solicitudes') <> 13
           or jsonb_array_length(datos->'certificados') <> 13 then
            raise check_violation using message = 'Contrato de filas incumplido';
        end if;
        insert into staging.registros (_lote,_origen,_fila,dato)
        select lote,fuente,orden+1,item
        from jsonb_each(datos) x(fuente,filas)
        cross join lateral jsonb_array_elements(filas) with ordinality y(item,orden);

        for registro in
            select _origen,_fila,dato from staging.registros where _lote=lote
            order by case _origen when 'empleados' then 1 when 'nomina' then 2
                                  when 'solicitudes' then 3 else 4 end,_fila
        loop
            origen := registro._origen;
            fila := registro._fila;
            if exists (select from jsonb_each(registro.dato)
                       where jsonb_typeof(value)<>'string' or btrim(value#>>'{}')='') then
                raise check_violation using message = 'Campo ausente o no textual';
            end if;
            if origen='empleados' then
                insert into public.tbl_empleados (emp_id,alias,rfc,area,rol,ingreso,sd,anios,derecho,laborados,factor,sbc)
                select emp_id,alias,rfc,area,rol,ingreso,sd,anios,derecho,laborados,factor,sbc
                from jsonb_to_record(registro.dato)
                    e(emp_id text,alias text,rfc text,area text,rol text,ingreso date,sd numeric,anios int,derecho int,laborados int,factor numeric,sbc numeric);
            elsif origen='solicitudes' then
                insert into public.tbl_solicitudes_vac (sol_id,emp_id,area,inicio,fin,estado,dias,validacion_cierre)
                select sol_id,emp_id,area,inicio,fin,estado,dias,
                       case when estado <> 'Pendiente' then validacion end
                from jsonb_to_record(registro.dato)
                    s(sol_id text,emp_id text,area text,inicio date,fin date,estado text,
                      dias bigint,validacion text)
                returning * into solicitud;
                if solicitud.dias <> privado.habiles(solicitud.inicio,solicitud.fin) then
                    raise check_violation using message = 'Conteo de días incorrecto';
                end if;
            elsif origen='certificados' then
                insert into public.tbl_certificados(folio,emp_id,area,curso,norma,horas,vence)
                select folio,emp_id,area,curso,norma,horas,vence
                from jsonb_to_record(registro.dato)
                    c(folio text,emp_id text,area text,curso text,norma text,horas integer,vence date);
            end if;
        end loop;
        origen := 'empleados';
        fila := 0;
        if (select count(distinct area) from public.tbl_empleados) <> (select count(*) from public.areas_cobertura)
           or exists (select from public.tbl_empleados group by area
                      having count(*) <> 2 or count(*) filter (where rol='supervisor') <> 1)
           or (select count(*) from public.tbl_empleados where rol='rh') <> 1 then
            raise check_violation using message = 'Distribución de puestos incorrecta';
        end if;

        if exists(select from public.tbl_empleados e left join privado.bases_laborales() b using(emp_id)
           where (e.anios,e.derecho,e.laborados,e.factor,e.sbc) is distinct from (b.anios,b.derecho,b.laborados,b.factor,b.sbc)) then
            raise check_violation using message='Bases laborales no conciliadas';
        end if;
        origen := 'nomina';
        insert into public.tbl_nomina_quincenal select * from privado.calcular_nomina();
        for registro in select _fila,dato from staging.registros
                        where _lote=lote and _origen='nomina' loop
            fila := registro._fila;
            if not exists (
                select from public.tbl_nomina_quincenal n join public.tbl_empleados e using (emp_id)
                where n.emp_id=registro.dato->>'emp_id'
                  and n.periodo_id=registro.dato->>'periodo_id'
                  and n.emp_id||'/'||n.periodo_id=registro.dato->>'clave'
                  and e.area=registro.dato->>'area'
                  and not exists (
                      select from jsonb_each(to_jsonb(n)) valor
                      where jsonb_typeof(valor.value)='number'
                        and (registro.dato->>valor.key)::numeric is distinct from
                            (valor.value#>>'{}')::numeric
                  )
            ) then
                raise check_violation using message = 'Nómina no conciliada al centavo';
            end if;
        end loop;
        if (select count(distinct (dato->>'emp_id',dato->>'periodo_id'))
            from staging.registros where _lote=lote and _origen='nomina') <> 20 then
            raise check_violation using message = 'Clave de nómina repetida';
        end if;
        origen := 'solicitudes';
        for registro in select _fila,dato from staging.registros
                        where _lote=lote and _origen='solicitudes' loop
            fila := registro._fila;
            select * into strict solicitud from public.tbl_solicitudes_vac
            where sol_id=registro.dato->>'sol_id';
            causa := privado.validacion(solicitud.emp_id,solicitud.inicio,solicitud.fin,solicitud.sol_id);
            if (solicitud.estado='Aprobada' and causa<>'Viable')
               or causa is distinct from registro.dato->>'validacion' then
                raise check_violation using message = 'Solicitud incompatible con el ciclo';
            end if;
        end loop;

        if exists (
            select from staging.registros r
            join public.tbl_solicitudes_vac v on v.sol_id=r.dato->>'sol_id'
            join public.tbl_empleados e on e.emp_id=v.emp_id
            where r._lote=lote and r._origen='solicitudes' and
              (r.dato->>'saldo')::int is distinct from
                e.derecho - (select coalesce(sum(s.dias),0) from public.tbl_solicitudes_vac s
                              where s.emp_id=e.emp_id and s.estado='Aprobada' and s.sol_id<>v.sol_id)
        ) then
            raise check_violation using message='Saldo anterior a la solicitud no conciliado';
        end if;
        origen:='certificados';
        if exists (
            select from staging.registros r
            join public.tbl_certificados c on c.folio=r.dato->>'folio'
            where r._lote=lote and r._origen='certificados' and (
                (r.dato->>'restan')::int is distinct from c.vence-privado.fecha('Corte')
                or r.dato->>'alerta' is distinct from case when c.vence<privado.fecha('Corte') then 'Vencida'
                  when c.vence<=privado.fecha('Corte')+privado.numero('AlertaDias')::int then 'Por vencer'
                  else 'Vigente' end)
        ) then
            raise check_violation using message='Alerta de formación incompatible con la fecha de corte';
        end if;
        if encode(sha256(convert_to(datos::text,'UTF8')),'hex') <> 'f705d323a0bc1cf0451bb1d86896f58b3a5ab10e968aac03919f0dceb5edc6ea' then
            raise check_violation using message='Proyección diferente del libro aprobado';
        end if;
        -- La publicación y su recibo comparten la misma subtransacción.
        origen := 'lote';
        fila := 0;
        insert into public.meta_carga
            (lote,workbook_sha256,empleados,areas,nomina,solicitudes,certificados,verificaciones)
        select lote,lote,(select count(*) from public.tbl_empleados),
               (select count(distinct area) from public.tbl_empleados),count(*),
               (select count(*) from public.tbl_solicitudes_vac),(select count(*) from public.tbl_certificados),
               jsonb_build_object(
                   'recibos_conciliados',count(*),
                   'neto_q23',(sum(n.neto) filter (where n.periodo_id=privado.periodo('Qordinaria')))::text,
                   'neto_q24',(sum(n.neto) filter (where n.periodo_id=privado.periodo('Qextra')))::text,
                   'deposito',sum(n.neto)::text,'vales',sum(n.vales)::text,
                   'diff',sum(abs(n.neto-(r.dato->>'neto')::numeric))::numeric(14,2)::text
               )
        from public.tbl_nomina_quincenal n join staging.registros r
          on r._lote=lote and r._origen='nomina'
         and n.emp_id=r.dato->>'emp_id' and n.periodo_id=r.dato->>'periodo_id'
        having count(*)=jsonb_array_length(datos->'nomina')
           and sum(abs(n.neto-(r.dato->>'neto')::numeric))=0
           and sum(abs(n.vales-(r.dato->>'vales')::numeric))=0;
        if not found then
            raise check_violation using message = 'Totales de control distintos del libro certificado';
        end if;
    exception when integrity_constraint_violation or data_exception then
        insert into staging.rechazos(_lote,_origen,_fila,motivo)
        values(lote,origen,fila,sqlstate || ' · ' ||
               case when sqlstate='23514' then 'Control de integridad fallido'
                    else 'Formato o clave no válidos' end)
        on conflict (_lote,_origen,_fila) do nothing;
        return jsonb_build_object('ok',false,'origen',origen,'fila',fila,'causa',sqlstate);
    end;
    return jsonb_build_object('ok',true,'estado','cargado','lote',lote);
end;
$$;

revoke all on function privado.cargar_maestro(text,jsonb) from public,anon,authenticated;
grant execute on function privado.cargar_maestro(text,jsonb) to service_role;
comment on function privado.cargar_maestro(text,jsonb) is
    'Solo inicialización del maestro certificado. Repetir no sustituye decisiones, otro lote requiere conciliación.';
