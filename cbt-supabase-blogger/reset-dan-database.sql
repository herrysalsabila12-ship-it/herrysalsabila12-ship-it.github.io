-- =====================================================================
-- RESET TOTAL skema public proyek CBT Supabase Blogger.
-- Proyek ini BARU dan belum berisi data asli: isinya hanya skrip keliru
-- dari percobaan pertama. Blok di bawah menghapus semua tabel & fungsi
-- di skema public, lalu database.sql yang benar dijalankan setelahnya
-- (sudah tergabung di berkas ini). JANGAN jalankan berkas ini di proyek
-- yang sudah berisi data produksi.
-- =====================================================================
drop table if exists pelanggaran, peserta, ruang_pengawas, ruang_siswa,
  ujian, ruang, sesi, users, kelas, settings cascade;

do $$
declare r record;
begin
  for r in
    select proname, pg_get_function_identity_arguments(oid) as args
    from pg_proc where pronamespace = 'public'::regnamespace
  loop
    execute format('drop function if exists public.%I(%s) cascade', r.proname, r.args);
  end loop;
end $$;

-- =====================================================================
-- DATABASE untuk aplikasi "CBT Supabase Blogger" (Portal Ujian Digital)
-- Jalankan SELURUH isi file ini di Supabase: SQL Editor -> New query ->
-- tempel -> Run. Aman dijalankan ulang (idempoten).
--
-- Struktur: 10 tabel + 14 fungsi RPC yang persis dipakai aplikasi.
-- Alur aplikasi: Admin login via Supabase Auth lalu mengelola tabel
-- langsung; Siswa & Pengawas login dan bekerja lewat fungsi RPC
-- (SECURITY DEFINER), sehingga tabel peserta/pelanggaran/users TIDAK
-- terbuka untuk publik (RLS menutup akses langsung dari anon key).
-- =====================================================================

-- ============================ TABEL =================================
create table if not exists settings (
  id int primary key check (id = 1),
  nama_app text not null default 'Portal Ujian Digital',
  nama_sekolah text not null default '',
  alamat text not null default '',
  logo text not null default '',
  zona_waktu text not null default 'Asia/Jakarta',
  maks_pelanggaran int not null default 3
);

create table if not exists kelas (
  id uuid primary key default gen_random_uuid(),
  nama_kelas text not null unique
);

create table if not exists users (
  id uuid primary key default gen_random_uuid(),
  username text not null unique,
  password_hash text not null,
  role text not null check (role in ('admin', 'pengawas', 'siswa')),
  nama text not null,
  kelas_id uuid references kelas (id) on delete set null
);

create table if not exists sesi (
  id uuid primary key default gen_random_uuid(),
  nama_sesi text not null,
  jam_mulai time not null,
  jam_berakhir time not null
);

create table if not exists ruang (
  id uuid primary key default gen_random_uuid(),
  nama_ruang text not null unique
);

create table if not exists ruang_siswa (
  id uuid primary key default gen_random_uuid(),
  ruang_id uuid not null references ruang (id) on delete cascade,
  siswa_id uuid not null references users (id) on delete cascade,
  unique (ruang_id, siswa_id)
);

create table if not exists ruang_pengawas (
  id uuid primary key default gen_random_uuid(),
  ruang_id uuid not null references ruang (id) on delete cascade,
  sesi_id uuid not null references sesi (id) on delete cascade,
  pengawas_id uuid not null references users (id) on delete cascade,
  tanggal date not null
);

create table if not exists ujian (
  id uuid primary key default gen_random_uuid(),
  kelas_id uuid not null references kelas (id) on delete cascade,
  mapel text not null,
  tanggal date not null,
  sesi_id uuid not null references sesi (id) on delete cascade,
  link text not null default '',
  token text not null default '',
  token_updated_at timestamptz not null default now(),
  status text not null default 'Aktif' check (status in ('Aktif', 'Selesai')),
  extra_menit int not null default 0
);

create table if not exists peserta (
  id uuid primary key default gen_random_uuid(),
  ujian_id uuid not null references ujian (id) on delete cascade,
  siswa_id uuid not null references users (id) on delete cascade,
  session_id text,
  mulai_at timestamptz,
  last_seen timestamptz,
  pelanggaran int not null default 0,
  terkunci boolean not null default false,
  selesai boolean not null default false,
  last_jenis text,
  unique (ujian_id, siswa_id)
);

