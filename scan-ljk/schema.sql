-- =====================================================================
--  SCAN LJK UJIAN — Skema Database Supabase (PostgreSQL) + RLS
--  Jalankan SELURUH isi file ini sekali di: Supabase > SQL Editor > New query > Run
--  Aman dijalankan ulang (idempotent) untuk bagian tabel/fungsi/policy.
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------
-- 1. TABEL
-- ---------------------------------------------------------------------

-- Admin aplikasi (terhubung ke Supabase Auth)
create table if not exists public.admin_users (
  id          uuid primary key references auth.users(id) on delete cascade,
  nama        text,
  created_at  timestamptz not null default now()
);

-- Pengaturan sekolah (hanya 1 baris, id = 1)
create table if not exists public.school_settings (
  id              int primary key default 1 check (id = 1),
  nama_sekolah    text not null default 'Nama Sekolah',
  npsn            text,
  alamat          text,
  kota            text,
  tahun_ajaran    text,
  semester        text default 'Ganjil',
  kepala_sekolah  text,
  nip_kepala      text,
  kkm_default     int  not null default 75,
  logo            text,               -- data URL gambar (kecil, <= 200px)
  updated_at      timestamptz not null default now()
);

-- Guru (login lewat tabel, BUKAN Supabase Auth). Kolom password otomatis di-hash.
create table if not exists public.guru (
  id          uuid primary key default gen_random_uuid(),
  nip         text,
  nama        text not null,
  username    text not null unique,
  password    text not null,
  aktif       boolean not null default true,
  created_at  timestamptz not null default now()
);

-- Kelas (dipilih pada data siswa dan jadwal)
create table if not exists public.kelas (
  id          uuid primary key default gen_random_uuid(),
  nama        text not null unique,
  keterangan  text,
  created_at  timestamptz not null default now()
);

create table if not exists public.siswa (
  id             uuid primary key default gen_random_uuid(),
  nis            text not null unique,
  nisn           text,
  nama           text not null,
  kelas_id       uuid not null references public.kelas(id) on delete restrict,
  jenis_kelamin  text check (jenis_kelamin in ('L','P')),
  aktif          boolean not null default true,
  created_at     timestamptz not null default now()
);

create table if not exists public.jadwal (
  id            uuid primary key default gen_random_uuid(),
  nama_ujian    text not null,
  jenis         text not null default 'UH',
  guru_id       uuid references public.guru(id) on delete set null,
  kelas_id      uuid not null references public.kelas(id) on delete restrict,
  kkm           int  not null default 75,
  tanggal       date,
  jam_mulai     time,
  jam_selesai   time,
  jumlah_soal   int not null default 40 check (jumlah_soal between 1 and 50),
  jumlah_opsi   int not null default 5  check (jumlah_opsi in (4,5)),
  skor_benar    numeric not null default 1,
  skor_salah    numeric not null default 0,
  skor_kosong   numeric not null default 0,
  status        text not null default 'aktif' check (status in ('aktif','selesai')),
  created_at    timestamptz not null default now()
);

-- Kunci jawaban per paket soal (A/B/C/D)
create table if not exists public.kunci_jawaban (
  id          uuid primary key default gen_random_uuid(),
  jadwal_id   uuid not null references public.jadwal(id) on delete cascade,
  paket       text not null default 'A',
  jawaban     jsonb not null default '[]'::jsonb,   -- ["A","C","",...]
  unique (jadwal_id, paket)
);

-- LJK untuk setiap siswa pada satu ujian (paket + kode QR unik)
create table if not exists public.ljk_siswa (
  id          uuid primary key default gen_random_uuid(),
  jadwal_id   uuid not null references public.jadwal(id) on delete cascade,
  siswa_id    uuid not null references public.siswa(id)  on delete cascade,
  paket       text not null default 'A',
  nomor_ljk   int,
  kode_qr     text not null unique,
  unique (jadwal_id, siswa_id)
);
create index if not exists idx_ljk_jadwal on public.ljk_siswa(jadwal_id);

-- Hasil scan (1 hasil per LJK)
create table if not exists public.hasil_scan (
  id          uuid primary key default gen_random_uuid(),
  ljk_id      uuid not null unique references public.ljk_siswa(id) on delete cascade,
  jadwal_id   uuid not null references public.jadwal(id) on delete cascade,
  siswa_id    uuid not null references public.siswa(id)  on delete cascade,
  jawaban     jsonb not null default '[]'::jsonb,   -- huruf, "" = kosong, "*" = ganda
  benar       int not null default 0,
  salah       int not null default 0,
  kosong      int not null default 0,
  nilai       numeric(5,2) not null default 0,
  scanned_by  text,
  scanned_at  timestamptz not null default now()
);
create index if not exists idx_hasil_jadwal on public.hasil_scan(jadwal_id);

