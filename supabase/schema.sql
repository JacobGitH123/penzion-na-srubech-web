-- =====================================================================
--  Penzion Na Srubech – jídelní a nápojový lístek + otevírací doba
--  Spusť celý soubor jednou v Supabase: SQL Editor → New query → Run.
--  Na konci vlož e-maily lidí, kteří smějí lístek upravovat (sekce 4).
-- =====================================================================

-- ============ 1. Tabulky ============

create table if not exists public.admins (
  email text primary key
);

create table if not exists public.menu_categories (
  id          uuid primary key default gen_random_uuid(),
  section     text not null check (section in ('food', 'drink')),
  name        text not null,
  note        text not null default '',          -- např. „32 cm“ nebo „0,04 l“
  sort        integer not null default 0,
  visible     boolean not null default true,
  updated_at  timestamptz not null default now()
);

create table if not exists public.menu_items (
  id           uuid primary key default gen_random_uuid(),
  category_id  uuid not null references public.menu_categories(id) on delete cascade,
  code         text not null default '',          -- číslo jídla v lístku
  amount       text not null default '',          -- gramáž / objem, např. „150 g“, „0,5 l“
  name         text not null,
  description  text not null default '',          -- složení / doplnění
  allergens    smallint[] not null default '{}',  -- čísla alergenů 1–14
  price        integer not null default 0 check (price >= 0),  -- Kč
  sort         integer not null default 0,
  visible      boolean not null default true,
  updated_at   timestamptz not null default now()
);
create index if not exists menu_items_category_idx on public.menu_items (category_id, sort);

create table if not exists public.opening_hours (
  day    smallint primary key check (day between 1 and 7),
  label  text not null,
  hours  text not null default ''                 -- prázdné = zavřeno
);

-- automatické updated_at
create or replace function public.touch_updated_at() returns trigger
language plpgsql as $$ begin new.updated_at = now(); return new; end $$;

drop trigger if exists menu_categories_touch on public.menu_categories;
create trigger menu_categories_touch before update on public.menu_categories
  for each row execute function public.touch_updated_at();
drop trigger if exists menu_items_touch on public.menu_items;
create trigger menu_items_touch before update on public.menu_items
  for each row execute function public.touch_updated_at();

-- ============ 2. Kdo je admin ============

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.admins
    where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;

-- ============ 3. Oprávnění (RLS) ============
-- Návštěvníci webu lístek jen čtou (a jen viditelné položky).
-- Upravovat může jen přihlášený uživatel, jehož e-mail je v tabulce admins.

alter table public.admins          enable row level security;
alter table public.menu_categories enable row level security;
alter table public.menu_items      enable row level security;
alter table public.opening_hours   enable row level security;

grant select on public.menu_categories, public.menu_items, public.opening_hours to anon, authenticated;
grant insert, update, delete on public.menu_categories, public.menu_items to authenticated;
grant update on public.opening_hours to authenticated;
grant select on public.admins to authenticated;

drop policy if exists "admins: vidí sám sebe" on public.admins;
create policy "admins: vidí sám sebe" on public.admins
  for select to authenticated using (lower(email) = lower(auth.jwt() ->> 'email'));

drop policy if exists "kategorie: čtení" on public.menu_categories;
create policy "kategorie: čtení" on public.menu_categories
  for select using (visible or public.is_admin());
drop policy if exists "kategorie: úpravy" on public.menu_categories;
create policy "kategorie: úpravy" on public.menu_categories
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists "položky: čtení" on public.menu_items;
create policy "položky: čtení" on public.menu_items
  for select using (visible or public.is_admin());
drop policy if exists "položky: úpravy" on public.menu_items;
create policy "položky: úpravy" on public.menu_items
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists "otevírací doba: čtení" on public.opening_hours;
create policy "otevírací doba: čtení" on public.opening_hours
  for select using (true);
drop policy if exists "otevírací doba: úpravy" on public.opening_hours;
create policy "otevírací doba: úpravy" on public.opening_hours
  for update to authenticated using (public.is_admin()) with check (public.is_admin());

-- ============ 4. Admini – SEM DOPLŇ E-MAILY ============
-- Stejné e-maily pak založ v Authentication → Users → Add user (s heslem).

insert into public.admins (email) values
  ('martin.matejka@volny.cz')
on conflict do nothing;

-- ============ 5. Výchozí data (současný lístek) ============