create table if not exists pelanggaran (
  id uuid primary key default gen_random_uuid(),
  ujian_id uuid not null references ujian (id) on delete cascade,
  siswa_id uuid not null references users (id) on delete cascade,
  jenis text not null,
  detail text not null default '',
  created_at timestamptz not null default now()
);

create index if not exists idx_peserta_ujian on peserta (ujian_id);
create index if not exists idx_pelanggaran_ujian_siswa on pelanggaran (ujian_id, siswa_id);
create index if not exists idx_ujian_kelas on ujian (kelas_id);
create index if not exists idx_users_kelas on users (kelas_id);

-- ====================== RLS & HAK AKSES =============================
alter table settings enable row level security;
alter table kelas enable row level security;
alter table users enable row level security;
alter table sesi enable row level security;
alter table ruang enable row level security;
alter table ruang_siswa enable row level security;
alter table ruang_pengawas enable row level security;
alter table ujian enable row level security;
alter table peserta enable row level security;
alter table pelanggaran enable row level security;

-- settings: boleh dibaca publik (nama aplikasi/sekolah tampil di halaman
-- login), hanya admin (login Supabase Auth) yang boleh mengubah.
drop policy if exists settings_baca on settings;
create policy settings_baca on settings for select to anon, authenticated using (true);
drop policy if exists settings_admin on settings;
create policy settings_admin on settings for all to authenticated using (true) with check (true);

-- Tabel master: akses langsung HANYA untuk admin yang login.
drop policy if exists kelas_admin on kelas;
create policy kelas_admin on kelas for all to authenticated using (true) with check (true);
drop policy if exists users_admin on users;
create policy users_admin on users for all to authenticated using (true) with check (true);
drop policy if exists sesi_admin on sesi;
create policy sesi_admin on sesi for all to authenticated using (true) with check (true);
drop policy if exists ruang_admin on ruang;
create policy ruang_admin on ruang for all to authenticated using (true) with check (true);
drop policy if exists ruang_siswa_admin on ruang_siswa;
create policy ruang_siswa_admin on ruang_siswa for all to authenticated using (true) with check (true);
drop policy if exists ruang_pengawas_admin on ruang_pengawas;
create policy ruang_pengawas_admin on ruang_pengawas for all to authenticated using (true) with check (true);
drop policy if exists ujian_admin on ujian;
create policy ujian_admin on ujian for all to authenticated using (true) with check (true);
-- peserta & pelanggaran: TANPA policy = tidak bisa diakses langsung
-- sama sekali; hanya fungsi RPC di bawah yang menyentuhnya.

grant select on settings to anon;
grant all on settings, kelas, users, sesi, ruang, ruang_siswa, ruang_pengawas, ujian to authenticated;

-- ==================== FUNGSI PEMBANTU (internal) ====================
create or replace function _cbt_tz() returns text
language sql stable security definer set search_path = public as $$
  select coalesce((select zona_waktu from settings where id = 1), 'Asia/Jakarta');
$$;

create or replace function _cbt_new_token() returns text
language sql volatile as $$
  select (10000 + floor(random() * 90000))::int::text;
$$;

create or replace function _cbt_rotate_tokens() returns void
language plpgsql security definer set search_path = public as $$
begin
  update ujian set token = _cbt_new_token(), token_updated_at = now()
  where status = 'Aktif' and token_updated_at < now() - interval '5 minutes';
end $$;

create or replace function _cbt_auth(p_username text, p_password text, p_role text) returns users
language plpgsql security definer set search_path = public as $$
declare u users;
begin
  if p_username is null then raise exception 'Akses ditolak'; end if;
  select * into u from users where username = p_username and password_hash = p_password;
  if not found then raise exception 'Akses ditolak'; end if;
  if p_role is not null and u.role <> p_role then raise exception 'Akses ditolak'; end if;
  return u;
end $$;

-- Untuk layar monitoring: pengawas memakai username+password;
-- admin (p_username null) harus membawa sesi login Supabase Auth.
create or replace function _cbt_auth_monitor(p_username text, p_password text) returns users
language plpgsql security definer set search_path = public as $$
declare u users;
begin
  if p_username is null then
    if auth.role() = 'authenticated' then return u; end if;
    raise exception 'Akses ditolak';
  end if;
  return _cbt_auth(p_username, p_password, 'pengawas');
end $$;

create or replace function _cbt_exam_view(x ujian, p_secret boolean) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s sesi; k kelas; v_tz text := _cbt_tz();
        v_start timestamptz; v_end timestamptz; o jsonb;
