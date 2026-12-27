-- Patrimônio, movimentos financeiros e financiamentos.
-- Escopo: contas já existentes; não cria convites nem contas de convidados.
-- Pré-requisito: migração 20261220_patrimonio_internacional_cobrancas.sql aplicada.
-- A associação inicial dos imóveis e usuários existentes ocorre na mesma transação,
-- antes das políticas RLS, para evitar uma janela em que os imóveis fiquem invisíveis.

create extension if not exists pgcrypto;

create table if not exists public.familias (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  criado_por uuid not null references auth.users(id) on delete restrict,
  criado_em timestamptz not null default now()
);

create table if not exists public.familia_membros (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  user_id uuid not null unique references auth.users(id) on delete cascade,
  email text not null,
  nome text,
  papel text not null check (papel in ('admin','membro')),
  estado text not null default 'ativo' check (estado in ('ativo','revogado')),
  criado_em timestamptz not null default now(),
  unique (familia_id, email)
);
create index if not exists familia_membros_familia_idx on public.familia_membros(familia_id);

alter table public.imoveis
  add column if not exists familia_id uuid references public.familias(id) on delete cascade,
  add column if not exists titular_principal text;
create index if not exists imoveis_familia_id_idx on public.imoveis(familia_id);

create table if not exists public.familia_acesso_imoveis (
  id uuid primary key default gen_random_uuid(),
  membro_id uuid not null references public.familia_membros(id) on delete cascade,
  imovel_id bigint not null references public.imoveis(id) on delete cascade,
  permissao text not null default 'leitura' check (permissao in ('leitura','edicao')),
  criado_em timestamptz not null default now(),
  unique (membro_id, imovel_id)
);

create table if not exists public.movimentos_financeiros (
  id uuid primary key default gen_random_uuid(),
  imovel_id bigint not null references public.imoveis(id) on delete cascade,
  tipo text not null check (tipo in ('despesa','outra_receita')),
  descricao text not null,
  categoria text not null default 'Outro',
  valor numeric(14,2) not null check (valor > 0),
  moeda text not null check (moeda in ('BRL','EUR')),
  vencimento date not null,
  pago_em date,
  estado text not null default 'previsto' check (estado in ('previsto','pago','cancelado')),
  grupo_recorrencia uuid,
  recorrencia_meses smallint not null default 0 check (recorrencia_meses in (0,1,2,3,4,6,12)),
  criado_por uuid references auth.users(id) on delete set null,
  criado_em timestamptz not null default now()
);
create index if not exists movimentos_imovel_venc_idx on public.movimentos_financeiros(imovel_id,vencimento);

create table if not exists public.financiamentos (
  id uuid primary key default gen_random_uuid(),
  imovel_id bigint not null references public.imoveis(id) on delete cascade,
  credor text not null,
  descricao text not null default 'Financiamento imobiliário',
  moeda text not null check (moeda in ('BRL','EUR')),
  principal_inicial numeric(14,2) not null check (principal_inicial > 0),
  data_inicio date not null,
  primeiro_vencimento date not null,
  prazo_meses integer not null check (prazo_meses between 1 and 600),
  metodo text not null check (metodo in ('SAC','PRICE')),
  taxa_anual_inicial numeric(8,5) not null check (taxa_anual_inicial >= 0 and taxa_anual_inicial <= 100),
  ativo boolean not null default true,
  criado_por uuid references auth.users(id) on delete set null,
  criado_em timestamptz not null default now()
);
create index if not exists financiamentos_imovel_idx on public.financiamentos(imovel_id);

create table if not exists public.financiamento_taxas (
  id uuid primary key default gen_random_uuid(),
  financiamento_id uuid not null references public.financiamentos(id) on delete cascade,
  mes_efetivo date not null,
  taxa_anual numeric(8,5) not null check (taxa_anual >= 0 and taxa_anual <= 100),
  criado_em timestamptz not null default now(),
  unique(financiamento_id,mes_efetivo)
);

