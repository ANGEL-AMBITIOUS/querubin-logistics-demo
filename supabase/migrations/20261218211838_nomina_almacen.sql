set local lock_timeout = '5s';
set local statement_timeout = '30s';
-- Querubín Logistics · diciembre de 2026. Migración transaccional de base nueva.
create schema if not exists extensions;
create extension if not exists btree_gist with schema extensions;
create schema if not exists staging;
create schema if not exists privado;
comment on schema staging is 'Querubín Logistics · procedencia del libro y rechazos de carga';
comment on schema privado is 'Querubín Logistics · nómina, cobertura, capacitación y bitácora';

revoke all on schema staging, privado from public, anon, authenticated;
grant usage on schema privado to authenticated;
grant usage on schema staging, privado to service_role;
alter default privileges in schema staging, privado grant all on tables to service_role;
alter default privileges in schema staging, privado revoke all on tables from public, anon, authenticated;
alter default privileges in schema staging, privado revoke all on functions from anon, authenticated;

create table if not exists staging.registros (
    _lote text not null check (_lote ~ '^[a-f0-9]{64}$'),
    _origen text not null check (_origen in ('empleados','nomina','solicitudes','certificados')),
    _fila bigint not null check (_fila >= 2),
    dato jsonb not null check (jsonb_typeof(dato) = 'object'),
    primary key (_lote, _origen, _fila)
);
comment on table staging.registros is 'Filas del libro certificado antes de conversión';
comment on column staging.registros._lote is 'SHA-256 del libro de origen';
comment on column staging.registros._origen is 'Entidad según contrato de exportación';
comment on column staging.registros._fila is 'Fila original, cabecera en 1';
comment on column staging.registros.dato is 'Campos originales como cadenas, fechas ISO';

create table if not exists staging.rechazos (
    _lote text not null,
    _origen text not null,
    _fila bigint not null,
    motivo text not null,
    primary key (_lote, _origen, _fila)
);
comment on table staging.rechazos is 'Cargas rechazadas sin publicación parcial';
comment on column staging.rechazos._lote is 'Huella reportada por el exportador';
comment on column staging.rechazos._origen is 'Entidad o control del lote';
comment on column staging.rechazos._fila is 'Fila de origen, cero para el control del lote';
comment on column staging.rechazos.motivo is 'Causa del rechazo sin contenido personal';

create table if not exists privado.empleados (
    emp_id text primary key check (emp_id ~ '^E(0[1-9]|10)$'),
    alias text not null check (btrim(alias) <> ''),
    rfc text unique not null check (rfc ~ '^[A-Z]{4}[0-9]{6}[A-Z0-9]{3}$'),
    area text not null check (area in ('Sector A','Sector B','Sector C','Sector D','Sector E')),
    rol text not null check (rol in ('empleado','supervisor','rh')),
    ingreso date not null check (ingreso <= date '2026-12-01'),
    sd numeric(14,2) not null check (sd >= 315.04 and sd < 'Infinity'::numeric),
    unique (emp_id, area)
);
create index if not exists empleados_area on privado.empleados (area);
comment on table privado.empleados is 'Padrón sintético fijo de diez personas';
comment on column privado.empleados.emp_id is 'Clave natural interna';
comment on column privado.empleados.alias is 'Identificador visual de prueba';
comment on column privado.empleados.rfc is 'RFC sin validez fiscal, reservado al importador';
comment on column privado.empleados.area is 'Adscripción del empleado para permisos y cobertura';
comment on column privado.empleados.rol is 'Perfil autorizado frente a app_metadata';
comment on column privado.empleados.ingreso is 'Fecha de alta laboral';
comment on column privado.empleados.sd is 'Salario diario fijo en pesos';

create table if not exists privado.identidades (
    usuario_id uuid primary key references auth.users(id),
    emp_id text unique not null references privado.empleados(emp_id)
);
comment on table privado.identidades is 'Enlace uno a uno con Auth, provisionado por el administrador';
comment on column privado.identidades.usuario_id is 'Identificador del usuario de Auth';
comment on column privado.identidades.emp_id is 'Persona vinculada al sujeto autenticado';

create table if not exists privado.nomina (
    emp_id text not null references privado.empleados(emp_id),
    periodo_id text not null check (periodo_id in ('2026-Q23','2026-Q24')),
    sd numeric(14,2) not null check (sd >= 0 and sd < 'Infinity'::numeric),
    sueldo numeric(14,2) not null check (sueldo >= 0 and sueldo < 'Infinity'::numeric),
    aguinaldo numeric(14,2) not null check (aguinaldo >= 0 and aguinaldo < 'Infinity'::numeric),
    prima numeric(14,2) not null check (prima >= 0 and prima < 'Infinity'::numeric),
    vales numeric(14,2) not null check (vales >= 0 and vales < 'Infinity'::numeric),
    gravado numeric(14,2) not null check (gravado >= 0 and gravado < 'Infinity'::numeric),
    mensual numeric(14,2) not null check (mensual >= 0 and mensual < 'Infinity'::numeric),
    isr_bruto numeric(14,2) not null check (isr_bruto >= 0 and isr_bruto < 'Infinity'::numeric),
    subsidio numeric(14,2) not null check (subsidio between 0 and isr_bruto),
    isr numeric(14,2) not null check (isr = isr_bruto - subsidio),
    sbc numeric(14,2) not null check (sbc between 315.04 and 2932.75),
    cotizados bigint not null check (cotizados in (15,16)),
    imss numeric(14,2) not null check (imss >= 0 and imss < 'Infinity'::numeric),
    neto numeric(14,2) not null check (neto = sueldo + aguinaldo + prima - isr - imss),
    primary key (emp_id,periodo_id)
);
comment on table privado.nomina is 'Recibos quincenales recalculados al cargar y conciliados con Excel';
comment on column privado.nomina.emp_id is 'Titular del recibo';
comment on column privado.nomina.periodo_id is 'Quincena de diciembre de 2026';
comment on column privado.nomina.sd is 'Salario diario del periodo en pesos';
comment on column privado.nomina.sueldo is 'Importe ordinario por quince días';
comment on column privado.nomina.aguinaldo is 'Gratificación proporcional en Q24';
comment on column privado.nomina.prima is 'Prima vacacional anual devengada';
comment on column privado.nomina.vales is 'Despensa en especie fuera del depósito';
comment on column privado.nomina.gravado is 'Base gravada del periodo';
comment on column privado.nomina.mensual is 'Base para elegibilidad conjunta del subsidio';
comment on column privado.nomina.isr_bruto is 'ISR antes de aplicar el subsidio';
comment on column privado.nomina.subsidio is 'Crédito limitado al impuesto del periodo';
comment on column privado.nomina.isr is 'Impuesto efectivamente retenido';
comment on column privado.nomina.sbc is 'Salario integrado topado a 25 UMA';
comment on column privado.nomina.cotizados is 'Días naturales cotizados en diciembre';
comment on column privado.nomina.imss is 'Cuota obrera del recibo';
comment on column privado.nomina.neto is 'Depósito bancario sin vales en MXN';

