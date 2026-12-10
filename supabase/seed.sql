-- Run only after the migration, in a development database.
insert into public.collections(slug,title,arabic_title,status,sort_order) values('quranic-arabic','Qur’anic Arabic','عَرَبِيَّةُ الْقُرْآنِ','published',1);
insert into public.volumes(collection_id,slug,title,status,sort_order)
select c.id,v.slug,v.title,v.status::public.publication_status,v.ord from public.collections c cross join (values
('juz-amma','Juz Amma','published',1),('juz-tabarak','Juz Tabarak','coming_soon',2),('juz-qad-samia','Juz Qad Sami’a','coming_soon',3),('juz-adh-dhariyat','Juz Adh-Dhariyat','coming_soon',4)) v(slug,title,status,ord) where c.slug='quranic-arabic';
insert into public.book_types(slug,title,sort_order) values('student-book','Student Book',1),('exercise-book','Exercise Book',2),('grammar-book','Grammar Book',3),('irab-book','I’rab Book',4);
insert into public.books(volume_id,book_type_id,slug,title,status)
select v.id,t.id,t.slug,t.title,'coming_soon' from public.volumes v cross join public.book_types t;
-- No commercial prices, protected lessons, accounts, or entitlements are seeded.
