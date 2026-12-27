-- Diccionario técnico de RH. Filtrar por objeto o campo, sin consultar datos personales.
select n.nspname as esquema,c.relname as objeto,a.attnum as posicion,a.attname as campo,
 format_type(a.atttypid,a.atttypmod) as tipo,
 case when c.relkind='v' then 'Derivada' when a.attnotnull then 'Obligatorio' else 'Opcional' end as captura,
 col_description(c.oid,a.attnum) as significado,
 (select string_agg(pg_get_constraintdef(k.oid), ' | ' order by k.conname)
  from pg_constraint k where k.conrelid=c.oid and a.attnum=any(k.conkey) and k.contype in ('p','f','u')) as claves
from pg_class c join pg_namespace n on n.oid=c.relnamespace
join pg_attribute a on a.attrelid=c.oid and a.attnum>0 and not a.attisdropped
where n.nspname in ('public','privado','staging') and c.relkind in ('r','v')
order by esquema,objeto,posicion;