create table if not exists privado.solicitudes (
    sol_id text primary key default gen_random_uuid()::text,
    emp_id text not null,
    area text not null,
    inicio date not null check (inicio >= date '2026-12-21'),
    fin date not null check (fin between inicio and date '2027-01-29'),
    estado text not null default 'Pendiente' check (estado in ('Aprobada','Pendiente','Rechazada')),
    dias bigint not null check (dias > 0),
    motivo text check (char_length(motivo) between 1 and 240),
    validacion_cierre text,
    actualizado timestamptz not null default statement_timestamp(),
    foreign key (emp_id,area) references privado.empleados(emp_id,area),
    constraint solicitudes_sin_solape exclude using gist
        (emp_id with =, daterange(inicio, fin, '[]') with &&)
        where (estado in ('Aprobada','Pendiente'))
);
create index if not exists solicitudes_persona on privado.solicitudes (emp_id,area,estado);
create index if not exists solicitudes_cobertura on privado.solicitudes (area,estado,inicio,fin);
comment on table privado.solicitudes is 'Historial de vacaciones del ciclo al corte';
comment on column privado.solicitudes.sol_id is 'Folio de origen o UUID para alta en línea';
comment on column privado.solicitudes.emp_id is 'Solicitante';
comment on column privado.solicitudes.area is 'Área coincidente con el padrón';
comment on column privado.solicitudes.inicio is 'Inicio incluido';
comment on column privado.solicitudes.fin is 'Fin incluido';
comment on column privado.solicitudes.estado is 'Estado del permiso';
comment on column privado.solicitudes.dias is 'Días hábiles del intervalo';
comment on column privado.solicitudes.motivo is 'Justificación al resolver el folio';
comment on column privado.solicitudes.validacion_cierre is 'Resultado al importar o resolver, nulo mientras esté pendiente';
comment on column privado.solicitudes.actualizado is 'Instante de la última decisión';

create table if not exists privado.certificados (
    folio text primary key,
    emp_id text not null,
    area text not null,
    curso text not null,
    norma text not null,
    horas bigint not null check (horas > 0),
    vence date not null,
    foreign key (emp_id,area) references privado.empleados(emp_id,area)
);
create index if not exists certificados_titular on privado.certificados (emp_id,area);
create index if not exists certificados_vigencia on privado.certificados (area,vence);
comment on table privado.certificados is 'Formación sintética y renovación interna DC-3';
comment on column privado.certificados.folio is 'Folio de constancia';
comment on column privado.certificados.emp_id is 'Titular de la constancia';
comment on column privado.certificados.area is 'Adscripción validada contra el padrón';
comment on column privado.certificados.curso is 'Nombre de la formación';
comment on column privado.certificados.norma is 'Referencia NOM';
comment on column privado.certificados.horas is 'Duración del curso';
comment on column privado.certificados.vence is 'Fecha prevista para renovar internamente';

create table if not exists privado.auditoria (
    evento_id uuid primary key default gen_random_uuid(),
    sol_id text not null references privado.solicitudes(sol_id),
    actor uuid references auth.users(id),
    instante timestamptz not null default clock_timestamp(),
    anterior jsonb,
    nuevo jsonb not null
);
create index if not exists auditoria_folio on privado.auditoria (sol_id,instante);
create index if not exists auditoria_actor on privado.auditoria (actor);
comment on table privado.auditoria is 'Bitácora de inserción y transición de solicitudes';
comment on column privado.auditoria.evento_id is 'Identificador único del evento';
comment on column privado.auditoria.sol_id is 'Folio afectado';
comment on column privado.auditoria.actor is 'Usuario de Auth, nulo exclusivamente al importar';
comment on column privado.auditoria.instante is 'Momento real del evento';
comment on column privado.auditoria.anterior is 'Situación previa a resolver';
comment on column privado.auditoria.nuevo is 'Fila posterior al cambio';

create table if not exists privado.meta_carga (
    lote text primary key check (lote ~ '^[a-f0-9]{64}$'),
    workbook_sha256 text not null check (workbook_sha256 = lote),
    fecha timestamptz not null default statement_timestamp(),
    empleados bigint not null check (empleados = 10),
    areas bigint not null check (areas = 5),
    nomina bigint not null check (nomina = 20),
    solicitudes bigint not null check (solicitudes = 13),
    certificados bigint not null check (certificados = 13),
    verificaciones jsonb not null check (jsonb_typeof(verificaciones) = 'object')
);
comment on table privado.meta_carga is 'Querubín Logistics · conciliación al publicar un lote certificado';
comment on column privado.meta_carga.lote is 'Clave idempotente del origen';
comment on column privado.meta_carga.workbook_sha256 is 'SHA-256 hexadecimal de los bytes del libro certificado';
comment on column privado.meta_carga.fecha is 'Fecha y hora de incorporación del lote';
comment on column privado.meta_carga.empleados is 'Titulares validados';
comment on column privado.meta_carga.areas is 'Áreas únicas del padrón';
comment on column privado.meta_carga.nomina is 'Recibos conciliados';
comment on column privado.meta_carga.solicitudes is 'Solicitudes recibidas del libro';
comment on column privado.meta_carga.certificados is 'Constancias DC-3 recibidas del libro';
comment on column privado.meta_carga.verificaciones is 'Totales de control, vales separados y diferencia absoluta en MXN';