create table if not exists public.financiamento_pagamentos (
  id uuid primary key default gen_random_uuid(),
  financiamento_id uuid not null references public.financiamentos(id) on delete cascade,
  numero_parcela integer not null,
  pago_em date not null,
  valor_total numeric(14,2) not null check (valor_total >= 0),
  principal_pago numeric(14,2) not null check (principal_pago >= 0),
  juros_pagos numeric(14,2) not null check (juros_pagos >= 0),
  observacao text,
  criado_por uuid references auth.users(id) on delete set null,
  criado_em timestamptz not null default now(),
  unique(financiamento_id,numero_parcela)
);
create index if not exists financiamento_pagamentos_fin_idx on public.financiamento_pagamentos(financiamento_id,numero_parcela);

-- Seed da família atual: requer exatamente um admin mapeado e as contas existentes.
do $$
declare
  v_admin_count integer;
  v_admin_id uuid;
  v_admin_email text;
  v_admin_name text;
  v_family_id uuid;
begin
  select count(*) into v_admin_count
  from public.usuarios u join auth.users au on lower(au.email)=lower(u.email)
  where coalesce(u.is_admin,false);
  if v_admin_count <> 1 then
    raise exception 'Esperava exatamente uma conta administradora vinculada ao Auth; encontrei %.', v_admin_count;
  end if;
  if exists (
    select 1 from public.usuarios group by lower(email) having count(*) > 1
  ) then
    raise exception 'Há e-mails duplicados em public.usuarios; corrija antes da associação familiar.';
  end if;
  select au.id, lower(au.email), coalesce(nullif(trim(u.nome),''),lower(au.email))
  into v_admin_id, v_admin_email, v_admin_name
  from public.usuarios u join auth.users au on lower(au.email)=lower(u.email)
  where coalesce(u.is_admin,false) limit 1;

  insert into public.familias(nome,criado_por)
  values ('Patrimônio Familiar',v_admin_id) returning id into v_family_id;

  insert into public.familia_membros(familia_id,user_id,email,nome,papel,estado)
  values (v_family_id,v_admin_id,v_admin_email,v_admin_name,'admin','ativo');

  insert into public.familia_membros(familia_id,user_id,email,nome,papel,estado)
  select v_family_id,au.id,lower(au.email),u.nome,'membro','ativo'
  from public.usuarios u join auth.users au on lower(au.email)=lower(u.email)
  where au.id<>v_admin_id;

  update public.imoveis set familia_id=v_family_id where familia_id is null;

  insert into public.familia_acesso_imoveis(membro_id,imovel_id,permissao)
  select fm.id,i.id,'edicao'
  from public.familia_membros fm cross join public.imoveis i
  where fm.familia_id=v_family_id and fm.papel='membro' and i.familia_id=v_family_id;
end $$;

create or replace function public.familia_id_atual()
returns uuid language sql stable security definer set search_path=public,auth set row_security=off as $$
  select fm.familia_id from public.familia_membros fm
  where fm.user_id=auth.uid() and fm.estado='ativo' limit 1;
$$;

create or replace function public.pode_ver_imovel(p_imovel_id bigint)
returns boolean language sql stable security definer set search_path=public,auth set row_security=off as $$
  select exists (
    select 1 from public.imoveis i
    join public.familia_membros fm on fm.familia_id=i.familia_id
    where i.id=p_imovel_id and fm.user_id=auth.uid() and fm.estado='ativo'
      and (fm.papel='admin' or exists (
        select 1 from public.familia_acesso_imoveis a
        where a.membro_id=fm.id and a.imovel_id=i.id
      ))
  );
$$;

create or replace function public.pode_editar_imovel(p_imovel_id bigint)
returns boolean language sql stable security definer set search_path=public,auth set row_security=off as $$
  select exists (
    select 1 from public.imoveis i
    join public.familia_membros fm on fm.familia_id=i.familia_id
    where i.id=p_imovel_id and fm.user_id=auth.uid() and fm.estado='ativo'
      and (fm.papel='admin' or exists (
        select 1 from public.familia_acesso_imoveis a
        where a.membro_id=fm.id and a.imovel_id=i.id and a.permissao='edicao'
      ))
  );
