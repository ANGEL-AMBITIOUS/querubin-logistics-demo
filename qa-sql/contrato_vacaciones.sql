-- The keys in the README are an executable contract, not an inferred join by name.
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
DO $test$
DECLARE
    spec record;
    id_proc regprocedure;
    rel regclass;
BEGIN
    FOR spec IN SELECT * FROM (VALUES
      ('public.tbl_empleados','emp_id','public.areas_cobertura','area','area'),
      ('public.tbl_solicitudes_vac','sol_id','public.tbl_empleados','emp_id,area','emp_id,area'),
      ('public.tbl_auditoria','id','public.tbl_solicitudes_vac','sol_id','sol_id'),
      ('public.tbl_auditoria','id','auth.users','actor','id'),
      ('public.controles_excel','orden','public.meta_carga','libro_sha256','lote')
    ) AS x(child,pk,parent_ref,cols,target) LOOP
      rel:=spec.child::regclass;
      ASSERT EXISTS (SELECT FROM pg_constraint c WHERE c.conrelid=rel AND c.contype='p'
          AND (SELECT string_agg(a.attname,',' ORDER BY i.ord) FROM unnest(c.conkey) WITH ORDINALITY i(id,ord)
               JOIN pg_attribute a ON a.attrelid=rel AND a.attnum=i.id)=spec.pk), 'PK: '||spec.child;
      ASSERT EXISTS (SELECT FROM pg_constraint c WHERE c.conrelid=rel AND c.confrelid=spec.parent_ref::regclass
          AND c.contype='f' AND c.convalidated
          AND (SELECT string_agg(a.attname,',' ORDER BY i.ord) FROM unnest(c.conkey) WITH ORDINALITY i(id,ord)
            JOIN pg_attribute a ON a.attrelid=rel AND a.attnum=i.id)=spec.cols
          AND (SELECT string_agg(a.attname,',' ORDER BY i.ord) FROM unnest(c.confkey) WITH ORDINALITY i(id,ord)
            JOIN pg_attribute a ON a.attrelid=c.confrelid AND a.attnum=i.id)=spec.target
          AND NOT EXISTS (SELECT FROM pg_index idx WHERE idx.indrelid=rel AND idx.indisunique
            AND idx.indpred IS NULL AND idx.indexprs IS NULL AND idx.indkey::smallint[] <@ c.conkey)),
          'Unexpected FK or many-to-one cardinality: '||spec.child||'.'||spec.cols;
      ASSERT (SELECT relrowsecurity AND relforcerowsecurity FROM pg_class WHERE oid=rel), 'RLS: '||spec.child;
      ASSERT NOT has_any_column_privilege('anon',rel,'SELECT,INSERT,UPDATE')
          AND NOT has_any_column_privilege('authenticated',rel,'INSERT,UPDATE')
          AND NOT has_table_privilege('authenticated',rel,'DELETE,TRUNCATE'), 'Direct privilege: '||spec.child;
    END LOOP;
    FOR spec IN SELECT * FROM (VALUES ('public.tbl_solicitudes_vac','emp_id'),('public.tbl_solicitudes_vac','area'),
      ('public.tbl_auditoria','sol_id'),('public.tbl_auditoria','actor'),('public.controles_excel','libro_sha256')) AS x(tbl,col) LOOP
        ASSERT EXISTS (SELECT FROM pg_index i JOIN pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=i.indkey[0]
            WHERE i.indrelid=spec.tbl::regclass AND i.indisvalid AND i.indisready AND i.indpred IS NULL AND a.attname=spec.col),
            'Missing leading index: '||spec.tbl||'.'||spec.col;
    END LOOP;
    ASSERT EXISTS (SELECT FROM pg_attribute WHERE attrelid='public.tbl_auditoria'::regclass AND attname='actor'
      AND atttypid='uuid'::regtype AND NOT attnotnull), 'Actor is an optional reference';
    ASSERT EXISTS (SELECT FROM pg_attribute WHERE attrelid='public.tbl_auditoria'::regclass AND attname='id'
      AND atttypid='uuid'::regtype AND attnotnull), 'Audit id must be a UUID';
    ASSERT EXISTS (SELECT FROM pg_attribute WHERE attrelid='public.controles_excel'::regclass AND attname='orden'
      AND atttypid='smallint'::regtype AND attnotnull), 'Excel control order must be smallint';
    FOREACH id_proc IN ARRAY ARRAY['public.calendario_vacaciones()'::regprocedure,
        'public.solicitar_vacaciones(date,date)'::regprocedure,
        'public.resolver_solicitud_vacaciones(text,boolean,text)'::regprocedure] LOOP
        ASSERT (SELECT NOT prosecdef AND nullif(obj_description(oid,'pg_proc'),'') IS NOT NULL FROM pg_proc WHERE oid=id_proc),
            'Undocumented or privileged public entry: '||id_proc;
        ASSERT has_function_privilege('authenticated',id_proc,'EXECUTE') AND NOT has_function_privilege('anon',id_proc,'EXECUTE'),
            'Wrong function permission: '||id_proc;
    END LOOP;
END $test$;
ROLLBACK;