-- Todas las tablas de ambas capas quedan bajo el mismo cierre, incluidas las nuevas.
do $$
declare
    tabla regclass;
begin
    for tabla in
        select oid::regclass from pg_class
        where relnamespace in ('staging'::regnamespace, 'privado'::regnamespace)
          and relkind in ('r','p')
    loop
        execute format('alter table %s enable row level security', tabla);
        execute format('alter table %s force row level security', tabla);
    end loop;
end;
$$;
grant all on all tables in schema staging, privado to service_role;
revoke all on all tables in schema staging, privado from public,anon,authenticated;

-- Estas tablas son exclusivas del proceso administrativo. Una concesión futura
-- de lectura o escritura al cliente tampoco debe abrir sus filas.
create policy registros_sin_cliente on staging.registros as restrictive
    for all to anon,authenticated using (false) with check (false);
create policy rechazos_sin_cliente on staging.rechazos as restrictive
    for all to anon,authenticated using (false) with check (false);
create policy vinculos_sin_cliente on privado.identidades as restrictive
    for all to anon,authenticated using (false) with check (false);
create policy bitacora_sin_cliente on privado.auditoria as restrictive
    for all to anon,authenticated using (false) with check (false);
create policy lotes_sin_cliente on privado.meta_carga as restrictive
    for all to anon,authenticated using (false) with check (false);

-- El propietario ordinario solo entra en los RPC privados cuando hay sujeto.
-- Las comprobaciones del actor se repiten en estos RPC aun bajo BYPASSRLS.
do $$
begin
    if not (select rolbypassrls from pg_roles where rolname = current_user) then
        create policy sesion_propietario on privado.identidades for select to current_user
            using ((select auth.uid()) is not null);
        create policy directorio_propietario on privado.empleados for select to current_user
            using ((select auth.uid()) is not null);
        create policy consulta_propietario on privado.solicitudes for select to current_user
            using ((select auth.uid()) is not null);
        create policy registro_propietario on privado.solicitudes for insert to current_user
            with check ((select auth.uid()) is not null);
        create policy cambio_propietario on privado.solicitudes for update to current_user
            using ((select auth.uid()) is not null)
            with check ((select auth.uid()) is not null);
        create policy bitacora_propietario on privado.auditoria for insert to current_user
            with check (actor = (select auth.uid()));
    end if;
end;
$$;

-- El contexto que pueden consultar las políticas no incluye RFC ni salario.
create type privado.sujeto as (emp_id text, area text, rol text);
comment on type privado.sujeto is 'Identidad mínima para las autorizaciones de Querubín Logistics';

create function privado.contexto() returns privado.sujeto
language plpgsql stable security definer set search_path = '' as $$
declare
    claims jsonb := (select auth.jwt());
    sujeto privado.sujeto;
begin
    if claims->>'role' is distinct from 'authenticated'
       or coalesce(claims->>'is_anonymous','false') <> 'false'
       or pg_input_is_valid(claims->>'session_id','uuid') is not true
       or pg_input_is_valid(claims->>'sub','uuid') is not true then
        return null;
    end if;
    select e.emp_id,e.area,e.rol into sujeto
    from privado.identidades i
    join privado.empleados e using (emp_id)
    where i.usuario_id = (select auth.uid())
      and claims->'app_metadata'->>'role' = e.rol
      and exists (
          select from auth.sessions s
          where s.id = (claims->>'session_id')::uuid
            and s.user_id = (select auth.uid())
            and (s.not_after is null or s.not_after > now())
      );
    return sujeto;
end;
$$;
comment on function privado.contexto() is 'Perfil del titular de una sesión activa, no anónima, con rol confirmado';

create policy directorio on privado.empleados for select to authenticated
    using (
        emp_id = (select (privado.contexto()).emp_id)
        or (select (privado.contexto()).rol) = 'rh'
        or ((select (privado.contexto()).rol) = 'supervisor'
            and area = (select (privado.contexto()).area))
    );
create policy titular_o_rh on privado.nomina for select to authenticated
    using (
        emp_id = (select (privado.contexto()).emp_id)
        or (select (privado.contexto()).rol) = 'rh'
    );
create policy solicitudes_area on privado.solicitudes for select to authenticated
    using (
        emp_id = (select (privado.contexto()).emp_id)
        or (select (privado.contexto()).rol) = 'rh'
        or ((select (privado.contexto()).rol) = 'supervisor'
            and area = (select (privado.contexto()).area))
    );
create policy constancias_area on privado.certificados for select to authenticated
    using (
        emp_id = (select (privado.contexto()).emp_id)
        or (select (privado.contexto()).rol) = 'rh'
        or ((select (privado.contexto()).rol) = 'supervisor'
            and area = (select (privado.contexto()).area))
    );
grant select (emp_id,alias,rol,area,ingreso) on privado.empleados to authenticated;
grant select (emp_id,periodo_id,sueldo,aguinaldo,prima,vales,gravado,mensual,isr_bruto,
              subsidio,isr,sbc,cotizados,imss,neto) on privado.nomina to authenticated;
grant select on privado.solicitudes, privado.certificados to authenticated;

create function privado.derecho(anios integer) returns integer
language sql immutable strict security invoker set search_path = '' as $$
    select case when anios < 1 then 0 when anios <= 5 then 10 + 2 * anios
                else 20 + 2 * ((anios-1) / 5) end;