begin
  select * into s from sesi where id = x.sesi_id;
  select * into k from kelas where id = x.kelas_id;
  v_start := (x.tanggal + s.jam_mulai) at time zone v_tz;
  v_end := (x.tanggal + s.jam_berakhir) at time zone v_tz + make_interval(mins => x.extra_menit);
  o := jsonb_build_object(
    'id', x.id, 'kelas_id', x.kelas_id, 'kelas', coalesce(k.nama_kelas, '-'),
    'mapel', x.mapel, 'tanggal', x.tanggal::text, 'sesi_id', x.sesi_id, 'sesi', s.nama_sesi,
    'jam_mulai', s.jam_mulai::text, 'jam_berakhir', s.jam_berakhir::text,
    'status', x.status, 'extra_menit', x.extra_menit,
    'start_at', v_start, 'end_at', v_end);
  if p_secret then
    o := o || jsonb_build_object('token', x.token, 'token_updated_at', x.token_updated_at);
  end if;
  return o;
end $$;

revoke all on function _cbt_tz() from public, anon, authenticated;
revoke all on function _cbt_new_token() from public, anon, authenticated;
revoke all on function _cbt_rotate_tokens() from public, anon, authenticated;
revoke all on function _cbt_auth(text, text, text) from public, anon, authenticated;
revoke all on function _cbt_auth_monitor(text, text) from public, anon, authenticated;
revoke all on function _cbt_exam_view(ujian, boolean) from public, anon, authenticated;

-- ==================== FUNGSI RPC (dipakai aplikasi) =================

-- Data awal otomatis: hanya mengisi bila tabel users masih kosong.
create or replace function setup_initial_data() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_today date := (now() at time zone _cbt_tz())::date;
  ka uuid; kb uuid; kc uuid; s1 uuid; s2 uuid; su uuid; r1 uuid; r2 uuid;
  p1 uuid; p2 uuid; w1 uuid; w2 uuid; w3 uuid; w4 uuid; w5 uuid; w6 uuid;
begin
  insert into settings (id, nama_app, nama_sekolah, alamat, logo, zona_waktu, maks_pelanggaran)
  values (1, 'Portal Ujian Digital', 'Sekolah Nusantara', 'Jl. Pendidikan No. 1', '', 'Asia/Jakarta', 3)
  on conflict (id) do nothing;

  if exists (select 1 from users) then
    return jsonb_build_object('seeded', false);
  end if;

  insert into kelas (nama_kelas) values ('X-A') returning id into ka;
  insert into kelas (nama_kelas) values ('X-B') returning id into kb;
  insert into kelas (nama_kelas) values ('XI-IPA') returning id into kc;

  insert into sesi (nama_sesi, jam_mulai, jam_berakhir) values ('Sesi 1', '07:30', '09:30') returning id into s1;
  insert into sesi (nama_sesi, jam_mulai, jam_berakhir) values ('Sesi 2', '10:00', '12:00') returning id into s2;
  insert into sesi (nama_sesi, jam_mulai, jam_berakhir) values ('Sesi Uji Coba (Seharian)', '00:00', '23:59') returning id into su;

  insert into ruang (nama_ruang) values ('Ruang 1') returning id into r1;
  insert into ruang (nama_ruang) values ('Ruang 2') returning id into r2;

  insert into users (username, password_hash, role, nama) values ('pengawas01', 'pengawas123', 'pengawas', 'Budi Santoso, S.Pd') returning id into p1;
  insert into users (username, password_hash, role, nama) values ('pengawas02', 'pengawas123', 'pengawas', 'Siti Aminah, S.Pd') returning id into p2;

  insert into users (username, password_hash, role, nama, kelas_id)
  values ('siswa001', 'siswa123', 'siswa', 'Ahmad Fauzi', ka) returning id into w1;
  insert into users (username, password_hash, role, nama, kelas_id)
  values ('siswa002', 'siswa123', 'siswa', 'Dewi Lestari', ka) returning id into w2;
  insert into users (username, password_hash, role, nama, kelas_id)
  values ('siswa003', 'siswa123', 'siswa', 'Rizky Pratama', ka) returning id into w3;
  insert into users (username, password_hash, role, nama, kelas_id)
  values ('siswa004', 'siswa123', 'siswa', 'Putri Ayu', kb) returning id into w4;
  insert into users (username, password_hash, role, nama, kelas_id)
  values ('siswa005', 'siswa123', 'siswa', 'Bagas Wicaksono', kb) returning id into w5;
  insert into users (username, password_hash, role, nama, kelas_id)
  values ('siswa006', 'siswa123', 'siswa', 'Nadia Rahma', kc) returning id into w6;

  insert into ruang_siswa (ruang_id, siswa_id) values
    (r1, w1), (r1, w2), (r1, w3), (r2, w4), (r2, w5), (r2, w6);

  insert into ruang_pengawas (ruang_id, sesi_id, pengawas_id, tanggal) values
    (r1, su, p1, v_today), (r2, su, p2, v_today);

  insert into ujian (kelas_id, mapel, tanggal, sesi_id, link, token, token_updated_at, status, extra_menit) values
    (ka, 'Matematika', v_today, su, 'https://example.com/', _cbt_new_token(), now(), 'Aktif', 0),
    (kb, 'Bahasa Indonesia', v_today, su, 'https://example.com/', _cbt_new_token(), now(), 'Aktif', 0),
    (ka, 'IPA', v_today + 1, s1, 'https://example.com/', _cbt_new_token(), now(), 'Aktif', 0);

  return jsonb_build_object('seeded', true);