$$;

create or replace function public.e_admin_familia()
returns boolean language sql stable security definer set search_path=public,auth set row_security=off as $$
  select exists(select 1 from public.familia_membros fm
    where fm.user_id=auth.uid() and fm.estado='ativo' and fm.papel='admin');
$$;

-- Replace broad property policies only after every current property/account is associated.
do $$ declare p record; begin
  for p in select policyname from pg_policies where schemaname='public' and tablename='imoveis' loop
    execute format('drop policy %I on public.imoveis',p.policyname);
  end loop;
end $$;
alter table public.imoveis enable row level security;
create policy imoveis_family_select on public.imoveis for select to authenticated using (public.pode_ver_imovel(id));
create policy imoveis_family_insert on public.imoveis for insert to authenticated with check (familia_id=public.familia_id_atual() and public.e_admin_familia());
create policy imoveis_family_update on public.imoveis for update to authenticated using (public.pode_editar_imovel(id)) with check (public.pode_editar_imovel(id));
create policy imoveis_family_delete on public.imoveis for delete to authenticated using (public.e_admin_familia() and familia_id=public.familia_id_atual());

alter table public.documentos enable row level security;
create policy documentos_family_select on public.documentos for select to authenticated using (public.pode_ver_imovel(imovel_id));
create policy documentos_family_insert on public.documentos for insert to authenticated with check (public.pode_editar_imovel(imovel_id));
create policy documentos_family_update on public.documentos for update to authenticated using (public.pode_editar_imovel(imovel_id)) with check (public.pode_editar_imovel(imovel_id));
create policy documentos_family_delete on public.documentos for delete to authenticated using (public.pode_editar_imovel(imovel_id));

alter table public.pagamentos enable row level security;
create policy pagamentos_family_select on public.pagamentos for select to authenticated using (public.pode_ver_imovel(imovel_id));
create policy pagamentos_family_insert on public.pagamentos for insert to authenticated with check (public.pode_editar_imovel(imovel_id));
create policy pagamentos_family_update on public.pagamentos for update to authenticated using (public.pode_editar_imovel(imovel_id)) with check (public.pode_editar_imovel(imovel_id));
create policy pagamentos_family_delete on public.pagamentos for delete to authenticated using (public.pode_editar_imovel(imovel_id));

alter table public.familias enable row level security;
create policy familias_family_select on public.familias for select to authenticated using (id=public.familia_id_atual());
alter table public.familia_membros enable row level security;
create policy familia_membros_self_or_admin_select on public.familia_membros for select to authenticated using (user_id=auth.uid() or (familia_id=public.familia_id_atual() and public.e_admin_familia()));
alter table public.familia_acesso_imoveis enable row level security;
create policy familia_acesso_self_or_admin_select on public.familia_acesso_imoveis for select to authenticated using (membro_id in (select id from public.familia_membros where user_id=auth.uid()) or (public.e_admin_familia() and membro_id in (select id from public.familia_membros where familia_id=public.familia_id_atual())));

alter table public.movimentos_financeiros enable row level security;
create policy movimentos_family_select on public.movimentos_financeiros for select to authenticated using (public.pode_ver_imovel(imovel_id));
create policy movimentos_family_insert on public.movimentos_financeiros for insert to authenticated with check (public.pode_editar_imovel(imovel_id));
create policy movimentos_family_update on public.movimentos_financeiros for update to authenticated using (public.pode_editar_imovel(imovel_id)) with check (public.pode_editar_imovel(imovel_id));
create policy movimentos_family_delete on public.movimentos_financeiros for delete to authenticated using (public.pode_editar_imovel(imovel_id));