-- ---------------------------------------------------------------------
-- 1b. MIGRASI dari versi lama (aman dijalankan pada database baru maupun lama)
--     - kolom teks siswa.kelas / jadwal.kelas  -> tabel kelas + kelas_id
--     - tabel mapel & jadwal.mapel_id          -> dihapus (KKM mapel dipindah ke jadwal.kkm)
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from information_schema.columns
             where table_schema='public' and table_name='siswa' and column_name='kelas') then
    insert into public.kelas (nama)
      select distinct trim(kelas) from public.siswa where coalesce(trim(kelas),'') <> ''
      on conflict (nama) do nothing;
    alter table public.siswa add column if not exists kelas_id uuid references public.kelas(id) on delete restrict;
    update public.siswa s set kelas_id = k.id from public.kelas k where k.nama = trim(s.kelas);
    alter table public.siswa drop column kelas;
  end if;

  if exists (select 1 from information_schema.columns
             where table_schema='public' and table_name='jadwal' and column_name='kelas') then
    insert into public.kelas (nama)
      select distinct trim(kelas) from public.jadwal where coalesce(trim(kelas),'') <> ''
      on conflict (nama) do nothing;
    alter table public.jadwal add column if not exists kelas_id uuid references public.kelas(id) on delete restrict;
    update public.jadwal j set kelas_id = k.id from public.kelas k where k.nama = trim(j.kelas);
    alter table public.jadwal drop column kelas;
  end if;

  alter table public.jadwal add column if not exists kkm int not null default 75;

  if exists (select 1 from information_schema.columns
             where table_schema='public' and table_name='jadwal' and column_name='mapel_id') then
    if to_regclass('public.mapel') is not null then
      execute 'update public.jadwal j set kkm = m.kkm from public.mapel m where m.id = j.mapel_id';
    end if;
    alter table public.jadwal drop column mapel_id;
  end if;

  drop table if exists public.mapel cascade;
end $$;

create index if not exists idx_siswa_kelas_id on public.siswa(kelas_id);
create index if not exists idx_jadwal_kelas_id on public.jadwal(kelas_id);
create index if not exists idx_jadwal_guru on public.jadwal(guru_id);

-- ---------------------------------------------------------------------
-- 2. FUNGSI, TRIGGER & VIEW
-- ---------------------------------------------------------------------

-- Hash otomatis password guru (bcrypt) sebelum disimpan
create or replace function public.hash_guru_password()
returns trigger language plpgsql
set search_path = public, extensions
as $$
begin
  if new.password is not null and new.password !~ '^\$2[aby]\$' then
    new.password := crypt(new.password, gen_salt('bf'));
  end if;
  return new;
end $$;

drop trigger if exists trg_hash_guru on public.guru;
create trigger trg_hash_guru
  before insert or update of password on public.guru
  for each row execute function public.hash_guru_password();

-- Apakah pengguna saat ini admin aplikasi?
create or replace function public.is_admin()
returns boolean language sql stable security definer
set search_path = public
as $$ select exists (select 1 from public.admin_users where id = auth.uid()) $$;

-- Login guru: mencocokkan username & password di tabel (password tidak pernah dikirim balik)
create or replace function public.login_guru(p_username text, p_password text)
returns table (id uuid, nip text, nama text, username text)
language sql security definer
set search_path = public, extensions
as $$
  select g.id, g.nip, g.nama, g.username
  from public.guru g
  where g.username = p_username and g.aktif
    and g.password = crypt(p_password, g.password)
  limit 1;
$$;

-- Admin pertama yang berhasil login otomatis terdaftar sebagai admin aplikasi
create or replace function public.claim_first_admin()
returns boolean language plpgsql security definer
set search_path = public
as $$
begin
  if auth.uid() is null then return false; end if;
  if exists (select 1 from public.admin_users where id = auth.uid()) then return true; end if;
  if not exists (select 1 from public.admin_users) then
    insert into public.admin_users (id, nama) values (auth.uid(), 'Administrator');
    return true;
  end if;
  return false;
end $$;

-- autoSetupDatabase(): jika kosong, isi pengaturan sekolah & 1 akun guru awal
create or replace function public.bootstrap_defaults()
returns jsonb language plpgsql security definer
set search_path = public, extensions
as $$
declare s boolean := false; g boolean := false;
begin
  if not exists (select 1 from public.school_settings) then
    insert into public.school_settings (id) values (1); s := true;
  end if;
  if not exists (select 1 from public.guru) then
    insert into public.guru (nip, nama, username, password) values ('0000', 'Guru Contoh', 'guru', 'guru123'); g := true;
  end if;
  return jsonb_build_object('settings_dibuat', s, 'guru_dibuat', g);
