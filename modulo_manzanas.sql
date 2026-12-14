-- =====================================================================
--  Módulo «Manzanas y empresas» · Sistema de Mapeo Geográfico (INSESO)
--  Ejecutar UNA vez en Supabase > SQL Editor > New query > Run.
--  Se puede volver a ejecutar sin perder datos. No toca las tablas de encamados.
-- =====================================================================

-- 1. Supervisores del módulo (por correo)
create table if not exists public.mz_supervisores (
  email text primary key
);
insert into public.mz_supervisores (email) values ('jose.eko@inseso.org')
  on conflict do nothing;

create or replace function public.mz_es_supervisor()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.mz_supervisores
                 where lower(email) = lower(coalesce(auth.jwt() ->> 'email', '')));
$$;
grant execute on function public.mz_es_supervisor() to authenticated;

-- 2. Manzanas (se cargan desde el GeoJSON del script)
create table if not exists public.mz_manzanas (
  codigo        text primary key,
  zona          text not null,
  lote          int,
  superficie_m2 numeric,
  lat           double precision,
  lon           double precision,
  geom          jsonb not null,
  estado        text not null default 'pendiente'
                check (estado in ('pendiente','en_curso','terminada')),
  terminada_por text,
  terminada_en  timestamptz,
  creado        timestamptz not null default now()
);
create index if not exists mz_manzanas_lote on public.mz_manzanas (zona, lote);

-- 3. Asignación de lotes a verificadores (por correo de su cuenta)
create table if not exists public.mz_asignaciones (
  zona  text not null,
  lote  int  not null,
  email text not null,
  primary key (zona, lote)
);

create or replace function public.mz_mi_lote(p_zona text, p_lote int)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.mz_asignaciones a
                 where a.zona = p_zona and a.lote = p_lote
                   and lower(a.email) = lower(coalesce(auth.jwt() ->> 'email', '')));
$$;
grant execute on function public.mz_mi_lote(text, int) to authenticated;

-- 4. Establecimientos visitados
create table if not exists public.mz_establecimientos (
  id                 uuid primary key default gen_random_uuid(),
  client_id          text unique not null,
  manzana            text references public.mz_manzanas(codigo) on update cascade,
  verificador        text not null default (auth.jwt() ->> 'email'),
  resultado_visita   text not null default 'atendido'
                     check (resultado_visita in ('atendido','cerrado','sin_responsable','rechazo')),
  nombre_comercial   text,
  razon_social       text,
  nif                text,
  actividad          text,
  n_trabajadores     int,
  inscrita           text check (inscrita in ('si','no','no_sabe')),
  num_patronal       text,
  contacto_nombre    text,
  contacto_telefono  text,
  observaciones      text,
  lat                double precision,
  lon                double precision,
  precision_m        numeric,
  foto               text,
  fecha_visita       timestamptz not null default now(),
  creado             timestamptz not null default now()
);
create index if not exists mz_estab_manzana on public.mz_establecimientos (manzana);
create index if not exists mz_estab_verif   on public.mz_establecimientos (lower(verificador));

-- 5. Seguridad por filas (RLS)
alter table public.mz_supervisores     enable row level security;
alter table public.mz_manzanas         enable row level security;
alter table public.mz_asignaciones     enable row level security;
alter table public.mz_establecimientos enable row level security;

drop policy if exists mz_sup_select on public.mz_supervisores;
create policy mz_sup_select on public.mz_supervisores for select to authenticated
  using (public.mz_es_supervisor());

-- Manzanas: el supervisor ve y gestiona todas; el verificador ve las de sus lotes
-- y puede cambiar su estado.
drop policy if exists mz_mz_select on public.mz_manzanas;
create policy mz_mz_select on public.mz_manzanas for select to authenticated
  using (public.mz_es_supervisor() or public.mz_mi_lote(zona, lote));
drop policy if exists mz_mz_insert on public.mz_manzanas;
create policy mz_mz_insert on public.mz_manzanas for insert to authenticated
  with check (public.mz_es_supervisor());
drop policy if exists mz_mz_update on public.mz_manzanas;
create policy mz_mz_update on public.mz_manzanas for update to authenticated
  using (public.mz_es_supervisor() or public.mz_mi_lote(zona, lote))
  with check (public.mz_es_supervisor() or public.mz_mi_lote(zona, lote));
drop policy if exists mz_mz_delete on public.mz_manzanas;
create policy mz_mz_delete on public.mz_manzanas for delete to authenticated
  using (public.mz_es_supervisor());

-- Asignaciones: el supervisor gestiona; el verificador ve las suyas.
drop policy if exists mz_as_select on public.mz_asignaciones;
create policy mz_as_select on public.mz_asignaciones for select to authenticated
  using (public.mz_es_supervisor()
         or lower(email) = lower(coalesce(auth.jwt() ->> 'email', '')));
drop policy if exists mz_as_write on public.mz_asignaciones;
create policy mz_as_write on public.mz_asignaciones for all to authenticated
  using (public.mz_es_supervisor()) with check (public.mz_es_supervisor());

-- Establecimientos: cada verificador ve y corrige los suyos; el supervisor, todos.
drop policy if exists mz_es_select on public.mz_establecimientos;
create policy mz_es_select on public.mz_establecimientos for select to authenticated
  using (public.mz_es_supervisor()
         or lower(verificador) = lower(coalesce(auth.jwt() ->> 'email', '')));
drop policy if exists mz_es_insert on public.mz_establecimientos;
create policy mz_es_insert on public.mz_establecimientos for insert to authenticated
  with check (public.mz_es_supervisor()
              or lower(verificador) = lower(coalesce(auth.jwt() ->> 'email', '')));
drop policy if exists mz_es_update on public.mz_establecimientos;
create policy mz_es_update on public.mz_establecimientos for update to authenticated
  using (public.mz_es_supervisor()
         or lower(verificador) = lower(coalesce(auth.jwt() ->> 'email', '')))
  with check (public.mz_es_supervisor()
              or lower(verificador) = lower(coalesce(auth.jwt() ->> 'email', '')));
drop policy if exists mz_es_delete on public.mz_establecimientos;
create policy mz_es_delete on public.mz_establecimientos for delete to authenticated
  using (public.mz_es_supervisor());

grant select, insert, update, delete on public.mz_manzanas, public.mz_asignaciones,
  public.mz_establecimientos to authenticated;
grant select on public.mz_supervisores to authenticated;

-- 6. Fotos de fachada (bucket privado)
insert into storage.buckets (id, name, public)
  values ('mz-fotos', 'mz-fotos', false)
  on conflict (id) do nothing;

drop policy if exists mz_fotos_insert on storage.objects;
create policy mz_fotos_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'mz-fotos' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists mz_fotos_select on storage.objects;
create policy mz_fotos_select on storage.objects for select to authenticated
  using (bucket_id = 'mz-fotos'
         and ((storage.foldername(name))[1] = auth.uid()::text or public.mz_es_supervisor()));

-- Comprobación: debe devolver las 4 tablas
select table_name from information_schema.tables
where table_schema = 'public' and table_name like 'mz\_%' order by 1;
