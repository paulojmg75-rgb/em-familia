-- =====================================================================
-- APP DA FAMÍLIA — esquema, permissões (RLS) e funções
-- Projeto Supabase dedicado ("familia"). Executar no SQL Editor.
-- Regras principais:
--   * Só o PRINCIPAL gera códigos, aprova entradas, gere configurações e apaga.
--   * Horários só se editam com permissão do principal (ou adulto autorizado).
--   * Filhos: só veem o que é deles; marcam TPC/compras; NUNCA apagam.
--   * Nada se apaga de vez: "apagar" = lixeira (apagado_em), 30 dias.
-- =====================================================================

-- ---------- 1. TABELAS ----------

create table if not exists public.familias (
  id uuid primary key default gen_random_uuid(),
  nome text not null check (char_length(nome) between 1 and 80),
  criada_por uuid not null default auth.uid() references auth.users(id),
  criada_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);

create table if not exists public.criancas (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  nome text not null check (char_length(nome) between 1 and 60),
  cor text not null default '#2563eb' check (cor ~ '^#[0-9a-fA-F]{6}$'),
  icone text check (char_length(icone) <= 16),
  ano text check (char_length(ano) <= 30),
  turma text check (char_length(turma) <= 30),
  escola text check (char_length(escola) <= 100),
  apagado_em timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (id, familia_id)
);

create table if not exists public.membros (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  nome text not null check (char_length(nome) between 1 and 60),
  icone text check (char_length(icone) <= 16),
  papel text not null default 'filho' check (papel in ('principal','adulto','filho','convidado')),
  crianca_id uuid,
  estado text not null default 'pendente' check (estado in ('pendente','ativo','removido')),
  pode_editar_horarios boolean not null default false,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (familia_id, user_id),
  unique (id, familia_id),
  foreign key (crianca_id, familia_id) references public.criancas(id, familia_id)
);

create table if not exists public.codigos_convite (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  codigo text not null unique check (codigo ~ '^[A-Z0-9]{8}$'),
  papel text not null check (papel in ('adulto','filho','convidado')),
  crianca_id uuid,
  usos_max int not null default 1 check (usos_max between 1 and 20),
  usos int not null default 0,
  expira_em timestamptz not null,
  ativo boolean not null default true,
  criado_por uuid default auth.uid(),
  criado_em timestamptz not null default now(),
  foreign key (crianca_id, familia_id) references public.criancas(id, familia_id)
);

create table if not exists public.tentativas_codigo (
  id bigserial primary key,
  user_id uuid not null,
  sucesso boolean not null,
  em timestamptz not null default now()
);

create table if not exists public.disciplinas (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  crianca_id uuid not null,
  nome text not null check (char_length(nome) between 1 and 60),
  cor text not null default '#16a34a' check (cor ~ '^#[0-9a-fA-F]{6}$'),
  apagado_em timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (id, familia_id),
  foreign key (crianca_id, familia_id) references public.criancas(id, familia_id)
);

-- Um "horário" é um quadro semanal com nome (escolar, futebol, estudo...).
-- crianca_id nulo = atividade da família.
create table if not exists public.horarios (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  crianca_id uuid,
  nome text not null check (char_length(nome) between 1 and 80),
  tipo text not null default 'escolar' check (tipo in ('escolar','atividade','estudo','outro')),
  cor text not null default '#7c3aed' check (cor ~ '^#[0-9a-fA-F]{6}$'),
  valido_de date,
  valido_ate date,
  ativo boolean not null default true,
  apagado_em timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (id, familia_id),
  foreign key (crianca_id, familia_id) references public.criancas(id, familia_id)
);

create table if not exists public.blocos_horario (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  horario_id uuid not null,
  crianca_id uuid,                       -- preenchido por trigger a partir do horário
  dia_semana smallint not null check (dia_semana between 1 and 7),  -- 1=segunda
  hora_inicio time not null,
  hora_fim time not null,
  titulo text not null check (char_length(titulo) between 1 and 80),
  disciplina_id uuid,
  sala text check (char_length(sala) <= 40),
  local text check (char_length(local) <= 100),
  material text check (char_length(material) <= 300),
  notas text check (char_length(notas) <= 500),
  cor text check (cor ~ '^#[0-9a-fA-F]{6}$'),
  apagado_em timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  check (hora_fim > hora_inicio),
  unique (id, familia_id),
  foreign key (horario_id, familia_id) references public.horarios(id, familia_id),
  foreign key (disciplina_id, familia_id) references public.disciplinas(id, familia_id)
);

-- Exceções de um só dia (aula suprimida, sala alterada, substituição)
create table if not exists public.alteracoes_dia (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  bloco_id uuid not null,
  crianca_id uuid,                       -- por trigger
  data date not null,
  tipo text not null check (tipo in ('suprimida','substituida','sala','nota')),
  nova_sala text check (char_length(nova_sala) <= 40),
  nota text check (char_length(nota) <= 300),
  apagado_em timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  foreign key (bloco_id, familia_id) references public.blocos_horario(id, familia_id)
);

