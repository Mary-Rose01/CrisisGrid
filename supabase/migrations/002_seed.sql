-- 002_seed.sql: demo data. Run after 001_base.sql. Priority columns are computed by the trigger.

insert into agencies(name, kind) values
  ('NDRRMC','government'),
  ('Cebu City DRRMO','lgu'),
  ('Cebu City Fire Station','fire'),
  ('Vicente Sotto Memorial Medical Center','hospital'),
  ('Philippine Red Cross Cebu','relief')
on conflict (name) do nothing;

-- 12 units
insert into units(agency_id, name, capability, status, lat, lng)
select a.id, v.name, v.cap::incident_type[], 'available', v.lat, v.lng
from (values
  ('Cebu City Fire Station','Fire Truck 1','{fire}',10.3157,123.8854),
  ('Cebu City Fire Station','Fire Truck 2','{fire}',10.3236,123.9223),
  ('Cebu City Fire Station','Fire Truck 3','{fire}',10.2447,123.8494),
  ('Vicente Sotto Memorial Medical Center','Ambulance 1','{medical}',10.3000,123.8900),
  ('Vicente Sotto Memorial Medical Center','Ambulance 2','{medical}',10.3103,123.9494),
  ('Philippine Red Cross Cebu','Ambulance 3','{medical}',10.3300,123.9100),
  ('Cebu City DRRMO','Rescue Boat 1','{flood,typhoon}',10.3103,123.9494),
  ('Cebu City DRRMO','Rescue Boat 2','{flood,typhoon}',10.2500,123.8600),
  ('Philippine Red Cross Cebu','Rescue Boat 3','{flood,typhoon}',10.3236,123.9223),
  ('NDRRMC','Rescue Team Alpha','{earthquake,landslide}',10.3157,123.8854),
  ('NDRRMC','Rescue Team Bravo','{earthquake,landslide}',10.3236,123.9223),
  ('Cebu City DRRMO','Rescue Team Charlie','{earthquake,landslide,other}',10.2447,123.8494)
) as v(agency, name, cap, lat, lng)
join agencies a on a.name = v.agency;

-- 5 evacuation centers
insert into evac_centers(name, barangay, lat, lng, capacity, occupancy, status, has_medical, needs) values
  ('Cebu City Sports Center','Labangon',10.3010,123.8760,800,120,'open',true,'Blankets, water'),
  ('Mandaue City Gym','Centro',10.3236,123.9300,500,60,'open',false,'Rice packs'),
  ('Lapu-Lapu Elementary School','Pajo',10.3150,123.9500,250,40,'open',true,'Medkits'),
  ('Talisay National High School','Bulacao',10.2450,123.8500,300,10,'open',false,null),
  ('Barangay Guadalupe Covered Court','Guadalupe',10.3300,123.8890,150,20,'open',false,'Generators');

-- 15 inventory items (a few below threshold)
insert into inventory_items(agency_id, name, category, quantity, unit_label, low_threshold)
select a.id, v.name, v.cat, v.qty, v.unit, v.low
from (values
  ('Cebu City DRRMO','Bottled Water','Water',500,'bottles',100),
  ('Cebu City DRRMO','Rice Pack','Food',60,'packs',80),
  ('Cebu City DRRMO','Blanket','Shelter',200,'pcs',50),
  ('Cebu City DRRMO','Medkit','Medical',40,'kits',20),
  ('Cebu City DRRMO','Generator','Equipment',3,'units',5),
  ('Philippine Red Cross Cebu','Bottled Water','Water',1200,'bottles',200),
  ('Philippine Red Cross Cebu','Rice Pack','Food',900,'packs',150),
  ('Philippine Red Cross Cebu','Blanket','Shelter',15,'pcs',50),
  ('Philippine Red Cross Cebu','Medkit','Medical',150,'kits',30),
  ('Philippine Red Cross Cebu','Generator','Equipment',8,'units',3),
  ('NDRRMC','Bottled Water','Water',3000,'bottles',500),
  ('NDRRMC','Rice Pack','Food',2500,'packs',400),
  ('NDRRMC','Blanket','Shelter',1000,'pcs',200),
  ('NDRRMC','Medkit','Medical',8,'kits',50),
  ('NDRRMC','Generator','Equipment',25,'units',5)
) as v(agency, name, cat, qty, unit, low)
join agencies a on a.name = v.agency;