end $$;

-- Daftar guru tanpa kolom password (dibaca aplikasi untuk menampilkan nama guru)
create or replace view public.guru_public as
  select id, nip, nama, username, aktif, created_at from public.guru;

grant execute on function public.login_guru(text, text)  to anon, authenticated;
grant execute on function public.bootstrap_defaults()    to anon, authenticated;
grant execute on function public.claim_first_admin()     to authenticated;
grant execute on function public.is_admin()              to anon, authenticated;
grant select on public.guru_public to anon, authenticated;

-- Data awal
insert into public.school_settings (id) values (1) on conflict (id) do nothing;

-- ---------------------------------------------------------------------
-- 3. ROW LEVEL SECURITY (arsitektur login hybrid)
--    - Admin   : Supabase Auth  -> role "authenticated" + is_admin()  = akses penuh
--    - Guru    : login via tabel -> role "anon" (kunci anon), akses terbatas di bawah
-- ---------------------------------------------------------------------
alter table public.admin_users     enable row level security;
alter table public.school_settings enable row level security;
alter table public.guru            enable row level security;
alter table public.siswa           enable row level security;
alter table public.kelas           enable row level security;
alter table public.jadwal          enable row level security;
alter table public.kunci_jawaban   enable row level security;
alter table public.ljk_siswa       enable row level security;
alter table public.hasil_scan      enable row level security;

-- Bersihkan policy lama (agar file bisa dijalankan ulang)
do $$
declare r record;
begin
  for r in select schemaname, tablename, policyname from pg_policies
           where schemaname = 'public'
             and tablename in ('admin_users','school_settings','guru','kelas','siswa','jadwal','kunci_jawaban','ljk_siswa','hasil_scan')
  loop
    execute format('drop policy if exists %I on %I.%I', r.policyname, r.schemaname, r.tablename);
  end loop;
end $$;

-- admin_users: pengguna hanya melihat barisnya sendiri (penulisan lewat claim_first_admin())
create policy admin_users_self on public.admin_users for select to authenticated using (id = auth.uid());

-- guru: HANYA admin (tabel berisi hash password). Guru membaca nama lewat view guru_public / RPC login_guru.
create policy guru_admin_all on public.guru for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Data master: semua boleh baca, hanya admin yang boleh ubah
create policy settings_read  on public.school_settings for select to anon, authenticated using (true);
create policy settings_admin on public.school_settings for all    to authenticated using (public.is_admin()) with check (public.is_admin());

create policy siswa_read  on public.siswa for select to anon, authenticated using (true);
create policy siswa_admin on public.siswa for all    to authenticated using (public.is_admin()) with check (public.is_admin());

create policy kelas_read  on public.kelas for select to anon, authenticated using (true);
create policy kelas_admin on public.kelas for all    to authenticated using (public.is_admin()) with check (public.is_admin());

-- Data ujian: guru (anon) boleh baca & tulis; admin (authenticated) penuh
create policy jadwal_guru  on public.jadwal for all to anon using (true) with check (true);
create policy jadwal_admin on public.jadwal for all to authenticated using (public.is_admin()) with check (public.is_admin());

create policy kunci_guru  on public.kunci_jawaban for all to anon using (true) with check (true);
create policy kunci_admin on public.kunci_jawaban for all to authenticated using (public.is_admin()) with check (public.is_admin());

create policy ljk_guru  on public.ljk_siswa for all to anon using (true) with check (true);
create policy ljk_admin on public.ljk_siswa for all to authenticated using (public.is_admin()) with check (public.is_admin());

create policy hasil_guru  on public.hasil_scan for all to anon using (true) with check (true);
create policy hasil_admin on public.hasil_scan for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- ---------------------------------------------------------------------
-- CATATAN KEAMANAN
--  * Karena guru login lewat tabel (bukan Supabase Auth), guru memakai peran "anon".
--    Pembatasan "guru hanya melihat ujiannya sendiri" dijalankan di aplikasi, bukan di
--    database: siapa pun yang memegang ANON KEY dapat membaca/mengubah tabel jadwal,
--    kunci_jawaban, ljk_siswa, hasil_scan lewat API. Gunakan hanya di jaringan/sekolah
--    yang tepercaya, dan jangan bagikan URL halaman ke publik.
--  * Data siswa (NIS, nama, kelas) dapat dibaca oleh pemegang ANON KEY.
--  * Password guru tidak pernah terbaca dari browser (di-hash bcrypt, dicek lewat RPC).
--  * Nonaktifkan "Allow new users to sign up" di Authentication > Providers > Email,
--    agar tidak ada orang lain yang bisa mendaftar lalu mengklaim peran admin.
-- ---------------------------------------------------------------------