-- Detalhes de uma atividade (futebol, explicações...) ligada a um horário
create table if not exists public.atividades (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  horario_id uuid not null unique,
  crianca_id uuid,                       -- por trigger
  local text check (char_length(local) <= 120),
  equipamento text check (char_length(equipamento) <= 300),
  contacto_nome text check (char_length(contacto_nome) <= 80),
  contacto_tel text check (char_length(contacto_tel) <= 30),
  quem_leva text check (char_length(quem_leva) <= 60),
  quem_busca text check (char_length(quem_busca) <= 60),
  notas text check (char_length(notas) <= 500),
  apagado_em timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  foreign key (horario_id, familia_id) references public.horarios(id, familia_id)
);

create table if not exists public.tpc (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  crianca_id uuid not null,
  disciplina_id uuid,
  titulo text not null check (char_length(titulo) between 1 and 120),
  descricao text check (char_length(descricao) <= 1000),
  prazo date,
  prioridade smallint not null default 2 check (prioridade between 1 and 3),
  estado text not null default 'pendente' check (estado in ('por_confirmar','pendente','feito','confirmado')),
  feito_por uuid,
  feito_em timestamptz,
  confirmado_por uuid,
  confirmado_em timestamptz,
  criado_por uuid default auth.uid(),
  apagado_em timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  foreign key (crianca_id, familia_id) references public.criancas(id, familia_id),
  foreign key (disciplina_id, familia_id) references public.disciplinas(id, familia_id)
);

create table if not exists public.testes (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  crianca_id uuid not null,
  disciplina_id uuid,
  tipo text not null default 'teste' check (tipo in ('teste','ficha','trabalho','apresentacao','exame','outro')),
  titulo text not null check (char_length(titulo) between 1 and 120),
  data date not null,
  hora time,
  materia text check (char_length(materia) <= 1000),
  estado text not null default 'confirmado' check (estado in ('por_confirmar','confirmado')),
  resultado numeric(5,2),
  escala text check (escala in ('1-5','0-20','%')),
  criado_por uuid default auth.uid(),
  apagado_em timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  foreign key (crianca_id, familia_id) references public.criancas(id, familia_id),
  foreign key (disciplina_id, familia_id) references public.disciplinas(id, familia_id)
);

create table if not exists public.pedidos_alteracao (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  crianca_id uuid,
  tipo text not null default 'outro' check (tipo in ('horario','tpc','teste','atividade','outro')),
  mensagem text not null check (char_length(mensagem) between 1 and 500),
  estado text not null default 'pendente' check (estado in ('pendente','aceite','recusado')),
  resposta text check (char_length(resposta) <= 300),
  resolvido_por uuid,
  resolvido_em timestamptz,
  criado_por uuid default auth.uid(),
  criado_em timestamptz not null default now(),
  foreign key (crianca_id, familia_id) references public.criancas(id, familia_id)
);

create table if not exists public.listas_compras (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  nome text not null check (char_length(nome) between 1 and 60),
  apagado_em timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (id, familia_id)
);

create table if not exists public.itens_compra (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  lista_id uuid not null,
  nome text not null check (char_length(nome) between 1 and 100),
  quantidade text check (char_length(quantidade) <= 30),
  categoria text not null default 'Outros' check (char_length(categoria) <= 40),
  preco numeric(8,2) check (preco >= 0),
  no_cesto boolean not null default false,
  no_cesto_por uuid,
  no_cesto_em timestamptz,
  concluido_em timestamptz,               -- "compras concluídas" -> histórico
  criado_por uuid default auth.uid(),
  apagado_em timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  foreign key (lista_id, familia_id) references public.listas_compras(id, familia_id)
);

create table if not exists public.tarefas (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  titulo text not null check (char_length(titulo) between 1 and 120),
  descricao text check (char_length(descricao) <= 500),
  atribuida_a uuid,                       -- membros.id
  prazo date,
  feito boolean not null default false,
  feito_por uuid,
  feito_em timestamptz,
  criado_por uuid default auth.uid(),
  apagado_em timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  foreign key (atribuida_a, familia_id) references public.membros(id, familia_id)
);

create table if not exists public.eventos (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  titulo text not null check (char_length(titulo) between 1 and 120),
  data date not null,
  hora time,
  tipo text not null default 'outro' check (tipo in ('aniversario','consulta','escola','outro')),
  anual boolean not null default false,
  aviso_dias int not null default 1 check (aviso_dias between 0 and 60),
  crianca_id uuid,
  nota text check (char_length(nota) <= 500),
  criado_por uuid default auth.uid(),
  apagado_em timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  foreign key (crianca_id, familia_id) references public.criancas(id, familia_id)
);

create table if not exists public.notas (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familias(id) on delete cascade,
  tipo text not null default 'nota' check (tipo in ('interesse','lembranca','nota')),
  titulo text not null check (char_length(titulo) between 1 and 120),
  texto text check (char_length(texto) <= 2000),
  crianca_id uuid,
  visivel_filhos boolean not null default true,
  criado_por uuid default auth.uid(),
  apagado_em timestamptz,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  foreign key (crianca_id, familia_id) references public.criancas(id, familia_id)
);

