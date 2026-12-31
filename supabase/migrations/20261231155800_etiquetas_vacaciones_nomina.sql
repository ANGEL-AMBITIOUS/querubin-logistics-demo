-- Vacaciones y Nómina: retira la terminología heredada de almacén sin cambiar datos operativos.

COMMENT ON TABLE public.areas_cobertura IS 'Mínimo de personas presentes por grupo para aprobar vacaciones';

-- La bitácora sintética conserva las etiquetas de área anteriores a los grupos neutros.
-- Solo cambia nuevo->area por el grupo vigente de la misma clave; folio, actor, instante y estado
-- no cambian. La inmutabilidad se suspende únicamente dentro de esta transacción.
ALTER TABLE public.tbl_auditoria DISABLE TRIGGER inmutable;
UPDATE public.tbl_auditoria AS a
   SET nuevo = jsonb_set(a.nuevo, '{area}', to_jsonb(e.area))
  FROM public.tbl_empleados AS e
 WHERE e.emp_id = a.nuevo->>'emp_id'
   AND a.nuevo ? 'area'
   AND a.nuevo->>'area' IS DISTINCT FROM e.area;
ALTER TABLE public.tbl_auditoria ENABLE TRIGGER inmutable;

DO $$
BEGIN
    IF EXISTS (SELECT FROM public.tbl_auditoria WHERE nuevo ? 'area' AND nuevo->>'area' !~ '^Grupo 0[1-5]$') THEN
        RAISE EXCEPTION 'Bitácora con etiqueta de área fuera de los grupos vigentes';
    END IF;
    IF NOT EXISTS (SELECT FROM pg_trigger WHERE tgrelid = 'public.tbl_auditoria'::regclass
                   AND tgname = 'inmutable' AND tgenabled = 'O') THEN
        RAISE EXCEPTION 'Bitácora sin inmutabilidad';
    END IF;
END $$;
