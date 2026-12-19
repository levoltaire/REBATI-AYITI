-- =====================================================================
-- BATI-HAÏTI — Migration 5 : droits d'accès PostgreSQL (GRANT)
-- Les projets Supabase récents n'accordent plus automatiquement l'accès
-- aux tables et fonctions du schéma public. Ces droits ouvrent la porte ;
-- ce sont les règles RLS (migration 2) qui décident ligne par ligne.
-- Toutes les tables ont la RLS activée : sans règle, aucun accès.
-- =====================================================================

grant usage on schema public to anon, authenticated, service_role;

-- Visiteurs non connectés : uniquement les référentiels publics.
grant select on public.departments, public.municipalities, public.project_types to anon;

-- Utilisateurs connectés : accès filtré par la RLS.
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- Rôle serveur (jamais utilisé par l'application web).
grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;
grant execute on all functions in schema public to service_role;

-- Fonctions : fermées à tous (y compris PUBLIC et visiteurs), puis ouvertes
-- aux seuls utilisateurs connectés (RPC et fonctions des règles RLS).
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;

-- Les fonctions internes (préfixe _) et les déclencheurs restent fermés.
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and (p.proname like '\_%' or p.proname in
             ('handle_new_user','forbid_mutation','protect_professional','protect_profile'))
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
  end loop;
end $$;