-- índices
create index if not exists i_membros_user on public.membros(user_id);
create index if not exists i_membros_fam on public.membros(familia_id);
create index if not exists i_criancas_fam on public.criancas(familia_id);
create index if not exists i_disc_cri on public.disciplinas(crianca_id);
create index if not exists i_hor_fam on public.horarios(familia_id, crianca_id);
create index if not exists i_blocos_hor on public.blocos_horario(horario_id);
create index if not exists i_blocos_cri on public.blocos_horario(familia_id, crianca_id);
create index if not exists i_alt_bloco on public.alteracoes_dia(bloco_id, data);
create index if not exists i_tpc_cri on public.tpc(familia_id, crianca_id, estado);
create index if not exists i_testes_cri on public.testes(familia_id, crianca_id, data);
create index if not exists i_itens_lista on public.itens_compra(lista_id, concluido_em);
create index if not exists i_tarefas_fam on public.tarefas(familia_id);
create index if not exists i_eventos_fam on public.eventos(familia_id, data);
create index if not exists i_tent_user on public.tentativas_codigo(user_id, em);
create index if not exists i_codigos_fam on public.codigos_convite(familia_id);

-- ---------- 2. FUNÇÕES AUXILIARES (leem só a minha própria ligação) ----------

create or replace function public.f_papel(fam uuid) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select papel from public.membros
  where familia_id = fam and user_id = auth.uid() and estado = 'ativo' limit 1
$$;

create or replace function public.f_crianca(fam uuid) returns uuid
language sql stable security definer set search_path = public, pg_temp as $$
  select crianca_id from public.membros
  where familia_id = fam and user_id = auth.uid() and estado = 'ativo' limit 1
$$;

create or replace function public.f_membro_id(fam uuid) returns uuid
language sql stable security definer set search_path = public, pg_temp as $$
  select id from public.membros
  where familia_id = fam and user_id = auth.uid() and estado = 'ativo' limit 1
$$;