$$;
comment on function privado.derecho(integer) is 'LFT artículo 76, días por aniversario cumplido';

create function privado.habiles(inicio date, fin date) returns integer
language sql immutable strict security invoker set search_path = '' as $$
    select count(*)::integer from generate_series(0,fin-inicio) d
    where extract(isodow from inicio+d) <= 5
      and inicio+d not in (date '2026-12-25',date '2027-01-01');
$$;
comment on function privado.habiles(date,date) is 'Lunes a viernes excluyendo festivos de la ventana declarada';

create function privado.registrar() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
    if tg_op='UPDATE' and new is not distinct from old then
        return new;
    end if;
    insert into privado.auditoria (sol_id,actor,anterior,nuevo)
    values (new.sol_id,(select auth.uid()),to_jsonb(old),to_jsonb(new));
    return new;
end;
$$;
comment on function privado.registrar() is 'Anexa altas y transiciones efectivas al historial con el actor de Auth';
create trigger registrar after insert or update on privado.solicitudes
    for each row execute function privado.registrar();
create function privado.inmutable() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
    raise insufficient_privilege using message = 'Bitácora de solo anexado';
end;
$$;
comment on function privado.inmutable() is 'Impide modificar, eliminar o truncar el historial';
create trigger inmutable before update or delete or truncate on privado.auditoria
    for each statement execute function privado.inmutable();

-- Un canal por ámbito y sentencia. El aviso no incluye ni folios ni datos de la fila.
create function privado.avisar() returns trigger
language plpgsql security invoker set search_path = '' as $$
declare
    canal text;
begin
    if to_regclass('realtime.messages') is null then
        return null;
    end if;
    for canal in
        select 'rh' from filas
        union select 'area:' || area from filas
        union select 'emp:' || emp_id from filas
    loop
        perform realtime.send('{}'::jsonb, 'cambio', canal, true);
    end loop;
    return null;
end;
$$;
comment on function privado.avisar() is 'Broadcast privado de cambio para RH, área y titular sin contenido del registro';
-- PostgreSQL 17 admite un solo evento por trigger con tabla de transición.
create trigger avisar_alta after insert on privado.solicitudes
    referencing new table as filas for each statement execute function privado.avisar();
create trigger avisar_cambio after update on privado.solicitudes
    referencing new table as filas for each statement execute function privado.avisar();

-- Política del ejercicio. Cálculo numérico de los dos recibos desde el sueldo diario.
create function privado.calcular_nomina()
returns setof privado.nomina language sql stable security invoker set search_path = '' as $$
    with tarifa(piso,cuota,tasa) as (
        values (0.01,0.00,0.0192), (416.71,7.95,0.0640),
               (3537.16,207.75,0.1088), (6216.16,499.20,0.1600),
               (7225.96,660.75,0.1792), (8651.41,916.20,0.2136),
               (17448.76,2795.25,0.2352), (27501.61,5159.70,0.3000),
               (52505.26,12660.75,0.3200), (70006.96,18261.30,0.3400),
               (210020.71,65866.05,0.3500)
    ), personas as (
        select emp_id, sd,
               privado.derecho(extract(year from age(date '2026-12-18',ingreso))::integer) as derecho,
               least(365, date '2027-01-01'-ingreso) as laborados
        from privado.empleados
    ), pagos as (
        select emp_id,periodo_id,sd,cotizados::bigint,sd*15 as sueldo,
               case when cotizados=16 then round(sd*15*laborados/365,2) else 0 end as aguinaldo,
               case when cotizados=16 then round(sd*derecho*0.25,2) else 0 end as prima,
               round(least(25*117.31,sd*(365+15+greatest(12,derecho)*0.25)/365),2) as sbc
        from personas cross join (values ('2026-Q23',15),('2026-Q24',16)) q(periodo_id,cotizados)
    ), bases as (
        select pagos.*,
               sueldo + greatest(0,aguinaldo-30*117.31) + greatest(0,prima-15*117.31) as gravado,
               case when sd=315.04 then 0
                    else round(cotizados*(sbc*0.02375 + greatest(0,sbc-3*117.31)*0.004),2) end as imss
        from pagos
    ), cuotas as (
        select bases.*,sum(gravado) over (partition by emp_id) as mensual,
               case when sd=315.04 then 0 else round(cuota+(gravado-piso)*tasa,2) end as isr_bruto
        from bases cross join lateral (
            select piso,cuota,tasa from tarifa where piso<=gravado order by piso desc limit 1
        ) t
    ), creditos as (
        select cuotas.*,case when mensual<=11492.66
            then least(isr_bruto,round(3566.22*0.1502*15/30.4,2)) else 0 end as subsidio
        from cuotas
    )
    select emp_id,periodo_id,sd,sueldo,aguinaldo,prima,300.00,gravado,mensual,
           isr_bruto,subsidio,isr_bruto-subsidio,sbc,cotizados,imss,
           sueldo+aguinaldo+prima-isr_bruto+subsidio-imss
    from creditos;
$$;
comment on function privado.calcular_nomina() is
    'ISR SAT B.IV 2026, subsidio mensual y cotización 15/16 del modelo certificado';

create function privado.validacion(persona text, desde date, hasta date, excluir text)
returns text language plpgsql stable security invoker set search_path = '' as $$
declare
    equipo text;
    derecho integer;
    dias integer;
    usados integer;