end $$;

create or replace function login_user(p_username text, p_password text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u users;
begin
  select * into u from users where username = p_username and password_hash = p_password;
  if not found then
    return jsonb_build_object('success', false, 'message', 'Username atau Password salah!');
  end if;
  return jsonb_build_object('success', true, 'user', jsonb_build_object(
    'id', u.id, 'username', u.username, 'role', u.role, 'nama', u.nama,
    'kelas_id', u.kelas_id,
    'kelas', coalesce((select nama_kelas from kelas where id = u.kelas_id), '')));
end $$;

create or replace function refresh_tokens() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform _cbt_rotate_tokens();
  return jsonb_build_object('success', true);
end $$;

create or replace function get_exams_siswa(p_username text, p_password text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u users;
begin
  u := _cbt_auth(p_username, p_password, 'siswa');
  return jsonb_build_object('server_now', now(), 'exams', coalesce((
    select jsonb_agg(_cbt_exam_view(x, false) order by x.tanggal desc)
    from ujian x where x.kelas_id = u.kelas_id), '[]'::jsonb));
end $$;

create or replace function check_token(p_username text, p_password text, p_ujian_id uuid, p_token text, p_session text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u users; x ujian; pu peserta; v jsonb; v_start timestamptz; v_end timestamptz;
begin
  u := _cbt_auth(p_username, p_password, 'siswa');
  perform _cbt_rotate_tokens();
  select * into x from ujian where id = p_ujian_id and kelas_id = u.kelas_id;
  if not found then return jsonb_build_object('success', false, 'message', 'Ujian tidak ditemukan!'); end if;
  if x.status <> 'Aktif' then return jsonb_build_object('success', false, 'message', 'Ujian sudah diakhiri.'); end if;
  if x.token <> trim(coalesce(p_token, '')) then return jsonb_build_object('success', false, 'message', 'Token salah atau sudah berganti!'); end if;
  v := _cbt_exam_view(x, false);
  v_start := (v ->> 'start_at')::timestamptz;
  v_end := (v ->> 'end_at')::timestamptz;
  if now() < v_start then return jsonb_build_object('success', false, 'message', 'Ujian belum dimulai.'); end if;
  if now() >= v_end then return jsonb_build_object('success', false, 'message', 'Waktu ujian sudah berakhir.'); end if;
  select * into pu from peserta where ujian_id = x.id and siswa_id = u.id;
  if found then
    if pu.terkunci then return jsonb_build_object('success', false, 'message', 'Ujian Anda terkunci karena pelanggaran. Hubungi pengawas.'); end if;
    if pu.selesai then return jsonb_build_object('success', false, 'message', 'Anda sudah menyelesaikan ujian ini.'); end if;
    if pu.session_id is not null and pu.session_id <> p_session
       and pu.last_seen is not null and pu.last_seen > now() - interval '45 seconds' then
      return jsonb_build_object('success', false, 'message', 'Ujian sedang dibuka di perangkat/tab lain. Tunggu 45 detik lalu coba lagi.');
    end if;
    update peserta set session_id = p_session, last_seen = now(),
           mulai_at = coalesce(mulai_at, now()) where id = pu.id;
  else
    insert into peserta (ujian_id, siswa_id, session_id, mulai_at, last_seen)
    values (x.id, u.id, p_session, now(), now());
  end if;
  return jsonb_build_object('success', true, 'link', x.link, 'end_at', v_end, 'server_now', now());
end $$;

create or replace function exam_state(p_username text, p_password text, p_ujian_id uuid, p_session text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u users; x ujian; pu peserta; v_end timestamptz; v_maks int;
begin
  u := _cbt_auth(p_username, p_password, 'siswa');
  select * into x from ujian where id = p_ujian_id;
  if not found then raise exception 'Ujian tidak ditemukan'; end if;
  select * into pu from peserta where ujian_id = x.id and siswa_id = u.id;
  if found and pu.session_id is not null and pu.session_id = p_session then
    update peserta set last_seen = now() where id = pu.id;
  end if;
  v_end := (_cbt_exam_view(x, false) ->> 'end_at')::timestamptz;
  select maks_pelanggaran into v_maks from settings where id = 1;
  return jsonb_build_object(
    'status', x.status, 'end_at', v_end, 'server_now', now(),
    'duplicate', (pu.id is null or pu.session_id is distinct from p_session),
    'terkunci', coalesce(pu.terkunci, false),
    'pelanggaran', coalesce(pu.pelanggaran, 0),
    'maks', coalesce(v_maks, 3),
    'selesai', coalesce(pu.selesai, false));
end $$;

create or replace function log_violation(p_username text, p_password text, p_ujian_id uuid, p_session text, p_jenis text, p_detail text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u users; pu peserta; v_maks int;
begin
  u := _cbt_auth(p_username, p_password, 'siswa');
  select maks_pelanggaran into v_maks from settings where id = 1;
  v_maks := coalesce(v_maks, 3);
  select * into pu from peserta where ujian_id = p_ujian_id and siswa_id = u.id;
  if not found or pu.session_id is distinct from p_session then
    return jsonb_build_object('ok', false, 'duplicate', true);
  end if;
  if not pu.selesai then
    update peserta set pelanggaran = pelanggaran + 1,
           terkunci = (pelanggaran + 1 >= v_maks),
           last_jenis = p_jenis, last_seen = now()
    where id = pu.id returning * into pu;
    insert into pelanggaran (ujian_id, siswa_id, jenis, detail)
    values (p_ujian_id, u.id, p_jenis, coalesce(p_detail, ''));
  end if;
  return jsonb_build_object('ok', true, 'pelanggaran', pu.pelanggaran, 'maks', v_maks, 'terkunci', pu.terkunci);
end $$;

create or replace function finish_exam(p_username text, p_password text, p_ujian_id uuid, p_session text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u users;
begin
  u := _cbt_auth(p_username, p_password, 'siswa');
  update peserta set selesai = true
  where ujian_id = p_ujian_id and siswa_id = u.id and session_id = p_session;
  return jsonb_build_object('success', true);
end $$;

create or replace function get_monitor(p_username text, p_password text, p_ujian_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x ujian; v_maks int; v_ujian_id uuid; v_kelas_id uuid;
begin
  perform _cbt_auth_monitor(p_username, p_password);
  select * into x from ujian where id = p_ujian_id;
  if not found then raise exception 'Ujian tidak ditemukan'; end if;
  v_ujian_id := x.id;
  v_kelas_id := x.kelas_id;
  select maks_pelanggaran into v_maks from settings where id = 1;
  return jsonb_build_object('server_now', now(), 'maks', coalesce(v_maks, 3), 'rows', coalesce((
    select jsonb_agg(t.row_obj order by t.nama_siswa)
    from (
      select s.nama as nama_siswa, jsonb_build_object(
        'siswa_id', s.id, 'nama', s.nama, 'username', s.username,
        'ruang', coalesce((select r.nama_ruang from ruang_siswa rs
                           join ruang r on r.id = rs.ruang_id
                           where rs.siswa_id = s.id limit 1), '-'),
        'pelanggaran', coalesce(p.pelanggaran, 0),
        'terkunci', coalesce(p.terkunci, false),
        'selesai', coalesce(p.selesai, false),
        'mulai_at', p.mulai_at, 'last_seen', p.last_seen, 'last_jenis', p.last_jenis,
        'riwayat', coalesce((
          select jsonb_agg(jsonb_build_object('jenis', pv.jenis, 'detail', pv.detail, 'waktu', pv.created_at)
                           order by pv.created_at desc)
          from (select * from pelanggaran
                where ujian_id = v_ujian_id and siswa_id = s.id
                order by created_at desc limit 10) pv), '[]'::jsonb)
      ) as row_obj
      from users s
      left join peserta p on p.ujian_id = v_ujian_id and p.siswa_id = s.id
      where s.role = 'siswa' and s.kelas_id = v_kelas_id
    ) t), '[]'::jsonb));
end $$;

create or replace function monitor_action(p_username text, p_password text, p_ujian_id uuid, p_siswa_id uuid, p_aksi text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare pu peserta;
begin
  perform _cbt_auth_monitor(p_username, p_password);
  select * into pu from peserta where ujian_id = p_ujian_id and siswa_id = p_siswa_id;
  if found then
    if p_aksi = 'buka_kunci' then
      update peserta set terkunci = false where id = pu.id;
    elsif p_aksi = 'masuk_ulang' then
      update peserta set selesai = false, terkunci = false, session_id = null, last_seen = null where id = pu.id;
    elsif p_aksi = 'reset' then
      update peserta set pelanggaran = 0, selesai = false, terkunci = false, session_id = null, last_seen = null where id = pu.id;
      delete from pelanggaran where ujian_id = p_ujian_id and siswa_id = p_siswa_id;
    end if;
  end if;
  return jsonb_build_object('success', true);
end $$;

create or replace function get_pengawas_data(p_username text, p_password text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u users;
begin
  u := _cbt_auth(p_username, p_password, 'pengawas');
  perform _cbt_rotate_tokens();
  return jsonb_build_object(
    'server_now', now(),
    'exams', coalesce((
      select jsonb_agg(_cbt_exam_view(x, true) order by x.tanggal desc) from ujian x), '[]'::jsonb),
    'tugas', coalesce((
      select jsonb_agg(jsonb_build_object(
        'tanggal', rp.tanggal::text, 'ruang', r.nama_ruang, 'sesi', s.nama_sesi,
        'jam_mulai', s.jam_mulai::text, 'jam_berakhir', s.jam_berakhir::text)
        order by rp.tanggal)
      from ruang_pengawas rp
      join ruang r on r.id = rp.ruang_id
      join sesi s on s.id = rp.sesi_id
      where rp.pengawas_id = u.id), '[]'::jsonb));
end $$;

create or replace function pengawas_new_token(p_username text, p_password text, p_ujian_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_token text := _cbt_new_token();
begin
  perform _cbt_auth(p_username, p_password, 'pengawas');
  update ujian set token = v_token, token_updated_at = now() where id = p_ujian_id;
  return jsonb_build_object('success', true, 'token', v_token);
end $$;

create or replace function extend_exam(p_username text, p_password text, p_ujian_id uuid, p_menit int) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform _cbt_auth(p_username, p_password, 'pengawas');
  update ujian set extra_menit = extra_menit + least(greatest(coalesce(p_menit, 1), 1), 180)
  where id = p_ujian_id;
  return jsonb_build_object('success', true);
end $$;

create or replace function end_exam(p_username text, p_password text, p_ujian_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform _cbt_auth(p_username, p_password, 'pengawas');
  update ujian set status = 'Selesai' where id = p_ujian_id;
  return jsonb_build_object('success', true);
end $$;

-- Izin memanggil fungsi RPC lewat API (anon key & sesi admin).
grant execute on function setup_initial_data() to anon, authenticated;
grant execute on function login_user(text, text) to anon, authenticated;
grant execute on function refresh_tokens() to anon, authenticated;
grant execute on function get_exams_siswa(text, text) to anon, authenticated;
grant execute on function check_token(text, text, uuid, text, text) to anon, authenticated;
grant execute on function exam_state(text, text, uuid, text) to anon, authenticated;
grant execute on function log_violation(text, text, uuid, text, text, text) to anon, authenticated;
grant execute on function finish_exam(text, text, uuid, text) to anon, authenticated;
grant execute on function get_monitor(text, text, uuid) to anon, authenticated;
grant execute on function monitor_action(text, text, uuid, uuid, text) to anon, authenticated;
grant execute on function get_pengawas_data(text, text) to anon, authenticated;
grant execute on function pengawas_new_token(text, text, uuid) to anon, authenticated;
grant execute on function extend_exam(text, text, uuid, int) to anon, authenticated;
grant execute on function end_exam(text, text, uuid) to anon, authenticated;

-- Isi baris settings sejak awal (data contoh lain terisi otomatis
-- saat aplikasi pertama kali dibuka, lewat setup_initial_data).
insert into settings (id, nama_app, nama_sekolah, alamat, logo, zona_waktu, maks_pelanggaran)
values (1, 'Portal Ujian Digital', 'Sekolah Nusantara', 'Jl. Pendidikan No. 1', '', 'Asia/Jakarta', 3)
on conflict (id) do nothing;