create or replace function public.f_principal(fam uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(public.f_papel(fam) = 'principal', false)
$$;

create or replace function public.f_pais(fam uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(public.f_papel(fam) in ('principal','adulto'), false)
$$;

create or replace function public.f_pode_horarios(fam uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(exists (
    select 1 from public.membros
    where familia_id = fam and user_id = auth.uid() and estado = 'ativo'
      and (papel = 'principal' or (papel = 'adulto' and pode_editar_horarios))
  ), false)
$$;

-- ---------- 3. TRIGGERS ----------

create or replace function public.t_tocar() returns trigger language plpgsql as $$
begin NEW.atualizado_em := now(); return NEW; end $$;

create or replace function public.t_familia_imutavel() returns trigger language plpgsql as $$
begin
  if NEW.familia_id is distinct from OLD.familia_id then
    raise exception 'Não é permitido mudar de família.' using errcode = '42501';
  end if;
  return NEW;
end $$;

create or replace function public.t_autor() returns trigger language plpgsql as $$
begin NEW.criado_por := auth.uid(); return NEW; end $$;

-- Lixeira: só o principal apaga/restaura; o adulto apenas nas listas do dia a dia
create or replace function public.t_guard_apagado() returns trigger language plpgsql as $$
declare p text;
begin
  if NEW.apagado_em is distinct from OLD.apagado_em then
    p := public.f_papel(NEW.familia_id);
    if p = 'principal' then return NEW; end if;
    if p = 'adulto' and TG_TABLE_NAME in
       ('itens_compra','tarefas','eventos','notas','tpc','testes','listas_compras') then
      return NEW;
    end if;
    raise exception 'Só o principal pode apagar ou restaurar.' using errcode = '42501';
  end if;
  return NEW;
end $$;

-- Preenche a criança a partir do horário / bloco
create or replace function public.t_crianca_do_horario() returns trigger language plpgsql as $$
begin
  select crianca_id into NEW.crianca_id from public.horarios
   where id = NEW.horario_id and familia_id = NEW.familia_id;
  return NEW;
end $$;

create or replace function public.t_crianca_do_bloco() returns trigger language plpgsql as $$
begin
  select crianca_id into NEW.crianca_id from public.blocos_horario
   where id = NEW.bloco_id and familia_id = NEW.familia_id;
  return NEW;
end $$;

-- Quando o horário muda de criança, os blocos acompanham
create or replace function public.t_horario_propaga() returns trigger language plpgsql as $$
begin
  if NEW.crianca_id is distinct from OLD.crianca_id then
    update public.blocos_horario set crianca_id = NEW.crianca_id where horario_id = NEW.id;
    update public.atividades set crianca_id = NEW.crianca_id where horario_id = NEW.id;
    update public.alteracoes_dia a set crianca_id = NEW.crianca_id
      from public.blocos_horario b where a.bloco_id = b.id and b.horario_id = NEW.id;
  end if;
  return NEW;
end $$;

-- Membros: ninguém troca de família/utilizador; nunca fica a família sem principal
create or replace function public.t_membros_guard() returns trigger language plpgsql as $$
begin
  if NEW.familia_id is distinct from OLD.familia_id or NEW.user_id is distinct from OLD.user_id then
    raise exception 'Alteração não permitida.' using errcode = '42501';
  end if;
  if OLD.papel = 'principal' and OLD.estado = 'ativo'
     and (NEW.papel <> 'principal' or NEW.estado <> 'ativo') then
    if not exists (select 1 from public.membros
                    where familia_id = OLD.familia_id and id <> OLD.id
                      and papel = 'principal' and estado = 'ativo') then
      raise exception 'A família precisa de pelo menos um principal.' using errcode = '42501';
    end if;
  end if;
  return NEW;
end $$;

-- TPC: o filho só marca feito/por fazer; pais confirmam
create or replace function public.t_tpc_guard() returns trigger language plpgsql as $$
declare p text; ign text[] := array['estado','feito_por','feito_em','atualizado_em'];
begin
  p := public.f_papel(NEW.familia_id);
  if p = 'filho' then
    if (to_jsonb(NEW) - ign) <> (to_jsonb(OLD) - ign) then
      raise exception 'Só podes marcar o TPC como feito.' using errcode = '42501';
    end if;
    if not (NEW.estado = OLD.estado
            or (OLD.estado = 'pendente' and NEW.estado = 'feito')
            or (OLD.estado = 'feito' and NEW.estado = 'pendente')) then
      raise exception 'Estado não permitido.' using errcode = '42501';
    end if;
    if NEW.estado = 'feito' and OLD.estado <> 'feito' then
      NEW.feito_por := auth.uid(); NEW.feito_em := now();
    elsif NEW.estado = 'pendente' and OLD.estado = 'feito' then
      NEW.feito_por := null; NEW.feito_em := null;
    end if;
  elsif NEW.estado = 'confirmado' and OLD.estado <> 'confirmado' then
    NEW.confirmado_por := auth.uid(); NEW.confirmado_em := now();
  elsif NEW.estado = 'feito' and OLD.estado <> 'feito' then
    NEW.feito_por := auth.uid(); NEW.feito_em := now();
  end if;
  return NEW;
end $$;

-- Compras: o filho só põe/tira do cesto; fica registado quem e quando
create or replace function public.t_itens_guard() returns trigger language plpgsql as $$
declare p text; ign text[] := array['no_cesto','no_cesto_por','no_cesto_em','atualizado_em'];
begin
  p := public.f_papel(NEW.familia_id);
  if p = 'filho' then
    if OLD.concluido_em is not null then
      raise exception 'Compra já concluída.' using errcode = '42501';
    end if;
    if (to_jsonb(NEW) - ign) <> (to_jsonb(OLD) - ign) then
      raise exception 'Só podes pôr ou tirar do cesto.' using errcode = '42501';
    end if;
  end if;
  if NEW.no_cesto is distinct from OLD.no_cesto then
    if NEW.no_cesto then NEW.no_cesto_por := auth.uid(); NEW.no_cesto_em := now();
    else NEW.no_cesto_por := null; NEW.no_cesto_em := null; end if;
  end if;
  return NEW;
end $$;

-- Tarefas: o filho só marca as suas
create or replace function public.t_tarefas_guard() returns trigger language plpgsql as $$
declare p text; ign text[] := array['feito','feito_por','feito_em','atualizado_em'];
begin
  p := public.f_papel(NEW.familia_id);
  if p = 'filho' then
    if OLD.atribuida_a is distinct from public.f_membro_id(NEW.familia_id) then
      raise exception 'Só podes marcar as tuas tarefas.' using errcode = '42501';
    end if;
    if (to_jsonb(NEW) - ign) <> (to_jsonb(OLD) - ign) then
      raise exception 'Só podes marcar a tarefa como feita.' using errcode = '42501';
    end if;
  end if;
  if NEW.feito is distinct from OLD.feito then
    if NEW.feito then NEW.feito_por := auth.uid(); NEW.feito_em := now();
    else NEW.feito_por := null; NEW.feito_em := null; end if;
  end if;
  return NEW;
end $$;

-- Pedidos: ao resolver, fica registado quem
create or replace function public.t_pedidos_guard() returns trigger language plpgsql as $$
begin
  if NEW.estado <> OLD.estado and NEW.estado <> 'pendente' then
    NEW.resolvido_por := auth.uid(); NEW.resolvido_em := now();
  end if;
  return NEW;
end $$;

-- ligar triggers
do $$
declare t text;
begin
  foreach t in array array['familias','criancas','membros','disciplinas','horarios','blocos_horario',
    'alteracoes_dia','atividades','tpc','testes','listas_compras','itens_compra','tarefas','eventos','notas']
  loop
    execute format('drop trigger if exists z_tocar on public.%I', t);
    execute format('create trigger z_tocar before update on public.%I for each row execute function public.t_tocar()', t);
  end loop;

  foreach t in array array['criancas','disciplinas','horarios','blocos_horario','alteracoes_dia','atividades',
    'tpc','testes','listas_compras','itens_compra','tarefas','eventos','notas','pedidos_alteracao','membros','codigos_convite']
  loop
    execute format('drop trigger if exists a_familia_imutavel on public.%I', t);
    execute format('create trigger a_familia_imutavel before update on public.%I for each row execute function public.t_familia_imutavel()', t);
  end loop;

  foreach t in array array['criancas','disciplinas','horarios','blocos_horario','alteracoes_dia','atividades',
    'tpc','testes','listas_compras','itens_compra','tarefas','eventos','notas']
  loop
    execute format('drop trigger if exists b_guard_apagado on public.%I', t);
    execute format('create trigger b_guard_apagado before update on public.%I for each row execute function public.t_guard_apagado()', t);
  end loop;

  foreach t in array array['tpc','testes','pedidos_alteracao','itens_compra','tarefas','eventos','notas']
  loop
    execute format('drop trigger if exists a_autor on public.%I', t);
    execute format('create trigger a_autor before insert on public.%I for each row execute function public.t_autor()', t);
  end loop;
end $$;

drop trigger if exists a_crianca_horario on public.blocos_horario;
create trigger a_crianca_horario before insert or update of horario_id on public.blocos_horario
  for each row execute function public.t_crianca_do_horario();
drop trigger if exists a_crianca_horario on public.atividades;
create trigger a_crianca_horario before insert or update of horario_id on public.atividades
  for each row execute function public.t_crianca_do_horario();
drop trigger if exists a_crianca_bloco on public.alteracoes_dia;
create trigger a_crianca_bloco before insert or update of bloco_id on public.alteracoes_dia
  for each row execute function public.t_crianca_do_bloco();
drop trigger if exists c_propaga on public.horarios;
create trigger c_propaga after update of crianca_id on public.horarios
  for each row execute function public.t_horario_propaga();
drop trigger if exists d_guard on public.membros;
create trigger d_guard before update on public.membros for each row execute function public.t_membros_guard();
drop trigger if exists d_guard on public.tpc;
create trigger d_guard before update on public.tpc for each row execute function public.t_tpc_guard();
drop trigger if exists d_guard on public.itens_compra;
create trigger d_guard before update on public.itens_compra for each row execute function public.t_itens_guard();
drop trigger if exists d_guard on public.tarefas;
create trigger d_guard before update on public.tarefas for each row execute function public.t_tarefas_guard();
drop trigger if exists d_guard on public.pedidos_alteracao;
create trigger d_guard before update on public.pedidos_alteracao for each row execute function public.t_pedidos_guard();

-- ---------- 4. RLS ----------

alter table public.familias           enable row level security;
alter table public.criancas           enable row level security;
alter table public.membros            enable row level security;
alter table public.codigos_convite    enable row level security;
alter table public.tentativas_codigo  enable row level security;
alter table public.disciplinas        enable row level security;
alter table public.horarios           enable row level security;
alter table public.blocos_horario     enable row level security;
alter table public.alteracoes_dia     enable row level security;
alter table public.atividades         enable row level security;
alter table public.tpc                enable row level security;
alter table public.testes             enable row level security;
alter table public.pedidos_alteracao  enable row level security;
alter table public.listas_compras     enable row level security;
alter table public.itens_compra       enable row level security;
alter table public.tarefas            enable row level security;
alter table public.eventos            enable row level security;
alter table public.notas              enable row level security;

-- limpar políticas antigas (permite voltar a correr o script)
do $$
declare r record;
begin
  for r in select schemaname, tablename, policyname from pg_policies where schemaname = 'public' loop
    execute format('drop policy %I on %I.%I', r.policyname, r.schemaname, r.tablename);
  end loop;
end $$;

-- familias
create policy familias_ver on public.familias for select to authenticated
  using (public.f_papel(id) is not null or criada_por = auth.uid());
create policy familias_alterar on public.familias for update to authenticated
  using (public.f_principal(id)) with check (public.f_principal(id));

-- membros
create policy membros_ver on public.membros for select to authenticated
  using (user_id = auth.uid() or public.f_pais(familia_id)
         or (estado = 'ativo' and public.f_papel(familia_id) is not null));
create policy membros_alterar on public.membros for update to authenticated
  using (public.f_principal(familia_id)) with check (public.f_principal(familia_id));

-- códigos de convite (só o principal)
create policy codigos_ver on public.codigos_convite for select to authenticated
  using (public.f_principal(familia_id));
create policy codigos_alterar on public.codigos_convite for update to authenticated
  using (public.f_principal(familia_id)) with check (public.f_principal(familia_id));

-- crianças
create policy criancas_ver on public.criancas for select to authenticated
  using (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'filho' and id = public.f_crianca(familia_id)));
create policy criancas_criar on public.criancas for insert to authenticated
  with check (public.f_principal(familia_id));
create policy criancas_alterar on public.criancas for update to authenticated
  using (public.f_principal(familia_id)) with check (public.f_principal(familia_id));

-- disciplinas
create policy disciplinas_ver on public.disciplinas for select to authenticated
  using (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'filho' and crianca_id = public.f_crianca(familia_id)));
create policy disciplinas_criar on public.disciplinas for insert to authenticated
  with check (public.f_pode_horarios(familia_id));
create policy disciplinas_alterar on public.disciplinas for update to authenticated
  using (public.f_pode_horarios(familia_id)) with check (public.f_pode_horarios(familia_id));

-- horários, blocos, alterações de dia
create policy horarios_ver on public.horarios for select to authenticated
  using (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'filho'
             and (crianca_id is null or crianca_id = public.f_crianca(familia_id))));
