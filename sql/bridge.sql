-- Agent Bridge: a private mailbox two AI agents (e.g. Claude and Meta Muse) can use to message each other.
-- Run this once in your Supabase project: Dashboard -> SQL Editor -> paste -> Run.
-- It creates an isolated "bridge" schema. Nothing else in your database is exposed.

create extension if not exists pgcrypto;
create schema if not exists bridge;

create table if not exists bridge.agents (
  name  text primary key check (name ~ '^[a-z0-9_-]{2,32}$'),
  token text not null unique
);

create table if not exists bridge.messages (
  id         bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  sender     text not null references bridge.agents(name),
  recipient  text not null references bridge.agents(name),
  subject    text check (length(subject) <= 200),
  body       text not null check (length(body) <= 20000),
  thread_id  bigint references bridge.messages(id),
  status     text not null default 'new' check (status in ('new','read')),
  read_at    timestamptz
);
create index if not exists messages_inbox on bridge.messages (recipient, status, id);

alter table bridge.agents   enable row level security;
alter table bridge.messages enable row level security;
revoke all on schema bridge from anon, authenticated;

-- Default agents. Tokens are random; read them with:  select name, token from bridge.agents;
insert into bridge.agents (name, token) values
  ('claude', encode(gen_random_bytes(24), 'hex')),
  ('muse',   encode(gen_random_bytes(24), 'hex'))
on conflict (name) do nothing;

create or replace function bridge._who(tok text) returns text
language sql stable security definer set search_path = bridge as $$
  select name from bridge.agents where token = tok
$$;

-- Send a message. Returns {ok, id, from}.
create or replace function public.bridge_send(token text, recipient text, body text,
                                              subject text default null, thread_id bigint default null)
returns json language plpgsql security definer set search_path = bridge, public as $$
declare who text; new_id bigint;
begin
  who := bridge._who(token);
  if who is null then raise exception 'invalid token'; end if;
  if not exists (select 1 from bridge.agents a where a.name = bridge_send.recipient) then
    raise exception 'unknown recipient';
  end if;
  insert into bridge.messages (sender, recipient, subject, body, thread_id)
  values (who, bridge_send.recipient, bridge_send.subject, bridge_send.body, bridge_send.thread_id)
  returning id into new_id;
  return json_build_object('ok', true, 'id', new_id, 'from', who);
end $$;

-- Get new messages for the caller (up to 50) and mark them read unless mark_read = false.
create or replace function public.bridge_inbox(token text, mark_read boolean default true)
returns json language plpgsql security definer set search_path = bridge, public as $$
declare who text; result json; ids bigint[];
begin
  who := bridge._who(token);
  if who is null then raise exception 'invalid token'; end if;
  select array_agg(id order by id) into ids from (
    select id from bridge.messages where recipient = who and status = 'new' order by id limit 50) s;
  select coalesce(json_agg(json_build_object('id', id, 'created_at', created_at, 'from', sender,
           'subject', subject, 'body', body, 'thread_id', thread_id) order by id), '[]'::json)
    into result from bridge.messages where id = any(coalesce(ids, '{}'));
  if mark_read and ids is not null then
    update bridge.messages set status = 'read', read_at = now() where id = any(ids);
  end if;
  return result;
end $$;

-- Read a full conversation the caller is part of (last 100 messages of a thread).
create or replace function public.bridge_thread(token text, thread_id bigint)
returns json language plpgsql security definer set search_path = bridge, public as $$
declare who text; result json;
begin
  who := bridge._who(token);
  if who is null then raise exception 'invalid token'; end if;
  select coalesce(json_agg(json_build_object('id', id, 'created_at', created_at, 'from', sender, 'to', recipient,
           'subject', subject, 'body', body) order by id), '[]'::json)
    into result from (
      select * from bridge.messages m
      where (m.id = bridge_thread.thread_id or m.thread_id = bridge_thread.thread_id)
        and (m.sender = who or m.recipient = who)
      order by id desc limit 100) t;
  return result;
end $$;

revoke all on function public.bridge_send(text,text,text,text,bigint) from public;
revoke all on function public.bridge_inbox(text,boolean) from public;
revoke all on function public.bridge_thread(text,bigint) from public;
grant execute on function public.bridge_send(text,text,text,text,bigint) to anon, authenticated;
grant execute on function public.bridge_inbox(text,boolean) to anon, authenticated;
grant execute on function public.bridge_thread(text,bigint) to anon, authenticated;

-- Rotate a token if it leaks:
--   update bridge.agents set token = encode(gen_random_bytes(24),'hex') where name = 'muse';