alter table public.financiamentos enable row level security;
create policy financiamentos_family_select on public.financiamentos for select to authenticated using (public.pode_ver_imovel(imovel_id));
create policy financiamentos_family_insert on public.financiamentos for insert to authenticated with check (public.pode_editar_imovel(imovel_id));
create policy financiamentos_family_update on public.financiamentos for update to authenticated using (public.pode_editar_imovel(imovel_id)) with check (public.pode_editar_imovel(imovel_id));
create policy financiamentos_family_delete on public.financiamentos for delete to authenticated using (public.pode_editar_imovel(imovel_id));

alter table public.financiamento_taxas enable row level security;
create policy financiamento_taxas_family_select on public.financiamento_taxas for select to authenticated using (exists(select 1 from public.financiamentos f where f.id=financiamento_id and public.pode_ver_imovel(f.imovel_id)));
create policy financiamento_taxas_family_insert on public.financiamento_taxas for insert to authenticated with check (exists(select 1 from public.financiamentos f where f.id=financiamento_id and public.pode_editar_imovel(f.imovel_id)));
create policy financiamento_taxas_family_update on public.financiamento_taxas for update to authenticated using (exists(select 1 from public.financiamentos f where f.id=financiamento_id and public.pode_editar_imovel(f.imovel_id))) with check (exists(select 1 from public.financiamentos f where f.id=financiamento_id and public.pode_editar_imovel(f.imovel_id)));
create policy financiamento_taxas_family_delete on public.financiamento_taxas for delete to authenticated using (exists(select 1 from public.financiamentos f where f.id=financiamento_id and public.pode_editar_imovel(f.imovel_id)));

alter table public.financiamento_pagamentos enable row level security;
create policy financiamento_pagamentos_family_select on public.financiamento_pagamentos for select to authenticated using (exists(select 1 from public.financiamentos f where f.id=financiamento_id and public.pode_ver_imovel(f.imovel_id)));
create policy financiamento_pagamentos_family_insert on public.financiamento_pagamentos for insert to authenticated with check (exists(select 1 from public.financiamentos f where f.id=financiamento_id and public.pode_editar_imovel(f.imovel_id)));
create policy financiamento_pagamentos_family_update on public.financiamento_pagamentos for update to authenticated using (exists(select 1 from public.financiamentos f where f.id=financiamento_id and public.pode_editar_imovel(f.imovel_id))) with check (exists(select 1 from public.financiamentos f where f.id=financiamento_id and public.pode_editar_imovel(f.imovel_id)));
create policy financiamento_pagamentos_family_delete on public.financiamento_pagamentos for delete to authenticated using (exists(select 1 from public.financiamentos f where f.id=financiamento_id and public.pode_editar_imovel(f.imovel_id)));

alter table public.usuarios enable row level security;
create policy usuarios_self_or_family_admin_select on public.usuarios for select to authenticated
using (lower(email)=lower(coalesce(auth.jwt()->>'email','')) or (public.e_admin_familia() and exists(
  select 1 from public.familia_membros fm where fm.familia_id=public.familia_id_atual() and lower(fm.email)=lower(usuarios.email)
)));

revoke all on function public.familia_id_atual() from public, anon;
revoke all on function public.pode_ver_imovel(bigint) from public, anon;
revoke all on function public.pode_editar_imovel(bigint) from public, anon;
revoke all on function public.e_admin_familia() from public, anon;
grant execute on function public.familia_id_atual() to authenticated;
grant execute on function public.pode_ver_imovel(bigint) to authenticated;
grant execute on function public.pode_editar_imovel(bigint) to authenticated;
grant execute on function public.e_admin_familia() to authenticated;

revoke all on public.familias,public.familia_membros,public.familia_acesso_imoveis,public.movimentos_financeiros,public.financiamentos,public.financiamento_taxas,public.financiamento_pagamentos from anon, public;
grant select on public.familias,public.familia_membros,public.familia_acesso_imoveis to authenticated;
grant select,insert,update,delete on public.movimentos_financeiros,public.financiamentos,public.financiamento_taxas,public.financiamento_pagamentos to authenticated;