create policy horarios_criar on public.horarios for insert to authenticated
  with check (public.f_pode_horarios(familia_id));
create policy horarios_alterar on public.horarios for update to authenticated
  using (public.f_pode_horarios(familia_id)) with check (public.f_pode_horarios(familia_id));

create policy blocos_ver on public.blocos_horario for select to authenticated
  using (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'filho'
             and (crianca_id is null or crianca_id = public.f_crianca(familia_id))));
create policy blocos_criar on public.blocos_horario for insert to authenticated
  with check (public.f_pode_horarios(familia_id));
create policy blocos_alterar on public.blocos_horario for update to authenticated
  using (public.f_pode_horarios(familia_id)) with check (public.f_pode_horarios(familia_id));

create policy alteracoes_ver on public.alteracoes_dia for select to authenticated
  using (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'filho'
             and (crianca_id is null or crianca_id = public.f_crianca(familia_id))));
create policy alteracoes_criar on public.alteracoes_dia for insert to authenticated
  with check (public.f_pode_horarios(familia_id));
create policy alteracoes_alterar on public.alteracoes_dia for update to authenticated
  using (public.f_pode_horarios(familia_id)) with check (public.f_pode_horarios(familia_id));

create policy atividades_ver on public.atividades for select to authenticated
  using (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'filho'
             and (crianca_id is null or crianca_id = public.f_crianca(familia_id))));