begin
    if desde is null or hasta is null or desde < date '2026-12-21'
       or hasta > date '2027-01-29' or hasta < desde then
        return 'Revisar fechas';
    end if;
    select e.area,privado.derecho(extract(year from age(date '2026-12-18',e.ingreso))::integer)
    into strict equipo,derecho
    from privado.empleados e where e.emp_id=persona;
    if derecho < 1 then
        return 'Antigüedad';
    end if;
    dias := privado.habiles(desde,hasta);
    if dias < 1 then
        return 'Revisar fechas';
    end if;
    select coalesce(sum(s.dias),0) into usados
    from privado.solicitudes s
    where s.emp_id=persona and s.estado='Aprobada' and s.sol_id is distinct from excluir;
    if usados+dias > derecho then
        return 'Sin saldo';
    end if;
    if exists (
        select from privado.solicitudes s where s.emp_id=persona
          and s.estado in ('Aprobada','Pendiente') and s.sol_id is distinct from excluir
          and s.inicio <= hasta and s.fin >= desde
    ) then
        return 'Solapada';
    end if;
    -- Hay dos personas por equipo. Debe quedar al menos una cada día hábil.
    if exists (
        select from generate_series(0,hasta-desde) d
        where privado.habiles(desde+d,desde+d) = 1
          and not exists (
            select from privado.empleados e
            where e.area=equipo and e.emp_id<>persona
              and not exists (
                select from privado.solicitudes s where s.emp_id=e.emp_id
                  and s.estado='Aprobada' and desde+d between s.inicio and s.fin
              )
          )
    ) then
        return 'Cobertura';
    end if;
    return 'Viable';
end;
$$;
comment on function privado.validacion(text,date,date,text) is
    'Verifica el ciclo anual vigente, el saldo y la cobertura en cada día hábil';

create function privado.cargar(lote text, datos jsonb)
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
    origen text := 'lote';
    fila bigint := 0;
    previo jsonb;
    registro record;
    solicitud privado.solicitudes;
    causa text;