-- 20 incidents (reporter_id null)
insert into incidents(type, title, description, severity, affected_count, has_vulnerable, lat, lng, barangay, status) values
  ('flood','Flooding along Mabolo River','Water level rising fast',4,120,true,10.3190,123.9120,'Mabolo','verified'),
  ('flood','Street flooding near Colon','Knee-deep water',2,30,false,10.2950,123.9020,'Colon','reported'),
  ('fire','House fire in Guadalupe','Fire spreading to neighbours',5,40,true,10.3300,123.8890,'Guadalupe','verified'),
  ('fire','Warehouse fire in Mandaue','Large warehouse fully involved',4,15,false,10.3280,123.9350,'Centro','assigned'),
  ('earthquake','Building collapse in Labangon','Partial collapse, people trapped',5,200,true,10.3010,123.8760,'Labangon','verified'),
  ('earthquake','Cracked bridge in Talisay','Bridge unsafe',3,60,false,10.2480,123.8520,'Bulacao','reported'),
  ('landslide','Landslide at Busay','Road blocked, houses buried',5,80,true,10.3680,123.8870,'Busay','verified'),
  ('landslide','Minor slide in Talamban','Small slide near road',2,10,false,10.3500,123.9100,'Talamban','reported'),
  ('typhoon','Roof damage in Lapu-Lapu','Strong winds tore off roofs',3,90,false,10.3103,123.9494,'Pajo','verified'),
  ('typhoon','Fallen trees in Mandaue','Trees blocking main road',2,20,false,10.3236,123.9223,'Subangdaku','reported'),
  ('medical','Heat stroke at evac site','Several elderly affected',3,12,true,10.3150,123.9500,'Pajo','verified'),
  ('medical','Injured motorist','Accident on highway',3,2,false,10.3000,123.8900,'Capitol Site','assigned'),
  ('medical','Pregnant woman needs transport','Labor started, roads flooded',4,1,true,10.2900,123.8800,'Pasil','reported'),
  ('flood','Flash flood in Talisay','Several homes submerged',4,150,true,10.2440,123.8490,'Bulacao','verified'),
  ('fire','Electrical fire in Lahug','Contained but smoldering',2,5,false,10.3330,123.9000,'Lahug','resolved'),
  ('other','Power outage in district','No electricity for 6 hours',1,300,false,10.3100,123.9000,'Banilad','reported'),
  ('flood','Creek overflow in Mandaue','Residents asking for boats',5,250,true,10.3400,123.9400,'Tabok','verified'),
  ('landslide','Rockfall near quarry','Debris on road',3,25,false,10.3600,123.8700,'Busay','reported'),
  ('earthquake','Aftershock damage in Cebu','Walls cracked in school',2,45,false,10.3200,123.8800,'Sambag','rejected'),
  ('medical','Dengue outbreak report','Cluster of cases',3,35,true,10.2700,123.8600,'Inayawan','verified');

-- Demo user promotion. Create the 5 users in Authentication > Users first, then run again (safe to repeat).
update profiles set role='admin' where id=(select id from auth.users where email='admin@demo.ph');
update profiles set role='dispatcher', agency_id=(select id from agencies where name='Cebu City DRRMO') where id=(select id from auth.users where email='dispatch@demo.ph');
update profiles set role='responder', agency_id=(select id from agencies where name='Cebu City Fire Station') where id=(select id from auth.users where email='responder@demo.ph');
update profiles set role='facility', agency_id=(select id from agencies where name='Cebu City DRRMO') where id=(select id from auth.users where email='facility@demo.ph');
update units set responder_id=(select id from auth.users where email='responder@demo.ph') where name='Fire Truck 1' and exists (select 1 from profiles where id=(select id from auth.users where email='responder@demo.ph'));
