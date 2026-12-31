-- Querubín Logistics · Vacaciones y Nómina · migración base.
-- Esquema vigente completo: identidad, vacaciones, nómina, carga certificada del libro y controles,
-- con RLS forzada en todas las tablas, vistas con invocador y escritura solo por funciones revisadas.
-- Sustituye la cadena histórica (dic 2026), que se conserva en el historial de Git.
SET LOCAL statement_timeout = 0;
SET LOCAL lock_timeout = 0;
SET LOCAL idle_in_transaction_session_timeout = 0;
SET LOCAL transaction_timeout = 0;
SET LOCAL client_encoding = 'UTF8';
SET LOCAL standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', true);
SET LOCAL check_function_bodies = false;
SET LOCAL xmloption = content;
SET LOCAL client_min_messages = warning;
SET LOCAL row_security = off;

CREATE SCHEMA privado;

COMMENT ON SCHEMA privado IS 'Querubín Logistics · identidad y funciones no expuestas';

CREATE SCHEMA staging;

COMMENT ON SCHEMA staging IS 'Querubín Logistics · procedencia del libro y rechazos de carga';

CREATE DOMAIN privado.rh_monto AS numeric
	CONSTRAINT rh_monto_check CHECK (((VALUE >= (0)::numeric) AND (VALUE < '1000000000000000'::numeric) AND (VALUE = round(VALUE, 2))));

CREATE DOMAIN privado.rh_texto AS text
	CONSTRAINT rh_texto_check CHECK ((((length(VALUE) >= 1) AND (length(VALUE) <= 256)) AND (btrim(VALUE) = VALUE) AND (VALUE !~ '^[=+@-]'::text) AND (VALUE !~ '[[:cntrl:]]'::text)));

CREATE TYPE privado.sujeto AS (
	emp_id text,
	area text,
	rol text
);

COMMENT ON TYPE privado.sujeto IS 'Identidad mínima para las autorizaciones de Querubín Logistics';

CREATE FUNCTION privado.avisar() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
declare
    canal text;
begin
    if to_regclass('realtime.messages') is null then
        return null;
    end if;
    for canal in
        select 'rh' from filas
        union select 'emp:' || emp_id from filas
    loop
        perform realtime.send('{}'::jsonb, 'cambio', canal, true);
    end loop;
    return null;
end;
$$;

COMMENT ON FUNCTION privado.avisar() IS 'Broadcast privado de cambio para RH y titular sin contenido del registro';

CREATE FUNCTION privado.avisar_recibo() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
declare
    temas text[] := array['rh', 'nomina'];
    canal text;
begin
    if to_regclass('realtime.messages') is null then
        return null;
    end if;
    if tg_op <> 'INSERT' then
        temas := temas || ('emp:' || old.emp_id);
    end if;
    if tg_op <> 'DELETE' then
        temas := temas || ('emp:' || new.emp_id);
    end if;
    for canal in select distinct t from unnest(temas) as x(t) where t is not null loop
        perform realtime.send('{}'::jsonb, 'cambio', canal, true);
    end loop;
    return null;
end;
$$;

COMMENT ON FUNCTION privado.avisar_recibo() IS 'Aviso privado sin contenido cuando cambia un recibo: titular, RH y Nómina';

CREATE FUNCTION privado.bases_laborales() RETURNS TABLE(emp_id text, area text, sd numeric, anios integer, derecho integer, laborados integer, factor numeric, sbc numeric)
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
 with p as materialized (select privado.numero('DiasAnio')::int as dias,privado.numero('DiasAgui') as aguinaldo,
 privado.numero('TasaPrima') as prima,privado.numero('TopeSBC')*privado.numero('Udiaria') as tope,privado.fecha('Corte') as corte,
 (select dias_ley from public.tabla_vacaciones_lft where anios_desde=1) as inicial),
 personal as (select e.emp_id,e.area,e.sd,extract(year from age(p.corte,e.ingreso))::int as anios,
 least(p.dias,make_date(extract(year from p.corte)::int+1,1,1)-e.ingreso) as laborados,p.* from public.tbl_empleados e cross join p),
 factores as (select a.*,t.dias_ley,(dias+aguinaldo+greatest(inicial,t.dias_ley)*prima) as integracion
 from personal a left join public.tabla_vacaciones_lft t on a.anios between t.anios_desde and t.anios_hasta)
 select f.emp_id,f.area,f.sd,f.anios,case when f.anios=0 then 0 else f.dias_ley end,f.laborados,
 round(f.integracion/f.dias,10),round(least(f.tope,f.sd*f.integracion/f.dias),2) from factores f;
$$;

COMMENT ON FUNCTION privado.bases_laborales() IS 'Recálculo desde la fecha de ingreso, antigüedad, LFT y parámetros de integración, sin usar saldos almacenados';

CREATE FUNCTION privado.bases_visibles() RETURNS TABLE(emp_id text, factor text, sbc text)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
    select e.emp_id,e.factor::text,e.sbc::text
    from public.tbl_empleados e cross join privado.contexto() p
    where (select auth.uid()) is not null
      and (p.emp_id=e.emp_id or p.rol='rh');
$$;

COMMENT ON FUNCTION privado.bases_visibles() IS 'Devuelve el factor y el SBC del titular autenticado. RH y nómina consultan el padrón completo de la simulación.';