create policy atividades_criar on public.atividades for insert to authenticated
  with check (public.f_pais(familia_id));
create policy atividades_alterar on public.atividades for update to authenticated
  using (public.f_pais(familia_id)) with check (public.f_pais(familia_id));

-- TPC
create policy tpc_ver on public.tpc for select to authenticated
  using (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'filho' and crianca_id = public.f_crianca(familia_id)));
create policy tpc_criar on public.tpc for insert to authenticated
  with check (public.f_pais(familia_id)
              or (public.f_papel(familia_id) = 'filho'
                  and crianca_id = public.f_crianca(familia_id)
                  and estado = 'por_confirmar'));
create policy tpc_alterar on public.tpc for update to authenticated
  using (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'filho' and crianca_id = public.f_crianca(familia_id)))
  with check (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'filho' and crianca_id = public.f_crianca(familia_id)));

-- testes (filho propõe; só os pais alteram)
create policy testes_ver on public.testes for select to authenticated
  using (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'filho' and crianca_id = public.f_crianca(familia_id)));
create policy testes_criar on public.testes for insert to authenticated
  with check (public.f_pais(familia_id)
              or (public.f_papel(familia_id) = 'filho'
                  and crianca_id = public.f_crianca(familia_id)
                  and estado = 'por_confirmar' and resultado is null));
create policy testes_alterar on public.testes for update to authenticated
  using (public.f_pais(familia_id)) with check (public.f_pais(familia_id));

-- pedidos de alteração
create policy pedidos_ver on public.pedidos_alteracao for select to authenticated
  using (public.f_pais(familia_id) or criado_por = auth.uid());
create policy pedidos_criar on public.pedidos_alteracao for insert to authenticated
  with check (public.f_papel(familia_id) in ('principal','adulto','filho'));
create policy pedidos_alterar on public.pedidos_alteracao for update to authenticated
  using (public.f_principal(familia_id)) with check (public.f_principal(familia_id));

-- listas e itens de compras
create policy listas_ver on public.listas_compras for select to authenticated
  using (public.f_papel(familia_id) is not null);
create policy listas_criar on public.listas_compras for insert to authenticated
  with check (public.f_pais(familia_id));
create policy listas_alterar on public.listas_compras for update to authenticated
  using (public.f_pais(familia_id)) with check (public.f_pais(familia_id));

create policy itens_ver on public.itens_compra for select to authenticated
  using (public.f_papel(familia_id) is not null);
create policy itens_criar on public.itens_compra for insert to authenticated
  with check (public.f_pais(familia_id)
              or (public.f_papel(familia_id) = 'filho'
                  and no_cesto = false and concluido_em is null and apagado_em is null));
create policy itens_alterar on public.itens_compra for update to authenticated
  using (public.f_papel(familia_id) in ('principal','adulto','filho'))
  with check (public.f_papel(familia_id) in ('principal','adulto','filho'));

-- tarefas
create policy tarefas_ver on public.tarefas for select to authenticated
  using (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'filho'
             and (atribuida_a is null or atribuida_a = public.f_membro_id(familia_id))));
create policy tarefas_criar on public.tarefas for insert to authenticated
  with check (public.f_pais(familia_id));