begin
    -- Solo se inicializa una vez. Reproducir el mismo lote conserva decisiones posteriores.
    perform pg_advisory_xact_lock(46173,1);
    select jsonb_object_agg(entidad,filas) into previo from (
        select _origen as entidad,jsonb_agg(dato order by _fila) as filas
        from staging.registros where _lote=lote group by _origen
    ) g;
    if previo is not null then
        if previo is distinct from datos then
            raise check_violation using message = 'Contenido distinto para el mismo lote';
        end if;
        return jsonb_build_object('ok',true,'estado','repetido','lote',lote);
    end if;
    if exists (select from staging.registros) then
        raise check_violation using message = 'Se requiere conciliación para sustituir el lote';
    end if;
    if lote is null or lote !~ '^[0-9a-f]{64}$' then
        raise check_violation using message = 'Se requiere SHA-256';
    end if;
    begin
        if lote <> 'f722945d3e9e3b274372b3594a815d1bccd814d3cd073fa95596d1637ca24d45' then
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
                insert into privado.empleados (emp_id,alias,rfc,area,rol,ingreso,sd)
                select emp_id,alias,rfc,area,rol,ingreso,sd
                from jsonb_to_record(registro.dato)
                    e(emp_id text,alias text,rfc text,area text,rol text,ingreso date,sd numeric);
            elsif origen='solicitudes' then
                insert into privado.solicitudes (sol_id,emp_id,area,inicio,fin,estado,dias,validacion_cierre)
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
                insert into privado.certificados(folio,emp_id,area,curso,norma,horas,vence)
                select folio,emp_id,area,curso,norma,horas,vence
                from jsonb_to_record(registro.dato)
                    c(folio text,emp_id text,area text,curso text,norma text,horas integer,vence date);
            end if;
        end loop;
        origen := 'empleados';
        fila := 0;
        if (select count(distinct area) from privado.empleados) <> 5
           or exists (select from privado.empleados group by area
                      having count(*) <> 2 or count(*) filter (where rol='supervisor') <> 1)
           or (select count(*) from privado.empleados where rol='rh') <> 1 then
            raise check_violation using message = 'Distribución de puestos incorrecta';
        end if;

        origen := 'nomina';
        insert into privado.nomina select * from privado.calcular_nomina();
        for registro in select _fila,dato from staging.registros
                        where _lote=lote and _origen='nomina' loop
            fila := registro._fila;
            if not exists (
                select from privado.nomina n join privado.empleados e using (emp_id)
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
            select * into strict solicitud from privado.solicitudes
            where sol_id=registro.dato->>'sol_id';
            causa := privado.validacion(solicitud.emp_id,solicitud.inicio,solicitud.fin,solicitud.sol_id);
            if (solicitud.estado='Aprobada' and causa<>'Viable')
               or causa is distinct from registro.dato->>'validacion' then
                raise check_violation using message = 'Solicitud incompatible con el ciclo';
            end if;
        end loop;

        -- La publicación y su recibo comparten la misma subtransacción.
        origen := 'lote';
        fila := 0;
        insert into privado.meta_carga
            (lote,workbook_sha256,empleados,areas,nomina,solicitudes,certificados,verificaciones)
        select lote,lote,(select count(*) from privado.empleados),
               (select count(distinct area) from privado.empleados),count(*),
               (select count(*) from privado.solicitudes),(select count(*) from privado.certificados),
               jsonb_build_object(
                   'recibos_conciliados',count(*),
                   'neto_q23',(sum(n.neto) filter (where n.periodo_id='2026-Q23'))::text,
                   'neto_q24',(sum(n.neto) filter (where n.periodo_id='2026-Q24'))::text,
                   'deposito',sum(n.neto)::text,'vales',sum(n.vales)::text,
                   'diff',sum(abs(n.neto-(r.dato->>'neto')::numeric))::numeric(14,2)::text
               )
        from privado.nomina n join staging.registros r
          on r._lote=lote and r._origen='nomina'
         and n.emp_id=r.dato->>'emp_id' and n.periodo_id=r.dato->>'periodo_id'
        having sum(n.neto) filter (where n.periodo_id='2026-Q23') = 118752.93
           and sum(n.neto) filter (where n.periodo_id='2026-Q24') = 270781.12
           and sum(n.neto) = 389534.05 and sum(n.vales) = 6000.00;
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
comment on function privado.cargar(text,jsonb) is
    'Valida el lote certificado y no sobrescribe el historial al repetirlo';

-- Escrituras. El bloqueo por área antecede a las lecturas que deciden el permiso.
-- READ COMMITTED vuelve a tomar una instantánea después de esperar por el área.
create function privado.bloquear_area(equipo text) returns void
language plpgsql volatile security invoker set search_path = '' as $$
begin
    if current_setting('transaction_isolation') <> 'read committed' then
        raise exception 'La operación requiere READ COMMITTED';
    end if;
    perform pg_advisory_xact_lock(46174,hashtext(equipo));
end;
$$;

comment on function privado.bloquear_area(text) is 'Serializa la comprobación de cobertura hasta confirmar la transacción';

create function privado.solicitar(desde date, hasta date)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare
    persona privado.sujeto := privado.contexto();
    resultado text;
    folio text;
begin
    if persona.emp_id is null then
        raise insufficient_privilege using message = 'Sin perfil autorizado';
    end if;
    perform privado.bloquear_area(persona.area);
    resultado := privado.validacion(persona.emp_id,desde,hasta,null);
    if resultado <> 'Viable' then
        raise check_violation using message = resultado;
    end if;
    insert into privado.solicitudes(emp_id,area,inicio,fin,dias)
    values(persona.emp_id,persona.area,desde,hasta,privado.habiles(desde,hasta))
    returning sol_id into folio;
    return folio;
end;
$$;

comment on function privado.solicitar(date,date) is 'Registra un intervalo viable para la persona autenticada';

create function privado.resolver(folio text, aprobar boolean, razon text)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare
    persona privado.sujeto := privado.contexto();
    solicitud privado.solicitudes;
    equipo text;
    resultado text;
begin
    if persona.emp_id is null or persona.rol not in ('supervisor','rh') then
        raise insufficient_privilege using message = 'Se requiere un responsable distinto al solicitante';
    end if;
    select s.area into equipo from privado.solicitudes s
    where s.sol_id=folio and s.emp_id<>persona.emp_id
      and (persona.rol='rh' or s.area=persona.area);
    if not found then
        raise insufficient_privilege using message = 'Sin acceso al folio';
    end if;
    if aprobar is null or razon is null or length(btrim(razon)) not between 1 and 240 then
        raise check_violation using message = 'Se requiere una decisión y un motivo de 1 a 240 caracteres';
    end if;
    perform privado.bloquear_area(equipo);
    select * into strict solicitud from privado.solicitudes s
    where s.sol_id=folio and s.area=equipo and s.emp_id<>persona.emp_id for update;
    if solicitud.estado <> 'Pendiente' then
        raise check_violation using message = 'El folio ya tiene resolución';
    end if;
    resultado := privado.validacion(solicitud.emp_id,solicitud.inicio,solicitud.fin,folio);
    if aprobar and resultado <> 'Viable' then
        raise check_violation using message = resultado;
    end if;
    update privado.solicitudes
    set estado=case when aprobar then 'Aprobada' else 'Rechazada' end,
        validacion_cierre=resultado,motivo=btrim(razon),actualizado=statement_timestamp()
    where sol_id=folio and estado='Pendiente';
    if not found then
        raise check_violation using message = 'El folio ya cambió';
    end if;
    return folio;
end;
$$;

comment on function privado.resolver(text,boolean,text) is 'Revalida y cierra el permiso ajeno bajo bloqueo del área y del folio';

create function privado.estado_folio(folio text) returns text
language sql stable security definer set search_path = '' as $$
    select privado.validacion(s.emp_id,s.inicio,s.fin,s.sol_id)
    from privado.solicitudes s
    cross join privado.contexto() p
    where s.sol_id=folio and s.estado='Pendiente' and p.emp_id is not null
      and (p.emp_id=s.emp_id or p.rol='rh' or (p.rol='supervisor' and p.area=s.area));
$$;

comment on function privado.estado_folio(text) is 'Recalcula saldo, solape y cobertura de un permiso pendiente visible';

create function public.solicitar_vacaciones(p_inicio date,p_fin date)
returns text language sql volatile security invoker set search_path = '' as $$
    select privado.solicitar(p_inicio,p_fin);
$$;
comment on function public.solicitar_vacaciones(date,date) is
    'Alta de un permiso propio en la ventana laboral del ejercicio';
create function public.resolver_solicitud_vacaciones(p_sol_id text,p_aprobar boolean,p_motivo text)
returns text language sql volatile security invoker set search_path = '' as $$
    select privado.resolver(p_sol_id,p_aprobar,p_motivo);
$$;
comment on function public.resolver_solicitud_vacaciones(text,boolean,text) is
    'Decisión única por supervisor de área o RH, sin autoaprobación';

create function public.mis_canales() returns text[]
language sql stable security invoker set search_path = '' as $$
    select case when p.emp_id is null then array[]::text[]
                when p.rol = 'rh' then array['emp:' || p.emp_id, 'rh']
                when p.rol = 'supervisor' then array['emp:' || p.emp_id, 'area:' || p.area]
                else array['emp:' || p.emp_id] end
    from privado.contexto() p;
$$;
comment on function public.mis_canales() is 'Canales privados autorizados para la sesión de Querubín Logistics';

create view public.mi_perfil with (security_invoker=true) as
select emp_id,alias,area,rol from privado.empleados
where emp_id=(select (privado.contexto()).emp_id);
comment on view public.mi_perfil is 'Perfil efectivo de la sesión confirmada';
comment on column public.mi_perfil.emp_id is 'Clave vinculada al sujeto de la sesión';
comment on column public.mi_perfil.alias is 'Nombre de presentación';
comment on column public.mi_perfil.area is 'Área operativa de la sesión';
comment on column public.mi_perfil.rol is 'Perfil confirmado contra el padrón';

create view public.recibos with (security_invoker=true) as
select n.emp_id,n.periodo_id,e.area,n.sueldo::text,n.aguinaldo::text,
       n.prima::text,n.vales::text,n.gravado::text,n.mensual::text,n.isr_bruto::text,
       n.subsidio::text,n.isr::text,n.sbc::text,n.cotizados,n.imss::text,n.neto::text
from privado.nomina n join privado.empleados e using (emp_id);
comment on view public.recibos is 'Nómina propia o de RH, importes exactos en MXN como texto';
comment on column public.recibos.emp_id is 'Titular del recibo';
comment on column public.recibos.periodo_id is 'Quincena de diciembre de 2026';
comment on column public.recibos.area is 'Área del titular';
comment on column public.recibos.sueldo is 'Importe ordinario en MXN';
comment on column public.recibos.aguinaldo is 'Gratificación proporcional en MXN';
comment on column public.recibos.prima is 'Prima vacacional anual en MXN';
comment on column public.recibos.vales is 'Despensa en MXN separada del depósito';
comment on column public.recibos.gravado is 'Base gravada de la quincena en MXN';
comment on column public.recibos.mensual is 'Base mensual del subsidio en MXN';
comment on column public.recibos.isr_bruto is 'ISR antes de subsidio en MXN';
comment on column public.recibos.subsidio is 'Crédito aplicado en MXN';
comment on column public.recibos.isr is 'Retención efectiva en MXN';
comment on column public.recibos.sbc is 'Salario base de cotización diario topado en MXN';
comment on column public.recibos.cotizados is 'Días naturales cotizados';
comment on column public.recibos.imss is 'Cuota obrera de la quincena en MXN';
comment on column public.recibos.neto is 'Depósito bancario en MXN sin vales';

create view public.saldos with (security_invoker=true) as
with personal as (
    select emp_id,alias,area,ingreso,
           extract(year from age(date '2026-12-18',ingreso))::integer as anios
    from privado.empleados
), calendario as (
    select p.*,privado.derecho(p.anios) as derecho,
           coalesce((select sum(s.dias) from privado.solicitudes s
                     where s.emp_id=p.emp_id and s.estado='Aprobada'),0)::integer as aprobados
    from personal p
)
select c.*,derecho-aprobados as saldo from calendario c;
comment on view public.saldos is 'Disponibilidad del ciclo según los folios que ya se aprobaron';
comment on column public.saldos.emp_id is 'Titular del saldo';
comment on column public.saldos.alias is 'Nombre de presentación';
comment on column public.saldos.area is 'Área del titular';
comment on column public.saldos.ingreso is 'Inicio de la relación laboral';
comment on column public.saldos.anios is 'Aniversarios cumplidos a la fecha de corte';
comment on column public.saldos.derecho is 'Días de vacaciones del ciclo';
comment on column public.saldos.aprobados is 'Días hábiles ya autorizados';
comment on column public.saldos.saldo is 'Días disponibles sin descontar permisos pendientes';

create view public.solicitudes with (security_invoker=true) as
-- El permiso de escritura se deniega por ACL (42501) antes de evaluar la fila.
select s.sol_id,s.emp_id,
       (select e.alias from privado.empleados e where e.emp_id=s.emp_id) as alias,
       s.area,s.inicio,s.fin,s.estado,s.dias,
       case when s.estado='Pendiente' then privado.estado_folio(s.sol_id)
            else s.validacion_cierre end as validacion,s.motivo,s.actualizado
from privado.solicitudes s;
comment on view public.solicitudes is 'Permisos visibles por titular, supervisor de área o RH';
comment on column public.solicitudes.sol_id is 'Folio del libro o UUID de la solicitud en línea';
comment on column public.solicitudes.emp_id is 'Clave de la persona solicitante';
comment on column public.solicitudes.alias is 'Nombre de presentación';
comment on column public.solicitudes.area is 'Área responsable de la cobertura';
comment on column public.solicitudes.inicio is 'Primera fecha del intervalo incluido';
comment on column public.solicitudes.fin is 'Última fecha del intervalo incluido';
comment on column public.solicitudes.estado is 'Pendiente, Aprobada o Rechazada';
comment on column public.solicitudes.dias is 'Días hábiles del permiso';
comment on column public.solicitudes.validacion is 'Viabilidad actual si está pendiente o diagnóstico al cierre';
comment on column public.solicitudes.motivo is 'Justificación de la decisión';
comment on column public.solicitudes.actualizado is 'Instante de alta o resolución';

create view public.certificados with (security_invoker=true) as
select c.folio,c.emp_id,e.alias,c.area,c.curso,c.norma,c.horas,c.vence,
       c.vence-date '2026-12-18' as restan,
       case when c.vence<date '2026-12-18' then 'Vencida'
            when c.vence<=date '2026-12-18'+30 then 'Por vencer'
            else 'Vigente' end as alerta
from privado.certificados c join privado.empleados e using (emp_id);
comment on view public.certificados is 'Renovaciones internas de capacitación al corte fijo del ejercicio';
comment on column public.certificados.folio is 'Folio de la constancia DC-3';
comment on column public.certificados.emp_id is 'Clave del titular';
comment on column public.certificados.alias is 'Nombre de presentación';
comment on column public.certificados.area is 'Área del titular';
comment on column public.certificados.curso is 'Nombre de la capacitación';
comment on column public.certificados.norma is 'Referencia de seguridad del curso';
comment on column public.certificados.horas is 'Duración de la formación en horas';
comment on column public.certificados.vence is 'Fecha interna de renovación';
comment on column public.certificados.restan is 'Días hasta la renovación, negativos si venció';
comment on column public.certificados.alerta is 'Estado de renovación con umbral de treinta días';

create view public.resumen_rh with (security_invoker=true) as
select (select count(*) from privado.empleados) as empleados,
       (select sum(neto)::numeric(14,2)::text from privado.nomina) as deposito,
       (select sum(neto)::numeric(14,2)::text from privado.nomina where periodo_id='2026-Q23') as neto_q23,
       (select sum(neto)::numeric(14,2)::text from privado.nomina where periodo_id='2026-Q24') as neto_q24,
       (select count(*) from privado.solicitudes where estado='Pendiente') as pendientes,
       (select count(*) from public.certificados where restan<=30) as alertas,
       (select sum(horas) from privado.certificados) as horas,
       (select max(actualizado) from privado.solicitudes) as actualizado
where (select (privado.contexto()).rol)='rh';
comment on view public.resumen_rh is 'Siete indicadores del contrato y último cambio operativo';
comment on column public.resumen_rh.empleados is 'Tamaño del padrón al corte';
comment on column public.resumen_rh.deposito is 'Depósito total sin vales en MXN';
comment on column public.resumen_rh.neto_q23 is 'Depósito de la primera quincena en MXN';
comment on column public.resumen_rh.neto_q24 is 'Depósito de la segunda quincena en MXN';
comment on column public.resumen_rh.pendientes is 'Permisos pendientes de decisión';
comment on column public.resumen_rh.alertas is 'Constancias vencidas o a treinta días de renovar';
comment on column public.resumen_rh.horas is 'Horas de formación acumuladas';
comment on column public.resumen_rh.actualizado is 'Instante del cambio de solicitud más reciente';

create view public.cobertura with (security_invoker=true) as
with agenda as (
    select date '2026-12-21' + i as fecha
    from generate_series(0,date '2027-01-29'-date '2026-12-21') i
    where privado.habiles(date '2026-12-21'+i,date '2026-12-21'+i)=1
), equipos as (
    select area,count(*)::integer as plantilla from privado.empleados group by area
), medidas as (
    select e.area,a.fecha,e.plantilla,
           (select count(distinct s.emp_id)::integer from privado.solicitudes s
            where s.area=e.area and s.estado='Aprobada' and a.fecha between s.inicio and s.fin) as ausentes
    from equipos e cross join agenda a
    where (select (privado.contexto()).rol) in ('supervisor','rh')
)
select m.*,plantilla-ausentes as presentes,1 as minimo,plantilla-ausentes-1 as margen
from medidas m;
comment on view public.cobertura is 'Cobertura operativa por área y día hábil, mínimo de una persona';
comment on column public.cobertura.area is 'Equipo operativo';
comment on column public.cobertura.fecha is 'Día hábil del calendario';
comment on column public.cobertura.plantilla is 'Total de personas del equipo';
comment on column public.cobertura.ausentes is 'Titulares con permiso aprobado ese día';
comment on column public.cobertura.presentes is 'Personas disponibles para operar';
comment on column public.cobertura.minimo is 'Personas requeridas por área y día';
comment on column public.cobertura.margen is 'Disponibilidad restante sobre el mínimo';

create view public.cola_rh with (security_invoker=true) as
with alertas as (
    select case when restan<0 then 1 else 3 end as prioridad,'DC-3'::text as tipo,
           folio,emp_id,area,vence as fecha,alerta || ' · ' || curso as detalle
    from public.certificados where restan<=30
    union all
    select case when validacion='Viable' then 4 else 2 end,'Vacaciones',
           sol_id,emp_id,area,inicio,validacion
    from public.solicitudes where estado='Pendiente'
)
select * from alertas where (select (privado.contexto()).rol)='rh'
order by prioridad,fecha,folio limit 8;
comment on view public.cola_rh is 'Ocho alertas por gravedad, fecha y folio sin completar con filas vacías';
comment on column public.cola_rh.prioridad is 'Orden de atención ascendente de uno a cuatro';
comment on column public.cola_rh.tipo is 'Origen de la alerta de vacaciones o capacitación';
comment on column public.cola_rh.folio is 'Identificador del permiso o de la constancia';
comment on column public.cola_rh.emp_id is 'Clave del titular de la alerta';
comment on column public.cola_rh.area is 'Área responsable de la atención';
comment on column public.cola_rh.fecha is 'Inicio del permiso o fecha de renovación';
comment on column public.cola_rh.detalle is 'Motivo de la alerta o curso por renovar';

revoke all on all functions in schema privado from public,anon,authenticated;
revoke all on function public.mis_canales(), public.solicitar_vacaciones(date,date),
    public.resolver_solicitud_vacaciones(text,boolean,text) from public,anon,authenticated;
grant execute on function privado.cargar(text,jsonb),privado.calcular_nomina(),
    privado.registrar(),privado.avisar(),privado.validacion(text,date,date,text),
    privado.habiles(date,date),privado.derecho(integer) to service_role;
grant execute on function privado.contexto(),privado.derecho(integer),
    privado.habiles(date,date),privado.estado_folio(text),
    privado.solicitar(date,date),privado.resolver(text,boolean,text),
    public.mis_canales(), public.solicitar_vacaciones(date,date),
    public.resolver_solicitud_vacaciones(text,boolean,text) to authenticated;
revoke all on public.mi_perfil,public.recibos,public.saldos,public.solicitudes,
    public.certificados,public.resumen_rh,public.cobertura,public.cola_rh
    from public,anon,authenticated;
grant select on public.mi_perfil,public.recibos,public.saldos,public.solicitudes,
    public.certificados,public.resumen_rh,public.cobertura,public.cola_rh to authenticated;

-- PG17 desechable puede carecer de los servicios o incluir solo sus tablas mínimas.
do $$
begin
    if to_regclass('storage.objects') is not null
       and exists (
           select from pg_attribute where attrelid=to_regclass('storage.buckets')
             and attname='file_size_limit' and not attisdropped
       ) then
        insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
        values (
            'mision-querubin-logistics','mision-querubin-logistics',false,5242880,
            array['application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','text/csv']
        );
        create policy querubin_descarga_rh on storage.objects for select to authenticated
            using (bucket_id='mision-querubin-logistics' and (select (privado.contexto()).rol)='rh');
    end if;
    if to_regclass('realtime.messages') is not null then
        create policy querubin_avisos on realtime.messages for select to authenticated
            using (extension='broadcast' and (select realtime.topic()) = any((select public.mis_canales())::text[]));
    end if;
end;
$$;

notify pgrst, 'reload schema';