CREATE FUNCTION privado.bloquear_area(equipo text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
begin
    if current_setting('transaction_isolation') <> 'read committed' then
        raise exception 'La operación requiere READ COMMITTED';
    end if;
    perform pg_advisory_xact_lock(46174,hashtext(equipo));
end;
$$;

COMMENT ON FUNCTION privado.bloquear_area(equipo text) IS 'Serializa la comprobación de cobertura hasta confirmar la transacción';

SET LOCAL default_tablespace = '';

SET LOCAL default_table_access_method = heap;

CREATE TABLE public.tbl_nomina_quincenal (
    emp_id text NOT NULL,
    periodo_id text NOT NULL,
    sd numeric(14,2) NOT NULL,
    sueldo numeric(14,2) NOT NULL,
    aguinaldo numeric(14,2) NOT NULL,
    prima numeric(14,2) NOT NULL,
    vales numeric(14,2) NOT NULL,
    gravado numeric(14,2) NOT NULL,
    mensual numeric(14,2) NOT NULL,
    isr_bruto numeric(14,2) NOT NULL,
    subsidio numeric(14,2) NOT NULL,
    isr numeric(14,2) NOT NULL,
    sbc numeric(14,2) NOT NULL,
    cotizados bigint NOT NULL,
    imss numeric(14,2) NOT NULL,
    neto numeric(14,2) NOT NULL,
    area text NOT NULL,
    tramo integer NOT NULL,
    CONSTRAINT nomina_aguinaldo_check CHECK (((aguinaldo >= (0)::numeric) AND (aguinaldo < 'Infinity'::numeric))),
    CONSTRAINT nomina_check CHECK (((subsidio >= (0)::numeric) AND (subsidio <= isr_bruto))),
    CONSTRAINT nomina_check1 CHECK ((isr = (isr_bruto - subsidio))),
    CONSTRAINT nomina_check2 CHECK ((neto = ((((sueldo + aguinaldo) + prima) - isr) - imss))),
    CONSTRAINT nomina_cotizados_check CHECK ((cotizados = ANY (ARRAY[(15)::bigint, (16)::bigint]))),
    CONSTRAINT nomina_gravado_check CHECK (((gravado >= (0)::numeric) AND (gravado < 'Infinity'::numeric))),
    CONSTRAINT nomina_imss_check CHECK (((imss >= (0)::numeric) AND (imss < 'Infinity'::numeric))),
    CONSTRAINT nomina_isr_bruto_check CHECK (((isr_bruto >= (0)::numeric) AND (isr_bruto < 'Infinity'::numeric))),
    CONSTRAINT nomina_mensual_check CHECK (((mensual >= (0)::numeric) AND (mensual < 'Infinity'::numeric))),
    CONSTRAINT nomina_no_negativos CHECK (((isr >= (0)::numeric) AND (neto >= (0)::numeric) AND (subsidio >= (0)::numeric))),
    CONSTRAINT nomina_periodo_id_check CHECK ((periodo_id = ANY (ARRAY['2026-Q23'::text, '2026-Q24'::text]))),
    CONSTRAINT nomina_prima_check CHECK (((prima >= (0)::numeric) AND (prima < 'Infinity'::numeric))),
    CONSTRAINT nomina_sbc_check CHECK (((sbc >= 315.04) AND (sbc <= 2932.75))),
    CONSTRAINT nomina_sd_check CHECK (((sd >= (0)::numeric) AND (sd < 'Infinity'::numeric))),
    CONSTRAINT nomina_sueldo_check CHECK (((sueldo >= (0)::numeric) AND (sueldo < 'Infinity'::numeric))),
    CONSTRAINT nomina_vales_check CHECK (((vales >= (0)::numeric) AND (vales < 'Infinity'::numeric)))
);

ALTER TABLE ONLY public.tbl_nomina_quincenal FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.tbl_nomina_quincenal IS 'Recibos quincenales recalculados al cargar y conciliados con Excel';

COMMENT ON COLUMN public.tbl_nomina_quincenal.emp_id IS 'Titular del recibo';

COMMENT ON COLUMN public.tbl_nomina_quincenal.periodo_id IS 'Quincena de diciembre de 2026';

COMMENT ON COLUMN public.tbl_nomina_quincenal.sd IS 'Salario diario del periodo en pesos';

COMMENT ON COLUMN public.tbl_nomina_quincenal.sueldo IS 'Importe ordinario por quince días';

COMMENT ON COLUMN public.tbl_nomina_quincenal.aguinaldo IS 'Gratificación proporcional en Q24';

COMMENT ON COLUMN public.tbl_nomina_quincenal.prima IS 'Prima vacacional anual devengada';

COMMENT ON COLUMN public.tbl_nomina_quincenal.vales IS 'Despensa en especie fuera del depósito';

COMMENT ON COLUMN public.tbl_nomina_quincenal.gravado IS 'Base gravada del periodo';

COMMENT ON COLUMN public.tbl_nomina_quincenal.mensual IS 'Base para elegibilidad conjunta del subsidio';

COMMENT ON COLUMN public.tbl_nomina_quincenal.isr_bruto IS 'ISR antes de aplicar el subsidio';

COMMENT ON COLUMN public.tbl_nomina_quincenal.subsidio IS 'Crédito limitado al impuesto del periodo';

COMMENT ON COLUMN public.tbl_nomina_quincenal.isr IS 'Impuesto efectivamente retenido';

COMMENT ON COLUMN public.tbl_nomina_quincenal.sbc IS 'Salario integrado topado a 25 UMA';

COMMENT ON COLUMN public.tbl_nomina_quincenal.cotizados IS 'Días naturales cotizados en diciembre';

COMMENT ON COLUMN public.tbl_nomina_quincenal.imss IS 'Cuota obrera del recibo';

COMMENT ON COLUMN public.tbl_nomina_quincenal.neto IS 'Depósito bancario sin vales en MXN';

COMMENT ON COLUMN public.tbl_nomina_quincenal.area IS 'Área del titular en el lote';

COMMENT ON COLUMN public.tbl_nomina_quincenal.tramo IS 'Tarifa aplicable al gravado de la quincena';

CREATE FUNCTION privado.calcular_nomina() RETURNS SETOF public.tbl_nomina_quincenal
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
 with p as materialized (select privado.numero('DiasPago') as pago,privado.numero('DiasMes') as mes,privado.numero('DiasAgui') as dias_agui,
 privado.numero('DiasAnio') as dias,privado.numero('TasaPrima') as tasa_prima,privado.numero('Udiaria') as uma,
 privado.numero('ExAgui') as ex_agui,privado.numero('ExPrima') as ex_prima,privado.numero('Minimo') as smg,
 privado.numero('CuotaBase') as cuota,privado.numero('UmbralEM') as umbral,privado.numero('CuotaExtra') as extra,
 privado.numero('LimSub') as limite,privado.numero('Umensual')*privado.numero('TasaSub')/privado.numero('MesSub') as sub_dia,
 privado.numero('Monedero') as vales,privado.periodo('Qordinaria') as ordinaria,privado.periodo('Qextra') as cierre),
 pagos as (select e.*,p.*,q.periodo_id,q.cotizados::bigint,e.sd*p.pago as sueldo,
 case when q.periodo_id=p.cierre then round(e.sd*p.dias_agui*e.laborados/p.dias,2) else 0 end as aguinaldo,
 case when q.periodo_id=p.cierre then round(e.sd*e.derecho*p.tasa_prima,2) else 0 end as prima
 from privado.bases_laborales() e cross join p cross join lateral(values(p.ordinaria,p.pago),(p.cierre,p.mes-p.pago)) q(periodo_id,cotizados)),
 bases as (select pagos.*,sueldo+greatest(0,aguinaldo-ex_agui*uma)+greatest(0,prima-ex_prima*uma) as gravado,
 case when sd=smg then 0 else round(cotizados*(sbc*cuota+greatest(0,sbc-umbral*uma)*extra),2) end as imss from pagos),
 cuotas as (select b.*,t.tramo,sum(gravado) over(partition by emp_id) as mensual,
 case when sd=smg then 0 else round(t.cuota_fija+(gravado-t.limite_inferior)*t.tasa_marginal,2) end as isr_bruto
 from bases b join public.tarifa_isr_quincenal t on b.gravado>=t.limite_inferior and (t.limite_superior is null or b.gravado<=t.limite_superior)),
 creditos as (select cuotas.*,case when mensual<=limite then least(isr_bruto,round(sub_dia*pago,2)) else 0 end as subsidio from cuotas)
 select emp_id,periodo_id,sd,sueldo,aguinaldo,prima,vales,gravado,mensual,isr_bruto,subsidio,isr_bruto-subsidio,sbc,cotizados,imss,
 sueldo+aguinaldo+prima-isr_bruto+subsidio-imss,area,tramo from creditos;
$$;

COMMENT ON FUNCTION privado.calcular_nomina() IS 'ISR SAT B.IV 2026, subsidio mensual y cotización 15/16 del modelo certificado';

CREATE FUNCTION privado.cargar(lote text, datos jsonb) RETURNS jsonb
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $_$
declare
    autorizado jsonb;
    existentes bigint;
begin
    perform pg_advisory_xact_lock(46173,1);
    lock table public.meta_carga, privado.historial_lotes, staging.registros in share row exclusive mode;
    select (with grupos as (
              select r->>'area' as anterior, 'Grupo '||lpad(row_number() over(order by min(r->>'emp_id'))::text,2,'0') as grupo
              from jsonb_array_elements(h.proyeccion->'empleados') r group by r->>'area'
            ), convertir as (
              select k,jsonb_agg(jsonb_set(item,'{area}',to_jsonb(grupo),false) order by n) filas
              from unnest(array['empleados','nomina','solicitudes']) k
              cross join lateral jsonb_array_elements(h.proyeccion->k) with ordinality a(item,n)
              join grupos g on g.anterior=item->>'area' group by k
            ) select jsonb_object_agg(k,filas) from convertir) into autorizado
    from public.meta_carga m join privado.historial_lotes h on h.sustituido_por=m.lote
    where m.lote=$1 and m.workbook_sha256=$1 and h.comprobante->>'workbook_sha256'=h.lote
      and (select count(*) from privado.historial_lotes where sustituido_por=$1)=1;
    if autorizado is null or datos is distinct from autorizado
       or jsonb_array_length(datos->'empleados') is distinct from 10
       or jsonb_array_length(datos->'nomina') is distinct from 20
       or jsonb_array_length(datos->'solicitudes') is distinct from 13
       or (select count(*) from public.meta_carga)<>1 then
        raise check_violation using message='Se requiere la proyección acreditada del lote vigente';
    end if;
    -- Las decisiones y solicitudes nuevas son autoritativas en SQL; comparar sólo claves y fechas de origen.
    if exists (select from jsonb_populate_recordset(null::public.tbl_empleados,datos->'empleados') x
               full join public.tbl_empleados e using(emp_id) where x.* is distinct from e.*)
       or exists (select from jsonb_populate_recordset(null::public.tbl_nomina_quincenal,datos->'nomina') x
               full join public.tbl_nomina_quincenal n using(emp_id,periodo_id) where x.* is distinct from n.*)
       or exists (select from jsonb_populate_recordset(null::public.tbl_solicitudes_vac,datos->'solicitudes') x
               left join public.tbl_solicitudes_vac s using(sol_id)
               where (x.emp_id,x.area,x.inicio,x.fin,x.dias) is distinct from (s.emp_id,s.area,s.inicio,s.fin,s.dias)) then
        raise check_violation using message='Diferencia entre la proyección y los datos operativos';
    end if;
    select count(*) into existentes from staging.registros;
    if existentes=0 then
        insert into staging.registros(_lote,_origen,_fila,dato)
        select $1,fuente,orden+1,item from jsonb_each(datos) x(fuente,filas)
        cross join lateral jsonb_array_elements(filas) with ordinality y(item,orden);
    elsif existentes<>43 or exists (select from staging.registros r where r._lote<>$1
             or r.dato is distinct from datos->r._origen->(r._fila::int-2)) then
        raise check_violation using message='Linaje parcial o divergente: conciliar antes de cargar';
    end if;
    return jsonb_build_object('ok',true,'estado',case when existentes=0 then 'cargado' else 'repetido' end,'lote',$1);
end $_$;

COMMENT ON FUNCTION privado.cargar(lote text, datos jsonb) IS 'Reingresa las tres tablas del lote acreditado en staging y concilia con la operación vigente. Sólo administración; no promueve otro libro.';

CREATE FUNCTION privado.contexto() RETURNS privado.sujeto
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
    claims jsonb := (select auth.jwt());
    usuario uuid;
    sujeto privado.sujeto;
begin
    if claims->>'role' is distinct from 'authenticated'
       or claims->'is_anonymous' is distinct from 'false'::jsonb
       or pg_input_is_valid(claims->>'sub','uuid') is not true
       or pg_input_is_valid(claims->>'session_id','uuid') is not true then
        return null;
    end if;
    usuario := (select auth.uid());
    if usuario is distinct from (claims->>'sub')::uuid or not exists (
        select from auth.sessions s
        where s.user_id=usuario and s.id=(claims->>'session_id')::uuid
          and (s.not_after is null or s.not_after>statement_timestamp())
    ) then
        return null;
    end if;

    -- Una vinculación doble invalida ambos perfiles. Sin emp_id ni área no hay
    -- acceso a permisos, saldos, recibos, avisos o funciones de resolución.
    if exists (select from privado.operadores_nomina o where o.usuario_id=usuario) then
        if claims->'app_metadata'->>'role'='nomina'
           and not exists (select from privado.identidades i where i.usuario_id=usuario) then
            return row(null,null,'nomina')::privado.sujeto;
        end if;
        return null;
    end if;

    select e.emp_id,e.area,e.rol into sujeto
    from privado.identidades i join public.tbl_empleados e using(emp_id)
    where i.usuario_id=usuario and claims->'app_metadata'->>'role'=e.rol
      and (i.proveedor='email' or (
          -- El correo autorizado es un permiso revocable, nunca el identificador.
          i.proveedor='google' and claims->'app_metadata'->>'provider'='google'
          and claims->'amr' @> '[{"method":"oauth"}]'::jsonb
          and lower(claims->>'email')=i.correo_google
          and exists (
              select from privado.correos_autorizados c
              where c.email=i.correo_google and c.emp_id=e.emp_id and c.rol=e.rol and c.activo
          )
          -- El método OAuth puede representar distintos proveedores. Debe
          -- quedar exactamente una identidad y seguir verificada por Google.
          and exists (
              select from auth.identities g
              where g.user_id=i.usuario_id
              having count(*)=1 and bool_and(
                  g.provider='google'
                  and g.identity_data->'email_verified'='true'::jsonb
                  and lower(g.identity_data->>'email')=i.correo_google
              )
          )
      ));
    -- Conservar el rol histórico en Auth, el padrón y mi_perfil; no concede permisos de área.
    if sujeto.rol = 'supervisor' then sujeto.rol := 'empleado'; end if;
    return sujeto;
end $$;

COMMENT ON FUNCTION privado.contexto() IS 'Perfil del titular de una sesión activa, no anónima, con rol confirmado';

CREATE FUNCTION privado.control() RETURNS TABLE(estado_global text, diff text, recibos_recalculados integer, plantilla integer, claves integer, salarios integer, periodos integer, credito_fiscal integer, aprobadas integer, cobertura integer, huerfanos integer, bases_laborales integer, parametros integer)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
 if not (session_user in ('postgres','supabase_read_only_user','supabase_admin') and current_setting('role',true) in ('none','postgres','supabase_read_only_user') and nullif(current_setting('request.jwt.claims',true),'') is null) then
  if (privado.contexto()).rol is distinct from 'rh' then return; end if;
 end if;
 return query
 with pagos as materialized (select * from privado.calcular_nomina()),
 r as (select count(*) filter(where n.emp_id is not null and p.emp_id is not null and row(n.*) is not distinct from row(p.*))::int as conciliados,
 count(*)::int as filas,coalesce(sum(abs(n.sueldo+n.aguinaldo+n.prima-n.isr-n.imss-n.neto)),0)::numeric(14,2) as brecha,
 count(*) filter(where n.subsidio>n.isr_bruto or n.subsidio<0)::int as subsidios
 from public.tbl_nomina_quincenal n full join pagos p using(emp_id,periodo_id)),
 e as (select count(*)::int as personas,(count(*)-least(count(distinct nullif(btrim(emp_id),'')),count(distinct nullif(btrim(rfc),''))))::int as repetidas,
 count(*) filter(where sd<privado.numero('Minimo'))::int as bajo_minimo from public.tbl_empleados),
 s as (select count(*) filter(where v.estado='Aprobada' and privado.validacion(v.emp_id,v.inicio,v.fin,v.sol_id) is distinct from 'Viable')::int as inviables,
 count(*) filter(where (
   v.inicio<privado.fecha('DesdeVac') or v.fin>privado.fecha('HastaVac') or v.dias<>privado.habiles(v.inicio,v.fin)
 ) and not exists (
   -- A rejected request is historical only if the recorded, reasoned transition
   -- matches the exact row. Pending, approved and unaudited discrepancies still block.
   select from public.tbl_auditoria ev where ev.sol_id=v.sol_id and ev.actor is not null
    and v.estado='Rechazada' and nullif(btrim(v.motivo),'') is not null
    and ev.anterior->>'estado'='Pendiente'
    and (ev.anterior - array['estado','motivo','validacion_cierre','actualizado']) =
        (to_jsonb(v) - array['estado','motivo','validacion_cierre','actualizado'])
    and ev.nuevo - 'actualizado'=to_jsonb(v) - 'actualizado'
    and (ev.nuevo->>'actualizado')::timestamptz=v.actualizado
 ))::int as mal_calendario from public.tbl_solicitudes_vac v),
 calendario as (select privado.fecha('DesdeVac')+i as fecha from generate_series(0,privado.fecha('HastaVac')-privado.fecha('DesdeVac')) i),
 a as (select count(*)::int as sin_cobertura from public.areas_cobertura z cross join calendario c where privado.habiles(c.fecha,c.fecha)=1
 and z.minimo_presentes>(select count(*) from public.tbl_empleados x where x.area=z.area and not exists(select from public.tbl_solicitudes_vac y where y.estado='Aprobada' and y.emp_id=x.emp_id and c.fecha between y.inicio and y.fin))),
 h as (select count(*)::int as sin_titular from (select emp_id,area from public.tbl_nomina_quincenal union all select emp_id,area from public.tbl_solicitudes_vac) f left join public.tbl_empleados t using(emp_id,area) where t.emp_id is null),
 l as (select count(*)::int as incorrectas from public.tbl_empleados x full join privado.bases_laborales() b using(emp_id) where (x.anios,x.derecho,x.laborados,x.factor,x.sbc) is distinct from (b.anios,b.derecho,b.laborados,b.factor,b.sbc)),
 k as (select case when (select count(*) from public.parametros_ley)=34 and (select count(*) from public.tarifa_isr_quincenal)=11
 and (select count(*) from public.areas_cobertura)=(select count(distinct area) from public.tbl_empleados)
 and privado.numero('Uanual')=privado.numero('Umensual')*privado.numero('MesesAnio') and privado.numero('PrimerAnio')=privado.derecho(1)
 and privado.numero('AnioBase')=extract(year from privado.fecha('Corte')) and privado.numero('MesBase')=extract(month from privado.fecha('Corte'))
 and privado.fecha('DesdeVac')<=privado.fecha('HastaVac') and privado.numero('SubQuincena')=round(privado.numero('Umensual')*privado.numero('TasaSub')*privado.numero('DiasPago')/privado.numero('MesSub'),2)
 and not exists(select from (select limite_superior,lead(limite_inferior) over(order by tramo) as siguiente from public.tarifa_isr_quincenal) t where t.siguiente is distinct from t.limite_superior+privado.numero('Centavo'))
 then 0 else 1 end as faltantes),
 cnt as (select abs(e.personas-privado.numero('Plantilla')::int) as padron,e.repetidas,e.bajo_minimo,
 (abs(r.filas-e.personas*2)+r.filas-r.conciliados)::int as faltan,r.conciliados,r.brecha,r.subsidios,s.inviables,s.mal_calendario,a.sin_cobertura,h.sin_titular,l.incorrectas,k.faltantes
 from r,e,s,a,h,l,k)
 select case when padron+repetidas+bajo_minimo+faltan+subsidios+inviables+mal_calendario+sin_cobertura+sin_titular+incorrectas+faltantes=0 and brecha=0 then 'GATE OK' else 'BLOQUEO' end,
 brecha::text,conciliados,padron,repetidas,bajo_minimo,faltan,subsidios,inviables+mal_calendario,sin_cobertura,sin_titular,incorrectas,faltantes from cnt;
end
$$;

COMMENT ON FUNCTION privado.control() IS 'Compuertas agregadas de RH, con comparación de cada recibo completo y sin exponer SD ni RFC';

CREATE FUNCTION privado.derecho(anios integer) RETURNS integer
    LANGUAGE sql STABLE STRICT
    SET search_path TO ''
    AS $$
 select case when anios=0 then 0 else (select dias_ley from public.tabla_vacaciones_lft where anios between anios_desde and anios_hasta) end;
$$;

COMMENT ON FUNCTION privado.derecho(anios integer) IS 'LFT artículo 76, días por aniversario cumplido';

CREATE FUNCTION privado.dias_cerrados(persona text) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  with actor as materialized (select (privado.contexto()).*)
  select coalesce(sum(v.dias),0)::int
    from privado.rh_vacaciones v join public.tbl_empleados e on e.emp_id=v.clave cross join actor a
    where v.clave=persona and privado.fecha('Corte')>=v.ciclo
      and privado.fecha('Corte')<(v.ciclo+interval '1 year')::date and
      (a.emp_id=persona or a.rol='rh' or current_setting('role')='service_role');
$$;

COMMENT ON FUNCTION privado.dias_cerrados(persona text) IS 'Total del ciclo visible al titular y a RH.';

CREATE FUNCTION privado.estado_folio(folio text) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
    select case when privado.habiles(s.inicio,s.fin) is distinct from s.dias
                then 'Cambió el calendario'
                else privado.validacion(s.emp_id,s.inicio,s.fin,s.sol_id) end
    from public.tbl_solicitudes_vac s
    cross join privado.contexto() p
    where s.sol_id=folio and s.estado='Pendiente' and p.emp_id is not null
      and (p.emp_id=s.emp_id or p.rol='rh');
$$;

COMMENT ON FUNCTION privado.estado_folio(folio text) IS 'Recalcula saldo, solape y cobertura de un permiso pendiente visible';

CREATE FUNCTION privado.exigir_dias_vacaciones(inicio date, fin date) RETURNS integer
    LANGUAGE plpgsql STABLE
    SET search_path TO ''
    AS $$
declare
    ventana record;
    dias integer;
begin
    select * into strict ventana from privado.ventana_vacaciones();
    if (ventana.desde <= inicio and inicio <= fin and fin <= ventana.hasta) is not true then
        raise check_violation using message = 'Revisar fechas', detail = 'QL_VAC_RANGE';
    end if;
    dias := privado.habiles(inicio,fin);
    if dias < 1 then
        raise check_violation using message = 'Sin días hábiles', detail = 'QL_VAC_NO_WORKDAYS';
    end if;
    return dias;
end;
$$;

COMMENT ON FUNCTION privado.exigir_dias_vacaciones(inicio date, fin date) IS 'Días hábiles de un alta o aprobación; separa rango inválido de intervalo sin días laborables en DETAIL.';

CREATE FUNCTION privado.exigir_sesion_vacaciones(inicial privado.sujeto) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
declare
    claims jsonb := auth.jwt();
    limite timestamptz;
begin
    if inicial.emp_id is null or privado.contexto() is distinct from inicial then
        raise insufficient_privilege using message = 'El perfil ya no está autorizado';
    end if;
    select s.not_after into limite from auth.sessions s
    where s.user_id=auth.uid() and s.id=(claims->>'session_id')::uuid;
    if not found or limite <= clock_timestamp() or
       (claims ? 'exp' and not (case when jsonb_typeof(claims->'exp')='number'
         then (claims->>'exp')::numeric > extract(epoch from clock_timestamp()) else false end)) then
        raise insufficient_privilege using message = 'La sesión ya no está vigente';
    end if;
end;
$$;

COMMENT ON FUNCTION privado.exigir_sesion_vacaciones(inicial privado.sujeto) IS 'Vuelve a validar perfil y vencimiento real después de esperas y antes de concluir una escritura de vacaciones.';

CREATE FUNCTION privado.fecha(k text) RETURNS date
    LANGUAGE sql STABLE STRICT
    SET search_path TO ''
    AS $$
 select fecha from public.parametros_ley where clave=k;
$$;

COMMENT ON FUNCTION privado.fecha(k text) IS 'Fecha del calendario de Parametros_Ley';

CREATE FUNCTION privado.habiles(inicio date, fin date) RETURNS integer
    LANGUAGE sql STABLE STRICT
    SET search_path TO ''
    AS $$
 select count(*)::integer from generate_series(0,fin-inicio) d where extract(isodow from inicio+d)<=5
 and not exists(select from public.dias_festivos f where f.fecha=inicio+d);
$$;

COMMENT ON FUNCTION privado.habiles(inicio date, fin date) IS 'Lunes a viernes excluyendo festivos de la ventana declarada';

CREATE FUNCTION privado.inmutable() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
begin
    raise insufficient_privilege using message = 'Bitácora de solo anexado';
end;
$$;

COMMENT ON FUNCTION privado.inmutable() IS 'Impide modificar, eliminar o truncar el historial';

CREATE FUNCTION privado.numero(k text) RETURNS numeric
    LANGUAGE sql STABLE STRICT
    SET search_path TO ''
    AS $$
 select valor from public.parametros_ley where clave=k;
$$;

COMMENT ON FUNCTION privado.numero(k text) IS 'Parámetro numérico del libro, sin sustitutos implícitos';

CREATE FUNCTION privado.periodo(k text) RETURNS text
    LANGUAGE sql STABLE STRICT
    SET search_path TO ''
    AS $$
 select texto from public.parametros_ley where clave=k;
$$;

COMMENT ON FUNCTION privado.periodo(k text) IS 'Identificador del periodo del libro';

CREATE FUNCTION privado.registrar() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
begin
    if tg_op='UPDATE' and new is not distinct from old then
        return new;
    end if;
    insert into public.tbl_auditoria (sol_id,actor,anterior,nuevo)
    values (new.sol_id,(select auth.uid()),to_jsonb(old),to_jsonb(new));
    return new;
end;
$$;

COMMENT ON FUNCTION privado.registrar() IS 'Anexa altas y transiciones efectivas al historial con el actor de Auth';

CREATE FUNCTION privado.resolver(folio text, aprobar boolean, razon text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
    persona privado.sujeto := privado.contexto();
    solicitud public.tbl_solicitudes_vac;
    equipo text;
    resultado text;
begin
    if persona.emp_id is null or persona.rol is distinct from 'rh' then
        raise insufficient_privilege using message = 'Se requiere un responsable distinto al solicitante';
    end if;
    select s.area into equipo from public.tbl_solicitudes_vac s
    where s.sol_id=folio and s.emp_id<>persona.emp_id;
    if not found then
        raise insufficient_privilege using message = 'Sin acceso al folio';
    end if;
    if aprobar is null or razon is null or length(btrim(razon)) not between 1 and 240 then
        raise check_violation using message = 'Se requiere una decisión y un motivo de 1 a 240 caracteres';
    end if;
    -- Mismo orden para altas y decisiones. SHARE permite lectores y espera al importador.
    lock table public.parametros_ley, public.dias_festivos in share mode;
    perform privado.bloquear_area(equipo);
    select * into strict solicitud from public.tbl_solicitudes_vac s
    where s.sol_id=folio and s.area=equipo and s.emp_id<>persona.emp_id for update;
    perform privado.exigir_sesion_vacaciones(persona);
    if solicitud.estado <> 'Pendiente' then
        raise check_violation using message = 'El folio ya tiene resolución';
    end if;
    if aprobar then
        -- El saldo se descuenta de la cantidad que se solicitó. No reinterpretar el folio.
        if privado.exigir_dias_vacaciones(solicitud.inicio,solicitud.fin) is distinct from solicitud.dias then
            raise check_violation using message = 'Cambiaron los días hábiles de la solicitud',
                detail = 'QL_VAC_DAYS_CHANGED';
        end if;
    end if;
    -- Preserve the diagnosis the reviewer saw, even when a calendar change requires rejection.
    resultado := privado.estado_folio(folio);
    if resultado is null then raise insufficient_privilege using message = 'Sin acceso al folio'; end if;
    if aprobar and resultado <> 'Viable' then
        raise check_violation using message = resultado;
    end if;
    update public.tbl_solicitudes_vac
    set estado=case when aprobar then 'Aprobada' else 'Rechazada' end,
        validacion_cierre=resultado,motivo=btrim(razon),actualizado=statement_timestamp()
    where sol_id=folio and estado='Pendiente';
    if not found then
        raise check_violation using message = 'El folio ya cambió';
    end if;
    -- Incluye esperas de la escritura y sus disparadores. Una falla revierte también la auditoría.
    perform privado.exigir_sesion_vacaciones(persona);
    return folio;
end;
$$;

COMMENT ON FUNCTION privado.resolver(folio text, aprobar boolean, razon text) IS 'Revalida y cierra el permiso ajeno bajo bloqueo del área y del folio';

CREATE FUNCTION privado.solicitar(desde date, hasta date) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
    persona privado.sujeto := privado.contexto();
    resultado text;
    folio text;
    dias_habiles integer;
begin
    if persona.emp_id is null then
        raise insufficient_privilege using message = 'Sin perfil autorizado';
    end if;
    -- Mismo orden para altas y decisiones. SHARE permite lectores y espera al importador.
    lock table public.parametros_ley, public.dias_festivos in share mode;
    perform privado.bloquear_area(persona.area);
    perform privado.exigir_sesion_vacaciones(persona);
    dias_habiles := privado.exigir_dias_vacaciones(desde,hasta);
    resultado := privado.validacion(persona.emp_id,desde,hasta,null);
    if resultado <> 'Viable' then
        raise check_violation using message = resultado;
    end if;
    insert into public.tbl_solicitudes_vac(emp_id,area,inicio,fin,dias)
    values(persona.emp_id,persona.area,desde,hasta,dias_habiles)
    returning sol_id into folio;
    -- Incluye esperas de la escritura y sus disparadores. Una falla revierte también la auditoría.
    perform privado.exigir_sesion_vacaciones(persona);
    return folio;
end;
$$;

COMMENT ON FUNCTION privado.solicitar(desde date, hasta date) IS 'Registra un intervalo viable para la persona autenticada';

CREATE FUNCTION privado.validacion(persona text, desde date, hasta date, excluir text) RETURNS text
    LANGUAGE plpgsql STABLE
    SET search_path TO ''
    AS $$
declare
    equipo text;
    derecho integer;
    dias integer;
    usados integer;
begin
    if privado.fecha('DesdeVac') is null or privado.fecha('HastaVac') is null or desde is null or hasta is null or desde < privado.fecha('DesdeVac')
       or hasta > privado.fecha('HastaVac') or hasta < desde then
        return 'Revisar fechas';
    end if;
    select e.area,privado.derecho(extract(year from age(privado.fecha('Corte'),e.ingreso))::integer)
    into strict equipo,derecho
    from public.tbl_empleados e where e.emp_id=persona;
    if derecho is null or derecho < 1 then
        return 'Antigüedad';
    end if;
    dias := privado.habiles(desde,hasta);
    if dias < 1 then
        return 'Revisar fechas';
    end if;
    select coalesce(sum(s.dias),0) into usados
    from public.tbl_solicitudes_vac s
    where s.emp_id=persona and s.estado='Aprobada' and s.sol_id is distinct from excluir;
    if usados+privado.dias_cerrados(persona)+dias > derecho then
        return 'Sin saldo';
    end if;
    if exists (
        select from public.tbl_solicitudes_vac s where s.emp_id=persona
          and s.estado in ('Aprobada','Pendiente') and s.sol_id is distinct from excluir
          and s.inicio <= hasta and s.fin >= desde
    ) then
        return 'Solapada';
    end if;
    if exists (
        select from generate_series(0,hasta-desde) d
        where privado.habiles(desde+d,desde+d)=1 and (
          select count(*) from public.tbl_empleados e where e.area=equipo and e.emp_id<>persona and not exists(
            select from public.tbl_solicitudes_vac s where s.emp_id=e.emp_id and s.estado='Aprobada' and desde+d between s.inicio and s.fin
          )
        ) < (select a.minimo_presentes from public.areas_cobertura a where a.area=equipo)
    ) then
        return 'Cobertura';
    end if;
    return 'Viable';
end;
$$;

COMMENT ON FUNCTION privado.validacion(persona text, desde date, hasta date, excluir text) IS 'Verifica el ciclo anual vigente, el saldo y la cobertura en cada día hábil';

CREATE FUNCTION privado.ventana_vacaciones(OUT desde date, OUT hasta date) RETURNS record
    LANGUAGE plpgsql STABLE
    SET search_path TO ''
    AS $$
begin
    if (privado.contexto()).emp_id is null then
        raise insufficient_privilege using message = 'Sin perfil autorizado';
    end if;
    desde := privado.fecha('DesdeVac');
    hasta := privado.fecha('HastaVac');
    if (date '0001-01-01' <= desde and desde <= hasta and hasta <= date '9999-12-31') is not true then
        raise check_violation using message = 'Revisar fechas', detail = 'QL_VAC_RANGE';
    end if;
end;
$$;

COMMENT ON FUNCTION privado.ventana_vacaciones(OUT desde date, OUT hasta date) IS 'Límites de vacaciones para un perfil vigente; rechaza parámetros ausentes, invertidos o fuera de ISO YYYY-MM-DD.';

CREATE FUNCTION privado.vincular_oauth_autorizado() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare correo text; persona text; perfil text; enlace boolean:=tg_table_name='identities';
begin
 if enlace then
  if new.provider is distinct from 'google' then return new;end if;
  correo:=lower(new.identity_data->>'email');
  if new.identity_data->>'email_verified' is distinct from 'true' then raise exception using errcode='42501',message='correo_no_autorizado';end if;
 else
  if new.raw_app_meta_data->>'provider' is distinct from 'google' then return new;end if;
  correo:=lower(new.email);
 end if;
 select c.emp_id,c.rol into persona,perfil from privado.correos_autorizados c join public.tbl_empleados e on e.emp_id=c.emp_id and e.rol=c.rol
 where c.email=correo and c.activo;
 if not found then raise exception using errcode='42501',message='correo_no_autorizado';end if;
 if enlace then
  if not exists(select from privado.identidades i where i.usuario_id=new.user_id and i.emp_id=persona and i.proveedor='google' and i.correo_google=correo) then
    raise exception using errcode='42501',message='correo_no_autorizado';end if;
 elsif tg_when='BEFORE' then
  new.raw_app_meta_data:=jsonb_set(coalesce(new.raw_app_meta_data,'{}'),'{role}',to_jsonb(perfil),true);
 else
  insert into privado.identidades(usuario_id,emp_id,proveedor,correo_google) values(new.id,persona,'google',correo);
 end if;
 return new;
end $$;

COMMENT ON FUNCTION privado.vincular_oauth_autorizado() IS 'Solo altas de Google autorizadas; evita enlaces automáticos a cuentas distintas';

CREATE FUNCTION public.calendario_vacaciones() RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
    select jsonb_build_object('desde', v.desde, 'hasta', v.hasta, 'festivos', coalesce((
        select jsonb_agg(f.fecha order by f.fecha) from public.dias_festivos f
        where f.fecha between v.desde and v.hasta
    ), '[]'::jsonb))
    from privado.ventana_vacaciones() v;
$$;

COMMENT ON FUNCTION public.calendario_vacaciones() IS 'Período de solicitudes y festivos incluidos, en fechas ISO ordenadas. Solo para perfiles vigentes, con RLS.';

CREATE FUNCTION public.mis_canales() RETURNS text[]
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
  select case when p.rol = 'nomina' then array['nomina']
              when p.emp_id is null then array[]::text[]
              when p.rol = 'rh' then array['emp:' || p.emp_id, 'rh']
              else array['emp:' || p.emp_id] end
    from privado.contexto() p;
$$;

COMMENT ON FUNCTION public.mis_canales() IS 'Canales privados autorizados para la sesión de Querubín Logistics';

CREATE FUNCTION public.resolver_solicitud_vacaciones(p_sol_id text, p_aprobar boolean, p_motivo text) RETURNS text
    LANGUAGE sql
    SET search_path TO ''
    AS $$
    select privado.resolver(p_sol_id,p_aprobar,p_motivo);
$$;

COMMENT ON FUNCTION public.resolver_solicitud_vacaciones(p_sol_id text, p_aprobar boolean, p_motivo text) IS 'Decisión única de RH sobre un permiso ajeno, sin autoaprobación';

CREATE FUNCTION public.solicitar_vacaciones(p_inicio date, p_fin date) RETURNS text
    LANGUAGE sql
    SET search_path TO ''
    AS $$
    select privado.solicitar(p_inicio,p_fin);
$$;

COMMENT ON FUNCTION public.solicitar_vacaciones(p_inicio date, p_fin date) IS 'Alta de un permiso propio en la ventana laboral del ejercicio';

CREATE TABLE privado.correos_autorizados (
    email text NOT NULL,
    emp_id text NOT NULL,
    rol text NOT NULL,
    activo boolean DEFAULT true NOT NULL,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT correos_autorizados_email_check CHECK (((email = lower(btrim(email))) AND (email ~ '^[^[:space:]@]+@[^[:space:]@]+$'::text))),
    CONSTRAINT correos_autorizados_rol_check CHECK ((rol = ANY (ARRAY['empleado'::text, 'supervisor'::text, 'rh'::text])))
);

ALTER TABLE ONLY privado.correos_autorizados FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE privado.correos_autorizados IS 'Admisión explícita de identidades Google por persona';

COMMENT ON COLUMN privado.correos_autorizados.email IS 'Correo verificado normalizado';

COMMENT ON COLUMN privado.correos_autorizados.emp_id IS 'Persona del padrón';

COMMENT ON COLUMN privado.correos_autorizados.rol IS 'Debe coincidir con el padrón vigente';

COMMENT ON COLUMN privado.correos_autorizados.activo IS 'Permite acceso mientras la sesión es válida';

COMMENT ON COLUMN privado.correos_autorizados.creado_en IS 'Instante de alta de la autorización';

CREATE TABLE privado.historial_lotes (
    lote text NOT NULL,
    sustituido_por text NOT NULL,
    sustituido_en timestamp with time zone DEFAULT statement_timestamp() NOT NULL,
    comprobante jsonb NOT NULL,
    proyeccion jsonb NOT NULL,
    CONSTRAINT historial_lotes_check CHECK (((sustituido_por ~ '^[0-9a-f]{64}$'::text) AND (sustituido_por <> lote))),
    CONSTRAINT historial_lotes_lote_check CHECK ((lote ~ '^[0-9a-f]{64}$'::text))
);

ALTER TABLE ONLY privado.historial_lotes FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE privado.historial_lotes IS 'Carga previa y comprobante originales. Acceso administrativo exclusivamente.';

COMMENT ON COLUMN privado.historial_lotes.lote IS 'SHA-256 del libro sustituido';

COMMENT ON COLUMN privado.historial_lotes.sustituido_por IS 'Huella de la nueva carga';

COMMENT ON COLUMN privado.historial_lotes.sustituido_en IS 'Hora de promoción';

COMMENT ON COLUMN privado.historial_lotes.comprobante IS 'Control anterior';

COMMENT ON COLUMN privado.historial_lotes.proyeccion IS 'Datos anteriores en orden de origen';

CREATE TABLE privado.identidades (
    usuario_id uuid NOT NULL,
    emp_id text NOT NULL,
    proveedor text DEFAULT 'email'::text NOT NULL,
    correo_google text,
    CONSTRAINT identidades_proveedor_check CHECK ((proveedor = ANY (ARRAY['email'::text, 'google'::text]))),
    CONSTRAINT origen_vinculo CHECK (((proveedor = 'google'::text) = (correo_google IS NOT NULL)))
);

ALTER TABLE ONLY privado.identidades FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE privado.identidades IS 'Enlace uno a uno con Auth, provisionado por el administrador';

COMMENT ON COLUMN privado.identidades.usuario_id IS 'Identificador del usuario de Auth';

COMMENT ON COLUMN privado.identidades.emp_id IS 'Persona vinculada al sujeto autenticado';

COMMENT ON COLUMN privado.identidades.proveedor IS 'Origen de la cuenta autorizada';

COMMENT ON COLUMN privado.identidades.correo_google IS 'Correo verificado requerido solo para Google';

CREATE TABLE privado.operadores_nomina (
    usuario_id uuid NOT NULL,
    creado_en timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE ONLY privado.operadores_nomina FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE privado.operadores_nomina IS 'Cuentas técnicas de lectura de nómina, independientes del padrón laboral';

COMMENT ON COLUMN privado.operadores_nomina.usuario_id IS 'Identidad administrativa de Supabase Auth sin plaza laboral';

COMMENT ON COLUMN privado.operadores_nomina.creado_en IS 'Fecha y hora de la autorización de lectura';

CREATE TABLE privado.rh_creditos (
    folio privado.rh_texto NOT NULL,
    clave text NOT NULL,
    instituto text NOT NULL,
    desde date NOT NULL,
    hasta date NOT NULL,
    tipo text NOT NULL,
    factor numeric,
    aviso privado.rh_texto NOT NULL,
    esperado privado.rh_monto NOT NULL,
    retenido privado.rh_monto NOT NULL,
    diferencia privado.rh_monto NOT NULL,
    control text NOT NULL,
    CONSTRAINT rh_creditos_check CHECK ((hasta >= desde)),
    CONSTRAINT rh_creditos_check1 CHECK ((((diferencia)::numeric = (0)::numeric) AND ((esperado)::numeric = (retenido)::numeric))),
    CONSTRAINT rh_creditos_check2 CHECK ((((tipo = 'Suspensión'::text) AND (COALESCE(factor, (0)::numeric) = (0)::numeric) AND ((esperado)::numeric = (0)::numeric)) OR ((tipo = ANY (ARRAY['Cuota'::text, 'Porcentaje'::text, 'Factor'::text])) AND (COALESCE(factor, (0)::numeric) > (0)::numeric)))),
    CONSTRAINT rh_creditos_control_check CHECK ((control = 'Cuadra'::text)),
    CONSTRAINT rh_creditos_factor_check CHECK (((factor >= (0)::numeric) AND (factor < '1000000000000000'::numeric))),
    CONSTRAINT rh_creditos_instituto_check CHECK ((instituto = ANY (ARRAY['Infonavit'::text, 'Fonacot'::text])))
);

ALTER TABLE ONLY privado.rh_creditos FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE privado.rh_creditos IS 'Retenciones conciliadas por instituto y periodo. Uso interno de RH.';

COMMENT ON COLUMN privado.rh_creditos.folio IS 'Identificador único del comprobante de origen';

COMMENT ON COLUMN privado.rh_creditos.clave IS 'Identificador interno de la persona titular';

COMMENT ON COLUMN privado.rh_creditos.instituto IS 'Instituto acreedor';

COMMENT ON COLUMN privado.rh_creditos.desde IS 'Inicio inclusivo de la vigencia';

COMMENT ON COLUMN privado.rh_creditos.hasta IS 'Fin inclusivo de la vigencia';

COMMENT ON COLUMN privado.rh_creditos.tipo IS 'Modalidad de descuento o suspensión';

COMMENT ON COLUMN privado.rh_creditos.factor IS 'Coeficiente según el aviso y el tipo de descuento';

COMMENT ON COLUMN privado.rh_creditos.aviso IS 'Identificador del aviso de descuento';

COMMENT ON COLUMN privado.rh_creditos.esperado IS 'Retención que corresponde al aviso en MXN';

COMMENT ON COLUMN privado.rh_creditos.retenido IS 'Retención efectuada en MXN';

COMMENT ON COLUMN privado.rh_creditos.diferencia IS 'Diferencia de conciliación en MXN, debe ser cero';

COMMENT ON COLUMN privado.rh_creditos.control IS 'Resultado validado del comprobante';

CREATE TABLE privado.rh_pagos (
    folio privado.rh_texto NOT NULL,
    clave text NOT NULL,
    fecha date NOT NULL,
    bruto privado.rh_monto NOT NULL,
    isr privado.rh_monto NOT NULL,
    imss privado.rh_monto NOT NULL,
    vivienda privado.rh_monto,
    otros privado.rh_monto NOT NULL,
    neto privado.rh_monto NOT NULL,
    control text NOT NULL,
    CONSTRAINT rh_pagos_check CHECK (((bruto)::numeric = (((((isr)::numeric + (imss)::numeric) + COALESCE((vivienda)::numeric, (0)::numeric)) + (otros)::numeric) + (neto)::numeric))),
    CONSTRAINT rh_pagos_control_check CHECK ((control = 'Válido'::text))
);

ALTER TABLE ONLY privado.rh_pagos FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE privado.rh_pagos IS 'Depósitos documentados. Vivienda sin dato y retención cero se distinguen.';

COMMENT ON COLUMN privado.rh_pagos.folio IS 'Identificador único del comprobante de origen';

COMMENT ON COLUMN privado.rh_pagos.clave IS 'Identificador interno de la persona titular';

COMMENT ON COLUMN privado.rh_pagos.fecha IS 'Fecha efectiva del movimiento';

COMMENT ON COLUMN privado.rh_pagos.bruto IS 'Percepciones en MXN antes de retenciones';

COMMENT ON COLUMN privado.rh_pagos.isr IS 'Impuesto sobre la renta retenido en MXN';

COMMENT ON COLUMN privado.rh_pagos.imss IS 'Cuota obrera retenida en MXN';

COMMENT ON COLUMN privado.rh_pagos.vivienda IS 'Retención de vivienda en MXN. Nulo si se desconoce, cero si no se retuvo';

COMMENT ON COLUMN privado.rh_pagos.otros IS 'Otras deducciones en MXN';

COMMENT ON COLUMN privado.rh_pagos.neto IS 'Depósito acreditado en MXN, excluye vales';

COMMENT ON COLUMN privado.rh_pagos.control IS 'Resultado validado del comprobante';

CREATE TABLE privado.rh_vacaciones (
    folio privado.rh_texto NOT NULL,
    clave text NOT NULL,
    inicio date NOT NULL,
    fin date NOT NULL,
    dias integer NOT NULL,
    ciclo date NOT NULL,
    control text NOT NULL,
    nota privado.rh_texto,
    CONSTRAINT rh_vacaciones_check CHECK (((ciclo <= inicio) AND ((dias >= 1) AND (dias <= ((fin - inicio) + 1))))),
    CONSTRAINT rh_vacaciones_control_check CHECK ((control = 'Válido'::text))
);

ALTER TABLE ONLY privado.rh_vacaciones FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE privado.rh_vacaciones IS 'Días ya disfrutados a partir de comprobantes, por ciclo y persona.';

COMMENT ON COLUMN privado.rh_vacaciones.folio IS 'Identificador único del comprobante de origen';

COMMENT ON COLUMN privado.rh_vacaciones.clave IS 'Identificador interno de la persona titular';

COMMENT ON COLUMN privado.rh_vacaciones.inicio IS 'Primer día de ausencia';

COMMENT ON COLUMN privado.rh_vacaciones.fin IS 'Último día de ausencia inclusivo';

COMMENT ON COLUMN privado.rh_vacaciones.dias IS 'Días hábiles disfrutados, sin reservas pendientes';

COMMENT ON COLUMN privado.rh_vacaciones.ciclo IS 'Aniversario que inicia el ciclo vacacional';

COMMENT ON COLUMN privado.rh_vacaciones.control IS 'Resultado validado del comprobante';

COMMENT ON COLUMN privado.rh_vacaciones.nota IS 'Observación opcional del cierre';

CREATE TABLE public.areas_cobertura (
    area text NOT NULL,
    minimo_presentes integer NOT NULL,
    CONSTRAINT areas_cobertura_minimo_presentes_check CHECK ((minimo_presentes >= 1))
);

ALTER TABLE ONLY public.areas_cobertura FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.areas_cobertura IS 'Mínimos efectivos por área de almacén';

COMMENT ON COLUMN public.areas_cobertura.area IS 'Área operativa única';

COMMENT ON COLUMN public.areas_cobertura.minimo_presentes IS 'Personas requeridas cada día hábil';

CREATE VIEW public.bases_nomina WITH (security_invoker='true', security_barrier='true') AS
 SELECT emp_id,
    factor,
    sbc
   FROM privado.bases_visibles() bases_visibles(emp_id, factor, sbc);

COMMENT ON VIEW public.bases_nomina IS 'SBC y factor exactos del titular; lectura global solo de RH.';

COMMENT ON COLUMN public.bases_nomina.emp_id IS 'Clave interna de la persona simulada. Enlaza con public.tbl_empleados.emp_id del padrón.';

COMMENT ON COLUMN public.bases_nomina.factor IS 'Factor de integración del salario, sin unidad. Texto con diez decimales para conservar la precisión.';

COMMENT ON COLUMN public.bases_nomina.sbc IS 'Salario base de cotización diario de la simulación, en MXN. Texto con dos decimales.';

CREATE TABLE public.tbl_empleados (
    emp_id text NOT NULL,
    alias text NOT NULL,
    rfc text NOT NULL,
    area text NOT NULL,
    rol text NOT NULL,
    ingreso date NOT NULL,
    sd numeric(14,2) NOT NULL,
    anios integer NOT NULL,
    derecho integer NOT NULL,
    laborados integer NOT NULL,
    factor numeric(18,10) NOT NULL,
    sbc numeric(14,2) NOT NULL,
    CONSTRAINT empleados_alias_check CHECK ((btrim(alias) <> ''::text)),
    CONSTRAINT empleados_bases CHECK (((anios >= 0) AND (derecho >= 0) AND (laborados > 0) AND (factor >= (1)::numeric) AND (sbc > (0)::numeric))),
    CONSTRAINT empleados_emp_id_check CHECK ((emp_id ~ '^E(0[1-9]|10)$'::text)),
    CONSTRAINT empleados_ingreso_check CHECK ((ingreso <= '2026-12-01'::date)),
    CONSTRAINT empleados_rfc_check CHECK ((rfc ~ '^[A-Z]{4}[0-9]{6}[A-Z0-9]{3}$'::text)),
    CONSTRAINT empleados_rol_check CHECK ((rol = ANY (ARRAY['empleado'::text, 'supervisor'::text, 'rh'::text]))),
    CONSTRAINT empleados_sd_check CHECK (((sd >= 315.04) AND (sd < 'Infinity'::numeric)))
);

ALTER TABLE ONLY public.tbl_empleados FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.tbl_empleados IS 'Padrón sintético fijo de diez personas';

COMMENT ON COLUMN public.tbl_empleados.emp_id IS 'Clave natural interna';

COMMENT ON COLUMN public.tbl_empleados.alias IS 'Identificador visual de prueba';

COMMENT ON COLUMN public.tbl_empleados.rfc IS 'RFC sin validez fiscal, reservado al importador';

COMMENT ON COLUMN public.tbl_empleados.area IS 'Adscripción del empleado para permisos y cobertura';

COMMENT ON COLUMN public.tbl_empleados.rol IS 'Perfil autorizado frente a app_metadata';

COMMENT ON COLUMN public.tbl_empleados.ingreso IS 'Fecha de alta laboral';

COMMENT ON COLUMN public.tbl_empleados.sd IS 'Salario diario fijo en pesos';

COMMENT ON COLUMN public.tbl_empleados.anios IS 'Aniversarios al corte';

COMMENT ON COLUMN public.tbl_empleados.derecho IS 'Días ganados según LFT';

COMMENT ON COLUMN public.tbl_empleados.laborados IS 'Días laborados del año proyectado';

COMMENT ON COLUMN public.tbl_empleados.factor IS 'Factor de integración a diez decimales';

COMMENT ON COLUMN public.tbl_empleados.sbc IS 'Salario base de cotización diario en MXN';

CREATE TABLE public.tbl_solicitudes_vac (
    sol_id text DEFAULT (gen_random_uuid())::text NOT NULL,
    emp_id text NOT NULL,
    area text NOT NULL,
    inicio date NOT NULL,
    fin date NOT NULL,
    estado text DEFAULT 'Pendiente'::text NOT NULL,
    dias bigint NOT NULL,
    motivo text,
    validacion_cierre text,
    actualizado timestamp with time zone DEFAULT statement_timestamp() NOT NULL,
    CONSTRAINT solicitudes_check CHECK (((fin >= inicio) AND (fin <= '2027-01-29'::date))),
    CONSTRAINT solicitudes_dias_check CHECK ((dias > 0)),
    CONSTRAINT solicitudes_estado_check CHECK ((estado = ANY (ARRAY['Aprobada'::text, 'Pendiente'::text, 'Rechazada'::text]))),
    CONSTRAINT solicitudes_inicio_check CHECK ((inicio >= '2026-12-21'::date)),
    CONSTRAINT solicitudes_motivo_check CHECK (((char_length(motivo) >= 1) AND (char_length(motivo) <= 240)))
);

ALTER TABLE ONLY public.tbl_solicitudes_vac FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.tbl_solicitudes_vac IS 'Historial de vacaciones del ciclo al corte';

COMMENT ON COLUMN public.tbl_solicitudes_vac.sol_id IS 'Folio de origen o UUID para alta en línea';

COMMENT ON COLUMN public.tbl_solicitudes_vac.emp_id IS 'Solicitante';

COMMENT ON COLUMN public.tbl_solicitudes_vac.area IS 'Área coincidente con el padrón';

COMMENT ON COLUMN public.tbl_solicitudes_vac.inicio IS 'Inicio incluido';

COMMENT ON COLUMN public.tbl_solicitudes_vac.fin IS 'Fin incluido';

COMMENT ON COLUMN public.tbl_solicitudes_vac.estado IS 'Estado del permiso';

COMMENT ON COLUMN public.tbl_solicitudes_vac.dias IS 'Días hábiles del intervalo';

COMMENT ON COLUMN public.tbl_solicitudes_vac.motivo IS 'Justificación al resolver el folio';

COMMENT ON COLUMN public.tbl_solicitudes_vac.validacion_cierre IS 'Resultado al importar o resolver, nulo mientras esté pendiente';

COMMENT ON COLUMN public.tbl_solicitudes_vac.actualizado IS 'Instante de la última decisión';

CREATE VIEW public.solicitudes WITH (security_invoker='true') AS
 SELECT sol_id,
    emp_id,
    ( SELECT e.alias
           FROM public.tbl_empleados e
          WHERE (e.emp_id = s.emp_id)) AS alias,
    area,
    inicio,
    fin,
    estado,
    dias,
        CASE
            WHEN (estado = 'Pendiente'::text) THEN privado.estado_folio(sol_id)
            ELSE validacion_cierre
        END AS validacion,
    motivo,
    actualizado
   FROM public.tbl_solicitudes_vac s;

COMMENT ON VIEW public.solicitudes IS 'Permisos visibles por titular o RH';

COMMENT ON COLUMN public.solicitudes.sol_id IS 'Folio del libro o UUID de la solicitud en línea';

COMMENT ON COLUMN public.solicitudes.emp_id IS 'Clave de la persona solicitante';

COMMENT ON COLUMN public.solicitudes.alias IS 'Nombre de presentación';

COMMENT ON COLUMN public.solicitudes.area IS 'Área responsable de la cobertura';

COMMENT ON COLUMN public.solicitudes.inicio IS 'Primera fecha del intervalo incluido';

COMMENT ON COLUMN public.solicitudes.fin IS 'Última fecha del intervalo incluido';

COMMENT ON COLUMN public.solicitudes.estado IS 'Pendiente, Aprobada o Rechazada';

COMMENT ON COLUMN public.solicitudes.dias IS 'Días hábiles del permiso';

COMMENT ON COLUMN public.solicitudes.validacion IS 'Viabilidad actual si está pendiente o diagnóstico al cierre';

COMMENT ON COLUMN public.solicitudes.motivo IS 'Justificación de la decisión';

COMMENT ON COLUMN public.solicitudes.actualizado IS 'Instante de alta o resolución';

CREATE VIEW public.cola_rh WITH (security_invoker='true') AS
 SELECT
        CASE
            WHEN (validacion = 'Viable'::text) THEN 4
            ELSE 2
        END AS prioridad,
    'Vacaciones'::text AS tipo,
    sol_id AS folio,
    emp_id,
    area,
    inicio AS fecha,
    validacion AS detalle
   FROM public.solicitudes s
  WHERE ((estado = 'Pendiente'::text) AND (( SELECT (privado.contexto()).rol AS rol) = 'rh'::text))
  ORDER BY
        CASE
            WHEN (validacion = 'Viable'::text) THEN 4
            ELSE 2
        END, inicio, sol_id
 LIMIT 8;

COMMENT ON VIEW public.cola_rh IS 'Ocho permisos pendientes por gravedad, fecha y folio, sin completar con filas vacías';

COMMENT ON COLUMN public.cola_rh.prioridad IS 'Orden de atención ascendente de uno a cuatro';

COMMENT ON COLUMN public.cola_rh.tipo IS 'Vacaciones: permiso pendiente de decisión';

COMMENT ON COLUMN public.cola_rh.folio IS 'Identificador del permiso';

COMMENT ON COLUMN public.cola_rh.emp_id IS 'Clave del titular de la alerta';

COMMENT ON COLUMN public.cola_rh.area IS 'Área responsable de la atención';

COMMENT ON COLUMN public.cola_rh.fecha IS 'Inicio del permiso';

COMMENT ON COLUMN public.cola_rh.detalle IS 'Validación vigente del permiso';

CREATE TABLE public.controles_excel (
    orden smallint NOT NULL,
    referencia text NOT NULL,
    nombre text NOT NULL,
    resultado numeric NOT NULL,
    unidad text NOT NULL,
    clasificacion text NOT NULL,
    libro_sha256 text NOT NULL,
    CONSTRAINT controles_excel_check CHECK ((referencia = ('Auditoria_Control!C'::text || (orden)::text))),
    CONSTRAINT controles_excel_check1 CHECK (((resultado <> (0)::numeric) = (clasificacion = 'revisar'::text))),
    CONSTRAINT controles_excel_clasificacion_check CHECK ((clasificacion = ANY (ARRAY['conciliado'::text, 'revisar'::text, 'informativo'::text]))),
    CONSTRAINT controles_excel_libro_sha256_check CHECK ((libro_sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT controles_excel_orden_check CHECK (((orden >= 8) AND (orden <= 40))),
    CONSTRAINT controles_excel_resultado_check CHECK (((resultado >= (0)::numeric) AND (resultado < 'Infinity'::numeric))),
    CONSTRAINT controles_excel_unidad_check CHECK ((unidad = ANY (ARRAY['Registros'::text, 'MXN'::text])))
);

ALTER TABLE ONLY public.controles_excel FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.controles_excel IS 'Desviaciones guardadas en el libro al corte. Ver v_auditoria_control para comprobaciones en vivo.';

COMMENT ON COLUMN public.controles_excel.orden IS 'Número de fila de la hoja';

COMMENT ON COLUMN public.controles_excel.referencia IS 'Hoja y celda de evidencia';

COMMENT ON COLUMN public.controles_excel.nombre IS 'Condición del libro';

COMMENT ON COLUMN public.controles_excel.resultado IS 'Desviación al recalcular en Microsoft Excel';

COMMENT ON COLUMN public.controles_excel.unidad IS 'Registros o pesos';

COMMENT ON COLUMN public.controles_excel.clasificacion IS 'Estado al corte sin inferir disponibilidad de documentos';

COMMENT ON COLUMN public.controles_excel.libro_sha256 IS 'SHA-256 de la fuente al corte';

CREATE VIEW public.creditos_nomina WITH (security_invoker='true', security_barrier='true') AS
 SELECT folio,
    clave AS emp_id,
    desde,
    hasta,
    tipo,
    aviso,
    ((esperado)::numeric(17,2))::text AS esperado,
    ((retenido)::numeric(17,2))::text AS retenido,
    control
   FROM privado.rh_creditos
  WHERE (instituto = 'Infonavit'::text);

COMMENT ON VIEW public.creditos_nomina IS 'INFONAVIT por titular y vigencia; importes documentados en MXN. La fuente no registra saldo insoluto.';

COMMENT ON COLUMN public.creditos_nomina.folio IS 'Clave única del comprobante de origen';

COMMENT ON COLUMN public.creditos_nomina.emp_id IS 'Clave del titular en el padrón';

COMMENT ON COLUMN public.creditos_nomina.desde IS 'Primer día de vigencia inclusivo';

COMMENT ON COLUMN public.creditos_nomina.hasta IS 'Último día de vigencia inclusivo';

COMMENT ON COLUMN public.creditos_nomina.tipo IS 'Modalidad indicada en el aviso';

COMMENT ON COLUMN public.creditos_nomina.aviso IS 'Identificador del aviso de descuento';

COMMENT ON COLUMN public.creditos_nomina.esperado IS 'Importe esperado de la fuente en MXN, exacto a dos decimales';

COMMENT ON COLUMN public.creditos_nomina.retenido IS 'Importe retenido documentado en MXN, exacto a dos decimales';

COMMENT ON COLUMN public.creditos_nomina.control IS 'Estado registrado de la conciliación';

CREATE TABLE public.dias_festivos (
    fecha date NOT NULL,
    nombre text NOT NULL,
    CONSTRAINT dias_festivos_nombre_check CHECK ((btrim(nombre) <> ''::text))
);

ALTER TABLE ONLY public.dias_festivos FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.dias_festivos IS 'Días no laborables en la ventana del libro; no es un calendario nacional exhaustivo';

COMMENT ON COLUMN public.dias_festivos.fecha IS 'Día excluido del cómputo';

COMMENT ON COLUMN public.dias_festivos.nombre IS 'Motivo declarado en Parametros_Ley';

CREATE TABLE public.libro_hojas (
    orden smallint NOT NULL,
    hoja text NOT NULL,
    funcion text NOT NULL,
    objeto_sql text NOT NULL,
    destino text NOT NULL,
    CONSTRAINT libro_hojas_destino_check CHECK ((destino ~ '^[a-z]+(&[a-z]+=[a-z]+)*$'::text)),
    CONSTRAINT libro_hojas_orden_check CHECK ((orden > 0))
);

ALTER TABLE ONLY public.libro_hojas FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.libro_hojas IS 'Querubín Logistics · índice del libro por hoja, función y ruta del portal de RH.';

COMMENT ON COLUMN public.libro_hojas.orden IS 'Orden del libro de origen';

COMMENT ON COLUMN public.libro_hojas.hoja IS 'Nombre de la pestaña del maestro';

COMMENT ON COLUMN public.libro_hojas.funcion IS 'Consulta o decisión de RH';

COMMENT ON COLUMN public.libro_hojas.objeto_sql IS 'Relación o función que resuelve la consulta';

COMMENT ON COLUMN public.libro_hojas.destino IS 'Valor de vista y filtros internos del portal';

CREATE TABLE public.meta_carga (
    lote text NOT NULL,
    workbook_sha256 text NOT NULL,
    fecha timestamp with time zone DEFAULT statement_timestamp() NOT NULL,
    empleados bigint NOT NULL,
    areas bigint NOT NULL,
    nomina bigint NOT NULL,
    solicitudes bigint NOT NULL,
    verificaciones jsonb NOT NULL,
    CONSTRAINT meta_carga_areas_check CHECK ((areas = 5)),
    CONSTRAINT meta_carga_check CHECK ((workbook_sha256 = lote)),
    CONSTRAINT meta_carga_empleados_check CHECK ((empleados = 10)),
    CONSTRAINT meta_carga_lote_check CHECK ((lote ~ '^[a-f0-9]{64}$'::text)),
    CONSTRAINT meta_carga_nomina_check CHECK ((nomina = 20)),
    CONSTRAINT meta_carga_solicitudes_check CHECK ((solicitudes = 13)),
    CONSTRAINT meta_carga_verificaciones_check CHECK ((jsonb_typeof(verificaciones) = 'object'::text))
);

ALTER TABLE ONLY public.meta_carga FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.meta_carga IS 'Querubín Logistics · conciliación al publicar un lote certificado';

COMMENT ON COLUMN public.meta_carga.lote IS 'Clave idempotente del origen';

COMMENT ON COLUMN public.meta_carga.workbook_sha256 IS 'SHA-256 hexadecimal de los bytes del libro certificado';

COMMENT ON COLUMN public.meta_carga.fecha IS 'Fecha y hora de incorporación del lote';

COMMENT ON COLUMN public.meta_carga.empleados IS 'Titulares validados';

COMMENT ON COLUMN public.meta_carga.areas IS 'Áreas únicas del padrón';

COMMENT ON COLUMN public.meta_carga.nomina IS 'Recibos conciliados';

COMMENT ON COLUMN public.meta_carga.solicitudes IS 'Solicitudes recibidas del libro';

COMMENT ON COLUMN public.meta_carga.verificaciones IS 'Totales de control, vales separados y diferencia absoluta en MXN';

CREATE VIEW public.mi_perfil WITH (security_invoker='true') AS
 SELECT tbl_empleados.emp_id,
    tbl_empleados.alias,
    tbl_empleados.area,
    tbl_empleados.rol
   FROM public.tbl_empleados
  WHERE (tbl_empleados.emp_id = ( SELECT (privado.contexto()).emp_id AS emp_id))
UNION ALL
 SELECT NULL::text AS emp_id,
    'Nómina'::text AS alias,
    NULL::text AS area,
    'nomina'::text AS rol
  WHERE (( SELECT (privado.contexto()).rol AS rol) = 'nomina'::text);

COMMENT ON VIEW public.mi_perfil IS 'Perfil efectivo de la sesión confirmada';

COMMENT ON COLUMN public.mi_perfil.emp_id IS 'Clave vinculada al sujeto de la sesión';

COMMENT ON COLUMN public.mi_perfil.alias IS 'Nombre de presentación';

COMMENT ON COLUMN public.mi_perfil.area IS 'Área operativa de la sesión';

COMMENT ON COLUMN public.mi_perfil.rol IS 'Perfil confirmado contra el padrón';

CREATE TABLE public.parametros_ley (
    clave text NOT NULL,
    valor numeric(18,8),
    fecha date,
    texto text,
    concepto text NOT NULL,
    fuente text NOT NULL,
    vigencia date NOT NULL,
    origen text NOT NULL,
    CONSTRAINT parametros_ley_check CHECK ((num_nonnulls(valor, fecha, texto) = 1)),
    CONSTRAINT parametros_ley_texto_check CHECK ((btrim(texto) <> ''::text)),
    CONSTRAINT parametros_ley_valor_check CHECK (((valor > (0)::numeric) AND (valor < 'Infinity'::numeric)))
);

ALTER TABLE ONLY public.parametros_ley FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.parametros_ley IS 'Parametros_Ley · valores tipados del ejercicio certificado';

COMMENT ON COLUMN public.parametros_ley.clave IS 'Nombre en el modelo de cálculo';

COMMENT ON COLUMN public.parametros_ley.valor IS 'Magnitud decimal sin conversión binaria';

COMMENT ON COLUMN public.parametros_ley.fecha IS 'Fecha de corte o de ventana';

COMMENT ON COLUMN public.parametros_ley.texto IS 'Clave de quincena en el libro';

COMMENT ON COLUMN public.parametros_ley.concepto IS 'Descripción de la hoja de parámetros';

COMMENT ON COLUMN public.parametros_ley.fuente IS 'Institución, norma o criterio del escenario';

COMMENT ON COLUMN public.parametros_ley.vigencia IS 'Inicio de aplicación en el ejercicio';

COMMENT ON COLUMN public.parametros_ley.origen IS 'Celda del libro vinculada al lote';

CREATE VIEW public.recibos WITH (security_invoker='true', security_barrier='true') AS
 SELECT emp_id,
    periodo_id,
    area,
    (sueldo)::text AS sueldo,
    (aguinaldo)::text AS aguinaldo,
    (prima)::text AS prima,
    (vales)::text AS vales,
    (gravado)::text AS gravado,
    (mensual)::text AS mensual,
    (isr_bruto)::text AS isr_bruto,
    (subsidio)::text AS subsidio,
    (isr)::text AS isr,
    (sbc)::text AS sbc,
    cotizados,
    (imss)::text AS imss,
    (neto)::text AS neto
   FROM public.tbl_nomina_quincenal n;

COMMENT ON VIEW public.recibos IS 'Recibos propios o globales para RH y nómina, importes exactos en MXN como texto';

COMMENT ON COLUMN public.recibos.emp_id IS 'Titular del recibo';

COMMENT ON COLUMN public.recibos.periodo_id IS 'Quincena de diciembre de 2026';

COMMENT ON COLUMN public.recibos.area IS 'Área del titular';

COMMENT ON COLUMN public.recibos.sueldo IS 'Importe ordinario en MXN';

COMMENT ON COLUMN public.recibos.aguinaldo IS 'Gratificación proporcional en MXN';

COMMENT ON COLUMN public.recibos.prima IS 'Prima vacacional anual en MXN';

COMMENT ON COLUMN public.recibos.vales IS 'Despensa en MXN separada del depósito';

COMMENT ON COLUMN public.recibos.gravado IS 'Base gravada de la quincena en MXN';

COMMENT ON COLUMN public.recibos.mensual IS 'Base mensual del subsidio en MXN';

COMMENT ON COLUMN public.recibos.isr_bruto IS 'ISR antes de subsidio en MXN';

COMMENT ON COLUMN public.recibos.subsidio IS 'Crédito aplicado en MXN';

COMMENT ON COLUMN public.recibos.isr IS 'Retención efectiva en MXN';

COMMENT ON COLUMN public.recibos.sbc IS 'Salario base de cotización diario topado en MXN';

COMMENT ON COLUMN public.recibos.cotizados IS 'Días naturales cotizados';

COMMENT ON COLUMN public.recibos.imss IS 'Cuota obrera de la quincena en MXN';

COMMENT ON COLUMN public.recibos.neto IS 'Depósito bancario en MXN sin vales';

CREATE VIEW public.resumen_rh WITH (security_invoker='true') AS
 SELECT ( SELECT count(*) AS count
           FROM public.tbl_empleados) AS empleados,
    ( SELECT ((sum(n.neto))::numeric(14,2))::text AS sum
           FROM public.tbl_nomina_quincenal n) AS deposito,
    ( SELECT ((sum(n.neto))::numeric(14,2))::text AS sum
           FROM public.tbl_nomina_quincenal n
          WHERE (n.periodo_id = privado.periodo('Qordinaria'::text))) AS neto_q23,
    ( SELECT ((sum(n.neto))::numeric(14,2))::text AS sum
           FROM public.tbl_nomina_quincenal n
          WHERE (n.periodo_id = privado.periodo('Qextra'::text))) AS neto_q24,
    ( SELECT count(*) AS count
           FROM public.tbl_solicitudes_vac s
          WHERE (s.estado = 'Pendiente'::text)) AS pendientes,
    ( SELECT max(s.actualizado) AS max
           FROM public.tbl_solicitudes_vac s) AS actualizado
  WHERE (( SELECT (privado.contexto()).rol AS rol) = 'rh'::text);

COMMENT ON VIEW public.resumen_rh IS 'Cinco indicadores del contrato (padrón, depósito, netos de quincena y pendientes) y último cambio de solicitud';

COMMENT ON COLUMN public.resumen_rh.empleados IS 'Tamaño del padrón al corte';

COMMENT ON COLUMN public.resumen_rh.deposito IS 'Depósito total sin vales en MXN';

COMMENT ON COLUMN public.resumen_rh.neto_q23 IS 'Depósito de la primera quincena en MXN';

COMMENT ON COLUMN public.resumen_rh.neto_q24 IS 'Depósito de la segunda quincena en MXN';

COMMENT ON COLUMN public.resumen_rh.pendientes IS 'Permisos pendientes de decisión';

COMMENT ON COLUMN public.resumen_rh.actualizado IS 'Instante del cambio de solicitud más reciente';

CREATE VIEW public.saldos WITH (security_invoker='true') AS
 WITH personal AS (
         SELECT tbl_empleados.emp_id,
            tbl_empleados.alias,
            tbl_empleados.area,
            tbl_empleados.ingreso,
            (EXTRACT(year FROM age((privado.fecha('Corte'::text))::timestamp with time zone, (tbl_empleados.ingreso)::timestamp with time zone)))::integer AS anios
           FROM public.tbl_empleados
        ), calendario AS (
         SELECT p.emp_id,
            p.alias,
            p.area,
            p.ingreso,
            p.anios,
            privado.derecho(p.anios) AS derecho,
            (COALESCE(( SELECT sum(s.dias) AS sum
                   FROM public.tbl_solicitudes_vac s
                  WHERE ((s.emp_id = p.emp_id) AND (s.estado = 'Aprobada'::text))), (0)::numeric))::integer AS aprobados
           FROM personal p
        )
 SELECT emp_id,
    alias,
    area,
    ingreso,
    anios,
    derecho,
    aprobados,
    ((derecho - aprobados) -
        CASE
            WHEN ((SESSION_USER = 'postgres'::name) AND (CURRENT_USER = 'postgres'::name) AND (NULLIF(current_setting('request.jwt.claims'::text, true), ''::text) IS NULL)) THEN ( SELECT (COALESCE(sum(v.dias), (0)::bigint))::integer AS "coalesce"
               FROM privado.rh_vacaciones v
              WHERE ((v.clave = c.emp_id) AND (privado.fecha('Corte'::text) >= v.ciclo) AND (privado.fecha('Corte'::text) < ((v.ciclo + '1 year'::interval))::date)))
            ELSE privado.dias_cerrados(emp_id)
        END) AS saldo
   FROM calendario c;

COMMENT ON VIEW public.saldos IS 'Disponibilidad del ciclo según los folios que ya se aprobaron';

COMMENT ON COLUMN public.saldos.emp_id IS 'Titular del saldo';

COMMENT ON COLUMN public.saldos.alias IS 'Nombre de presentación';

COMMENT ON COLUMN public.saldos.area IS 'Área del titular';

COMMENT ON COLUMN public.saldos.ingreso IS 'Inicio de la relación laboral';

COMMENT ON COLUMN public.saldos.anios IS 'Aniversarios cumplidos a la fecha de corte';

COMMENT ON COLUMN public.saldos.derecho IS 'Días de vacaciones del ciclo';

COMMENT ON COLUMN public.saldos.aprobados IS 'Días hábiles ya autorizados';

COMMENT ON COLUMN public.saldos.saldo IS 'Derecho menos días aprobados y días ya disfrutados del ciclo, sin restar pendientes.';

CREATE TABLE public.tabla_vacaciones_lft (
    anios_desde integer NOT NULL,
    anios_hasta integer NOT NULL,
    dias_ley integer NOT NULL,
    CONSTRAINT tabla_vacaciones_lft_anios_desde_check CHECK ((anios_desde > 0)),
    CONSTRAINT tabla_vacaciones_lft_check CHECK ((anios_hasta >= anios_desde)),
    CONSTRAINT tabla_vacaciones_lft_dias_ley_check CHECK ((dias_ley > 0))
);

ALTER TABLE ONLY public.tabla_vacaciones_lft FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.tabla_vacaciones_lft IS 'LFT art. 76 · días de vacaciones por aniversario';

COMMENT ON COLUMN public.tabla_vacaciones_lft.anios_desde IS 'Primer aniversario del rango inclusive';

COMMENT ON COLUMN public.tabla_vacaciones_lft.anios_hasta IS 'Último aniversario del rango inclusive';

COMMENT ON COLUMN public.tabla_vacaciones_lft.dias_ley IS 'Días hábiles del derecho anual';

CREATE TABLE public.tarifa_isr_quincenal (
    tramo integer NOT NULL,
    limite_inferior numeric(14,2) NOT NULL,
    limite_superior numeric(14,2),
    cuota_fija numeric(14,2) NOT NULL,
    tasa_marginal numeric(12,8) NOT NULL,
    fuente text NOT NULL,
    CONSTRAINT tarifa_isr_quincenal_check CHECK ((limite_superior >= limite_inferior)),
    CONSTRAINT tarifa_isr_quincenal_cuota_fija_check CHECK ((cuota_fija >= (0)::numeric)),
    CONSTRAINT tarifa_isr_quincenal_limite_inferior_check CHECK ((limite_inferior > (0)::numeric)),
    CONSTRAINT tarifa_isr_quincenal_tasa_marginal_check CHECK (((tasa_marginal >= (0)::numeric) AND (tasa_marginal <= (1)::numeric))),
    CONSTRAINT tarifa_isr_quincenal_tramo_check CHECK ((tramo > 0))
);

ALTER TABLE ONLY public.tarifa_isr_quincenal FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.tarifa_isr_quincenal IS 'Tarifa SAT de quince días, Anexo 8 RMF 2026 B.IV';

COMMENT ON COLUMN public.tarifa_isr_quincenal.tramo IS 'Orden del tramo de ISR';

COMMENT ON COLUMN public.tarifa_isr_quincenal.limite_inferior IS 'MXN, inclusive';

COMMENT ON COLUMN public.tarifa_isr_quincenal.limite_superior IS 'MXN, inclusive; nulo indica en adelante';

COMMENT ON COLUMN public.tarifa_isr_quincenal.cuota_fija IS 'ISR fijo en pesos';

COMMENT ON COLUMN public.tarifa_isr_quincenal.tasa_marginal IS 'Fracción sobre excedente del límite inferior';

COMMENT ON COLUMN public.tarifa_isr_quincenal.fuente IS 'Publicación del SAT en el DOF';

CREATE TABLE public.tbl_auditoria (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    sol_id text NOT NULL,
    actor uuid,
    instante timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    anterior jsonb,
    nuevo jsonb NOT NULL
);

ALTER TABLE ONLY public.tbl_auditoria FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE public.tbl_auditoria IS 'Bitácora de inserción y transición de solicitudes';

COMMENT ON COLUMN public.tbl_auditoria.id IS 'Identificador único del evento';

COMMENT ON COLUMN public.tbl_auditoria.sol_id IS 'Folio afectado';

COMMENT ON COLUMN public.tbl_auditoria.actor IS 'Usuario de Auth, nulo exclusivamente al importar';

COMMENT ON COLUMN public.tbl_auditoria.instante IS 'Momento real del evento';

COMMENT ON COLUMN public.tbl_auditoria.anterior IS 'Situación previa a resolver';

COMMENT ON COLUMN public.tbl_auditoria.nuevo IS 'Fila posterior al cambio';

CREATE VIEW public.v_auditoria_control WITH (security_invoker='true') AS
 SELECT estado_global,
    diff,
    recibos_recalculados,
    plantilla,
    claves,
    salarios,
    periodos,
    credito_fiscal,
    aprobadas,
    cobertura,
    huerfanos,
    bases_laborales,
    parametros
   FROM privado.control() control(estado_global, diff, recibos_recalculados, plantilla, claves, salarios, periodos, credito_fiscal, aprobadas, cobertura, huerfanos, bases_laborales, parametros);

COMMENT ON VIEW public.v_auditoria_control IS 'Auditoria_Control · compuertas vivas solo para RH';

COMMENT ON COLUMN public.v_auditoria_control.estado_global IS 'GATE OK solo con todas las desviaciones en cero';

COMMENT ON COLUMN public.v_auditoria_control.diff IS 'Suma de diferencias absolutas por recibo en MXN';

COMMENT ON COLUMN public.v_auditoria_control.recibos_recalculados IS 'Recibos idénticos al recálculo completo en PostgreSQL';

COMMENT ON COLUMN public.v_auditoria_control.plantilla IS 'Diferencia absoluta de personas';

COMMENT ON COLUMN public.v_auditoria_control.claves IS 'RFC o claves omitidas o repetidas';

COMMENT ON COLUMN public.v_auditoria_control.salarios IS 'Sueldos diarios inferiores al mínimo';

COMMENT ON COLUMN public.v_auditoria_control.periodos IS 'Quincenas faltantes o divergentes';

COMMENT ON COLUMN public.v_auditoria_control.credito_fiscal IS 'Subsidios fuera del ISR causado';

COMMENT ON COLUMN public.v_auditoria_control.aprobadas IS 'Inviabilidad de aprobadas o error de calendario';

COMMENT ON COLUMN public.v_auditoria_control.cobertura IS 'Días y áreas bajo mínimo';

COMMENT ON COLUMN public.v_auditoria_control.huerfanos IS 'Filas operativas sin adscripción coincidente';

COMMENT ON COLUMN public.v_auditoria_control.bases_laborales IS 'Bases sin paridad con LFT y salario';

COMMENT ON COLUMN public.v_auditoria_control.parametros IS 'Inconsistencias en las referencias de cálculo';

CREATE TABLE staging.rechazos (
    _lote text NOT NULL,
    _origen text NOT NULL,
    _fila bigint NOT NULL,
    motivo text NOT NULL
);

ALTER TABLE ONLY staging.rechazos FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE staging.rechazos IS 'Cargas rechazadas sin publicación parcial';

COMMENT ON COLUMN staging.rechazos._lote IS 'Huella reportada por el exportador';

COMMENT ON COLUMN staging.rechazos._origen IS 'Entidad o control del lote';

COMMENT ON COLUMN staging.rechazos._fila IS 'Fila de origen, cero para el control del lote';

COMMENT ON COLUMN staging.rechazos.motivo IS 'Causa del rechazo sin contenido personal';

CREATE TABLE staging.registros (
    _lote text NOT NULL,
    _origen text NOT NULL,
    _fila bigint NOT NULL,
    dato jsonb NOT NULL,
    CONSTRAINT registros__fila_check CHECK ((_fila >= 2)),
    CONSTRAINT registros__lote_check CHECK ((_lote ~ '^[a-f0-9]{64}$'::text)),
    CONSTRAINT registros__origen_check CHECK ((_origen = ANY (ARRAY['empleados'::text, 'nomina'::text, 'solicitudes'::text]))),
    CONSTRAINT registros_dato_check CHECK ((jsonb_typeof(dato) = 'object'::text))
);

ALTER TABLE ONLY staging.registros FORCE ROW LEVEL SECURITY;

COMMENT ON TABLE staging.registros IS 'Filas del libro certificado antes de conversión';

COMMENT ON COLUMN staging.registros._lote IS 'SHA-256 del libro de origen';

COMMENT ON COLUMN staging.registros._origen IS 'Entidad según contrato de exportación';

COMMENT ON COLUMN staging.registros._fila IS 'Fila original, cabecera en 1';

COMMENT ON COLUMN staging.registros.dato IS 'Campos originales como cadenas, fechas ISO';

INSERT INTO public.areas_cobertura (area, minimo_presentes) VALUES ('Grupo 01', 1);
INSERT INTO public.areas_cobertura (area, minimo_presentes) VALUES ('Grupo 02', 1);
INSERT INTO public.areas_cobertura (area, minimo_presentes) VALUES ('Grupo 03', 1);
INSERT INTO public.areas_cobertura (area, minimo_presentes) VALUES ('Grupo 04', 1);
INSERT INTO public.areas_cobertura (area, minimo_presentes) VALUES ('Grupo 05', 1);

INSERT INTO public.dias_festivos (fecha, nombre) VALUES ('2026-12-25', 'Navidad');
INSERT INTO public.dias_festivos (fecha, nombre) VALUES ('2027-01-01', 'Año Nuevo');

INSERT INTO public.libro_hojas (orden, hoja, funcion, objeto_sql, destino) VALUES (1, 'Dashboard_RH', 'Resumen y consulta mensual', 'public.resumen_rh', 'nomina');
INSERT INTO public.libro_hojas (orden, hoja, funcion, objeto_sql, destino) VALUES (2, 'Recibo_Estado_Cuenta', 'Recibo por persona y quincena', 'public.recibos', 'nomina');
INSERT INTO public.libro_hojas (orden, hoja, funcion, objeto_sql, destino) VALUES (3, 'Parametros_Ley', 'Parámetros, tarifas y calendario', 'public.parametros_ley', 'nomina');
INSERT INTO public.libro_hojas (orden, hoja, funcion, objeto_sql, destino) VALUES (4, 'tbl_Empleados', 'Padrón, área y antigüedad', 'public.tbl_empleados', 'vacaciones');
INSERT INTO public.libro_hojas (orden, hoja, funcion, objeto_sql, destino) VALUES (5, 'tbl_Solicitudes_Vac', 'Resolver vacaciones por folio', 'public.tbl_solicitudes_vac', 'vacaciones');
INSERT INTO public.libro_hojas (orden, hoja, funcion, objeto_sql, destino) VALUES (6, 'tbl_Nomina_Quincenal', 'Desglose de quincenas simuladas', 'public.tbl_nomina_quincenal', 'nomina');
INSERT INTO public.libro_hojas (orden, hoja, funcion, objeto_sql, destino) VALUES (8, 'Auditoria_Control', 'Conciliación y desviaciones del corte', 'public.v_auditoria_control', 'nomina');
INSERT INTO public.libro_hojas (orden, hoja, funcion, objeto_sql, destino) VALUES (9, 'Pagos_RH', 'Recibos documentados', 'privado.rh_pagos', 'nomina');
INSERT INTO public.libro_hojas (orden, hoja, funcion, objeto_sql, destino) VALUES (10, 'Vacaciones_RH', 'Días disfrutados por ciclo', 'privado.rh_vacaciones', 'vacaciones');
INSERT INTO public.libro_hojas (orden, hoja, funcion, objeto_sql, destino) VALUES (17, 'Creditos_RH', 'Descuentos y vigencias', 'privado.rh_creditos', 'nomina');

INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('Corte', NULL, '2026-12-18', NULL, 'Fecha de revisión', 'Escenario', '2026-01-01', 'Parametros_Ley!C6');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('Udiaria', 117.31000000, NULL, NULL, 'UMA diaria', 'INEGI', '2026-02-01', 'Parametros_Ley!C7');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('Umensual', 3566.22000000, NULL, NULL, 'UMA mensual', 'INEGI', '2026-02-01', 'Parametros_Ley!C8');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('Uanual', 42794.64000000, NULL, NULL, 'UMA anual', 'INEGI', '2026-02-01', 'Parametros_Ley!C9');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('Minimo', 315.04000000, NULL, NULL, 'Salario diario', 'CONASAMI', '2026-01-01', 'Parametros_Ley!C10');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('DiasAnio', 365.00000000, NULL, NULL, 'Días del año', 'Escenario', '2026-01-01', 'Parametros_Ley!C11');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('DiasPago', 15.00000000, NULL, NULL, 'Días de sueldo', 'Escenario', '2026-01-01', 'Parametros_Ley!C12');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('DiasAgui', 15.00000000, NULL, NULL, 'Aguinaldo', 'LFT', '2026-01-01', 'Parametros_Ley!C13');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('TasaPrima', 0.25000000, NULL, NULL, 'Prima vacacional', 'LFT', '2026-01-01', 'Parametros_Ley!C14');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('ExAgui', 30.00000000, NULL, NULL, 'UMA exentas', 'LISR', '2026-01-01', 'Parametros_Ley!C15');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('ExPrima', 15.00000000, NULL, NULL, 'UMA exentas', 'LISR', '2026-01-01', 'Parametros_Ley!C16');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('LimSub', 11492.66000000, NULL, NULL, 'Umbral mensual', 'DOF · subsidio para el empleo 2026', '2026-01-01', 'Parametros_Ley!C17');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('TasaSub', 0.15020000, NULL, NULL, 'Subsidio', 'DOF · subsidio para el empleo 2026', '2026-01-01', 'Parametros_Ley!C18');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('MesSub', 30.40000000, NULL, NULL, 'Divisor mensual', 'DOF · subsidio para el empleo 2026', '2026-01-01', 'Parametros_Ley!C19');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('TopeSBC', 25.00000000, NULL, NULL, 'UMA por día', 'LSS', '2026-01-01', 'Parametros_Ley!C20');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('CuotaBase', 0.02375000, NULL, NULL, 'Tasa obrera', 'LSS', '2026-01-01', 'Parametros_Ley!C21');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('UmbralEM', 3.00000000, NULL, NULL, 'UMA por día', 'LSS', '2026-01-01', 'Parametros_Ley!C22');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('CuotaExtra', 0.00400000, NULL, NULL, 'Excedente', 'LSS', '2026-01-01', 'Parametros_Ley!C23');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('Monedero', 300.00000000, NULL, NULL, 'Vales por pago', 'Escenario', '2026-01-01', 'Parametros_Ley!C24');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('Cobertura', 1.00000000, NULL, NULL, 'Mínimo del área', 'Escenario', '2026-01-01', 'Parametros_Ley!C25');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('Plantilla', 10.00000000, NULL, NULL, 'Personas', 'Escenario', '2026-01-01', 'Parametros_Ley!C27');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('PrimerAnio', 12.00000000, NULL, NULL, 'Días al año', 'LFT', '2026-01-01', 'Parametros_Ley!C28');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('Bloque', 5.00000000, NULL, NULL, 'Años por bloque desde el sexto aniversario.', 'LFT art. 76', '2026-01-01', 'Parametros_Ley!C44');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('Qordinaria', NULL, NULL, '2026-Q23', 'Sueldo ordinario de diciembre.', 'Escenario', '2026-01-01', 'Parametros_Ley!C45');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('Qextra', NULL, NULL, '2026-Q24', 'Cierre proyectado con prima y aguinaldo.', 'Escenario', '2026-01-01', 'Parametros_Ley!C46');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('DiasMes', 31.00000000, NULL, NULL, 'Cotización del mes natural, LSS art. 29.', 'LSS art. 29', '2026-01-01', 'Parametros_Ley!C47');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('SubQuincena', 264.30000000, NULL, NULL, 'Tope por quincena, sin devolución en efectivo.', 'DOF · subsidio para el empleo 2026', '2026-01-01', 'Parametros_Ley!C48');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('DesdeVac', NULL, '2026-12-21', NULL, 'Inicio de la ventana de solicitudes.', 'Escenario', '2026-01-01', 'Parametros_Ley!C51');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('HastaVac', NULL, '2027-01-29', NULL, 'Fin de la ventana con feriados revisados.', 'Escenario', '2026-01-01', 'Parametros_Ley!C52');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('Centavo', 0.01000000, NULL, NULL, 'MXN', 'Escenario', '2026-01-01', 'Parametros_Ley!I44');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('MesesAnio', 12.00000000, NULL, NULL, 'Meses por año', 'Escenario', '2026-01-01', 'Parametros_Ley!I45');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('AnioBase', 2026.00000000, NULL, NULL, 'Año de nómina', 'Escenario', '2026-01-01', 'Parametros_Ley!I46');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('MesBase', 12.00000000, NULL, NULL, 'Mes de nómina', 'Escenario', '2026-01-01', 'Parametros_Ley!I47');
INSERT INTO public.parametros_ley (clave, valor, fecha, texto, concepto, fuente, vigencia, origen) VALUES ('CamposTramo', 3.00000000, NULL, NULL, 'Datos por tramo', 'Escenario', '2026-01-01', 'Parametros_Ley!I48');

INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (1, 1, 12);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (2, 2, 14);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (3, 3, 16);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (4, 4, 18);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (5, 5, 20);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (6, 10, 22);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (11, 15, 24);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (16, 20, 26);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (21, 25, 28);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (26, 30, 30);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (31, 35, 32);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (36, 40, 34);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (41, 45, 36);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (46, 50, 38);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (51, 55, 40);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (56, 60, 42);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (61, 65, 44);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (66, 70, 46);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (71, 75, 48);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (76, 80, 50);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (81, 85, 52);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (86, 90, 54);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (91, 95, 56);
INSERT INTO public.tabla_vacaciones_lft (anios_desde, anios_hasta, dias_ley) VALUES (96, 100, 58);

INSERT INTO public.tarifa_isr_quincenal (tramo, limite_inferior, limite_superior, cuota_fija, tasa_marginal, fuente) VALUES (1, 0.01, 416.70, 0.00, 0.01920000, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025');
INSERT INTO public.tarifa_isr_quincenal (tramo, limite_inferior, limite_superior, cuota_fija, tasa_marginal, fuente) VALUES (2, 416.71, 3537.15, 7.95, 0.06400000, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025');
INSERT INTO public.tarifa_isr_quincenal (tramo, limite_inferior, limite_superior, cuota_fija, tasa_marginal, fuente) VALUES (3, 3537.16, 6216.15, 207.75, 0.10880000, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025');
INSERT INTO public.tarifa_isr_quincenal (tramo, limite_inferior, limite_superior, cuota_fija, tasa_marginal, fuente) VALUES (4, 6216.16, 7225.95, 499.20, 0.16000000, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025');
INSERT INTO public.tarifa_isr_quincenal (tramo, limite_inferior, limite_superior, cuota_fija, tasa_marginal, fuente) VALUES (5, 7225.96, 8651.40, 660.75, 0.17920000, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025');
INSERT INTO public.tarifa_isr_quincenal (tramo, limite_inferior, limite_superior, cuota_fija, tasa_marginal, fuente) VALUES (6, 8651.41, 17448.75, 916.20, 0.21360000, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025');
INSERT INTO public.tarifa_isr_quincenal (tramo, limite_inferior, limite_superior, cuota_fija, tasa_marginal, fuente) VALUES (7, 17448.76, 27501.60, 2795.25, 0.23520000, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025');
INSERT INTO public.tarifa_isr_quincenal (tramo, limite_inferior, limite_superior, cuota_fija, tasa_marginal, fuente) VALUES (8, 27501.61, 52505.25, 5159.70, 0.30000000, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025');
INSERT INTO public.tarifa_isr_quincenal (tramo, limite_inferior, limite_superior, cuota_fija, tasa_marginal, fuente) VALUES (9, 52505.26, 70006.95, 12660.75, 0.32000000, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025');
INSERT INTO public.tarifa_isr_quincenal (tramo, limite_inferior, limite_superior, cuota_fija, tasa_marginal, fuente) VALUES (10, 70006.96, 210020.70, 18261.30, 0.34000000, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025');
INSERT INTO public.tarifa_isr_quincenal (tramo, limite_inferior, limite_superior, cuota_fija, tasa_marginal, fuente) VALUES (11, 210020.71, NULL, 65866.05, 0.35000000, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025');

ALTER TABLE ONLY privado.correos_autorizados
    ADD CONSTRAINT correos_autorizados_pkey PRIMARY KEY (email);

ALTER TABLE ONLY privado.historial_lotes
    ADD CONSTRAINT historial_lotes_pkey PRIMARY KEY (lote);

ALTER TABLE ONLY privado.identidades
    ADD CONSTRAINT identidades_emp_id_proveedor_key UNIQUE (emp_id, proveedor);

ALTER TABLE ONLY privado.identidades
    ADD CONSTRAINT identidades_pkey PRIMARY KEY (usuario_id);

ALTER TABLE ONLY privado.operadores_nomina
    ADD CONSTRAINT operadores_nomina_pkey PRIMARY KEY (usuario_id);

ALTER TABLE ONLY privado.rh_creditos
    ADD CONSTRAINT rh_creditos_pkey PRIMARY KEY (folio);

ALTER TABLE ONLY privado.rh_pagos
    ADD CONSTRAINT rh_pagos_pkey PRIMARY KEY (folio);

ALTER TABLE ONLY privado.rh_vacaciones
    ADD CONSTRAINT rh_vacaciones_pkey PRIMARY KEY (folio);

ALTER TABLE ONLY public.areas_cobertura
    ADD CONSTRAINT areas_cobertura_pkey PRIMARY KEY (area);

ALTER TABLE ONLY public.tbl_auditoria
    ADD CONSTRAINT auditoria_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.controles_excel
    ADD CONSTRAINT controles_excel_pkey PRIMARY KEY (orden);

ALTER TABLE ONLY public.controles_excel
    ADD CONSTRAINT controles_excel_referencia_key UNIQUE (referencia);

ALTER TABLE ONLY public.dias_festivos
    ADD CONSTRAINT dias_festivos_pkey PRIMARY KEY (fecha);

ALTER TABLE ONLY public.tbl_empleados
    ADD CONSTRAINT empleados_emp_id_area_key UNIQUE (emp_id, area);

ALTER TABLE ONLY public.tbl_empleados
    ADD CONSTRAINT empleados_pkey PRIMARY KEY (emp_id);

ALTER TABLE ONLY public.tbl_empleados
    ADD CONSTRAINT empleados_rfc_key UNIQUE (rfc);

ALTER TABLE ONLY public.libro_hojas
    ADD CONSTRAINT libro_hojas_orden_key UNIQUE (orden);

ALTER TABLE ONLY public.libro_hojas
    ADD CONSTRAINT libro_hojas_pkey PRIMARY KEY (hoja);

ALTER TABLE ONLY public.meta_carga
    ADD CONSTRAINT meta_carga_pkey PRIMARY KEY (lote);

ALTER TABLE ONLY public.tbl_nomina_quincenal
    ADD CONSTRAINT nomina_pkey PRIMARY KEY (emp_id, periodo_id);

ALTER TABLE ONLY public.parametros_ley
    ADD CONSTRAINT parametros_ley_origen_key UNIQUE (origen);

ALTER TABLE ONLY public.parametros_ley
    ADD CONSTRAINT parametros_ley_pkey PRIMARY KEY (clave);

ALTER TABLE ONLY public.tbl_solicitudes_vac
    ADD CONSTRAINT solicitudes_pkey PRIMARY KEY (sol_id);

ALTER TABLE ONLY public.tbl_solicitudes_vac
    ADD CONSTRAINT solicitudes_sin_solape EXCLUDE USING gist (emp_id WITH =, daterange(inicio, fin, '[]'::text) WITH &&) WHERE ((estado = ANY (ARRAY['Aprobada'::text, 'Pendiente'::text])));

ALTER TABLE ONLY public.tabla_vacaciones_lft
    ADD CONSTRAINT tabla_vacaciones_lft_int4range_excl EXCLUDE USING gist (int4range(anios_desde, anios_hasta, '[]'::text) WITH &&);

ALTER TABLE ONLY public.tabla_vacaciones_lft
    ADD CONSTRAINT tabla_vacaciones_lft_pkey PRIMARY KEY (anios_desde);

ALTER TABLE ONLY public.tarifa_isr_quincenal
    ADD CONSTRAINT tarifa_isr_quincenal_limite_inferior_key UNIQUE (limite_inferior);

ALTER TABLE ONLY public.tarifa_isr_quincenal
    ADD CONSTRAINT tarifa_isr_quincenal_numrange_excl EXCLUDE USING gist (numrange(limite_inferior, limite_superior, '[]'::text) WITH &&);

ALTER TABLE ONLY public.tarifa_isr_quincenal
    ADD CONSTRAINT tarifa_isr_quincenal_pkey PRIMARY KEY (tramo);

ALTER TABLE ONLY staging.rechazos
    ADD CONSTRAINT rechazos_pkey PRIMARY KEY (_lote, _origen, _fila);

ALTER TABLE ONLY staging.registros
    ADD CONSTRAINT registros_pkey PRIMARY KEY (_lote, _origen, _fila);

CREATE UNIQUE INDEX autorizados_activos ON privado.correos_autorizados USING btree (emp_id) WHERE activo;

CREATE INDEX autorizados_persona ON privado.correos_autorizados USING btree (emp_id);

CREATE INDEX rh_creditos_clave_idx ON privado.rh_creditos USING btree (clave);

CREATE UNIQUE INDEX rh_creditos_lower_idx ON privado.rh_creditos USING btree (lower((folio)::text));

CREATE INDEX rh_pagos_clave_idx ON privado.rh_pagos USING btree (clave);

CREATE UNIQUE INDEX rh_pagos_lower_idx ON privado.rh_pagos USING btree (lower((folio)::text));

CREATE INDEX rh_vacaciones_clave_idx ON privado.rh_vacaciones USING btree (clave);

CREATE UNIQUE INDEX rh_vacaciones_lower_idx ON privado.rh_vacaciones USING btree (lower((folio)::text));

CREATE INDEX auditoria_actor ON public.tbl_auditoria USING btree (actor);

CREATE INDEX auditoria_folio ON public.tbl_auditoria USING btree (sol_id, instante);

CREATE INDEX controles_excel_revision_idx ON public.controles_excel USING btree (libro_sha256);

CREATE INDEX empleados_area ON public.tbl_empleados USING btree (area);

CREATE INDEX nomina_persona ON public.tbl_nomina_quincenal USING btree (emp_id, area);

CREATE INDEX nomina_tramo ON public.tbl_nomina_quincenal USING btree (tramo);

CREATE INDEX solicitudes_cobertura ON public.tbl_solicitudes_vac USING btree (area, estado, inicio, fin);

CREATE INDEX solicitudes_persona ON public.tbl_solicitudes_vac USING btree (emp_id, area, estado);

CREATE TRIGGER avisar_alta AFTER INSERT ON public.tbl_solicitudes_vac REFERENCING NEW TABLE AS filas FOR EACH STATEMENT EXECUTE FUNCTION privado.avisar();

CREATE TRIGGER avisar_cambio AFTER UPDATE ON public.tbl_solicitudes_vac REFERENCING NEW TABLE AS filas FOR EACH STATEMENT EXECUTE FUNCTION privado.avisar();

CREATE TRIGGER avisar_recibo_alta AFTER INSERT ON public.tbl_nomina_quincenal FOR EACH ROW EXECUTE FUNCTION privado.avisar_recibo();

CREATE TRIGGER avisar_recibo_baja AFTER DELETE ON public.tbl_nomina_quincenal FOR EACH ROW EXECUTE FUNCTION privado.avisar_recibo();

CREATE TRIGGER avisar_recibo_cambio AFTER UPDATE ON public.tbl_nomina_quincenal FOR EACH ROW WHEN ((old.* IS DISTINCT FROM new.*)) EXECUTE FUNCTION privado.avisar_recibo();

CREATE TRIGGER inmutable BEFORE DELETE OR UPDATE OR TRUNCATE ON public.tbl_auditoria FOR EACH STATEMENT EXECUTE FUNCTION privado.inmutable();

CREATE TRIGGER registrar AFTER INSERT OR UPDATE ON public.tbl_solicitudes_vac FOR EACH ROW EXECUTE FUNCTION privado.registrar();

ALTER TABLE ONLY privado.correos_autorizados
    ADD CONSTRAINT correos_autorizados_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.tbl_empleados(emp_id);

ALTER TABLE ONLY privado.identidades
    ADD CONSTRAINT identidades_emp_id_fkey FOREIGN KEY (emp_id) REFERENCES public.tbl_empleados(emp_id);

ALTER TABLE ONLY privado.identidades
    ADD CONSTRAINT identidades_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES auth.users(id);

ALTER TABLE ONLY privado.operadores_nomina
    ADD CONSTRAINT operadores_nomina_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY privado.rh_creditos
    ADD CONSTRAINT rh_creditos_clave_fkey FOREIGN KEY (clave) REFERENCES public.tbl_empleados(emp_id);

ALTER TABLE ONLY privado.rh_pagos
    ADD CONSTRAINT rh_pagos_clave_fkey FOREIGN KEY (clave) REFERENCES public.tbl_empleados(emp_id);

ALTER TABLE ONLY privado.rh_vacaciones
    ADD CONSTRAINT rh_vacaciones_clave_fkey FOREIGN KEY (clave) REFERENCES public.tbl_empleados(emp_id);

ALTER TABLE ONLY public.tbl_auditoria
    ADD CONSTRAINT auditoria_actor_fkey FOREIGN KEY (actor) REFERENCES auth.users(id);

ALTER TABLE ONLY public.tbl_auditoria
    ADD CONSTRAINT auditoria_sol_id_fkey FOREIGN KEY (sol_id) REFERENCES public.tbl_solicitudes_vac(sol_id);

ALTER TABLE ONLY public.controles_excel
    ADD CONSTRAINT controles_revision_fk FOREIGN KEY (libro_sha256) REFERENCES public.meta_carga(lote) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY public.tbl_empleados
    ADD CONSTRAINT empleados_area_fk FOREIGN KEY (area) REFERENCES public.areas_cobertura(area);

ALTER TABLE ONLY public.tbl_nomina_quincenal
    ADD CONSTRAINT nomina_persona_fk FOREIGN KEY (emp_id, area) REFERENCES public.tbl_empleados(emp_id, area);

ALTER TABLE ONLY public.tbl_nomina_quincenal
    ADD CONSTRAINT nomina_tramo_fk FOREIGN KEY (tramo) REFERENCES public.tarifa_isr_quincenal(tramo);

ALTER TABLE ONLY public.tbl_solicitudes_vac
    ADD CONSTRAINT solicitudes_emp_id_area_fkey FOREIGN KEY (emp_id, area) REFERENCES public.tbl_empleados(emp_id, area);

ALTER TABLE privado.correos_autorizados ENABLE ROW LEVEL SECURITY;

CREATE POLICY correos_sin_cliente ON privado.correos_autorizados AS RESTRICTIVE TO anon, authenticated USING (false) WITH CHECK (false);

ALTER TABLE privado.historial_lotes ENABLE ROW LEVEL SECURITY;

ALTER TABLE privado.identidades ENABLE ROW LEVEL SECURITY;

CREATE POLICY lectura ON privado.rh_creditos FOR SELECT TO authenticated USING (((clave = ( SELECT (privado.contexto()).emp_id AS emp_id)) OR (( SELECT (privado.contexto()).rol AS rol) = 'rh'::text)));

CREATE POLICY lectura ON privado.rh_pagos FOR SELECT TO authenticated USING (((clave = ( SELECT (privado.contexto()).emp_id AS emp_id)) OR (( SELECT (privado.contexto()).rol AS rol) = 'rh'::text)));

CREATE POLICY lectura ON privado.rh_vacaciones FOR SELECT TO authenticated USING (((( SELECT (privado.contexto()).rol AS rol) = 'rh'::text) OR (clave = ( SELECT (privado.contexto()).emp_id AS emp_id))));

-- Dobles del arnés aislado: un propietario sin BYPASSRLS necesita estas políticas para cargar y para
-- los RPC privados. En Supabase el propietario tiene BYPASSRLS y no se crean, igual que en la cadena original.
DO $propietario$
BEGIN
IF NOT (SELECT rolbypassrls FROM pg_roles WHERE rolname = current_user) THEN
    CREATE POLICY oauth_propietario ON privado.correos_autorizados FOR SELECT TO CURRENT_USER USING (((( SELECT auth.uid() AS uid) IS NOT NULL) OR (pg_trigger_depth() > 0)));
    CREATE POLICY sesion_propietario ON privado.identidades FOR SELECT TO CURRENT_USER USING (((( SELECT auth.uid() AS uid) IS NOT NULL) OR (pg_trigger_depth() > 0)));
    CREATE POLICY vinculo_propietario ON privado.identidades FOR INSERT TO CURRENT_USER WITH CHECK (((pg_trigger_depth() > 0) AND (proveedor = 'google'::text)));
    CREATE POLICY bitacora_propietario ON public.tbl_auditoria FOR INSERT TO CURRENT_USER WITH CHECK ((actor = ( SELECT auth.uid() AS uid)));
    CREATE POLICY cambio_propietario ON public.tbl_solicitudes_vac FOR UPDATE TO CURRENT_USER USING ((( SELECT auth.uid() AS uid) IS NOT NULL)) WITH CHECK ((( SELECT auth.uid() AS uid) IS NOT NULL));
    CREATE POLICY carga_propietario ON public.areas_cobertura TO CURRENT_USER USING ((current_setting('role'::text, true) = 'service_role'::text)) WITH CHECK ((current_setting('role'::text, true) = 'service_role'::text));
    CREATE POLICY carga_propietario ON public.dias_festivos TO CURRENT_USER USING ((current_setting('role'::text, true) = 'service_role'::text)) WITH CHECK ((current_setting('role'::text, true) = 'service_role'::text));
    CREATE POLICY carga_propietario ON public.meta_carga TO CURRENT_USER USING ((current_setting('role'::text, true) = 'service_role'::text)) WITH CHECK ((current_setting('role'::text, true) = 'service_role'::text));
    CREATE POLICY carga_propietario ON public.parametros_ley TO CURRENT_USER USING ((current_setting('role'::text, true) = 'service_role'::text)) WITH CHECK ((current_setting('role'::text, true) = 'service_role'::text));
    CREATE POLICY carga_propietario ON public.tabla_vacaciones_lft TO CURRENT_USER USING ((current_setting('role'::text, true) = 'service_role'::text)) WITH CHECK ((current_setting('role'::text, true) = 'service_role'::text));
    CREATE POLICY carga_propietario ON public.tarifa_isr_quincenal TO CURRENT_USER USING ((current_setting('role'::text, true) = 'service_role'::text)) WITH CHECK ((current_setting('role'::text, true) = 'service_role'::text));
    CREATE POLICY carga_propietario ON public.tbl_auditoria TO CURRENT_USER USING ((current_setting('role'::text, true) = 'service_role'::text)) WITH CHECK ((current_setting('role'::text, true) = 'service_role'::text));
    CREATE POLICY carga_propietario ON public.tbl_empleados TO CURRENT_USER USING ((current_setting('role'::text, true) = 'service_role'::text)) WITH CHECK ((current_setting('role'::text, true) = 'service_role'::text));
    CREATE POLICY carga_propietario ON public.tbl_nomina_quincenal TO CURRENT_USER USING ((current_setting('role'::text, true) = 'service_role'::text)) WITH CHECK ((current_setting('role'::text, true) = 'service_role'::text));
    CREATE POLICY carga_propietario ON public.tbl_solicitudes_vac TO CURRENT_USER USING ((current_setting('role'::text, true) = 'service_role'::text)) WITH CHECK ((current_setting('role'::text, true) = 'service_role'::text));
    CREATE POLICY consulta_propietario ON public.tbl_solicitudes_vac FOR SELECT TO CURRENT_USER USING ((( SELECT auth.uid() AS uid) IS NOT NULL));
    CREATE POLICY directorio_propietario ON public.tbl_empleados FOR SELECT TO CURRENT_USER USING (((( SELECT auth.uid() AS uid) IS NOT NULL) OR (pg_trigger_depth() > 0)));
    CREATE POLICY lectura_propietario ON public.areas_cobertura FOR SELECT TO CURRENT_USER USING ((( SELECT auth.uid() AS uid) IS NOT NULL));
    CREATE POLICY lectura_propietario ON public.dias_festivos FOR SELECT TO CURRENT_USER USING ((( SELECT auth.uid() AS uid) IS NOT NULL));
    CREATE POLICY lectura_propietario ON public.meta_carga FOR SELECT TO CURRENT_USER USING ((( SELECT auth.uid() AS uid) IS NOT NULL));
    CREATE POLICY lectura_propietario ON public.parametros_ley FOR SELECT TO CURRENT_USER USING ((( SELECT auth.uid() AS uid) IS NOT NULL));
    CREATE POLICY lectura_propietario ON public.tabla_vacaciones_lft FOR SELECT TO CURRENT_USER USING ((( SELECT auth.uid() AS uid) IS NOT NULL));
    CREATE POLICY lectura_propietario ON public.tarifa_isr_quincenal FOR SELECT TO CURRENT_USER USING ((( SELECT auth.uid() AS uid) IS NOT NULL));
    CREATE POLICY lectura_propietario ON public.tbl_auditoria FOR SELECT TO CURRENT_USER USING ((( SELECT auth.uid() AS uid) IS NOT NULL));
    CREATE POLICY lectura_propietario ON public.tbl_nomina_quincenal FOR SELECT TO CURRENT_USER USING ((( SELECT auth.uid() AS uid) IS NOT NULL));
    CREATE POLICY registro_propietario ON public.tbl_solicitudes_vac FOR INSERT TO CURRENT_USER WITH CHECK ((( SELECT auth.uid() AS uid) IS NOT NULL));
    CREATE POLICY carga_propietario ON staging.rechazos TO CURRENT_USER USING ((current_setting('role'::text, true) = 'service_role'::text)) WITH CHECK ((current_setting('role'::text, true) = 'service_role'::text));
    CREATE POLICY carga_propietario ON staging.registros TO CURRENT_USER USING ((current_setting('role'::text, true) = 'service_role'::text)) WITH CHECK ((current_setting('role'::text, true) = 'service_role'::text));
    CREATE POLICY lectura_propietario ON staging.registros FOR SELECT TO CURRENT_USER USING ((( SELECT auth.uid() AS uid) IS NOT NULL));
END IF;
END $propietario$;

CREATE POLICY operador_sesion ON privado.operadores_nomina FOR SELECT TO CURRENT_USER USING ((usuario_id = ( SELECT auth.uid() AS uid)));

ALTER TABLE privado.operadores_nomina ENABLE ROW LEVEL SECURITY;

ALTER TABLE privado.rh_creditos ENABLE ROW LEVEL SECURITY;

ALTER TABLE privado.rh_pagos ENABLE ROW LEVEL SECURITY;

ALTER TABLE privado.rh_vacaciones ENABLE ROW LEVEL SECURITY;

CREATE POLICY solo_admin ON privado.historial_lotes AS RESTRICTIVE TO anon, authenticated USING (false) WITH CHECK (false);

CREATE POLICY sumar_cierres ON privado.rh_vacaciones FOR SELECT TO CURRENT_USER USING (true);

CREATE POLICY vinculos_sin_cliente ON privado.identidades AS RESTRICTIVE TO anon, authenticated USING (false) WITH CHECK (false);

ALTER TABLE public.areas_cobertura ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.controles_excel ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.dias_festivos ENABLE ROW LEVEL SECURITY;

CREATE POLICY directorio ON public.tbl_empleados FOR SELECT TO authenticated USING (((emp_id = ( SELECT (privado.contexto()).emp_id AS emp_id)) OR (( SELECT (privado.contexto()).rol AS rol) = 'rh'::text)));

CREATE POLICY historial_rh ON public.tbl_auditoria FOR SELECT TO authenticated USING ((( SELECT (privado.contexto()).rol AS rol) = 'rh'::text));

CREATE POLICY lectura_rh ON public.controles_excel FOR SELECT TO authenticated USING ((( SELECT (privado.contexto()).rol AS rol) = 'rh'::text));

CREATE POLICY lectura_rh ON public.libro_hojas FOR SELECT TO authenticated USING ((( SELECT (privado.contexto()).rol AS rol) = 'rh'::text));

ALTER TABLE public.libro_hojas ENABLE ROW LEVEL SECURITY;

CREATE POLICY lote_rh ON public.meta_carga FOR SELECT TO authenticated USING ((( SELECT (privado.contexto()).rol AS rol) = 'rh'::text));

ALTER TABLE public.meta_carga ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.parametros_ley ENABLE ROW LEVEL SECURITY;

CREATE POLICY sesion_vigente ON public.areas_cobertura FOR SELECT TO authenticated USING ((( SELECT (privado.contexto()).emp_id AS emp_id) IS NOT NULL));

CREATE POLICY sesion_vigente ON public.dias_festivos FOR SELECT TO authenticated USING ((( SELECT (privado.contexto()).emp_id AS emp_id) IS NOT NULL));

CREATE POLICY sesion_vigente ON public.parametros_ley FOR SELECT TO authenticated USING ((( SELECT (privado.contexto()).emp_id AS emp_id) IS NOT NULL));

CREATE POLICY sesion_vigente ON public.tabla_vacaciones_lft FOR SELECT TO authenticated USING ((( SELECT (privado.contexto()).emp_id AS emp_id) IS NOT NULL));

CREATE POLICY sesion_vigente ON public.tarifa_isr_quincenal FOR SELECT TO authenticated USING ((( SELECT (privado.contexto()).emp_id AS emp_id) IS NOT NULL));

ALTER TABLE public.tabla_vacaciones_lft ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.tarifa_isr_quincenal ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.tbl_auditoria ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.tbl_empleados ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.tbl_nomina_quincenal ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.tbl_solicitudes_vac ENABLE ROW LEVEL SECURITY;

CREATE POLICY titular_o_rh ON public.tbl_nomina_quincenal FOR SELECT TO authenticated USING (((emp_id = ( SELECT (privado.contexto()).emp_id AS emp_id)) OR (( SELECT (privado.contexto()).rol AS rol) = 'rh'::text)));

CREATE POLICY titular_o_rh ON public.tbl_solicitudes_vac FOR SELECT TO authenticated USING (((emp_id = ( SELECT (privado.contexto()).emp_id AS emp_id)) OR (( SELECT (privado.contexto()).rol AS rol) = 'rh'::text)));

ALTER TABLE staging.rechazos ENABLE ROW LEVEL SECURITY;

CREATE POLICY rechazos_sin_cliente ON staging.rechazos AS RESTRICTIVE TO anon, authenticated USING (false) WITH CHECK (false);

ALTER TABLE staging.registros ENABLE ROW LEVEL SECURITY;

CREATE POLICY registros_sin_cliente ON staging.registros AS RESTRICTIVE TO anon, authenticated USING (false) WITH CHECK (false);

-- Permisos exactos: Supabase concede por defecto todo en public a anon y authenticated. Se parte de cero.
REVOKE ALL ON ALL TABLES IN SCHEMA public, privado, staging FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public, privado, staging FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public, privado, staging FROM PUBLIC, anon, authenticated, service_role;

GRANT USAGE ON SCHEMA privado TO authenticated;
GRANT USAGE ON SCHEMA privado TO service_role;

GRANT USAGE ON SCHEMA staging TO service_role;

REVOKE ALL ON FUNCTION privado.avisar() FROM PUBLIC;
GRANT ALL ON FUNCTION privado.avisar() TO service_role;

REVOKE ALL ON FUNCTION privado.avisar_recibo() FROM PUBLIC;

REVOKE ALL ON FUNCTION privado.bases_laborales() FROM PUBLIC;
GRANT ALL ON FUNCTION privado.bases_laborales() TO service_role;

REVOKE ALL ON FUNCTION privado.bases_visibles() FROM PUBLIC;
GRANT ALL ON FUNCTION privado.bases_visibles() TO authenticated;

REVOKE ALL ON FUNCTION privado.bloquear_area(equipo text) FROM PUBLIC;

GRANT ALL ON TABLE public.tbl_nomina_quincenal TO service_role;

GRANT SELECT(emp_id) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(periodo_id) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(sueldo) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(aguinaldo) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(prima) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(vales) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(gravado) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(mensual) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(isr_bruto) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(subsidio) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(isr) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(sbc) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(cotizados) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(imss) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(neto) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(area) ON TABLE public.tbl_nomina_quincenal TO authenticated;

GRANT SELECT(tramo) ON TABLE public.tbl_nomina_quincenal TO authenticated;

REVOKE ALL ON FUNCTION privado.calcular_nomina() FROM PUBLIC;
GRANT ALL ON FUNCTION privado.calcular_nomina() TO service_role;

REVOKE ALL ON FUNCTION privado.cargar(lote text, datos jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION privado.contexto() FROM PUBLIC;
GRANT ALL ON FUNCTION privado.contexto() TO authenticated;

REVOKE ALL ON FUNCTION privado.control() FROM PUBLIC;
GRANT ALL ON FUNCTION privado.control() TO authenticated;

REVOKE ALL ON FUNCTION privado.derecho(anios integer) FROM PUBLIC;
GRANT ALL ON FUNCTION privado.derecho(anios integer) TO service_role;
GRANT ALL ON FUNCTION privado.derecho(anios integer) TO authenticated;

REVOKE ALL ON FUNCTION privado.dias_cerrados(persona text) FROM PUBLIC;
GRANT ALL ON FUNCTION privado.dias_cerrados(persona text) TO authenticated;
GRANT ALL ON FUNCTION privado.dias_cerrados(persona text) TO service_role;

REVOKE ALL ON FUNCTION privado.estado_folio(folio text) FROM PUBLIC;
GRANT ALL ON FUNCTION privado.estado_folio(folio text) TO authenticated;

REVOKE ALL ON FUNCTION privado.exigir_dias_vacaciones(inicio date, fin date) FROM PUBLIC;

REVOKE ALL ON FUNCTION privado.exigir_sesion_vacaciones(inicial privado.sujeto) FROM PUBLIC;

REVOKE ALL ON FUNCTION privado.fecha(k text) FROM PUBLIC;
GRANT ALL ON FUNCTION privado.fecha(k text) TO authenticated;
GRANT ALL ON FUNCTION privado.fecha(k text) TO service_role;

REVOKE ALL ON FUNCTION privado.habiles(inicio date, fin date) FROM PUBLIC;
GRANT ALL ON FUNCTION privado.habiles(inicio date, fin date) TO service_role;
GRANT ALL ON FUNCTION privado.habiles(inicio date, fin date) TO authenticated;

REVOKE ALL ON FUNCTION privado.inmutable() FROM PUBLIC;

REVOKE ALL ON FUNCTION privado.numero(k text) FROM PUBLIC;
GRANT ALL ON FUNCTION privado.numero(k text) TO authenticated;
GRANT ALL ON FUNCTION privado.numero(k text) TO service_role;

REVOKE ALL ON FUNCTION privado.periodo(k text) FROM PUBLIC;
GRANT ALL ON FUNCTION privado.periodo(k text) TO authenticated;
GRANT ALL ON FUNCTION privado.periodo(k text) TO service_role;

REVOKE ALL ON FUNCTION privado.registrar() FROM PUBLIC;
GRANT ALL ON FUNCTION privado.registrar() TO service_role;

REVOKE ALL ON FUNCTION privado.resolver(folio text, aprobar boolean, razon text) FROM PUBLIC;
GRANT ALL ON FUNCTION privado.resolver(folio text, aprobar boolean, razon text) TO authenticated;

REVOKE ALL ON FUNCTION privado.solicitar(desde date, hasta date) FROM PUBLIC;
GRANT ALL ON FUNCTION privado.solicitar(desde date, hasta date) TO authenticated;

REVOKE ALL ON FUNCTION privado.validacion(persona text, desde date, hasta date, excluir text) FROM PUBLIC;
GRANT ALL ON FUNCTION privado.validacion(persona text, desde date, hasta date, excluir text) TO service_role;

REVOKE ALL ON FUNCTION privado.ventana_vacaciones(OUT desde date, OUT hasta date) FROM PUBLIC;
GRANT ALL ON FUNCTION privado.ventana_vacaciones(OUT desde date, OUT hasta date) TO authenticated;

REVOKE ALL ON FUNCTION privado.vincular_oauth_autorizado() FROM PUBLIC;

REVOKE ALL ON FUNCTION public.calendario_vacaciones() FROM PUBLIC;
GRANT ALL ON FUNCTION public.calendario_vacaciones() TO authenticated;

REVOKE ALL ON FUNCTION public.mis_canales() FROM PUBLIC;
GRANT ALL ON FUNCTION public.mis_canales() TO authenticated;
GRANT ALL ON FUNCTION public.mis_canales() TO service_role;

REVOKE ALL ON FUNCTION public.resolver_solicitud_vacaciones(p_sol_id text, p_aprobar boolean, p_motivo text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.resolver_solicitud_vacaciones(p_sol_id text, p_aprobar boolean, p_motivo text) TO authenticated;
GRANT ALL ON FUNCTION public.resolver_solicitud_vacaciones(p_sol_id text, p_aprobar boolean, p_motivo text) TO service_role;

REVOKE ALL ON FUNCTION public.solicitar_vacaciones(p_inicio date, p_fin date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.solicitar_vacaciones(p_inicio date, p_fin date) TO authenticated;
GRANT ALL ON FUNCTION public.solicitar_vacaciones(p_inicio date, p_fin date) TO service_role;

GRANT ALL ON TABLE privado.correos_autorizados TO service_role;

GRANT ALL ON TABLE privado.identidades TO service_role;

GRANT SELECT ON TABLE privado.rh_creditos TO authenticated;
GRANT SELECT,INSERT ON TABLE privado.rh_creditos TO service_role;

GRANT SELECT ON TABLE privado.rh_pagos TO authenticated;
GRANT SELECT,INSERT ON TABLE privado.rh_pagos TO service_role;

GRANT SELECT ON TABLE privado.rh_vacaciones TO authenticated;
GRANT SELECT,INSERT ON TABLE privado.rh_vacaciones TO service_role;

GRANT SELECT ON TABLE public.areas_cobertura TO authenticated;
GRANT ALL ON TABLE public.areas_cobertura TO service_role;

GRANT SELECT ON TABLE public.bases_nomina TO authenticated;

GRANT ALL ON TABLE public.tbl_empleados TO service_role;

GRANT SELECT(emp_id) ON TABLE public.tbl_empleados TO authenticated;

GRANT SELECT(alias) ON TABLE public.tbl_empleados TO authenticated;

GRANT SELECT(area) ON TABLE public.tbl_empleados TO authenticated;

GRANT SELECT(rol) ON TABLE public.tbl_empleados TO authenticated;

GRANT SELECT(ingreso) ON TABLE public.tbl_empleados TO authenticated;

GRANT SELECT(anios) ON TABLE public.tbl_empleados TO authenticated;

GRANT SELECT(derecho) ON TABLE public.tbl_empleados TO authenticated;

GRANT SELECT(laborados) ON TABLE public.tbl_empleados TO authenticated;

GRANT ALL ON TABLE public.tbl_solicitudes_vac TO service_role;
GRANT SELECT ON TABLE public.tbl_solicitudes_vac TO authenticated;

GRANT SELECT ON TABLE public.solicitudes TO authenticated;
GRANT ALL ON TABLE public.solicitudes TO service_role;

GRANT SELECT ON TABLE public.cola_rh TO authenticated;
GRANT ALL ON TABLE public.cola_rh TO service_role;

GRANT SELECT ON TABLE public.controles_excel TO authenticated;

GRANT SELECT ON TABLE public.creditos_nomina TO authenticated;

GRANT SELECT ON TABLE public.dias_festivos TO authenticated;
GRANT ALL ON TABLE public.dias_festivos TO service_role;

GRANT SELECT ON TABLE public.libro_hojas TO authenticated;

GRANT ALL ON TABLE public.meta_carga TO service_role;
GRANT SELECT ON TABLE public.meta_carga TO authenticated;

GRANT SELECT ON TABLE public.mi_perfil TO authenticated;
GRANT ALL ON TABLE public.mi_perfil TO service_role;

GRANT SELECT ON TABLE public.parametros_ley TO authenticated;
GRANT ALL ON TABLE public.parametros_ley TO service_role;

GRANT SELECT ON TABLE public.recibos TO authenticated;
GRANT ALL ON TABLE public.recibos TO service_role;

GRANT SELECT ON TABLE public.resumen_rh TO authenticated;
GRANT ALL ON TABLE public.resumen_rh TO service_role;

GRANT SELECT ON TABLE public.saldos TO authenticated;
GRANT ALL ON TABLE public.saldos TO service_role;

GRANT SELECT ON TABLE public.tabla_vacaciones_lft TO authenticated;
GRANT ALL ON TABLE public.tabla_vacaciones_lft TO service_role;

GRANT SELECT ON TABLE public.tarifa_isr_quincenal TO authenticated;
GRANT ALL ON TABLE public.tarifa_isr_quincenal TO service_role;

GRANT ALL ON TABLE public.tbl_auditoria TO service_role;
GRANT SELECT ON TABLE public.tbl_auditoria TO authenticated;

GRANT SELECT ON TABLE public.v_auditoria_control TO authenticated;
GRANT ALL ON TABLE public.v_auditoria_control TO service_role;

GRANT ALL ON TABLE staging.rechazos TO service_role;

GRANT ALL ON TABLE staging.registros TO service_role;

ALTER DEFAULT PRIVILEGES IN SCHEMA privado GRANT ALL ON TABLES TO service_role;

ALTER DEFAULT PRIVILEGES IN SCHEMA staging GRANT ALL ON TABLES TO service_role;

-- service_role (administración del lado servidor) conserva lo que Supabase concede por defecto en public.
GRANT ALL ON TABLE public.cola_rh, public.mi_perfil, public.recibos, public.resumen_rh, public.saldos, public.solicitudes, public.v_auditoria_control TO service_role;
GRANT EXECUTE ON FUNCTION public.mis_canales(), public.resolver_solicitud_vacaciones(text, boolean, text), public.solicitar_vacaciones(date, date) TO service_role;

-- Servicios de Supabase (Auth, Storage, Realtime). El PostgreSQL desechable de QA trae solo dobles mínimos.
do $$ begin
 if has_table_privilege('auth.users','TRIGGER') then
  create trigger ql_google_admitir before insert on auth.users for each row execute function privado.vincular_oauth_autorizado();
  create trigger ql_google_vincular after insert on auth.users for each row execute function privado.vincular_oauth_autorizado();
 elsif to_regclass('auth.sessions') is not null or to_regclass('auth.identities') is not null then
  raise insufficient_privilege using message='No se pudo proteger Auth';
 end if;
 if to_regclass('auth.identities') is not null then
  create trigger ql_google_identidad before insert or update of identity_data,provider,user_id on auth.identities for each row execute function privado.vincular_oauth_autorizado();
 end if;
end $$;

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
        -- RH descarga solo los tres CSV del producto, aunque alguien suba otro archivo al bucket.
        create policy querubin_solo_vacaciones_nomina on storage.objects as restrictive for select to authenticated
            using (bucket_id is distinct from 'mision-querubin-logistics' or
                   lower(split_part(name,'/',-1)) in ('empleados.csv','nomina.csv','solicitudes.csv'));
    end if;
    if to_regclass('realtime.messages') is not null then
        create policy querubin_avisos on realtime.messages for select to authenticated
            using (extension='broadcast' and (select realtime.topic()) = any((select public.mis_canales())::text[]));
    end if;
end;
$$;

notify pgrst, 'reload schema';