create policy tarefas_alterar on public.tarefas for update to authenticated
  using (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'filho' and atribuida_a = public.f_membro_id(familia_id)))
  with check (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'filho' and atribuida_a = public.f_membro_id(familia_id)));

-- eventos (datas importantes)
create policy eventos_ver on public.eventos for select to authenticated
  using (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'convidado' and crianca_id is null)
         or (public.f_papel(familia_id) = 'filho'
             and (crianca_id is null or crianca_id = public.f_crianca(familia_id))));
create policy eventos_criar on public.eventos for insert to authenticated
  with check (public.f_pais(familia_id));
create policy eventos_alterar on public.eventos for update to authenticated
  using (public.f_pais(familia_id)) with check (public.f_pais(familia_id));

-- notas (interesses, lembranças)
create policy notas_ver on public.notas for select to authenticated
  using (public.f_pais(familia_id)
         or (public.f_papel(familia_id) = 'filho' and visivel_filhos
             and (crianca_id is null or crianca_id = public.f_crianca(familia_id))));
create policy notas_criar on public.notas for insert to authenticated
  with check (public.f_pais(familia_id));
create policy notas_alterar on public.notas for update to authenticated
  using (public.f_pais(familia_id)) with check (public.f_pais(familia_id));

-- tentativas_codigo: sem políticas (só as funções internas lhe tocam)

-- ---------- 5. FUNÇÕES DA APP (RPC) ----------

create or replace function public.criar_familia(p_nome text, p_meu_nome text)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare uid uuid := auth.uid(); fid uuid;
begin
  if uid is null then raise exception 'Sessão inválida.' using errcode = '28000'; end if;
  if coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'Só o principal, com conta, pode criar a família.' using errcode = '42501';
  end if;
  if char_length(trim(coalesce(p_nome,''))) = 0 or char_length(trim(coalesce(p_meu_nome,''))) = 0 then
    raise exception 'Indica o nome da família e o teu nome.' using errcode = '22023';
  end if;
  if (select count(*) from public.familias where criada_por = uid) >= 3 then
    raise exception 'Limite de famílias atingido.' using errcode = '42501';
  end if;
  insert into public.familias(nome, criada_por) values (trim(p_nome), uid) returning id into fid;
  insert into public.membros(familia_id, user_id, nome, papel, estado)
    values (fid, uid, trim(p_meu_nome), 'principal', 'ativo');
  insert into public.listas_compras(familia_id, nome) values (fid, 'Compras');
  return fid;
end $$;

create or replace function public.gerar_codigo(p_familia uuid, p_papel text,
    p_crianca uuid default null, p_validade_horas int default 72, p_usos int default 1)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare alfabeto constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
        cod text; i int; tent int := 0;
begin
  if not public.f_principal(p_familia) then
    raise exception 'Só o principal gera códigos.' using errcode = '42501';
  end if;
  if p_papel not in ('adulto','filho','convidado') then
    raise exception 'Papel inválido.' using errcode = '22023';
  end if;
  if p_crianca is not null and not exists
     (select 1 from public.criancas where id = p_crianca and familia_id = p_familia and apagado_em is null) then
    raise exception 'Criança inválida.' using errcode = '22023';
  end if;
  p_validade_horas := least(greatest(coalesce(p_validade_horas,72),1),720);
  p_usos := least(greatest(coalesce(p_usos,1),1),20);
  loop
    cod := '';
    for i in 1..8 loop
      cod := cod || substr(alfabeto,
        1 + (get_byte(decode(substr(replace(gen_random_uuid()::text,'-',''),1,2),'hex'),0) % 31), 1);
    end loop;
    begin
      insert into public.codigos_convite(familia_id, codigo, papel, crianca_id, usos_max, expira_em)
        values (p_familia, cod, p_papel, p_crianca, p_usos, now() + make_interval(hours => p_validade_horas));
      exit;
    exception when unique_violation then
      tent := tent + 1;
      if tent > 5 then raise exception 'Tenta outra vez.'; end if;
    end;
  end loop;
  return substr(cod,1,4) || '-' || substr(cod,5,4);
end $$;

