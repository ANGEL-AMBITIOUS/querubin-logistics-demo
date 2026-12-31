-- Estado vigente de Querubín Logistics: solo Vacaciones y Nómina, con inventario exacto.
-- Un objeto de más o de menos es un fallo: así ningún módulo ajeno vuelve sin una revisión explícita.
begin;
set local plpgsql.check_asserts = on;

do $$
declare
    objeto regclass;
begin
    -- 1. Inventario exacto de los esquemas del producto y de lo que instala en Auth, Storage y Realtime.
    assert (select string_agg(x, ';' order by x collate "C") from (select n.nspname||'.'||c.relname x from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname in ('public','privado','staging') and c.relkind in ('r','p')) s)
        = 'privado.correos_autorizados;privado.historial_lotes;privado.identidades;privado.operadores_nomina;privado.rh_creditos;privado.rh_pagos;privado.rh_vacaciones;public.areas_cobertura;public.controles_excel;public.dias_festivos;public.libro_hojas;public.meta_carga;public.parametros_ley;public.tabla_vacaciones_lft;public.tarifa_isr_quincenal;public.tbl_auditoria;public.tbl_empleados;public.tbl_nomina_quincenal;public.tbl_solicitudes_vac;staging.rechazos;staging.registros', 'Inventario de tablas distinto';
    assert (select string_agg(x, ';' order by x collate "C") from (select n.nspname||'.'||c.relname x from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname in ('public','privado','staging') and c.relkind in ('v','m')) s)
        = 'public.bases_nomina;public.cola_rh;public.creditos_nomina;public.mi_perfil;public.recibos;public.resumen_rh;public.saldos;public.solicitudes;public.v_auditoria_control', 'Inventario de vistas distinto';
    assert (select string_agg(x, ';' order by x collate "C") from (select n.nspname||'.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||')' x from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('public','privado','staging')) s)
        = 'privado.avisar();privado.avisar_recibo();privado.bases_laborales();privado.bases_visibles();privado.bloquear_area(equipo text);privado.calcular_nomina();privado.cargar(lote text, datos jsonb);privado.contexto();privado.control();privado.derecho(anios integer);privado.dias_cerrados(persona text);privado.estado_folio(folio text);privado.exigir_dias_vacaciones(inicio date, fin date);privado.exigir_sesion_vacaciones(inicial privado.sujeto);privado.fecha(k text);privado.habiles(inicio date, fin date);privado.inmutable();privado.numero(k text);privado.periodo(k text);privado.registrar();privado.resolver(folio text, aprobar boolean, razon text);privado.solicitar(desde date, hasta date);privado.validacion(persona text, desde date, hasta date, excluir text);privado.ventana_vacaciones(OUT desde date, OUT hasta date);privado.vincular_oauth_autorizado();public.calendario_vacaciones();public.mis_canales();public.resolver_solicitud_vacaciones(p_sol_id text, p_aprobar boolean, p_motivo text);public.solicitar_vacaciones(p_inicio date, p_fin date)', 'Inventario de funciones distinto';
    assert (select string_agg(x, ';' order by x collate "C") from (select tgrelid::regclass::text||'.'||tgname x from pg_trigger where not tgisinternal and tgrelid::regclass::text !~ '^(storage|realtime)\.') s)
        = 'auth.identities.ql_google_identidad;auth.users.ql_google_admitir;auth.users.ql_google_vincular;tbl_auditoria.inmutable;tbl_nomina_quincenal.avisar_recibo_alta;tbl_nomina_quincenal.avisar_recibo_baja;tbl_nomina_quincenal.avisar_recibo_cambio;tbl_solicitudes_vac.avisar_alta;tbl_solicitudes_vac.avisar_cambio;tbl_solicitudes_vac.registrar', 'Inventario de disparadores distinto';
    assert (select string_agg(x, ';' order by x collate "C") from (select schemaname||'.'||tablename||'.'||policyname x from pg_policies where schemaname in ('public','privado','staging','storage','realtime') and policyname !~ '_propietario$') s)
        = 'privado.correos_autorizados.correos_sin_cliente;privado.historial_lotes.solo_admin;privado.identidades.vinculos_sin_cliente;privado.operadores_nomina.operador_sesion;privado.rh_creditos.lectura;privado.rh_pagos.lectura;privado.rh_vacaciones.lectura;privado.rh_vacaciones.sumar_cierres;public.areas_cobertura.sesion_vigente;public.controles_excel.lectura_rh;public.dias_festivos.sesion_vigente;public.libro_hojas.lectura_rh;public.meta_carga.lote_rh;public.parametros_ley.sesion_vigente;public.tabla_vacaciones_lft.sesion_vigente;public.tarifa_isr_quincenal.sesion_vigente;public.tbl_auditoria.historial_rh;public.tbl_empleados.directorio;public.tbl_nomina_quincenal.titular_o_rh;public.tbl_solicitudes_vac.titular_o_rh;realtime.messages.querubin_avisos;staging.rechazos.rechazos_sin_cliente;staging.registros.registros_sin_cliente;storage.objects.querubin_descarga_rh;storage.objects.querubin_solo_vacaciones_nomina', 'Inventario de políticas distinto';
    assert not exists (
        select from pg_namespace where nspname !~ '^pg_' and nspname not in ('information_schema','public','privado','staging',
            'auth','storage','realtime','extensions','graphql','graphql_public','vault','net','cron','pgbouncer',
            'supabase_functions','supabase_migrations','pgsodium','pgsodium_masks','_realtime','_analytics')
    ), 'Hay un esquema fuera del producto';

    -- 2. Cada tabla: clave primaria, política y FORCE RLS; sin escritura ni borrado directo desde la API.
    for objeto in select c.oid::regclass from pg_class c join pg_namespace n on n.oid=c.relnamespace
                  where n.nspname in ('public','privado','staging') and c.relkind in ('r','p') loop
        assert (select relrowsecurity and relforcerowsecurity from pg_class where oid=objeto)
           and exists(select from pg_constraint where conrelid=objeto and contype='p')
           and exists(select from pg_policy where polrelid=objeto),
           format('Falta clave primaria, política o FORCE RLS en %s', objeto);
        assert not has_any_column_privilege('anon',objeto,'SELECT,INSERT,UPDATE')
           and not has_any_column_privilege('authenticated',objeto,'INSERT,UPDATE')
           and not has_table_privilege('authenticated',objeto,'DELETE,TRUNCATE'),
           format('Acceso directo excesivo en %s', objeto);
    end loop;
    for objeto in select c.oid::regclass from pg_class c where c.relnamespace='public'::regnamespace and c.relkind in ('v','m') loop
        assert (select reloptions @> array['security_invoker=true'] from pg_class where oid=objeto)
           and not has_any_column_privilege('anon',objeto,'SELECT')
           and has_table_privilege('authenticated',objeto,'SELECT'),
           format('Privilegios incorrectos en vista %s', objeto);
    end loop;
    assert not exists (select from pg_proc where pronamespace='public'::regnamespace and prosecdef),
           'Función privilegiada en esquema público';
    assert not exists (select from pg_proc p where p.pronamespace in ('public'::regnamespace,'privado'::regnamespace)
                       and (p.proconfig is null or not p.proconfig @> array['search_path=""'])),
           'Función sin search_path fijo';
    assert has_function_privilege('authenticated','privado.control()','EXECUTE')
       and not has_function_privilege('anon','privado.control()','EXECUTE'), 'Permiso incorrecto en control()';
    assert (select not prosecdef from pg_proc where oid='privado.cargar(text,jsonb)'::regprocedure)
       and not has_function_privilege('anon','privado.cargar(text,jsonb)','EXECUTE')
       and not has_function_privilege('authenticated','privado.cargar(text,jsonb)','EXECUTE')
       and not has_function_privilege('service_role','privado.cargar(text,jsonb)','EXECUTE'),
       'El conector administrativo no debe elevar permisos ni ser invocable por la API';

    -- 3. Modelo vigente: titular, RH y Nómina. Ninguna política ni función concede permisos por área.
    assert not exists (select from pg_policies where schemaname in ('public','privado','staging')
                       and (coalesce(qual,'')||coalesce(with_check,'')) ~ 'supervisor'), 'Política con rama de supervisor';
    assert not exists (select from pg_proc p where p.pronamespace in ('public'::regnamespace,'privado'::regnamespace)
                       and p.prosrc ~ 'rol *= *''supervisor''' and p.proname <> 'contexto'), 'Función con permisos de supervisor';
    assert (select string_agg(attname||':'||format_type(atttypid,atttypmod),',' order by attnum)
            from pg_attribute where attrelid='public.cola_rh'::regclass and attnum>0)
           = 'prioridad:integer,tipo:text,folio:text,emp_id:text,area:text,fecha:date,detalle:text', 'Cambió cola_rh';
    assert (select string_agg(attname,',' order by attnum) from pg_attribute
            where attrelid='public.resumen_rh'::regclass and attnum>0)
           = 'empleados,deposito,neto_q23,neto_q24,pendientes,actualizado', 'Cambió resumen_rh';
    assert (select count(*)=10 and bool_and(to_regclass(objeto_sql) is not null) from public.libro_hojas),
           'El catálogo del libro apunta a objetos inexistentes';
    assert not exists(select from public.libro_hojas where destino not in ('general','personal','vacaciones','nomina')), 'Ruta de RH fuera del producto';
    assert (select count(*)=34 from public.parametros_ley), 'Cambió el catálogo de ley';

    -- 4. Avisos: recibos y permisos con bitácora; ninguno ejecutable por clientes.
    assert (select count(*)=3 from pg_trigger where not tgisinternal and tgenabled='O'
            and tgrelid='public.tbl_nomina_quincenal'::regclass and tgname like 'avisar_recibo_%'), 'Faltan avisos de recibos';
    assert (select count(*)=3 from pg_trigger where not tgisinternal and tgenabled='O'
            and tgrelid='public.tbl_solicitudes_vac'::regclass and tgname in ('avisar_alta','avisar_cambio','registrar')),
           'Faltan avisos o bitácora de permisos';
    assert not has_function_privilege('anon','public.mis_canales()','EXECUTE')
       and not has_function_privilege('authenticated','privado.avisar_recibo()','EXECUTE')
       and not has_function_privilege('authenticated','privado.avisar()','EXECUTE'), 'Avisos ejecutables por clientes';

    -- 5. Ningún comentario del catálogo conserva terminología de almacén o capacitación.
    assert not exists (
        select from pg_description d
        join pg_class c on c.oid = d.objoid and d.classoid = 'pg_class'::regclass
        join pg_namespace n on n.oid = c.relnamespace
        where n.nspname in ('public','privado','staging')
          and d.description ~* '\malmac[eé]n\M|\membarques\M|\minventarios\M|\msurtido\M|\mpicking\M|capacitaci[oó]n|\mdc-?3\M'
        union all
        select from pg_description d
        join pg_proc p on p.oid = d.objoid and d.classoid = 'pg_proc'::regclass
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname in ('public','privado','staging')
          and d.description ~* '\malmac[eé]n\M|\membarques\M|\minventarios\M|\msurtido\M|\mpicking\M|capacitaci[oó]n|\mdc-?3\M'
    ), 'Comentario ajeno a Vacaciones y Nómina';
end $$;
rollback;