-- vloží se jen jednou, když je lístek ještě prázdný
do $seed$ begin
if not exists (select 1 from public.menu_categories) then

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('food', 'Polévky', '0,25 l', 0) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('1', '', 'Polévka dle denní nabídky', '', '{}'::smallint[], 50, 0),
  ('2', '', 'Česneková polévka', 'se sýrem, šunkou a topinkou', '{1,7,9}'::smallint[], 50, 10)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('food', 'Předkrmy', '', 10) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('3', '150 g', 'Mozzarella s rajčaty', 'olivový olej', '{7}'::smallint[], 96, 0),
  ('4', '150 g', 'Pečená řepa s balkánským sýrem', 'olivový olej', '{}'::smallint[], 108, 10),
  ('5', '2 ks', 'Bruschetta', 's česnekem, rajčaty a olivami', '{}'::smallint[], 108, 20),
  ('6', '1 ks', 'Topinka s masovou směsí a sýrem', '', '{1,7}'::smallint[], 86, 30)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('food', 'Pizza', '32 cm', 20) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('7', '', 'Margherita', 'polpa, sýr, rajče, bazalka', '{1,7}'::smallint[], 140, 0),
  ('8', '', 'Šunková', 'polpa, sýr, šunka', '{1,7}'::smallint[], 150, 10),
  ('9', '', 'Žampionová', 'polpa, sýr, žampiony', '{1,7}'::smallint[], 150, 20),
  ('10', '', 'Olivová', 'polpa, sýr, olivy', '{}'::smallint[], 150, 30),
  ('11', '', 'Hawai', 'polpa, sýr, šunka, ananas', '{1,7}'::smallint[], 155, 40),
  ('12', '', 'Salámová', 'polpa, sýr, šunka, salám', '{1,7}'::smallint[], 155, 50),
  ('13', '', 'Špenátová', 'polpa, sýr, špenát, česnek, vejce', '{1,7}'::smallint[], 155, 60),
  ('14', '', 'Slaninová', 'polpa, sýr, slanina, cibule, kukuřice, oregáno', '{1,7}'::smallint[], 155, 70),
  ('15', '', 'Pizza s hranolkami', 'polpa, sýr, hranolky', '{}'::smallint[], 155, 80),
  ('16', '', 'Hermelínová', 'smetana, sýr, hermelín, brusinky, mozzarella', '{}'::smallint[], 160, 90),
  ('17', '', 'Carbonara', 'smetana, sýr, slanina, vejce, grana padano', '{}'::smallint[], 160, 100),
  ('18', '', 'Mexická', 'polpa, sýr, pikant salám, fazole, kukuřice, cibule', '{1,7}'::smallint[], 160, 110),
  ('19', '', 'Bramborová', 'smetana, sýr, brambor, slanina, česnek', '{}'::smallint[], 160, 120),
  ('20', '', 'Pikant', 'polpa, sýr, pikant salám, slanina, cibule, beraní rohy, česnek', '{}'::smallint[], 160, 130),
  ('21', '', 'Capricciosa', 'polpa, sýr, šunka, olivy, žampiony', '{}'::smallint[], 160, 140),
  ('22', '', 'Vegetariana', 'polpa, sýr, kukuřice, rajče, žampiony, paprika', '{}'::smallint[], 160, 150),
  ('23', '', 'Diavola', 'polpa, sýr, pikant salám, žampiony, chilli, beraní rohy', '{}'::smallint[], 160, 160),
  ('24', '', 'Tuňáková', 'polpa, sýr, tuňák, cibule', '{1,4,7}'::smallint[], 165, 170),
  ('25', '', 'Quattro formaggi', 'polpa, sýrový mix, olivy', '{1,7}'::smallint[], 165, 180),
  ('26', '', 'Quattro stagioni', 'polpa, sýr, žampiony, šunka, salám, špenát', '{1,7}'::smallint[], 165, 190),
  ('27', '', 'Kuřecí', 'smetana, sýr, kuřecí kousky, kukuřice, pórek', '{}'::smallint[], 170, 200),
  ('28', '', 'Pizza chléb', 'česnek, olivový olej', '{1,7}'::smallint[], 70, 210)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('food', 'Přísady navíc', '', 30) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('29', '', 'Cibule, česnek, olivy, kukuřice, rajče, pórek, paprika', '', '{}'::smallint[], 14, 0),
  ('30', '', 'Vejce, ananas, beraní rohy, artyčoky, špenát, žampiony, fazole', '', '{}'::smallint[], 16, 10),
  ('31', '', 'Salám, pikant salám, šunka, slanina', '', '{}'::smallint[], 20, 20),
  ('32', '', 'Kuřecí maso, tuňák, sýr, grana padano, niva', '', '{}'::smallint[], 26, 30),
  ('33', '', 'Krabice na pizzu, box na jídlo a polévku', '', '{}'::smallint[], 15, 40)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('food', 'Těstoviny a gnocchi', '250 g', 40) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('34', '', 'Špagety aglio e olio', 'olivový olej, česnek, petržel, chilli papričky', '{}'::smallint[], 147, 0),
  ('35', '', 'Špagety carbonara', 'žloutek, slanina, česnek, grana padano', '{1,3,7}'::smallint[], 147, 10),
  ('36', '', 'Tagliatelle se sušenými rajčaty', 'slanina, česnek, dýňová semínka, grana padano', '{}'::smallint[], 147, 20),
  ('37', '', 'Tagliatelle se žampionovou omáčkou', 'kuřecí maso, grana padano', '{}'::smallint[], 152, 30),
  ('38', '', 'Gnocchi se špenátem', 'kuřecí maso, česnek, smetana, grana padano', '{}'::smallint[], 152, 40),
  ('39', '', 'Gnocchi se 4 druhy sýra', '', '{}'::smallint[], 152, 50)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('food', 'Jídlo na objednávku', '', 50) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('40', '150 g', 'Smažený vepřový řízek', 'obloha', '{1,3,7}'::smallint[], 132, 0),
  ('41', '200 g', 'Vepřová krkovice', 'restované fazolky se slaninou', '{}'::smallint[], 189, 10),
  ('42', '200 g', 'Medailonky z vepřové panenky', 'se žampionovou omáčkou', '{}'::smallint[], 189, 20),
  ('43', '150 g', 'Smažený kuřecí řízek', 'obloha', '{1,3,7}'::smallint[], 132, 30),
  ('44', '150 g', 'Kuřecí plátek s restovanými žampiony a pórkem', '', '{}'::smallint[], 146, 40),
  ('45', '150 g', 'Přírodní kuřecí plátek', 'obloha', '{7}'::smallint[], 132, 50),
  ('46', '150 g', 'Smažený sýr', 'tatarská omáčka, obloha', '{1,3,7}'::smallint[], 112, 60)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('food', 'Teplé omáčky', '', 60) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('47', '', 'Žampionová, pepřová', '', '{7}'::smallint[], 35, 0)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('food', 'Dětské menu', '', 70) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('48', '80 g', 'Kuřecí plátek zapečený se šunkou a sýrem', 'obloha', '{}'::smallint[], 83, 0),
  ('49', '150 g', 'Gnocchi s mákem a máslem', '', '{}'::smallint[], 76, 10)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('food', 'Saláty', '', 80) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('50', '150 g', 'Rajčatový salát s cibulí', 've sladkokyselém nálevu', '{7}'::smallint[], 73, 0),
  ('51', '150 g', 'Okurkový salát', 've sladkokyselém nálevu', '{7}'::smallint[], 73, 10),
  ('52', '200 g', 'Šopský salát', '', '{7}'::smallint[], 98, 20),
  ('53', '400 g', 'Zeleninový salát s kuřecím masem', '', '{7}'::smallint[], 150, 30),
  ('54', '400 g', 'Zeleninový salát s tuňákem', '', '{3,4,7}'::smallint[], 150, 40),
  ('55', '1 ks', 'Grilovaný camembert se zeleninou', 'pečivo', '{1,3,7}'::smallint[], 98, 50)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('food', 'Něco k pivu a vínku', '', 90) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('56', '1 ks', 'Utopenec s cibulí', 'pečivo', '{1}'::smallint[], 76, 0),
  ('57', '150 g', 'Miska zelených a černých oliv', '', '{}'::smallint[], 48, 10)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('food', 'Dezerty a zmrzlina', '', 100) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('58', '2 ks', 'Lívance s marmeládou a cukrem', '', '{}'::smallint[], 55, 0),
  ('59', '2 ks', 'Lívance se skořicí a cukrem', '', '{}'::smallint[], 55, 10),
  ('60', '2 ks', 'Lívance se zmrzlinou', 'ovoce a šlehačka', '{}'::smallint[], 86, 20),
  ('61', '1 ks', 'Kopeček zmrzliny dle výběru', '', '{}'::smallint[], 16, 30),
  ('62', '', 'Zmrzlinový pohár', '3 kopečky dle nabídky, ovoce, čokoláda, šlehačka', '{}'::smallint[], 78, 40),
  ('63', '', 'Horké lesní ovoce', 's vanilkovou zmrzlinou a šlehačkou', '{}'::smallint[], 78, 50)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('food', 'Přílohy', '', 110) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('64', '200 g', 'Hranolky', '', '{1,3,7}'::smallint[], 45, 0),
  ('65', '200 g', 'Krokety', '', '{1,3,7}'::smallint[], 49, 10),
  ('66', '200 g', 'Opečené brambory', '', '{}'::smallint[], 49, 20),
  ('67', '250 g', 'Šťouchané brambory s cibulkou', '', '{}'::smallint[], 49, 30),
  ('68', '250 g', 'Gnocchi', '', '{}'::smallint[], 49, 40),
  ('69', '200 g', 'Fazolky se slaninou', '', '{}'::smallint[], 55, 50),
  ('70', '1 ks', 'Volské oko', '', '{}'::smallint[], 20, 60),
  ('71', '5 ks', 'Beraní rohy', '', '{}'::smallint[], 25, 70),
  ('72', '1 ks', 'Topinka s česnekem', '', '{}'::smallint[], 18, 80),
  ('73', '1 ks', 'Chléb', '', '{}'::smallint[], 13, 90),
  ('74', '50 g', 'Tatarská omáčka / kečup / hořčice', '', '{3,7,10}'::smallint[], 15, 100)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('drink', 'Nealkoholické nápoje', '', 0) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('', '0,1 l', 'Cola, Fanta, Tonic', 'rozlévané', '{}'::smallint[], 10, 0),
  ('', '0,33 l', 'Minerální voda jemně perlivá', '', '{}'::smallint[], 30, 10),
  ('', '0,33 l', 'Minerální voda neperlivá', '', '{}'::smallint[], 30, 20),
  ('', '0,1 l', 'Džus jahoda', '', '{}'::smallint[], 10, 30),
  ('', '0,1 l', 'Džus jablko, pomeranč', '', '{}'::smallint[], 10, 40),
  ('', '0,5 l', 'Voda s citronem', '', '{}'::smallint[], 25, 50),
  ('', '0,25 l', 'Red Bull', 'plech', '{}'::smallint[], 55, 60)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('drink', 'Pivo', '', 10) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('', '0,3 l', 'Pilsner Urquell', '', '{}'::smallint[], 34, 0),
  ('', '0,5 l', 'Pilsner Urquell', '', '{}'::smallint[], 55, 10),
  ('', '0,5 l', 'Kozel černé', 'sklo', '{}'::smallint[], 43, 20),
  ('', '0,5 l', 'Birell nealko', 'plech', '{}'::smallint[], 43, 30),
  ('', '0,5 l', 'Birell ovocný', 'plech', '{}'::smallint[], 43, 40),
  ('', '0,33 l', 'Frisco dle nabídky', '', '{}'::smallint[], 50, 50)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('drink', 'Teplé nápoje', '', 20) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('', '', 'Turecká káva', '', '{}'::smallint[], 30, 0),
  ('', '', 'Espresso', '', '{}'::smallint[], 50, 10),
  ('', '', 'Instantní káva', '', '{}'::smallint[], 30, 20),
  ('', '', 'Vídeňská káva', '', '{}'::smallint[], 40, 30),
  ('', '', 'Cappuccino', '', '{}'::smallint[], 55, 40),
  ('', '', 'Caffè latte', '', '{}'::smallint[], 55, 50),
  ('', '', 'Horká čokoláda', '', '{}'::smallint[], 50, 60),
  ('', '', 'Čaj dle nabídky', '', '{}'::smallint[], 30, 70),
  ('', '', 'Horké jablko', '', '{}'::smallint[], 50, 80),
  ('', '', 'Horká griotka', '0,04 l griotky', '{}'::smallint[], 50, 90),
  ('', '', 'Grog', '0,04 l rumu', '{}'::smallint[], 50, 100),
  ('', '', 'Svařené víno', '', '{}'::smallint[], 50, 110),
  ('', '', 'Smetana do kávy', '', '{}'::smallint[], 5, 120),
  ('', '', 'Med', '', '{}'::smallint[], 5, 130)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('drink', 'Aperitivy', '0,1 l', 30) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('', '', 'Cinzano Dry, Bianco', '', '{}'::smallint[], 45, 0),
  ('', '', 'Campari Bitter', '', '{}'::smallint[], 50, 10)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('drink', 'Alkoholické nápoje', '0,04 l', 40) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('', '', 'Jack Daniel''s', '', '{}'::smallint[], 60, 0),
  ('', '', 'Jack Daniel''s Honey', '', '{}'::smallint[], 60, 10),
  ('', '', 'Tullamore Dew', '', '{}'::smallint[], 55, 20),
  ('', '', 'Jim Beam', '', '{}'::smallint[], 50, 30),
  ('', '', 'Jameson', '', '{}'::smallint[], 55, 40),
  ('', '', 'Finlandia vodka', '', '{}'::smallint[], 50, 50),
  ('', '', 'Russian Standard', '', '{}'::smallint[], 60, 60),
  ('', '', 'Amundsen', '', '{}'::smallint[], 40, 70),
  ('', '', 'Becherovka, Lemond', '', '{}'::smallint[], 45, 80),
  ('', '', 'Fernet Stock, Citrus', '', '{}'::smallint[], 45, 90),
  ('', '', 'Jägermeister', '', '{}'::smallint[], 55, 100),
  ('', '', 'Gin Beefeater Dry', '', '{}'::smallint[], 55, 110),
  ('', '', 'Rum Bucanero Elixír', '', '{}'::smallint[], 55, 120),
  ('', '', 'Rum Diplomático Reserva', '', '{}'::smallint[], 120, 130),
  ('', '', 'Rum Legendario', '', '{}'::smallint[], 75, 140),
  ('', '', 'Rum Republica Ex.', '', '{}'::smallint[], 50, 150),
  ('', '', 'Rum Republica White', '', '{}'::smallint[], 50, 160),
  ('', '', 'Rum Republica Espresso', '', '{}'::smallint[], 50, 170),
  ('', '', 'Božkov Tuzemák, Kávový, Mandlový', '', '{}'::smallint[], 40, 180),
  ('', '', 'Peprmint likér Božkov', '', '{}'::smallint[], 40, 190),
  ('', '', 'Griotte Božkov', '', '{}'::smallint[], 40, 200),
  ('', '', 'Vaječný likér Božkov', '', '{}'::smallint[], 40, 210),
  ('', '', 'Slivovice, Hruškovice', '', '{}'::smallint[], 55, 220),
  ('', '', 'Jelzin Power Gold', '', '{}'::smallint[], 32, 230),
  ('', '', 'Jelzin jablko, višeň', '', '{}'::smallint[], 32, 240),
  ('', '', 'Malibu', '', '{}'::smallint[], 40, 250),
  ('', '', 'Baileys', '', '{}'::smallint[], 55, 260)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('drink', 'Víno a sekty', '', 50) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('', '0,2 l', 'Bílé víno', 'rozlévané', '{}'::smallint[], 50, 0),
  ('', '0,2 l', 'Červené víno', 'rozlévané', '{}'::smallint[], 50, 10),
  ('', '0,75 l', 'Bílé víno dle nabídky', '', '{}'::smallint[], 240, 20),
  ('', '0,75 l', 'Červené víno dle nabídky', '', '{}'::smallint[], 240, 30),
  ('', '0,75 l', 'Bohemia Sekt Brut, Demi Sec', '', '{}'::smallint[], 250, 40),
  ('', '0,75 l', 'Avanti Rosé', '', '{}'::smallint[], 119, 50),
  ('', '0,75 l', 'Dětský sekt', '', '{}'::smallint[], 120, 60)
) as v(code, amount, name, description, allergens, price, sort);

with c as (
  insert into public.menu_categories (section, name, note, sort)
  values ('drink', 'Pochutiny', '', 60) returning id
)
insert into public.menu_items (category_id, code, amount, name, description, allergens, price, sort)
select c.id, v.* from c, (values
  ('', '', 'Žvýkačky', '', '{}'::smallint[], 25, 0),
  ('', '', 'Horalka', '', '{}'::smallint[], 25, 10),
  ('', '', 'Tyčinky', '', '{}'::smallint[], 30, 20),
  ('', '', 'Chips', '', '{}'::smallint[], 40, 30),
  ('', '', 'Oříšky', '', '{}'::smallint[], 40, 40)
) as v(code, amount, name, description, allergens, price, sort);

end if;
end $seed$;

insert into public.opening_hours (day, label, hours) values
  (1, 'Pondělí', ''),
  (2, 'Úterý', ''),
  (3, 'Středa', ''),
  (4, 'Čtvrtek', ''),
  (5, 'Pátek', '17:00 – 22:00'),
  (6, 'Sobota', '11:30 – 22:00'),
  (7, 'Neděle', '11:30 – 20:00')
on conflict (day) do nothing;