create or replace function public.entrar_com_codigo(p_codigo text, p_nome text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare uid uuid := auth.uid(); cod text; c public.codigos_convite%rowtype;
        falhas int; m public.membros%rowtype; nome text := trim(coalesce(p_nome,''));
begin
  if uid is null then
    return jsonb_build_object('ok', false, 'erro', 'sessao_invalida');
  end if;
  select count(*) into falhas from public.tentativas_codigo
   where user_id = uid and not sucesso and em > now() - interval '15 minutes';
  if falhas >= 8 then
    return jsonb_build_object('ok', false, 'erro', 'demasiadas_tentativas');
  end if;
  cod := upper(regexp_replace(coalesce(p_codigo,''), '[^A-Za-z0-9]', '', 'g'));
  if char_length(nome) = 0 or char_length(nome) > 60 then
    return jsonb_build_object('ok', false, 'erro', 'nome_invalido');
  end if;
  select * into c from public.codigos_convite
   where codigo = cod and ativo and expira_em > now() and usos < usos_max for update;
  if not found then
    insert into public.tentativas_codigo(user_id, sucesso) values (uid, false);
    return jsonb_build_object('ok', false, 'erro', 'codigo_invalido');
  end if;
  select * into m from public.membros where familia_id = c.familia_id and user_id = uid;
  if found then
    insert into public.tentativas_codigo(user_id, sucesso) values (uid, true);
    if m.estado = 'removido' then
      return jsonb_build_object('ok', false, 'erro', 'acesso_removido');
    end if;
    return jsonb_build_object('ok', true, 'familia_id', m.familia_id, 'membro_id', m.id, 'estado', m.estado);
  end if;
  insert into public.membros(familia_id, user_id, nome, papel, crianca_id, estado)
    values (c.familia_id, uid, nome, c.papel, c.crianca_id, 'pendente') returning * into m;
  update public.codigos_convite set usos = usos + 1 where id = c.id;
  insert into public.tentativas_codigo(user_id, sucesso) values (uid, true);
  return jsonb_build_object('ok', true, 'familia_id', m.familia_id, 'membro_id', m.id, 'estado', m.estado);
end $$;

-- "Compras concluídas": o que está no cesto vai para o histórico
create or replace function public.concluir_compras(p_lista uuid)
returns int language plpgsql security definer set search_path = public, pg_temp as $$
declare fam uuid; n int;
begin
  select familia_id into fam from public.listas_compras where id = p_lista;
  if fam is null or not public.f_pais(fam) then
    raise exception 'Sem permissão.' using errcode = '42501';
  end if;
  update public.itens_compra set concluido_em = now()
   where lista_id = p_lista and no_cesto and concluido_em is null and apagado_em is null;
  get diagnostics n = row_count;
  return n;
end $$;

-- Esvaziar a lixeira (itens apagados há mais de 30 dias) — só o principal
create or replace function public.limpar_lixeira(p_familia uuid)
returns int language plpgsql security definer set search_path = public, pg_temp as $$
declare total int := 0; n int; t text;
begin
  if not public.f_principal(p_familia) then
    raise exception 'Só o principal.' using errcode = '42501';
  end if;
  foreach t in array array['alteracoes_dia','atividades','blocos_horario','itens_compra','tpc','testes',
                           'tarefas','eventos','notas','listas_compras','horarios','disciplinas','criancas']
  loop
    execute format('delete from public.%I where familia_id = $1 and apagado_em < now() - interval ''30 days''', t)
      using p_familia;
    get diagnostics n = row_count;
    total := total + n;
  end loop;
  return total;
exception when foreign_key_violation then
  raise exception 'Há itens ligados a elementos na lixeira; restaura-os ou apaga primeiro os dependentes.';
end $$;


-- cada pessoa pode mudar o seu próprio nome e ícone (nada mais)
create or replace function public.meu_perfil(p_familia uuid, p_nome text, p_icone text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Sessão inválida.' using errcode = '42501'; end if;
  if p_nome is null or char_length(btrim(p_nome)) not between 1 and 60 then
    raise exception 'Nome inválido.' using errcode = '22023'; end if;
  if p_icone is not null and char_length(p_icone) > 16 then
    raise exception 'Ícone inválido.' using errcode = '22023'; end if;
  update public.membros set nome = btrim(p_nome), icone = nullif(btrim(coalesce(p_icone,'')), '')
   where familia_id = p_familia and user_id = auth.uid() and estado = 'ativo';
  if not found then raise exception 'Não pertences a esta família.' using errcode = '42501'; end if;
end $$;

-- ---------- 6. PERMISSÕES DE ACESSO À API ----------

alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on functions from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;

revoke all on all tables in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
revoke all on all functions in schema public from public, anon, authenticated;

grant usage on schema public to authenticated;

-- nunca DELETE: apagar = lixeira
grant select, update on public.familias, public.membros, public.codigos_convite to authenticated;
grant select, insert, update on
  public.criancas, public.disciplinas, public.horarios, public.blocos_horario, public.alteracoes_dia,
  public.atividades, public.tpc, public.testes, public.pedidos_alteracao, public.listas_compras,
  public.itens_compra, public.tarefas, public.eventos, public.notas
  to authenticated;

grant execute on function
  public.f_papel(uuid), public.f_crianca(uuid), public.f_membro_id(uuid), public.f_principal(uuid),
  public.f_pais(uuid), public.f_pode_horarios(uuid),
  public.criar_familia(text, text), public.gerar_codigo(uuid, text, uuid, int, int),
  public.entrar_com_codigo(text, text), public.concluir_compras(uuid), public.limpar_lixeira(uuid), public.meu_perfil(uuid, text, text)
  to authenticated;

-- ---------- 7. TEMPO REAL (lista de compras e TPC atualizam ao vivo) ----------
do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['itens_compra','tarefas','tpc','testes','blocos_horario','alteracoes_dia',
                             'pedidos_alteracao','membros','eventos']
    loop
      begin
        execute format('alter publication supabase_realtime add table public.%I', t);
      exception when duplicate_object then null;
      end;
    end loop;
  end if;
end $$;
